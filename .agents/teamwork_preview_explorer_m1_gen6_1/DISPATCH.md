## 2026-09-19T06:49:01Z
You are teamwork_preview_explorer_m1_gen6_1.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_1
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Also refer to the Phase 0 survey report at:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_1/survey_report.md

OBJECTIVE:
Design the implementation for:
1. Sources/OmniCore/BorderGeometry.swift:
   - clearance(width:scale:) = ceil(w * s) / s.
   - resolve(windowFrame:rimWidth:scale:) returning surfaceFrame, rimLayerFrame, backingScale.
   - CGRect.roundedToPhysicalPixels(scale:).
2. Sources/OmniUI/HardwareBorderView.swift:
   - Dedicated rimLayer sublayer with cornerCurve = .continuous.
   - Positioning rimLayer inside the expanded surfaceFrame without clipping.
3. Sources/OmniUI/HardwareBorderWindow.swift:
   - Subclass NSPanel (non-activating, floating).
   - Store both windowFrame and surfaceFrame; position window with frame = surfaceFrame.
   - Remove NSAnimationContext glide.
   - Implement reorder(mode:targetWindowID:) using SLSTransactionOrderWindow to place border below or above target at target's window level.

SCOPE BOUNDARIES:
Read-only exploration and design. Do NOT modify source files. Write ONLY to your working directory.

OUTPUT REQUIREMENTS:
Write your full specification to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_1/spec.md and summary to handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.
