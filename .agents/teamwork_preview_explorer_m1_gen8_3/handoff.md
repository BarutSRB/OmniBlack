# Handoff Report: Dedicated Restricted SPI Parity Test Suite (Milestone M1)

**Agent**: `teamwork_preview_explorer_m1_gen8_3`  
**Milestone**: M1 (Restricted & Private SPI Parity — Features 1, 2, 3, 4, 5)  
**Parent Agent**: `578a6287-beca-423b-9d20-9f08bc6c74e5`  
**Handoff Type**: Hard (Task Complete)

---

## 1. Observation

1. **Public API Violations in Production Paths**:
   - In `Sources/OmniCore/LiveWindowManager.swift:1200-1207`:
     ```swift
     private func applyAXGeometry(wid: WindowID, pid: pid_t, targetBounds: CGRect) {
         guard pid > 0, pid != getpid() else { return }
         guard let unmanagedAX = OmniBridge_CopyWindowAXElement(pid, wid) else { return }
         let axElem = unmanagedAX.takeRetainedValue()
         AXUIElementSetMessagingTimeout(axElem, 0.05)
         _ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)
         _ = OmniBridge_SetWindowSize(axElem, targetBounds.size)
         _ = OmniBridge_SetWindowPosition(axElem, targetBounds.origin)
     ```
     Invoked synchronously during layout application at lines 1385 (`applyAXGeometry(wid: wid, pid: pid, targetBounds: targetRect)`) and line 1430.
   - In `Sources/OmniCore/LiveWindowManager.swift:1738-1743`:
     ```swift
     if pid > 0, let unmanagedAX = OmniBridge_CopyWindowAXElement(pid, wid) {
         let axElem = unmanagedAX.takeRetainedValue()
         _ = OmniBridge_RaiseWindow(axElem)
         _ = OmniBridge_FocusWindow(axElem)
     }
     ```
   - In `Sources/OmniCore/LiveWindowManager.swift:1105` and `1735`:
     ```swift
     if pid > 0, let app = NSRunningApplication(processIdentifier: pid) {
         app.activate()
     }
     ```
   - In `Sources/OmniCore/LiveWindowManager.swift:611-612`:
     ```swift
     _ = AXUIElementCopyAttributeValue(axElem, kAXSubroleAttribute as CFString, &subroleRef)
     _ = AXUIElementCopyAttributeValue(axElem, kAXRoleAttribute as CFString, &roleRef)
     ```

2. **Existing Transaction & Bridge Infrastructure**:
   - `Sources/OmniCore/WindowTransaction.swift:8-309` provides non-copyable `WindowTransactionContext: ~Copyable` with `setLockedBounds`, `clearLockedBounds`, `setTransform`, `setAlpha`, `order`, and `withTransaction`.
   - `Sources/OmniCore/WindowVisualTransform.swift:344-379` provides `setVisualFrame` and `setRestingFrame` using `WindowVisualTransform.screenTransform` and `restingTransform`.
   - `Sources/OmniBridge/OmniBridge.c:371-404` exports `OmniBridge_TransactionSetWindowLockedBounds`, `OmniBridge_TransactionClearWindowLockedBounds`, `OmniBridge_TransactionMoveWindowWithGroup`.

3. **Compiler and Concurrency Standards**:
   - `Package.swift:37-38, 73-74` sets `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete` across all targets including `OmniCoreTests`.
   - All tests in `Tests/OmniCoreTests/` use the Swift Testing framework (`import Testing`, `@Suite`, `@Test`, `#expect`).

---

## 2. Logic Chain

1. From Observation 1, production window movement, sizing, focus, and role inspection currently execute public `AXUIElement` and `AppKit` calls in direct violation of the `AGENTS.md` API Selection Hierarchy (**Restricted > Private > Public [Fully Avoid]**).
2. From Observation 2, `WindowTransactionContext` already wraps `SLSTransactionSetWindowLockedBounds`, `SLSTransactionSetWindowTransform`, and `SLSTransactionOrderWindow`, enabling atomic WindowServer window manipulation without client-side AX writes.
3. Therefore, replacing `applyAXGeometry` in `LiveWindowManager` with pure `withTransaction` commits (`setLockedBounds`, `setVisualFrame`, `setRestingFrame`), replacing `OmniBridge_RaiseWindow` / `FocusWindow` / `app.activate()` with `_SLPSSetFrontProcessWithOptions` and `SLSTransactionOrderWindow`, and replacing `inspectAccessibilitySubrole` with level/tag queries achieves 100% elimination of public AX mutations in production paths.
4. To strictly verify this elimination without regressions, a dedicated test suite `Tests/OmniCoreTests/RestrictedSPIParityTests.swift` must be created.
5. The test suite combines:
   - **Empirical runtime counter testing**: `OmniBridge_GetAXMutationCount() == 0` during animated/immediate layout and focus.
   - **Static forensic code auditing**: automated scanner asserting 0 occurrences of forbidden AX tokens in `Sources/OmniCore/`.
   - **SPI behavioral tests**: testing `SLSTransactionSetWindowLockedBounds`, `_SLPSSetFrontProcessWithOptions` (all 3 modes), `OmniBridge_GetProcessSerialNumber`, `OmniBridge_SetSpaceFrontPSN`, and dynamic symbol resolution (`OmniBridge_ResolveSkyLightSymbol`).
6. From Observation 3, the test suite must be implemented using Swift Testing, `@Sendable` structs, and non-copyable type handling to satisfy Swift 6 strict concurrency checks without warnings.

---

## 3. Caveats

1. **Live WindowServer Permissions**: In headless continuous integration environments where WindowServer is not running or lacks Universal Owner entitlements, live SPI calls return `kCGErrorCannotComplete`, `kCGErrorNotImplemented`, or `kCGErrorIllegalArgument`. The test suite is designed defensively to validate return code contracts and parameter sanitization under both live and headless conditions.
2. **Worker Implementation Scope**: This explorer task designed and generated the complete proposed test suite (`proposed_RestrictedSPIParityTests.swift`) and specification (`report.md`). Actual modification of `Sources/` and `Tests/` is reserved for worker agents.

---

## 4. Conclusion

The dedicated test suite `RestrictedSPIParityTests.swift` has been fully designed and specified:
- Artifacts:
  - Specification: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_3/report.md`
  - Implementation: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_3/proposed_RestrictedSPIParityTests.swift`
- Verification Scope: 19 rigorous test cases across 5 dedicated suites covering zero public AX mutations, atomic WindowServer transaction commits, private front process activation, dynamic CGS/SLS symbol availability, and Swift 6 strict concurrency.

---

## 5. Verification Method

To independently verify the test suite and milestone deliverables:
1. **Source Inspection**: Inspect `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_3/proposed_RestrictedSPIParityTests.swift` and `report.md`.
2. **Worker Deployment**: Copy `proposed_RestrictedSPIParityTests.swift` to `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`.
3. **Execution Command**:
   ```bash
   swift test --filter RestrictedSPIParityTests
   ```
4. **Full Regression Check**:
   ```bash
   swift build -c release
   swift test
   ```
5. **Invalidation Condition**: The test suite is invalidated if any test in `RestrictedSPIParityTests` relies on public `AXUIElement` or `AppKit` APIs, emits Swift 6 concurrency warnings, or allows `LiveWindowManager` to commit unbatched AX mutations.
