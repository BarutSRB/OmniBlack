import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite", .serialized)
struct SkyLightHotkeyEngineTests {

    private let dummyProxy = OpaquePointer(bitPattern: 1)!

    // =========================================================================
    // MARK: - Test 1: KeyChord String Parsing
    // =========================================================================

    @Test("Test 1: KeyChord String Parsing for Modifiers, Single Keys, Arrows, Symbols, Brackets, Aliases")
    func testKeyChordStringParsing() {
        // 1. Standard single keys and modifiers
        let optH = SkyLightHotkeyEngine.parse(binding: "Option+h")
        #expect(optH != nil)
        #expect(optH?.keyCode == 4)
        #expect(optH?.modifiers == [.maskAlternate])

        let cmdShiftReturn = SkyLightHotkeyEngine.parse(binding: "Command+Shift+Return")
        #expect(cmdShiftReturn != nil)
        #expect(cmdShiftReturn?.keyCode == 36)
        #expect(cmdShiftReturn?.modifiers == [.maskCommand, .maskShift])

        let ctrlOptA = SkyLightHotkeyEngine.parse(binding: "Control+Option+a")
        #expect(ctrlOptA != nil)
        #expect(ctrlOptA?.keyCode == 0)
        #expect(ctrlOptA?.modifiers == [.maskControl, .maskAlternate])

        // 2. Arrow keys and hyphenated aliases
        let leftArrow = SkyLightHotkeyEngine.parse(binding: "Option+Left Arrow")
        #expect(leftArrow?.keyCode == 123)
        #expect(leftArrow?.modifiers == [.maskAlternate])

        let leftHyphen = SkyLightHotkeyEngine.parse(binding: "Option+left-arrow")
        #expect(leftHyphen?.keyCode == 123)
        #expect(leftHyphen?.modifiers == [.maskAlternate])

        let rightArrow = SkyLightHotkeyEngine.parse(binding: "Option+Right")
        #expect(rightArrow?.keyCode == 124)

        let downArrow = SkyLightHotkeyEngine.parse(binding: "Control+Option+Down Arrow")
        #expect(downArrow?.keyCode == 125)
        #expect(downArrow?.modifiers == [.maskControl, .maskAlternate])

        let upArrow = SkyLightHotkeyEngine.parse(binding: "Option+Up")
        #expect(upArrow?.keyCode == 126)

        // 3. Modifier synonyms and case-insensitivity
        let synSuperAltJ = SkyLightHotkeyEngine.parse(binding: "super+alt+j")
        #expect(synSuperAltJ?.keyCode == 38)
        #expect(synSuperAltJ?.modifiers == [.maskCommand, .maskAlternate])

        let synCmdOptK = SkyLightHotkeyEngine.parse(binding: "cmd+opt+k")
        #expect(synCmdOptK?.keyCode == 40)
        #expect(synCmdOptK?.modifiers == [.maskCommand, .maskAlternate])

        let synCtrlEnter = SkyLightHotkeyEngine.parse(binding: "ctrl+shift+enter")
        #expect(synCtrlEnter?.keyCode == 36)
        #expect(synCtrlEnter?.modifiers == [.maskControl, .maskShift])

        // 4. Excessive whitespace trimming
        let padded = SkyLightHotkeyEngine.parse(binding: "   Option   +   Shift   +   Return   ")
        #expect(padded?.keyCode == 36)
        #expect(padded?.modifiers == [.maskAlternate, .maskShift])

        // 5. Symbols, brackets, and punctuation
        let bRight = SkyLightHotkeyEngine.parse(binding: "Option+BracketRight")
        #expect(bRight?.keyCode == 30)

        let bLeft = SkyLightHotkeyEngine.parse(binding: "Option+BracketLeft")
        #expect(bLeft?.keyCode == 33)

        let bRightBracket = SkyLightHotkeyEngine.parse(binding: "Option+]")
        #expect(bRightBracket?.keyCode == 30)

        let bLeftBracket = SkyLightHotkeyEngine.parse(binding: "Option+[")
        #expect(bLeftBracket?.keyCode == 33)

        let equalKey = SkyLightHotkeyEngine.parse(binding: "Option+Equal")
        #expect(equalKey?.keyCode == 24)

        let minusKey = SkyLightHotkeyEngine.parse(binding: "Option+Minus")
        #expect(minusKey?.keyCode == 27)

        let minusSym = SkyLightHotkeyEngine.parse(binding: "Option+-")
        #expect(minusSym?.keyCode == 27)

        let plusSym = SkyLightHotkeyEngine.parse(binding: "Option++")
        #expect(plusSym?.keyCode == 24)

        let plusNamed = SkyLightHotkeyEngine.parse(binding: "Option+Plus")
        #expect(plusNamed?.keyCode == 24)

        // 6. Overview hotkeys
        let optTab = SkyLightHotkeyEngine.parse(binding: "Option+Tab")
        #expect(optTab?.keyCode == 48)

        let optSpace = SkyLightHotkeyEngine.parse(binding: "Option+Space")
        #expect(optSpace?.keyCode == 49)

        let cmdOptSpace = SkyLightHotkeyEngine.parse(binding: "Command+Option+Space")
        #expect(cmdOptSpace?.keyCode == 49)
        #expect(cmdOptSpace?.modifiers == [.maskCommand, .maskAlternate])

        let cmdAltO = SkyLightHotkeyEngine.parse(binding: "Cmd+Alt+o")
        #expect(cmdAltO?.keyCode == 31)
        #expect(cmdAltO?.modifiers == [.maskCommand, .maskAlternate])

        // 7. Editing aliases: del, forward-delete, backspace, page navigation
        let del = SkyLightHotkeyEngine.parse(binding: "Option+del")
        #expect(del?.keyCode == 117)

        let fwdDel = SkyLightHotkeyEngine.parse(binding: "Option+forward-delete")
        #expect(fwdDel?.keyCode == 117)

        let bksp = SkyLightHotkeyEngine.parse(binding: "Option+backspace")
        #expect(bksp?.keyCode == 51)

        let pageUp = SkyLightHotkeyEngine.parse(binding: "Option+page-up")
        #expect(pageUp?.keyCode == 116)

        let pageDown = SkyLightHotkeyEngine.parse(binding: "Option+page-down")
        #expect(pageDown?.keyCode == 121)

        // 8. Degenerate, empty, and malformed rejection
        #expect(SkyLightHotkeyEngine.parse(binding: "") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "   ") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "UnknownModifier+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+NoSuchKeyEver") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "+++") == nil)
    }

