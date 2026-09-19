# DISPATCH — 2026-09-18T11:25:00Z

## Target
`teamwork_preview_reviewer_m1_r2_1`

## Objective
Verify the memory safety and bounds fixes in `Sources/OmniBridge/OmniBridge.c`, `Sources/OmniBridge/include/OmniBridge.h`, `Sources/OmniCore/MachDockServer.swift`, and the test suites.
Check specifically:
1. Defect 1: PSN vs string payload discrimination in routine 96501, clamping to `request->msgh_size - 0x28`.
2. Defect 2: OOL bounds clamping in 96507 (`titleCnt` vs `title_desc.size`) and 96508 (`widsCnt` vs `wids_desc.size / sizeof(uint32_t)`).
3. Defect 3: Routine 96547 bounds check (`msgh_size >= 0x2C`) and safe subtraction `(msgh_size - 0x2C) >= ulen`.
4. Defect 4: Caller-owned memory contract for desktop resolver (`strdup` and `free` lifecycle).
5. Build and test execution:
   - `swift build` (0 warnings under Swift 6)
   - `swift build -c release` (0 warnings)
   - `swift test` (100% pass)
   - `swift test --sanitize=address` (100% pass, 0 ASan errors)
Deliver verdict (APPROVE / REQUEST_CHANGES) in `handoff.md`.
