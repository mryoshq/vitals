import Foundation
import Security
import SMC

let helperVersion = "1.0.0"
let helperServiceName = "com.mryoshq.vitals.smc-helper"
let helperDaemonPlistPath = "/Library/LaunchDaemons/\(helperServiceName).plist"
let helperBinaryPath = "/Library/PrivilegedHelperTools/\(helperServiceName)"
let expectedAppBundleID = "com.mryoshq.vitals"

let helper = Helper()
helper.run()

final class HelperConnectionState {
    private let lock = NSLock()
    private var connections = [NSXPCConnection]()
    private var hadConnection = false
    private var stopping = false

    func accept(_ connection: NSXPCConnection) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard !self.stopping else { return false }
        self.connections.append(connection)
        self.hadConnection = true
        return true
    }

    func remove(_ connection: NSXPCConnection) {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.connections.removeAll { $0 === connection }
    }

    func beginShutdownIfIdle() -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.hadConnection && self.connections.isEmpty else { return false }
        self.stopping = true
        return true
    }
}

final class Helper: NSObject, NSXPCListenerDelegate, HelperProtocol {
    private let listener: NSXPCListener
    private let smcQueue = DispatchQueue(label: "\(helperServiceName).smcQueue")
    private let connectionState = HelperConnectionState()
    private let shouldQuitCheckInterval = 1.0

    override init() {
        self.listener = NSXPCListener(machServiceName: helperServiceName)
        super.init()
        self.listener.delegate = self
    }

    func run() {
        let args = CommandLine.arguments.dropFirst()
        if args.first == "uninstall" {
            if let val = args.last, let pid = Int32(val) {
                while kill(pid, 0) == 0 {
                    usleep(50_000)
                }
            }
            self.uninstallHelper()
            exit(0)
        }

        self.listener.resume()
        while !self.connectionState.beginShutdownIfIdle() {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: self.shouldQuitCheckInterval))
        }
        self.listener.invalidate()
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        do {
            guard let token = CodesignCheck.auditToken(for: newConnection) else {
                NSLog("VitalsSMCHelper: unable to read audit token, dropping")
                return false
            }
            guard try CodesignCheck.validateClient(auditToken: token) else {
                NSLog("VitalsSMCHelper: rejected unauthorized XPC client")
                return false
            }
        } catch {
            NSLog("VitalsSMCHelper: code signature check failed: \(error)")
            return false
        }

        newConnection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        newConnection.exportedObject = self
        newConnection.invalidationHandler = { [weak self, weak newConnection] in
            guard let connection = newConnection else { return }
            self?.connectionState.remove(connection)
        }

        guard self.connectionState.accept(newConnection) else { return false }
        newConnection.resume()
        return true
    }

    func version(completion: @escaping (String) -> Void) {
        completion(helperVersion)
    }

    func setFanMode(id: Int, mode: Int, completion: @escaping (String?) -> Void) {
        self.smcQueue.sync {
            guard (0...9).contains(id), let fanMode = FanMode(rawValue: mode) else {
                completion(nil)
                return
            }
            SMC.shared.setFanMode(id, mode: fanMode)
            completion("ok")
        }
    }

    func setFanSpeed(id: Int, value: Int, completion: @escaping (String?) -> Void) {
        self.smcQueue.sync {
            guard (0...9).contains(id), value >= 0 else {
                completion(nil)
                return
            }
            SMC.shared.setFanSpeed(id, speed: value)
            completion("ok")
        }
    }

    func resetFanControl(completion: @escaping (String?) -> Void) {
        self.smcQueue.sync {
            #if arch(arm64)
            let ok = SMC.shared.resetFanControl()
            completion(ok ? "ok" : nil)
            #else
            completion("ok")
            #endif
        }
    }

    func uninstall() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: helperBinaryPath)
        process.qualityOfService = .userInitiated
        process.arguments = ["uninstall", String(getpid())]
        try? process.run()
        exit(0)
    }

    private func uninstallHelper() {
        let bootout = Process()
        bootout.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        bootout.arguments = ["bootout", "system", helperDaemonPlistPath]
        try? bootout.run()
        bootout.waitUntilExit()

        try? FileManager.default.removeItem(atPath: helperDaemonPlistPath)
        try? FileManager.default.removeItem(atPath: helperBinaryPath)
    }
}

