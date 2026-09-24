import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Tier 1: Core Plumbing & Disconnected Fixes Tests")
struct Tier1CorePlumbingTests {

    private func makeRawDict(
        wid: UInt32,
        pid: Int32 = 1000,
        layer: Int32 = 0,
        bounds: CGRect = CGRect(x: 100, y: 100, width: 800, height: 600),
        owner: String = "TestApp",
        alpha: Double = 1.0
    ) -> [String: Any] {
        [
            kCGWindowNumber as String: wid,
            kCGWindowOwnerPID as String: pid,
            kCGWindowLayer as String: layer,
            kCGWindowBounds as String: bounds.dictionaryRepresentation,
            kCGWindowOwnerName as String: owner,
            kCGWindowAlpha as String: alpha,
            kCGWindowIsOnscreen as String: true
        ]
    }

    // =========================================================================
    // MARK: - 1. Shared RibbonSwipeCoordinator & Compositor / Gesture Engine
    // =========================================================================

    @Test("Tier 1.1: CompositorAnimationLoop steps shared RibbonSwipeCoordinator and applies offset when active")
    func testCompositorLoopRibbonSteppingAndOffset() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let ribbonCoordinator = RibbonSwipeCoordinator(
            initialOffset: 0.0,
            activeColumn: 0,
            snappingPoints: [0.0, 500.0, 1000.0],
            viewportWidth: 1920.0
        )
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics,
            ribbonCoordinator: ribbonCoordinator
        )

        // Initial resting state: idle, offset 0.0
        #expect(loop.isIdle)

        // Set up an active window frame in physics
        let wid: UInt32 = 201
        physics.animateWindow(
            wid: wid,
            from: CGRect(x: 100, y: 100, width: 400, height: 300),
            to: CGRect(x: 100, y: 100, width: 400, height: 300)
        )

        // Begin ribbon swipe
        ribbonCoordinator.swipeBegan(initialOffset: 0.0, activeColumn: 0, snappingPoints: [0.0, 500.0, 1000.0], viewportWidth: 1920.0)
        #expect(!loop.isIdle, "Compositor loop must not be idle while ribbon is tracking")

        // Move ribbon by 50 pt
        ribbonCoordinator.swipeChanged(deltaX: 50.0, velocityX: 100.0)
        #expect(!loop.isIdle)

        // Step compositor loop
        let frames = loop.step(dt: 1.0 / 120.0)
        #expect(!frames.isEmpty)
        guard let windowFrame = frames[wid] else {
            Issue.record("Window 201 frame missing from compositor step")
            return
        }

        // Base frame x is 100.0, offset is 50.0 -> expected x is 150.0
        #expect(abs(windowFrame.origin.x - 150.0) < 1e-4, "Window frame origin.x must reflect ribbon horizontal offset")

        // End gesture and step to settlement
        ribbonCoordinator.swipeEnded(releaseVelocityX: 0.0)
        #expect(!loop.isIdle, "Compositor loop must remain non-idle while settling")

        // Advance simulation past maxSettleDuration
        for _ in 0..<60 {
            _ = loop.step(dt: 1.0 / 120.0)
        }

        #expect(ribbonCoordinator.state == .idle)
        #expect(loop.isIdle, "Compositor loop must report isIdle == true after ribbon settlement")
    }

    @Test("Tier 1.1b: MultiTouchGestureEngine invokes ribbonDataProvider and passes parameters to swipeBegan")
    func testMultiTouchGestureEngineRibbonDataProvider() {
        let ribbonCoordinator = RibbonSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(
            ribbonCoordinator: ribbonCoordinator,
            isRibbonModeEnabled: true,
            gatingHysteresis: 10.0
        )

        final class Box: @unchecked Sendable {
            var called = false
        }
        let box = Box()
        gestureEngine.ribbonDataProvider = {
            box.called = true
            return (activeColumn: 1, snappingPoints: [-600.0, 0.0, 600.0], viewportWidth: 1440.0)
        }

        // Simulate multi-touch touch sequence moving horizontally
        gestureEngine.touchBegan(fingerCount: 3, timestamp: 0.0)
        gestureEngine.touchMoved(dx: 25.0, dy: 0.0, vx: 200.0, vy: 0.0, fingerCount: 3, timestamp: 0.016)

        #expect(box.called, "ribbonDataProvider closure must be called upon entering .horizontalRibbon")
        #expect(gestureEngine.activeMode == .horizontalRibbon)
        #expect(ribbonCoordinator.state == .tracking)
        #expect(ribbonCoordinator.activeColumnIndex == 1)
        #expect(ribbonCoordinator.snappingPoints == [-600.0, 0.0, 600.0])
        #expect(ribbonCoordinator.viewportWidth == 1440.0)

        gestureEngine.touchEnded(vx: 0.0, vy: 0.0, fingerCount: 3, timestamp: 0.032)
        #expect(ribbonCoordinator.state == .settling)
    }

    // =========================================================================
    // MARK: - 2. Plumb Window Rule Height/Size Constraints into niriEngine
    // =========================================================================

    @Test("Tier 1.2: WindowRule size height and width constraints plumb into niriEngine.addWindow and column width")
    func testWindowRuleSizeConstraintsPlumbIntoNiriEngine() throws {
        let ruleEngine = WindowRuleV2Engine()
        ruleEngine.addRule(WindowRuleV2(
            rawRule: "calc_rule",
            effects: WindowRuleEffects(
                size: CGSize(width: 420, height: 320)
            ),
            criteria: WindowRuleCriteria(appID: "com.apple.calculator")
        ))

        let manager = LiveWindowManager(
            activeLayoutType: .ribbon,
            connection: WindowServerConnection(connectionID: 0),
            ruleV2Engine: ruleEngine
        )
        manager.setDisplayTilingArea(CGRect(x: 0, y: 32, width: 1920, height: 1048), for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // 1. Test handleWindowCreated
        let calcInfo = WindowInfo(
            id: 301,
            owningPID: 1001,
            level: 0,
            bounds: CGRect(x: 50, y: 50, width: 400, height: 300),
            title: "Calculator"
        )
        manager.handleWindowCreated(window: calcInfo, workspaceID: 0, animated: false, bundleID: "com.apple.calculator")

        let rib = manager.niriEngine.ribbon(for: 0)
        #expect(!rib.columns.isEmpty)
        guard let col = rib.columns.first, let node = col.windows.first else {
            Issue.record("Calculator window node missing in ribbon column")
            return
        }

        #expect(node.fixedHeight == 320.0, "Window node must receive fixedHeight constraint from rule size.height")
        #expect(col.width == .fixed(420.0), "Ribbon column width must be set to .fixed(420.0) from rule size.width")

        // 2. Test explicit columnWidth takes precedence over size.width
        ruleEngine.addRule(WindowRuleV2(
            rawRule: "term_rule",
            effects: WindowRuleEffects(
                size: CGSize(width: 420, height: 500),
                columnWidth: .presetOneHalf
            ),
            criteria: WindowRuleCriteria(appID: "com.apple.terminal")
        ))

        let termInfo = WindowInfo(
            id: 302,
            owningPID: 1002,
            level: 0,
            bounds: CGRect(x: 50, y: 50, width: 800, height: 600),
            title: "Terminal"
        )
        manager.handleWindowCreated(window: termInfo, workspaceID: 0, animated: false, bundleID: "com.apple.terminal")

        let rib2 = manager.niriEngine.ribbon(for: 0)
        if let termCol = rib2.columns.first(where: { $0.windows.contains(where: { $0.id == 302 }) }) {
            #expect(termCol.width == .presetOneHalf, "Explicit columnWidth must take precedence over size.width")
            let termNode = termCol.windows.first(where: { $0.id == 302 })
            #expect(termNode?.fixedHeight == 500.0)
        } else {
            Issue.record("Terminal column not found in ribbon")
        }

        // 3. Test resyncWindows / syncWithSystem preserves constraints
        _ = try manager.resyncWindows(animated: false)
    }

    // =========================================================================
    // MARK: - 3. Wire Configuration Hot-Reloading
    // =========================================================================

    @Test("Tier 1.3: applyConfig dynamically syncs rules v2 and Niri settings")
    func testApplyConfigSyncsRulesAndNiriSettings() {
        let manager = LiveWindowManager(
            activeLayoutType: .dwindle,
            connection: WindowServerConnection(connectionID: 0)
        )

        var newConfig = OmniConfig()
        newConfig.rules.rulesV2 = [
            WindowRuleV2(
                rawRule: "vlc_rule",
                effects: WindowRuleEffects(floating: true),
                criteria: WindowRuleCriteria(appID: "org.videolan.vlc")
            )
        ]
        newConfig.niri.gap = 24.0
        newConfig.niri.centerFocusedColumn = .always

        manager.applyConfig(newConfig)

        #expect(manager.niriEngine.settings.gap == 24.0)
        #expect(manager.niriEngine.settings.centerMode == .always)

        let eval = manager.ruleV2Engine.evaluate(appID: "org.videolan.vlc")
        #expect(eval.floating == true)
    }

    // =========================================================================
    // MARK: - 4. Silent & Inactive Special Workspace Ordering
    // =========================================================================

    @Test("Tier 1.4: moveToSpecialWorkspace returns active status and orders out when inactive or silent")
    func testMoveToSpecialWorkspaceOrdering() {
        let specialManager = SpecialWorkspaceManager()
        let wid: UInt32 = 401
        let displayID: CGDirectDisplayID = 1

        // Workspace 'special:term' is initially NOT active on displayID
        let isActiveInitially = specialManager.moveToSpecialWorkspace(
            windowID: wid,
            toSpecial: "special:term",
            on: displayID,
            silent: false
        )
        #expect(!isActiveInitially, "Special workspace should be inactive before being toggled on")

        // Toggle special workspace on displayID
        let transition = specialManager.toggleSpecialWorkspace(name: "special:term", on: displayID, currentlyFocused: nil)
        guard case .open = transition.action else {
            Issue.record("Expected open action from toggleSpecialWorkspace")
            return
        }

        // Now move window to active special workspace
        let wid2: UInt32 = 402
        let isActiveNow = specialManager.moveToSpecialWorkspace(
            windowID: wid2,
            toSpecial: "special:term",
            on: displayID,
            silent: false
        )
        #expect(isActiveNow, "Destination special workspace must report active when open on display")

        // LiveWindowManager integration
        let wm = LiveWindowManager(
            connection: WindowServerConnection(connectionID: 0)
        )
        wm.setDisplayTilingArea(CGRect(x: 0, y: 32, width: 1920, height: 1048), for: displayID)
        wm.setActiveWorkspace(0, for: displayID)

        let win = WindowInfo(id: wid, owningPID: 1000, level: 0, bounds: CGRect(x: 100, y: 100, width: 600, height: 400), title: "Term")
        wm.handleWindowCreated(window: win, workspaceID: 0, animated: false)

        // Move to inactive scratchpad
        wm.moveToSpecialWorkspace(windowID: wid, toSpecial: "special:scratch", silent: false)
        #expect(wm.specialWorkspaceManager.windowsInSpecialWorkspace("special:scratch").contains(wid))
        #expect(wm.engine.tree(for: 0).root?.findNode(for: wid) == nil, "Window must be removed from tiling tree")
    }

    // =========================================================================
    // MARK: - 5. Inactive Window Dimming
    // =========================================================================

    @Test("Tier 1.5: handleWindowFocused dims unfocused tiled windows and restores focused window opacity")
    func testInactiveWindowDimming() {
        let ruleEngine = WindowRuleV2Engine()
        // App with custom inactiveOpacity
        ruleEngine.addRule(WindowRuleV2(
            rawRule: "custom_dim",
            effects: WindowRuleEffects(inactiveOpacity: 0.60),
            criteria: WindowRuleCriteria(title: "CustomDim")
        ))

        let manager = LiveWindowManager(
            connection: WindowServerConnection(connectionID: 0),
            ruleV2Engine: ruleEngine
        )
        manager.setDisplayTilingArea(CGRect(x: 0, y: 32, width: 1920, height: 1048), for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let winA = WindowInfo(id: 501, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 400), title: "WindowA")
        let winB = WindowInfo(id: 502, owningPID: 1002, level: 0, bounds: CGRect(x: 400, y: 0, width: 400, height: 400), title: "WindowB")
        let winC = WindowInfo(id: 503, owningPID: 1003, level: 0, bounds: CGRect(x: 800, y: 0, width: 400, height: 400), title: "CustomDim")

        manager.handleWindowCreated(window: winA, workspaceID: 0, animated: false)
        manager.handleWindowCreated(window: winB, workspaceID: 0, animated: false)
        manager.handleWindowCreated(window: winC, workspaceID: 0, animated: false)

        // Focus Window A
        manager.handleWindowFocused(wid: 501, workspaceID: 0)

        #expect(manager.windowAlpha(for: 501) == 1.0, "Focused window A must restore to 1.0 opacity")
        #expect(manager.windowAlpha(for: 502) == 0.80, "Unfocused window B must dim to default 0.80 opacity")
        #expect(manager.windowAlpha(for: 503) == 0.60, "Unfocused window C must dim to rule-specified 0.60 opacity")

        // Switch focus to Window B
        manager.handleWindowFocused(wid: 502, workspaceID: 0)

        #expect(manager.windowAlpha(for: 502) == 1.0, "Newly focused window B must restore to 1.0 opacity")
        #expect(manager.windowAlpha(for: 501) == 0.80, "Previously focused window A must dim to 0.80 opacity")
        #expect(manager.windowAlpha(for: 503) == 0.60, "Unfocused window C must remain dimmed at 0.60 opacity")

        // Switch focus to Window C
        manager.handleWindowFocused(wid: 503, workspaceID: 0)
        #expect(manager.windowAlpha(for: 503) == 1.0, "Window C must restore to 1.0 opacity when focused")
        #expect(manager.windowAlpha(for: 501) == 0.80)
        #expect(manager.windowAlpha(for: 502) == 0.80)
    }

    @Test("Tier 1.1c: ribbonSwipeData edge cases (empty ribbon, single column, multiple columns relative snapping)")
    func testRibbonSwipeDataEdgeCases() {
        let engine = NiriLayoutEngine()
        engine.setDisplayArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        // 1. Non-existent workspace or empty ribbon returns nil
        #expect(engine.ribbonSwipeData(for: 999, displayID: 0) == nil)
        #expect(engine.ribbonSwipeData(for: 0, displayID: 0) == nil)

        // 2. Single column
        let ribSingle = engine.ribbon(for: 0)
        ribSingle.appendColumn(NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 601)]))

        guard let singleData = engine.ribbonSwipeData(for: 0, displayID: 0) else {
            Issue.record("Expected swipe data for single column ribbon")
            return
        }
        #expect(singleData.activeColumn == 0)
        #expect(singleData.snappingPoints == [0.0])
        #expect(singleData.viewportWidth == 1920.0)

        // 3. Three columns on workspace 1, active column in middle (index 1)
        let ribTriple = engine.ribbon(for: 1)
        ribTriple.appendColumn(NiriColumn(width: .fixed(500), windows: [NiriWindowNode(id: 601)]))
        ribTriple.appendColumn(NiriColumn(width: .fixed(600), windows: [NiriWindowNode(id: 602)]))
        ribTriple.appendColumn(NiriColumn(width: .fixed(700), windows: [NiriWindowNode(id: 603)]))
        engine.focusColumn(index: 1, in: 1)

        guard let tripleData = engine.ribbonSwipeData(for: 1, displayID: 0) else {
            Issue.record("Expected swipe data for triple column ribbon")
            return
        }
        #expect(tripleData.activeColumn == 1)
        #expect(tripleData.snappingPoints.count == 3)
        // Snapping points relative to column 1: col 0 is to the left (+), col 1 is 0.0, col 2 is to the right (-)
        #expect(tripleData.snappingPoints[1] == 0.0)
        #expect(tripleData.snappingPoints[0] > 0.0, "Column 0 to the left requires positive translation to reveal")
        #expect(tripleData.snappingPoints[2] < 0.0, "Column 2 to the right requires negative translation to reveal")
    }

    @Test("Tier 1.2b: WindowRule partial size constraints (only width or only height)")
    func testWindowRulePartialSizeConstraints() {
        let ruleEngine = WindowRuleV2Engine()
        // Rule with only width
        ruleEngine.addRule(WindowRuleV2(
            rawRule: "only_width",
            effects: WindowRuleEffects(size: CGSize(width: 500, height: 0)), // height 0 or only width
            criteria: WindowRuleCriteria(title: "OnlyWidth")
        ))
        // Rule with only height
        ruleEngine.addRule(WindowRuleV2(
            rawRule: "only_height",
            effects: WindowRuleEffects(size: CGSize(width: 0, height: 350)),
            criteria: WindowRuleCriteria(title: "OnlyHeight")
        ))

        let manager = LiveWindowManager(
            activeLayoutType: .ribbon,
            connection: WindowServerConnection(connectionID: 0),
            ruleV2Engine: ruleEngine
        )
        manager.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let winW = WindowInfo(id: 701, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 400), title: "OnlyWidth")
        manager.handleWindowCreated(window: winW, workspaceID: 0, animated: false)

        let rib = manager.niriEngine.ribbon(for: 0)
        if let colW = rib.columns.first(where: { $0.windows.contains(where: { $0.id == 701 }) }) {
            #expect(colW.width == .fixed(500.0))
            let nodeW = colW.windows.first(where: { $0.id == 701 })
            #expect(nodeW?.fixedHeight == nil)
        } else {
            Issue.record("Window 701 column not found")
        }

        let winH = WindowInfo(id: 702, owningPID: 1002, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 400), title: "OnlyHeight")
        manager.handleWindowCreated(window: winH, workspaceID: 1, animated: false)

        let rib2 = manager.niriEngine.ribbon(for: 1)
        if let colH = rib2.columns.first(where: { $0.windows.contains(where: { $0.id == 702 }) }) {
            #expect(colH.width == .presetOneHalf, "Column without width constraint should default to .presetOneHalf")
            let nodeH = colH.windows.first(where: { $0.id == 702 })
            #expect(nodeH?.fixedHeight == 350.0)
        } else {
            Issue.record("Window 702 column not found")
        }
    }

    @Test("Tier 1.5b: Inactive window dimming edge cases (nonexistent window, zero opacity, floating window exclusion, custom active opacity)")
    func testInactiveWindowDimmingEdgeCases() {
        let ruleEngine = WindowRuleV2Engine()
        // Rule with custom active opacity = 0.90
        ruleEngine.addRule(WindowRuleV2(
            rawRule: "custom_active_opacity",
            effects: WindowRuleEffects(opacity: 0.90),
            criteria: WindowRuleCriteria(title: "SemiTransparentActive")
        ))
        // Rule with inactiveOpacity = 0.0 (fully transparent when inactive)
        ruleEngine.addRule(WindowRuleV2(
            rawRule: "zero_inactive_opacity",
            effects: WindowRuleEffects(inactiveOpacity: 0.0),
            criteria: WindowRuleCriteria(title: "ZeroInactive")
        ))
        // Rule with floating = true
        ruleEngine.addRule(WindowRuleV2(
            rawRule: "floating_app",
            effects: WindowRuleEffects(floating: true),
            criteria: WindowRuleCriteria(title: "FloatingTool")
        ))

        let manager = LiveWindowManager(
            connection: WindowServerConnection(connectionID: 0),
            ruleV2Engine: ruleEngine
        )
        manager.setDisplayTilingArea(CGRect(x: 0, y: 32, width: 1920, height: 1048), for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // 1. Nonexistent window focus does not crash or corrupt state
        manager.handleWindowFocused(wid: 99999, workspaceID: 0)
        #expect(manager.focusedWindowID == nil)

        let winActive = WindowInfo(id: 801, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 400), title: "SemiTransparentActive")
        let winZero = WindowInfo(id: 802, owningPID: 1002, level: 0, bounds: CGRect(x: 400, y: 0, width: 400, height: 400), title: "ZeroInactive")
        let winFloat = WindowInfo(id: 803, owningPID: 1003, level: 0, bounds: CGRect(x: 200, y: 200, width: 300, height: 200), title: "FloatingTool")

        manager.handleWindowCreated(window: winActive, workspaceID: 0, animated: false)
        manager.handleWindowCreated(window: winZero, workspaceID: 0, animated: false)
        manager.handleWindowCreated(window: winFloat, workspaceID: 0, animated: false)

        // Focus winZero: winActive should dim to default 0.80, winZero restored to 1.0, winFloat untracked in windowAlphas
        manager.handleWindowFocused(wid: 802, workspaceID: 0)
        #expect(manager.windowAlpha(for: 802) == 1.0)
        #expect(manager.windowAlpha(for: 801) == 0.80)
        #expect(manager.windowAlpha(for: 803) == nil, "Floating window should be excluded from tiled window dimming")

        // Focus winActive: winActive should restore to custom opacity 0.90, winZero dim to 0.0
        manager.handleWindowFocused(wid: 801, workspaceID: 0)
        #expect(manager.windowAlpha(for: 801) == 0.90, "Window with rule opacity 0.90 must restore to 0.90")
        #expect(manager.windowAlpha(for: 802) == 0.0, "Window with rule inactiveOpacity 0.0 must dim to 0.0")
        #expect(manager.windowAlpha(for: 803) == nil)
    }

    // =========================================================================
    // MARK: - 6. Ribbon Swipe Navigation Direction & Callback Invariants
    // =========================================================================

    @Test("Tier 1.6: Leftward swipe (dx < 0) advances to next column and fires onSettled callback")
    func testRibbonSwipeLeftNavigatesToNextColumn() {
        let engine = NiriLayoutEngine()
        engine.setDisplayArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let rib = engine.ribbon(for: 0)
        rib.appendColumn(NiriColumn(width: .fixed(600), windows: [NiriWindowNode(id: 901)]))
        rib.appendColumn(NiriColumn(width: .fixed(600), windows: [NiriWindowNode(id: 902)]))
        rib.appendColumn(NiriColumn(width: .fixed(600), windows: [NiriWindowNode(id: 903)]))
        engine.focusColumn(index: 1, in: 0)

        guard let data = engine.ribbonSwipeData(for: 0, displayID: 0) else {
            Issue.record("Missing ribbon swipe data")
            return
        }

        #expect(data.activeColumn == 1)
        let coordinator = RibbonSwipeCoordinator()
        final class Box: @unchecked Sendable {
            var settledCol: Int? = nil
            var startedCount = 0
        }
        let box = Box()
        coordinator.onSwipeStarted = { box.startedCount += 1 }
        coordinator.onSettled = { col in box.settledCol = col }

        // Begin swipe from column 1
        coordinator.swipeBegan(
            activeColumn: data.activeColumn,
            snappingPoints: data.snappingPoints,
            viewportWidth: data.viewportWidth
        )
        #expect(box.startedCount == 1)
        #expect(coordinator.state == .tracking)
        #expect(coordinator.currentOffset == 0.0)

        // Swiping left: user moves fingers left (dx < 0, vx < 0) to navigate towards column 2
        coordinator.swipeChanged(deltaX: -200.0, velocityX: -600.0)
        #expect(coordinator.currentOffset < 0.0, "Current offset must move negative towards column 2")

        // Release with leftward velocity
        coordinator.swipeEnded(releaseVelocityX: -600.0)
        #expect(coordinator.state == .settling)
        #expect(coordinator.targetColumnIndex == 2, "Leftward swipe must select column 2 as destination")

        // Advance simulation until settled
        for _ in 0..<60 {
            _ = coordinator.step(dt: 1.0 / 120.0)
        }

        #expect(coordinator.state == .idle)
        #expect(box.settledCol == 2, "onSettled callback must fire with settled column index 2")

        // Reset offset
        coordinator.resetOffset(0.0)
        #expect(coordinator.currentOffset == 0.0)
    }

    @Test("Tier 1.7: CompositorAnimationLoop uses activeWindowsProvider when physics is at rest")
    func testCompositorLoopActiveWindowsProviderFallback() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let ribbonCoordinator = RibbonSwipeCoordinator(
            initialOffset: 0.0,
            activeColumn: 0,
            snappingPoints: [0.0, -600.0],
            viewportWidth: 1920.0
        )
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics,
            ribbonCoordinator: ribbonCoordinator
        )

        // No active animations in physicsEngine
        #expect(!physics.hasActiveAnimations)

        // Provide resting frames for desktop windows
        let restingFrames: [UInt32: CGRect] = [
            1001: CGRect(x: 100, y: 50, width: 500, height: 400),
            1002: CGRect(x: 700, y: 50, width: 500, height: 400)
        ]
        loop.activeWindowsProvider = { restingFrames }

        // Start gesture
        ribbonCoordinator.swipeBegan(initialOffset: 0.0, activeColumn: 0, snappingPoints: [0.0, -600.0], viewportWidth: 1920.0)
        ribbonCoordinator.swipeChanged(deltaX: -80.0, velocityX: -100.0)

        let frames = loop.step(dt: 1.0 / 120.0)
        #expect(!frames.isEmpty, "Frames must not be empty during ribbon swipe even if physics is at rest")
        #expect(frames[1001] != nil)
        #expect(frames[1002] != nil)

        // Offset was -80.0
        let f1 = frames[1001]!
        let f2 = frames[1002]!
        #expect(abs(f1.origin.x - 20.0) < 1e-4, "Window 1001 frame x must be 100 - 80 = 20")
        #expect(abs(f2.origin.x - 620.0) < 1e-4, "Window 1002 frame x must be 700 - 80 = 620")
    }

    @Test("Tier 1.8: handleWindowFocused synchronizes niriEngine active column")
    func testHandleWindowFocusedSyncsNiriActiveColumn() {
        let manager = LiveWindowManager(
            activeLayoutType: .ribbon,
            connection: WindowServerConnection(connectionID: 0)
        )
        manager.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let win1 = WindowInfo(id: 1101, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 400), title: "W1")
        let win2 = WindowInfo(id: 1102, owningPID: 1002, level: 0, bounds: CGRect(x: 400, y: 0, width: 400, height: 400), title: "W2")

        manager.handleWindowCreated(window: win1, workspaceID: 0, animated: false)
        manager.handleWindowCreated(window: win2, workspaceID: 0, animated: false)

        let rib = manager.niriEngine.ribbon(for: 0)
        #expect(!rib.columns.isEmpty)

        // Focus window 1101
        manager.handleWindowFocused(wid: 1101, workspaceID: 0)
        if let (colIdx, _) = rib.columnContaining(windowID: 1101) {
            #expect(rib.activeColumnIndex == colIdx, "niriEngine activeColumnIndex must match column containing window 1101")
        }

        // Focus window 1102
        manager.handleWindowFocused(wid: 1102, workspaceID: 0)
        if let (colIdx, _) = rib.columnContaining(windowID: 1102) {
            #expect(rib.activeColumnIndex == colIdx, "niriEngine activeColumnIndex must match column containing window 1102")
        }
    }

    @Test("Tier 1.9: moveToSpecialWorkspace tracks windowAlphas in headless test mode")
    func testMoveToSpecialWorkspaceTracksWindowAlphas() {
        let manager = LiveWindowManager(
            connection: WindowServerConnection(connectionID: 0)
        )
        manager.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let win = WindowInfo(id: 1201, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 400), title: "W")
        manager.handleWindowCreated(window: win, workspaceID: 0, animated: false)

        #expect(manager.windowAlpha(for: 1201) == 1.0)

        // Move to inactive scratchpad
        manager.moveToSpecialWorkspace(windowID: 1201, toSpecial: "special:scratch", silent: false)
        #expect(manager.windowAlpha(for: 1201) == 0.0, "Window moved to inactive scratchpad must have windowAlpha == 0.0")
    }
}
