# Forensic Integrity Audit Report: Milestone M4 (CLI & IPC Integration)

**Work Product**: Milestone M4: CLI & IPC Integration (Feature 17: `IPC_CLI_Subcommands`, Feature 18: `IPC_SplitRatio`)  
**Auditor**: `teamwork_preview_auditor_m4`  
**Date**: 2026-09-22T05:34:00Z  
**Parent Conversation ID**: `9200cf59-708f-4c5d-b05b-8e2687eddf63`  
**Profile**: General Project  
**Integrity Mode**: Development (per `ORIGINAL_REQUEST.md`)  
**Verdict**: **CLEAN**

---

## Executive Summary

A comprehensive, adversarial forensic integrity audit was conducted across the OmniBlack codebase focusing on Milestone M4 deliverables and repository-wide integrity. The audit encompassed static source code analysis across `Sources/OmniCore/` and `Sources/omniblackd/`, inspection of private/restricted SPI usage against `AGENTS.md` hierarchy rules, verification of WindowServer atomic transaction batching via `SLSTransaction`, and empirical execution of debug and release compilation alongside the complete test suite under Swift 6 strict concurrency.

All checks passed unconditionally. The implementation contains zero dummy methods, stubs, unhandled cases, or hardcoded mock returns. Client window manipulations strictly adhere to the Restricted > Private SPI hierarchy with 100% zero public `AXUIElement` or `AppKit` mutations on managed windows. All geometric, level, and transform changes are batched atomically through `SLSTransaction`.

---

## Phase Results

| Phase / Check | Description | Status | Details |
|---|---|:---:|---|
| **Phase 1: Zero-Stub & Source Scan** | Scan `Sources/OmniCore/` and `Sources/omniblackd/` for stubs, dummy returns, or unhandled cases | **PASS** | 0 `TODO`, 0 `FIXME`, 0 empty methods, 0 dummy returns across all production files. |
| **Phase 2: API Selection Hierarchy** | Ensure 100% zero public `AXUIElement` or `AppKit` window mutations in production paths | **PASS** | 0 AX window mutations in production; `OmniBridge_GetAXMutationCount() == 0`; AppKit restricted to internal UI/panels and read-only queries. |
| **Phase 3: Atomic Batching** | Verify visual transform, geometry, and level modifications batch atomically via `SLSTransaction` | **PASS** | All layout, level, and visual transforms committed via `WindowServerConnection.withTransaction` wrapping `OmniBridge_Transaction*`. |
| **Phase 4: Swift 6 Strict Concurrency Build** | Execute `swift build` and `swift build -c release` | **PASS** | Exit code 0, 0 warnings, 0 errors in both debug and release configurations (`.swiftLanguageMode(.v6)`). |
| **Phase 5: Full Test Suite Execution** | Execute `swift test --no-parallel` | **PASS** | Exit code 0, 800/800 tests passing across 82 test suites with 0 failures. |
| **Phase 6: M4 Unit & Challenger Suites** | Execute `IPCSocketServerTests` and `Milestone4IPCChallengerTests` | **PASS** | 11/11 unit tests and 9/9 empirical challenger tests passed. |
| **Phase 7: CLI Subcommand Verification** | Execute `swift run omniblackd msg -h` | **PASS** | Prints comprehensive documentation for all 9 CLI subcommands, exit code 0. |

---

## Detailed Forensic Evidence

### 1. Zero Stub Policy Audit (`Sources/OmniCore/` & `Sources/omniblackd/`)

1. **Static Analysis for Placeholder Tokens**:
   - `TODO` / `FIXME` / `STUB` / `mock` / `fake`: Scanned `Sources/OmniCore/` and `Sources/omniblackd/`. Found **0** occurrences.
   - `NotImplemented`: **0** occurrences in `Sources/OmniCore/` and `Sources/omniblackd/`. (In `Sources/OmniBridge/OmniBridge.c`, `kCGErrorNotImplemented` is returned only as the standard CoreGraphics error code when a private SPI symbol is unavailable at runtime).
   - Empty method declarations (`func ... { }`): Scanned via regular expression. Found **0** occurrences.

