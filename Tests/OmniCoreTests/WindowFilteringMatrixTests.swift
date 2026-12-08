import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone 4: Window Filtering Matrix & Coordinate Tests")
struct WindowFilteringMatrixTests {

    private let myPID: pid_t = 9999

    private func makeMetadata(
        wid: WindowID = 100,
        pid: pid_t = 5000,
        layer: Int32 = 0,
        width: CGFloat = 800,
        height: CGFloat = 600,
        owner: String = "TestApp",
        title: String? = "Test Window",
        alpha: Double = 1.0
    ) -> RawWindowMetadata {
        RawWindowMetadata(
            wid: wid,
            pid: pid,
            layer: layer,
            bounds: CGRect(x: 100, y: 100, width: width, height: height),
            ownerName: owner,
            title: title,
            alpha: alpha,
            isOnscreen: true
        )
    }

    // MARK: - Layer 1: Window Layer / Level Check

    @Test("Filter Layer 1: Normal window layer (0) passes to next layer")
    func testLayer1Normal() {
        let matrix = WindowFilterMatrix(selfPID: myPID)
        let meta = makeMetadata(layer: 0)
        let decision = matrix.evaluate(metadata: meta)
        #expect(decision == .tile)
        #expect(decision.isManageable == true)
        #expect(decision.isTiled == true)
        #expect(decision.isFloating == false)
    }

    @Test("Filter Layer 1: Non-zero layers (desktop, panels, dock, menubar) are excluded")
    func testLayer1Exclusions() {
        let matrix = WindowFilterMatrix(selfPID: myPID)
        let nonZeroLayers: [(layer: Int32, name: String)] = [
            (-100, "Desktop Layer"),
            (-1, "Background Wallpaper"),
            (3, "Floating Utility Panel"),
            (8, "Modal Sheet Layer"),
            (20, "Apple Dock Layer"),
            (24, "Status Bar Layer"),
            (25, "System Menu Bar Layer"),
            (100, "Lock Screen Layer")
        ]

        for item in nonZeroLayers {
            let meta = makeMetadata(layer: item.layer)
            let decision = matrix.evaluate(metadata: meta)
            #expect(decision == .exclude(reason: .invalidLayer), "Layer \(item.name) (\(item.layer)) must be excluded")
            #expect(decision.isManageable == false)
        }
    }

    // MARK: - Layer 2: Self-PID Exclusion

    @Test("Filter Layer 2: Window owned by current daemon process is excluded")
    func testLayer2SelfPIDExclusion() {
        let matrix = WindowFilterMatrix(selfPID: myPID)
        let meta = makeMetadata(pid: myPID, owner: "omniblackd")
        let decision = matrix.evaluate(metadata: meta)
        #expect(decision == .exclude(reason: .selfProcess))
        #expect(decision.isManageable == false)
    }

    @Test("Filter Layer 2: Foreign PID passes self-PID check")
    func testLayer2ForeignPID() {
        let matrix = WindowFilterMatrix(selfPID: myPID)
        let meta = makeMetadata(pid: 12345, owner: "Terminal")
        let decision = matrix.evaluate(metadata: meta)
        #expect(decision == .tile)
    }

    // MARK: - Layer 3: System Daemon & Agent Blacklist

    @Test("Filter Layer 3: Blacklisted macOS system daemons are excluded")
    func testLayer3SystemDaemonBlacklist() {
        let matrix = WindowFilterMatrix(selfPID: myPID)
        let blacklistedNames = [
            "Window Server",
            "Dock",
            "SystemUIServer",
            "ControlCenter",
            "NotificationCenter",
            "Spotlight",
            "Siri",
            "Wallpaper",
            "TextInputMenuAgent",
            "loginwindow",
            "AirPlay",
            "talagent",
            "ShortcutsEvents"
        ]

        for daemon in blacklistedNames {
            let meta = makeMetadata(owner: daemon)
            let decision = matrix.evaluate(metadata: meta)
            #expect(decision == .exclude(reason: .systemAgent), "Daemon \(daemon) must be excluded")
            #expect(decision.isManageable == false)
        }

        // Standard user applications pass
        let userApps = ["iTerm2", "Google Chrome", "Safari", "Code", "Alacritty", "Slack", "Notes", "Finder"]
        for app in userApps {
            let meta = makeMetadata(owner: app)
            #expect(matrix.evaluate(metadata: meta) == .tile, "App \(app) must pass")
        }
    }

