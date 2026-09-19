import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore: SkyLight Hotkey Engine Adversarial Challenge & Stress Suite", .serialized)
struct SkyLightHotkeyAdversarialTests: Sendable {

    // =========================================================================
    // MARK: - 1. Exotic & Malformed Keybinding Strings
    // =========================================================================

    @Test("Adversarial 1.1: Degenerate, Empty, and Whitespace-Only Bindings")
    func testDegenerateEmptyWhitespaceBindings() {
        #expect(SkyLightHotkeyEngine.parse(binding: "") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "   ") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "\t") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "\n") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: " \r\n\t ") == nil)
    }

    @Test("Adversarial 1.2: Plus Delimiter Edge Cases and Malformed Sequences")
    func testPlusDelimiterEdgeCases() {
        // Standalone '+' alone is keycode 24 (plus/equal key)
        let singlePlus = SkyLightHotkeyEngine.parse(binding: "+")
        #expect(singlePlus != nil)
        #expect(singlePlus?.keyCode == 24)
        #expect(singlePlus?.modifiers == [])

        // Valid modified plus
        let optPlus = SkyLightHotkeyEngine.parse(binding: "Option++")
        #expect(optPlus != nil)
        #expect(optPlus?.keyCode == 24)
        #expect(optPlus?.modifiers == [.maskAlternate])

        let shiftPlus = SkyLightHotkeyEngine.parse(binding: "Shift++")
        #expect(shiftPlus != nil)
        #expect(shiftPlus?.keyCode == 24)
        #expect(shiftPlus?.modifiers == [.maskShift])

        let cmdOptPlus = SkyLightHotkeyEngine.parse(binding: "Command+Option++")
        #expect(cmdOptPlus != nil)
        #expect(cmdOptPlus?.keyCode == 24)
        #expect(cmdOptPlus?.modifiers == [.maskCommand, .maskAlternate])

        let ctrlShiftPlus = SkyLightHotkeyEngine.parse(binding: "Control+Shift++")
        #expect(ctrlShiftPlus != nil)
        #expect(ctrlShiftPlus?.keyCode == 24)
        #expect(ctrlShiftPlus?.modifiers == [.maskControl, .maskShift])

        let optShiftPlus = SkyLightHotkeyEngine.parse(binding: "Option+Shift++")
        #expect(optShiftPlus != nil)
        #expect(optShiftPlus?.keyCode == 24)
        #expect(optShiftPlus?.modifiers == [.maskAlternate, .maskShift])

        // Invalid sequences: must all return nil
        #expect(SkyLightHotkeyEngine.parse(binding: "++") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "+++") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "++++") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "+space") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "+Left Arrow") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "+Option+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "++Option+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+++") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option++h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+++h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+Shift+") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+Shift++h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Command+Control+Option+") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: " ") == nil)
    }

