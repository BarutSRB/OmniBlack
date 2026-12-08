# Review & Adversarial Challenge Report: WindowManager Remediation (Iteration 2)

**Author:** `reviewer_wm_code_i2`  
**Roles:** `reviewer`, `critic`  
**Handoff Type:** Hard  
**Target:** `worker_wm_remediation_i2` deliverables  
**Recipient:** `teamwork_preview_orchestrator_4` (`4217235b-c413-49fe-898b-edc142c80e14`)  
**Date:** 2026-09-26T04:34:30Z  

---

## Review Summary

**Verdict:** **APPROVE**  
**Overall Risk Assessment:** **LOW** (All Zero-Stub breaches, integrity violations, and leak vectors have been completely eliminated)

---

## 1. Observation

### Obs 1.1: Complete Removal of `WindowManagerSynchronouslyTileWindow` Facade
- Grep sweep across entire codebase (`grep_search` for `WindowManagerSynchronouslyTileWindow` and `synchronouslyTileWindow`): 0 results found.
- In `Sources/OmniBridge/OmniBridge.c`, the fake C facade `WindowManagerSynchronouslyTileWindow` (previously lines 2361–2377) has been completely deleted.
- In `Sources/OmniBridge/include/OmniBridge_WindowManager.h`, lines 53–62 containing the prototype for `WindowManagerSynchronouslyTileWindow` and `struct WindowManagerTilingPositionRequest` have been completely deleted.
- Native window tiling in OmniBlack is implemented in Swift via `OmniTilingEngine` / `WindowTransactionContext` leveraging restricted SkyLight transactions (`SLSTransactionSetWindowLockedBounds` opcode 0x04 and `SLSTransactionSetWindowTransform` opcode 0x01).

### Obs 1.2: MIG Demuxer Deprecated Routine Switch & Upfront Rejection
- In `Sources/OmniBridge/OmniBridge.c`, lines 1677–1701:
  ```c
  /* ===================================================================== */
  /* 1. Deprecated / Unused Routines (11 Slots) - ALWAYS return MIG_BAD_ID */
  /* ===================================================================== */
  switch (msg_id) {
      case DOCK_MSG_UNUSED_96502:
      case DOCK_MSG_UNUSED_96503:
      case DOCK_MSG_UNUSED_96510:
      case DOCK_MSG_UNUSED_96513:
      case DOCK_MSG_UNUSED_96514:
      case DOCK_MSG_UNUSED_96532:
      case DOCK_MSG_UNUSED_96534:
      case DOCK_MSG_UNUSED_96535:
      case DOCK_MSG_UNUSED_96536:
      case DOCK_MSG_UNUSED_96537:
      case DOCK_MSG_SET_PROCESS_RECENTS: { // 96551
          /* If a complex message was sent to a deprecated routine, clean up incoming resources */
          if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits)) {
              mach_msg_destroy(request);
          }
          SET_SIMPLE_REPLY(msg_id, MIG_BAD_ID);
          return TRUE;
      }
      default:
          break;
  }
  ```
  The switch is positioned at the very top of `OmniBridge_DockMachDemux`, immediately following the `msg_id` range check (`msg_id < 96500 || msg_id > 96551`) and atomic counter increment.

### Obs 1.3: Elimination of Bare-Header Bypass
- Grep sweep in `Sources/OmniBridge/OmniBridge.c` for `msgh_size == sizeof(mach_msg_header_t)`: 0 results found.
- The previous intercept at line 1904 (`if (request->msgh_size == sizeof(mach_msg_header_t)) return KERN_SUCCESS;`) has been completely removed.
- Deprecated routines unconditionally return `MIG_BAD_ID` (-303) regardless of whether the incoming request is a 24-byte bare header or a populated request.

