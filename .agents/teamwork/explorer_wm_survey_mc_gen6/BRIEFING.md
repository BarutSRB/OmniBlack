# BRIEFING — 2026-09-27T18:35:10Z

## Mission
Investigate and reverse engineer Mission Control, Spaces, and Exposé subsystems across Dock.app, WindowManager.framework, and SkyLight.framework; extract exact gesture dynamics, spring physics, MIG routines, CGS/SLS APIs; audit docs/03_mission_control/SPECIFICATION.md and MissionControlCurve.swift.

## 🔒 My Identity
- Archetype: explorer
- Roles: investigator, reverse engineer, synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_mc_gen6
- Original parent: fb22fb65-2d16-482b-aeda-25c559016aa8
- Milestone: Mission Control & Expose Reverse Engineering Survey (gen6)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement production changes
- Write strictly within working directory /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_mc_gen6/
- Ground-truth binary verification with exact symbol names, arm64e disassembly/offsets, and empirical formulas
- Strictly adhere to OmniBlack API Selection Hierarchy (Restricted SPI > Private API > Public API) and External Compositor Boundary

## Current Parent
- Conversation ID: fb22fb65-2d16-482b-aeda-25c559016aa8
- Updated: 2026-09-27T18:35:10Z

## Investigation State
- **Explored paths**:
  - `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (`WVExpose`, `WATransaction`, `DisplaySpaces`, `SpaceSwitcher`, `DOCKGestures`, `DOCKGestureEvent`)
  - `/System/Library/PrivateFrameworks/WindowManager.framework` (`ExposeCoordinator`, `WindowManagerPreferencesController`, `SystemGesturePreferencesController`, `SpaceSwapSystemGesture`)
  - `/System/Library/PrivateFrameworks/SkyLight.framework` (`WSSystemGestureDefaults`, `WSSystemGestureTweakableDefaults`, `SLSTransaction*`, `SLSSpace*`)
  - `/System/Library/Frameworks/AppKit.framework` (`_NSScrollingRubberbandFilter`)
  - `docs/03_mission_control/` (`SPECIFICATION.md`, `MissionControlCurve.swift`)
  - `docs/02_mach_ipc/` (`dock_analysis.md`, `spaces_architecture.md`)
- **Key findings**:
  - Non-interactive animation duration: verified $0.25\text{ s}$ standard (`0x1e6a1000`) and $2.00\text{ s}$ slow-motion (`0x1e601000`) in `-[WVExpose animationDuration]` at `0x1001cb85c`.
  - Curve table: verified `function_values` at `0x10024ce70` with default Bézier `(0.25, 0.10, 0.25, 1.00)` and legacy harmonic oscillator `(1.0, 100.0, 10.0, 0.0)`.
  - Damped harmonic spring physics: verified $T_{\text{response}} = 0.25\text{ s}$, $\zeta = 1.00$ (critical), $k = 64\pi^2 \approx 631.655\text{ N/m}$, $c = 16\pi \approx 50.265\text{ N}\cdot\text{s/m}$, settling duration $0.400\text{ s}$.
  - Spaces Bar asymmetry: verified $T_{\text{sb}} = 0.125\text{ s}$ ($2\times$ faster exit), $k_{\text{sb}} = 256\pi^2 \approx 2526.619\text{ N/m}$, settling $0.200\text{ s}$.
  - Trackpad gating & progression: $D_{\text{travel}} = 300.0\text{ pt}$, primary gate hysteresis $= 10.0\text{ pt}$ ($500\text{ ms}$ timeout), secondary gate hysteresis $= 15.0\text{ pt}$ (corrected from previous 10.0 pt assumption).
  - Rubber-banding resistance: AppKit `_NSScrollingRubberbandFilter` ivar `_hyperbolicCoefficient` verified at offset `144` (`0.55`), $d = 0.30$.
  - Velocity handoff: proved mathematical $C^0$ and $C^1$ continuity ($\Delta v \equiv 0$).
  - `com.apple.dock.server` MIG: 52 routine slots, including 96517 (`RevealWindowForShowDesktop`), 96528-96531 (Spaces bindings), 96533 (Spaces count), 96538 (drag window), 97008 (geometry push).
  - Code audit: `MissionControlCurve.swift` verified to typecheck cleanly in Swift 6 mode with zero errors/warnings.
- **Unexplored areas**: None within the scope of Mission Control and Exposé reverse engineering.

## Key Decisions Made
- Executed on-system binary disassembly and dynamic symbol resolution across macOS 27.2 (Build 26B5091g).
- Authored exhaustive survey report in `survey_report.md` and complete 5-component `handoff.md`.

## Artifact Index
- `DISPATCH.md` — record of orchestrator instructions
- `BRIEFING.md` — persistent working memory
- `progress.md` — liveness heartbeat
- `survey_report.md` — comprehensive reverse engineering survey report
- `handoff.md` — 5-component self-contained handoff report
