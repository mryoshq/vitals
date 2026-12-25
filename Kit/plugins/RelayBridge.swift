import Cocoa
import Foundation
import IOKit.ps

public extension Notification.Name {
    static let remoteFanCommand = Notification.Name("com.mryoshq.vitals.remoteFanCommand")
    static let remoteFanStateDidChange = Notification.Name("com.mryoshq.vitals.remoteFanStateDidChange")
    static let relayStatusChanged = Notification.Name("com.mryoshq.vitals.relayStatusChanged")
}

public struct RelayCPUSnapshot: Codable, Equatable {
    public var total: Double = 0
    public var user: Double = 0
    public var system: Double = 0
    public var tempC: Double = 0

    public init(total: Double = 0, user: Double = 0, system: Double = 0, tempC: Double = 0) {
        self.total = total
        self.user = user
        self.system = system
        self.tempC = tempC
    }
}

public struct RelayGPUSnapshot: Codable, Equatable {
    public var utilization: Double = 0
    public var tempC: Double = 0
    public var powerW: Double = 0

    public init(utilization: Double = 0, tempC: Double = 0, powerW: Double = 0) {
        self.utilization = utilization
        self.tempC = tempC
        self.powerW = powerW
    }
}

public struct RelayRAMSnapshot: Codable, Equatable {
    public var usedGB: Double = 0
    public var totalGB: Double = 0
    public var percent: Double = 0
    public var pressure: String = "normal"
    public var swapGB: Double = 0

    public init(usedGB: Double = 0, totalGB: Double = 0, percent: Double = 0, pressure: String = "normal", swapGB: Double = 0) {
        self.usedGB = usedGB
        self.totalGB = totalGB
        self.percent = percent
        self.pressure = pressure
        self.swapGB = swapGB
    }
}

public struct RelayFanSnapshot: Codable, Equatable {
    public var id: Int
    public var name: String
    public var rpm: Int
    public var minRpm: Int
    public var maxRpm: Int
    public var mode: String
    public var curveSensor: String?
    public var curveStartC: Double?
    public var curveMaxC: Double?

    public init(
        id: Int,
        name: String,
        rpm: Int,
        minRpm: Int,
        maxRpm: Int,
        mode: String,
        curveSensor: String? = nil,
        curveStartC: Double? = nil,
        curveMaxC: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.rpm = rpm
        self.minRpm = minRpm
        self.maxRpm = maxRpm
        self.mode = mode
        self.curveSensor = curveSensor
        self.curveStartC = curveStartC
        self.curveMaxC = curveMaxC
    }
}

public struct RelayBatterySnapshot: Codable, Equatable {
    public var present: Bool = false
    public var percent: Int = 0
    public var charging: Bool = true
    public var watts: Double = 0
    public var tempC: Double = 0

    public init(present: Bool = false, percent: Int = 0, charging: Bool = true, watts: Double = 0, tempC: Double = 0) {
        self.present = present
        self.percent = percent
        self.charging = charging
        self.watts = watts
        self.tempC = tempC
    }
}

public struct RelayNetworkSnapshot: Codable, Equatable {
    public var downBps: Int64 = 0
    public var upBps: Int64 = 0

    public init(downBps: Int64 = 0, upBps: Int64 = 0) {
        self.downBps = downBps
        self.upBps = upBps
    }
}

public struct RelayDiskSnapshot: Codable, Equatable {
    public var usedPercent: Double = 0
    public var freeGB: Double = 0
    public var readBps: Int64 = 0
    public var writeBps: Int64 = 0

    public init(usedPercent: Double = 0, freeGB: Double = 0, readBps: Int64 = 0, writeBps: Int64 = 0) {
        self.usedPercent = usedPercent
        self.freeGB = freeGB
        self.readBps = readBps
        self.writeBps = writeBps
    }
}

public struct RelayProcessSnapshot: Codable, Equatable {
    public var pid: Int
    public var name: String
    public var cpuPercent: Double
    public var memMB: Double

    public init(pid: Int, name: String, cpuPercent: Double = 0, memMB: Double = 0) {
        self.pid = pid
        self.name = name
        self.cpuPercent = cpuPercent
        self.memMB = memMB
    }
}

