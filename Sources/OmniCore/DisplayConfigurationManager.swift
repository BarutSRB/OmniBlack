//
//  DisplayConfigurationManager.swift
//  OmniCore
//
//  Created for OmniBlack.
//  Multi-Monitor Display Persistence & Arrangement (Feature 39 / R5).
//

import Foundation
import CoreGraphics
#if canImport(AppKit)
import AppKit
#endif
import OmniBridge

// MARK: - DisplayIdentity

/// Deterministic hardware identity for an attached display.
/// Uniquely identifies displays across reboots, port swaps, and dock reconnects.
public struct DisplayIdentity: Hashable, Codable, Sendable {
    public let uuid: String
    public let vendorID: UInt32
    public let productID: UInt32
    public let serialNumber: UInt32
    public let modelName: String
    public let pixelWidth: Int
    public let pixelHeight: Int

    /// Composite hardware key combining EDID attributes and UUID.
    public var hardwareKey: String {
        "\(vendorID):\(productID):\(serialNumber):\(uuid)"
    }

    public init(
        uuid: String,
        vendorID: UInt32,
        productID: UInt32,
        serialNumber: UInt32,
        modelName: String,
        pixelWidth: Int,
        pixelHeight: Int
    ) {
        self.uuid = uuid
        self.vendorID = vendorID
        self.productID = productID
        self.serialNumber = serialNumber
        self.modelName = modelName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }

    /// Queries the private SkyLight subsystem (`SLSCopyDisplayInfoDictionary`, `SLSCopyDisplayUUID`)
    /// to construct the hardware identity of an active display.
    public static func current(for displayID: CGDirectDisplayID) -> DisplayIdentity {
        var uuidString = ""
        var unmanagedUUID: Unmanaged<CFUUID>?
        if OmniBridge_CopyDisplayUUID(displayID, &unmanagedUUID) == .success,
           let cfUUID = unmanagedUUID?.takeRetainedValue() {
            uuidString = CFUUIDCreateString(nil, cfUUID) as String
        }

        var vendorID: UInt32 = CGDisplayVendorNumber(displayID)
        var productID: UInt32 = CGDisplayModelNumber(displayID)
        var serialNumber: UInt32 = CGDisplaySerialNumber(displayID)
        var modelName: String = "Display \(displayID)"
        var pixelWidth: Int = Int(CGDisplayPixelsWide(displayID))
        var pixelHeight: Int = Int(CGDisplayPixelsHigh(displayID))

        if let dictRef = OmniBridge_CopyDisplayInfoDictionary(displayID) {
            let dict = dictRef.takeRetainedValue() as NSDictionary
            if let dictUUID = dict["kCGDisplayUUID"] as? String, !dictUUID.isEmpty {
                uuidString = dictUUID
            }
            if let v = dict["DisplayVendorID"] as? NSNumber {
                vendorID = v.uint32Value
            }
            if let p = dict["DisplayProductID"] as? NSNumber {
                productID = p.uint32Value
            }
            if let s = dict["DisplaySerialNumber"] as? NSNumber {
                serialNumber = s.uint32Value
            }
            if let nameDict = dict["DisplayProductName"] as? [String: String] {
                if let en = nameDict["en_US"] {
                    modelName = en
                } else if let first = nameDict.values.first {
                    modelName = first
                }
            } else if let nameStr = dict["DisplayProductName"] as? String {
                modelName = nameStr
            }
            if let w = dict["kCGDisplayPixelWidth"] as? NSNumber {
                pixelWidth = w.intValue
            }
            if let h = dict["kCGDisplayPixelHeight"] as? NSNumber {
                pixelHeight = h.intValue
            }
        }

        if uuidString.isEmpty {
            uuidString = "display-\(displayID)"
        }

        return DisplayIdentity(
            uuid: uuidString,
            vendorID: vendorID,
            productID: productID,
            serialNumber: serialNumber,
            modelName: modelName,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight
        )
    }
}

// MARK: - DisplayArrangementEntry

/// A single display placement within a multi-monitor arrangement profile.
public struct DisplayArrangementEntry: Hashable, Codable, Sendable {
    public let identity: DisplayIdentity
    public let origin: CGPoint

    public init(identity: DisplayIdentity, origin: CGPoint) {
        self.identity = identity
        self.origin = origin
    }
}

// MARK: - DisplayProfile