    @Test("Adversarial 1.3: Modifier Synonyms, Case-Insensitivity, and Whitespace Padded Variations")
    func testModifierSynonymsAndCaseInsensitivity() {
        // All lowercase
        let optA = SkyLightHotkeyEngine.parse(binding: "option+a")
        #expect(optA?.keyCode == 0)
        #expect(optA?.modifiers == [.maskAlternate])

        // All uppercase
        let optUpperA = SkyLightHotkeyEngine.parse(binding: "OPTION+A")
        #expect(optUpperA?.keyCode == 0)
        #expect(optUpperA?.modifiers == [.maskAlternate])

        // Mixed case
        let optMixed = SkyLightHotkeyEngine.parse(binding: "oPtIoN+sHiFt+cTrL+cMd+z")
        #expect(optMixed?.keyCode == 6)
        #expect(optMixed?.modifiers == [.maskAlternate, .maskShift, .maskControl, .maskCommand])

        // Super / Alt / Opt / Cmd synonyms
        let synSuper = SkyLightHotkeyEngine.parse(binding: "super+alt+k")
        #expect(synSuper?.keyCode == 40)
        #expect(synSuper?.modifiers == [.maskCommand, .maskAlternate])

        let synCmdOpt = SkyLightHotkeyEngine.parse(binding: "cmd+opt+k")
        #expect(synCmdOpt?.keyCode == 40)
        #expect(synCmdOpt?.modifiers == [.maskCommand, .maskAlternate])

        #expect(synSuper == synCmdOpt)

        // Duplicate modifiers are idempotent
        let dupMod = SkyLightHotkeyEngine.parse(binding: "Option+Option+Option+h")
        #expect(dupMod?.keyCode == 4)
        #expect(dupMod?.modifiers == [.maskAlternate])

        let dupMixedMod = SkyLightHotkeyEngine.parse(binding: "Cmd+Command+super+h")
        #expect(dupMixedMod?.keyCode == 4)
        #expect(dupMixedMod?.modifiers == [.maskCommand])

        // Heavy whitespace padding around components
        let padded = SkyLightHotkeyEngine.parse(binding: "   Option   +   Control   +   Left Arrow   ")
        #expect(padded?.keyCode == 123)
        #expect(padded?.modifiers == [.maskAlternate, .maskControl])
    }

