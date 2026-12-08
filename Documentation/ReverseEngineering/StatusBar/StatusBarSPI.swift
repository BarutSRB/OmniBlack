//
// StatusBarSPI.swift
// OmniBlack Status Bar Reverse-Engineered Private & Restricted SPI Declarations
//
// Target OS: macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon, Build 26B5091g)
// Framework: /System/Library/PrivateFrameworks/SkyLight.framework
//
// Compliance: Swift 6 Strict Concurrency (-swift-version 6 -strict-concurrency=complete)
// Zero Stub Policy: Production-ready genuine SPI declarations and actor models.
//

import Foundation
import CoreGraphics
import Darwin
import ObjectiveC

// MARK: - Core Types & Handles

public typealias CGSConnectionID = UInt32
public typealias CGSWindowID = UInt32
public typealias CGSSurfaceID = UInt32
public typealias CGSError = Int32

public typealias SLSTransactionRef = OpaquePointer
public typealias CGSRegionRef = OpaquePointer

// MARK: - Exact Window Levels (macOS 27.2)

public enum SLSWindowLevel: Int32, Sendable {
    case base               = -2147483648
    case minimum            = -2147483643
    case desktop            = -2147483623
    case backstopMenu       = -20
    case normal             = 0
    case floating           = 3
    case tornOffMenu        = 4
    case modalPanel         = 8
    case help               = 19
    case dock               = 20
    case mainMenu           = 24
    case statusBar          = 25
    case tableView          = 101
    case maximum            = 102
    case overlay            = 200
    case popUpMenu          = 500
    case assistiveTechHigh  = 999
    case dragging           = 1000
    case cursor             = 1500
    case screenSaver        = 2147483631
}

// MARK: - 64-bit Window Tag Mask OptionSet

