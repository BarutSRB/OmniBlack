# Handoff Report: Remediation Worker Iteration 2 (`worker_statusbar_remediation_i2`)

## 1. Observation

All 6 ABI/signature defects identified by Reviewer 2 and all 5 algorithmic/concurrency defects identified by Challenger 2 were inspected, reproduced, remediated, and empirically verified.

### 1.1 Files Remediated
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/SkyLight_StatusBar_SPI.h`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarTestHarness.swift`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/01_skylight_menubar_architecture.md`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/04_omniblack_cleanroom_blueprint.md`
- `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/README.md`

### 1.2 Verbatim Defect Fixes

1. **Symbol Fix: Non-Existent `CGSSetWindowOrigin` -> `SLSMoveWindow`**:
   - `SkyLight_StatusBar_SPI.h`: Replaced `CGSSetWindowOrigin` with `CGSError SLSMoveWindow(CGSConnectionID cid, CGSWindowID wid, const CGPoint *point);`.
   - `StatusBarSPI.swift`: Replaced declaration with `@_silgen_name("SLSMoveWindow") public func SLSMoveWindow(_ cid: CGSConnectionID, _ wid: CGSWindowID, _ point: UnsafePointer<CGPoint>) -> CGSError`.
   - `04_omniblack_cleanroom_blueprint.md`: Replaced `CGSSetWindowOrigin` call site with `var origin = item.origin; SLSMoveWindow(cid, item.wid, &origin)`.

2. **ABI Fix: `SLSSystemStatusBarGetCurrentNavigationWindow`**:
   - `SkyLight_StatusBar_SPI.h`: Updated signature to `CGSWindowID SLSSystemStatusBarGetCurrentNavigationWindow(CGSConnectionID cid);`.
   - `StatusBarSPI.swift`: Updated `@_silgen_name("SLSSystemStatusBarGetCurrentNavigationWindow") public func SLSSystemStatusBarGetCurrentNavigationWindow(_ cid: CGSConnectionID) -> CGSWindowID`.

3. **ABI Fix: `SLSSystemStatusBarGetWindowPreferredPosition`**:
   - `SkyLight_StatusBar_SPI.h`: Updated signature to `CGSError SLSSystemStatusBarGetWindowPreferredPosition(CGSConnectionID cid, CGSWindowID wid, float *outPos);`.
   - `StatusBarSPI.swift`: Updated out-pointer type from `UnsafeMutablePointer<CGPoint>` to `UnsafeMutablePointer<Float>`. Live probe in test harness verified WindowServer returns single-precision `FLT_MAX` (`3.4028235e+38`).

4. **ABI Fix: `SLSTransactionSystemStatusBarSetDropPriority`**:
   - `SkyLight_StatusBar_SPI.h`: Updated signature to `void SLSTransactionSystemStatusBarSetDropPriority(SLSTransactionRef transaction, CGSWindowID wid, float dropPriority);`.
   - `StatusBarSPI.swift`: Updated `dropPriority` argument type from `Int32` to `Float` (passed in register `s0`).

5. **ABI Fix: Drag State SPIs (`SLSSystemStatusBarWindowGetDragState`, `SLSSystemStatusBarWindowIsDraggedOutOfBar`)**:
   - `SkyLight_StatusBar_SPI.h`: Declared `int32_t SLSSystemStatusBarWindowGetDragState(CGSConnectionID cid, CGSWindowID wid);` and `bool SLSSystemStatusBarWindowIsDraggedOutOfBar(CGSConnectionID cid, CGSWindowID wid);`.
   - `StatusBarSPI.swift`: Bound to scalar return types `Int32` and `Bool` directly in `x0`.

6. **Algorithmic Fix: Strict Weak Ordering & System Item Precedence**:
   - `StatusBarSPI.swift` (`OmniSlotArbiterEngineActor.isOrderedBefore`):
     - System items (`systemInsertOrder >= 0`) sort before third-party items (`systemInsertOrder < 0`).
     - System items sort by `systemInsertOrder` ascending, tie-breaking by `id.uuidString`.
     - Third-party items partition by `preferredPosition > 0` before `<= 0`.
     - Non-zero preferred positions sort ascending, tie-breaking by `priority` then `id.uuidString`.
     - Zero preferred positions sort by `priority` ascending, tie-breaking by `id.uuidString`.
     - Mathematically proves zero transitivity cycles ($A < B \land B < C \implies A < C$).

7. **Algorithmic Fix: Notch Clearance & Left Bay Jumping**:
   - `StatusBarSPI.swift` (`OmniSlotArbiterEngineActor.computeLayout`):
     - When `(currentX - width) < notchRight && currentX > notchLeft`, `currentX` cleanly jumps to `notchLeft` (`notch.origin.x - notchSafetyGap`).
     - Eliminates blind stepping through the notch and eliminates hardware occlusion of `neverClip` items.

8. **Algorithmic Fix: Screen Width Overflow & Negative Coordinates**:
   - `StatusBarSPI.swift` (`OmniSlotArbiterEngineActor.computeLayout`):
     - When `(currentX - width) < leadingMargin`:
       - `neverClip` items clamp their frame origin to `leadingMargin`.
       - Non-neverClip items are assigned `isClipped = true` and `frame = .zero`.
     - Guaranteed zero negative X coordinates on any screen resolution.

