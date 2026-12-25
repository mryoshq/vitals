import Foundation
import Kit

public struct FanCurveConfig: Codable, Equatable {
    public var enabled: Bool
    public var sensorKey: String
    public var startTemp: Double
    public var maxTemp: Double

    public init(
        enabled: Bool = false,
        sensorKey: String = "Average CPU",
        startTemp: Double = 55,
        maxTemp: Double = 85
    ) {
        self.enabled = enabled
        self.sensorKey = sensorKey
        self.startTemp = startTemp
        self.maxTemp = max(startTemp + 5, maxTemp)
    }

    public static func load(fanId: Int) -> FanCurveConfig {
        guard let data = Store.shared.data(key: "fan_\(fanId)_curve"),
              let config = try? JSONDecoder().decode(FanCurveConfig.self, from: data) else {
            return FanCurveConfig()
        }
        return config
    }

    public func save(fanId: Int) {
        if let data = try? JSONEncoder().encode(self) {
            Store.shared.set(key: "fan_\(fanId)_curve", value: data)
        }
    }

    public static func targetRPM(
        temperature: Double,
        startTemp: Double,
        maxTemp: Double,
        minRPM: Double,
        maxRPM: Double
    ) -> Int {
        guard temperature.isFinite, minRPM.isFinite, maxRPM.isFinite else {
            return max(0, Int(minRPM.rounded()))
        }
        let clampedMin = max(0, minRPM)
        let clampedMax = max(clampedMin, maxRPM)
        let safeMaxTemp = max(startTemp + 1, maxTemp)

        if temperature <= startTemp {
            return Int(clampedMin.rounded())
        }
        if temperature >= safeMaxTemp {
            return Int(clampedMax.rounded())
        }

        let fraction = (temperature - startTemp) / (safeMaxTemp - startTemp)
        let rpm = clampedMin + fraction * (clampedMax - clampedMin)
        return Int(rpm.rounded())
    }

    public static func shouldApply(
        newRPM: Int,
        lastAppliedRPM: Int?,
        minRPM: Int,
        maxRPM: Int,
        hysteresisRPM: Int = 75
    ) -> Bool {
        guard let last = lastAppliedRPM else { return true }
        if newRPM == minRPM && last != minRPM { return true }
        if newRPM == maxRPM && last != maxRPM { return true }
        return abs(newRPM - last) >= hysteresisRPM
    }
}

public enum PowerFanTransition: Equatable {
    case none
    case pauseCurvesOnBattery([Int])
    case restoreCurvesOnAC([Int])
}

public final class FanCurveController {
    public static let shared = FanCurveController()
    public static let quietOnBatteryKey = "fan_quiet_on_battery"

    private let lock = NSLock()
    private var lastAppliedRPM: [Int: Int] = [:]
    private var lastAppliedTarget: [Int: Int] = [:]
    private var suspendedCurvesForBattery: Set<Int> = []
    private var lastOnBattery: Bool?
    private var sleeping = false

    public static var quietOnBatteryEnabled: Bool {
        get { Store.shared.bool(key: Self.quietOnBatteryKey, defaultValue: false) }
        set { Store.shared.set(key: Self.quietOnBatteryKey, value: newValue) }
    }

    public static func evaluatePowerTransition(
        quietOnBatteryEnabled: Bool,
        wasOnBattery: Bool?,
        isOnBattery: Bool,
        activeCurveFanIDs: [Int],
        suspendedFanIDs: Set<Int>
    ) -> PowerFanTransition {
        guard quietOnBatteryEnabled else {
            return suspendedFanIDs.isEmpty ? .none : .restoreCurvesOnAC(Array(suspendedFanIDs).sorted())
        }
        if isOnBattery && wasOnBattery != true && !activeCurveFanIDs.isEmpty {
            return .pauseCurvesOnBattery(activeCurveFanIDs.sorted())
        }
        if !isOnBattery && wasOnBattery == true && !suspendedFanIDs.isEmpty {
            return .restoreCurvesOnAC(Array(suspendedFanIDs).sorted())
        }
        return .none
    }

