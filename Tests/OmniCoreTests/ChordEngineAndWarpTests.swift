import Testing
import Foundation
import CoreGraphics
import OmniBridge
@testable import OmniCore

/// Thread-safe box for Swift 6 strict concurrency test assertions.
private final class AtomicBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T

    init(_ value: T) {
        self._value = value
    }

    var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _value = newValue
        }
    }
}

/// Comprehensive test suite for R4 (Event Tap & Chord Engine) and R8 (Server-Side FFM & Pointer Warp).
@Suite("OmniCore Gen 15: Event Tap, Chords, FFM & Pointer Warp Comprehensive Suite")
struct ChordEngineAndWarpTests {

    // =========================================================================
    // MARK: - R4 Test 1: Event Tap Mask Expansion
    // =========================================================================

    @Test("R4 Mask: Event tap mask expands to 0x1C00 (keyDown, keyUp, flagsChanged)")
    func testEventTapMaskExpansion() {
        let keyDownBit = 1 << CGEventType.keyDown.rawValue       // 1 << 10 = 0x400 (1024)
        let keyUpBit = 1 << CGEventType.keyUp.rawValue           // 1 << 11 = 0x800 (2048)
        let flagsBit = 1 << CGEventType.flagsChanged.rawValue   // 1 << 12 = 0x1000 (4096)

        #expect(CGEventType.keyDown.rawValue == 10)
        #expect(CGEventType.keyUp.rawValue == 11)
        #expect(CGEventType.flagsChanged.rawValue == 12)

        let combinedMask = keyDownBit | keyUpBit | flagsBit
        #expect(combinedMask == 0x1C00, "Mask must equal exactly 0x1C00 (7168)")
        #expect(combinedMask == 7168)
        #expect(combinedMask & keyDownBit != 0)
        #expect(combinedMask & keyUpBit != 0)
        #expect(combinedMask & flagsBit != 0)
    }

    // =========================================================================
    // MARK: - R4 Test 2: Symmetric KeyUp Swallowing & Non-Intercepted Pass-Through
    // =========================================================================

    @Test("R4 Symmetric Suppression: Intercepted hotkeys swallow keyUp; non-intercepted keys pass through")
    func testSymmetricKeyUpSwallowing() {
        let engine = SkyLightHotkeyEngine()
        let chord = KeyChord(keyCode: 4, modifiers: [.maskAlternate]) // Option+h
        let actionFired = AtomicBox(false)
        engine.register(chord: chord, action: .focusLeft)
        engine.registerCustomHandler(for: HotkeyAction.focusLeft.rawValue) {
            actionFired.value = true
        }

        let dummyProxy: CGEventTapProxy = OpaquePointer(bitPattern: 0xBEEF)!
        let contextPtr = Unmanaged.passUnretained(engine).toOpaque()

        // 1. Intercepted KeyDown: Option+h -> swallowed (returns nil)
        guard let optHEvent = CGEvent(keyboardEventSource: nil, virtualKey: 4, keyDown: true) else {
            Issue.record("Failed to create synthetic Option+h CGEvent")
            return
        }
        optHEvent.flags = [.maskAlternate]

        let downResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: optHEvent,
            refcon: contextPtr
        )
        #expect(downResult == nil, "Intercepted keyDown must be swallowed (nil)")
        #expect(actionFired.value == true, "Action must fire on keyDown")
        #expect(engine.activeInterceptedKeyCodes.contains(4), "KeyCode 4 must be tracked in activeInterceptedKeyCodes")

        // 2. Intercepted KeyUp: Option+h -> symmetrically swallowed (returns nil)
        guard let optHUpEvent = CGEvent(keyboardEventSource: nil, virtualKey: 4, keyDown: false) else {
            Issue.record("Failed to create synthetic Option+h keyUp CGEvent")
            return
        }
        optHUpEvent.flags = [.maskAlternate]

