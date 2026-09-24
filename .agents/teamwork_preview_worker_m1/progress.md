# Progress — Milestone M1

Last visited: 2026-09-19T07:05:00Z

- [x] Initialized workspace (DISPATCH.md, BRIEFING.md, progress.md)
- [x] Review explorer specifications & relevant files
- [x] Implement BorderGeometry.swift (outset math, physical pixel snapping, clearance, ResolvedBorderGeometry)
- [x] Update OmniBridge.h and OmniBridge.c with OmniBridge_CopyWindowCornerRadii, connection variant, and notification SPIs
- [x] Refactor HardwareBorderView.swift (rimLayer, unclipped root, continuous curve, CABasicAnimation) & HardwareBorderWindow.swift (NSPanel, synchronous layout, atomic reorder, movement group)
- [x] Refactor HardwareBorderManager.swift (dynamic backing scale, eliminate CGWindowList polling, LiveWindowManager binding, fullscreen suppression)
- [x] Inset leaf rects in DwindleSettings.swift, DwindleTree.swift, DwindleLayoutEngine.swift (windowInset)
- [x] Implement WindowServerEventObserver.swift (806/807/808/1508, coalescing mailbox, 8ms timer)
- [x] Create BorderGeometryTests.swift & WindowServerEventObserverTests.swift
- [x] Update Phase4Tests.swift & SingleBorderConcurrencyAndLeakStressTests.swift
- [x] Build & Test verification (0 warnings, release build passed, full test suite passed: 525 tests in 45 suites)
- [x] Write handoff.md & send message to parent