2. **Analysis of Milestone M4 Implementations**:
   - `Sources/OmniCore/DwindleTree.swift`:
     - `setSplitRatio(windowID:ratio:)` (lines 638–652) performs mathematical clamping `[0.1, 1.9]` and executes layout recalculation via `solveInternal(in: area)`.
     - `adjustSplitRatio(windowID:delta:)` correctly adjusts enclosing container ratio and solves geometry.
   - `Sources/OmniCore/DwindleLayoutEngine.swift`:
     - `adjustSplitRatio` (lines 379–384) and `setSplitRatio` (lines 388–393) route to the target workspace's `DwindleTree`.
   - `Sources/OmniCore/NiriRibbon.swift`:
     - `moveColumn(index:direction:)` (lines 135–149) swaps columns with boundary bounds checks and tracks `activeColumnIndex`.
   - `Sources/OmniCore/NiriLayoutEngine.swift`:
     - `moveColumn` (lines 298–303) and `setColumnWidth` (lines 366–371) mutate ribbon state and trigger layout solves.
   - `Sources/OmniCore/LiveWindowManager.swift`:
     - `adjustSplitRatio(windowID:delta:ratio:animated:)` (lines 2397–2426) resolves focused window, modifies tree split ratio, and triggers `applyLayoutToDisplay`.
     - `moveToWorkspace(windowID:workspace:silent:animated:)` (lines 2430–2485) safely parses numeric workspace IDs and `special:<name>` scratchpads, reassigning workspace ownership and moving WindowServer spaces via `txn.moveWindow(wid:toSpace:)`.
     - `focusColumn`, `moveColumn`, `setColumnWidth`, `setDefaultAnimationStyle` are fully implemented without stubs.
   - `Sources/OmniCore/IPCSocketServer.swift`:
     - `IPCRequest` and `execute(request:)` (lines 1369–1678) fully handle all 12 JSON-RPC methods: `toggle_special_workspace`, `move_to_workspace`, `split_ratio`, `add_rule`, `get_rules`, `set_animation_style`, `focus_column`, `move_column`, `consume_window`, `expel_window`, `set_column_width`, `set_layout`.
     - Full JSON-RPC 2.0 error handling (`-32700 Parse error`, `-32600 Invalid Request`, `-32601 Method not found`, `-32602 Invalid params`, `-32603 Internal error`) with original `id` preservation (Int, String, null).
     - Robust socket management: `0700` directory permission, `0600` socket file permission, `SO_NOSIGPIPE` socket flags, and clean socket unlinking.
   - `Sources/omniblackd/main.swift`:
     - `handleIPCClientCommand(arguments:)` (lines 271–530) handles all 9 CLI subcommands (`togglespecialworkspace`, `movetoworkspace`, `splitratio`, `windowrulev2`, `focus-col`, `consume-col`, `expel-col`, `set-column-width`, `set-layout`) with client-side syntax validation and proper process exit codes.
     - 4-tier socket path resolution: `--socket` -> `OMNIBLACK_SOCKET` -> `/tmp/omniblack.sock` -> `~/.config/omniblack/omniblack.sock`.

---

### 2. AGENTS.md API Selection Hierarchy Compliance

1. **Public AXUIElement Mutation Audit**:
   - Searched `Sources/OmniCore/` and `Sources/omniblackd/` for `AXUIElementSetAttributeValue`, `AXUIElementPerformAction`, and related mutation APIs.
   - Findings: **0** public AX mutations in production paths.
   - In `OmniBridge.c`, legacy wrappers (`OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize`, `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`) are instrumented with atomic counter `s_ax_mutation_count`. Verified via `OmniBridge_GetAXMutationCount()` that this counter remains **0** during all normal operations and unit tests.
   - Window focus and activation is handled exclusively via private SPI `_SLPSSetFrontProcessWithOptions(&psn, wid, kCPSUserGenerated)` and `_SLSSpaceSetFrontPSN` (`LiveWindowManager.swift:2148-2159`).

2. **AppKit Usage Audit**:
   - `LiveWindowManager.swift`: AppKit usage is limited to `SpecialWorkspaceBackdropPanel` (an internal overlay `NSPanel` for dimming backdrop), `NSRecursiveLock`, `NSNumber` extraction, and read-only bundle ID inspection from `NSRunningApplication`. Client windows are never mutated via AppKit.
   - `LiveEventCoordinator.swift`: AppKit usage is strictly limited to observing `NSWorkspace` notifications (`didActivateApplicationNotification`, `didLaunchApplicationNotification`, `didTerminateApplicationNotification`, `didChangeScreenParametersNotification`).
   - `MotionPolicy.swift`: AppKit usage is limited to reading `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`.
   - `omniblackd/main.swift`: AppKit is used for `NSApplication.shared.run()` and creating a test `NSPanel` for `--probe-primitives` diagnostics when no external window is specified.