public struct RelayVitalsSnapshot: Codable, Equatable {
    public var host: String
    public var sentAt: Date
    public var cpu: RelayCPUSnapshot
    public var gpu: RelayGPUSnapshot
    public var ram: RelayRAMSnapshot
    public var fans: [RelayFanSnapshot]
    public var battery: RelayBatterySnapshot
    public var network: RelayNetworkSnapshot
    public var disk: RelayDiskSnapshot
    public var topCpu: [RelayProcessSnapshot]
    public var topRam: [RelayProcessSnapshot]
    public var remoteControlEnabled: Bool

    public init(
        host: String,
        sentAt: Date = Date(),
        cpu: RelayCPUSnapshot = RelayCPUSnapshot(),
        gpu: RelayGPUSnapshot = RelayGPUSnapshot(),
        ram: RelayRAMSnapshot = RelayRAMSnapshot(),
        fans: [RelayFanSnapshot] = [],
        battery: RelayBatterySnapshot = RelayBatterySnapshot(),
        network: RelayNetworkSnapshot = RelayNetworkSnapshot(),
        disk: RelayDiskSnapshot = RelayDiskSnapshot(),
        topCpu: [RelayProcessSnapshot] = [],
        topRam: [RelayProcessSnapshot] = [],
        remoteControlEnabled: Bool = false
    ) {
        self.host = host
        self.sentAt = sentAt
        self.cpu = cpu
        self.gpu = gpu
        self.ram = ram
        self.fans = fans
        self.battery = battery
        self.network = network
        self.disk = disk
        self.topCpu = topCpu
        self.topRam = topRam
        self.remoteControlEnabled = remoteControlEnabled
    }
}

public struct RelayFanCommand: Codable, Equatable {
    public let id: String
    public let action: String
    public let fanId: Int

    public init(id: String, action: String, fanId: Int) {
        self.id = id
        self.action = action
        self.fanId = fanId
    }

    public var isValidAction: Bool {
        action == "auto" || action == "curve" || action == "turbo"
    }
}

public struct RelayIngestResponse: Codable, Equatable {
    public let ok: Bool
    public let command: RelayFanCommand?
}

public final class RelayBridge {
    public static let shared = RelayBridge()

    public static let enabledKey = "relay_enabled"
    public static let urlKey = "relay_url"
    public static let tokenKey = "relay_token"
    public static let hostKey = "relay_host"
    public static let remoteControlKey = "relay_remote_control"

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.mryoshq.vitals.RelayBridge", qos: .utility)
    private let session: URLSession

    private var timer: DispatchSourceTimer?
    private var currentInterval: TimeInterval = 3
    private var started = false
    private var sleeping = false
    private var inFlight = false

    private var cpu = RelayCPUSnapshot()
    private var gpu = RelayGPUSnapshot()
    private var ram = RelayRAMSnapshot()
    private var fans: [RelayFanSnapshot] = []
    private var battery = RelayBatterySnapshot()
    private var network = RelayNetworkSnapshot()
    private var disk = RelayDiskSnapshot()
    private var topCpu: [RelayProcessSnapshot] = []
    private var topRam: [RelayProcessSnapshot] = []

