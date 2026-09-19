# Milestone R4 Empirical Challenge Report: SkyLight Hotkey Engine & Downscale Adversarial Probing

**Agent**: `teamwork_preview_challenger_m4_1`  
**Role**: Empirical Challenger (critic, specialist)  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m4_1`  
**Date**: 2026-09-19T03:28:00Z  
**Verdict**: **REQUEST_CHANGES**

---

## 1. Observation

### 1.1 Direct Inspection & Command Executions

1. **Test Suite Failure in `SkyLightHotkeyEngineTests`**:
   - **Command**: `swift test --filter SkyLightHotkeyEngineTests`
   - **Result**: FAILED with exit code 1.
   - **Verbatim Output**:
     ```
     ◇ Suite "OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite" started.
     ✔ Test "Test 1: KeyChord String Parsing for Modifiers, Single Keys, Arrows, Symbols, Brackets, Aliases" passed after 0.001 seconds.
     ✔ Test "Test 2: Event Tap Callback Invocation: Handled Events Swallowed (nil), Unhandled Passed Through" passed after 0.025 seconds.
     ✔ Test "Test 3: Auto-Recovery Callback: Recovers on tapDisabledByTimeout and tapDisabledByUserInput and Returns nil" passed after 0.001 seconds.
     ✔ Test "Test 4: Zero Timeout, Global Hotkey Operating Mode, and Dynamic Symbol Resolution via OmniBridge" passed after 0.016 seconds.
     ✔ Test "Test 5: Live Hotkey Re-Binding Stress under NSRecursiveLock (loadBindings Dynamic Swap)" passed after 0.006 seconds.
     ✔ Test "Test 6: Action Dispatch Mapping Verification for All Default Hotkeys" passed after 0.058 seconds.
     ✔ Test "Test 7: Adversarial: Burst Disabled Cycles (.tapDisabledByTimeout & .tapDisabledByUserInput) Unconditionally Return Nil with Zero Dummy Event Leakage" passed after 0.002 seconds.
     ✔ Test "Test 8: Adversarial: High-Concurrency Multithreaded Hot-Reloading: loadBindings vs Concurrent Callbacks" passed after 0.071 seconds.
     ✔ Test "Test 9: Adversarial: Start / Stop Idempotency, Repeated Cycles & Concurrent Race Resilience" passed after 0.039 seconds.
     ✔ Test "Test 10: Adversarial: Dynamic Symbol Resolution Fallback Safety & C Bridge Invariants" passed after 0.004 seconds.
     ◇ Test "Test 11: Adversarial: KeyChord Adversarial Fuzzing & Boundary Parsing" started.
     ✘ Test "Test 11: Adversarial: KeyChord Adversarial Fuzzing & Boundary Parsing" recorded an issue at SkyLightHotkeyEngineTests.swift:896:9: Expectation failed: SkyLightHotkeyEngine.parse(binding: "+h") == nil
     ↳ SkyLightHotkeyEngine.parse(binding: "+h") == nil → false
     ↳   SkyLightHotkeyEngine.parse(binding: "+h") → KeyChord(keyCode: 4, modifiers: __C.CGEventFlags(rawValue: 0))
     ↳     some → KeyChord(keyCode: 4, modifiers: __C.CGEventFlags(rawValue: 0))
     ↳       keyCode → 4
     ↳       modifiers → CGEventFlags(rawValue: 0)
     ↳         rawValue → 0
     ✘ Test "Test 11: Adversarial: KeyChord Adversarial Fuzzing & Boundary Parsing" failed after 0.001 seconds with 1 issue.
     ✘ Suite "OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite" failed after 0.226 seconds with 1 issue.
     ✘ Test run with 11 tests in 1 suite failed after 0.226 seconds with 1 issue.
     ```

2. **Adversarial Suite Execution in `SkyLightHotkeyAdversarialTests`**:
   - **Command**: `swift test --filter SkyLightHotkeyAdversarialTests`
   - **Result**: FAILED with exit code 1.
   - **Verbatim Output**:
     ```
     ◇ Suite "OmniCore: SkyLight Hotkey Engine Adversarial Challenge & Stress Suite" started.
     ✔ Test "Adversarial 1.1: Degenerate, Empty, and Whitespace-Only Bindings" passed after 0.001 seconds.
     ◇ Test "Adversarial 1.2: Plus Delimiter Edge Cases and Malformed Sequences" started.
     ✘ Test "Adversarial 1.2: Plus Delimiter Edge Cases and Malformed Sequences" recorded an issue at SkyLightHotkeyAdversarialTests.swift:32:9: Expectation failed: SkyLightHotkeyEngine.parse(binding: "++") == nil
     ↳ // "++" is trailing delimiter with empty key -> rejected
     ↳ SkyLightHotkeyEngine.parse(binding: "++") == nil → false
     ↳   SkyLightHotkeyEngine.parse(binding: "++") → KeyChord(keyCode: 24, modifiers: __C.CGEventFlags(rawValue: 0))
     ↳     some → KeyChord(keyCode: 24, modifiers: __C.CGEventFlags(rawValue: 0))
     ↳       keyCode → 24
     ↳       modifiers → CGEventFlags(rawValue: 0)
     ↳         rawValue → 0
     ✘ Test "Adversarial 1.2: Plus Delimiter Edge Cases and Malformed Sequences" failed after 0.001 seconds with 1 issue.
     ✔ Test "Adversarial 1.3: Modifier Synonyms, Case-Insensitivity, and Whitespace Padded Variations" passed after 0.001 seconds.
     ✔ Test "Adversarial 1.4: Unknown Modifiers, Unknown Keys, Unicode, and Conflicting Tokens" passed after 0.001 seconds.
     ✔ Test "Adversarial 2.1: Strips Device-Dependent, Fn, CapsLock, and Numpad Flags" passed after 0.001 seconds.
     ✔ Test "Adversarial 2.2: Live Dispatch Matches Despite Active Hardware Flags" passed after 0.020 seconds.
     ✔ Test "Adversarial 2.3: Extra Standard Modifiers Prevent False Positive Matches" passed after 0.001 seconds.
     ✔ Test "Adversarial 3.1: All Function Keys F1 through F12 Parse and Match" passed after 0.001 seconds.
     ✔ Test "Adversarial 3.2: Arrow Keys and Aliases" passed after 0.001 seconds.
     ✔ Test "Adversarial 3.3: Symbols, Brackets, and Punctuation Keycodes" passed after 0.001 seconds.
     ✔ Test "Adversarial 3.4: Whitespace, Editing, and Navigation Keycodes" passed after 0.001 seconds.
     ✔ Test "Adversarial 3.5: All 26 Alphabet Letters and 10 Digits" passed after 0.001 seconds.
     ✔ Test "Adversarial 4.1: Nil Refcon Does Not Crash and Passes Through" passed after 0.001 seconds.
     ✔ Test "Adversarial 4.2: Non-KeyDown Event Types Pass Through Untouched" passed after 0.001 seconds.
     ✔ Test "Adversarial 4.3: Auto-Recovery Types Drop Dummy Event and Re-Enable Tap" passed after 0.001 seconds.
     ✔ Test "Adversarial 4.4: Unregistered Keypress Passes Through To Applications" passed after 0.001 seconds.
     ✔ Test "Adversarial 4.5: Re-Entrancy and Recursive Locking Under Custom Handlers" passed after 0.001 seconds.
     ✔ Test "Adversarial 4.6: Concurrent Stress Storm Under Multi-Threaded Dispatch" passed after 0.126 seconds.
     ✘ Suite "OmniCore: SkyLight Hotkey Engine Adversarial Challenge & Stress Suite" failed after 0.150 seconds with 1 issue.
     ✘ Test run with 18 tests in 1 suite failed after 0.151 seconds with 1 issue.
     ```

3. **Downscale Test Suite Execution**:
   - **Command**: `swift test --filter HotkeyAndDownscaleTests`
   - **Result**: PASSED (15/15 tests passed in 0.052s).
   - **Verbatim Output**:
     ```
     ✔ Suite "OmniCore: SkyLight Hotkey Engine & Window Downscaling Tests" passed after 0.052 seconds.
     ✔ Test run with 15 tests in 1 suite passed after 0.052 seconds.
     ```

4. **Strict Concurrency Build**:
   - **Command**: `swift build --build-tests -Xswiftc -warnings-as-errors`
   - **Result**: PASSED with exit code 0 (0 warnings, 0 errors).

---

### 1.2 Code Inspection of Vulnerable Parser Paths

In `Sources/OmniCore/SkyLightHotkeyEngine.swift:115–168`:
```swift
115: public static func parse(binding: String) -> KeyChord? {
116:     let trimmed = binding.trimmingCharacters(in: .whitespaces)
117:     guard !trimmed.isEmpty else { return nil }
118: 
119:     let modifierString: String
120:     let keyPart: String
121: 
122:     if trimmed == "+" {
123:         modifierString = ""
124:         keyPart = "+"
125:     } else if trimmed.hasSuffix("++") {
126:         let prefixEnd = trimmed.index(trimmed.endIndex, offsetBy: -2)
127:         modifierString = String(trimmed[..<prefixEnd])
128:         keyPart = "+"
129:     } else if trimmed.hasSuffix("+") {
130:         // Trailing '+' without a following key is incomplete/invalid (e.g. "Option+")
131:         return nil
132:     } else {
133:         guard let lastPlus = trimmed.lastIndex(of: "+") else {
134:             // Single key without modifiers
135:             modifierString = ""
136:             keyPart = trimmed
137:             guard let keyCode = keyCode(for: keyPart) else { return nil }
138:             return KeyChord(keyCode: keyCode, modifiers: [])
139:         }
140:         modifierString = String(trimmed[..<lastPlus])
141:         keyPart = String(trimmed[trimmed.index(after: lastPlus)...]).trimmingCharacters(in: .whitespaces)
142:     }
143: 
144:     var flags: CGEventFlags = []
145:     if !modifierString.isEmpty {
146:         let modParts = modifierString.components(separatedBy: "+").map { $0.trimmingCharacters(in: .whitespaces) }
147:         for part in modParts {
148:             if part.isEmpty { return nil }
...
165:     guard let code = keyCode(for: keyPart) else {
166:         return nil
167:     }
168:     return KeyChord(keyCode: code, modifiers: flags)
169: }
```

---

## 2. Logic Chain

1. **Bug 1: Malformed Leading Plus (e.g. `"+h"`, `"+space"`, `"+return"`, `"+1"`) Bypasses Modifier Validation**:
   - *Observation*: In `SkyLightHotkeyEngine.swift:133-142`, when input is `"+h"`, `lastPlus` resolves to index 0 (`trimmed.startIndex`).
   - *Logic Step 1*: `modifierString = String(trimmed[..<lastPlus])` becomes `""` (empty string). `keyPart` becomes `"h"`.
   - *Logic Step 2*: Line 145 checks `if !modifierString.isEmpty`. Because `modifierString` is `""`, this entire validation block is skipped. `flags` remains `[]`.
   - *Logic Step 3*: Line 165 checks `guard let code = keyCode(for: "h") else { return nil }`, which resolves to virtual keycode 4.
   - *Logic Step 4*: Line 168 returns `KeyChord(keyCode: 4, modifiers: [])`.
   - *Impact*: The parser accepts malformed bindings starting with a rogue `+` delimiter without modifiers, treating `"+h"` identically to `"h"`. In `SkyLightHotkeyEngineTests.swift:896`, `#expect(SkyLightHotkeyEngine.parse(binding: "+h") == nil)` fails empirically.

2. **Bug 2: Malformed `"++"` Input Erroneously Accepted**:
   - *Observation*: In `SkyLightHotkeyEngine.swift:125-128`, when input is `"++"`, `trimmed == "+"` is false, but `trimmed.hasSuffix("++")` evaluates to `true`.
   - *Logic Step 1*: `prefixEnd = trimmed.index(trimmed.endIndex, offsetBy: -2)` resolves to `trimmed.startIndex`.
   - *Logic Step 2*: `modifierString = String(trimmed[..<prefixEnd])` evaluates to `""`.
   - *Logic Step 3*: `keyPart` is assigned `"+"`.
   - *Logic Step 4*: Downstream, `if !modifierString.isEmpty` is skipped, `keyCode(for: "+")` returns 24, and `parse` returns `KeyChord(keyCode: 24, modifiers: [])`.
   - *Impact*: The user string `"++"` is a malformed token (a delimiter with an empty modifier and a key), yet it is parsed into a bare `+` key with no modifiers. The single plus key is canonically represented as `"+"`. `"++"` must be rejected as invalid syntax. In `SkyLightHotkeyAdversarialTests.swift:32`, `#expect(SkyLightHotkeyEngine.parse(binding: "++") == nil)` fails empirically.

3. **Robustness of Other Dimensions Verified**:
   - *Modifier Normalization*: `KeyChord.init` masks modifiers using `modifiers.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])`. Synthetic events containing hardware flags (`maskSecondaryFn`, `maskAlphaShift`, `maskNumericPad`, and device-dependent low bits 0x20/0x40) successfully match configured chords and are swallowed (`nil` returned). Extra standard modifiers (e.g. Command added to Option) cleanly pass through without false positive interception.
   - *Edge-Case Keycodes*: All 12 function keys (F1-F12), 4 arrow keys and aliases ("left", "left arrow", "leftarrow", "left-arrow"), symbols (`[`, `]`, `-`, `=`, `+`, `;`, `'`, `,`, `.`, `/`, `\`, `` ` ``, `~`), editing/navigation keys (`space`, `return`, `enter`, `tab`, `escape`, `backspace`, `del`, `pageup`, `pagedown`, `home`, `end`), and all 26 alphabet letters and 10 digits parse and dispatch accurately.
   - *Callback Resilience*: Handling with `refcon == nil` passes event through without crashing; non-keyDown events (`keyUp`, `flagsChanged`, mouse events, scroll wheel) pass through untouched; auto-recovery types (`.tapDisabledByTimeout`, `.tapDisabledByUserInput`) unconditionally drop dummy packets and trigger `reEnableTap()`; re-entrancy under `NSRecursiveLock` avoids deadlock when a custom handler registers hotkeys or dispatches events; concurrent multithreaded storm (3,000 synthetic events across 6 tasks) maintains state integrity.

---

## 3. Caveats

- **Scope of Rejection**: Only implementation code changes in `Sources/OmniCore/SkyLightHotkeyEngine.swift` are required to fix the parser bugs. Per the EMPIRICAL CHALLENGER role constraint ("Review-only — do NOT modify implementation code"), the challenger has identified, pinpointed, and reproduced the bugs empirically without altering `Sources/`.
- No other caveats.

---

## 4. Conclusion

**Verdict: REQUEST_CHANGES**

The Worker must apply a targeted patch to `Sources/OmniCore/SkyLightHotkeyEngine.swift:parse(binding:)`:

1. **Reject leading `+` without modifiers**:
   In the `else` branch (around line 133):
   ```swift
   guard let lastPlus = trimmed.lastIndex(of: "+") else {
       // Single key without modifiers
       modifierString = ""
       keyPart = trimmed
       guard let keyCode = keyCode(for: keyPart) else { return nil }
       return KeyChord(keyCode: keyCode, modifiers: [])
   }
   modifierString = String(trimmed[..<lastPlus])
   // If there is a plus but modifierString is empty (e.g. "+h"), reject as malformed syntax
   if modifierString.isEmpty {
       return nil
   }
   keyPart = String(trimmed[trimmed.index(after: lastPlus)...]).trimmingCharacters(in: .whitespaces)
   ```

2. **Reject bare `"++"` without modifiers**:
   In the `else if trimmed.hasSuffix("++")` branch (around line 125):
   ```swift
   } else if trimmed.hasSuffix("++") {
       let prefixEnd = trimmed.index(trimmed.endIndex, offsetBy: -2)
       modifierString = String(trimmed[..<prefixEnd])
       // If modifierString is empty (i.e. input was "++"), reject as malformed syntax
       if modifierString.isEmpty {
           return nil
       }
       keyPart = "+"
   }
   ```

Once this patch is applied:
- `SkyLightHotkeyEngine.parse(binding: "+h")` will return `nil`.
- `SkyLightHotkeyEngine.parse(binding: "++")` will return `nil`.
- `swift test --filter SkyLightHotkeyEngineTests` will achieve 100% pass rate (11/11 tests passing).
- `swift test --filter SkyLightHotkeyAdversarialTests` will achieve 100% pass rate (18/18 tests passing).

---

## 5. Verification Method

To reproduce the findings and verify the resolution:

1. **Reproduce Test 11 Failure**:
   ```bash
   swift test --filter SkyLightHotkeyEngineTests
   ```
   *Expected Failure*: Test 11 fails at `SkyLightHotkeyEngineTests.swift:896` with `SkyLightHotkeyEngine.parse(binding: "+h") == nil → false`.

2. **Reproduce Test 1.2 Failure**:
   ```bash
   swift test --filter SkyLightHotkeyAdversarialTests
   ```
   *Expected Failure*: Test 1.2 fails at `SkyLightHotkeyAdversarialTests.swift:32` with `SkyLightHotkeyEngine.parse(binding: "++") == nil → false`.

3. **Verify Compiler Warnings-as-Errors**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Current Status*: Passes with exit code 0.

4. **Verify Hotkey and Downscale Suite**:
   ```bash
   swift test --filter HotkeyAndDownscaleTests
   ```
   *Current Status*: Passes with 15/15 tests in 0.052s.

5. **Invalidation Conditions**:
   - `SkyLightHotkeyEngine.parse(binding: "+h")` returns `nil`.
   - `SkyLightHotkeyEngine.parse(binding: "++")` returns `nil`.
   - `swift test --filter SkyLightHotkeyEngineTests` passes 11/11 tests.
   - `swift test --filter SkyLightHotkeyAdversarialTests` passes 18/18 tests.