/// A named display layout profile containing relative placements of monitors.
public struct DisplayProfile: Hashable, Codable, Sendable {
    public let name: String?
    public let topologyKey: String
    public let entries: [DisplayArrangementEntry]
    public let createdAt: Date

    public init(name: String? = nil, entries: [DisplayArrangementEntry], createdAt: Date = Date()) {
        self.name = name
        self.entries = entries
        self.topologyKey = DisplayConfigurationManager.topologyKey(for: Set(entries.map(\.identity)))
        self.createdAt = createdAt
    }
}

// MARK: - DisplayConfigurationManager

/// Manages multi-monitor spatial arrangements, persistent layout profiles keyed by
/// monitor hardware identity, and dynamic reconnection restoration using restricted SkyLight SPIs.
public final class DisplayConfigurationManager: @unchecked Sendable {
    public static let shared = DisplayConfigurationManager()

    private let lock = NSLock()
    private var profiles: [String: DisplayProfile] = [:]
    public var persistenceURL: URL?

    // Reconfiguration Observation
    private var isObserving: Bool = false
    private var reconfigCallbackRegistered: Bool = false
    private var reapplyCallback: (@Sendable ([CGDirectDisplayID: CGPoint]) -> Void)?
    private var notificationObserver: AnyObject?

    public init(persistenceURL: URL? = nil) {
        self.persistenceURL = persistenceURL
        loadProfilesFromDisk()
    }

    deinit {
        stopObserving()
    }

    // MARK: - Topology Keys

    /// Generates a deterministic topology key for a set of display identities.
    public static func topologyKey(for identities: Set<DisplayIdentity>) -> String {
        identities.map(\.hardwareKey).sorted().joined(separator: "|")
    }

    /// Generates a deterministic topology key from a list of hardware keys.
    public static func topologyKey(for hardwareKeys: [String]) -> String {
        hardwareKeys.sorted().joined(separator: "|")
    }

    /// Convenience alias for topology key from hardware keys list.
    public static func topologyKey(forHardwareKeys keys: [String]) -> String {
        keys.sorted().joined(separator: "|")
    }

    // MARK: - Profile Persistence

    /// Saves a display arrangement profile in memory and persists to disk if configured.
    public func saveProfile(name: String? = nil, entries: [DisplayArrangementEntry]) {
        guard !entries.isEmpty else { return }
        let profile = DisplayProfile(name: name, entries: entries)

        lock.lock()
        profiles[profile.topologyKey] = profile
        lock.unlock()

        persistProfilesToDisk()
    }

    /// Loads a saved arrangement profile matching the given set of active display identities.
    public func loadProfile(for identities: Set<DisplayIdentity>) -> [DisplayArrangementEntry]? {
        lock.lock()
        defer { lock.unlock() }
        let key = Self.topologyKey(for: identities)
        return profiles[key]?.entries
    }

    /// Loads a saved arrangement profile matching a set of hardware keys.
    public func loadProfile(forHardwareKeys keys: Set<String>) -> [DisplayArrangementEntry]? {
        lock.lock()
        defer { lock.unlock() }
        let key = Self.topologyKey(for: Array(keys))
        return profiles[key]?.entries
    }

    /// Returns all saved profiles.
    public func allProfiles() -> [DisplayProfile] {
        lock.lock()
        defer { lock.unlock() }
        return Array(profiles.values)
    }

    /// Clears all saved profiles.
    public func clearProfiles() {
        lock.lock()
        profiles.removeAll()
        lock.unlock()
        persistProfilesToDisk()
    }

    private func persistProfilesToDisk() {
        guard let url = persistenceURL else { return }
        lock.lock()
        let profileList = Array(profiles.values)
        lock.unlock()

        do {
            let data = try JSONEncoder().encode(profileList)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            // Silently ignore disk persistence errors in test environments
        }
    }