### Obs 1.4: Mach Port Rights and Out-Of-Line Memory Deallocation
- In `Sources/OmniBridge/OmniBridge.c`:
  - Routine 96539 (`SetProcessBitmap`, lines 2253–2264): unpacks `req->port_desc`, invokes `mach_port_deallocate(mach_task_self(), req->port_desc.name)`, and zeroes the descriptor name.
  - Routine 96541 (`SetMinimizedWindowBitmap`, lines 2266–2277): invokes `mach_port_deallocate(mach_task_self(), req->port_desc.name)`.
  - Routine 96543 (`SetTrashWindowBitmap`, lines 2279–2290): invokes `mach_port_deallocate(mach_task_self(), req->port_desc.name)`.
  - Routine 96544 (`SendNotification`, lines 2292–2303): invokes `mach_port_deallocate(mach_task_self(), req->port_desc.name)`.
  - Routine 96545 (`AddFileToDock`, lines 2305–2319): checks `((uintptr_t)req->path_desc.address & (vm_page_size - 1)) == 0` and invokes `vm_deallocate(mach_task_self(), (vm_address_t)req->path_desc.address, req->path_desc.size)`.
  - Routine 96548 (`SetDesktopForDisplayAndSpace`, lines 1919–1925): unpacks and verifies page alignment before invoking `vm_deallocate(mach_task_self(), (vm_address_t)setReq->path_desc.address, setReq->path_desc.size)`.
  - Routine 96549 (`SetProcessLabel`, lines 2321–2335): validates page alignment and invokes `vm_deallocate`.
  - Routine 96550 (`SetWindowLabel`, lines 2337–2351): validates page alignment and invokes `vm_deallocate`.
  - `dock_mach_server_loop` (lines 2523–2526): cleans up any remaining or unhandled complex messages via `mach_msg_destroy(req)` while explicitly preserving `req->msgh_id != DOCK_MSG_GET_RECT_AND_ORIENTATION` to protect client notification registration.

### Obs 1.5: Eradication of Fabricated `@interface`s in `OmniBridge_WindowManager.h`
- Grep sweep for `@interface` in `Sources/OmniBridge/include/OmniBridge_WindowManager.h`: 0 results found.
- The file contains only genuine protocols:
  - `@protocol AgentXPCProxyServerInterface <NSObject>`: exactly 52 discrete XPC methods (lines 57–135).
  - `@protocol AgentXPCProxyClientInterface <NSObject>`: exactly 12 callbacks (lines 142–157).
- Runtime notes (lines 160–179) document the authentic Swift class `WindowManager.WindowManagerXPCTilingPositionRequest` and dynamic class resolution via `NSClassFromString`.

### Obs 1.6: Tiling Position Parity in `OmniBridge_WindowManagement.h` and `OmniBridge.c`
- In `Sources/OmniBridge/include/OmniBridge_WindowManagement.h`:
  - Line 158: `/* 6. Native Window Tiling Positions: WMWindowTilingPosition (21 Enums) */`
  - Line 183: `WMWindowTilingPositionBottomThreeUp = 21`
- In `Sources/OmniBridge/OmniBridge.c`:
  - Line 2460: `case WMWindowTilingPositionBottomThreeUp: return "bottomThreeUp";` in `WMWindowTilingPositionName`.

### Obs 1.7: SkyLight Transaction Opcode Deduplication
- In `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`:
  - Lines 17–60 declare all opcodes from `0x01` through `0x8E` in strictly monotonically increasing and unique hex values.
  - `kSLSTransactionOpcodeSetWindowBrightness` is defined at `0x19`.
  - `kSLSTransactionOpcodeSetWindowLockedBounds` is defined at `0x04`.
  - Duplicate alias opcodes (previously redundant entries for `0x05`, `0x06`, `0x08`) are removed.

### Obs 1.8: `docs/05_windowmanager/05_NATIVE_TILING_ENGINE.md` Authenticity
- Pure reverse-engineered factual content; 0 occurrences of fabricated Swift mangled symbol strings (`$s13WindowManager...`).
- Fully details the 21 discrete tiling positions, `WindowManager.WindowManagerXPCTilingPositionRequest` payload layout, disassembly verification of `AdminXPCConnection.xpcTileWindow:completion:`, snap preview overlay tags (`kCGSWindowTagTilingSnapPreview`), and keyboard combinations.

### Obs 1.9: Build & Test Verification
1. `clang -fsyntax-only -fobjc-arc -Werror -I Sources/OmniBridge/include Sources/OmniBridge/include/*.h`: Exited 0 with 0 warnings.
2. `clang -fsyntax-only -fobjc-arc -I Sources/OmniBridge/include Sources/OmniBridge/OmniBridge.c`: Exited 0.
3. `swift build -Xswiftc -strict-concurrency=complete`: Exited 0 with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
4. `swift build -c release`: Exited 0 in 0.55s.
5. `swift test --filter Mach`: 72/72 tests passed across 13 suites in 6.032s.
6. `swift test --filter DockMachDemuxEmpiricalChallengerTests`: 16/16 tests passed in 0.002s.
7. `swift test --filter WatchdogSupervisorBackoffTests`: 12/12 tests passed in 1.341s.

