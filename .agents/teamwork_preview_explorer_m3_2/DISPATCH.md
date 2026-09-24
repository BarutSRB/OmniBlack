## 2026-09-19T07:54:51Z

You are teamwork_preview_explorer_m3_2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z, requirement R3), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Inspect Sources/omniblackd/main.swift, Sources/OmniCore/LiveWindowManager.swift, Sources/OmniUI/HardwareBorderManager.swift, and Sources/OmniCore/MotionPolicy.swift.

OBJECTIVE:
Design the complete specification for Hot-Reloading Wiring in `main.swift` (Feature 21):
1. Configuration reload hooks:
   - SIGHUP signal handling and IPC `reload_config` trigger.
   - Dynamic update of:
     - `MotionPolicy.Settings` (updating `configEnabled` from `config.animations.enabled`).
     - Animation curve definitions passed into `LiveWindowManager` / `CompositorAnimationLoop`.
     - `HardwareBorderManager`: dynamic update of border `order` (above/below target), `fadeDuration`, `width`, `color`, and `followWindowRadius`.
     - `DwindleSettings.windowInset`: recalculate `BorderGeometry.clearance(width: config.border.width, scale: backingScale)` and apply to layout engine, triggering layout re-solve with zero visual snapping.
2. Thread safety and concurrency:
   - Ensuring hot-reload operates cleanly on `@MainActor` or background actors without data races or lock contention.
3. Edge cases:
   - Reloading while an animation is actively in flight.
   - Reloading invalid configs (graceful discard with warning log, keeping current state active).

SCOPE BOUNDARIES:
Read-only exploration and design. Do NOT modify source files. Write ONLY to your working directory.

OUTPUT REQUIREMENTS:
Write your full design specification to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/spec.md and provide a summary in handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.
