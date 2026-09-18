import Foundation
import CoreGraphics
import OmniBridge

public struct SIPStatus: Sendable, Codable, Equatable, Hashable, CustomStringConvertible {
    public let sipEnabled: Bool
    public let amfiRelaxed: Bool
    public let connectionID: Int32
    public let isConnectionActive: Bool
    public let accessibilityGranted: Bool
    public let isUniversalOwner: Bool
    public let mode: String

    public init(
        sipEnabled: Bool,
        amfiRelaxed: Bool,
        connectionID: Int32,
        isConnectionActive: Bool,
        accessibilityGranted: Bool,
        isUniversalOwner: Bool,
        mode: String
    ) {
        self.sipEnabled = sipEnabled
        self.amfiRelaxed = amfiRelaxed
        self.connectionID = connectionID
        self.isConnectionActive = isConnectionActive
        self.accessibilityGranted = accessibilityGranted
        self.isUniversalOwner = isUniversalOwner
        self.mode = mode
    }

    public var description: String {
        """
        SIPStatus(
            sipEnabled: \(sipEnabled),
            amfiRelaxed: \(amfiRelaxed),
            connectionID: \(connectionID),
            isConnectionActive: \(isConnectionActive),
            accessibilityGranted: \(accessibilityGranted),
            isUniversalOwner: \(isUniversalOwner),
            mode: "\(mode)"
        )
        """
    }

    public static func current(connection: WindowServerConnection = .current) -> SIPStatus {
        let sip = checkSIPEnabled()
        let amfi = checkAMFIRelaxed()
        let cid = connection.connectionID
        let active = connection.isActive
        let ax = OmniBridge_IsProcessTrusted()
        let uo = OmniBridge_IsUniversalOwner(cid)
        let mode = uo ? "universal-owner" : (ax ? "accessibility-hybrid" : "read-only")

        return SIPStatus(
            sipEnabled: sip,
            amfiRelaxed: amfi,
            connectionID: cid,
            isConnectionActive: active,
            accessibilityGranted: ax,
            isUniversalOwner: uo,
            mode: mode
        )
    }

    private static func checkSIPEnabled() -> Bool {
        typealias CsrGetActiveConfigFn = @convention(c) (UnsafeMutablePointer<UInt32>) -> Int32
        if let handle = dlopen(nil, RTLD_LAZY),
           let sym = dlsym(handle, "csr_get_active_config") {
            let fn = unsafeBitCast(sym, to: CsrGetActiveConfigFn.self)
            var config: UInt32 = 0
            if fn(&config) == 0 {
                return config == 0
            }
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/csrutil")
        process.arguments = ["status"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                return output.localizedCaseInsensitiveContains("enabled")
            }
        } catch {
            return true
        }
        return true
    }

    private static func checkAMFIRelaxed() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/nvram")
        process.arguments = ["boot-args"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                return output.contains("amfi_get_out_of_my_way=1") || output.contains("amfi=0xff")
            }
        } catch {
            return false
        }
        return false
    }
}