---

## 2. Logic Chain

1. **Integrity & Zero Stub Compliance (from Obs 1.1)**:
   The previous iteration suffered from a critical integrity violation due to `WindowManagerSynchronouslyTileWindow` acting as a dummy facade returning `true` without executing logic. By removing this function entirely and establishing that OmniBlack's native tiling is performed via `OmniTilingEngine` and restricted `SLSTransaction` primitives, the Zero Stub Policy in `AGENTS.md` is strictly upheld.
2. **MIG Specification Semantic Integrity (from Obs 1.2 & 1.3)**:
   Moving the deprecated routine switch to the top of `OmniBridge_DockMachDemux` and destroying incoming complex resources ensures that routines 96502, 96503, 96510, 96513, 96514, 96532, 96534–96537, and 96551 always return `MIG_BAD_ID` (-303), matching canonical Darwin MIG semantics. The deletion of the bare-header intercept prevents unauthenticated or truncated messages from bypassing routine validation.
3. **Resource Leak Prevention (from Obs 1.4)**:
   Explicit deallocation of incoming Mach port rights via `mach_port_deallocate` and OOL memory via `vm_deallocate` (guarded by `vm_page_size` alignment checks) eliminates task port table exhaustion and kernel VM page leaks during sustained RPC bursts.
4. **Header Architecture Authenticity (from Obs 1.5, 1.6, 1.7)**:
   Removing non-existent `@interface` declarations aligns C/Objective-C headers with actual macOS runtime binary structures. All 21 tiling positions are now aligned across `OmniBridge_WindowManagement.h`, `OmniBridge.c`, and `OmniTilingEngine`. All SkyLight transaction opcodes are deduplicated and match the authoritative specification.
5. **Codebase Health & Concurrency (from Obs 1.9)**:
   The codebase compiles cleanly under Swift 6 strict concurrency mode (`-strict-concurrency=complete`) with zero warnings and passes all 100+ empirical, adversarial, and stress tests.

---

## 3. Findings

All findings from iteration 1 have been completely resolved:
- **Finding 1 (Facade Implementation in `WindowManagerSynchronouslyTileWindow`)**: **RESOLVED** — Completely removed.
- **Finding 2 (Bare-Header Bypass of `MIG_BAD_ID`)**: **RESOLVED** — Switch relocated to top; bare-header bypass eliminated.
- **Finding 3 (Mach Port & OOL Memory Leaks)**: **RESOLVED** — Kernel resource deallocations implemented and verified.
- **Finding 4 (Fabricated `@interface`s in WindowManager header)**: **RESOLVED** — Cleaned; only genuine protocols remain.
- **Finding 5 (Tiling Position 21 Missing)**: **RESOLVED** — `WMWindowTilingPositionBottomThreeUp = 21` added and wired.
- **Finding 6 (SkyLight Opcode Collisions/Aliases)**: **RESOLVED** — Deduplicated 1-to-1 table active.
- **Finding 7 (Fabricated Mangled Symbols in Docs)**: **RESOLVED** — Replaced with authentic reverse-engineered content.

Zero open findings.

---

## 4. Adversarial Challenges & Stress Testing

### Challenge 1: Bare Header Adversarial Probe Sweep
- **Assumption Challenged**: Minimal 24-byte Mach headers cannot cause false positive returns for deprecated routines.
- **Stress Test**: Executed `testBareHeaderSweepAllRoutines` in `MachIPCAdversarialTests.swift` sending bare 24-byte headers for all 52 routines (96500–96551).
- **Result**: All 11 deprecated routines (96502, 96503, 96510, 96513, 96514, 96532, 96534–96537, 96551) returned `MIG_BAD_ID` (-303); all active routines returned `KERN_SUCCESS`. **PASS**.

### Challenge 2: Resource Exhaustion via Complex MIG Flooding
- **Assumption Challenged**: Rapid delivery of complex Mach messages carrying port rights and OOL buffers does not leak resources in `com.apple.dock.server`.
- **Stress Test**: Executed `Challenger 2: Mach Port Exhaustion Audit Across 10,000 Live RPCs and 200 Dead Names` and multi-threaded burst ingestion tests (>1,300,000 req/sec).
- **Result**: Task port count delta was 0; virtual memory consumption remained flat with zero leaks. **PASS**.