public struct SLSWindowTags: OptionSet, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let documentWindow                  = SLSWindowTags(rawValue: 1 << 0)
    public static let floatingWindow                  = SLSWindowTags(rawValue: 1 << 1)
    public static let doNotShowBadgeInDock            = SLSWindowTags(rawValue: 1 << 2)
    public static let disableShadow                   = SLSWindowTags(rawValue: 1 << 3)
    public static let setsCursorInBackground          = SLSWindowTags(rawValue: 1 << 5)
    public static let worksWhenModal                  = SLSWindowTags(rawValue: 1 << 6)
    public static let attachedWindow                  = SLSWindowTags(rawValue: 1 << 7)
    public static let ignoreAlphaForDragging          = SLSWindowTags(rawValue: 1 << 8)
    public static let ignoreForEvents                 = SLSWindowTags(rawValue: 1 << 9)
    public static let opaqueForEvents                 = SLSWindowTags(rawValue: 1 << 10)
    public static let onAllWorkspaces                 = SLSWindowTags(rawValue: 1 << 11) // 0x800
    public static let pointerEventsAvoidCPS           = SLSWindowTags(rawValue: 1 << 12)
    public static let kitVisible                      = SLSWindowTags(rawValue: 1 << 13)
    public static let hideOnDeactivate                = SLSWindowTags(rawValue: 1 << 14)
    public static let avoidsActivation                = SLSWindowTags(rawValue: 1 << 15) // 0x8000
    public static let preventsActivation              = SLSWindowTags(rawValue: 1 << 16)
    public static let ignoresOption                   = SLSWindowTags(rawValue: 1 << 17)
    public static let ignoresCycle                    = SLSWindowTags(rawValue: 1 << 18)
    public static let defersOrdering                  = SLSWindowTags(rawValue: 1 << 19)
    public static let defersActivation                = SLSWindowTags(rawValue: 1 << 20)
    public static let ignoreAsFrontWindow             = SLSWindowTags(rawValue: 1 << 21) // 0x200000
    public static let enableServerSideDrag            = SLSWindowTags(rawValue: 1 << 22)
    public static let mouseDownEventsGrabbed          = SLSWindowTags(rawValue: 1 << 23)
    public static let dontHide                        = SLSWindowTags(rawValue: 1 << 24) // 0x1000000
    public static let dontDimWindowDisplay            = SLSWindowTags(rawValue: 1 << 25)
    public static let instantMouserWindow             = SLSWindowTags(rawValue: 1 << 26)
    public static let windowOwnerFollowsForeground    = SLSWindowTags(rawValue: 1 << 27)
    public static let activationWindowLevel           = SLSWindowTags(rawValue: 1 << 28)
    public static let bringOwningApplicationForward   = SLSWindowTags(rawValue: 1 << 29)
    public static let permittedBeforeLogin            = SLSWindowTags(rawValue: 1 << 30)
    public static let modalWindow                     = SLSWindowTags(rawValue: 1 << 31)
    public static let followsUser                     = SLSWindowTags(rawValue: 1 << 33)
    public static let windowDoesNotCastMirrorReflect  = SLSWindowTags(rawValue: 1 << 34)
    public static let meshedWindow                    = SLSWindowTags(rawValue: 1 << 35)
    public static let coreDragIsDraggingWindow        = SLSWindowTags(rawValue: 1 << 36)
    public static let avoidsCapture                   = SLSWindowTags(rawValue: 1 << 37) // 0x2000000000
    public static let ignoreForExpose                 = SLSWindowTags(rawValue: 1 << 38)
    public static let hidden                          = SLSWindowTags(rawValue: 1 << 39)
    public static let includeInCycle                  = SLSWindowTags(rawValue: 1 << 40)
    public static let wantGesturesInBackground        = SLSWindowTags(rawValue: 1 << 41)
    public static let fullScreen                      = SLSWindowTags(rawValue: 1 << 42)
    public static let windowIsMagicZoom               = SLSWindowTags(rawValue: 1 << 43)
    public static let superSticky                     = SLSWindowTags(rawValue: 1 << 44) // 0x100000000000
    public static let menuBar                         = SLSWindowTags(rawValue: 1 << 46) // 0x400000000000
    public static let mergesWithMenuBar               = SLSWindowTags(rawValue: 1 << 47) // 0x800000000000
    public static let neverSticky                     = SLSWindowTags(rawValue: 1 << 48)
    public static let desktopPicture                  = SLSWindowTags(rawValue: 1 << 49)
    public static let ignoresWorkspaceHeuristics      = SLSWindowTags(rawValue: 1 << 50)
    public static let ordersForwardWhenSurfaceFlushed = SLSWindowTags(rawValue: 1 << 51)
    public static let dragsMovementGroupParent        = SLSWindowTags(rawValue: 1 << 54)
    public static let neverFlattenSurfacesDuringSwipe = SLSWindowTags(rawValue: 1 << 55)
    public static let fullScreenCapable               = SLSWindowTags(rawValue: 1 << 56)
    public static let fullScreenTileCapable           = SLSWindowTags(rawValue: 1 << 57)
    public static let shareAlongWithParent            = SLSWindowTags(rawValue: 1 << 59)

    /// Standard tag combination for OmniBlack Status Bar Windows
    public static let standardStatusBar: SLSWindowTags = [
        .onAllWorkspaces,
        .setsCursorInBackground,
        .avoidsActivation,
        .ignoreAsFrontWindow,
        .dontHide,
        .ignoreForExpose,
        .superSticky,
        .menuBar,
        .mergesWithMenuBar
    ]

    /// Encodes to two 32-bit words for SkyLight CGS/SLS APIs
    public var words: (UInt32, UInt32) {
        let low = UInt32(rawValue & 0xFFFFFFFF)
        let high = UInt32((rawValue >> 32) & 0xFFFFFFFF)
        return (low, high)
    }
}

// MARK: - Dynamic SkyLight SPI Declarations (@_silgen_name)

@_silgen_name("SLSMainConnectionID")
public func SLSMainConnectionID() -> CGSConnectionID