    @Test("Filter Layer 3: System daemons identified by bundle ID are excluded")
    func testLayer3BundleIDs() {
        let matrix = WindowFilterMatrix(selfPID: myPID)
        let blacklistedBundleIDs = [
            "com.apple.dock", "com.apple.WindowManager", "com.apple.controlcenter",
            "com.apple.notificationcenterui", "com.apple.Spotlight",
            "com.apple.systemuiserver", "com.apple.wallpaper", "com.apple.loginwindow",
            "com.apple.AirPlayUIAgent", "com.apple.talagent", "com.apple.ShortcutsEvents"
        ]

        for bid in blacklistedBundleIDs {
            let meta = makeMetadata(owner: "GenericDaemon")
            let decision = matrix.evaluate(metadata: meta, bundleID: bid)
            #expect(decision == .exclude(reason: .systemAgent), "Bundle ID \(bid) must be excluded")
        }
    }

    // MARK: - Layer 4: Geometry & Alpha Sanity

    @Test("Filter Layer 4: Dimensions below 100x100 are excluded as degenerate")
    func testLayer4DegenerateGeometry() {
        let matrix = WindowFilterMatrix(selfPID: myPID)

        #expect(matrix.evaluate(metadata: makeMetadata(width: 99, height: 500)) == .exclude(reason: .degenerateGeometry))
        #expect(matrix.evaluate(metadata: makeMetadata(width: 500, height: 99)) == .exclude(reason: .degenerateGeometry))
        #expect(matrix.evaluate(metadata: makeMetadata(width: 0, height: 0)) == .exclude(reason: .degenerateGeometry))
        #expect(matrix.evaluate(metadata: makeMetadata(width: 100, height: 100)) == .tile)
    }

    @Test("Filter Layer 4: Alpha transparency below 0.1 is excluded")
    func testLayer4AlphaSanity() {
        let matrix = WindowFilterMatrix(selfPID: myPID)

        #expect(matrix.evaluate(metadata: makeMetadata(alpha: 0.05)) == .exclude(reason: .transparentAlpha))
        #expect(matrix.evaluate(metadata: makeMetadata(alpha: 0.0)) == .exclude(reason: .transparentAlpha))
        #expect(matrix.evaluate(metadata: makeMetadata(alpha: 0.1)) == .tile)
        #expect(matrix.evaluate(metadata: makeMetadata(alpha: 0.8)) == .tile)
    }

    // MARK: - Layer 5: Bundle ID Exclusions (Floating)

    @Test("Filter Layer 5: Known utility bundle IDs are marked floating")
    func testLayer5FloatingBundleIDs() {
        let matrix = WindowFilterMatrix(selfPID: myPID)
        let floatingBundleIDs = [
            "com.apple.systempreferences",
            "com.apple.Settings",
            "com.apple.archiveutility",
            "com.apple.keychainaccess",
            "com.apple.Keychain-Access",
            "com.1password.1password",
            "com.agilebits.onepassword7"
        ]

        for bid in floatingBundleIDs {
            let meta = makeMetadata(owner: "UtilityApp")
            let decision = matrix.evaluate(metadata: meta, bundleID: bid)
            #expect(decision == .float(reason: .bundleExcluded), "Bundle ID \(bid) must float")
            #expect(decision.isManageable == true)
            #expect(decision.isTiled == false)
            #expect(decision.isFloating == true)
        }

        // Standard user apps are tiled
        let normalMeta = makeMetadata(owner: "Chrome")
        let decision = matrix.evaluate(metadata: normalMeta, bundleID: "com.google.Chrome")
        #expect(decision == .tile)
    }

    // MARK: - Layer 6: Accessibility AXSubrole Inspection

    @Test("Filter Layer 6: Dialogs, sheets, and floating windows are marked floating")
    func testLayer6AXSubroles() {
        let matrix = WindowFilterMatrix(selfPID: myPID)
        let meta = makeMetadata(owner: "TextEdit")

        #expect(matrix.evaluate(metadata: meta, axSubrole: "AXDialog") == .float(reason: .axDialogOrSheet))
        #expect(matrix.evaluate(metadata: meta, axSubrole: "AXSystemDialog") == .float(reason: .axDialogOrSheet))
        #expect(matrix.evaluate(metadata: meta, axSubrole: "AXFloatingWindow") == .float(reason: .axFloatingWindow))
        #expect(matrix.evaluate(metadata: meta, axRole: "AXSheet") == .float(reason: .axDialogOrSheet))

        // Standard window subrole is tiled
        #expect(matrix.evaluate(metadata: meta, axSubrole: "AXStandardWindow") == .tile)
    }

    // MARK: - WindowFilterEngine Static Helper Tests

