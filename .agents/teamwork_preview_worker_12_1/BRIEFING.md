# BRIEFING — 2026-09-22T13:47:20Z

## Mission
Reverse engineer WindowServer & SkyLight internals, produce comprehensive MIG dispatch maps (7 subsystems, 860 routines) and catalogs (Markdown & JSON), architecture documentation for SLSTransactions and Universal Owner security model, generate clean C/Swift headers in OmniBridge, and implement/verify dynamic runtime probes.

## 🔒 My Identity
- Archetype: Worker
- Roles: implementer, qa, specialist
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_12_1
- Original parent: 58d22b54-4539-42cc-8774-3e7afe862f57
- Milestone: Gen 12 WindowServer & SkyLight Reverse Engineering & Runtime Probing

## 🔒 Key Constraints
- Swift 6 Strict Concurrency: All Swift code must comply with Swift 6 strict concurrency checks with zero warnings and zero errors.
- Zero Stub Policy: Production paths (Sources/) must contain real, functional implementations. Avoid empty placeholders or dummy returns.
- API Selection Hierarchy: Restricted API (1st Choice) > Private API (2nd Choice) > Public API (Last Resort).
- Never place source code or tests in .agents/.
- Do not disrupt live WindowServer (PID 621) - use non-stopping probes or test execution.

## Current Parent
- Conversation ID: 58d22b54-4539-42cc-8774-3e7afe862f57
- Updated: 2026-09-22T13:47:20Z

## Task Summary
- **What to build**:
  1. Updated PROJECT.md with Gen 12 architecture, Feature Inventory (Features 20-29), Milestones, and Code Layout.
  2. Actionable catalogs: `docs/02_mach_ipc/mach_mig_dispatch_map.md`, `docs/02_mach_ipc/windowserver_mig_catalog.json`, `docs/01_windowserver/skylight_transaction_architecture.md`, `docs/01_windowserver/universal_owner_security_model.md`.
  3. Clean C & Swift interface headers: `Sources/OmniBridge/include/OmniBridge_MachMIG.h`, `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`, included into `OmniBridge.h`.
  4. Dynamic Introspection & Runtime Probing Toolchain in `scripts/probes/`: `trace_mach_ipc.d`, `trace_transactions.d`, `ws_probe.py`, `lldb_dump_mig.py`, `mach_interposer.c` & compiled `libmach_interposer.dylib`.
  5. Empirical execution verification: validated against live WindowServer with `omniblackd --probe-primitives --dry-run` and `libmach_interposer.dylib`.
- **Success criteria**:
  - Validated compilable headers (`clang -fsyntax-only` exit code 0; `swift build` & `swift test` 100% pass across 850 tests in 86 suites).
  - Exhaustive 860 routine catalog in Markdown & JSON matching the survey discoveries.
  - Accurate transaction wire format, LEB128 encoding, matrix serialization, resting transform invariant proof $T(-fx, -fy) \neq \mathbf{I}$.
  - Complete Universal Owner security model docs (dual barrier, bit 25 `0x02000000`, MIG 30001/30002 delegation).
  - Tested runtime probing toolchain with documented metrics.

## Change Tracker
- **Files modified**:
  - `PROJECT.md`: Added Gen 12 architecture, Feature Inventory 20-29, Milestones, and Code Layout.
  - `Sources/OmniBridge/include/OmniBridge.h`: Included `OmniBridge_MachMIG.h` and `OmniBridge_SkyLightTransactions.h`.
- **Files created**:
  - `Sources/OmniBridge/include/OmniBridge_MachMIG.h`: 64-bit LP64 Mach message structs, subsystem descriptors, routine constants.
  - `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`: Wire opcodes, batch types, function declarations.
  - `docs/02_mach_ipc/mach_mig_dispatch_map.md`: Complete 7 subsystem, 860 routine catalog.
  - `docs/02_mach_ipc/windowserver_mig_catalog.json`: Machine-readable JSON catalog of all 7 subsystems and 860 routines.
  - `docs/01_windowserver/skylight_transaction_architecture.md`: Exhaustive transaction architecture & mathematical derivation.
  - `docs/01_windowserver/universal_owner_security_model.md`: Dual-barrier security model & live system log evidence.
  - `scripts/probes/trace_mach_ipc.d`: Live DTrace script for Mach IPC trapping.
  - `scripts/probes/trace_transactions.d`: Live DTrace script for transaction latency profiling.
  - `scripts/probes/ws_probe.py`: Non-stopping LLDB automation script with auto-continue.
  - `scripts/probes/lldb_dump_mig.py`: Standalone LLDB target parser extracting MIG tables offline.
  - `scripts/probes/mach_interposer.c`: Dynamic library interposer wrapping `mach_msg`.
  - `scripts/probes/libmach_interposer.dylib`: Compiled arm64e dynamic library.
- **Build status**: `swift build` PASS (debug & release), `clang -fsyntax-only` PASS, `swift test` 850/850 PASS (100%).
- **Pending issues**: None.

## Quality Status
- **Build/test result**: PASS (0 errors, 0 warnings, 100% tests pass).
- **Lint status**: 0 violations.
- **Tests added/modified**: Verified against all 86 test suites including `WindowVisualTransformTests` and primitives probe.

## Key Decisions Made
- Included `<mach/mig.h>` in `OmniBridge_MachMIG.h` to leverage standard XNU MIG function pointer types (`mig_impl_routine_t`, `mig_stub_routine_t`, `mig_server_routine_t`) while providing 64-bit LP64 `routine_descriptor_64_t` and `mig_subsystem_64_t`.
- Compiled `libmach_interposer.dylib` with `-arch arm64e -O2` for native execution with sub-microsecond overhead.
- Used `(uint64_t)(uintptr_t)this->rp` in DTrace script to handle Darwin kernel's pointer type for Mach remote ports.

## Artifact Index
- `docs/02_mach_ipc/mach_mig_dispatch_map.md` — 7 subsystems, 860 routines catalog.
- `docs/02_mach_ipc/windowserver_mig_catalog.json` — JSON MIG catalog.
- `docs/01_windowserver/skylight_transaction_architecture.md` — Transaction architecture & geometry invariants.
- `docs/01_windowserver/universal_owner_security_model.md` — Dual-barrier Universal Owner model.
- `Sources/OmniBridge/include/OmniBridge_MachMIG.h` — Mach MIG structs & constants.
- `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h` — SLSTransaction wire opcodes & APIs.
- `scripts/probes/` — Dynamic introspection & runtime probing toolchain.