---

### 3. WindowServer Atomic Batching via SLSTransaction

1. **Transaction Encapsulation**:
   - All window mutations in `OmniCore` route through `WindowServerConnection.withTransaction(synchronous:)` (`WindowTransaction.swift:271`).
   - Under the hood, `WindowTransactionContext` translates calls into `OmniBridge_TransactionSetWindowTransform`, `OmniBridge_TransactionSetWindowAlpha`, `OmniBridge_TransactionOrderWindow`, `OmniBridge_TransactionSetWindowSystemLevel`, `OmniBridge_TransactionSetWindowLockedBounds`, `OmniBridge_TransactionMoveWindowWithGroup`, and commits atomically via `OmniBridge_TransactionCommit`.

2. **Lockstep Visual Transform Batching**:
   - In `CompositorAnimationLoop.swift` (lines 300–354), during each 120Hz display link tick, all active window visual transforms and the focused hardware border window transform are committed in the **exact same** `SLSTransaction`.
   - In `LiveWindowManager.swift` (lines 2576–2583 and 2650–2654), special workspace window levels (`SpecialWorkspaceManager.floatingWindowLevel`), orders (`.above`, `.out`), and alphas are batched atomically.

---

### 4. Build and Strict Concurrency Verification

1. **Debug Build (`swift build`)**:
   ```
   Building for debugging...
   Build complete! (0.55 secs.)
   ```
   *Result*: Exit Code 0, 0 warnings, 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

2. **Release Build (`swift build -c release`)**:
   ```
   Building for production...
   Build complete! (17.52 secs.)
   ```
   *Result*: Exit Code 0, 0 warnings, 0 errors under Swift 6 strict concurrency.

---

### 5. Test Suite Verification

1. **Repository-Wide Test Execution (`swift test --no-parallel`)**:
   ```
   ✔ Test run with 800 tests in 82 suites passed after 29.431 seconds.
   ```
   *Result*: Exit Code 0, 800/800 tests passed (100% pass rate).

2. **M4 Unit & Protocol Test Suite (`swift test --filter IPCSocketServerTests`)**:
   - 11/11 tests passed in 0.066s:
     - Socket lifecycle, 0700/0600 permissions, EADDRINUSE handling, clean unlinking
     - All M4 JSON-RPC methods (`toggle_special_workspace`, `move_to_workspace`, `split_ratio`, `add_rule`, `get_rules`, `set_animation_style`, `focus_column`, `move_column`, `consume_window`, `expel_window`, `set_column_width`, `set_layout`)
     - JSON-RPC 2.0 ID preservation (Int, String, negative, null)

3. **M4 Challenger Test Suite (`swift test --filter Milestone4IPCChallengerTests`)**:
   - 9/9 tests passed in 0.122s:
     - Challenger 1: Dynamic split ratio (+0.1, -0.1, absolute 0.6, bounds clamping) maintains exact proportional geometry
     - Challenger 2: Special workspace migration and toggle operations via JSON-RPC and CLI
     - Challenger 3: Window rules v2 dynamic injection, query, and runtime evaluation via IPC
     - Challenger 4: Niri column focus, width presets, column movement, consumption and expulsion via IPC
     - Challenger 5: Dual-mode layout switching between dwindle and ribbon via IPC
     - Challenger 6: 30 concurrent task group IPC requests complete with zero dropped connections
     - Challenger 7: Broken pipe disconnect during write and oversized 256KB payload handling
     - Challenger 8: Single-window and empty workspaces safely handle splitratio commands without crashing or corrupting frames
     - Challenger 9: Multi-window nested Dwindle BSP splits maintain proportional frame integrity across hierarchy

4. **CLI Subcommand Probe (`swift run omniblackd msg -h`)**:
   - Prints full help banner detailing all 9 subcommands, flags, and usage. Exit code: 0.

---

## Conclusion & Binary Verdict

Milestone M4 satisfies all architectural, functional, security, and integrity requirements. The codebase exhibits zero stubs, zero dummy returns, zero public AX window mutations, strict atomic WindowServer batching, and 100% test pass rate across 800 tests under Swift 6 strict concurrency.

**Verdict: CLEAN**
