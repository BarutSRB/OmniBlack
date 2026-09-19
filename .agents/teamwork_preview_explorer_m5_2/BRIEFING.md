# BRIEFING — 2026-09-19T03:42:30Z

## Mission
Explore LiveWindowManager and DwindleLayoutEngine integration for Milestone M5 (Hardware Downscaling Transforms): investigate physical window size querying, applyPhysicalFrame, logical vs physical bounding boxes in DwindleTree, transform reset on untiling/destruction, HardwareBorderManager interaction, and Swift 6 strict concurrency.

## 🔒 My Identity
- Archetype: teamwork_preview_explorer
- Roles: Interactive Selection, Hit-Testing & Window Activation Specialist
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m5_2
- Original parent: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Milestone: Milestone 5 / Requirement R4
- New Role: LiveWindowManager & DwindleLayoutEngine Downscaling Transform Explorer
- New Parent: 6616cef2-7460-4c15-b7ab-c3558ea04b5d
- Current Milestone: Milestone M5 (Hardware Downscaling Transforms)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement directly in project source code
- Produce concrete recipes, design specifications, and architecture plans in our agent directory
- Ensure strict Swift 6 concurrency compliance (actors, Sendable, MainActor) and error handling
- Output must be self-contained in `interactive_selection_plan.md` and `handoff.md`
- Restricted API hierarchy: Restricted > Private > Public (avoid public where possible)
- Zero stubs, atomic SLSTransaction batching, strict Swift 6 concurrency

## Current Parent
- Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d
- Updated: 2026-09-19T03:38:05Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/LiveWindowManager.swift`
  - `Sources/OmniCore/DwindleLayoutEngine.swift`
  - `Sources/OmniCore/DwindleTree.swift`
  - `Sources/OmniCore/DwindleNode.swift`
  - `Sources/OmniCore/WindowTransaction.swift`
  - `Sources/OmniCore/CompositorAnimationLoop.swift`
  - `Sources/OmniUI/HardwareBorderManager.swift`
  - `Sources/OmniUI/HardwareBorderView.swift`
  - `Sources/OmniBridge/OmniBridge.c`, `OmniBridge.h`
  - `Sources/omniblackd/main.swift`
  - `Tests/OmniCoreTests/HotkeyAndDownscaleTests.swift`, `DwindleTests.swift`, `HardwareBorderManagerTests.swift`
- **Key findings**:
  - AppKit minimum sizes clamped via AX resize (`OmniBridge_SetWindowSize`) and authoritatively detected via WindowServer `SLSGetWindowBounds`.
  - `DwindleTree` maintains mathematically pure logical solved bounds (`node.rect`), completely decoupled from physical minimum size constraints.
  - `setTile(wid:targetBounds:physicalSize:)` applies affine hardware downscaling via `SLSTransactionSetWindowTransform`.
  - Floating/unmanaging windows currently misses resetting hardware scale transform to `CGAffineTransform.identity`, leaving floating windows downscaled.
  - `HardwareBorderManager` must strictly track logical target bounds (`targetBounds`), not unscaled physical backing bounds; `main.swift` should pass logical frames directly to avoid flickering with raw `SLSGetWindowBounds`.
  - Swift 6 strict concurrency verified across all targets (`swift build`, `swift test` with 388 tests, `swift build -c release`). `filterMatrix` mutation during config reload should be synchronized with lock.
- **Unexplored areas**: None. Full investigation completed.

## Key Decisions Made
- Authored comprehensive 5-component handoff report with exact line citations and concrete code proposals.

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m5_2/handoff.md` — 5-component self-contained handoff report
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m5_2/progress.md` — Liveness and task progress tracking
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m5_2/DISPATCH.md` — Dispatch logs
