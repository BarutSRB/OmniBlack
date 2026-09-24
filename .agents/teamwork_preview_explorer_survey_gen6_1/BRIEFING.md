# BRIEFING — 2026-09-19T06:33:00Z

## Mission
Survey OmniBlack codebase for R0 (diagnostic probes & transform semantics) and R1 (border geometry, hosting, ordering, tracking, tile insets, corner radii, window server event observer).

## 🔒 My Identity
- Archetype: explorer
- Roles: investigation, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_1
- Original parent: 8653fecb-0ead-471b-a436-434589bc065e
- Milestone: R0 & R1 Exploration and Blueprint

## 🔒 Key Constraints
- Read-only investigation — do NOT implement or modify source code files
- Adhere strictly to AGENTS.md API selection hierarchy (Restricted > Private > Public)
- Adhere strictly to Swift 6 strict concurrency
- Write only within working directory /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_1

## Current Parent
- Conversation ID: 8653fecb-0ead-471b-a436-434589bc065e
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Sources/OmniBridge/OmniBridge.h`, `OmniBridge.c`, `OmniWMLayerCorners.[hm]`
  - `Sources/OmniUI/HardwareBorderWindow.swift`, `HardwareBorderView.swift`, `HardwareBorderManager.swift`
  - `Sources/OmniCore/DwindleTree.swift`, `DwindleLayoutEngine.swift`, `WindowTransaction.swift`, `WindowServerAuthenticator.swift`, `OmniConfig.swift`
  - `Sources/omniblackd/main.swift`
  - `Tests/OmniCoreTests/Phase4Tests.swift`, `SingleBorderConcurrencyAndLeakStressTests.swift`, `HardwareDownscaleAdversarialTests.swift`
  - SkyLight framework dynamic inspection via ctypes and lldb (`SLSWindowQuery*`, `SLSWindowIteratorGetResolvedCornerRadii`, `CGSRegisterConnectionNotifyProc`, `SLSRequestNotificationsForWindows`)
- **Key findings**:
  - `SLSWindowIteratorGetResolvedCornerRadii` is verified in SkyLight: returns a `CFArrayRef` with 4 `CFNumberRef` values for `[topLeft, topRight, bottomRight, bottomLeft]` when passed a window iterator obtained from `SLSWindowQueryCreate(NULL)` -> `SLSWindowQueryRun` -> `SLSWindowQueryResultCopyWindows`.
  - SLS Notifications 806 (moved), 807 (resized), 808 (ordered), 1508 (focus/space) register successfully with `CGSRegisterConnectionNotifyProc(cid, cb, code, NULL)` and require `SLSRequestNotificationsForWindows(cid, windowList, count)`.
  - `HardwareBorderView` clips on straight edges because `CALayer.rim*` renders outside the layer frame, while `NSWindow` was sized equal to `targetFrame`. Expansion by `clearance(w, s) = ceil(w*s)/s` onto `surfaceFrame` solves clipping.
  - `HardwareBorderWindow` must be an `NSPanel` storing `windowFrame` and `surfaceFrame`, with AppKit `NSAnimationContext` glide removed.
  - `DwindleSettings` needs `windowInset: CGFloat` integrated into leaf node rect insets in `solveIterative`, preserving full un-inset rect for fullscreen windows.
  - `WindowVisualTransform` needs `.absolute` semantics where resting windows have transform `Translation(-origin.x, -origin.y)` rather than `.identity`.
- **Unexplored areas**: None for survey scope.

## Key Decisions Made
- Fully designed `BorderGeometry.swift` formulas and physical pixel rounding extensions.
- Designed `OmniBridge_CopyWindowCornerRadii` and SLS notification C bridge functions.
- Designed `WindowServerEventObserver` with actor-isolated mailbox coalescing.
- Designed `WindowVisualTransform` and `--probe-primitives` test panel workflow.

## Artifact Index
- DISPATCH.md — Incoming dispatch record
- BRIEFING.md — Working memory and identity
- progress.md — Heartbeat and progress tracker
- survey_report.md — Full investigation findings and implementation blueprint
- handoff.md — 5-component handoff report