enum CodesignCheckError: Error {
    case message(String)
}

struct CodesignCheck {
    static func auditToken(for connection: NSXPCConnection) -> audit_token_t? {
        let raw = connection.value(forKey: "auditToken")
        var token = audit_token_t()
        if let value = raw as? NSValue {
            withUnsafeMutableBytes(of: &token) { value.getValue($0.baseAddress!, size: $0.count) }
            return token
        }
        if let data = raw as? Data, data.count == MemoryLayout<audit_token_t>.size {
            _ = withUnsafeMutableBytes(of: &token) { data.copyBytes(to: $0) }
            return token
        }
        return nil
    }

    static func validateClient(auditToken token: audit_token_t) throws -> Bool {
        guard let selfCode = try secStaticCodeSelf(),
              let clientCode = try secStaticCode(forAuditToken: token) else {
            return false
        }

        let selfInfo = try secCodeInfo(forStaticCode: selfCode)
        let clientInfo = try secCodeInfo(forStaticCode: clientCode)

        let selfCerts = (selfInfo[kSecCodeInfoCertificates as String] as? [SecCertificate]) ?? []
        let clientCerts = (clientInfo[kSecCodeInfoCertificates as String] as? [SecCertificate]) ?? []

        if !selfCerts.isEmpty {
            return selfCerts == clientCerts
        }

        // Ad-hoc signed build: require valid code signature, exact bundle identifier, and Vitals.app path.
        let identifier = clientInfo[kSecCodeInfoIdentifier as String] as? String
        guard identifier == expectedAppBundleID else {
            return false
        }
        var pathURL: CFURL?
        guard SecCodeCopyPath(clientCode, [], &pathURL) == errSecSuccess,
              let url = pathURL as URL? else {
            return false
        }
        return url.path.hasSuffix("/Vitals.app") || url.path.contains("/Vitals.app/Contents/MacOS/Vitals")
    }

    private static func execute(_ call: () -> OSStatus) throws {
        let status = call()
        guard status == errSecSuccess else {
            throw CodesignCheckError.message(String(describing: SecCopyErrorMessageString(status, nil)))
        }
    }

    private static func secStaticCodeSelf() throws -> SecStaticCode? {
        var codeSelf: SecCode?
        try execute { SecCodeCopySelf(SecCSFlags(rawValue: 0), &codeSelf) }
        guard let codeSelf else { return nil }
        var staticCode: SecStaticCode?
        try execute { SecCodeCopyStaticCode(codeSelf, [], &staticCode) }
        return staticCode
    }

    private static func secStaticCode(forAuditToken token: audit_token_t) throws -> SecStaticCode? {
        let tokenData = withUnsafeBytes(of: token) { Data($0) } as CFData
        var clientCode: SecCode?
        try execute {
            SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: tokenData] as CFDictionary, [], &clientCode)
        }
        guard let clientCode else { return nil }
        var staticCode: SecStaticCode?
        try execute { SecCodeCopyStaticCode(clientCode, [], &staticCode) }
        return staticCode
    }

    private static func secCodeInfo(forStaticCode staticCode: SecStaticCode) throws -> [String: Any] {
        try execute {
            SecStaticCodeCheckValidity(staticCode, SecCSFlags(rawValue: kSecCSDoNotValidateResources), nil)
        }
        var dict: CFDictionary?
        try execute {
            SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &dict)
        }
        guard let info = dict as? [String: Any] else {
            throw CodesignCheckError.message("Empty signing info")
        }
        return info
    }
}