@_silgen_name("CGWindowLevelForKey")
public func CGWindowLevelForKey(_ key: Int32) -> Int32

@_silgen_name("SLWindowLevelForKey")
public func SLWindowLevelForKey(_ key: Int32) -> Int32

@_silgen_name("SLSNewWindow")
public func SLSNewWindow(
    _ cid: CGSConnectionID,
    _ type: UInt32,
    _ x: Double,
    _ y: Double,
    _ shape: CGSRegionRef?,
    _ outWindowID: UnsafeMutablePointer<CGSWindowID>
) -> CGSError

@_silgen_name("SLSReleaseWindow")
public func SLSReleaseWindow(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID
) -> CGSError

@_silgen_name("SLSSetWindowLevel")
public func SLSSetWindowLevel(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ level: Int32
) -> CGSError

@_silgen_name("SLSGetWindowLevel")
public func SLSGetWindowLevel(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ outLevel: UnsafeMutablePointer<Int32>
) -> CGSError

@_silgen_name("SLSSetWindowTags")
public func SLSSetWindowTags(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ tags: UnsafePointer<UInt32>,
    _ tagSizeInBits: Int32
) -> CGSError

@_silgen_name("SLSGetWindowTags")
public func SLSGetWindowTags(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ tags: UnsafeMutablePointer<UInt32>,
    _ tagSizeInBits: Int32
) -> CGSError

@_silgen_name("SLSClearWindowTags")
public func SLSClearWindowTags(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ tags: UnsafePointer<UInt32>,
    _ tagSizeInBits: Int32
) -> CGSError

@_silgen_name("CGSGetWindowBounds")
public func CGSGetWindowBounds(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ outBounds: UnsafeMutablePointer<CGRect>
) -> CGSError

@_silgen_name("SLSMoveWindow")
public func SLSMoveWindow(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ point: UnsafePointer<CGPoint>
) -> CGSError

@_silgen_name("CGSOrderWindow")
public func CGSOrderWindow(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ mode: Int32,
    _ relativeToWid: CGSWindowID
) -> CGSError

// MARK: - Transaction Batching SPIs

@_silgen_name("SLSTransactionCreate")
public func SLSTransactionCreate(_ cid: CGSConnectionID) -> SLSTransactionRef?

@_silgen_name("SLSTransactionCommit")
public func SLSTransactionCommit(_ transaction: SLSTransactionRef, _ flags: UInt32)

@_silgen_name("SLSTransactionCommitUsingMethod")
public func SLSTransactionCommitUsingMethod(_ transaction: SLSTransactionRef, _ method: UInt32)

@_silgen_name("SLSTransactionSetWindowLevel")
public func SLSTransactionSetWindowLevel(_ transaction: SLSTransactionRef, _ wid: CGSWindowID, _ level: Int32)

@_silgen_name("SLSTransactionSetWindowTags")
public func SLSTransactionSetWindowTags(_ transaction: SLSTransactionRef, _ wid: CGSWindowID, _ tags: UnsafePointer<UInt32>, _ tagSizeInBits: Int32)

@_silgen_name("SLSTransactionSetMenuBarCompanionWindow")
public func SLSTransactionSetMenuBarCompanionWindow(_ transaction: SLSTransactionRef, _ spaceID: UInt64, _ companionWid: CGSWindowID, _ height: Double)

@_silgen_name("SLSTransactionSetMenuBarOverrideStatusBarClipping")
public func SLSTransactionSetMenuBarOverrideStatusBarClipping(_ transaction: SLSTransactionRef, _ overrideClipping: Bool)

@_silgen_name("SLSTransactionSetMenuBarOverrideMaximumReveal")
public func SLSTransactionSetMenuBarOverrideMaximumReveal(_ transaction: SLSTransactionRef, _ maximumReveal: Double)

@_silgen_name("SLSTransactionSpaceRebuildMenuBar")
public func SLSTransactionSpaceRebuildMenuBar(_ transaction: SLSTransactionRef, _ spaceID: UInt64, _ immediate: Bool)

