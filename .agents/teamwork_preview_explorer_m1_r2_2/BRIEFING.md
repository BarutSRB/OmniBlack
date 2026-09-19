# BRIEFING — 2026-09-18T11:07:00Z

## Mission
Formulate concrete fix strategy and exact patch logic for Defect 3 (bounds/wrap-around check in Routine 96547) and Defect 4 (UAF concurrency defect in resolveDesktop).

## 🔒 My Identity
- Archetype: explorer
- Roles: explorer, investigator, synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_2/
- Original parent: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Milestone: m1_r2

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Formulate fix strategy for Defect 3 (Routine 96547 bounds check in OmniBridge.c) and Defect 4 (resolveDesktop UAF concurrency defect in MachDockServer.swift & OmniBridge.c)

## Current Parent
- Conversation ID: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Sources/OmniBridge/OmniBridge.c` (lines 631–674)
  - `Sources/OmniBridge/include/OmniBridge.h` (lines 186–236)
  - `Sources/OmniCore/MachDockServer.swift` (lines 13–96, 120–125)
  - `Tests/OmniCoreTests/MachIPCConcurrencyTests.swift` (lines 440–460)
  - `Tests/OmniCoreTests/MachIPCTests.swift` (lines 103–113, 365–420)
  - `Tests/OmniCoreTests/MachIPCAdversarialTests.swift` (lines 102–112, 470–505)
  - `Tests/OmniCoreTests/Phase5IntegrationTests.swift` (lines 300–360)
- **Key findings**:
  - Defect 3: `spaceUUIDLen` is at offset 0x24..0x27. Checking `msgh_size >= 36` causes an out-of-bounds read on 36-byte messages. Furthermore, `request->msgh_size >= (0x2C + ulen)` wraps around when `ulen = 0xFFFFFFF0`. Fixed by checking `msgh_size >= 0x2C` before reading `spaceUUIDLen`, and using safe subtraction `(request->msgh_size - 0x2C) >= ulen`.
  - Defect 4: `MachDockServerBridgeState.cachedDesktopCStringPtr` freed the previous pointer on subsequent calls, causing a UAF if another thread was in `OmniBridge.c:memcpy`. Fixed by eliminating `cachedDesktopCStringPtr` entirely, generating independent `strdup` heap allocations per call, and transferring ownership to `OmniBridge.c`, which calls `free((void *)path)` immediately after `memcpy` (and on error/empty paths).
- **Unexplored areas**: None for Defect 3 and Defect 4. Complete fix strategy and diffs produced.

## Key Decisions Made
- Formulated exact C patch for Routine 96547 in `OmniBridge.c`.
- Designed caller-owned C string memory lifecycle for `resolveDesktop` and `OmniBridge.c`.
- Documented downstream test suite adjustments to avoid double-free hazards in test recorders.
- Authored comprehensive `fix_strategy.md` and `handoff.md`.

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_2/fix_strategy.md` — Concrete fix strategy, diff patches, and verification specs for Defect 3 & 4
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_2/handoff.md` — 5-component self-contained handoff report