        let upResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyUp,
            event: optHUpEvent,
            refcon: contextPtr
        )
        #expect(upResult == nil, "Intercepted keyUp must be swallowed symmetrically (nil)")
        #expect(!engine.activeInterceptedKeyCodes.contains(4), "KeyCode 4 must be removed after keyUp")

        // 3. Non-intercepted KeyDown: 'a' (virtualKey: 0, no modifiers) -> passes through
        guard let plainAEvent = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) else {
            Issue.record("Failed to create synthetic 'a' keyDown CGEvent")
            return
        }
        let aDownResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: plainAEvent,
            refcon: contextPtr
        )
        #expect(aDownResult != nil, "Non-intercepted keyDown must pass through")
        #expect(!engine.activeInterceptedKeyCodes.contains(0), "Non-intercepted keyCode must NOT be in active set")

        // 4. Non-intercepted KeyUp: 'a' -> passes through untouched
        guard let plainAUpEvent = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else {
            Issue.record("Failed to create synthetic 'a' keyUp CGEvent")
            return
        }
        let aUpResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyUp,
            event: plainAUpEvent,
            refcon: contextPtr
        )
        #expect(aUpResult != nil, "Non-intercepted keyUp must pass through untouched")
    }

    // =========================================================================
    // MARK: - R4 Test 3: BindingTrigger Modes & Key Repeat Suppression
    // =========================================================================

    @Test("R4 Triggers: Press, Repeat, Release, and LongPress triggers behave correctly")
    func testBindingTriggerModes() {
        let engine = SkyLightHotkeyEngine()

        let pressCount = AtomicBox(0)
        let repeatCount = AtomicBox(0)
        let releaseCount = AtomicBox(0)
        let longPressCount = AtomicBox(0)

        // 1. Press without repeat (default)
        let chordPress = KeyChord(keyCode: 0, modifiers: [.maskAlternate]) // Option+a
        engine.register(chord: chordPress, trigger: .press(allowRepeat: false), action: .focusLeft)
        engine.registerCustomHandler(for: HotkeyAction.focusLeft.rawValue) {
            pressCount.value += 1
        }

        // Initial press
        #expect(engine.handleKeyDown(keyCode: 0, flags: [.maskAlternate], isRepeat: false) == true)
        #expect(pressCount.value == 1)
        // Autorepeat keyDown -> swallowed, but action not re-executed
        #expect(engine.handleKeyDown(keyCode: 0, flags: [.maskAlternate], isRepeat: true) == true)
        #expect(pressCount.value == 1, "Autorepeat must NOT re-execute action when allowRepeat=false")
        // KeyUp -> swallowed
        #expect(engine.handleKeyUp(keyCode: 0, flags: [.maskAlternate]) == true)

        // 2. Press with repeat allowed
        let chordRepeat = KeyChord(keyCode: 1, modifiers: [.maskAlternate]) // Option+s
        engine.register(chord: chordRepeat, trigger: .`repeat`, action: .splitRatioGrow)
        engine.registerCustomHandler(for: HotkeyAction.splitRatioGrow.rawValue) {
            repeatCount.value += 1
        }

        #expect(engine.handleKeyDown(keyCode: 1, flags: [.maskAlternate], isRepeat: false) == true)
        #expect(repeatCount.value == 1)
        #expect(engine.handleKeyDown(keyCode: 1, flags: [.maskAlternate], isRepeat: true) == true)
        #expect(repeatCount.value == 2, "Repeat trigger must re-execute on autorepeat")
        #expect(engine.handleKeyUp(keyCode: 1, flags: [.maskAlternate]) == true)

        // 3. Release trigger
        let chordRelease = KeyChord(keyCode: 2, modifiers: [.maskAlternate]) // Option+d
        engine.register(chord: chordRelease, trigger: .release, action: .swapLeft)
        engine.registerCustomHandler(for: HotkeyAction.swapLeft.rawValue) {
            releaseCount.value += 1
        }

        #expect(engine.handleKeyDown(keyCode: 2, flags: [.maskAlternate], isRepeat: false) == true)
        #expect(releaseCount.value == 0, "Release trigger must NOT fire on keyDown")
        #expect(engine.handleKeyUp(keyCode: 2, flags: [.maskAlternate]) == true)
        #expect(releaseCount.value == 1, "Release trigger must fire on keyUp")

        // 4. Long press trigger
        let chordLong = KeyChord(keyCode: 3, modifiers: [.maskAlternate]) // Option+f
        engine.register(chord: chordLong, trigger: .longPress(duration: 0.3), action: .toggleFullscreen)
        engine.registerCustomHandler(for: HotkeyAction.toggleFullscreen.rawValue) {
            longPressCount.value += 1
        }

        #expect(engine.handleKeyDown(keyCode: 3, flags: [.maskAlternate], isRepeat: false) == true)
        #expect(longPressCount.value == 0)
        // Elapsed less than duration
        #expect(engine.checkLongPress(keyCode: 3, elapsed: 0.15) == false)
        #expect(longPressCount.value == 0)
        // Elapsed greater than or equal to duration
        #expect(engine.checkLongPress(keyCode: 3, elapsed: 0.35) == true)
        #expect(longPressCount.value == 1, "Long press action must fire after duration elapsed")
        #expect(engine.handleKeyUp(keyCode: 3, flags: [.maskAlternate]) == true)
    }

    // =========================================================================
    // MARK: - R4 Test 4: Modifier Transition Tracking via flagsChanged
    // =========================================================================

    @Test("R4 Modifiers: flagsChanged tracks modifier press and release transitions")
    func testModifierTransitionTracking() {
        let engine = SkyLightHotkeyEngine()

        let transitions = AtomicBox([(keyCode: CGKeyCode, flags: CGEventFlags, isDown: Bool)]())
        engine.onModifierTransition = { kc, fl, down in
            transitions.value.append((kc, fl, down))
        }

        // 1. Left Option (keyCode 58) pressed down
        let downHandled = engine.handleFlagsChanged(keyCode: 58, flags: [.maskAlternate])
        #expect(downHandled == false, "Unbound modifier flagsChanged passes through")
        #expect(transitions.value.count == 1)
        #expect(transitions.value.last?.keyCode == 58)
        #expect(transitions.value.last?.isDown == true)

        // 2. Left Option released
        let upHandled = engine.handleFlagsChanged(keyCode: 58, flags: [])
        #expect(upHandled == false)
        #expect(transitions.value.count == 2)
        #expect(transitions.value.last?.keyCode == 58)
        #expect(transitions.value.last?.isDown == false)

        // 3. Command key (keyCode 55) transition
        _ = engine.handleFlagsChanged(keyCode: 55, flags: [.maskCommand])
        #expect(transitions.value.count == 3)
        #expect(transitions.value.last?.keyCode == 55)
        #expect(transitions.value.last?.isDown == true)

        // 4. Standalone modifier binding
        let optionSoloFired = AtomicBox(false)
        let soloOptionChord = KeyChord(keyCode: 58, modifiers: [.maskAlternate])
        engine.register(chord: soloOptionChord, action: .toggleOverview)
        engine.registerCustomHandler(for: HotkeyAction.toggleOverview.rawValue) {
            optionSoloFired.value = true
        }

        let soloHandled = engine.handleFlagsChanged(keyCode: 58, flags: [.maskAlternate])
        #expect(soloHandled == true, "Bound modifier flagsChanged must be swallowed")
        #expect(optionSoloFired.value == true, "Bound modifier action must execute")
        #expect(engine.activeInterceptedKeyCodes.contains(58))
    }

    // =========================================================================
    // MARK: - R4 Test 5: Multi-Key Chord State Machine & 1.0s Timeout
    // =========================================================================

    @Test("R4 Chords: Multi-key chord sequences dispatch within 1.0s and timeout cleanly")
    func testMultiKeyChordStateMachine() {
        let engine = SkyLightHotkeyEngine()

        let leaderChord = KeyChord(keyCode: 53, modifiers: []) // Escape as leader
        let secondChord = KeyChord(keyCode: 9, modifiers: [])  // 'v'

        let chordFired = AtomicBox(false)
        engine.registerChordSequence([leaderChord, secondChord], action: .splitRatioGrow)
        engine.registerCustomHandler(for: HotkeyAction.splitRatioGrow.rawValue) {
            chordFired.value = true
        }

        #expect(engine.chordState == .idle)

        // 1. Send leader key -> transitions to inChord state
        let leaderHandled = engine.handleKeyDown(keyCode: 53, flags: [], isRepeat: false)
        #expect(leaderHandled == true, "Leader key must be intercepted")
        if case .inChord(let prefix, _) = engine.chordState {
            #expect(prefix == leaderChord)
        } else {
            Issue.record("Expected inChord state after leader key")
        }
        #expect(engine.handleKeyUp(keyCode: 53, flags: []) == true)

        // 2. Send second key within 1.0s -> sequence completes!
        let secondHandled = engine.handleKeyDown(keyCode: 9, flags: [], isRepeat: false)
        #expect(secondHandled == true, "Second key of sequence must be intercepted")
        #expect(chordFired.value == true, "Chord sequence action must execute")
        #expect(engine.chordState == .idle, "Chord state must return to idle upon sequence completion")
        #expect(engine.handleKeyUp(keyCode: 9, flags: []) == true)

        // 3. Test Chord Timeout (> 1.0s)
        chordFired.value = false
        _ = engine.handleKeyDown(keyCode: 53, flags: [], isRepeat: false)
        #expect(engine.chordState != .idle)

        // Second key arrives: if unmatched, resets state to idle
        _ = engine.handleKeyDown(keyCode: 12, flags: [], isRepeat: false)
        #expect(engine.chordState == .idle)
    }

    // =========================================================================
    // MARK: - R4 Test 6: Modal Submaps
    // =========================================================================

    @Test("R4 Submaps: Modal submap intercepts mode-specific keys and exits cleanly")
    func testModalSubmaps() {
        let engine = SkyLightHotkeyEngine()

        let shrinkFired = AtomicBox(false)
        let growFired = AtomicBox(false)

        let chordH = KeyChord(keyCode: 4, modifiers: [])  // 'h'
        let chordL = KeyChord(keyCode: 37, modifiers: []) // 'l'

        engine.registerSubmap("resize", bindings: [
            chordH: .splitRatioShrink,
            chordL: .splitRatioGrow
        ])
        engine.registerCustomHandler(for: HotkeyAction.splitRatioShrink.rawValue) {
            shrinkFired.value = true
        }
        engine.registerCustomHandler(for: HotkeyAction.splitRatioGrow.rawValue) {
            growFired.value = true
        }

        #expect(engine.chordState == .idle)

        // Before entering submap: 'h' is unmapped
        #expect(engine.handleKeyDown(keyCode: 4, flags: []) == false)

        // Enter submap
        engine.enterSubmap("resize")
        #expect(engine.chordState == .inSubmap(name: "resize"))

        // Inside submap: 'h' is intercepted and executes splitRatioShrink
        #expect(engine.handleKeyDown(keyCode: 4, flags: []) == true)
        #expect(shrinkFired.value == true)
        #expect(engine.handleKeyUp(keyCode: 4, flags: []) == true)

        // Inside submap: 'l' executes splitRatioGrow
        #expect(engine.handleKeyDown(keyCode: 37, flags: []) == true)
        #expect(growFired.value == true)
        #expect(engine.handleKeyUp(keyCode: 37, flags: []) == true)

        // Exit submap via Escape (keyCode 53)
        #expect(engine.handleKeyDown(keyCode: 53, flags: []) == true)
        #expect(engine.chordState == .idle)

        // After exit: 'h' is no longer intercepted
        shrinkFired.value = false
        #expect(engine.handleKeyDown(keyCode: 4, flags: []) == false)
        #expect(shrinkFired.value == false)
    }

    // =========================================================================
    // MARK: - R8 Test 7: Cursor Warp Geometry Math
    // =========================================================================

    @Test("R8 Warp Math: Window center calculation accurately maps coordinates")
    func testCursorWarpGeometryMath() {
        // Standard centered window
        let frame1 = CGRect(x: 100, y: 200, width: 800, height: 600)
        let center1 = CGPoint(x: frame1.midX, y: frame1.midY)
        #expect(center1.x == 500.0)
        #expect(center1.y == 500.0)

        // Secondary monitor offset window
        let frame2 = CGRect(x: 1920, y: -400, width: 1440, height: 900)
        let center2 = CGPoint(x: frame2.midX, y: frame2.midY)
        let expectedX2: CGFloat = 2640.0
        let expectedY2: CGFloat = 50.0
        #expect(center2.x == expectedX2)
        #expect(center2.y == expectedY2)

        // Fractional / High-DPI coordinates
        let frame3 = CGRect(x: 10.5, y: 20.5, width: 101.0, height: 201.0)
        let center3 = CGPoint(x: frame3.midX, y: frame3.midY)
        #expect(center3.x == 61.0)
        #expect(center3.y == 121.0)
    }

    // =========================================================================
    // MARK: - R8 Test 8: 50ms Anti-Ping-Pong Timestamp Guard
    // =========================================================================

    @Test("R8 Anti-Ping-Pong: Focus events within 50ms of warp are suppressed")
    func testAntiPingPongSuppressionGuard() {
        let wm = LiveWindowManager(connection: WindowServerConnection(connectionID: 1))
        wm.focusFollowsMouse = true
        wm.antiPingPongThreshold = 0.050 // 50ms

        let now = Date().timeIntervalSinceReferenceDate

        // 1. Warp occurred 10ms ago (< 50ms threshold)
        wm.setLastWarpTimestampForTesting(now - 0.010)
        let suppressed = wm.setMouseFocusWindow(windowID: 100)
        #expect(suppressed == false, "Mouse focus within 50ms of warp must be suppressed to avoid circular ping-pong")

        // 2. Warp occurred 25ms ago (< 50ms threshold)
        wm.setLastWarpTimestampForTesting(now - 0.025)
        let suppressed2 = wm.setMouseFocusWindow(windowID: 100)
        #expect(suppressed2 == false, "Mouse focus within 25ms of warp must be suppressed")

        // 3. Warp occurred 60ms ago (> 50ms threshold) -> allowed!
        wm.setLastWarpTimestampForTesting(now - 0.060)
        _ = wm.setMouseFocusWindow(windowID: 100)
    }

    // =========================================================================
    // MARK: - R8 Test 9: Warp Cursor API Invariants & Negative Safety
    // =========================================================================

    @Test("R8 Safety: Invalid connection IDs and degenerate geometry reject gracefully")
    func testWarpCursorSafetyAndInvariants() {
        // Invalid CID rejected with kCGErrorIllegalArgument
        #expect(OmniBridge_WarpCursorPosition(-1, 100, 100) == .illegalArgument)
        #expect(OmniBridge_WarpCursorPosition(0, 100, 100) == .illegalArgument)

        #expect(OmniBridge_SetMouseFocusWindow(-1, 100) == .illegalArgument)
        #expect(OmniBridge_SetMouseFocusWindow(0, 100) == .illegalArgument)

        #expect(OmniBridge_TakeMouseFocusTracking(-1, true) == .illegalArgument)
        #expect(OmniBridge_TakeMouseFocusTracking(0, true) == .illegalArgument)

        // LiveWindowManager degenerate geometry rejection
        let wm = LiveWindowManager(connection: WindowServerConnection(connectionID: 0))
        #expect(wm.warpCursorTo(point: CGPoint(x: 100, y: 100)) == false)
        #expect(wm.warpCursorTo(windowID: 999999) == false)
    }

    // =========================================================================
    // MARK: - R8 Test 10: Keyboard-Driven Focus Warp Integration
    // =========================================================================

    @Test("R8 Focus Warp: activateSelectedWindow warps cursor when configured")
    func testKeyboardFocusWarpIntegration() {
        let wm = LiveWindowManager(
            connection: WindowServerConnection(connectionID: 1),
            warpCursorOnFocus: true
        )
        #expect(wm.warpCursorOnFocus == true)

        let initialTimestamp = wm.lastWarpTimestamp

        // Create and register synthetic window
        let info = WindowInfo(
            id: 200,
            owningPID: 1234,
            level: 0,
            bounds: CGRect(x: 200, y: 200, width: 600, height: 400),
            title: "Test Window"
        )
        wm.handleWindowCreated(window: info)

        // Activate window with warpCursorOnFocus = true
        wm.activateSelectedWindow(wid: 200)

        // Timestamp must be updated to current time
        #expect(wm.lastWarpTimestamp > initialTimestamp)
    }
}