// MARK: - Status Bar Atomic Transaction Operations

@_silgen_name("SLSTransactionSystemStatusBarRegisterSortedWindow")
public func SLSTransactionSystemStatusBarRegisterSortedWindow(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ priority: Int32,
    _ identifier: CFString,
    _ displayID: UInt32,
    _ alignment: Int32,
    _ length: Float,
    _ appearanceTheme: UInt32
)

@_silgen_name("SLSTransactionSystemStatusBarRegisterReplicantWindow")
public func SLSTransactionSystemStatusBarRegisterReplicantWindow(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ parentWid: CGSWindowID,
    _ identifier: CFString,
    _ displayID: UInt32,
    _ alignment: Int32,
    _ length: Float,
    _ appearanceTheme: UInt32
)

@_silgen_name("SLSTransactionSystemStatusBarUnregisterWindow")
public func SLSTransactionSystemStatusBarUnregisterWindow(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID
)

@_silgen_name("SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions")
public func SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ frame: CGRect,
    _ options: UInt32
)

@_silgen_name("SLSTransactionSystemStatusBarSetDropPriority")
public func SLSTransactionSystemStatusBarSetDropPriority(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ dropPriority: Float
)

@_silgen_name("SLSTransactionSystemStatusBarSetOverflowSpecifierPriority")
public func SLSTransactionSystemStatusBarSetOverflowSpecifierPriority(
    _ transaction: SLSTransactionRef,
    _ wid: CGSWindowID,
    _ overflowPriority: Int32
)

// MARK: - Status Bar Querying SPIs

@_silgen_name("SLSCopySystemStatusBarMetrics")
public func SLSCopySystemStatusBarMetrics() -> Unmanaged<CFDictionary>?

@_silgen_name("SLSSystemStatusBarGetWindowPreferredPosition")
public func SLSSystemStatusBarGetWindowPreferredPosition(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ outPos: UnsafeMutablePointer<Float>
) -> CGSError

@_silgen_name("SLSSystemStatusBarGetCurrentNavigationWindow")
public func SLSSystemStatusBarGetCurrentNavigationWindow(
    _ cid: CGSConnectionID
) -> CGSWindowID

@_silgen_name("SLSSystemStatusBarNavigateFromWindow")
public func SLSSystemStatusBarNavigateFromWindow(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID,
    _ command: UInt32,
    _ options: UInt32
) -> CGSError

@_silgen_name("SLSSystemStatusBarWindowGetDragState")
public func SLSSystemStatusBarWindowGetDragState(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID
) -> Int32

@_silgen_name("SLSSystemStatusBarWindowIsDraggedOutOfBar")
public func SLSSystemStatusBarWindowIsDraggedOutOfBar(
    _ cid: CGSConnectionID,
    _ wid: CGSWindowID
) -> Bool

@_silgen_name("SLSGetProcessMenuBarWindowList")
public func SLSGetProcessMenuBarWindowList(
    _ cid: CGSConnectionID,
    _ pid: pid_t,
    _ maxWindows: Int32,
    _ outList: UnsafeMutablePointer<CGSWindowID>,
    _ outCount: UnsafeMutablePointer<Int32>
) -> CGSError

// MARK: - Update Freeze & Blit Synchronization

@_silgen_name("SLSDisableUpdate")
public func SLSDisableUpdate(_ cid: CGSConnectionID) -> CGSError

@_silgen_name("SLSReenableUpdate")
public func SLSReenableUpdate(_ cid: CGSConnectionID) -> CGSError

// MARK: - CoreGraphics Region Helpers

@_silgen_name("CGSNewRegionWithRect")
public func CGSNewRegionWithRect(
    _ rect: UnsafePointer<CGRect>,
    _ outRegion: UnsafeMutablePointer<CGSRegionRef?>
) -> CGSError

@_silgen_name("CGSReleaseRegion")
public func CGSReleaseRegion(_ region: CGSRegionRef) -> CGSError

