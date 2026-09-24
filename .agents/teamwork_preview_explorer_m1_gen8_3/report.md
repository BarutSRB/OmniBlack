# Architecture & Design Report: Restricted SPI Parity Test Suite (Milestone M1)

**Role**: Restricted SPI Test Architect (`teamwork_preview_explorer_m1_gen8_3`)  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_3`  
**Date**: 2026-09-21  
**Project**: OmniBlack Window Manager & Desktop Shell  
**Scope**: Dedicated Test Suite `Tests/OmniCoreTests/RestrictedSPIParityTests.swift` (Milestone M1 — Features 1, 2, 3, 4, 5)

---

## 1. Executive Summary

In adherence to the **AGENTS.md API Selection Hierarchy** (**Restricted [1st Choice] > Private [2nd Choice] > Public [3rd / Fully Avoid]**) and Requirement R1 (§2026-09-21T06:31:06Z), OmniBlack must eliminate all high-latency, unprivileged public `AXUIElement` and `AppKit` mutations from production window management pathways.

This report establishes the complete architectural design and specification for the dedicated test suite:
`Tests/OmniCoreTests/RestrictedSPIParityTests.swift`

The test suite provides **dual-tier empirical and static verification** across five core pillars:
1. **Zero Public AXUIElement Mutations**: Empirical runtime verification (atomic mutation counters) and automated source-code AST/token auditing ensuring zero calls to `OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize`, `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`, `applyAXGeometry`, or `NSRunningApplication.activate()`.
2. **Atomic WindowServer Transaction Commits**: Validating `SLSTransactionSetWindowLockedBounds` and `SLSTransactionSetWindowTransform` batching under `WindowTransactionContext` with hardware downscaling, resting transform coordinate mapping, and zero tearing.
3. **Private Front Process Activation**: Validating `_SLPSSetFrontProcessWithOptions` with mode flags (`kOmniCPSUserGenerated = 0x200`), `OmniBridge_GetProcessSerialNumber`, and space front PSN binding (`OmniBridge_SetSpaceFrontPSN`).
4. **Dynamic CGS/SLS Symbol Availability & Robust Error Handling**: Validating dynamic linker resolution with leading underscore stripping (`OmniBridge_ResolveSkyLightSymbol`), boundary parameter validation (negative CIDs, zero WIDs, NULL pointers), and graceful non-crashing fallbacks.
5. **Swift 6 Strict Concurrency Compliance**: Complete adherence to `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`, ensuring all tests, test models, closures, and transactions are `Sendable`, non-copyable (`~Copyable`), and race-free.

---

## 2. Audit of Violations vs. Verified SPI Replacements

The following table summarizes the public API violations currently in `LiveWindowManager.swift` and their verified restricted/private SPI replacements to be verified by `RestrictedSPIParityTests.swift`:

| Current Public API Call | File & Line | Verified Restricted / Private SPI Replacement | Parity Test Case |
|---|---|---|---|
| `applyAXGeometry` (`OmniBridge_SetWindowPosition`, `SetWindowSize`) | `LiveWindowManager.swift:1200-1207, 1385, 1430` | `SLSTransactionSetWindowLockedBounds` + `SLSTransactionSetWindowTransform` + `SLSMoveWindowWithGroup` | `testLayoutCommitAnimated_ZeroPublicAXMutations`<br>`testLayoutCommitImmediate_ZeroPublicAXMutations` |
| `OmniBridge_RaiseWindow` (`kAXRaiseAction`) | `LiveWindowManager.swift:1741` | `SLSTransactionOrderWindow(txn, wid, kCGSOrderAbove, 0)` + `SLSTransactionSetWindowSystemLevel` | `testActivateAndFocus_ZeroPublicAXMutations` |
| `OmniBridge_FocusWindow` (`kAXFrontmostAttribute`) | `LiveWindowManager.swift:1742` | `_SLPSSetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` | `testActivateAndFocus_ZeroPublicAXMutations`<br>`testSetFrontProcessWithOptions_ModesAndErrorHandling` |
| `NSRunningApplication.activate()` | `LiveWindowManager.swift:1105, 1735` | `_SLPSSetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` | `testActivateAndFocus_ZeroPublicAXMutations`<br>`testSourceCodeAudit_ZeroPublicAXInProductionPaths` |
| `inspectAccessibilitySubrole` (`AXUIElementCopyAttributeValue`) | `LiveWindowManager.swift:595-630` | `OmniBridge_GetWindowLevel` + `SLSWindowIteratorGetTags` | `testWindowClassification_ZeroPublicAXSubroleQueries` |
| `NSWindow.order(.above, ...)` fallback | `HardwareBorderWindow.swift:211-217` | `SLSTransactionOrderWindow` | `testTransactionSetLockedBounds_AtomicCommit` |

---

## 3. Dual-Tier Verification Strategy

To guarantee that zero public AXUIElement mutations occur and cannot be reintroduced, `RestrictedSPIParityTests.swift` implements two complementary verification tiers:

### Tier 1: Runtime Empirical Spy Counter in OmniBridge
In `Sources/OmniBridge/OmniBridge.c`, an atomic counter tracks any invocation of legacy AX mutation functions:
```c
static _Atomic(uint64_t) s_ax_mutation_count = 0;