    public func reconcilePowerSource(isOnBattery: Bool, fans: [Fan]) {
        guard SMCHelper.shared.isInstalled, !fans.isEmpty else { return }
        let activeCurveIDs = fans.filter { FanCurveConfig.load(fanId: $0.id).enabled }.map(\.id)

        self.lock.lock()
        let transition = Self.evaluatePowerTransition(
            quietOnBatteryEnabled: Self.quietOnBatteryEnabled,
            wasOnBattery: self.lastOnBattery,
            isOnBattery: isOnBattery,
            activeCurveFanIDs: activeCurveIDs,
            suspendedFanIDs: self.suspendedCurvesForBattery
        )
        self.lastOnBattery = isOnBattery
        switch transition {
        case .pauseCurvesOnBattery(let ids):
            self.suspendedCurvesForBattery.formUnion(ids)
        case .restoreCurvesOnAC:
            self.suspendedCurvesForBattery.removeAll()
        case .none:
            break
        }
        self.lock.unlock()

        switch transition {
        case .pauseCurvesOnBattery(let ids):
            for id in ids {
                var cfg = FanCurveConfig.load(fanId: id)
                cfg.enabled = false
                cfg.save(fanId: id)
                Store.shared.set(key: "fan_\(id)_mode", value: FanMode.automatic.rawValue)
                SMCHelper.shared.setFanMode(id, mode: FanMode.automatic.rawValue)
                self.resetCache(for: id)
            }
            #if arch(arm64)
            SMCHelper.shared.resetFanControl()
            #endif
            NotificationCenter.default.post(name: .remoteFanStateDidChange, object: nil, userInfo: ["action": "auto", "fanId": -1])
        case .restoreCurvesOnAC(let ids):
            for id in ids {
                var cfg = FanCurveConfig.load(fanId: id)
                cfg.enabled = true
                cfg.save(fanId: id)
                Store.shared.set(key: "fan_\(id)_mode", value: FanMode.forced.rawValue)
                SMCHelper.shared.setFanMode(id, mode: FanMode.forced.rawValue)
                self.resetCache(for: id)
            }
            NotificationCenter.default.post(name: .remoteFanStateDidChange, object: nil, userInfo: ["action": "curve", "fanId": -1])
        case .none:
            break
        }
    }

    public func setSleeping(_ isSleeping: Bool) {
        self.lock.lock()
        self.sleeping = isSleeping
        if isSleeping {
            self.lastAppliedRPM.removeAll()
        }
        self.lock.unlock()
    }

    public func resetCache(for fanId: Int? = nil) {
        self.lock.lock()
        if let fanId {
            self.lastAppliedRPM.removeValue(forKey: fanId)
            self.lastAppliedTarget.removeValue(forKey: fanId)
        } else {
            self.lastAppliedRPM.removeAll()
            self.lastAppliedTarget.removeAll()
        }
        self.lock.unlock()
    }

    public func lastTarget(for fanId: Int) -> Int? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.lastAppliedTarget[fanId]
    }

    public func evaluate(sensors: [Sensor_p]) {
        self.lock.lock()
        let isSleeping = self.sleeping
        self.lock.unlock()
        guard !isSleeping, SMCHelper.shared.isInstalled else { return }

        let fans = sensors.compactMap { $0 as? Fan }.filter { !$0.isComputed && $0.maxSpeed > $0.minSpeed }
        guard !fans.isEmpty else { return }

        let tempSensors = Dictionary(
            sensors.filter { $0.type == .temperature && $0.value > 0 && $0.value < 130 }
                .map { ($0.key, $0.value) },
            uniquingKeysWith: { first, _ in first }
        )

        for fan in fans {
            let config = FanCurveConfig.load(fanId: fan.id)
            guard config.enabled else { continue }
            guard let temp = tempSensors[config.sensorKey]
                ?? tempSensors["Average CPU"]
                ?? tempSensors["Average GPU"] else {
                continue
            }

            let target = FanCurveConfig.targetRPM(
                temperature: temp,
                startTemp: config.startTemp,
                maxTemp: config.maxTemp,
                minRPM: fan.minSpeed,
                maxRPM: fan.maxSpeed
            )

            self.lock.lock()
            let previous = self.lastAppliedRPM[fan.id]
            self.lastAppliedTarget[fan.id] = target
            let shouldWrite = FanCurveConfig.shouldApply(
                newRPM: target,
                lastAppliedRPM: previous,
                minRPM: Int(fan.minSpeed.rounded()),
                maxRPM: Int(fan.maxSpeed.rounded())
            )
            if shouldWrite {
                self.lastAppliedRPM[fan.id] = target
            }
            self.lock.unlock()

            if shouldWrite {
                SMCHelper.shared.setFanSpeed(fan.id, speed: target)
            }
        }
    }
}