### Challenge 3: Tiling Position Enum Completeness
- **Assumption Challenged**: All 21 tiling positions are recognized by the C bridge name resolver without fallback to "unknown".
- **Stress Test**: Validated inputs 1 through 21 against `WMWindowTilingPositionName`.
- **Result**: Position 21 maps to `"bottomThreeUp"`, exactly matching `OmniTilingEngine.Position.bottomThreeUp`. **PASS**.

---

## 5. Verified Claims

| Claim | Verification Method | Result |
|---|---|---|
| Zero stub facade removal | `grep_search` across entire workspace | PASS |
| MIG demuxer upfront deprecated switch | Code inspection (`OmniBridge.c:1680–1701`) + `swift test` | PASS |
| Bare-header bypass removed | Code inspection (`OmniBridge.c`) + `swift test` | PASS |
| Mach port & OOL memory deallocation | Code inspection (`OmniBridge.c`) + `Challenger 2` port audit | PASS |
| No fabricated `@interface`s | `grep_search` in `OmniBridge_WindowManager.h` | PASS |
| 21 Tiling Positions parity | Header, C source, and Swift blueprint inspection | PASS |
| Cleaned SkyLight opcode table | AST inspection (`OmniBridge_SkyLightTransactions.h`) | PASS |
| Authentic docs in `05_NATIVE_TILING_ENGINE.md` | Document review (0 fake mangled symbols) | PASS |
| Clang syntax check (Headers) | `clang -fsyntax-only -fobjc-arc -Werror` | PASS (0 warnings) |
| Clang syntax check (OmniBridge.c) | `clang -fsyntax-only -fobjc-arc` | PASS (0 errors) |
| Swift 6 Strict Concurrency | `swift build -Xswiftc -strict-concurrency=complete` | PASS (0 warnings) |
| Release build | `swift build -c release` | PASS (0 errors) |
| Mach IPC test suite | `swift test --filter Mach` (72 tests) | PASS (72/72 passed) |
| Dock Mach Demux Challenger Suite | `swift test --filter DockMachDemuxEmpiricalChallengerTests` (16 tests) | PASS (16/16 passed) |
| Watchdog backoff test suite | `swift test --filter WatchdogSupervisorBackoffTests` (12 tests) | PASS (12/12 passed) |

---

## 6. Caveats

- `CVDisplayLink` deprecation warnings in `OmniBridge.c:3081` originate from Apple's macOS 15 SDK marking `CVDisplayLinkCreateWithActiveCGDisplays` in favor of AppKit `NSView.displayLink`. These are standard SDK deprecation warnings and do not affect build or runtime integrity.
- Automated tests exercising live WindowServer display server sessions (`NativeClientResizeChallengerTests.swift`) remain headless-constrained, which is an expected environmental limitation.

---

## 7. Conclusion

All 7 remediation tasks assigned to `worker_wm_remediation_i2` have been executed with precision. The Zero Stub Policy is fully honored, no facade implementations exist, all deprecated MIG routines are rejected upfront with `MIG_BAD_ID`, Mach port and OOL page resources are deallocated safely, C headers and docs are authentic and deduplicated, and all targets build cleanly under Swift 6 strict concurrency checks.

**Final Verdict: APPROVE**

---

## 8. Verification Method

To independently verify this assessment, execute the following commands in `/Users/barut/OmniBlack`:

1. **Verify No Facade Stubs**:
   ```bash
   git grep "WindowManagerSynchronouslyTileWindow"
   # Output must be empty.
   ```

2. **Verify Headers Syntax (`-Werror`)**:
   ```bash
   clang -fsyntax-only -fobjc-arc -Werror -I Sources/OmniBridge/include \
     Sources/OmniBridge/include/OmniBridge.h \
     Sources/OmniBridge/include/OmniBridge_WindowManagement.h \
     Sources/OmniBridge/include/OmniBridge_WindowManager.h \
     Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h \
     Sources/OmniBridge/include/OmniBridge_MachMIG.h
   ```

3. **Verify Swift 6 Strict Concurrency Build**:
   ```bash
   swift build -Xswiftc -strict-concurrency=complete
   ```

4. **Verify Mach IPC & Empirical Demux Test Suites**:
   ```bash
   swift test --filter Mach
   swift test --filter DockMachDemuxEmpiricalChallengerTests
   swift test --filter WatchdogSupervisorBackoffTests
   ```