    private var lastBatteryUpdate: Date?
    private var lastDiskUpdate: Date?
    private var lastProcessUpdate: Date?
    private var lastExecutedCommandID: String?
    private var statusMessageValue: String = "Disabled"

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    public init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 8
        cfg.waitsForConnectivity = false
        self.session = URLSession(configuration: cfg)
    }

    public var enabled: Bool {
        get { Store.shared.bool(key: Self.enabledKey, defaultValue: false) }
        set {
            Store.shared.set(key: Self.enabledKey, value: newValue)
            self.reconfigure()
        }
    }

    public var relayURL: String {
        get { Store.shared.string(key: Self.urlKey, defaultValue: "") }
        set {
            Store.shared.set(key: Self.urlKey, value: newValue.trimmingCharacters(in: .whitespacesAndNewlines))
            self.reconfigure()
        }
    }

    public var ingestToken: String {
        get { Store.shared.string(key: Self.tokenKey, defaultValue: "") }
        set {
            Store.shared.set(key: Self.tokenKey, value: newValue.trimmingCharacters(in: .whitespacesAndNewlines))
            self.reconfigure()
        }
    }

    public var hostName: String {
        get { Store.shared.string(key: Self.hostKey, defaultValue: "") }
        set {
            Store.shared.set(key: Self.hostKey, value: newValue.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    public var remoteControlEnabled: Bool {
        get { Store.shared.bool(key: Self.remoteControlKey, defaultValue: false) }
        set {
            Store.shared.set(key: Self.remoteControlKey, value: newValue)
            if self.enabled {
                self.pushNow()
            }
        }
    }

    public var statusMessage: String {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.statusMessageValue
    }

    public static func ingestEndpoint(from rawURL: String) -> URL? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var normalized = trimmed
        while normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        guard let base = URL(string: normalized),
              let scheme = base.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              let host = base.host, !host.isEmpty else {
            return nil
        }
        if base.path.hasSuffix("/api/ingest/vitals") {
            return base
        }
        return base.appendingPathComponent("api/ingest/vitals")
    }

    public static func intervalSeconds(onBattery: Bool) -> TimeInterval {
        onBattery ? 10 : 3
    }

    public static func makeEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    public static func makeDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    // MARK: - Telemetry Hooks (Zero Extra Hardware Polling)

    public func updateCPU(total: Double, user: Double, system: Double) {
        self.lock.lock()
        self.cpu.total = Self.clampPercent(total * 100.0)
        self.cpu.user = Self.clampPercent(user * 100.0)
        self.cpu.system = Self.clampPercent(system * 100.0)
        self.lock.unlock()
    }

    public func updateGPU(utilization: Double) {
        self.lock.lock()
        self.gpu.utilization = Self.clampPercent(utilization * 100.0)
        self.lock.unlock()
    }

    public func updateRAM(usedBytes: Double, totalBytes: Double, usageFraction: Double, pressure: RAMPressure, swapBytes: Double) {
        let gb = 1_073_741_824.0
        self.lock.lock()
        self.ram.usedGB = max(0, usedBytes / gb).rounded(toPlaces: 2)
        self.ram.totalGB = max(0, totalBytes / gb).rounded(toPlaces: 2)
        self.ram.percent = Self.clampPercent(usageFraction * 100.0)
        self.ram.pressure = pressure.rawValue
        self.ram.swapGB = max(0, swapBytes / gb).rounded(toPlaces: 2)
        self.lock.unlock()
    }

    public func updateSensors(cpuTempC: Double?, gpuTempC: Double?, gpuPowerW: Double?, fans: [RelayFanSnapshot]) {
        self.lock.lock()
        if let cpuTempC, cpuTempC.isFinite, cpuTempC > 0, cpuTempC < 140 {
            self.cpu.tempC = cpuTempC.rounded(toPlaces: 1)
        }
        if let gpuTempC, gpuTempC.isFinite, gpuTempC > 0, gpuTempC < 140 {
            self.gpu.tempC = gpuTempC.rounded(toPlaces: 1)
        }
        if let gpuPowerW, gpuPowerW.isFinite, gpuPowerW >= 0 {
            self.gpu.powerW = gpuPowerW.rounded(toPlaces: 1)
        }
        self.fans = fans
        self.lock.unlock()
    }

    public func updateBattery(present: Bool, level: Double, isBatteryPowered: Bool, isCharging: Bool, watts: Double, tempC: Double?) {
        let pct = Int((min(max(abs(level), 0), 1) * 100.0).rounded())
        self.lock.lock()
        self.battery = RelayBatterySnapshot(
            present: present,
            percent: pct,
            charging: !isBatteryPowered || isCharging,
            watts: watts.isFinite ? abs(watts).rounded(toPlaces: 1) : 0,
            tempC: (tempC ?? 0).isFinite ? (tempC ?? 0).rounded(toPlaces: 1) : 0
        )
        self.lastBatteryUpdate = Date()
        self.lock.unlock()
    }

    public func updateNetwork(downBps: Int64, upBps: Int64) {
        self.lock.lock()
        self.network.downBps = max(0, downBps)
        self.network.upBps = max(0, upBps)
        self.lock.unlock()
    }

    public func updateDiskCapacity(usedFraction: Double, freeBytes: Int64) {
        self.lock.lock()
        self.disk.usedPercent = Self.clampPercent(usedFraction * 100.0)
        self.disk.freeGB = (Double(max(0, freeBytes)) / 1_000_000_000.0).rounded(toPlaces: 1)
        self.lastDiskUpdate = Date()
        self.lock.unlock()
    }

    public func updateDiskActivity(readBps: Int64, writeBps: Int64) {
        self.lock.lock()
        self.disk.readBps = max(0, readBps)
        self.disk.writeBps = max(0, writeBps)
        self.lock.unlock()
    }

    public func buildSnapshot(now: Date = Date()) -> RelayVitalsSnapshot {
        self.refreshFallbacksIfStale(now: now)
        let customHost = self.hostName
        let resolvedHost = customHost.isEmpty ? self.defaultDisplayHost() : customHost
        let remoteAllowed = self.remoteControlEnabled && SMCHelper.shared.isInstalled

        self.lock.lock()
        let snap = RelayVitalsSnapshot(
            host: resolvedHost,
            sentAt: now,
            cpu: self.cpu,
            gpu: self.gpu,
            ram: self.ram,
            fans: self.fans,
            battery: self.battery,
            network: self.network,
            disk: self.disk,
            topCpu: self.topCpu,
            topRam: self.topRam,
            remoteControlEnabled: remoteAllowed
        )
        self.lock.unlock()
        return snap
    }

    public func isRunningOnBattery() -> Bool {
        self.isCurrentlyOnBattery()
    }

    // MARK: - Lifecycle

    public func start() {
        self.queue.async {
            guard !self.started else { return }
            self.started = true
            DispatchQueue.main.async {
                let ws = NSWorkspace.shared.notificationCenter
                ws.addObserver(self, selector: #selector(self.handleWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
                ws.addObserver(self, selector: #selector(self.handleDidWake), name: NSWorkspace.didWakeNotification, object: nil)
            }
            self.reconfigureLocked()
        }
    }

    public func stop() {
        self.queue.async {
            self.started = false
            self.stopTimerLocked()
            DispatchQueue.main.async {
                NSWorkspace.shared.notificationCenter.removeObserver(self)
            }
        }
    }

    public func reconfigure() {
        self.queue.async {
            self.reconfigureLocked()
        }
    }

    public func pushNow(completion: ((Result<String, Error>) -> Void)? = nil) {
        self.queue.async {
            self.performPush(force: completion != nil, completion: completion)
        }
    }

    @objc private func handleWillSleep() {
        self.queue.async {
            self.sleeping = true
            self.stopTimerLocked()
        }
    }

    @objc private func handleDidWake() {
        self.queue.asyncAfter(deadline: .now() + 2.0) {
            self.sleeping = false
            self.reconfigureLocked()
        }
    }

    private func reconfigureLocked() {
        guard self.started, !self.sleeping else {
            self.stopTimerLocked()
            return
        }
        guard self.enabled else {
            self.stopTimerLocked()
            self.setStatus("Disabled")
            return
        }
        guard Self.ingestEndpoint(from: self.relayURL) != nil, !self.ingestToken.isEmpty else {
            self.stopTimerLocked()
            self.setStatus("Set Relay URL and Ingest Token")
            return
        }
        let onBattery = self.isCurrentlyOnBattery()
        let desired = Self.intervalSeconds(onBattery: onBattery)
        self.startTimerLocked(interval: desired)
    }

    private func startTimerLocked(interval: TimeInterval) {
        if self.timer != nil && abs(self.currentInterval - interval) < 0.1 {
            return
        }
        self.stopTimerLocked()
        self.currentInterval = interval

        let t = DispatchSource.makeTimerSource(queue: self.queue)
        t.schedule(deadline: .now() + 0.8, repeating: interval, leeway: .milliseconds(250))
        t.setEventHandler { [weak self] in
            self?.tick()
        }
        t.resume()
        self.timer = t
    }

    private func stopTimerLocked() {
        self.timer?.cancel()
        self.timer = nil
    }

    private func tick() {
        guard self.started, !self.sleeping, self.enabled else {
            self.stopTimerLocked()
            return
        }
        let desired = Self.intervalSeconds(onBattery: self.isCurrentlyOnBattery())
        if abs(desired - self.currentInterval) >= 1.0 {
            self.startTimerLocked(interval: desired)
        }
        self.performPush(force: false, completion: nil)
    }

    private func performPush(force: Bool, completion: ((Result<String, Error>) -> Void)?) {
        guard force || (self.enabled && !self.sleeping) else { return }
        guard let endpoint = Self.ingestEndpoint(from: self.relayURL) else {
            let err = NSError(domain: "RelayBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid Relay URL"])
            self.setStatus("Invalid Relay URL")
            completion?(.failure(err))
            return
        }
        let token = self.ingestToken
        guard !token.isEmpty else {
            let err = NSError(domain: "RelayBridge", code: 2, userInfo: [NSLocalizedDescriptionKey: "Missing Ingest Token"])
            self.setStatus("Missing Ingest Token")
            completion?(.failure(err))
            return
        }

        if self.inFlight && !force {
            return
        }
        self.inFlight = true

        let snapshot = self.buildSnapshot()
        guard let body = try? Self.makeEncoder().encode(snapshot) else {
            self.inFlight = false
            return
        }

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let task = self.session.dataTask(with: req) { [weak self] data, response, err in
            guard let self else { return }
            self.queue.async {
                self.inFlight = false
                if let err {
                    let msg = "Unreachable: \(err.localizedDescription)"
                    self.setStatus(msg)
                    completion?(.failure(err))
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    let msg = "Invalid server response"
                    self.setStatus(msg)
                    completion?(.failure(NSError(domain: "RelayBridge", code: 3, userInfo: [NSLocalizedDescriptionKey: msg])))
                    return
                }
                guard (200...299).contains(http.statusCode) else {
                    let msg = http.statusCode == 401 ? "HTTP 401 Unauthorized (check token)" : "HTTP \(http.statusCode)"
                    self.setStatus(msg)
                    completion?(.failure(NSError(domain: "RelayBridge", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])))
                    return
                }

                let stamp = Self.timeFormatter.string(from: Date())
                let okMsg = "Connected · Last push \(stamp)"
                self.setStatus(okMsg)

                if let data, let decoded = try? Self.makeDecoder().decode(RelayIngestResponse.self, from: data),
                   let cmd = decoded.command {
                    self.handleIncomingCommand(cmd)
                }

                completion?(.success(okMsg))
            }
        }
        task.resume()
    }

    private func handleIncomingCommand(_ command: RelayFanCommand) {
        guard self.remoteControlEnabled, SMCHelper.shared.isInstalled, command.isValidAction else {
            return
        }
        self.lock.lock()
        let alreadyHandled = !command.id.isEmpty && command.id == self.lastExecutedCommandID
        if !alreadyHandled && !command.id.isEmpty {
            self.lastExecutedCommandID = command.id
        }
        self.lock.unlock()
        guard !alreadyHandled else { return }

        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .remoteFanCommand,
                object: nil,
                userInfo: [
                    "id": command.id,
                    "action": command.action,
                    "fanId": command.fanId
                ]
            )
        }
    }

    private func setStatus(_ message: String) {
        self.lock.lock()
        let changed = self.statusMessageValue != message
        self.statusMessageValue = message
        self.lock.unlock()
        if changed {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .relayStatusChanged, object: nil, userInfo: ["status": message])
            }
        }
    }

    private func isCurrentlyOnBattery() -> Bool {
        self.lock.lock()
        let bat = self.battery
        let age = self.lastBatteryUpdate.map { Date().timeIntervalSince($0) }
        self.lock.unlock()
        if let age, age < 30 {
            return bat.present && !bat.charging
        }
        if let fallback = Self.readIOPSPrimaryBattery() {
            return fallback.present && !fallback.charging
        }
        return false
    }

    private func refreshFallbacksIfStale(now: Date) {
        self.lock.lock()
        let batteryStale = self.lastBatteryUpdate == nil || now.timeIntervalSince(self.lastBatteryUpdate!) > 30
        let diskStale = self.lastDiskUpdate == nil || now.timeIntervalSince(self.lastDiskUpdate!) > 60
        let procsStale = self.lastProcessUpdate == nil || now.timeIntervalSince(self.lastProcessUpdate!) > 12
        self.lock.unlock()

        if batteryStale, let fallbackBat = Self.readIOPSPrimaryBattery() {
            self.lock.lock()
            self.battery = fallbackBat
            self.lastBatteryUpdate = now
            self.lock.unlock()
        }

        if diskStale, let fallbackDisk = Self.readRootVolumeFallback() {
            self.lock.lock()
            self.disk.usedPercent = fallbackDisk.usedPercent
            self.disk.freeGB = fallbackDisk.freeGB
            self.lastDiskUpdate = now
            self.lock.unlock()
        }

        if procsStale, let procs = Self.readTopProcessesSnapshot() {
            self.lock.lock()
            self.topCpu = procs.topCpu
            self.topRam = procs.topRam
            self.lastProcessUpdate = now
            self.lock.unlock()
        }
    }

    /// Parses `/bin/ps -Aceo pid=,pcpu=,rss=,comm=` output cleanly into top-5 CPU and RAM lists.
    /// Uses basename-only `comm` (never `args`) so command-line tokens or paths never leave the Mac.
    public static func parseTopProcessesOutput(_ output: String, limit: Int = 5) -> (topCpu: [RelayProcessSnapshot], topRam: [RelayProcessSnapshot]) {
        var all: [RelayProcessSnapshot] = []
        output.enumerateLines { line, _ in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            let parts = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 4,
                  let pid = Int(parts[0]),
                  let cpu = Double(parts[1]),
                  let rssKB = Double(parts[2]) else { return }
            let rawName = String(parts[3]).trimmingCharacters(in: .whitespaces)
            let cleanName = (rawName as NSString).lastPathComponent
            guard !cleanName.isEmpty else { return }
            all.append(RelayProcessSnapshot(
                pid: pid,
                name: cleanName,
                cpuPercent: max(0, cpu).rounded(toPlaces: 1),
                memMB: max(0, rssKB / 1024.0).rounded(toPlaces: 1)
            ))
        }
        let topCpu = Array(all.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(limit))
        let topRam = Array(all.sorted { $0.memMB > $1.memMB }.prefix(limit))
        return (topCpu, topRam)
    }

    private static func readTopProcessesSnapshot() -> (topCpu: [RelayProcessSnapshot], topRam: [RelayProcessSnapshot])? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm="]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
                return nil
            }
            return Self.parseTopProcessesOutput(text, limit: 5)
        } catch {
            return nil
        }
    }

    private func defaultDisplayHost() -> String {
        let model = SystemKit.shared.device.model.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !model.isEmpty && model.lowercased() != "unknown" {
            return model
        }
        return "Mac"
    }

    private static func clampPercent(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 100).rounded(toPlaces: 1)
    }

    private static func readIOPSPrimaryBattery() -> RelayBatterySnapshot? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return RelayBatterySnapshot(present: false, percent: 0, charging: true, watts: 0, tempC: 0)
        }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey as String] as? String
            if type != kIOPSInternalBatteryType as String {
                continue
            }
            let current = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
            let maxCap = max(1, desc[kIOPSMaxCapacityKey as String] as? Int ?? 100)
            let pct = min(100, max(0, Int((Double(current) / Double(maxCap) * 100.0).rounded())))
            let state = desc[kIOPSPowerSourceStateKey as String] as? String ?? ""
            let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let onAC = state == (kIOPSACPowerValue as String) || isCharging
            return RelayBatterySnapshot(present: true, percent: pct, charging: onAC, watts: 0, tempC: 0)
        }
        return RelayBatterySnapshot(present: false, percent: 0, charging: true, watts: 0, tempC: 0)
    }

    private static func readRootVolumeFallback() -> (usedPercent: Double, freeGB: Double)? {
        let url = URL(fileURLWithPath: "/")
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = values.volumeTotalCapacity, total > 0 else {
            return nil
        }
        let free = max(Int64(0), values.volumeAvailableCapacityForImportantUsage ?? 0)
        let usedFraction = Double(max(Int64(0), Int64(total) - free)) / Double(total)
        let freeGB = (Double(free) / 1_000_000_000.0).rounded(toPlaces: 1)
        return (Self.clampPercent(usedFraction * 100.0), freeGB)
    }
}
