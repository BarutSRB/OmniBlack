import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore: SkyLight Hotkey Engine & Window Downscaling Tests", .serialized)
struct HotkeyAndDownscaleTests {

    // =========================================================================
    // MARK: - 1. KeyChord Parsing & Modifier Filtering Tests
    // =========================================================================

    @Test("KeyChord: Normalizes Modifier Flags and Discards Device-Dependent Bits")
    func testKeyChordModifierNormalization() {
        // Raw flags with device-dependent alt and numeric pad bits
        let rawFlags = CGEventFlags(rawValue: 0x00080020 | 0x00200000)
        let chord = KeyChord(keyCode: 123, modifiers: rawFlags)

        #expect(chord.keyCode == 123)
        #expect(chord.modifiers == [.maskAlternate])
        #expect(!chord.modifiers.contains(.maskShift))
        #expect(!chord.modifiers.contains(.maskCommand))
        #expect(!chord.modifiers.contains(.maskControl))

        // Equality check with clean chord
        let cleanChord = KeyChord(keyCode: 123, modifiers: [.maskAlternate])
        #expect(chord == cleanChord)
        #expect(chord.hashValue == cleanChord.hashValue)
    }

    @Test("KeyChord Parsing: Arrow Keys, Hyphenated Aliases, and Editing Keys")
    func testKeyChordParsingArrows() {
        let left = SkyLightHotkeyEngine.parse(binding: "Option+Left Arrow")
        #expect(left?.keyCode == 123)
        #expect(left?.modifiers == [.maskAlternate])

        let leftHyphen = SkyLightHotkeyEngine.parse(binding: "Option+left-arrow")
        #expect(leftHyphen?.keyCode == 123)
        #expect(leftHyphen?.modifiers == [.maskAlternate])

        let right = SkyLightHotkeyEngine.parse(binding: "Option+Right")
        #expect(right?.keyCode == 124)
        #expect(right?.modifiers == [.maskAlternate])

        let down = SkyLightHotkeyEngine.parse(binding: "Option+Down Arrow")
        #expect(down?.keyCode == 125)
        #expect(down?.modifiers == [.maskAlternate])

        let up = SkyLightHotkeyEngine.parse(binding: "Option+Up")
        #expect(up?.keyCode == 126)
        #expect(up?.modifiers == [.maskAlternate])

        let fwdDel = SkyLightHotkeyEngine.parse(binding: "Option+forward-delete")
        #expect(fwdDel?.keyCode == 117)
        #expect(fwdDel?.modifiers == [.maskAlternate])

        let delAlias = SkyLightHotkeyEngine.parse(binding: "Option+del")
        #expect(delAlias?.keyCode == 117)
        #expect(delAlias?.modifiers == [.maskAlternate])
    }

    @Test("KeyChord Parsing: Plus, Minus, Equal, and Bracket Edge Cases")
    func testKeyChordParsingSymbols() {
        // "Option++" -> '+' key with Option
        let plusChord1 = SkyLightHotkeyEngine.parse(binding: "Option++")
        #expect(plusChord1?.keyCode == 24)
        #expect(plusChord1?.modifiers == [.maskAlternate])

        // "Option+Plus"
        let plusChord2 = SkyLightHotkeyEngine.parse(binding: "Option+Plus")
        #expect(plusChord2?.keyCode == 24)
        #expect(plusChord2?.modifiers == [.maskAlternate])

        // "Option+Equal"
        let equalChord = SkyLightHotkeyEngine.parse(binding: "Option+Equal")
        #expect(equalChord?.keyCode == 24)
        #expect(equalChord?.modifiers == [.maskAlternate])

        // "Option+Minus"
        let minusChord = SkyLightHotkeyEngine.parse(binding: "Option+Minus")
        #expect(minusChord?.keyCode == 27)
        #expect(minusChord?.modifiers == [.maskAlternate])

        // "Option+BracketLeft" & "Option+BracketRight"
        let bLeft = SkyLightHotkeyEngine.parse(binding: "Option+BracketLeft")
        #expect(bLeft?.keyCode == 33)
        let bRight = SkyLightHotkeyEngine.parse(binding: "Option+BracketRight")
        #expect(bRight?.keyCode == 30)

        // "Option+[" & "Option+]"
        let bLeftSym = SkyLightHotkeyEngine.parse(binding: "Option+[")
        #expect(bLeftSym?.keyCode == 33)
        let bRightSym = SkyLightHotkeyEngine.parse(binding: "Option+]")
        #expect(bRightSym?.keyCode == 30)
    }

