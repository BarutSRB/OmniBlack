import Foundation
import CoreGraphics
import OmniBridge

// =============================================================================
// MARK: - Window Effect Configuration
// =============================================================================

/// Server-side drop shadow and rim lighting parameters for WindowServer surfaces.
public struct WindowShadowRimConfig: Sendable, Equatable {
    public var standard: Double
    public var density: Double
    public var radius: Double
    public var offsetX: Double
    public var offsetY: Double

    public init(
        standard: Double = 1.0,
        density: Double = 0.5,
        radius: Double = 12.0,
        offsetX: Double = 0.0,
        offsetY: Double = 4.0
    ) {
        self.standard = standard
        self.density = density
        self.radius = radius
        self.offsetX = offsetX
        self.offsetY = offsetY
    }
}

/// Visual styling and server-side shader effects applied to managed windows.
public struct WindowEffectConfiguration: Sendable, Equatable {
    public var cornerRadius: Double?
    public var contentBlurRadius: Double?
    public var brightness: Float?
    public var shadowAndRim: WindowShadowRimConfig?

    public init(
        cornerRadius: Double? = nil,
        contentBlurRadius: Double? = nil,
        brightness: Float? = nil,
        shadowAndRim: WindowShadowRimConfig? = nil
    ) {
        self.cornerRadius = cornerRadius
        self.contentBlurRadius = contentBlurRadius
        self.brightness = brightness
        self.shadowAndRim = shadowAndRim
    }
}

// =============================================================================
// MARK: - Foreign Window Ownership Contract
// =============================================================================

/// Describes whether server-side window shading can be applied directly to a foreign window
/// or whether the compositor must fall back to OmniBlack's `HardwareBorderWindow` overlay rims.
public enum ForeignWindowOwnershipContract: Sendable, Equatable {
    /// Privileged connection holding `com.apple.private.skylight.universal-owner` (Bit 25 asserted).
    /// WindowServer directly executes transaction opcodes 0x69 (corner radius), 0x86 (content blur),
    /// and 0x04 (brightness) on cross-process client windows.
    case universalOwnerDirect

    /// Unprivileged connection, unentitled execution, or direct scanout layer requiring
    /// OmniBlack's dedicated `HardwareBorderWindow` overlay rim fallback.
    case overlayRimFallback(reason: String)
}

// =============================================================================
// MARK: - WindowEffectManager
// =============================================================================

/// Coordinates server-side window effects, corner radius clipping, content background blur,
/// window brightness modulation, and dynamic foreign-window ownership fallback routing.
public final class WindowEffectManager: @unchecked Sendable {

    public static let shared = WindowEffectManager()

    private let lock = NSLock()
    private var probedContracts: [UInt32: ForeignWindowOwnershipContract] = [:]
    private var connectionContractCache: [Int32: ForeignWindowOwnershipContract] = [:]

    /// Optional delegate or handler invoked when an effect requires overlay rim fallback.
    public var overlayRimFallbackProvider: (@Sendable (UInt32, WindowEffectConfiguration) -> Void)?

    public init() {}

    // MARK: - Capability & Contract Probing

    /// Probes whether foreign-window mutations are supported on the given connection and window.
    ///
    /// Evaluates:
    /// 1. Universal Owner elevation (`OmniBridge_IsUniversalOwner`).
    /// 2. Empirical trial transaction on target WID if specified.
    /// 3. Graceful fallback to `.overlayRimFallback` if rejected by WindowServer security barriers.
    public func probeOwnershipContract(
        connectionID: Int32 = OmniBridge_GetConnectionID(),
        targetWID: UInt32? = nil
    ) -> ForeignWindowOwnershipContract {
        lock.lock()
        if let wid = targetWID, let cached = probedContracts[wid] {
            lock.unlock()
            return cached
        }
        if targetWID == nil, let cached = connectionContractCache[connectionID] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let isUniversal = OmniBridge_IsUniversalOwner(connectionID)
        let contract: ForeignWindowOwnershipContract

        if !isUniversal {
            contract = .overlayRimFallback(reason: "Connection lacks com.apple.private.skylight.universal-owner entitlement (Bit 25)")
        } else if let wid = targetWID, wid > 0 {
            // Attempt an empirical trial transaction to verify foreign window rights
            let conn = WindowServerConnection(connectionID: connectionID)
            let trialResult: Void? = try? conn.withTransaction(synchronous: false) { txn in
                txn.setCornerRadius(wid: wid, radius: 0.0)
            }
            if trialResult != nil {
                contract = .universalOwnerDirect
            } else {
                contract = .overlayRimFallback(reason: "Foreign window \(wid) rejected direct transaction mutation")
            }
        } else {
            contract = .universalOwnerDirect
        }

        lock.lock()
        if let wid = targetWID {
            probedContracts[wid] = contract
        } else {
            connectionContractCache[connectionID] = contract
        }
        lock.unlock()

        return contract
    }

