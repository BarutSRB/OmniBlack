# Scope: Animation & Compositor Pipeline Refactor (teamwork_preview_orchestrator_14)

## Architecture Overview
OmniBlack provides a 120Hz hardware-accelerated compositor for macOS window tiling and ribbon layouts. The pipeline relies on:
1. `WindowVisualTransform.swift`: Computes affine transforms (`CGAffineTransform`) to display windows at target visual frames.
2. `LiveWindowManager.swift`: Manages physical window frames, layout calculation (Dwindle, Niri), animated transitions, and coordinates with `CompositorAnimationLoop`.
3. `CompositorAnimationLoop.swift`: Driven by `CVDisplayLink` running at 120Hz. Steps physics oscillators, applies visual transforms to WindowServer via `SLSTransaction`, and updates focus border window positions.
4. `HardwareBorderManager.swift` & `HardwareBorderWindow.swift`: Renders active window focus rims.
5. `RibbonSwipeCoordinator.swift` & `WorkspaceSwipeCoordinator.swift`: Ingests multi-touch trackpad gestures to pan ribbons and workspaces.

## Requirements Breakdown & Inventory
| # | Feature / Requirement | Scope | Description |
|---|------------------------|-------|-------------|
| 1 | R1: WindowVisualTransform Semantics | `WindowVisualTransform.swift`, `CompositorAnimationLoop.swift`, `LiveWindowManager.swift`, tests | Migrate from `.absolute` ($tx = -origin.x, ty = -origin.y$) to `.relativeToFrame` ($tx = \Delta x, ty = \Delta y$). Resting transform must be `CGAffineTransform.identity`. Realign all unit tests. |
| 2 | R2: Zero Snap-and-Reverse Layout Pipeline | `LiveWindowManager.swift`, `CompositorAnimationLoop.swift`, `WindowTransaction.swift` | Eliminate 4-stage snap-and-reverse pipeline. Keep physical bounds fixed during animation. Drive visual frame via `SLSTransactionSetWindowTransform`. Atomically commit physical bounds and restore `.identity` on spring settle. |
| 3 | R3: DisplayLink Concurrency & Deadlock Elimination | `LiveWindowManager.swift`, `CompositorAnimationLoop.swift` | Eliminate lock inversion deadlock between `LiveWindowManager.lock` and `CompositorAnimationLoop.lock`. Ensure 120Hz lockless or non-contending tick path. |
| 4 | R4: Focus Border Anchoring & Gesture Direction | `CompositorAnimationLoop.swift`, `HardwareBorderWindow.swift`, `RibbonSwipeCoordinator.swift`, `WorkspaceSwipeCoordinator.swift` | Anchor focus border around target window visual bounds without flying to (0,0). Align horizontal trackpad swipe deltas so ribbon/workspace tracks fingers 1:1 forward. |
| * | Sizing / Zero-AX issue (#3) | `OmniBridge_ClientResize.*`, `ClientResizePipeline.swift` | **EXPLICITLY UNTOUCHED** per user instructions. |

## Milestones
| # | Name | Scope | Dependencies | Status |
|---|------|-------|-------------|--------|
| M0 | Survey & Technical Reconnaissance | R1, R2, R3, R4 codebase audit | None | IN_PROGRESS |
| M1 | Core Implementation | R1, R2, R3, R4 refactoring | M0 | PLANNED |
| M2 | Review, Stress & Forensic Audit Gate | Rigorous testing & verification | M1 | PLANNED |
| M3 | Final Certification & Completion Report | Handover to Victory Auditor | M2 | PLANNED |