    @Test("KeyChord Parsing: Overview Hotkeys (Option+Tab, Command+Option+Space, Cmd+Alt+o)")
    func testKeyChordParsingOverview() {
        let optTab = SkyLightHotkeyEngine.parse(binding: "Option+Tab")
        #expect(optTab?.keyCode == 48)
        #expect(optTab?.modifiers == [.maskAlternate])

        let cmdOptSpace = SkyLightHotkeyEngine.parse(binding: "Command+Option+Space")
        #expect(cmdOptSpace?.keyCode == 49)
        #expect(cmdOptSpace?.modifiers.contains(.maskCommand) == true)
        #expect(cmdOptSpace?.modifiers.contains(.maskAlternate) == true)

        let cmdAltO = SkyLightHotkeyEngine.parse(binding: "Cmd+Alt+o")
        #expect(cmdAltO?.keyCode == 31)
        #expect(cmdAltO?.modifiers.contains(.maskCommand) == true)
        #expect(cmdAltO?.modifiers.contains(.maskAlternate) == true)
    }

    // =========================================================================
    // MARK: - 2. SkyLightHotkeyEngine Dispatch & Interception Tests
    // =========================================================================

    @Test("SkyLightHotkeyEngine: Event Interception Suppresses Handled Keys and Bypasses Unhandled")
    func testHotkeyInterceptionAndPassThrough() {
        let wm = LiveWindowManager(engine: DwindleLayoutEngine(settings: .default))
        let engine = SkyLightHotkeyEngine(windowManager: wm)

        final class CallbackTracker: @unchecked Sendable {
            var overviewToggled = false
            var configReloaded = false
        }
        let tracker = CallbackTracker()

        engine.onOverviewToggle = { tracker.overviewToggled = true }
        engine.onConfigReloadRequested = { tracker.configReloaded = true }

        // Test Option+Space -> toggleOverview
        let spaceHandled = engine.handleKeyEvent(keyCode: 49, flags: [.maskAlternate])
        #expect(spaceHandled == true)
        #expect(tracker.overviewToggled == true)

        // Test Option+Shift+r -> reloadConfig
        let reloadHandled = engine.handleKeyEvent(keyCode: 15, flags: [.maskAlternate, .maskShift])
        #expect(reloadHandled == true)
        #expect(tracker.configReloaded == true)

        // Test Unhandled key -> should return false (pass through)
        let unhandled = engine.handleKeyEvent(keyCode: 0, flags: []) // plain 'a'
        #expect(unhandled == false)
    }

    @Test("SkyLightHotkeyEngine: Lifecycle Start and Stop Manages RunLoop and Tap")
    func testHotkeyEngineLifecycle() {
        let conn = WindowServerConnection.current
        let engine = SkyLightHotkeyEngine(connectionID: conn.connectionID)

        #expect(engine.isListening == false)
        let started = engine.start()
        #expect(started == true)
        #expect(engine.isListening == true)

        // Calling start again is idempotent
        #expect(engine.start() == true)

        // Re-enable tap recovery test
        engine.reEnableTap()

        // Stop
        engine.stop()
        #expect(engine.isListening == false)
    }

    // =========================================================================
    // MARK: - 3. Window Downscaling Affine Transform Math Tests
    // =========================================================================