    /// Resets cached probe results to allow re-probing on connection changes.
    public func resetProbeCache() {
        lock.lock()
        probedContracts.removeAll()
        connectionContractCache.removeAll()
        lock.unlock()
    }

    // MARK: - Transaction Batch Mutators

    /// Applies window effects within an existing atomic `WindowTransactionContext`.
    public func applyEffects(
        to wid: UInt32,
        effects: WindowEffectConfiguration,
        in txn: inout WindowTransactionContext
    ) {
        if let corner = effects.cornerRadius {
            txn.setCornerRadius(wid: wid, radius: corner)
        }
        if let blur = effects.contentBlurRadius {
            txn.setContentBlurRadius(wid: wid, radius: blur)
        }
        if let brightness = effects.brightness {
            txn.setBrightness(wid: wid, brightness: brightness)
        }
    }

    /// Commits window effects immediately in a dedicated WindowServer transaction.
    @discardableResult
    public func applyEffectsDirect(
        to wid: UInt32,
        effects: WindowEffectConfiguration,
        connectionID: Int32 = OmniBridge_GetConnectionID(),
        synchronous: Bool = false
    ) -> Bool {
        let conn = WindowServerConnection(connectionID: connectionID)
        let result: Void? = try? conn.withTransaction(synchronous: synchronous) { txn in
            self.applyEffects(to: wid, effects: effects, in: &txn)
        }
        return result != nil
    }

    /// Applies effects with automatic capability probing and fallback to overlay rims.
    public func applyWithFallback(
        wid: UInt32,
        effects: WindowEffectConfiguration,
        connectionID: Int32 = OmniBridge_GetConnectionID()
    ) {
        let contract = probeOwnershipContract(connectionID: connectionID, targetWID: wid)
        switch contract {
        case .universalOwnerDirect:
            applyEffectsDirect(to: wid, effects: effects, connectionID: connectionID)
        case .overlayRimFallback:
            // Route to overlay rim fallback provider (e.g. HardwareBorderWindow)
            overlayRimFallbackProvider?(wid, effects)
        }

        // Apply drop shadow and rim parameters via direct IPC if configured
        if let shadow = effects.shadowAndRim {
            setShadowAndRim(wid: wid, config: shadow, connectionID: connectionID)
        }
    }

    // MARK: - Multi-Window Batch Operations & Shading

    /// Modifies brightness multipliers for an array of windows atomically via `SLSSetWindowListBrightness`.
    @discardableResult
    public func setListBrightness(
        wids: [UInt32],
        brightness: [Float],
        connectionID: Int32 = OmniBridge_GetConnectionID()
    ) -> Bool {
        guard !wids.isEmpty, wids.count == brightness.count else { return false }
        let count = UInt32(wids.count)
        let err = OmniBridge_SetWindowListBrightness(connectionID, wids, brightness, count)
        return err == .success
    }

    /// Configures server-side window drop-shadow and rim lighting parameters via `SLSSetWindowShadowAndRimParameters`.
    @discardableResult
    public func setShadowAndRim(
        wid: UInt32,
        config: WindowShadowRimConfig,
        connectionID: Int32 = OmniBridge_GetConnectionID()
    ) -> Bool {
        let err = OmniBridge_SetWindowShadowAndRimParameters(
            connectionID,
            wid,
            config.standard,
            config.density,
            config.radius,
            config.offsetX,
            config.offsetY
        )
        return err == .success
    }
}
