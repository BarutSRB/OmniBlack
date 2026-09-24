# BRIEFING — 2026-09-21T07:01:00Z

## Mission
Implement Milestone M1 (Restricted & Private SPI Parity): Zero AX mutations, pure WindowServer transactions, private CPS/SLS process fronting, and dedicated parity tests.

## 🔒 My Identity
- Archetype: teamwork_preview_worker
- Roles: implementer, qa, specialist
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_gen8
- Original parent: 578a6287-beca-423b-9d20-9f08bc6c74e5
- Milestone: M1 (Restricted & Private SPI Parity)

## 🔒 Key Constraints
- Strict adherence to AGENTS.md API Selection Hierarchy (Restricted > Private > Public).
- Swift 6 strict concurrency (.swiftLanguageMode(.v6), -strict-concurrency=complete) with 0 warnings, 0 errors.
- Zero Stub Policy: Production paths must contain real, functional implementations.
- No dummy/facade implementations or hardcoded test returns.
- 100% test pass across all existing and new test suites.

## Current Parent
- Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5
- Updated: 2026-09-21T07:01:00Z

## Task Summary
- **What to build**: OmniBridge dynamic bindings and spy counters, LiveWindowManager zero-AX refactoring, HardwareBorderWindow pure WindowServer ordering, WindowTransaction SPI integration, and RestrictedSPIParityTests deployment.
- **Success criteria**: Clean compilation (debug & release, 0 warnings), 100% test pass in swift test.
- **Interface contracts**: PROJECT.md § Interface Contracts
- **Code layout**: PROJECT.md § Code Layout

## Key Decisions Made
- Implemented C atomic spy counter `s_ax_mutation_count` in `OmniBridge.c` to intercept and count legacy AX calls.
- Replaced `applyAXGeometry` in `LiveWindowManager` with pure WindowServer `applyPhysicalFrame` and atomic transactions.
- Converted `HardwareBorderWindow.orderFrontHardware` and `orderOutHardware` to pure `WindowServerConnection.current.withTransaction` via `txn.orderWindow`.
- Replaced AppKit `app.activate()` with private `OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` and `OmniBridge_SetSpaceFrontPSN`.
- Replaced AX subrole inspection with SLS window layer classification and tag querying.

## Artifact Index
- Sources/OmniBridge/include/OmniBridge.h — C headers with dynamic SPI signatures and spy counters
- Sources/OmniBridge/OmniBridge.c — Dynamic symbol loader and SPI wrappers
- Sources/OmniCore/LiveWindowManager.swift — Zero-AX layout, classification, and process fronting
- Sources/OmniCore/WindowTransaction.swift — Low-level WindowServer transaction primitives
- Sources/OmniUI/HardwareBorderWindow.swift — WindowServer hardware ordering without AppKit
- Tests/OmniCoreTests/RestrictedSPIParityTests.swift — 19 comprehensive verification tests

## Change Tracker
- **Files modified**:
  - `Sources/OmniBridge/include/OmniBridge.h`: added SPI wrappers & spy declarations
  - `Sources/OmniBridge/OmniBridge.c`: implemented dynamic symbols and atomic counters
  - `Sources/OmniCore/LiveWindowManager.swift`: zero-AX layout, classification, activation
  - `Sources/OmniCore/WindowTransaction.swift`: transaction SPI integration & error handling
  - `Sources/OmniUI/HardwareBorderWindow.swift`: pure WindowServer ordering
  - `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`: full parity test suite deployed
- **Build status**: `swift build` (0 warnings), `swift build -c release` (0 warnings)
- **Pending issues**: none

## Quality Status
- **Build/test result**: debug pass, release pass, RestrictedSPIParityTests 19/19 pass (full suite running)
- **Lint status**: clean
- **Tests added/modified**: 19 new tests in `RestrictedSPIParityTests.swift` covering Features 1-5 and Swift 6 constraints