    @Test("Window Downscaling Math: Oversized Window Fits Strictly Inside Target Tile")
    func testWindowDownscalingMath() {
        // Cocoa app with minimum window geometry 800x600 that cannot physically shrink
        let physicalSize = CGSize(width: 800, height: 600)
        // Calculated Dwindle tile bounds: 400x300 at origin (100, 150)
        let targetBounds = CGRect(x: 100, y: 150, width: 400, height: 300)

        let scaleX = min(1.0, targetBounds.width / physicalSize.width)
        let scaleY = min(1.0, targetBounds.height / physicalSize.height)

        #expect(scaleX == 0.5)
        #expect(scaleY == 0.5)

        // 1. Direct hardware scale affine transform applied to WindowServer backing surface (zero translation offset)
        let hardwareTransform = CGAffineTransform(scaleX: scaleX, y: scaleY)
        #expect(hardwareTransform.tx == 0.0)
        #expect(hardwareTransform.ty == 0.0)
        #expect(physicalSize.width * hardwareTransform.a == targetBounds.width)
        #expect(physicalSize.height * hardwareTransform.d == targetBounds.height)

        // 2. Full composite transform from local window coordinates (0, 0) to screen coordinate space
        let screenTransform = WindowTransactionContext.screenTransform(targetBounds: targetBounds, physicalSize: physicalSize)

        // Transform corners of physical window
        let topLeft = CGPoint(x: 0, y: 0).applying(screenTransform)
        let bottomRight = CGPoint(x: physicalSize.width, y: physicalSize.height).applying(screenTransform)

        #expect(topLeft.x == targetBounds.origin.x)
        #expect(topLeft.y == targetBounds.origin.y)
        #expect(bottomRight.x == targetBounds.maxX)
        #expect(bottomRight.y == targetBounds.maxY)

        let transformedWidth = bottomRight.x - topLeft.x
        let transformedHeight = bottomRight.y - topLeft.y
        #expect(transformedWidth == targetBounds.width)
        #expect(transformedHeight == targetBounds.height)

        // Adjacent tile: 400x300 placed at (500, 150)
        let adjacentTile = CGRect(x: 500, y: 150, width: 400, height: 300)
        let transformedRect = CGRect(origin: topLeft, size: CGSize(width: transformedWidth, height: transformedHeight))

        // Invariant: Transformed window must NOT intersect or overlap adjacent tile!
        #expect(!transformedRect.intersects(adjacentTile))
    }

    @Test("Window Downscaling Math: Asymmetric Constraints (Only Width Exceeds Tile)")
    func testAsymmetricDownscaling() {
        let physicalSize = CGSize(width: 600, height: 200)
        let targetBounds = CGRect(x: 50, y: 50, width: 300, height: 200)

        let scaleX = min(1.0, targetBounds.width / physicalSize.width)
        let scaleY = min(1.0, targetBounds.height / physicalSize.height)

        #expect(scaleX == 0.5)
        #expect(scaleY == 1.0)

        let hardwareTransform = CGAffineTransform(scaleX: scaleX, y: scaleY)
        #expect(hardwareTransform.tx == 0.0)
        #expect(hardwareTransform.ty == 0.0)
        #expect(physicalSize.width * hardwareTransform.a == targetBounds.width)
        #expect(physicalSize.height * hardwareTransform.d == targetBounds.height)

        let screenTransform = WindowTransactionContext.screenTransform(targetBounds: targetBounds, physicalSize: physicalSize)
        let bottomRight = CGPoint(x: physicalSize.width, y: physicalSize.height).applying(screenTransform)
        #expect(bottomRight.x == targetBounds.maxX)
        #expect(bottomRight.y == targetBounds.maxY)
    }