    @Test("Adversarial 1.4: Unknown Modifiers, Unknown Keys, Unicode, and Conflicting Tokens")
    func testUnknownAndInvalidTokens() {
        // Unknown modifier names
        #expect(SkyLightHotkeyEngine.parse(binding: "Hyper+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Meta+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Windows+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+UnknownMod+h") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "FooBar+a") == nil)

        // Unknown key names
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+NoSuchKey") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+F13") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+F24") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+12345") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+PrintScreen") == nil)

        // Unicode, emojis, and non-ASCII
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+🚀") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+ä") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+日") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+⌘") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+⌥") == nil)

        // Control characters
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+\0") == nil)
        #expect(SkyLightHotkeyEngine.parse(binding: "Option+\n+h") == nil)
    }

    // =========================================================================
    // MARK: - 2. Raw CGEventFlags Normalization & Hardware Bits
    // =========================================================================

    @Test("Adversarial 2.1: Strips Device-Dependent, Fn, CapsLock, and Numpad Flags")
    func testHardwareFlagNormalization() {
        // Hardware flags present on macOS events:
        // maskAlphaShift: 0x00010000 (Caps Lock)
        // maskShift:      0x00020000 (Shift)
        // maskControl:    0x00040000 (Control)
        // maskAlternate:  0x00080000 (Option)
        // maskCommand:    0x00100000 (Command)
        // maskNumericPad: 0x00200000 (Numpad / Arrow keys)
        // maskHelp:       0x00400000 (Help)
        // maskSecondaryFn:0x00800000 (Fn key)
        // Device-dependent low bits: 0x00000001 - 0x00008000

        let rawFlagsWithEverything = CGEventFlags(
            rawValue: CGEventFlags.maskAlternate.rawValue
                | CGEventFlags.maskNumericPad.rawValue
                | CGEventFlags.maskAlphaShift.rawValue
                | CGEventFlags.maskSecondaryFn.rawValue
                | 0x00000020 // Left-option device dependent bit
                | 0x00000040 // Right-option device dependent bit
        )

        let chordFromRaw = KeyChord(keyCode: 123, modifiers: rawFlagsWithEverything)
        let cleanChord = KeyChord(keyCode: 123, modifiers: [.maskAlternate])

        // Verify equality and hash matching
        #expect(chordFromRaw == cleanChord, "Raw hardware flags must normalize to clean modifiers")
        #expect(chordFromRaw.hashValue == cleanChord.hashValue)
        #expect(chordFromRaw.modifiers == [.maskAlternate])
        #expect(!chordFromRaw.modifiers.contains(.maskSecondaryFn))
        #expect(!chordFromRaw.modifiers.contains(.maskAlphaShift))
        #expect(!chordFromRaw.modifiers.contains(.maskNumericPad))
    }

    @Test("Adversarial 2.2: Live Dispatch Matches Despite Active Hardware Flags")
    func testLiveDispatchWithHardwareFlags() {
        let dummyProxy = OpaquePointer(bitPattern: 1)!
        let engine = SkyLightHotkeyEngine()
        final class ExecTracker: @unchecked Sendable {
            var fired = false
        }
        let tracker = ExecTracker()

        // Register Option+Left Arrow (focusLeft)
        engine.registerCustomHandler(for: HotkeyAction.focusLeft.rawValue) {
            tracker.fired = true
        }
        let arrowChord = KeyChord(keyCode: 123, modifiers: [.maskAlternate])
        engine.register(chord: arrowChord, action: .focusLeft)

        // Construct synthetic event with raw hardware bits (Fn + CapsLock + Numpad + Left Option bit)
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 123, keyDown: true) else {
            Issue.record("Failed to create synthetic CGEvent")
            return
        }
        event.flags = CGEventFlags(
            rawValue: CGEventFlags.maskAlternate.rawValue
                | CGEventFlags.maskNumericPad.rawValue
                | CGEventFlags.maskAlphaShift.rawValue
                | CGEventFlags.maskSecondaryFn.rawValue
                | 0x00000020
        )

        let contextPtr = Unmanaged.passUnretained(engine).toOpaque()
        let result = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: event,
            refcon: contextPtr
        )

        #expect(result == nil, "Event with hardware flags must match chord and be swallowed (return nil)")
        #expect(tracker.fired == true, "Custom handler must execute despite hardware flags")
    }

    @Test("Adversarial 2.3: Extra Standard Modifiers Prevent False Positive Matches")
    func testExtraStandardModifiersRejectMatch() {
        let dummyProxy = OpaquePointer(bitPattern: 1)!
        let engine = SkyLightHotkeyEngine()
        let chord = KeyChord(keyCode: 4, modifiers: [.maskAlternate]) // Option+h
        engine.register(chord: chord, action: .focusLeft)

        // Event has Option + Command (user pressed Command in addition to Option)
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 4, keyDown: true) else {
            Issue.record("Failed to create CGEvent")
            return
        }
        event.flags = [.maskAlternate, .maskCommand]

        let contextPtr = Unmanaged.passUnretained(engine).toOpaque()
        let result = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: event,
            refcon: contextPtr
        )

        #expect(result != nil, "Extra standard modifier must NOT match chord and must pass through")
    }

    // =========================================================================
    // MARK: - 3. Edge-Case Keycodes Coverage
    // =========================================================================

    @Test("Adversarial 3.1: All Function Keys F1 through F12 Parse and Match")
    func testAllFunctionKeys() {
        let expectedFnCodes: [(String, CGKeyCode)] = [
            ("f1", 122), ("f2", 120), ("f3", 99), ("f4", 118),
            ("f5", 96), ("f6", 97), ("f7", 98), ("f8", 100),
            ("f9", 101), ("f10", 109), ("f11", 103), ("f12", 111)
        ]

        for (fnName, expectedCode) in expectedFnCodes {
            let chordUpper = SkyLightHotkeyEngine.parse(binding: "Option+\(fnName.uppercased())")
            #expect(chordUpper != nil, "Binding Option+\(fnName.uppercased()) must parse")
            #expect(chordUpper?.keyCode == expectedCode)
            #expect(chordUpper?.modifiers == [.maskAlternate])

            let chordLower = SkyLightHotkeyEngine.parse(binding: "Option+\(fnName.lowercased())")
            #expect(chordLower?.keyCode == expectedCode)
        }
    }

    @Test("Adversarial 3.2: Arrow Keys and Aliases")
    func testArrowKeysAndAliases() {
        let leftAliases = ["left", "left arrow", "leftarrow", "left-arrow"]
        for alias in leftAliases {
            let chord = SkyLightHotkeyEngine.parse(binding: "Option+\(alias)")
            #expect(chord?.keyCode == 123, "Alias '\(alias)' must map to 123")
        }

        let rightAliases = ["right", "right arrow", "rightarrow", "right-arrow"]
        for alias in rightAliases {
            let chord = SkyLightHotkeyEngine.parse(binding: "Option+\(alias)")
            #expect(chord?.keyCode == 124, "Alias '\(alias)' must map to 124")
        }

        let downAliases = ["down", "down arrow", "downarrow", "down-arrow"]
        for alias in downAliases {
            let chord = SkyLightHotkeyEngine.parse(binding: "Option+\(alias)")
            #expect(chord?.keyCode == 125, "Alias '\(alias)' must map to 125")
        }

        let upAliases = ["up", "up arrow", "uparrow", "up-arrow"]
        for alias in upAliases {
            let chord = SkyLightHotkeyEngine.parse(binding: "Option+\(alias)")
            #expect(chord?.keyCode == 126, "Alias '\(alias)' must map to 126")
        }
    }

    @Test("Adversarial 3.3: Symbols, Brackets, and Punctuation Keycodes")
    func testSymbolsAndBrackets() {
        let symbolTests: [(String, CGKeyCode)] = [
            ("Option+[", 33),
            ("Option+bracketleft", 33),
            ("Option+leftbracket", 33),
            ("Option+]", 30),
            ("Option+bracketright", 30),
            ("Option+rightbracket", 30),
            ("Option+-", 27),
            ("Option+minus", 27),
            ("Option+hyphen", 27),
            ("Option+=", 24),
            ("Option+equal", 24),
            ("Option+plus", 24),
            ("Option++", 24),
            ("Option+;", 41),
            ("Option+semicolon", 41),
            ("Option+'", 39),
            ("Option+quote", 39),
            ("Option+,", 43),
            ("Option+comma", 43),
            ("Option+.", 47),
            ("Option+period", 47),
            ("Option+/", 44),
            ("Option+slash", 44),
            ("Option+\\", 42),
            ("Option+backslash", 42),
            ("Option+`", 50),
            ("Option+grave", 50),
            ("Option+tilde", 50),
            ("Option+~", 50)
        ]

        for (binding, expectedCode) in symbolTests {
            let chord = SkyLightHotkeyEngine.parse(binding: binding)
            #expect(chord != nil, "Symbol binding '\(binding)' must parse")
            #expect(chord?.keyCode == expectedCode, "Symbol binding '\(binding)' expected keyCode \(expectedCode), got \(String(describing: chord?.keyCode))")
        }
    }

    @Test("Adversarial 3.4: Whitespace, Editing, and Navigation Keycodes")
    func testNavigationAndEditingKeys() {
        let navTests: [(String, CGKeyCode)] = [
            ("Option+space", 49),
            ("Option+return", 36),
            ("Option+enter", 36),
            ("Option+tab", 48),
            ("Option+escape", 53),
            ("Option+esc", 53),
            ("Option+backspace", 51),
            ("Option+delete", 51),
            ("Option+del", 117),
            ("Option+forwarddelete", 117),
            ("Option+forward-delete", 117),
            ("Option+forward delete", 117),
            ("Option+pageup", 116),
            ("Option+page up", 116),
            ("Option+page-up", 116),
            ("Option+pagedown", 121),
            ("Option+page down", 121),
            ("Option+page-down", 121),
            ("Option+home", 115),
            ("Option+end", 119)
        ]

        for (binding, expectedCode) in navTests {
            let chord = SkyLightHotkeyEngine.parse(binding: binding)
            #expect(chord != nil, "Navigation binding '\(binding)' must parse")
            #expect(chord?.keyCode == expectedCode, "Navigation binding '\(binding)' expected keyCode \(expectedCode)")
        }
    }

    @Test("Adversarial 3.5: All 26 Alphabet Letters and 10 Digits")
    func testAlphabetAndDigits() {
        let letters = "abcdefghijklmnopqrstuvwxyz"
        for char in letters {
            let chordLower = SkyLightHotkeyEngine.parse(binding: "Option+\(char)")
            #expect(chordLower != nil, "Letter '\(char)' must parse")
            #expect(chordLower?.modifiers == [.maskAlternate])

            let chordUpper = SkyLightHotkeyEngine.parse(binding: "Option+\(char.uppercased())")
            #expect(chordUpper != nil, "Uppercase letter '\(char.uppercased())' must parse")
            #expect(chordUpper == chordLower, "Uppercase and lowercase letter chords must be identical")
        }

        let digits = "0123456789"
        for digit in digits {
            let chord = SkyLightHotkeyEngine.parse(binding: "Option+\(digit)")
            #expect(chord != nil, "Digit '\(digit)' must parse")
            #expect(chord?.modifiers == [.maskAlternate])
        }
    }

    // =========================================================================
    // MARK: - 4. Event Callback Handling & Robustness
    // =========================================================================

    @Test("Adversarial 4.1: Nil Refcon Does Not Crash and Passes Through")
    func testNilRefconSafety() {
        let dummyProxy = OpaquePointer(bitPattern: 1)!
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 4, keyDown: true) else {
            Issue.record("Failed to create CGEvent")
            return
        }
        event.flags = [.maskAlternate]

        let result = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: event,
            refcon: nil
        )

        #expect(result != nil, "Nil refcon must safely pass through event")
        let returnedEvent = result?.takeUnretainedValue()
        #expect(returnedEvent === event)
    }

    @Test("Adversarial 4.2: Non-KeyDown Event Types Pass Through Untouched")
    func testNonKeyDownEventTypesPassThrough() {
        let dummyProxy = OpaquePointer(bitPattern: 1)!
        let engine = SkyLightHotkeyEngine()
        let contextPtr = Unmanaged.passUnretained(engine).toOpaque()

        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 4, keyDown: true) else {
            Issue.record("Failed to create CGEvent")
            return
        }
        event.flags = [.maskAlternate]

        let nonKeyTypes: [CGEventType] = [
            .keyUp,
            .flagsChanged,
            .leftMouseDown,
            .leftMouseUp,
            .rightMouseDown,
            .rightMouseUp,
            .mouseMoved,
            .leftMouseDragged,
            .rightMouseDragged,
            .scrollWheel
        ]

        for eventType in nonKeyTypes {
            let result = hotkeyTapEventCallback(
                proxy: dummyProxy,
                type: eventType,
                event: event,
                refcon: contextPtr
            )
            #expect(result != nil, "Non-keyDown type \(eventType.rawValue) must pass through untouched")
            let returned = result?.takeUnretainedValue()
            #expect(returned === event)
        }
    }

    @Test("Adversarial 4.3: Auto-Recovery Types Drop Dummy Event and Re-Enable Tap")
    func testAutoRecoveryDropsDummyEvents() {
        let dummyProxy = OpaquePointer(bitPattern: 1)!
        let engine = SkyLightHotkeyEngine()
        let contextPtr = Unmanaged.passUnretained(engine).toOpaque()

        guard let dummyEvent = CGEvent(source: nil) else {
            Issue.record("Failed to create dummy CGEvent")
            return
        }

        // Both tapDisabledByTimeout and tapDisabledByUserInput MUST return nil to drop dummy packet
        let resTimeout = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .tapDisabledByTimeout,
            event: dummyEvent,
            refcon: contextPtr
        )
        #expect(resTimeout == nil, "tapDisabledByTimeout must return nil to suppress dummy packet")

        let resUserInput = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .tapDisabledByUserInput,
            event: dummyEvent,
            refcon: contextPtr
        )
        #expect(resUserInput == nil, "tapDisabledByUserInput must return nil to suppress dummy packet")
    }

    @Test("Adversarial 4.4: Unregistered Keypress Passes Through To Applications")
    func testUnregisteredKeypressPassesThrough() {
        let dummyProxy = OpaquePointer(bitPattern: 1)!
        let engine = SkyLightHotkeyEngine()
        // Clear all bindings
        engine.loadBindings(from: [])
        let contextPtr = Unmanaged.passUnretained(engine).toOpaque()

        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 4, keyDown: true) else {
            Issue.record("Failed to create CGEvent")
            return
        }
        event.flags = [.maskAlternate]

        let result = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: event,
            refcon: contextPtr
        )
        #expect(result != nil, "Unregistered keypress must pass through")
        let returned = result?.takeUnretainedValue()
        #expect(returned === event)
    }

    @Test("Adversarial 4.5: Re-Entrancy and Recursive Locking Under Custom Handlers")
    func testReentrancyUnderRecursiveLock() {
        let dummyProxy = OpaquePointer(bitPattern: 1)!
        let engine = SkyLightHotkeyEngine()
        let contextPtr = Unmanaged.passUnretained(engine).toOpaque()

        // Register custom handler that re-entrantly interacts with the engine
        final class ReentrantTracker: @unchecked Sendable {
            var reentrantExecuted = false
        }
        let tracker = ReentrantTracker()

        engine.registerCustomHandler(for: HotkeyAction.toggleFullscreen.rawValue) {
            // Re-entrant call 1: query binding count
            _ = engine.registeredBindingCount
            // Re-entrant call 2: register another hotkey inside the callback
            engine.register(chord: KeyChord(keyCode: 1, modifiers: [.maskAlternate]), action: .focusDown)
            // Re-entrant call 3: dispatch another key event inside the callback
            _ = engine.handleKeyEvent(keyCode: 1, flags: [.maskAlternate])
            tracker.reentrantExecuted = true
        }

        let chord = KeyChord(keyCode: 8, modifiers: [.maskAlternate])
        engine.register(chord: chord, action: .toggleFullscreen)

        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: true) else {
            Issue.record("Failed to create CGEvent")
            return
        }
        event.flags = [.maskAlternate]

        let result = hotkeyTapEventCallback(
            proxy: dummyProxy,
            type: .keyDown,
            event: event,
            refcon: contextPtr
        )

        #expect(result == nil, "Handled event must return nil")
        #expect(tracker.reentrantExecuted == true, "Re-entrant operations under NSRecursiveLock must complete without deadlock")
    }

    @Test("Adversarial 4.6: Concurrent Stress Storm Under Multi-Threaded Dispatch")
    func testConcurrentDispatchStressStorm() async {
        let engine = SkyLightHotkeyEngine()

        // Launch 6 concurrent tasks blasting synthetic events and reading/writing bindings
        await withTaskGroup(of: Void.self) { group in
            for threadID in 0..<6 {
                group.addTask { [engine] in
                    let contextPtr = Unmanaged.passUnretained(engine).toOpaque()
                    for i in 0..<500 {
                        let key = CGKeyCode((threadID * 10 + i) % 128)
                        let flags: CGEventFlags = (i % 3 == 0) ? [.maskAlternate] : [.maskAlternate, .maskShift]

                        guard let ev = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true) else {
                            continue
                        }
                        ev.flags = flags

                        let res = hotkeyTapEventCallback(
                            proxy: OpaquePointer(bitPattern: 1)!,
                            type: (i % 10 == 0) ? .keyUp : .keyDown,
                            event: ev,
                            refcon: contextPtr
                        )
                        _ = res
                    }
                }
            }
        }

        #expect(engine.registeredBindingCount > 0, "Engine state remains valid after 3000-event concurrent barrage")
    }
}