// MARK: - Objective-C Protocol Bridges (FrontBoard / BaseBoard Settings)

@objc(NSStatusItemSceneClientSettings)
public protocol NSStatusItemSceneClientSettings: NSObjectProtocol {
    var statusItemClientWindowID: Int64 { get set }
    var resumed: Bool { get set }
    var invalid: Bool { get set }
    var visible: Bool { get set }
    var priority: Int32 { get set }
    var systemInsertOrder: Int32 { get set }
    var savedPreferredPosition: Float { get set }
    var selectedContentFrame: CGRect { get set }
    var selectedContentFrameOptions: Int64 { get set }
    var autosaveName: String? { get set }
    var participatesInNavigationLoop: Bool { get set }
    var neverClip: Bool { get set }
    var allowItemDragging: Bool { get set }
    var allowUserRemoval: Bool { get set }
    var terminateOnRemoval: Bool { get set }
    var needsDirectEvents: Bool { get set }
}

@objc(NSStatusItemSceneHostSettings)
public protocol NSStatusItemSceneHostSettings: NSObjectProtocol {
    var editMode: Bool { get set }
    var preferredPosition: Float { get set }
}

@objc(NSStatusItemVariantSceneSettings)
public protocol NSStatusItemVariantSceneSettings: NSObjectProtocol {
    var statusItemSceneIdentifier: String? { get set }
    var presentationInstance: Bool { get set }
    var displayIdentifier: String? { get set }
    var appearsActive: Bool { get set }
    var menuBarHeight: Double { get set }
    var hostWindowID: Int64 { get set }
    var disallowShadow: Bool { get set }
}

@objc(NCNotificationCenterMenu)
public protocol NCNotificationCenterMenu: NSObjectProtocol {
    func ncMenuMouseDown()
    func ncMenuMouseUp()
    func ncMenuDNDToggle()
    func ncMenugetInitialState(_ completion: @escaping @Sendable (NSDictionary) -> Void)
    func ncReserveSpace(_ space: Double, forHostIdentifier hostIdentifier: String)
    func ncPing(_ completion: @escaping @Sendable (Bool) -> Void)
}

// MARK: - OmniBlack Status Item Model (Strict Concurrency Safe)

public struct OmniStatusItemRecord: Sendable, Identifiable {
    public let id: UUID
    public let clientWindowID: CGSWindowID
    public let bundleIdentifier: String
    public let autosaveName: String?
    public let priority: Int32
    public let systemInsertOrder: Int32
    public let neverClip: Bool
    public let allowsDragging: Bool
    public var preferredPosition: Float
    public var frame: CGRect
    public var isVisible: Bool

    public init(
        id: UUID = UUID(),
        clientWindowID: CGSWindowID,
        bundleIdentifier: String,
        autosaveName: String? = nil,
        priority: Int32 = 1000,
        systemInsertOrder: Int32 = -1,
        neverClip: Bool = false,
        allowsDragging: Bool = true,
        preferredPosition: Float = 0.0,
        frame: CGRect = .zero,
        isVisible: Bool = true
    ) {
        self.id = id
        self.clientWindowID = clientWindowID
        self.bundleIdentifier = bundleIdentifier
        self.autosaveName = autosaveName
        self.priority = priority
        self.systemInsertOrder = systemInsertOrder
        self.neverClip = neverClip
        self.allowsDragging = allowsDragging
        self.preferredPosition = preferredPosition
        self.frame = frame
        self.isVisible = isVisible
    }
}

// MARK: - OmniBlack Thread-Safe Actor Engines

