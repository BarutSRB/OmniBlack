# BRIEFING — 2026-09-19T08:05:00Z

## Mission
Design the complete specification for Hot-Reloading Wiring in omniblackd (Feature 21), covering SIGHUP/IPC, dynamic updates of MotionPolicy, curves, HardwareBorderManager, DwindleSettings clearance, concurrency, and edge cases.

## 🔒 My Identity
- Archetype: explorer
- Roles: explorer, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2
- Original parent: 8653fecb-0ead-471b-a436-434589bc065e
- Milestone: M3 (Feature 21: Hot-Reloading Wiring)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement / modify project sources
- Adhere strictly to API Selection Hierarchy in AGENTS.md (Restricted > Private > Public)
- Comply with Swift 6 Strict Concurrency
- Write ONLY to working directory (/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/)

## Current Parent
- Conversation ID: 8653fecb-0ead-471b-a436-434589bc065e
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Sources/omniblackd/main.swift` (signal sources, config watcher, IPC callbacks, setup sequence)
  - `Sources/OmniCore/LiveWindowManager.swift` (motionPolicySettings, applyLayoutToDisplay, commitRestingGeometry)
  - `Sources/OmniUI/HardwareBorderManager.swift` (@MainActor isolation, rimWidth, cornerRadius, colors, orderMode, followSystemAXShowBorders)
  - `Sources/OmniUI/HardwareBorderWindow.swift` & `HardwareBorderView.swift` (reorder via SLSTransaction, fadeDuration, continuous rim styling)
  - `Sources/OmniCore/MotionPolicy.swift` (Settings struct, evaluation logic, reduceMotion preference)
  - `Sources/OmniCore/AnimationCurve.swift` (SpringConfiguration presets, CubicBezierSolver, AnimationCurve enum)
  - `Sources/OmniCore/PhysicsEngine.swift` (HyprlandPhysicsEngine, WindowPhysicsFrame, 5D oscillators, step loop)
  - `Sources/OmniCore/BorderGeometry.swift` (clearance formula ceil(w*s)/s, physical pixel rounding)
  - `Sources/OmniCore/DwindleLayoutEngine.swift` & `DwindleSettings.swift` (setWindowInset, solve leaf insetting)
  - `Sources/OmniCore/ConfigWatcher.swift` (vnode monitoring, inode re-arm, debouncing, Last-Known-Good preservation)
  - `Sources/OmniCore/IPCSocketServer.swift` (reload_config, set_border, get_state)
  - `Tests/OmniCoreTests/ConfigWatcherTests.swift` & `ConfigWatcherAdversarialStressTests.swift`
- **Key findings**:
  - SIGHUP signal source missing in main.swift; DispatchSourceSignal on .main with SIG_IGN is required.
  - All reload triggers (SIGHUP, IPC reload_config, hotkey Option+Shift+r, filesystem vnode) converge on configWatcher.onConfigReloaded.
  - Subsystem dynamic updates designed:
    - MotionPolicy.Settings: configEnabled synced from reloaded.animations.enabled; transition to disabled flushes via commitRestingGeometry.
    - Animation curves: resolved and passed to physics.updateConfiguration.
    - HardwareBorderManager: orderMode (.above/.below with atomic SLSTransaction reordering), fadeDuration, rimWidth, focused/unfocused color, followWindowRadius via OmniBridge_CopyWindowCornerRadii.
    - DwindleSettings.windowInset: computed via BorderGeometry.clearance(width:scale:) and applied to layout engine; triggers zero-snap animated layout re-solve via wm.syncWithSystem(animated: true).
  - Concurrency: Entire reload sequence isolated to @MainActor; zero lock contention on 120Hz display link thread.
  - Edge cases: In-flight animations preserve C1 velocity continuity; corrupt configs preserved via Last-Known-Good defenses.
- **Unexplored areas**: None. Specification is complete.

## Key Decisions Made
- Consolidated all dynamic updates under a single `Task { @MainActor in }` inside `configWatcher.onConfigReloaded`.
- Added atomic `updateConfiguration(_:)` method specification on `HyprlandPhysicsEngine` to ensure thread-safe curve updates with zero lock contention against `CompositorAnimationLoop.step`.
- Used `BorderGeometry.clearance(width:scale:)` to dynamically calculate `dwindleSettings.windowInset` to prevent border rim clipping and guarantee zero visual snapping during layout re-solve.

## Artifact Index
- DISPATCH.md — Dispatch log
- BRIEFING.md — Situational awareness
- progress.md — Heartbeat progress
- spec.md — Full hot-reloading wiring specification
- handoff.md — 5-component handoff report