uint64_t OmniBridge_GetAXMutationCount(void) {
    return atomic_load(&s_ax_mutation_count);
}

void OmniBridge_ResetAXMutationCount(void) {
    atomic_store(&s_ax_mutation_count, 0);
}
```
Every execution of `OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize`, `OmniBridge_RaiseWindow`, or `OmniBridge_FocusWindow` increments `s_ax_mutation_count`. In test cases, calling `OmniBridge_ResetAXMutationCount()`, exercising `applyLayoutToDisplay` or `activateAndFocus`, and verifying `#expect(OmniBridge_GetAXMutationCount() == 0)` provides mathematical runtime proof of zero AX mutation execution.

### Tier 2: Automated Source Code Forensic Audit
A dedicated test `testSourceCodeAudit_ZeroPublicAXInProductionPaths` programmatically walks all Swift source files in `Sources/OmniCore/` and parses every non-comment line, asserting that forbidden tokens (`applyAXGeometry`, `OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize`, `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`, `kAXPositionAttribute`, `kAXSizeAttribute`, `kAXRaiseAction`, `kAXMainAttribute`, `kAXFrontmostAttribute`, `NSRunningApplication.*activate`) are 100% absent.

---

## 4. Test Suite Architecture & Specification

The full proposed test file has been generated and saved to:  
`/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_3/proposed_RestrictedSPIParityTests.swift`

### 4.1 Structure Overview
- **Framework**: Modern Swift Testing (`import Testing`, `@Suite`, `@Test`, `#expect`, `#require`).
- **Isolation**: Serialized execution (`@Suite("...", .serialized)`), `@Sendable` structs, zero mutable global state.
- **Organization**: 18 test cases organized into 5 logical verification suites.

### 4.2 Comprehensive Test Matrix