    private func loadProfilesFromDisk() {
        guard let url = persistenceURL, FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let data = try Data(contentsOf: url)
            let loaded = try JSONDecoder().decode([DisplayProfile].self, from: data)
            lock.lock()
            for p in loaded {
                profiles[p.topologyKey] = p
            }
            lock.unlock()
        } catch {
            // Silently ignore disk read errors in test environments
        }
    }

    // MARK: - Multi-Monitor Arrangement Pipeline

    /// Applies batched multi-monitor arrangement atomically via the restricted SkyLight
    /// configuration pipeline (`SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`,
    /// `SLSCompleteDisplayConfiguration` via MIG 33009).
    @discardableResult
    public func arrangeDisplays(_ arrangements: [CGDirectDisplayID: CGPoint], permanent: Bool = true) -> Bool {
        guard !arrangements.isEmpty else { return true }

        var config: CGSDisplayConfigRef?
        let beginErr = OmniBridge_BeginDisplayConfiguration(&config)
        guard beginErr == .success, let cfg = config else {
            return false
        }

        for (did, origin) in arrangements {
            let err = OmniBridge_ConfigureDisplayOrigin(cfg, did, Int32(origin.x), Int32(origin.y))
            if err != .success {
                _ = OmniBridge_CancelDisplayConfiguration(cfg)
                return false
            }
        }

        let option: CGConfigureOption = permanent ? .permanently : .forSession
        let completeErr = OmniBridge_CompleteDisplayConfiguration(cfg, option)
        return completeErr == .success
    }

    /// Restores the system permanent display configuration via `SLRestorePermanentDisplayConfiguration`.
    @discardableResult
    public func restorePermanentDisplayConfiguration() -> Bool {
        OmniBridge_RestorePermanentDisplayConfiguration() == .success
    }

    // MARK: - Reconfiguration Handling & Auto-Restoration

    /// Evaluates currently connected displays against saved profiles and automatically
    /// reapplies matching monitor arrangements.
    @discardableResult
    public func handleDisplayReconfiguration() -> Bool {
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(32, &displayIDs, &count) == .success, count > 0 else {
            return false
        }

        let activeDIDs = Array(displayIDs.prefix(Int(count)))
        var currentIdentities: [CGDirectDisplayID: DisplayIdentity] = [:]
        for did in activeDIDs {
            currentIdentities[did] = DisplayIdentity.current(for: did)
        }

        let identitySet = Set(currentIdentities.values)
        guard let savedEntries = loadProfile(for: identitySet) else {
            return false
        }

        var arrangements: [CGDirectDisplayID: CGPoint] = [:]
        for entry in savedEntries {
            if let (did, _) = currentIdentities.first(where: { $0.value.hardwareKey == entry.identity.hardwareKey }) {
                arrangements[did] = entry.origin
            } else if let (did, _) = currentIdentities.first(where: { $0.value.uuid == entry.identity.uuid }) {
                arrangements[did] = entry.origin
            }
        }

        guard !arrangements.isEmpty else { return false }

        let success = arrangeDisplays(arrangements, permanent: false)
        if success {
            lock.lock()
            let cb = reapplyCallback
            lock.unlock()
            cb?(arrangements)
        }
        return success
    }

    // MARK: - Display Reconfiguration Observation

    /// Starts observing display reconfiguration events via CoreGraphics callback
    /// and AppKit notifications to reapply saved profiles upon monitor reconnect.
    public func startObserving(onReapplied: (@Sendable ([CGDirectDisplayID: CGPoint]) -> Void)? = nil) {
        lock.lock()
        defer { lock.unlock() }

        guard !isObserving else { return }
        isObserving = true
        reapplyCallback = onReapplied

        // Register CoreGraphics display reconfiguration callback
        let unmanagedSelf = Unmanaged.passUnretained(self).toOpaque()
        let status = CGDisplayRegisterReconfigurationCallback({ _, flags, userInfo in
            guard let userInfo = userInfo else { return }
            // Only act after configuration completes (not on begin)
            if !flags.contains(.beginConfigurationFlag) {
                let manager = Unmanaged<DisplayConfigurationManager>.fromOpaque(userInfo).takeUnretainedValue()
                _ = manager.handleDisplayReconfiguration()
            }
        }, unmanagedSelf)
        reconfigCallbackRegistered = (status == .success)

#if canImport(AppKit)
        notificationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleDisplayReconfiguration()
        }
#endif
    }

    /// Stops observing display reconfiguration events.
    public func stopObserving() {
        lock.lock()
        defer { lock.unlock() }

        guard isObserving else { return }
        isObserving = false

        if reconfigCallbackRegistered {
            let unmanagedSelf = Unmanaged.passUnretained(self).toOpaque()
            _ = CGDisplayRemoveReconfigurationCallback({ _, _, _ in }, unmanagedSelf)
            reconfigCallbackRegistered = false
        }

#if canImport(AppKit)
        if let obs = notificationObserver {
            NotificationCenter.default.removeObserver(obs)
            notificationObserver = nil
        }
#endif
        reapplyCallback = nil
    }
}