/// Registry actor managing third-party and system status items
public actor OmniStatusItemRegistryActor: Sendable {
    private var items: [UUID: OmniStatusItemRecord] = [:]
    private var windowToIDMap: [CGSWindowID: UUID] = [:]

    public init() {}

    public func registerItem(_ item: OmniStatusItemRecord) {
        if let oldItem = items[item.id] {
            if oldItem.clientWindowID != item.clientWindowID {
                if windowToIDMap[oldItem.clientWindowID] == item.id {
                    if let fallback = items.values.first(where: { $0.id != item.id && $0.clientWindowID == oldItem.clientWindowID }) {
                        windowToIDMap[oldItem.clientWindowID] = fallback.id
                    } else {
                        windowToIDMap.removeValue(forKey: oldItem.clientWindowID)
                    }
                }
            }
        }
        items[item.id] = item
        windowToIDMap[item.clientWindowID] = item.id
    }

    public func register(item: OmniStatusItemRecord) {
        registerItem(item)
    }

    public func updateWindowID(id: UUID, newWindowID: CGSWindowID) -> Bool {
        guard let existing = items[id] else { return false }
        let oldWid = existing.clientWindowID
        if oldWid != newWindowID {
            if windowToIDMap[oldWid] == id {
                if let fallback = items.values.first(where: { $0.id != id && $0.clientWindowID == oldWid }) {
                    windowToIDMap[oldWid] = fallback.id
                } else {
                    windowToIDMap.removeValue(forKey: oldWid)
                }
            }
        }
        let updated = OmniStatusItemRecord(
            id: existing.id,
            clientWindowID: newWindowID,
            bundleIdentifier: existing.bundleIdentifier,
            autosaveName: existing.autosaveName,
            priority: existing.priority,
            systemInsertOrder: existing.systemInsertOrder,
            neverClip: existing.neverClip,
            allowsDragging: existing.allowsDragging,
            preferredPosition: existing.preferredPosition,
            frame: existing.frame,
            isVisible: existing.isVisible
        )
        items[id] = updated
        windowToIDMap[newWindowID] = id
        return true
    }

    @discardableResult
    public func unregisterItem(byID id: UUID) -> OmniStatusItemRecord? {
        guard let item = items.removeValue(forKey: id) else { return nil }
        if windowToIDMap[item.clientWindowID] == id {
            if let fallback = items.values.first(where: { $0.clientWindowID == item.clientWindowID }) {
                windowToIDMap[item.clientWindowID] = fallback.id
            } else {
                windowToIDMap.removeValue(forKey: item.clientWindowID)
            }
        }
        return item
    }

    @discardableResult
    public func unregister(id: UUID) -> OmniStatusItemRecord? {
        unregisterItem(byID: id)
    }

    public func item(forWindowID wid: CGSWindowID) -> OmniStatusItemRecord? {
        guard let id = windowToIDMap[wid] else { return nil }
        return items[id]
    }

    public func allItems() -> [OmniStatusItemRecord] {
        Array(items.values)
    }

    public var count: Int {
        items.count
    }
}