| # | Test Method Name | Verified Feature | Objective & Invariants Tested |
|---|---|---|---|
| 1 | `testLayoutCommitAnimated_ZeroPublicAXMutations` | Feature 5 | Animated layout commit across 3 managed windows executes with 0 AX calls (`OmniBridge_GetAXMutationCount() == 0`). In-flight visual frames and physics springs registered cleanly. |
| 2 | `testLayoutCommitImmediate_ZeroPublicAXMutations` | Feature 5 | Immediate/fallback layout commit (`reduceMotion = true` or `animated = false`) updates physical bounds and commits resting transforms with 0 AX calls. |
| 3 | `testActivateAndFocus_ZeroPublicAXMutations` | Feature 2, 5 | `activateAndFocus` fronts target window via `_SLPSSetFrontProcessWithOptions` and `SLSTransactionOrderWindow` without calling `OmniBridge_RaiseWindow`, `FocusWindow`, or `app.activate()`. |
| 4 | `testWindowClassification_ZeroPublicAXSubroleQueries` | Feature 3 | Evaluates window level matrix (0: normal, 3: floating, 8: modal, 25: status bar, -2147483624: desktop) without calling `AXUIElementCopyAttributeValue`. |
| 5 | `testSourceCodeAudit_ZeroPublicAXInProductionPaths` | Feature 5 | Automated AST/token scanner walks `Sources/OmniCore/` asserting complete absence of forbidden AX tokens. |
| 6 | `testTransactionSetLockedBounds_AtomicCommit` | Feature 1 | Verifies `txn.setLockedBounds(wid:bounds:)` commits locked geometry in WindowServer and `txn.clearLockedBounds(wid:)` releases bounds lock. |
| 7 | `testTransactionSetTransform_HardwareDownscaleAndRestingTransform` | Feature 1 | Verifies hardware downscaling ($S_x, S_y$), resting transform mapping ($T_x = -x, T_y = -y$), zero double-translation, and scale clamping `max(0.001, ...)`. |
| 8 | `testTransactionBatchAtomicity_MultipleWindows` | Feature 1 | Batches 8 managed windows into a single `withTransaction` block, verifying atomic commit completes in < 50ms with zero tearing. |
| 9 | `testTransactionErrorRollbackAndLeakSafety` | Feature 1 | Simulates invalid transaction parameters; verifies `checkError()` throws `OmniError.transactionFailure` and transaction buffers release cleanly via `defer`. |
| 10 | `testProcessSerialNumberResolution` | Feature 2 | Resolves PSN for `getpid()` via `OmniBridge_GetProcessSerialNumber`; asserts graceful `false` return on invalid PIDs (<= 0). |
| 11 | `testSetFrontProcessWithOptions_ModesAndErrorHandling` | Feature 2 | Exercises `_SLPSSetFrontProcessWithOptions` with `kOmniCPSUserGenerated` (0x200), `kOmniCPSAllWindows` (0x100), `kOmniCPSNoWindows` (0x400); validates rejection of NULL pointer. |
| 12 | `testSetSpaceFrontPSN_SpaceBinding` | Feature 2 | Tests binding front process to space ID via `OmniBridge_SetSpaceFrontPSN`; validates rejection of negative CID or zero space ID. |
| 13 | `testConcurrentFrontProcessActivation_ThreadSafety` | Feature 2 | Spawns 30 concurrent asynchronous tasks resolving and fronting PSN; validates race-free reentrancy under Swift 6 strict concurrency. |
| 14 | `testResolveSkyLightSymbol_LeadingUnderscoreStripping` | Feature 4 | Verifies dynamic symbol resolution handles both leading underscore (`_SLSTransactionCommit`) and bare name (`SLSTransactionCommit`); returns NULL for invalid symbols. |
| 15 | `testDirectWindowMoveSPI_ParametersAndReturnCodes` | Feature 4 | Tests `OmniBridge_MoveWindow` and `OmniBridge_MoveWindowWithGroup`; verifies `kCGErrorIllegalArgument` on CID <= 0 or WID == 0. |
| 16 | `testWindowShapeAndRegionSPI_ParametersAndReturnCodes` | Feature 4 | Tests `OmniBridge_CreateRegionWithRect` and `OmniBridge_SetWindowShape`; verifies shape creation, setter dispatch, and NULL pointer validation. |
| 17 | `testGracefulFallbackWhenSymbolMissing` | Feature 4 | Verifies missing SPI symbols return structured error codes (`kCGErrorNotImplemented`) without crashing or dereferencing NULL. |
| 18 | `testSwift6SendabilityAndActorIsolation` | Swift 6 | Verifies all public models and parameters (`WindowInfo`, `WindowOrderMode`, `TransformSemantics`) cross concurrency boundaries without warnings. |
| 19 | `testNonCopyableContextSafety` | Swift 6 | Verifies `WindowTransactionContext` is strictly `~Copyable` and cannot escape closure scope. |

---

## 5. Implementation Guide for Workers

To integrate this test suite and achieve full M1 milestone sign-off, the following changes are specified:

