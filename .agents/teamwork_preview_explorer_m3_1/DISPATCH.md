## 2026-09-19T07:54:51Z

You are teamwork_preview_explorer_m3_1.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z, requirement R3), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Inspect Sources/OmniCore/OmniConfig.swift and Tests/OmniCoreTests/OmniConfigTests.swift.

OBJECTIVE:
Design the complete specification for extending `OmniConfig.swift` (Feature 20) and its tests (Feature 23):
1. `AnimationConfig`:
   - `enabled: Bool` (default true)
   - Named bezier curves: `beziers: [String: CubicBezierConfig]` (supports custom TOML tables `[animations.beziers]`)
   - Named spring curves: `springs: [String: SpringConfiguration]` (supports custom TOML tables `[animations.springs]`)
   - Event curve assignments: `window_open: String`, `window_close: String`, `window_move: String`, `workspaces: String`, `overview: String`
   - Helper methods to resolve a curve name to `AnimationCurve` (spring or bezier).
2. `BorderConfig` updates:
   - `order: BorderOrder` (`.belowWindow` default, `.aboveWindow`)
   - `follow_window_radius: Bool` (default true)
   - `fade_duration: Double` (default 0.15s)
3. TOML parsing and serialization:
   - Ensure backward compatibility with existing TOML configs that lack `[animations]`.
   - Error handling: fallback to defaults on invalid syntax without crashing.
4. Comprehensive test specifications for `Tests/OmniCoreTests/OmniConfigTests.swift`.
5. Swift 6 strict concurrency compliance (`Sendable`, immutable value types).

SCOPE BOUNDARIES:
Read-only exploration and design. Do NOT modify source files. Write ONLY to your working directory.

OUTPUT REQUIREMENTS:
Write your full design specification to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1/spec.md and provide a summary in handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.
