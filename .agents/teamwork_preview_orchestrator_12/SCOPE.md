# Scope: WindowServer & SkyLight Reverse Engineering & Runtime Probing (Gen 12)

## Architecture
Comprehensive reverse engineering of macOS WindowServer, SkyLight framework, and Dock Mach MIG subsystems in a SIP-disabled arm64e research environment:
1. **Mach MIG IPC Subsystems**: Complete mapping of 6 SkyLight MIG subsystems (29000, 30000, 32000, 33000, 34000, 35000; 808 routines), 1 Dock MIG subsystem (96500; 52 routines), bootstrap registration points (`com.apple.windowserver`, `com.apple.windowserver.active`, `com.apple.CARenderServer`), connection elevation (`_XNewConnectionPort`), and transaction dispatch (`_XTransactionCommitAsync`).
2. **SkyLight Transactions & Universal Owner**: Wire protocol serialization (LEB128, 48B matrix structs, UUIDs), absolute transform geometry ($T(-fx, -fy) \neq \mathbf{I}$), layer ordering, and dual-barrier security (`com.apple.private.skylight.universal-owner` and bit 25 `0x02000000`).
3. **Catalogs & Clean Interface Bindings**: Machine-readable JSON and Markdown catalogs, clean C headers (`OmniBridge_MachMIG.h`, `OmniBridge_SkyLightTransactions.h`, `OmniBridge.h`), and Swift 6 strictly concurrent bindings in `OmniBridge` / `OmniCore`.
4. **Dynamic Introspection & Runtime Probing Toolchain**: Verified non-blocking DTrace scripts, LLDB automation harnesses, and Mach interposers executing against live WindowServer (PID 621) with 0 watchdog crashes and 0 panics.

## Feature Inventory
| # | Feature | Description | Milestone | Source |
|---|---------|-------------|-----------|--------|
| 1 | MIG_Subsystem_Catalog | Complete extraction of all 7 MIG subsystems (860 routines) with IDs, routine names, argument/reply payload structures | M1 | ORIGINAL_REQUEST §R1 |
| 2 | Mach_Bootstrap_Ports | Documented 10 launchd bootstrap endpoints and registration call chains in SkyLight | M1 | ORIGINAL_REQUEST §R1 |
| 3 | SkyLight_Transaction_Pipeline | Wire serialization, opcode dispatch (0x01–0x0C, 0x1C–0x2C), VBlank sync, atomicity | M2 | ORIGINAL_REQUEST §R2 |
| 4 | Window_Transform_Math | Screen-to-Surface math, absolute semantics ($T \times S$), resting transform invariant $T(-fx, -fy) \neq \mathbf{I}$ | M2 | ORIGINAL_REQUEST §R2 |
| 5 | Universal_Owner_Pipelines | Dual barrier checks, `com.apple.private.skylight.universal-owner`, bit 25, delegation via MIG 30002 | M2 | ORIGINAL_REQUEST §R2 |
| 6 | Actionable_Catalogs | Publication-grade JSON and Markdown catalogs detailing all 860 routines, symbols, offsets | M3 | ORIGINAL_REQUEST §R3 |
| 7 | Clean_C_Swift_Headers | Compilable C and Swift 6 interface headers adhering to Restricted > Private > Public hierarchy | M3 | ORIGINAL_REQUEST §R3 |
| 8 | Runtime_Probing_Toolchain | Executable DTrace, LLDB python harnesses, and Mach interposer executing live against WindowServer | M4 | ORIGINAL_REQUEST §R4 |
| 9 | Live_Execution_Verification | Empirical execution of runtime probe against live WindowServer recording events safely | M4 | ORIGINAL_REQUEST §R4 |
| 10 | Comprehensive_Verification | Swift 6 strict concurrency (`swift build`), `clang -fsyntax-only`, 100% test pass (`swift test`), Forensic Audit | M5 | ORIGINAL_REQUEST §Acceptance Criteria |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| M0 | Survey & Binary Reconnaissance | 3 parallel exploratory surveys mapping MIG tables, transactions, probes | none | DONE |
| M1 | MIG IPC & Transaction Implementation | Deliver catalogs, C/Swift headers, docs, and runtime probe suite | M0 | DONE |
| M2 | Review & Empirical Stress Testing | 2 Reviewers + 2 Challengers testing builds, live WindowServer probes | M1 | DONE |
| M3 | Forensic Integrity Audit & Final Gate | Independent forensic audit verification against zero-stub & integrity rules | M2 | DONE |

## Gate Result: PASS
- Reviewer 12.1: APPROVE
- Reviewer 12.2: APPROVE
- Challenger 12.1: APPROVE
- Challenger 12.2: APPROVE
- Auditor 12.1: CLEAN