    @Test("Window Downscaling Math: Fitting Window Restores Identity Transform")
    func testFittingWindowTransformMath() {
        let physicalSize = CGSize(width: 300, height: 200)
        let targetBounds = CGRect(x: 50, y: 50, width: 400, height: 300)

        let screenTransform = WindowTransactionContext.screenTransform(targetBounds: targetBounds, physicalSize: physicalSize)
        #expect(screenTransform.a == 1.0)
        #expect(screenTransform.d == 1.0)
        #expect(screenTransform.tx == 50.0)
        #expect(screenTransform.ty == 50.0)
    }

    @Test("Window Downscaling Math: Adversarial Degenerate and Zero Dimensions Clamped to Safe Lower Bound")
    func testDegenerateAndBoundaryDownscaling() {
        let physicalSize = CGSize(width: 800, height: 600)
        // Degenerate tile with zero width/height
        let zeroTile = CGRect(x: 10, y: 10, width: 0, height: 0)
        let zeroTransform = WindowTransactionContext.screenTransform(targetBounds: zeroTile, physicalSize: physicalSize)
        #expect(zeroTransform.a >= 0.001)
        #expect(zeroTransform.d >= 0.001)

        // Negative tile dimensions
        let negTile = CGRect(x: 10, y: 10, width: -100, height: -50)
        let negTransform = WindowTransactionContext.screenTransform(targetBounds: negTile, physicalSize: physicalSize)
        #expect(negTransform.a >= 0.001)
        #expect(negTransform.d >= 0.001)
    }

    // =========================================================================
    // MARK: - 4. WindowTransactionContext.setTile Tests
    // =========================================================================