    // =========================================================================
    // MARK: - Test 2: Event Tap Callback Invocation (Swallow vs Pass-Through)
    // =========================================================================

    @Test("Test 2: Event Tap Callback Invocation: Handled Events Swallowed (nil), Unhandled Passed Through")
    func testEventTapCallbackInvocation() {
        let wm = LiveWindowManager(engine: DwindleLayoutEngine(settings: .default))
        let engine = SkyLightHotkeyEngine(windowManager: wm)
        let contextPtr = Unmanaged.passUnretained(engine).toOpaque()

        final class CallbackTracker: @unchecked Sendable {
            var overviewCount = 0
            var reloadCount = 0
            var customCount = 0
        }
        let tracker = CallbackTracker()

        engine.onOverviewToggle = { tracker.overviewCount += 1 }
        engine.onConfigReloadRequested = { tracker.reloadCount += 1 }
        engine.registerCustomHandler(for: HotkeyAction.toggleFullscreen.rawValue) { tracker.customCount += 1 }

        // Register custom chord: Command+Option+c for toggleFullscreen
        let customChord = KeyChord(keyCode: 8, modifiers: [.maskCommand, .maskAlternate])
        engine.register(chord: customChord, action: .toggleFullscreen)

        // 1. Handled keyDown event: Option+Space (toggle_overview) -> returns nil (swallowed)
        guard let optSpaceEvent = CGEvent(keyboardEventSource: nil, virtualKey: 49, keyDown: true) else {
            Issue.record("Failed to create synthetic Option+Space CGEvent")
            return
        }
        optSpaceEvent.flags = [.maskAlternate]

        let optSpaceResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: optSpaceEvent,
            refcon: contextPtr
        )
        #expect(optSpaceResult == nil, "Handled Option+Space must return nil to swallow event from WindowServer")
        #expect(tracker.overviewCount == 1, "Overview toggle callback must be invoked")

        // 2. Handled keyDown event: Option+Shift+r (reload_config) -> returns nil (swallowed)
        guard let reloadEvent = CGEvent(keyboardEventSource: nil, virtualKey: 15, keyDown: true) else {
            Issue.record("Failed to create synthetic Option+Shift+r CGEvent")
            return
        }
        reloadEvent.flags = [.maskAlternate, .maskShift]

