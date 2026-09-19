# BRIEFING — 2026-09-19T02:08:50Z

## Mission
Investigate HardwareBorderManager.swift and HardwareBorderWindow.swift, singleBorderOnly enforcement, single border window lifecycle, and ordering out when focus is lost.

## 🔒 My Identity
- Archetype: explorer
- Roles: Codebase Explorer (HardwareBorderManager Single Border Enforcement)
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_1
- Original parent: 6616cef2-7460-4c15-b7ab-c3558ea04b5d
- Milestone: M2 (Strict Single-Border Enforcement)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement / modify source code
- Files for content delivery, Messages for coordination
- Strict single border window lifecycle investigation (zero background surfaces)

## Current Parent
- Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Sources/OmniUI/HardwareBorderManager.swift`
  - `Sources/OmniUI/HardwareBorderView.swift` (contains `HardwareBorderWindow` declaration)
  - `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c` (movement groups, window bounds)
  - `Sources/OmniBridge/OmniWMLayerCorners.m` (`omniwm_layer_border_available`, private CALayer rim SPI)
  - `Sources/omniblackd/main.swift` (CLI config, focus hook, overview controller, IPC & config reload)
  - `Sources/OmniCore/LiveWindowManager.swift` and `Sources/OmniCore/DwindleTree.swift` (focus management)
  - `Sources/OmniCore/OmniConfig.swift` (`BorderConfig`)
  - `Tests/OmniCoreTests/Phase4Tests.swift` (Phase 4 border tests)
  - Git history of `HardwareBorderManager.swift` (commits `00751d8`, `018b78f`, and uncommitted working tree changes)
- **Key findings**:
  1. `HardwareBorderWindow` is implemented in `Sources/OmniUI/HardwareBorderView.swift` (lines 149–271); no separate `HardwareBorderWindow.swift` file exists.
  2. `singleBorderOnly` is an immutable constant `public let singleBorderOnly: Bool = true`. The legacy dictionary `managedBorders` has already been excised from `HardwareBorderManager.swift`.
  3. Allocation is strictly singleton/lazy: exactly one `HardwareBorderWindow` is instantiated in `activeBorderWindow` upon first focus and continuously reused across window focus switches via `attach(to:frame:focusState:animated:)`.
  4. Movement groups: WindowServer movement group links are atomically maintained using private SkyLight SPIs `CGSAddWindowToWindowMovementGroup` and `CGSRemoveWindowFromWindowMovementGroup`.
  5. Ordering out on focus loss: `detach()` calls `self.orderOut(nil)`, removing the window from WindowServer screen composition.
  6. Key edge cases / gaps found:
     - `refreshFocusedWindowFrame()` does not order out when `OmniBridge_GetWindowBounds` fails.
     - `focusWindow(id: 0, ...)` does not treat `id == 0` as focus loss / unfocus.
     - `handleAppActivated(targetPID:)` returns early without unfocusing when `pid <= 0`.
     - In `omniblackd/main.swift`, `wm.onFocusChanged` does not call `focusWindow` or `unfocusActiveWindow` for the newly focused window `wid`.
     - Direct property mutation of `rimWidth`, `cornerRadius`, `focusedColor`, `unfocusedColor` lacks `didSet` observers to update `activeBorderWindow?.borderView`.
- **Unexplored areas**: None within scope of Milestone M2.

## Key Decisions Made
- Comprehensive 5-point report structured with concrete code citations, logic chain, caveats, conclusion, and verification method.

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_1/DISPATCH.md` — Dispatch instructions
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_1/BRIEFING.md` — Working memory & status
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_1/progress.md` — Heartbeat & liveness
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen4_1/handoff.md` — Structured Handoff Report for M2