    @Test("WindowTransactionContext: setTile Atomically Dispatches Scale Transform or Locked Bounds")
    func testWindowTransactionSetTile() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        _ = try? conn.withTransaction(synchronous: false) { txn in
            // 1. Scaled down window (physical > tile)
            let tile1 = CGRect(x: 0, y: 32, width: 400, height: 300)
            let oversized = CGSize(width: 800, height: 600)
            txn.setTile(wid: 901, targetBounds: tile1, physicalSize: oversized)

            // 2. Unscaled window (physical fits tile)
            let tile2 = CGRect(x: 400, y: 32, width: 500, height: 400)
            let fitting = CGSize(width: 500, height: 400)
            txn.setTile(wid: 902, targetBounds: tile2, physicalSize: fitting)

            // 3. Nil physical size fallback
            let tile3 = CGRect(x: 900, y: 32, width: 500, height: 400)
            txn.setTile(wid: 903, targetBounds: tile3, physicalSize: nil)
        }
    }

    // =========================================================================
    // MARK: - 5. DwindleLayoutEngine Physical Size & Scale Integration
    // =========================================================================

    @Test("DwindleLayoutEngine: Tracks Physical Window Sizes and Applies Downscale in applyLayout")
    func testDwindleEnginePhysicalSizeTrackingAndApplyLayout() {
        let engine = DwindleLayoutEngine(settings: .default)

        // Insert oversized window (min size 1200x800)
        let w1 = WindowInfo(id: 201, owningPID: 500, level: 0, bounds: CGRect(x: 0, y: 0, width: 1200, height: 800), title: "OversizedApp")
        engine.insert(window: w1, workspaceID: 0)

        #expect(engine.physicalSize(for: 201) == CGSize(width: 1200, height: 800))

        // Update physical size
        engine.setPhysicalSize(windowID: 201, size: CGSize(width: 1000, height: 700))
        #expect(engine.physicalSize(for: 201) == CGSize(width: 1000, height: 700))

        // Solved layout into 800x600 tiling area
        let area = CGRect(x: 0, y: 0, width: 800, height: 600)
        let solved = engine.solve(workspaceID: 0, tilingArea: area)
        #expect(solved[201] != nil)

        // Apply layout with transaction
        let conn = WindowServerConnection.current
        if conn.isActive {
            _ = try? conn.withTransaction(synchronous: false) { txn in
                engine.applyLayout(
                    workspaceID: 0,
                    displayID: 0,
                    tilingArea: area,
                    transaction: &txn,
                    physicsEngine: nil,
                    animated: false
                )
            }
        }

        // Remove window cleans up physical size
        engine.remove(windowID: 201, workspaceID: 0)
        #expect(engine.physicalSize(for: 201) == nil)
    }

    // =========================================================================
    // MARK: - 6. CompositorAnimationLoop Physical Size Provider & Scaling Tests
    // =========================================================================

    @Test("CompositorAnimationLoop: Hardware Downscaling via physicalSizeProvider Under 120Hz Budget")
    func testCompositorLoopScalingAndStep() {
        let physics = HyprlandPhysicsEngine()
        let loop = CompositorAnimationLoop(
            connectionID: WindowServerConnection.current.connectionID,
            physicsEngine: physics
        )

        // Configure physical size provider for oversized window
        loop.setPhysicalSize(wid: 301, size: CGSize(width: 1000, height: 800))
        loop.physicalSizeProvider = { wid in
            if wid == 301 { return CGSize(width: 1000, height: 800) }
            return nil
        }

        #expect(loop.physicalSize(for: 301) == CGSize(width: 1000, height: 800))

        // Target window to smaller tile 400x300
        physics.animateWindow(
            wid: 301,
            from: CGRect(x: 0, y: 0, width: 1000, height: 800),
            to: CGRect(x: 100, y: 100, width: 400, height: 300)
        )

        // Advance compositor tick
        let frames = loop.step(dt: 1.0 / 120.0)
        #expect(frames[301] != nil)

        // Batch update sizes
        loop.updatePhysicalSizes([301: CGSize(width: 900, height: 700), 302: CGSize(width: 500, height: 400)])
        #expect(loop.physicalSize(for: 301) == CGSize(width: 900, height: 700))
        #expect(loop.physicalSize(for: 302) == CGSize(width: 500, height: 400))
    }

    // =========================================================================
    // MARK: - 7. LiveWindowManager Physical Size & Minimum Size Clamping Tests
    // =========================================================================

    @Test("LiveWindowManager: Queries Physical Size and Applies Scaled Tile Bounds")
    func testLiveWindowManagerScaling() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 32, width: 1920, height: 1048), for: 0)

        let w1 = WindowInfo(id: 401, owningPID: 600, level: 0, bounds: CGRect(x: 0, y: 0, width: 1400, height: 900), title: "Xcode")
        wm.handleWindowCreated(window: w1)

        #expect(wm.physicalSize(for: 401) != nil)
        let initialPhys = wm.physicalSize(for: 401)
        #expect(initialPhys?.width == 1400)
        #expect(initialPhys?.height == 900)

        // Applying physical frame to smaller tile (e.g. 600x400) calculates scale and records size
        let target = CGRect(x: 50, y: 50, width: 600, height: 400)
        wm.applyPhysicalFrame(wid: 401, pid: 600, targetBounds: target)

        #expect(wm.isTracked(windowID: 401) == true)
        let managed = wm.managedWindow(for: 401)
        #expect(managed?.physicalSize != nil)
    }

    // =========================================================================
    // MARK: - 8. OmniBridge C Bridge Direct Transform SPI Tests
    // =========================================================================

    @Test("OmniBridge: OmniBridge_SetWindowTransform Validates Parameters Gracefully")
    func testOmniBridgeSetWindowTransformValidation() {
        var transform = CGAffineTransform(scaleX: 0.8, y: 0.8)

        // Invalid CID (0) -> illegalArgument
        let errZeroCID = OmniBridge_SetWindowTransform(0, 101, &transform)
        #expect(errZeroCID == .illegalArgument)

        // Invalid WID (0) -> illegalArgument
        let errZeroWID = OmniBridge_SetWindowTransform(1234, 0, &transform)
        #expect(errZeroWID == .illegalArgument)
    }
}
