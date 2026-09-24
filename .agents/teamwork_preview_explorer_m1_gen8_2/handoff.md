# Handoff Report: LiveWindowManager Zero-AX Refactoring & Private WindowServer SPI Parity

**Agent**: `teamwork_preview_explorer_m1_gen8_2`  
**Role**: LiveWindowManager SPI Explorer  
**Date**: 2026-09-21  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2`  
**Milestone**: Milestone M1 — Restricted & Private SPI Parity (Features 1, 2, 3, 4, 5)  

---

## 1. Observation

Direct source-code observations in `/Users/barut/OmniBlack`:
1. `Sources/OmniCore/LiveWindowManager.swift:1200–1207`:
   - `applyAXGeometry` creates an `AXUIElement` handle via `OmniBridge_CopyWindowAXElement(pid, wid)` and mutates geometry via `OmniBridge_SetWindowPosition(axElem, targetBounds.origin)` and `OmniBridge_SetWindowSize(axElem, targetBounds.size)`.
   - Called at line 1243 (in `applyPhysicalFrame`), line 1385 (in `applyLayoutToDisplay` Stage 2), and line 1430 (in `applyLayoutToDisplay` non-animating branch).
2. `Sources/OmniCore/LiveWindowManager.swift:1103–1105` and `1734–1736`:
   - Invokes public AppKit `NSRunningApplication(processIdentifier: pid)?.activate()`.
3. `Sources/OmniCore/LiveWindowManager.swift:1738–1743`:
   - Invokes public Accessibility actions `OmniBridge_RaiseWindow(axElem)` and `OmniBridge_FocusWindow(axElem)`.
4. `Sources/OmniCore/LiveWindowManager.swift:595–630`:
   - `inspectAccessibilitySubrole` invokes `AXUIElementCopyAttributeValue` for `kAXSubroleAttribute` and `kAXRoleAttribute` to detect dialogs and floating panels.
   - Called at line 559 (`discoverWindows`) and line 731 (`handleWindowCreated`).
5. `Sources/OmniUI/HardwareBorderWindow.swift:211–217`:
   - Contains fallback to AppKit `self.order(.above, relativeTo: Int(target))` and `self.order(.below, relativeTo: Int(target))` when `OmniBridge_GetWindowLevel` fails.
6. `Sources/OmniBridge/include/OmniBridge.h:297, 298`:
   - `OmniBridge_TransactionSetWindowLockedBounds` and `OmniBridge_TransactionMoveWindowWithGroup` are declared and wrapped in `WindowTransactionContext`.

---

## 2. Logic Chain

1. Under the **AGENTS.md API Selection Hierarchy**, restricted and private SPIs must always supersede public APIs (AXUIElement and AppKit).
2. OmniBlack holds `com.apple.private.skylight.universal-owner` and checks in as `com.apple.dock.server` with `SLSSetUniversalOwner(cid)`. As a result, WindowServer relaxes per-connection ownership checks for third-party windows.
3. Movement and sizing can be performed directly and atomically by calling `OmniBridge_MoveWindowWithGroup(cid, wid, origin)` and locking bounds with `SLSTransactionSetWindowLockedBounds` inside `withTransaction`, eliminating `applyAXGeometry`.
4. The private SkyLight / CPS SPI `_SLPSSetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` (mode `0x200`) activates target applications and raises the target window to key focus in a single atomic call that bypasses macOS background focus suppression, eliminating `NSRunningApplication.activate()`, `OmniBridge_RaiseWindow`, and `OmniBridge_FocusWindow`.
5. WindowServer tracks window levels (`OmniBridge_GetWindowLevel`) and window tags/parent relationships via `SLSWindowIterator`. Non-zero levels (`level == 3` for floating, `level >= 8` for modal dialogs) and non-zero parent IDs (`parentID > 0` for sheets and popovers) identify floating and dialog windows without any `AXUIElementCopyAttributeValue` queries.
6. Border window ordering can always commit via `txn.orderWindow(wid: borderWID, mode: mode, relativeTo: target)` in WindowServer even if the target level query fails (defaulting to level 0), eliminating the AppKit `self.order` fallback.

---

## 3. Caveats

1. The C bridge dynamic symbols `OmniBridge_MoveWindowWithGroup`, `OmniBridge_SetFrontProcessWithOptions`, and `OmniBridge_GetWindowTagsAndParent` are being wired in `OmniBridge.c` as part of M1 Feature 4.
2. In headless environments or CI without an active WindowServer session, WindowServer transaction commits and CPS calls return mock/fallback status; unit tests must mock or handle `WindowServerConnection.current.isActive == false` gracefully.
3. No other caveats.

---

## 4. Conclusion

All public `AXUIElement` and `AppKit` mutations in `LiveWindowManager.swift` and `HardwareBorderWindow.swift` have been cataloged with exact file and line citations. A complete, non-breaking, Swift 6 strictly concurrent implementation plan has been formulated in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2/report.md` replacing:
- `applyAXGeometry` with `applyWindowServerGeometry`
- `app.activate()`, `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow` with `activateProcessAndWindow` (`_SLPSSetFrontProcessWithOptions` mode `0x200`)
- `inspectAccessibilitySubrole` with `classifyWindowViaWindowServer`
- AppKit border `self.order` with atomic `txn.orderWindow`.

---

## 5. Verification Method

1. Inspect report: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_2/report.md`.
2. Build verification: `swift build` passes with zero warnings.
3. Test suite verification: `swift test --filter "LiveWindowManager|PhysicalFrame|HardwareBorder|AnimatedLayoutCommit"` passes with 100% success.
4. Static grep verification:
   `rg "applyAXGeometry|OmniBridge_RaiseWindow|OmniBridge_FocusWindow" Sources/OmniCore/LiveWindowManager.swift` returns 0 occurrences after implementation.