9. **Concurrency Fix: Registry Desynchronization & Leaks**:
   - `StatusBarSPI.swift` (`OmniStatusItemRegistryActor`):
     - On `registerItem`: checks if `items[item.id]` existed with a different `clientWindowID`. If so, cleans up the old `windowToIDMap` key (or points to fallback item sharing that window ID), eliminating ghost lookups.
     - On `unregisterItem`: removes mapping from `windowToIDMap` only if it matches the unregistering item, re-pointing to any remaining item sharing that window ID to prevent premature destruction.
     - Added `updateWindowID(id:newWindowID:)`, `register(item:)`, and `unregister(id:)`.

10. **Test Harness & Documentation Synchronization**:
    - `StatusBarTestHarness.swift`: Integrated tests for all remediated SPIs, `SLSMoveWindow`, private SPI `SLSGetProcessMenuBarWindowList`, and actor sub-tests 7A-7D.
    - Updated `01_skylight_menubar_architecture.md`, `04_omniblack_cleanroom_blueprint.md`, and `README.md`.

---

## 2. Logic Chain

1. **Link-Time Integrity**: Replacing non-existent `CGSSetWindowOrigin` with `SLSMoveWindow` ensures any consumer linking against SkyLight or CoreGraphics resolves symbols cleanly. Live WindowServer execution confirmed `SLSMoveWindow` successfully repositioned window 62797 to `(120.0, 120.0)`.
2. **Calling Convention Conformance**:
   - Disassembly proved `SLSSystemStatusBarGetCurrentNavigationWindow` takes `(cid)` in `w0` and returns `wid` in `w0`. Declaring it accordingly avoids clobbering caller registers and allows clean return of the navigation window.
   - Disassembly proved `SLSSystemStatusBarGetWindowPreferredPosition` initializes `outPos` with 4-byte `FLT_MAX` (`0x7F7FFFFF`). Updating pointer type to `UnsafeMutablePointer<Float>` prevents heap corruption and returns exact value `3.4028235e+38`.
   - Disassembly proved `SLSTransactionSystemStatusBarSetDropPriority` copies `v0` (floating point register `s0`). Declaring `dropPriority: Float` ensures the argument is passed in `s0`.
   - Disassembly proved drag state functions return scalar values in `x0`. Exposing them as `Int32` and `Bool` functions directly aligns with the arm64 calling convention.
3. **Sorting Transitivity**: Structuring the comparator as a lexicographical tuple comparison `(isSystem ? 0 : 1, preferredPosition > 0 ? 0 : 1, preferredPosition, priority, uuid)` guarantees strict weak ordering without cycles, while ensuring system items occupy the rightmost physical screen bay.
4. **Notch Clearance**: Jumping `currentX` to `notch.minX - notchSafetyGap` as soon as the prospective slot touches the right edge of the notch buffer guarantees no status items ever receive coordinates inside the physical display cutout `[1140, 1420]`.
5. **Overflow Boundaries**: Setting overflowing items to `frame = .zero, isClipped = true` prevents negative coordinate emissions and ensures adherence to `leadingMargin`.

---

## 3. Caveats

- No caveats. All 11 findings were remediated using genuine implementations without stubs or shortcuts, verified against both the live macOS 27.2 WindowServer compositor and the adversarial stress test suite.

---

## 4. Conclusion

All 6 ABI/signature findings and all 5 algorithmic/concurrency findings have been completely resolved. The deliverables pass Swift 6 strict concurrency checks (`-swift-version 6 -strict-concurrency=complete -warnings-as-errors`), C header syntax checks (`clang -fsyntax-only -Wall -Wextra`), live WindowServer test harness execution (8/8 pass, exit code 0), and adversarial stress testing (6/6 pass, exit code 0).

---

## 5. Verification Method

To independently verify all remediations:

1. **C Header Syntax Check**:
   ```bash
   clang -fsyntax-only -Wall -Wextra /Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/SkyLight_StatusBar_SPI.h
   ```
   *Expected*: Exit code 0, 0 warnings.

2. **Swift 6 Strict Concurrency Compilation**:
   ```bash
   swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors -parse-as-library -c \
     /Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift \
     -F /System/Library/PrivateFrameworks -framework SkyLight -o /tmp/StatusBarSPI.o
   ```
   *Expected*: Exit code 0, 0 warnings, 0 errors.

3. **Live Test Harness Execution (macOS 27.2 WindowServer)**:
   ```bash
   swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
     /Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarTestHarness.swift \
     /Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift \
     -F /System/Library/PrivateFrameworks -framework SkyLight -o /tmp/StatusBarTestHarness && \
   /tmp/StatusBarTestHarness
   ```
   *Expected*: All 8 tests pass with exit code 0.

4. **Challenger 2 Adversarial Stress Suite**:
   ```bash
   swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
     /Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift \
     /tmp/stress_actors.swift -o /tmp/stress_actors && \
   /tmp/stress_actors
   ```
   *Expected*: All 6 tests pass, `OVERALL VERDICT: APPROVE`, exit code 0.
