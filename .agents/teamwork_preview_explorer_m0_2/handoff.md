# Handoff Report: `omniblackd --probe-primitives [--target <wid>]` Specification

**Agent**: `teamwork_preview_explorer_m0_2`  
**Milestone**: M0 — Diagnostic Probes & Transform Semantics Validation (Feature 2)  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Date**: 2026-09-19  
**Artifact**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_2/spec.md`  

---

## 1. Observation

Direct observations from inspecting the codebase, documentation, and compiler state:

1. **CLI Configuration Structure**:
   In `Sources/omniblackd/main.swift:10-30`:
   ```swift
   struct CLIConfig {
       var checkEnvOnly: Bool = false
       var dryRun: Bool = false
       ...
       var enableTiling: Bool = true
   }
   ```
   Argument parsing in `main.swift:32-127` utilizes a sequential `while i < args.count` loop with `switch arg` dispatch. `--check-env` and `--restore-dock` exit before daemon initialization (lines 310, 374).
2. **WindowServer Universal Owner SPIs**:
   In `Sources/OmniBridge/include/OmniBridge.h:301-304` and `Sources/OmniBridge/OmniBridge.c:358-378`:
   - `OmniBridge_SetUniversalOwner(int32_t cid)` dynamically invokes `SLSSetUniversalOwner(cid)`.
   - `OmniBridge_IsUniversalOwner(int32_t cid)` queries `conn + 0x1d` to verify ownership status.
   - `WindowServerAuthenticator.swift:93-105` provides a high-level Swift wrapper: `authenticator.claimUniversalOwner() -> Result<Void, OmniError>`.
3. **WindowServer Transform SPI & ABI Rules**:
   - `Sources/OmniBridge/include/OmniBridge.h:294`:
     ```c
     CGError OmniBridge_TransactionSetWindowTransform(void *txn, uint32_t wid, uint32_t flags, int reserved, const CGAffineTransform *transform);
     ```
   - `docs/01_windowserver/skylight_api_catalog.md:4725`:
     ```
     ⚠️ CGAffineTransform: 6x double (a, b, c, d, tx, ty) = 48 bytes. CRITICAL ABI RULE: Must pass pointer 'const CGAffineTransform *'. Passing by value spills registers and triggers SIGSEGV (_sigtramp inside SLSTransactionSetWindowTransform+184).
     ```
   - `Sources/OmniCore/WindowTransaction.swift:24-35`:
     `WindowTransactionContext.setTransform(wid:transform:flags:)` properly wraps the pointer call using `withUnsafePointer(to: transform)`.
4. **Transform Semantics Invariant**:
   In `survey_report_gen6_2.md:110-143` and peer specification `teamwork_preview_explorer_m0_1/spec.md:56-95`:
   WindowServer's default compositor coordinate system (`.absolute`) evaluates affine transforms from screen space to window-local surface space:
   $$\mathbf{p}_{\text{surface}} = M \cdot \mathbf{p}_{\text{screen}}$$
   For a resting window at screen frame $(fx, fy)$, the resting transform must map screen point $(fx, fy)$ to surface origin $(0, 0)$. Thus $M_{\text{resting}} = \text{Translation}(-fx, -fy)$. Committing `CGAffineTransform.identity` ($tx=0, ty=0$) causes window textures to clip or jump to the screen origin.
5. **Project Build & Test Baseline**:
   - `swift build`: Completes with 0 errors and 0 warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.
   - `swift test`: 461/462 tests pass across 40 suites (1 known wall-clock timing assertion jitter in `WatchdogSupervisorBackoffTests.swift:166`).

---

## 2. Logic Chain

1. **CLI Extensibility**:
   Extending `struct CLIConfig` with `probePrimitives: Bool = false` and `probeTargetWID: UInt32? = nil` (and optional `probeStepDelayMs: UInt32 = 0`) enables explicit CLI dispatch via `omniblackd --probe-primitives [--target <wid>] [--probe-delay <ms>]`. Following existing CLI conventions (`--check-env`), `--probe-primitives` runs immediately after acquiring `WindowServerConnection` and `SIPStatus`, executing diagnostics and calling `exit(0)` without starting background daemon tasks (Mach dock server, compositor loop, tiling engine).
2. **Universal Owner Claim Verification**:
   Calling `omniwm_claim_universal_owner(cid)` (wrapped to `OmniBridge_SetUniversalOwner(cid)`) and inspecting `OmniBridge_IsUniversalOwner(cid)` gives an immediate, truthful verdict on whether the process has achieved primary display owner status under current SIP/AMFI settings.
3. **Dual Execution Target Selection**:
   - When `--target <wid>` is supplied: The probe queries geometry via `OmniBridge_GetWindowBounds(cid, wid, &bounds)` and PID via `OmniBridge_GetWindowPID(cid, wid, &pid)`. If `pid != getpid()`, `isForeign = true`.
   - When `--target` is omitted: The probe instantiates an `NSPanel` at `(500, 300, 400, 300)` on `@MainActor`. Because the window belongs to omniblackd's own connection, native ownership is guaranteed, allowing transform validation even in unentitled environments. `defer { panel.orderOut(nil); panel.close() }` guarantees cleanup.
4. **Step 1 & Step 2 Transforms Application**:
   - Step 1: `WindowVisualTransform.concat(translation: (-500, -300), scale: (1, 1), semantics: .absolute)` applies pure translation $tx=-500, ty=-300$.
   - Step 2: `WindowVisualTransform.concat(translation: (-500, -300), scale: (2, 2), semantics: .absolute)` produces $a=2.0, d=2.0, tx=-500.0, ty=-300.0$.
   - Both steps commit via `connection.withTransaction(synchronous: true) { txn in txn.setTransform(wid: targetWID, transform: t) }`, which wraps `OmniBridge_TransactionSetWindowTransform` and `OmniBridge_TransactionCommit(txn, 1)`.
5. **Step 3 Invariant & Restoration**:
   Evaluating `WindowVisualTransform.restingTransform(forPhysicalRect: baseline, semantics: .absolute)` asserts $M_{\text{resting}} = \text{Translation}(-fx, -fy)$ and strictly verifies $M_{\text{resting}} \neq \text{.identity}$. Committing this resting transform back to WindowServer restores the window to its baseline state, ensuring foreign application windows are not left displaced.
6. **Robust Error Handling**:
   If a foreign window is targeted without Universal Ownership entitlements, WindowServer rejects `OmniBridge_TransactionCommit` with `kCGErrorCannotComplete` (1002/1003). The probe catches `OmniError.transactionFailure`, reports that foreign window mutation requires Universal Ownership, and exits cleanly with error diagnostics rather than crashing.

---

## 3. Caveats

- **Foreign Window Focus/Space Interaction**: If a foreign window is minimized or assigned to an inactive Mission Control space, `OmniBridge_GetWindowBounds` returns valid coordinates, but WindowServer may suppress visual rendering until the space is active.
- **Entitlement Requirement for Cross-Process Mutation**: Testing transforms on a foreign window (`--target <wid>`) requires Universal Ownership (`com.apple.private.skylight.universal-owner` or `amfi_get_out_of_my_way=1`). In standard SIP-enabled macOS without AMFI relaxation, testing foreign windows will report permission denied as expected, whereas testing on the native test panel succeeds unconditionally.
- No other caveats.

---

## 4. Conclusion

The specification in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_2/spec.md` provides a complete, production-ready blueprint for implementing `omniblackd --probe-primitives [--target <wid>]`. It:
- Integrates seamlessly with `WindowVisualTransform` (M0 Feature 1) and aligns with `WindowVisualTransformTests` (M0 Feature 3).
- Implements the complete probe flow (Universal Owner verification, native/foreign target acquisition, Step 1 Translation, Step 2 Concat, Step 3 Resting Invariant and Baseline Restoration).
- Provides dual output modes: formatted human-readable terminal banner and structured JSON telemetry (`--json`).
- Strictly adheres to the API Selection Hierarchy (Restricted > Private > Public), Zero Stubs, and Swift 6 Strict Concurrency.

---

## 5. Verification Method

1. **Compilation Check**:
   ```bash
   swift build
   swift build -c release
   ```
   Verify 0 errors and 0 warnings under Swift 6 strict concurrency checks.
2. **Native Test Panel Probe Execution**:
   ```bash
   swift run omniblackd --probe-primitives
   ```
   Verify:
   - Steps 1, 2, and 3 display `[PASS]`.
   - Resting Invariant Check displays `PASSED (Translation != .identity)`.
   - Overall Status displays `ALL PRIMITIVE TESTS PASSED`.
   - Process exits with code 0.
3. **Structured JSON Telemetry Verification**:
   ```bash
   swift run omniblackd --probe-primitives --json
   ```
   Verify valid JSON output with `.overallSuccess == true` and 3 step reports.
4. **Invalid Window Target Handling**:
   ```bash
   swift run omniblackd --probe-primitives --target 99999999
   ```
   Verify graceful error output and clean exit with code 1.
5. **Visual Delay Validation**:
   ```bash
   swift run omniblackd --probe-primitives --probe-delay 250
   ```
   Verify panel appears on screen at $(500, 300)$, translates, scales by $2\times$, restores, and closes cleanly.
