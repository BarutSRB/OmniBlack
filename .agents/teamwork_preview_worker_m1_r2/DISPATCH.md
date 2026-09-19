# DISPATCH — 2026-09-18T11:20:00Z

## Target
`teamwork_preview_worker_m1_r2`

## Objective
Apply the exact patches and remediations for the 4 defects discovered during Milestone 1 Gate Iteration 1:
1. Defect 1: AddressSanitizer Stack Buffer Overflow in Routine 96501 (BounceAppTile PSN variant).
2. Defect 2: Untrusted OOL Memory Descriptor Lengths in Routines 96507 & 96508 (MinimizeWindowWithTitle, MinimizeManyWindowsWithTitle).
3. Defect 3: Routine 96547 Memory Overread (< 44B) and Integer Wrap-Around Protection.
4. Defect 4: Use-After-Free Concurrency Defect in Desktop Resolver (Caller-Owned Memory Contract).

## Authoritative Specifications & Fix Strategies
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_1/fix_strategy.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_1/patch_m1_defects.patch`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_2/fix_strategy.md`
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_3/test_plan.md`

## 2026-09-18T11:21:00Z
Received dispatch request:
Exclusively owned files for modification:
- Sources/OmniBridge/OmniBridge.c
- Sources/OmniBridge/include/OmniBridge.h
- Sources/OmniCore/MachDockServer.swift
- Tests/OmniCoreTests/MachIPCTests.swift
- Tests/OmniCoreTests/MachIPCAdversarialTests.swift
- Tests/OmniCoreTests/MachIPCConcurrencyTests.swift

Tasks to execute:
1. Defect 1 (ASan Stack Buffer Overflow in 96501 BounceAppTile)
2. Defect 2 (OOL Memory Bounds Clamping in 96507 & 96508)
3. Defect 3 (Routine 96547 Bounds & Integer Wrap-Around)
4. Defect 4 (Desktop Resolver Concurrency Use-After-Free)
5. Dedicated Regression & Concurrency Tests
6. Build & Sanitize Verification