    @Test("WindowFilterEngine: Static evaluation matches matrix evaluation")
    func testWindowFilterEngineStatic() {
        let decision = WindowFilterEngine.evaluate(
            layer: 0,
            ownerPID: 5000,
            selfPID: myPID,
            ownerName: "Code",
            bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
            alpha: 1.0,
            bundleID: "com.microsoft.VSCode"
        )
        #expect(decision == .tile)

        let selfDec = WindowFilterEngine.evaluate(
            layer: 0,
            ownerPID: myPID,
            selfPID: myPID,
            ownerName: "omniblackd",
            bounds: CGRect(x: 0, y: 0, width: 800, height: 600)
        )
        #expect(selfDec == .exclude(reason: .selfProcess))
    }

    // MARK: - WindowDiscoveryParser & Dictionary Tests

    @Test("WindowDiscoveryParser: Valid CoreGraphics dictionary parsing")
    func testValidCGWindowDictionaryParsing() {
        let boundsRect = CGRect(x: 150, y: 250, width: 1024, height: 768)
        let rawDict: [String: Any] = [
            kCGWindowNumber as String: UInt32(1042),
            kCGWindowOwnerPID as String: Int32(4096),
            kCGWindowLayer as String: Int32(0),
            kCGWindowBounds as String: boundsRect.dictionaryRepresentation,
            kCGWindowOwnerName as String: "Alacritty",
            kCGWindowName as String: "tmux - omniblackd",
            kCGWindowAlpha as String: Double(0.95),
            kCGWindowIsOnscreen as String: true
        ]

        let item = WindowDiscoveryParser.parse(dictionary: rawDict)
        #expect(item != nil)
        #expect(item?.windowID == 1042)
        #expect(item?.wid == 1042)
        #expect(item?.ownerPID == 4096)
        #expect(item?.pid == 4096)
        #expect(item?.layer == 0)
        #expect(item?.bounds == boundsRect)
        #expect(item?.ownerName == "Alacritty")
        #expect(item?.windowName == "tmux - omniblackd")
        #expect(item?.alpha == 0.95)
        #expect(item?.isOnScreen == true)
    }

    @Test("WindowDiscoveryParser: Missing required keys returns nil")
    func testMalformedCGWindowDictionaryParsing() {
        let noWID: [String: Any] = [
            kCGWindowOwnerPID as String: 100,
            kCGWindowLayer as String: 0,
            kCGWindowBounds as String: CGRect(x: 0, y: 0, width: 100, height: 100).dictionaryRepresentation
        ]
        #expect(WindowDiscoveryParser.parse(dictionary: noWID) == nil)

        let noBounds: [String: Any] = [
            kCGWindowNumber as String: 101,
            kCGWindowOwnerPID as String: 100,
            kCGWindowLayer as String: 0
        ]
        #expect(WindowDiscoveryParser.parse(dictionary: noBounds) == nil)
    }

    // MARK: - Quartz Coordinate Tests & Usable Area

    @Test("Quartz Coordinates: Top-left origin and usable screen calculation")
    func testQuartzTilingAreaCalculation() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)

        let withStatusBar = LiveWindowManager.calculateUsableTilingArea(
            displayBounds: screen,
            hasStatusBar: true,
            statusBarHeight: 32.0,
            menuBarHeight: 25.0
        )
        #expect(withStatusBar.origin.x == 0)
        #expect(withStatusBar.origin.y == 32.0)
        #expect(withStatusBar.width == 2560)
        #expect(withStatusBar.height == 1408.0)

        let withMenuBar = LiveWindowManager.calculateUsableTilingArea(
            displayBounds: screen,
            hasStatusBar: false,
            statusBarHeight: 32.0,
            menuBarHeight: 25.0
        )
        #expect(withMenuBar.origin.x == 0)
        #expect(withMenuBar.origin.y == 25.0)
        #expect(withMenuBar.width == 2560)
        #expect(withMenuBar.height == 1415.0)
    }

    @Test("Display Mapping: Target display ID resolved from Quartz point")
    func testMultiDisplayBoundaryResolution() {
        let displays: [CGDirectDisplayID: CGRect] = [
            1: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            2: CGRect(x: 1920, y: 0, width: 2560, height: 1440)
        ]

        #expect(WindowDiscoveryParser.targetDisplayID(for: CGPoint(x: 500, y: 500), displays: displays) == 1)
        #expect(WindowDiscoveryParser.targetDisplayID(for: CGPoint(x: 2500, y: 700), displays: displays) == 2)
        #expect(WindowDiscoveryParser.targetDisplayID(for: CGPoint(x: 1915, y: 500), displays: displays) == 1)
        #expect(WindowDiscoveryParser.targetDisplayID(for: CGPoint(x: 1925, y: 500), displays: displays) == 2)
    }
}