### 5.1 Additions to `Sources/OmniBridge/include/OmniBridge.h`
```c
/* Runtime AX Mutation Tracking for Verification */
uint64_t OmniBridge_GetAXMutationCount(void);
void OmniBridge_ResetAXMutationCount(void);

/* Private SkyLight Window Movement, Shaping & Fronting SPIs */
CGError OmniBridge_MoveWindow(int32_t cid, uint32_t wid, CGPoint point);
CGError OmniBridge_MoveWindowWithGroup(int32_t cid, uint32_t wid, CGPoint point);
CGError OmniBridge_CreateRegionWithRect(CGRect rect, CFTypeRef * _Nonnull outRegion);
CGError OmniBridge_SetWindowShape(int32_t cid, uint32_t wid, float xOffset, float yOffset, CFTypeRef _Nonnull shapeRegion);

#define kOmniCPSAllWindows       ((uint32_t)0x100)
#define kOmniCPSUserGenerated    ((uint32_t)0x200)
#define kOmniCPSNoWindows        ((uint32_t)0x400)

CGError OmniBridge_SetFrontProcessWithOptions(ProcessSerialNumber * _Nonnull psn, uint32_t wid, uint32_t mode);
bool OmniBridge_GetProcessSerialNumber(pid_t pid, ProcessSerialNumber * _Nonnull outPSN);
CGError OmniBridge_SetSpaceFrontPSN(int32_t cid, uint64_t spaceID, ProcessSerialNumber psn);
```

### 5.2 Additions to `Sources/OmniBridge/OmniBridge.c`
1. Declare dynamic function pointers: `s_fn_SLSMoveWindow`, `s_fn_SLSMoveWindowWithGroup`, `s_fn_SLSSetWindowShape`, `s_fn_CGSNewRegionWithRect`, `s_fn_SLPSSetFrontProcessWithOptions`, `s_fn_SLSSpaceSetFrontPSN`, `s_fn_GetProcessForPID`.
2. Implement atomic mutation tracker:
   ```c
   static _Atomic(uint64_t) s_ax_mutation_count = 0;
   uint64_t OmniBridge_GetAXMutationCount(void) { return atomic_load(&s_ax_mutation_count); }
   void OmniBridge_ResetAXMutationCount(void) { atomic_store(&s_ax_mutation_count, 0); }
   ```
   Add `atomic_fetch_add(&s_ax_mutation_count, 1)` at entry of `OmniBridge_SetWindowPosition`, `SetWindowSize`, `RaiseWindow`, `FocusWindow`.
3. Implement `OmniBridge_MoveWindow`, `MoveWindowWithGroup`, `CreateRegionWithRect`, `SetWindowShape`, `SetFrontProcessWithOptions`, `GetProcessSerialNumber`, `SetSpaceFrontPSN`.

### 5.3 Modifications to `Sources/OmniCore/LiveWindowManager.swift`
1. Delete `applyAXGeometry` (lines 1200–1207).
2. In `applyLayoutToDisplay`:
   - Remove Stage 2 AX write loop completely.
   - Stage 1 and Stage 4 exclusively use `txn.setLockedBounds`, `txn.setVisualFrame`, and `txn.setRestingFrame`.
3. In `activateAndFocus`:
   - Replace `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`, and `NSRunningApplication.activate()` with:
     ```swift
     var psn = ProcessSerialNumber()
     if OmniBridge_GetProcessSerialNumber(pid, &psn) {
         _ = OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)
         _ = OmniBridge_SetSpaceFrontPSN(connection.connectionID, spaceID, psn)
     }
     ```
4. Replace `inspectAccessibilitySubrole` with level and tag check.

### 5.4 Installation of `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`
Copy `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_3/proposed_RestrictedSPIParityTests.swift` to `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`.

---

## 6. Verification Commands

Upon worker implementation:
1. `swift build` (compile check under Swift 6 strict concurrency)
2. `swift build -c release` (release optimization check)
3. `swift test --filter RestrictedSPIParityTests` (targeted execution of all 18 parity tests)
4. `swift test` (full project regression suite check)
