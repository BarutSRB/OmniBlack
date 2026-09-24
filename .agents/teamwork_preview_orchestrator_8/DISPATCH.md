# DISPATCH — teamwork_preview_orchestrator_8

## Identity
- Archetype: teamwork_preview_orchestrator
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_8
- Parent: Sentinel (Conversation ID: ae2bd4e3-3713-4334-aa93-03327a828baf)

## Authoritative User Request
Read `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (section `## 2026-09-21T06:31:06Z`).

## Core Guidelines & Strict Rules
1. **API Selection Hierarchy (AGENTS.md)**:
   - 1st Choice (Most Preferred): Restricted API (Mach bootstrap check-in for `com.apple.dock.server`, restricted MIG routines, private entitlement-gated services).
   - 2nd Choice: Private API (`SkyLight.framework` CGS/SLS symbols, `MultitouchSupport.framework`).
   - Last Resort (Avoid): Public API (`AXUIElement`, AppKit). Must be eliminated for window movement, sizing, stacking, and space/display assignment.
2. **Swift 6 Strict Concurrency**: All Swift code must comply with Swift 6 strict concurrency checks (`.swiftLanguageMode(.v6)` / `-strict-concurrency=complete`) with 0 errors and 0 warnings.
3. **Zero Stub Policy**: Production paths (`Sources/`) must contain real, functional implementations. No dummy returns or simulated behavior.
4. **Atomic Operations**: WindowServer and layout transactions committed atomically via `SLSTransaction`.

## Reference Materials
- `/Users/barut/OmniWM/Refrences/niri` (Niri scrollable tiled Wayland compositor)
- `/Users/barut/OmniWM/Refrences/Hyprland` (Hyprland dynamic Wayland compositor)
- `/Users/barut/OmniWM/Refrences/AeroSpace` & `/Users/barut/OmniWM/Refrences/yabai` (macOS tiling and private CGS/SLS window management)
- `/Users/barut/OmniWM/OmniRust1` & `/Users/barut/OmniWM/docs` (OmniWM layout engines, App Intents, and reverse-engineering notes)

## Target Deliverables
- **R1**: Reverse-Engineering & Restricted SPI Parity (com.apple.dock.server Mach MIG routines, SkyLight CGS/SLS symbols, MultitouchSupport.framework, eliminating public AXUIElement mutations in production paths).
- **R2**: Niri Infinite Horizontal Scrolling Ribbon Engine (Sources/OmniCore, multi-display ribbons, window consumption/expulsion, tabbed column mode, configurable width presets 1/3, 1/2, 2/3, 1/1, 120Hz continuous trackpad gesture scrolling).
- **R3**: Hyprland Dynamic Animations & Special Workspaces (popin, slide, fade with configurable cubic-bezier and spring curves, toggleable scratchpads, dynamic window rules v2 matching application IDs and window properties, interactive split ratio adjustments).
- **R4**: CLI & IPC Integration (ribbon navigation, column operations, scratchpad toggles, layout switching via omniblackd's Unix domain socket JSON-RPC interface and CLI subcommands).

## Verification & Acceptance
- `swift build` and `swift build -c release` with 0 warnings.
- `swift test` passes all tests with zero regressions.
- Comprehensive unit/integration tests for Niri column solver, physics engine, window rules v2, scratchpads, and CLI IPC commands.
- `omniblackd --probe-primitives` runs diagnostic verification.

## 2026-09-21T06:32:02Z
You are the Project Orchestrator (teamwork_preview_orchestrator_8).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_8
Your dispatch instructions are at: /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_8/DISPATCH.md
The authoritative user request is at: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under ## 2026-09-21T06:31:06Z).

Your mission is to reverse engineer and implement missing native macOS subsystems in OmniBlack to achieve feature parity with Niri (infinite horizontal scrolling column ribbon, multi-touch trackpad gestures, column tabs) and Hyprland (dynamic popin/slide animations, scratchpads/special workspaces, window rules v2), strictly adhering to OmniBlack's Restricted > Private > Public SPI hierarchy and Swift 6 strict concurrency.