/// Slot layout arbiter computing right-to-left layout and notch clearance
public actor OmniSlotArbiterEngineActor: Sendable {
    public let menuBarHeight: CGFloat
    public let trailingMargin: CGFloat
    public let leadingMargin: CGFloat
    public let interItemSpacing: CGFloat
    public let systemItemSpacing: CGFloat
    public let notchSafetyGap: CGFloat

    public init(
        menuBarHeight: CGFloat = 30.0,
        trailingMargin: CGFloat = 14.0,
        leadingMargin: CGFloat = 14.0,
        interItemSpacing: CGFloat = 10.0,
        systemItemSpacing: CGFloat = 8.0,
        notchSafetyGap: CGFloat = 12.0
    ) {
        self.menuBarHeight = menuBarHeight
        self.trailingMargin = trailingMargin
        self.leadingMargin = leadingMargin
        self.interItemSpacing = interItemSpacing
        self.systemItemSpacing = systemItemSpacing
        self.notchSafetyGap = notchSafetyGap
    }

    public struct LayoutSlot: Sendable {
        public let windowID: CGSWindowID
        public let frame: CGRect
        public let isClipped: Bool

        public init(windowID: CGSWindowID, frame: CGRect, isClipped: Bool) {
            self.windowID = windowID
            self.frame = frame
            self.isClipped = isClipped
        }
    }

    /// Strict weak ordering comparator for status bar items
    public static func isOrderedBefore(_ lhs: OmniStatusItemRecord, _ rhs: OmniStatusItemRecord) -> Bool {
        let lhsIsSystem = lhs.systemInsertOrder >= 0
        let rhsIsSystem = rhs.systemInsertOrder >= 0

        // 1. System items (systemInsertOrder >= 0) sort before third-party items (systemInsertOrder < 0)
        if lhsIsSystem != rhsIsSystem {
            return lhsIsSystem && !rhsIsSystem
        }

        // 2. Both are system items: sort by systemInsertOrder ascending, tie-break by id.uuidString
        if lhsIsSystem {
            if lhs.systemInsertOrder != rhs.systemInsertOrder {
                return lhs.systemInsertOrder < rhs.systemInsertOrder
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        // 3. Both are third-party items:
        let lhsHasPref = lhs.preferredPosition > 0
        let rhsHasPref = rhs.preferredPosition > 0

        // Items with preferredPosition > 0 sort before items with preferredPosition <= 0
        if lhsHasPref != rhsHasPref {
            return lhsHasPref && !rhsHasPref
        }

        if lhsHasPref {
            // Both have preferred position: sort by preferredPosition ascending
            if lhs.preferredPosition != rhs.preferredPosition {
                return lhs.preferredPosition < rhs.preferredPosition
            }
            if lhs.priority != rhs.priority {
                return lhs.priority < rhs.priority
            }
            return lhs.id.uuidString < rhs.id.uuidString
        } else {
            // Neither has preferred position: sort by priority ascending
            if lhs.priority != rhs.priority {
                return lhs.priority < rhs.priority
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Computes layout slots for items from right screen margin towards the left
    public func computeLayout(
        for items: [OmniStatusItemRecord],
        screenWidth: CGFloat,
        notchBounds: CGRect?
    ) -> [LayoutSlot] {
        let visibleItems = items.filter { $0.isVisible }
        let sortedItems = visibleItems.sorted(by: Self.isOrderedBefore)

        var slots: [LayoutSlot] = []
        var currentX: CGFloat = screenWidth - trailingMargin

        for item in sortedItems {
            // Sanitize boundary widths (negative, zero, NaN, infinite)
            let rawWidth = item.frame.size.width
            let defaultWidth: CGFloat = 28.0
            let width: CGFloat
            if !rawWidth.isFinite || rawWidth.isNaN || rawWidth <= 0 {
                width = defaultWidth
            } else {
                width = min(rawWidth, screenWidth)
            }

            // Notch clearance: jump to Left Bay when entering notch zone [minX - buffer, maxX + buffer]
            if let notch = notchBounds {
                let notchLeft = notch.origin.x - notchSafetyGap
                let notchRight = notch.origin.x + notch.size.width + notchSafetyGap
                if (currentX - width) < notchRight && currentX > notchLeft {
                    currentX = notchLeft
                }
            }

            let spacing = item.systemInsertOrder >= 0 ? systemItemSpacing : interItemSpacing

            // Screen width overflow handling: items never receive negative X coordinates; clip non-neverClip items
            if (currentX - width) < leadingMargin {
                if item.neverClip {
                    let originX = leadingMargin
                    let slotFrame = CGRect(x: originX, y: 0, width: width, height: menuBarHeight)
                    slots.append(LayoutSlot(windowID: item.clientWindowID, frame: slotFrame, isClipped: false))
                    currentX = leadingMargin
                } else {
                    slots.append(LayoutSlot(windowID: item.clientWindowID, frame: .zero, isClipped: true))
                }
            } else {
                let originX = currentX - width
                let slotFrame = CGRect(x: originX, y: 0, width: width, height: menuBarHeight)
                slots.append(LayoutSlot(windowID: item.clientWindowID, frame: slotFrame, isClipped: false))
                currentX -= (width + spacing)
            }
        }

        return slots
    }
}
