//
//  main.swift
//  Sensors
//
//  Created by Serhiy Mytrovtsiy on 17/06/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

public class Sensors: Module {
    private var sensorsReader: SensorsReader?
    private let popupView: Popup
    private let settingsView: Settings
    private let portalView: Portal
    private let notificationsView: Notifications
    
    private var fanValueState: FanValue {
        FanValue(rawValue: Store.shared.string(key: "\(self.config.name)_fanValue", defaultValue: "percentage")) ?? .percentage
    }
    
    private var selectedSensor: String
    
    public init() {
        self.settingsView = Settings(.sensors)
        self.popupView = Popup()
        self.portalView = Portal(.sensors)
        self.notificationsView = Notifications(.sensors)
        self.selectedSensor = Store.shared.string(key: "\(ModuleType.sensors.stringValue)_sensor", defaultValue: "Average System Total")
        
        super.init(
            moduleType: .sensors,
            configBundle: Bundle.module,
            popup: self.popupView,
            settings: self.settingsView,
            portal: self.portalView,
            notifications: self.notificationsView
        )
        guard self.available else { return }
        
        self.sensorsReader = SensorsReader { [weak self] value in
            self?.usageCallback(value)
        }
        
        self.settingsView.setList(self.sensorsReader?.list.sensors)
        self.popupView.setup(self.sensorsReader?.list.sensors)
        self.portalView.setup(self.sensorsReader?.list.sensors)
        self.notificationsView.setup(self.sensorsReader?.list.sensors)
        
        self.settingsView.callback = { [weak self] in
            self?.sensorsReader?.read()
        }
        self.settingsView.setInterval = { [weak self] value in
            self?.sensorsReader?.setInterval(value)
        }
        self.settingsView.HIDcallback = { [weak self] in
            DispatchQueue.global(qos: .background).async {
                self?.sensorsReader?.HIDCallback()
                DispatchQueue.main.async {
                    self?.popupView.setup(self?.sensorsReader?.list.sensors)
                    self?.portalView.setup(self?.sensorsReader?.list.sensors)
                    self?.settingsView.setList(self?.sensorsReader?.list.sensors)
                    self?.notificationsView.setup(self?.sensorsReader?.list.sensors)
                }
            }
        }
        self.settingsView.unknownCallback = { [weak self] in
            DispatchQueue.global(qos: .background).async {
                self?.sensorsReader?.unknownCallback()
                DispatchQueue.main.async {
                    self?.popupView.setup(self?.sensorsReader?.list.sensors)
                    self?.portalView.setup(self?.sensorsReader?.list.sensors)
                    self?.settingsView.setList(self?.sensorsReader?.list.sensors)
                    self?.notificationsView.setup(self?.sensorsReader?.list.sensors)
                }
            }
        }
        self.selectedSensor = Store.shared.string(key: "\(ModuleType.sensors.stringValue)_sensor", defaultValue: self.selectedSensor)
        self.settingsView.selectedHandler = { [weak self] value in
            self?.selectedSensor = value
            self?.sensorsReader?.read()
        }
        
        self.setReaders([self.sensorsReader])
        NotificationCenter.default.addObserver(self, selector: #selector(self.handleRemoteFanCommand(_:)), name: .remoteFanCommand, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self, name: .remoteFanCommand, object: nil)
    }
    
    public override func willTerminate() {
        FanCurveController.shared.resetCache()
        guard SMCHelper.shared.isActive(), let reader = self.sensorsReader else { return }
        
        reader.list.sensors.filter({ $0 is Fan }).forEach { (s: Sensor_p) in
            if let f = s as? Fan {
                let curve = FanCurveConfig.load(fanId: f.id)
                if curve.enabled || (f.customMode != nil && !f.customMode!.isAutomatic) {
                    SMCHelper.shared.setFanMode(f.id, mode: FanMode.automatic.rawValue)
                }
            }
        }
        #if arch(arm64)
        SMCHelper.shared.resetFanControl()
        #endif
    }
    
    private func usageCallback(_ raw: Sensors_List?) {
        guard let value = raw, self.enabled else { return }
        
        let physicalFans = value.sensors.compactMap { $0 as? Fan }.filter { !$0.isComputed && $0.maxSpeed > $0.minSpeed }
        FanCurveController.shared.reconcilePowerSource(
            isOnBattery: RelayBridge.shared.isRunningOnBattery(),
            fans: physicalFans
        )
        FanCurveController.shared.evaluate(sensors: value.sensors)
        self.publishToRelay(value.sensors)
        self.popupView.usageCallback(value.sensors)
        self.portalView.usageCallback(value.sensors)
        self.notificationsView.usageCallback(value.sensors)
        
        let activeWidgets = self.menuBar.widgets.filter{ $0.isActive }
        self.sensorsReader?.sleepMode(state: activeWidgets.contains(where: {$0.item is Label}) && activeWidgets.count == 1)
        
        activeWidgets.forEach { (w: SWidget) in
            switch w.item {
            case let widget as Mini:
                if let active = value.sensors.first(where: { $0.key == self.selectedSensor }) {
                    var value: Double = active.localValue/100
                    var unit: String = active.miniUnit
                    if let fan = active as? Fan, self.fanValueState == .percentage {
                        value = Double(fan.percentage)/100
                        unit = "%"
                    }
                    if value > 999 {
                        unit = ""
                    }
                    widget.setValue(value)
                    widget.setSuffix(unit)
                }
            case let widget as StackWidget:
                var list: [Stack_t] = []
                
                value.sensors.forEach { (s: Sensor_p) in
                    if s.state {
                        var value = s.formattedMiniValue
                        if let f = s as? Fan {
                            if self.fanValueState == .percentage {
                                value = "\(f.percentage)%"
                            }
                        }
                        list.append(Stack_t(key: s.key, value: value))
                    }
                }
                
                widget.setValues(list)
            case let widget as BarChart:
                var flatList: [[ColorValue]] = []
                value.sensors.filter{ $0 is Fan }.forEach { (s: Sensor_p) in
                    if s.state, let f = s as? Fan {
                        flatList.append([ColorValue(Double(f.percentage) / 100)])
                    }
                }
                widget.setValue(flatList)
            case let widget as IconWidget:
                widget.setValue(value.sensors.contains(where: { $0 is Fan && !$0.isComputed && $0.value > 0 }))
            default: break
            }
        }
    }

    private func publishToRelay(_ sensors: [Sensor_p]) {
        let cpuTemp = sensors.first(where: { $0.key == "Average CPU" && $0.value > 0 })?.value
            ?? sensors.first(where: { $0.key == "Hottest CPU" && $0.value > 0 })?.value
            ?? sensors.filter({ $0.group == .CPU && $0.type == .temperature && $0.value > 0 && $0.value < 130 }).map(\.value).max()

        let gpuTemp = sensors.first(where: { $0.key == "Average GPU" && $0.value > 0 })?.value
            ?? sensors.first(where: { $0.key == "Hottest GPU" && $0.value > 0 })?.value
            ?? sensors.filter({ $0.group == .GPU && $0.type == .temperature && $0.value > 0 && $0.value < 130 }).map(\.value).max()

        let gpuPower = sensors.first(where: { $0.group == .GPU && $0.type == .power && $0.value >= 0 })?.value

        let fanSnapshots: [RelayFanSnapshot] = sensors.compactMap { sensor in
            guard let fan = sensor as? Fan, !fan.isComputed else { return nil }
            let curve = FanCurveConfig.load(fanId: fan.id)
            let mode: String
            if curve.enabled {
                mode = "curve"
            } else if fan.mode.isAutomatic {
                mode = "auto"
            } else if fan.customSpeed == 0 || fan.value <= 50 {
                mode = "off"
            } else if fan.maxSpeed > 0 && ((fan.customSpeed != nil && Double(fan.customSpeed!) >= fan.maxSpeed - 50) || fan.value >= fan.maxSpeed - 150) {
                mode = "turbo"
            } else {
                mode = "manual"
            }
            return RelayFanSnapshot(
                id: fan.id,
                name: fan.name,
                rpm: Int(fan.value.rounded()),
                minRpm: Int(fan.minSpeed.rounded()),
                maxRpm: Int(fan.maxSpeed.rounded()),
                mode: mode,
                curveSensor: curve.enabled ? curve.sensorKey : nil,
                curveStartC: curve.enabled ? curve.startTemp : nil,
                curveMaxC: curve.enabled ? curve.maxTemp : nil
            )
        }

        RelayBridge.shared.updateSensors(
            cpuTempC: cpuTemp,
            gpuTempC: gpuTemp,
            gpuPowerW: gpuPower,
            fans: fanSnapshots
        )
    }

    @objc private func handleRemoteFanCommand(_ notification: Notification) {
        guard RelayBridge.shared.remoteControlEnabled, SMCHelper.shared.isInstalled else { return }
        guard let action = notification.userInfo?["action"] as? String else { return }
        guard action == "auto" || action == "curve" || action == "turbo" else { return }
        let requestedFanId = (notification.userInfo?["fanId"] as? Int) ?? -1

        guard let allSensors = self.sensorsReader?.list.sensors else { return }
        let allFans = allSensors.compactMap { $0 as? Fan }.filter { !$0.isComputed && $0.maxSpeed > $0.minSpeed }
        let targetFans = allFans.filter { requestedFanId < 0 || $0.id == requestedFanId }
        guard !targetFans.isEmpty else { return }

        for fan in targetFans {
            var curve = FanCurveConfig.load(fanId: fan.id)
            switch action {
            case "auto":
                curve.enabled = false
                curve.save(fanId: fan.id)
                Store.shared.set(key: "fan_\(fan.id)_mode", value: FanMode.automatic.rawValue)
                SMCHelper.shared.setFanMode(fan.id, mode: FanMode.automatic.rawValue)
                FanCurveController.shared.resetCache(for: fan.id)
            case "curve":
                curve.enabled = true
                curve.save(fanId: fan.id)
                Store.shared.set(key: "fan_\(fan.id)_mode", value: FanMode.forced.rawValue)
                SMCHelper.shared.setFanMode(fan.id, mode: FanMode.forced.rawValue)
                FanCurveController.shared.resetCache(for: fan.id)
            case "turbo":
                curve.enabled = false
                curve.save(fanId: fan.id)
                Store.shared.set(key: "fan_\(fan.id)_mode", value: FanMode.forced.rawValue)
                Store.shared.set(key: "fan_\(fan.id)_speed", value: Int(fan.maxSpeed.rounded()))
                SMCHelper.shared.setFanMode(fan.id, mode: FanMode.forced.rawValue)
                SMCHelper.shared.setFanSpeed(fan.id, speed: Int(fan.maxSpeed.rounded()))
                FanCurveController.shared.resetCache(for: fan.id)
            default:
                continue
            }
        }

        if action == "auto" {
            #if arch(arm64)
            let allAuto = allFans.allSatisfy { fan in
                let modeRaw = Store.shared.int(key: "fan_\(fan.id)_mode", defaultValue: FanMode.automatic.rawValue)
                return (FanMode(rawValue: modeRaw) ?? .automatic).isAutomatic && !FanCurveConfig.load(fanId: fan.id).enabled
            }
            if allAuto {
                SMCHelper.shared.resetFanControl()
            }
            #endif
        } else if action == "curve" {
            FanCurveController.shared.evaluate(sensors: allSensors)
        }

        NotificationCenter.default.post(
            name: .remoteFanStateDidChange,
            object: nil,
            userInfo: ["action": action, "fanId": requestedFanId]
        )

        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.sensorsReader?.read()
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.9) {
            RelayBridge.shared.pushNow()
        }
    }
}