        let reloadResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: reloadEvent,
            refcon: contextPtr
        )
        #expect(reloadResult == nil, "Handled Option+Shift+r must return nil")
        #expect(tracker.reloadCount == 1)

        // 3. Handled custom keyDown event: Command+Option+c -> returns nil
        guard let customEvent = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: true) else {
            Issue.record("Failed to create synthetic Cmd+Opt+c CGEvent")
            return
        }
        customEvent.flags = [.maskCommand, .maskAlternate]

        let customResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: customEvent,
            refcon: contextPtr
        )
        #expect(customResult == nil)
        #expect(tracker.customCount == 1)

        // 4. Unhandled plain keypress: 'a' with no modifiers -> returns event pointer (passed through)
        guard let plainAEvent = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) else {
            Issue.record("Failed to create synthetic plain 'a' CGEvent")
            return
        }
        plainAEvent.flags = []

        let plainAResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: plainAEvent,
            refcon: contextPtr
        )
        #expect(plainAResult != nil, "Unhandled keypress must be passed through")
        let unmanagedPassThrough = plainAResult?.takeUnretainedValue()
        #expect(unmanagedPassThrough === plainAEvent)

        // 5. Unhandled modified keypress: Command+q -> returns event pointer (passed through)
        guard let cmdQEvent = CGEvent(keyboardEventSource: nil, virtualKey: 12, keyDown: true) else {
            Issue.record("Failed to create synthetic Cmd+q CGEvent")
            return
        }
        cmdQEvent.flags = [.maskCommand]

        let cmdQResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: cmdQEvent,
            refcon: contextPtr
        )
        #expect(cmdQResult != nil, "Cmd+q must be passed through to active applications")

        // 6. Symmetrical event suppression: keyUp for intercepted hotkey must be swallowed (nil)
        let keyUpInterceptedResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyUp,
            event: optSpaceEvent,
            refcon: contextPtr
        )
        #expect(keyUpInterceptedResult == nil, "Intercepted hotkey keyUp event must be swallowed symmetrically")

        // 6b. Non-intercepted keyUp event: passes through untouched (non-nil)
        let keyUpNonInterceptedResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyUp,
            event: plainAEvent,
            refcon: contextPtr
        )
        #expect(keyUpNonInterceptedResult != nil, "Non-intercepted keyUp event must pass through untouched")

        // 7. Nil refcon safety: returns event without crashing
        let nilRefconResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: optSpaceEvent,
            refcon: nil
        )
        #expect(nilRefconResult != nil, "Nil refcon must pass event through safely")
    }

    // =========================================================================
    // MARK: - Test 3: Auto-Recovery Callback
    // =========================================================================

    @Test("Test 3: Auto-Recovery Callback: Recovers on tapDisabledByTimeout and tapDisabledByUserInput and Returns nil")
    func testAutoRecoveryCallback() {
        let engine = SkyLightHotkeyEngine()
        let contextPtr = Unmanaged.passUnretained(engine).toOpaque()

        guard let dummyEvent = CGEvent(source: nil) else {
            Issue.record("Failed to create dummy CGEvent")
            return
        }

        // 1. Simulate kCGEventTapDisabledByTimeout
        let timeoutResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .tapDisabledByTimeout,
            event: dummyEvent,
            refcon: contextPtr
        )
        #expect(timeoutResult == nil, "Timeout disabled notification must return nil to drop invalid dummy packet")

        // 2. Simulate kCGEventTapDisabledByUserInput
        let userInputResult = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .tapDisabledByUserInput,
            event: dummyEvent,
            refcon: contextPtr
        )
        #expect(userInputResult == nil, "UserInput disabled notification must return nil to drop invalid dummy packet")

        // 3. Direct reEnableTap invocation safety
        engine.reEnableTap()
        #expect(true, "reEnableTap executed safely")
    }

    // =========================================================================
    // MARK: - Test 4: Zero Timeout & Global Hotkey Operating Mode via OmniBridge
    // =========================================================================

    @Test("Test 4: Zero Timeout, Global Hotkey Operating Mode, and Dynamic Symbol Resolution via OmniBridge")
    func testZeroTimeoutAndGlobalHotkeyOperatingMode() {
        // 1. Dynamic Symbol Resolution: verify un-prefixed and leading-underscore forms resolve identically
        let symCreateDirect = OmniBridge_ResolveSkyLightSymbol("SLSEventTapCreate")
        let symCreateUnder = OmniBridge_ResolveSkyLightSymbol("_SLSEventTapCreate")
        #expect(symCreateDirect != nil, "SLSEventTapCreate must resolve from SkyLight")
        #expect(symCreateUnder != nil, "_SLSEventTapCreate must resolve when stripped of leading underscore")
        #expect(symCreateDirect == symCreateUnder, "Both lookups must resolve to the identical entry point")

        let symTimeoutDirect = OmniBridge_ResolveSkyLightSymbol("SLSSetEventTapTimeout")
        let symTimeoutUnder = OmniBridge_ResolveSkyLightSymbol("_SLSSetEventTapTimeout")
        #expect(symTimeoutDirect != nil)
        #expect(symTimeoutUnder != nil)
        #expect(symTimeoutDirect == symTimeoutUnder)

        let symModeDirect = OmniBridge_ResolveSkyLightSymbol("SLSSetGlobalHotKeyOperatingMode")
        let symModeUnder = OmniBridge_ResolveSkyLightSymbol("_SLSSetGlobalHotKeyOperatingMode")
        #expect(symModeDirect != nil)
        #expect(symModeUnder != nil)
        #expect(symModeDirect == symModeUnder)

        // 2. Zero timeout watchdog invocation: verify setting 0.0 timeout passes cleanly
        OmniBridge_SetEventTapTimeout(nil, 0.0)

        // 3. Enable / disable event tap wrappers
        OmniBridge_EnableEventTap(nil, true)
        OmniBridge_EnableEventTap(nil, false)

        // 4. Parameter validation for SLSSetGlobalHotKeyOperatingMode
        let errNegative = OmniBridge_SetGlobalHotKeyOperatingMode(-1, Int32(kOmniGlobalHotKeyEnable))
        #expect(errNegative == .illegalArgument)

        let errZero = OmniBridge_SetGlobalHotKeyOperatingMode(0, Int32(kOmniGlobalHotKeyEnable))
        #expect(errZero == .illegalArgument)

        let conn = WindowServerConnection.current
        if conn.isActive && conn.connectionID > 0 {
            let errValid = OmniBridge_SetGlobalHotKeyOperatingMode(conn.connectionID, Int32(kOmniGlobalHotKeyEnable))
            #expect(errValid == .success, "Valid WindowServer connection ID must succeed with kCGErrorSuccess")
        }

        // 5. Engine lifecycle: start, idempotent restart, stop, idempotent stop
        let engine = SkyLightHotkeyEngine(connectionID: conn.connectionID)
        #expect(engine.isListening == false)

        let started = engine.start()
        if started {
            #expect(engine.isListening == true)
            #expect(engine.start() == true, "start() must be idempotent when already listening")

            engine.reEnableTap()

            engine.stop()
            #expect(engine.isListening == false)
            engine.stop()
            #expect(engine.isListening == false, "stop() must be idempotent when already stopped")
        }
    }

    // =========================================================================
    // MARK: - Test 5: Live Hotkey Re-Binding Stress under NSRecursiveLock
    // =========================================================================

    @Test("Test 5: Live Hotkey Re-Binding Stress under NSRecursiveLock (loadBindings Dynamic Swap)")
    func testLiveHotkeyRebindingStress() async {
        let engine = SkyLightHotkeyEngine()
        let initialCount = engine.registeredBindingCount
        #expect(initialCount > 0, "Default configuration must provide registered bindings")

        // Verify initial dispatch for Option+h (focus_left)
        let handledInitialH = engine.handleKeyEvent(keyCode: 4, flags: [.maskAlternate])
        #expect(handledInitialH == true)

        // Dynamic hotkey swap: rebind Option+h to swap_left, add Cmd+Shift+Return, remove Option+k
        let reloadedConfig = [
            HotkeyBinding(binding: "Option+h", action: "swap_left"),
            HotkeyBinding(binding: "Command+Shift+Return", action: "toggle_fullscreen")
        ]
        engine.loadBindings(from: reloadedConfig)

        #expect(engine.registeredBindingCount == 2)

        // Option+h remains handled
        #expect(engine.handleKeyEvent(keyCode: 4, flags: [.maskAlternate]) == true)

        // Option+k is now removed -> returns false (pass-through)
        #expect(engine.handleKeyEvent(keyCode: 40, flags: [.maskAlternate]) == false, "Removed binding must pass through immediately")

        // Command+Shift+Return was added -> returns true (handled)
        #expect(engine.handleKeyEvent(keyCode: 36, flags: [.maskCommand, .maskShift]) == true, "Added binding must be handled immediately")

        // Concurrent multi-task stress test: verify NSRecursiveLock protects bindings under heavy concurrent read/write
        await withTaskGroup(of: Void.self) { group in
            // 4 Reader tasks rapidly evaluating hotkeys
            for readerID in 0..<4 {
                group.addTask {
                    for i in 0..<400 {
                        let code = CGKeyCode((readerID * 20 + i) % 128)
                        let flags: CGEventFlags = (i % 2 == 0) ? [.maskAlternate] : [.maskCommand, .maskShift]
                        _ = engine.handleKeyEvent(keyCode: code, flags: flags)
                    }
                }
            }

            // 2 Writer tasks dynamically swapping bindings
            for writerID in 0..<2 {
                group.addTask {
                    for i in 0..<80 {
                        let configs = [
                            HotkeyBinding(binding: "Option+h", action: (i % 2 == 0) ? "focus_left" : "swap_left"),
                            HotkeyBinding(binding: "Option+j", action: "focus_down"),
                            HotkeyBinding(binding: "Option+k", action: "focus_up"),
                            HotkeyBinding(binding: "Option+l", action: "focus_right"),
                            HotkeyBinding(binding: "Option+Space", action: "toggle_overview"),
                            HotkeyBinding(binding: "Option+w\(writerID)_\(i)", action: "focus_left")
                        ]
                        engine.loadBindings(from: configs)
                    }
                }
            }
        }

        #expect(engine.registeredBindingCount >= 5, "Keymap must remain structurally intact after concurrent read/write stress")
    }

    // =========================================================================
    // MARK: - Test 6: Action Dispatch Mapping for Default Hotkeys
    // =========================================================================

    @Test("Test 6: Action Dispatch Mapping Verification for All Default Hotkeys")
    func testDefaultHotkeysActionDispatchMapping() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        let hotkeyEngine = SkyLightHotkeyEngine(windowManager: wm)

        // Seed window manager with mock active windows so directional and tree operations have valid targets
        let w1 = WindowInfo(id: 201, owningPID: 3000, level: 0, bounds: CGRect(x: 0, y: 0, width: 700, height: 600), title: "Window-A")
        let w2 = WindowInfo(id: 202, owningPID: 3001, level: 0, bounds: CGRect(x: 700, y: 0, width: 700, height: 600), title: "Window-B")
        let w3 = WindowInfo(id: 203, owningPID: 3002, level: 0, bounds: CGRect(x: 0, y: 600, width: 1400, height: 400), title: "Window-C")

        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowCreated(window: w3)
        wm.handleWindowFocused(windowID: 201)

        #expect(wm.focusedWindowID == 201)

        let defaults = OmniConfig.defaultHotkeys
        #expect(!defaults.isEmpty, "OmniConfig.defaultHotkeys must not be empty")

        // Track action execution
        final class ActionTracker: @unchecked Sendable {
            var overviewToggled = false
            var reloadRequested = false
        }
        let tracker = ActionTracker()
        hotkeyEngine.onOverviewToggle = { tracker.overviewToggled = true }
        hotkeyEngine.onConfigReloadRequested = { tracker.reloadRequested = true }

        // Verify every single default hotkey binding parses, maps to an action, and dispatches successfully
        for item in defaults {
            let chord = SkyLightHotkeyEngine.parse(binding: item.binding)
            #expect(chord != nil, "Default hotkey binding '\(item.binding)' must parse to a valid KeyChord")

            let action = HotkeyAction(rawValue: item.action)
            #expect(action != nil, "Default hotkey action '\(item.action)' must be a valid HotkeyAction")

            guard let chord = chord else { continue }
            let handled = hotkeyEngine.handleKeyEvent(keyCode: chord.keyCode, flags: chord.modifiers)
            #expect(handled == true, "Default hotkey '\(item.binding)' -> '\(item.action)' must return true (handled)")
        }

        #expect(tracker.overviewToggled == true, "toggle_overview must have been dispatched")
        #expect(tracker.reloadRequested == true, "reload_config must have been dispatched")

        // Verify all 27 HotkeyAction enum cases have valid string representations and can be registered
        for actionCase in HotkeyAction.allCases {
            #expect(!actionCase.rawValue.isEmpty)
            let testChord = KeyChord(keyCode: 100, modifiers: [.maskAlternate])
            hotkeyEngine.register(chord: testChord, action: actionCase)
            let dispatched = hotkeyEngine.handleKeyEvent(keyCode: 100, flags: [.maskAlternate])
            #expect(dispatched == true, "Action case '\(actionCase.rawValue)' must be handled")
        }
    }

    // =========================================================================
    // MARK: - Test 7: Adversarial Burst Disabled Cycles & Zero Dummy Event Leakage
    // =========================================================================

    @Test("Test 7: Adversarial: Burst Disabled Cycles (.tapDisabledByTimeout & .tapDisabledByUserInput) Unconditionally Return Nil with Zero Dummy Event Leakage")
    func testAdversarialBurstDisabledCyclesZeroLeakage() async {
        let engine = SkyLightHotkeyEngine()

        final class SafeCounter: @unchecked Sendable {
            private let lock = NSLock()
            private(set) var timeoutEvents = 0
            private(set) var userInputEvents = 0
            private(set) var nilResults = 0

            func record(type: CGEventType, result: Unmanaged<CGEvent>?) {
                lock.lock()
                defer { lock.unlock() }
                if type == .tapDisabledByTimeout {
                    timeoutEvents += 1
                } else if type == .tapDisabledByUserInput {
                    userInputEvents += 1
                }
                if result == nil {
                    nilResults += 1
                }
            }
        }

        let tracker = SafeCounter()

        // Concurrently dispatch 4,000 disabled events across 8 worker tasks
        await withTaskGroup(of: Void.self) { group in
            for taskIndex in 0..<8 {
                group.addTask {
                    let proxy: CGEventTapProxy = OpaquePointer(bitPattern: 0xDEADBEEF)!
                    let contextPtr = Unmanaged.passUnretained(engine).toOpaque()
                    for i in 0..<500 {
                        let eventType: CGEventType = (i % 2 == 0) ? .tapDisabledByTimeout : .tapDisabledByUserInput
                        guard let dummyEvent = CGEvent(source: nil) else { continue }
                        dummyEvent.flags = CGEventFlags(rawValue: UInt64((taskIndex * 1000 + i) & 0xFFFFFFFF))

                        let result = hotkeyTapEventCallback(
                            proxy: proxy,
                            type: eventType,
                            event: dummyEvent,
                            refcon: contextPtr
                        )

                        tracker.record(type: eventType, result: result)
                    }
                }
            }
        }

        // Oracle verification: Every single disabled event must return nil (swallowed, no dummy leakage)
        #expect(tracker.nilResults == 4000, "All 4,000 disabled events must unconditionally return nil")
        #expect(tracker.timeoutEvents == 2000, "Expected exactly 2,000 timeout events")
        #expect(tracker.userInputEvents == 2000, "Expected exactly 2,000 userInput events")

        // Interleaved recovery verification: Verify engine immediately and correctly handles valid hotkeys
        let postProxy: CGEventTapProxy = OpaquePointer(bitPattern: 0xDEADBEEF)!
        let postContextPtr = Unmanaged.passUnretained(engine).toOpaque()

        guard let validHotkey = CGEvent(keyboardEventSource: nil, virtualKey: 4, keyDown: true) else {
            Issue.record("Failed to create valid hotkey event")
            return
        }
        validHotkey.flags = [.maskAlternate] // Option+h (focus_left)

        let handledResult = hotkeyTapEventCallback(
            proxy: postProxy,
            type: .keyDown,
            event: validHotkey,
            refcon: postContextPtr
        )
        #expect(handledResult == nil, "Valid hotkey following disabled bursts must be handled (swallowed)")

        // Verify unhandled key is passed through immediately
        guard let unhandledKey = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) else {
            Issue.record("Failed to create unhandled key event")
            return
        }
        unhandledKey.flags = [] // 'a' with no modifiers

        let passThroughResult = hotkeyTapEventCallback(
            proxy: postProxy,
            type: .keyDown,
            event: unhandledKey,
            refcon: postContextPtr
        )
        #expect(passThroughResult != nil, "Unhandled keypress must be passed through immediately following recovery")
        #expect(passThroughResult?.takeUnretainedValue() === unhandledKey)
    }

    // =========================================================================
    // MARK: - Test 8: High-Concurrency Multithreaded Hot-Reloading Stress
    // =========================================================================

    @Test("Test 8: Adversarial: High-Concurrency Multithreaded Hot-Reloading: loadBindings vs Concurrent Callbacks")
    func testAdversarialHighConcurrencyMultithreadedHotReloading() async {
        let engine = SkyLightHotkeyEngine()

        final class Metrics: @unchecked Sendable {
            private let lock = NSLock()
            var handledCount = 0
            var passThroughCount = 0
            var reloadCount = 0
            var customCount = 0

            func incHandled() { lock.lock(); defer { lock.unlock() }; handledCount += 1 }
            func incPassThrough() { lock.lock(); defer { lock.unlock() }; passThroughCount += 1 }
            func incReload() { lock.lock(); defer { lock.unlock() }; reloadCount += 1 }
            func incCustom() { lock.lock(); defer { lock.unlock() }; customCount += 1 }
        }

        let metrics = Metrics()

        engine.registerCustomHandler(for: "stress_action") {
            metrics.incCustom()
        }

        // 12 Concurrent background tasks
        await withTaskGroup(of: Void.self) { group in
            // Reader Tasks 0..3: Hammer known and unknown key events through hotkeyTapEventCallback
            for readerID in 0..<4 {
                group.addTask {
                    let proxy: CGEventTapProxy = OpaquePointer(bitPattern: 0xDEADBEEF)!
                    let contextPtr = Unmanaged.passUnretained(engine).toOpaque()
                    for i in 0..<300 {
                        let isKnown = (i % 2 == 0)
                        let keycode: CGKeyCode = isKnown ? 4 : CGKeyCode((readerID * 30 + i) % 120) // 4 is 'h'
                        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keycode, keyDown: true) else { continue }
                        event.flags = isKnown ? [.maskAlternate] : []

                        let result = hotkeyTapEventCallback(
                            proxy: proxy,
                            type: .keyDown,
                            event: event,
                            refcon: contextPtr
                        )

                        if result == nil {
                            metrics.incHandled()
                        } else {
                            metrics.incPassThrough()
                        }
                    }
                }
            }

            // Reader Tasks 4..5: Hammer keyUp events (intercepted keys swallowed symmetrically, unintercepted pass through)
            for _ in 4..<6 {
                group.addTask {
                    let proxy: CGEventTapProxy = OpaquePointer(bitPattern: 0xDEADBEEF)!
                    let contextPtr = Unmanaged.passUnretained(engine).toOpaque()
                    for i in 0..<200 {
                        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(i % 128), keyDown: false) else { continue }
                        let result = hotkeyTapEventCallback(
                            proxy: proxy,
                            type: .keyUp,
                            event: event,
                            refcon: contextPtr
                        )
                        if result == nil {
                            metrics.incHandled()
                        } else {
                            metrics.incPassThrough()
                        }
                    }
                }
            }

            // Reader Tasks 6..7: Hammer disabled notifications concurrently
            for _ in 6..<8 {
                group.addTask {
                    let proxy: CGEventTapProxy = OpaquePointer(bitPattern: 0xDEADBEEF)!
                    let contextPtr = Unmanaged.passUnretained(engine).toOpaque()
                    for i in 0..<150 {
                        guard let event = CGEvent(source: nil) else { continue }
                        let t: CGEventType = (i % 2 == 0) ? .tapDisabledByTimeout : .tapDisabledByUserInput
                        let result = hotkeyTapEventCallback(
                            proxy: proxy,
                            type: t,
                            event: event,
                            refcon: contextPtr
                        )
                        #expect(result == nil, "Disabled events must always return nil")
                    }
                }
            }

            // Writer Task 0: Rapid full hotkey config reload
            group.addTask {
                for i in 0..<60 {
                    let bindings = [
                        HotkeyBinding(binding: "Option+h", action: (i % 2 == 0) ? "focus_left" : "swap_left"),
                        HotkeyBinding(binding: "Option+j", action: "focus_down"),
                        HotkeyBinding(binding: "Option+k", action: "focus_up"),
                        HotkeyBinding(binding: "Option+l", action: "focus_right"),
                        HotkeyBinding(binding: "Option+Space", action: "toggle_overview"),
                        HotkeyBinding(binding: "Control+Option+x", action: "toggle_fullscreen")
                    ]
                    engine.loadBindings(from: bindings)
                    metrics.incReload()
                }
            }

            // Writer Task 1: Bulk load with dynamically generated bindings
            group.addTask {
                for _ in 0..<50 {
                    var bindings: [HotkeyBinding] = []
                    for k in 0..<20 {
                        bindings.append(HotkeyBinding(binding: "Option+\(k)", action: "focus_left"))
                    }
                    engine.loadBindings(from: bindings)
                    metrics.incReload()
                }
            }

            // Writer Task 2: Individual chord registration and overrides
            group.addTask {
                for i in 0..<80 {
                    let chord = KeyChord(keyCode: CGKeyCode(i % 60), modifiers: [.maskAlternate])
                    engine.register(chord: chord, action: (i % 2 == 0) ? .focusLeft : .swapRight)
                }
            }

            // Writer Task 3: Custom action handler mutations and reEnableTap calls
            group.addTask {
                for i in 0..<80 {
                    engine.registerCustomHandler(for: "stress_action_\(i)") {
                        metrics.incCustom()
                    }
                    engine.reEnableTap()
                }
            }
        }

        #expect(metrics.reloadCount >= 110, "Writer tasks must have completed all hot-reload iterations")
        #expect(engine.registeredBindingCount > 0, "Keymap must remain populated and consistent after concurrent stress")

        // Final responsiveness check: engine remains fully responsive and operational
        let testChord = KeyChord(keyCode: 50, modifiers: [.maskAlternate])
        engine.register(chord: testChord, action: .toggleFloating)
        #expect(engine.handleKeyEvent(keyCode: 50, flags: [.maskAlternate]) == true)
    }

    // =========================================================================
    // MARK: - Test 9: Start / Stop Idempotency & Lifecycle Resilience
    // =========================================================================

    @Test("Test 9: Adversarial: Start / Stop Idempotency, Repeated Cycles & Concurrent Race Resilience")
    func testAdversarialStartStopIdempotencyAndConcurrentCycles() async {
        let engine = SkyLightHotkeyEngine()

        // 1. Sequential Idempotency: Multiple starts in a row
        for _ in 0..<10 {
            _ = engine.start()
        }
        let isStarted = engine.isListening

        // 2. Sequential Idempotency: Multiple stops in a row
        for _ in 0..<10 {
            engine.stop()
            #expect(engine.isListening == false, "Engine must be stopped")
        }

        // 3. Rapid Start / Stop Churn: 50 cycles
        for _ in 0..<50 {
            _ = engine.start()
            engine.stop()
            #expect(engine.isListening == false)
        }

        // 4. Concurrent Multithreaded Start/Stop Race across 6 tasks
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<6 {
                group.addTask {
                    for _ in 0..<30 {
                        if i % 2 == 0 {
                            _ = engine.start()
                        } else {
                            engine.stop()
                        }
                    }
                }
            }
        }

        // Clean termination after race
        engine.stop()
        #expect(engine.isListening == false, "Engine must be cleanly stopped after multi-threaded race")

        // Re-start check to verify internal state was not corrupted
        if isStarted {
            let restarted = engine.start()
            #expect(restarted == true)
            engine.stop()
            #expect(engine.isListening == false)
        }
    }

    // =========================================================================
    // MARK: - Test 10: Dynamic Symbol Resolution Fallback Safety in OmniBridge
    // =========================================================================

    @Test("Test 10: Adversarial: Dynamic Symbol Resolution Fallback Safety & C Bridge Invariants")
    func testAdversarialDynamicSymbolResolutionFallbackSafety() async {
        // 1. Adversarial string and pointer edge cases for OmniBridge_ResolveSkyLightSymbol
        #expect(OmniBridge_ResolveSkyLightSymbol(nil) == nil, "NULL symbol name must safely return NULL")
        #expect(OmniBridge_ResolveSkyLightSymbol("") == nil, "Empty symbol name must safely return NULL")
        #expect(OmniBridge_ResolveSkyLightSymbol("_") == nil, "Single underscore must safely return NULL")
        #expect(OmniBridge_ResolveSkyLightSymbol("__") == nil, "Double underscore must safely return NULL")
        #expect(OmniBridge_ResolveSkyLightSymbol("_____") == nil, "Multiple underscores must safely return NULL")

        // 2. Excessively long symbol string (buffer overflow challenge)
        let longSym = String(repeating: "Z", count: 4096)
        longSym.withCString { ptr in
            #expect(OmniBridge_ResolveSkyLightSymbol(ptr) == nil, "Massive symbol name must return NULL safely without buffer overrun")
        }

        // 3. Non-existent symbols
        #expect(OmniBridge_ResolveSkyLightSymbol("_NonExistentSkyLightFunction9999999_") == nil)
        #expect(OmniBridge_ResolveSkyLightSymbol("NonExistentSkyLightFunction9999999_") == nil)

        // 4. Exact dual-resolution parity for critical SkyLight hotkey symbols
        let requiredSymbols = [
            "SLSEventTapCreate",
            "SLEventTapCreate",
            "SLSSetEventTapTimeout",
            "SLEventTapEnable",
            "SLSSetGlobalHotKeyOperatingMode"
        ]

        for symName in requiredSymbols {
            let direct = OmniBridge_ResolveSkyLightSymbol(symName)
            let withUnderscore = OmniBridge_ResolveSkyLightSymbol("_\(symName)")
            #expect(direct != nil, "Symbol '\(symName)' must resolve")
            #expect(withUnderscore != nil, "Symbol '_\(symName)' must resolve")
            #expect(direct == withUnderscore, "Direct and leading-underscore lookups for '\(symName)' must yield identical pointer")
        }

        // 5. Concurrent resolution stress: 16 threads resolving simultaneously
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<16 {
                group.addTask {
                    for _ in 0..<100 {
                        let sym = (i % 2 == 0) ? "SLSEventTapCreate" : "_SLSSetEventTapTimeout"
                        let ptr = OmniBridge_ResolveSkyLightSymbol(sym)
                        #expect(ptr != nil)
                    }
                }
            }
        }

        // 6. C Bridge NULL safety for timeout and enable functions
        OmniBridge_SetEventTapTimeout(nil, 0.0)
        OmniBridge_SetEventTapTimeout(nil, -100.0)
        OmniBridge_SetEventTapTimeout(nil, Double.infinity)
        OmniBridge_SetEventTapTimeout(nil, Double.nan)

        OmniBridge_EnableEventTap(nil, true)
        OmniBridge_EnableEventTap(nil, false)

        // 7. C Bridge parameter validation for SLSSetGlobalHotKeyOperatingMode
        #expect(OmniBridge_SetGlobalHotKeyOperatingMode(-1, 0) == .illegalArgument)
        #expect(OmniBridge_SetGlobalHotKeyOperatingMode(-9999, 0) == .illegalArgument)
        #expect(OmniBridge_SetGlobalHotKeyOperatingMode(Int32.min, 0) == .illegalArgument)
        #expect(OmniBridge_SetGlobalHotKeyOperatingMode(0, 0) == .illegalArgument)
    }

    // =========================================================================
    // MARK: - Test 11: KeyChord Adversarial Fuzzing & Boundary Oracle
    // =========================================================================

    @Test("Test 11: Adversarial: KeyChord Adversarial Fuzzing & Boundary Parsing")
    func testAdversarialKeyChordFuzzing() {
        // 1. Single '+' character: must parse to keyCode 24 with no modifiers
        let plusSingle = SkyLightHotkeyEngine.parse(binding: "+")
        #expect(plusSingle != nil)
        #expect(plusSingle?.keyCode == 24)
        #expect(plusSingle?.modifiers == [])

        // 2. "Option++": must parse to keyCode 24 with Option modifier
        let optPlus = SkyLightHotkeyEngine.parse(binding: "Option++")
        #expect(optPlus != nil)
        #expect(optPlus?.keyCode == 24)
        #expect(optPlus?.modifiers == [.maskAlternate])

        // 3. "Control+Shift++": must parse to keyCode 24 with Control+Shift
        let ctrlShiftPlus = SkyLightHotkeyEngine.parse(binding: "Control+Shift++")
        #expect(ctrlShiftPlus != nil)
        #expect(ctrlShiftPlus?.keyCode == 24)
        #expect(ctrlShiftPlus?.modifiers == [.maskControl, .maskShift])

        // 4. Invalid plus sequences: must return nil
        #expect(SkyLightHotkeyEngine.parse(binding: "+++") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "++++") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+++") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+Shift+") == nil)

        // 5. Incomplete, malformed, and unrecognized inputs
        #expect(SkyLightHotkeyEngine.parse(binding: "") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "   ") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "\n\t") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "UnknownMod+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option++h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+NonExistentKey") == nil)

        // 6. Whitespace resilience around tokens
        let ws1 = SkyLightHotkeyEngine.parse(binding: "\tOption\t+\tLeft Arrow\t")
        #expect(ws1 != nil)
        #expect(ws1?.keyCode == 123)
        #expect(ws1?.modifiers == [.maskAlternate])

        // 7. KeyChord Hashable and Set deduplication invariant
        var chordSet: Set<KeyChord> = []
        let chordA = KeyChord(keyCode: 4, modifiers: [.maskAlternate])
        let chordB = KeyChord(keyCode: 4, modifiers: [.maskAlternate])
        let chordC = KeyChord(keyCode: 4, modifiers: [.maskAlternate, .maskShift])
        chordSet.insert(chordA)
        chordSet.insert(chordB)
        chordSet.insert(chordC)
        #expect(chordSet.count == 2, "Equal KeyChords must coalesce in Set")
        #expect(chordA == chordB)
        #expect(chordA != chordC)
    }
}
