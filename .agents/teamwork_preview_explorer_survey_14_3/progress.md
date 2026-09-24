# Progress — R4 Focus Border Window Anchoring & Natural Gesture Motion

Last visited: 2026-09-23T07:48:25Z

- [x] Initialized DISPATCH.md, BRIEFING.md, and progress.md
- [x] Read ORIGINAL_REQUEST.md and SCOPE.md
- [x] Inspect Focus Border Window Anchoring:
  - [x] CompositorAnimationLoop.swift
  - [x] HardwareBorderManager.swift (located in Sources/OmniUI/)
  - [x] HardwareBorderWindow.swift (located in Sources/OmniUI/)
  - [x] Identify why active focus border window flies away to (0, 0): `.absolute` semantics tx = -origin.x cancels physical origin in WindowServer; Cocoa vs CoreGraphics coordinate system mismatch
  - [x] Trace visual frame calculation during CompositorAnimationLoop.step: BorderGeometry.resolve on targetVisualRect with outward clearance
  - [x] Determine coordinate system and transform needed for continuous anchoring: CoreGraphics screen space, .relativeToFrame transform
- [x] Inspect Natural Gesture Motion:
  - [x] RibbonSwipeCoordinator.swift
  - [x] WorkspaceSwipeCoordinator.swift
  - [x] LiveEventCoordinator.swift & HardwareTouchListener.swift & MultiTouchGestureEngine.swift
  - [x] Trace multi-touch trackpad horizontal swipe deltas: MTTouch normalized [0, 1] -> HardwareTouchListener scale -> MultiTouchGestureEngine -> Coordinators -> CompositorAnimationLoop
  - [x] Identify why deltas were inverted or moving opposite to finger motion: .absolute semantics inverted on-screen translation to -offset; missing onSettled callback in WorkspaceSwipeCoordinator
  - [x] Determine 1:1 natural sync solution: .relativeToFrame semantics provides exact +offset 1:1 tracking; hook WorkspaceSwipeCoordinator.onSettled
- [x] Synthesize findings and write report.md
- [x] Write 5-component handoff.md
- [x] Notify parent agent
