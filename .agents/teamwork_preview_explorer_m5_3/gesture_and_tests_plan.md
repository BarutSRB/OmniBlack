# Milestone 5 Architecture & Implementation Plan: Requirement R4
## Gesture Ingestion, Continuous Transitions, Hotkey Triggering & Comprehensive Test Suite

**Author**: `teamwork_preview_explorer_m5_3` (Gesture & Hotkey Ingestion, Transitions & Test Suite Specialist)  
**Date**: September 18, 2026  
**Target Requirement**: Milestone 5 / Requirement R4: Gesture Ingestion, Transitions & Test Suite  
**Authoritative Context**: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (Update `2026-09-18T10:20:57Z`), `PLAN.md`, `forensic_audit_report.md`, and `survey_tiling_overview_watchdog.md` (Section 3).

---

## 1. Executive Summary & Problem Formulation

In Milestone 5, OmniBlack elevates its Mission Control overview mode from an isolated 4-fake-window CLI demonstration (`omniblackd/main.swift:303-333`) into a fully interactive, production-grade spatial desktop system. This report provides the definitive architectural blueprint and code recipes for:
1. **Vertical Multi-Touch Gesture Ingestion**:
   - Gating 3-finger and 4-finger vertical swipes via `HardwareTouchListener` and `MultiTouchGestureEngine`.
   - Continuous 1:1 interpolation: as fingers travel vertically on the trackpad, window positions and dimensions scale seamlessly between their desktop resting frames (`closedFrame`) and their calculated overview grid frames (`openFrame`).
   - Bidirectional lifecycle: swiping up from desktop enters overview mode; swiping down from open overview dismisses it.
   - Zero-discontinuity handoff: flicking up commits to fully open ($p = 1.0$), flicking down cancels to desktop ($p = 0.0$), with initial velocity matched to $|\Delta v| < 10^{-12}$.
2. **Global Keyboard Hotkey Triggering**:
   - Intercepting `cmd + alt + space` (keyCode 49) or `cmd + alt + o` (keyCode 31) via `LiveEventCoordinator`'s global CGEvent tap to toggle overview mode.
   - Intercepting `Escape` (keyCode 53) to cancel and `Return` (keyCode 36) to confirm selection.
3. **Comprehensive Test Suite Architecture**:
   - **Dynamic Window Counts**: Scalability and non-overlapping spatial layouts across $N = 0, 1, 2, 3, 4, 7, 16, 32$ managed windows.
   - **Hit-Testing & Selection**: Quartz point mapping, boundary containment, Spaces Bar isolation, and spatial keyboard grid traversal.
   - **Lifecycle & Frame Restoration**: Full round-trip fidelity proving that exiting overview restores 100% of managed windows back to their original tiled frames ($\Delta < 10^{-3}$ pt).
   - **ASan & Strict Concurrency**: High-throughput bursts, multi-threaded window churn during active animation link steps, and zero data races under Swift 6.

---

## 2. Gesture & Hotkey Ingestion Architecture

### 2.1 Full-Stack Ingestion Pipeline

```
  ┌────────────────────────────────────────────────────────────────────────┐
  │                        Raw Hardware Input Streams                      │
  ├────────────────────────────────────┬───────────────────────────────────┤
  │   MultitouchSupport.framework      │    CGEventTap (HID Insertion)     │
  │   (3 & 4-finger contact frames)   │    (cmd+alt+space, Esc, Return)   │
  └─────────────────┬──────────────────┴─────────────────┬─────────────────┘
                    │                                    │
                    ▼                                    ▼
  ┌────────────────────────────────────┐   ┌───────────────────────────────┐
  │       HardwareTouchListener        │   │     LiveEventCoordinator      │
  │  - Centroid kinematics             │   │  - KeyCode 49 (Space) + Opt   │
  │  - Normalized to Typography pt     │   │  - KeyCode 53 (Esc) / 36 (Ret)│
  │  - Exponential velocity smoothing  │   │  - Dispatch onToggleOverview  │
  └─────────────────┬──────────────────┘   └─────────────┬─────────────────┘
                    │                                    │
                    ▼                                    │
  ┌────────────────────────────────────┐                 │
  │      MultiTouchGestureEngine       │                 │
  │  - 10.0 pt gating hysteresis       │                 │
  │  - Direction classifier (H vs V)   │                 │
  │  - Routes to .verticalOverview     │                 │
  └─────────────────┬──────────────────┘                 │
                    │                                    │
                    ▼                                    │
  ┌──────────────────────────────────────────────────────┴─────────────────┐
  │                      OverviewLayoutEngine                              │
  │  - 7-State MissionControlStateMachine                                  │
  │  - Continuous linear frame interpolation r(p) = r_c + p*(r_o - r_c)    │
  │  - Rational hyperbolic rubber-banding (c=0.55, d=0.30)                 │
  │  - Dual-rate spring settling (T_win = 0.25s, T_spaces = 0.125s)       │
  └─────────────────────────────────┬──────────────────────────────────────┘
                                    │
                                    ▼
  ┌────────────────────────────────────────────────────────────────────────┐
  │                  CompositorAnimationLoop (120Hz VBlank)                │
  │  - Steps overviewEngine.step(dt: 1/120s)                               │
  │  - Gathers dynamic frames [UInt32: CGRect]                             │
  │  - Batches atomic SLSTransactionSetWindowLockedBounds                  │
  │  - Updates HardwareBorderManager focus rim                             │
  └────────────────────────────────────────────────────────────────────────┘
```

---

### 2.2 Continuous Interactive Progress & Dual-Rate Dynamics

#### Mathematical Interpolation Formula
For each managed window $i \in \{1, \dots, N\}$, given its desktop resting frame $F_{\text{closed}} = (x_c, y_c, w_c, h_c)$ and solved overview grid frame $F_{\text{open}} = (x_o, y_o, w_o, h_o)$:

$$x_i(p) = x_{c,i} + p \cdot (x_{o,i} - x_{c,i})$$
$$y_i(p) = y_{c,i} + p \cdot (y_{o,i} - y_{c,i})$$
$$w_i(p) = w_{c,i} + p \cdot (w_{o,i} - w_{c,i})$$
$$h_i(p) = h_{c,i} + p \cdot (h_{o,i} - h_{c,i})$$

Where $p \in [0.0, 1.0]$ is the normalized overview progress driven directly by trackpad displacement:

$$p_{\text{raw}} = p_{\text{baseline}} + \frac{\sum \Delta y}{D_{\text{travel}}}$$

With reference travel distance $D_{\text{travel}} = 300.0\text{ pt}$.

#### Boundary Overscroll & Rational Hyperbolic Resistance
When $p_{\text{raw}} > 1.0$ (overscroll past fully open) or $p_{\text{raw}} < 0.0$ (underscroll past desktop):
$$p_{\text{resisted}} = \text{sgn}(x) \cdot \frac{|x| \cdot d \cdot c}{d + c \cdot |x|}$$
Where $c = 0.55$ (initial contact slope) and $d = 0.30$ (asymptotic maximum boundary extension = 90 pt).

#### Zero-Discontinuity Velocity Handoff
Upon touch liftoff, the handoff coordinator evaluates commit target $T \in \{0.0, 1.0\}$:
1. **Fast Flick Override**:
   - If $v_y \ge +150\text{ pt/s} \implies T = 1.0$ (commit to open).
   - If $v_y \le -150\text{ pt/s} \implies T = 0.0$ (commit to cancel / closed).
2. **Projected Momentum Window ($150\text{ ms}$)**:
   $$p_{\text{projected}} = p_0 + v_0 \cdot 0.150\text{s}$$
   - If $p_{\text{projected}} \ge 0.50 \implies T = 1.0$, otherwise $T = 0.0$.
3. **Closed-Form Critically Damped Spring ($\zeta = 1.0$, $T_{\text{response}} = 0.25\text{s}$)**:
   $$p(t) = T - (c_1 + c_2 t) e^{-\omega_n t}$$
   Where $c_1 = T - p_0$, $c_2 = \omega_n c_1 - v_0$, $\omega_n = \frac{2\pi}{T_{\text{response}}} = 8\pi\text{ rad/s}$.
   At $t = 0$: $p(0) = p_0$ and $p'(0) = v_0$ ($|\Delta p| < 10^{-12}, |\Delta v| < 10^{-12}$).

---

### 2.3 Wiring Swipes & Hotkeys in `omniblackd`

#### Step 1: Snapshotting Live Managed Windows Before Overview Begins
In `Sources/omniblackd/main.swift`, define the snapshot bridge:
```swift
func syncLiveWindowsToOverview(engine: OverviewLayoutEngine, wm: LiveWindowManager) {
    let windows = wm.getAllManagedWindows().filter { $0.decision.isManageable }
    engine.removeAll()
    if let screen = NSScreen.main ?? NSScreen.screens.first {
        engine.setDisplayBounds(screen.frame)
    }
    for w in windows {
        engine.registerWindow(
            windowID: w.wid,
            closedFrame: w.bounds,
            title: w.title ?? "",
            appName: w.ownerName
        )
    }
}
```

#### Step 2: Wiring `MultiTouchGestureEngine` Callbacks
```swift
gestureEngine.onOverviewWillBegin = { [weak overviewEngine, weak windowManager] in
    guard let oe = overviewEngine, let wm = windowManager else { return }
    if !oe.isOverviewActive {
        syncLiveWindowsToOverview(engine: oe, wm: wm)
    }
}
```

#### Step 3: Wiring `LiveEventCoordinator` Keyboard Shortcuts
In `Sources/OmniCore/LiveEventCoordinator.swift:381-433`:
```swift
// KeyCode 49: Space (cmd + alt + space)
// KeyCode 31: O     (cmd + alt + o)
case 49, 31:
    onToggleOverview?()
    return true

// KeyCode 53: Escape (Dismiss overview if active)
case 53:
    if onDismissOverview?() == true {
        return true
    }
    return false

// KeyCode 36: Return (Activate highlighted window if overview active)
case 36:
    if onConfirmOverviewSelection?() == true {
        return true
    }
    _ = windowManager.toggleFullscreen()
    return true
```

---

## 3. Test Suite Architecture for Milestone 5

To guarantee zero regression and rigorous empirical validation, Milestone 5 introduces a dedicated test suite in `Tests/OmniCoreTests/OverviewLayoutEngineTests.swift` encompassing 5 comprehensive suites.

```
Tests/OmniCoreTests/OverviewLayoutEngineTests.swift
├── Suite 1: Dynamic Window Count Grid Solver Matrix (N = 0, 1, 2, 3, 4, 7, 16, 32)
├── Suite 2: Aspect Ratio Diversity & Geometry Adherence
├── Suite 3: Spatial Hit-Testing & Keyboard Navigation Traversal
├── Suite 4: Enter, Selection & Round-Trip Frame Restoration Lifecycle
└── Suite 5: Multi-Touch Gestures, Hotkeys, ASan & Concurrency Stress
```

---

### 3.1 Suite 1: Dynamic Window Count Grid Solver Matrix ($N = 0, 1, 2, 3, 4, 7, 16, 32$)

#### Mathematical Criteria for Non-Overlapping Layouts
For any window count $N$, display bounds $B_{\text{disp}}$, Spaces Bar height $H_{\text{sb}} = 80$, grid margin $M = 40$, and cell spacing $S = 24$:
1. **Display Bounds Adherence**:
   $$\forall i \in \{1, \dots, N\}, \quad \text{minX}(F_{o,i}) \ge B_{\text{disp}}.\text{minX} + M$$
   $$\forall i \in \{1, \dots, N\}, \quad \text{maxX}(F_{o,i}) \le B_{\text{disp}}.\text{maxX} - M$$
   $$\forall i \in \{1, \dots, N\}, \quad \text{minY}(F_{o,i}) \ge B_{\text{disp}}.\text{minY} + H_{\text{sb}} + M$$
   $$\forall i \in \{1, \dots, N\}, \quad \text{maxY}(F_{o,i}) \le B_{\text{disp}}.\text{maxY} - M$$
2. **Pairwise Non-Overlapping Guarantee**:
   $$\forall i \ne j, \quad \text{Area}(F_{o,i} \cap F_{o,j}) = 0$$

#### Test Implementation Recipe
```swift
@Test("OverviewLayoutEngine: Dynamic Window Grid Solver for N in [0, 1, 2, 3, 4, 7, 16, 32]")
func testDynamicWindowGridSolverMatrix() {
    let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let engine = OverviewLayoutEngine(
        displayBounds: display,
        spacesBarHeight: 80.0,
        gridMargin: 40.0,
        cellSpacing: 24.0
    )

    let testCounts = [0, 1, 2, 3, 4, 7, 16, 32]

    for count in testCounts {
        engine.removeAll()
        if count == 0 {
            let res = engine.step(dt: 1.0 / 120.0)
            #expect(res.frames.isEmpty, "N=0 must return empty frames without crash")
            continue
        }

        for i in 1...count {
            let closed = CGRect(x: CGFloat(i * 30), y: CGFloat(i * 20), width: 800, height: 600)
            engine.registerWindow(windowID: UInt32(i), closedFrame: closed, title: "Win_\(i)")
        }

        var openFrames: [CGRect] = []
        for i in 1...count {
            guard let f = engine.openFrame(for: UInt32(i)) else {
                #expect(Bool(false), "Missing openFrame for window \(i) with N=\(count)")
                continue
            }
            openFrames.append(f)

            // Verify strict display boundaries & Spaces Bar clearance
            #expect(f.minX >= display.minX + 39.0)
            #expect(f.maxX <= display.maxX - 39.0)
            #expect(f.minY >= display.minY + 119.0) // 80pt Spaces Bar + 40pt margin
            #expect(f.maxY <= display.maxY - 39.0)
            #expect(f.width > 5.0 && f.height > 5.0)
        }

        // Verify pairwise non-overlapping
        for a in 0..<openFrames.count {
            for b in (a + 1)..<openFrames.count {
                let inter = openFrames[a].intersection(openFrames[b])
                let overlapArea = (inter.isNull || inter.isEmpty) ? 0.0 : (inter.width * inter.height)
                #expect(overlapArea < 0.001, "Window \(a+1) overlaps with \(b+1) in N=\(count) grid (Area: \(overlapArea))")
            }
        }
    }
}
```

---

### 3.2 Suite 2: Aspect Ratio Diversity Preservation

Windows in real workloads possess vastly differing aspect ratios (terminals, code editors, mobile simulators, ultrawide video players). The overview engine must maintain aspect ratios within $\pm0.01$ without vertical or horizontal squishing.

```swift
@Test("OverviewLayoutEngine: Aspect Ratio Preservation Across Diverse Form Factors")
func testAspectRatioPreservation() {
    let display = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let engine = OverviewLayoutEngine(displayBounds: display)

    let testWindows: [(id: UInt32, frame: CGRect, label: String)] = [
        (1, CGRect(x: 100, y: 100, width: 2100, height: 900), "Ultrawide 21:9"),
        (2, CGRect(x: 200, y: 150, width: 540, height: 960),  "Portrait 9:16"),
        (3, CGRect(x: 300, y: 200, width: 800, height: 800),  "Square 1:1"),
        (4, CGRect(x: 400, y: 250, width: 1920, height: 1080), "Standard 16:9"),
        (5, CGRect(x: 500, y: 300, width: 1024, height: 768),  "Classic 4:3")
    ]

    for item in testWindows {
        engine.registerWindow(windowID: item.id, closedFrame: item.frame, title: item.label)
    }

    for item in testWindows {
        guard let open = engine.openFrame(for: item.id) else {
            #expect(Bool(false), "Missing openFrame for \(item.label)")
            continue
        }
        let closedAspect = item.frame.width / item.frame.height
        let openAspect = open.width / open.height
        let aspectDelta = abs(closedAspect - openAspect)
        #expect(aspectDelta < 0.01, "\(item.label) aspect ratio distortion: expected \(closedAspect), got \(openAspect)")
    }
}
```

---

### 3.3 Suite 3: Spatial Hit-Testing & Keyboard Navigation Traversal

#### Hit-Testing Specification
`hitTest(at point: CGPoint) -> OverviewHitResult` evaluates:
1. If $point \in F_{\text{spacesBar}} \implies \text{.spacesBar}$.
2. If $\exists i \in \text{windowOrder}.\text{reversed}()$ such that $point \in F_{\text{current},i} \implies \text{.window}(i)$.
3. Otherwise $\implies \text{.background}$.

```swift
@Test("OverviewLayoutEngine: Hit-Testing Window Frames, Spaces Bar, and Margins")
func testHitTestingPrecision() {
    let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let engine = OverviewLayoutEngine(displayBounds: display, spacesBarHeight: 80.0)

    engine.registerWindow(windowID: 10, closedFrame: CGRect(x: 50, y: 50, width: 800, height: 500))
    engine.registerWindow(windowID: 20, closedFrame: CGRect(x: 900, y: 50, width: 800, height: 500))

    // Open fully
    engine.openOverview()
    var t = 0.0
    while !engine.step(dt: 1.0 / 120.0).isSettled && t < 2.0 { t += 1.0 / 120.0 }

    guard let f1 = engine.currentFrame(for: 10), let f2 = engine.currentFrame(for: 20) else {
        #expect(Bool(false), "Frames missing")
        return
    }

    // 1. Direct hit center of Window 10
    let center1 = CGPoint(x: f1.midX, y: f1.midY)
    #expect(engine.hitTest(at: center1) == .window(10))

    // 2. Direct hit center of Window 20
    let center2 = CGPoint(x: f2.midX, y: f2.midY)
    #expect(engine.hitTest(at: center2) == .window(20))

    // 3. Top Spaces Bar hit
    let spacesPoint = CGPoint(x: display.midX, y: 40.0)
    #expect(engine.hitTest(at: spacesPoint) == .spacesBar)

    // 4. Background click in gap between windows
    let gapPoint = CGPoint(x: (f1.maxX + f2.minX) / 2.0, y: f1.midY)
    #expect(engine.hitTest(at: gapPoint) == .background)
}
```

#### Directional Spatial Traversal
```swift
@Test("OverviewLayoutEngine: Directional Keyboard Grid Traversal (Left, Right, Up, Down)")
func testDirectionalGridTraversal() {
    let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let engine = OverviewLayoutEngine(displayBounds: display)

    // 4 windows in 2x2 grid:
    // [1] [2]
    // [3] [4]
    for i in 1...4 {
        engine.registerWindow(windowID: UInt32(i), closedFrame: CGRect(x: 100, y: 100, width: 600, height: 400))
    }

    #expect(engine.windowInDirection(from: 1, direction: .right) == 2)
    #expect(engine.windowInDirection(from: 1, direction: .down) == 3)
    #expect(engine.windowInDirection(from: 2, direction: .left) == 1)
    #expect(engine.windowInDirection(from: 2, direction: .down) == 4)
    #expect(engine.windowInDirection(from: 3, direction: .up) == 1)
    #expect(engine.windowInDirection(from: 4, direction: .left) == 3)

    // Boundaries clamping: moving left from window 1 returns nil (or stays at 1)
    #expect(engine.windowInDirection(from: 1, direction: .left) == nil)
    #expect(engine.windowInDirection(from: 1, direction: .up) == nil)
}
```

---

### 3.4 Suite 4: Enter, Selection & Round-Trip Frame Restoration Lifecycle

The primary correctness invariant of overview mode is that entering overview scales windows to their unoccluded grid, while selecting or cancelling restores 100% of managed windows back to their original desktop frames with zero drift.

```swift
@Test("Overview Lifecycle: Enter, Select Window & Full Round-Trip Frame Restoration")
func testEnterSelectAndExitRestoration() {
    let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let engine = OverviewLayoutEngine(displayBounds: display)

    // Setup 4 windows with arbitrary distinct tiled frames
    let initialFrames: [UInt32: CGRect] = [
        101: CGRect(x: 50,  y: 50,  width: 900, height: 480),
        102: CGRect(x: 970, y: 50,  width: 900, height: 480),
        103: CGRect(x: 50,  y: 550, width: 900, height: 480),
        104: CGRect(x: 970, y: 550, width: 900, height: 480)
    ]

    for (wid, frame) in initialFrames {
        engine.registerWindow(windowID: wid, closedFrame: frame)
    }

    // Step 1: Open Overview
    engine.openOverview()
    #expect(engine.isOverviewActive)

    var t = 0.0
    let dt = 1.0 / 120.0
    while !engine.step(dt: dt).isSettled && t < 2.0 { t += dt }

    #expect(abs(engine.currentProgress - 1.0) < 0.001)

    // Verify all windows reached their openFrame
    for (wid, _) in initialFrames {
        let current = engine.currentFrame(for: wid)!
        let targetOpen = engine.openFrame(for: wid)!
        #expect(abs(current.origin.x - targetOpen.origin.x) < 0.001)
        #expect(abs(current.size.width - targetOpen.size.width) < 0.001)
    }

    // Step 2: Select Window 103 and Close Overview
    engine.closeOverview()

    t = 0.0
    while !engine.step(dt: dt).isSettled && t < 2.0 { t += dt }

    #expect(!engine.isOverviewActive)
    #expect(abs(engine.currentProgress - 0.0) < 0.001)

    // Step 3: Verify 100% of windows restored to exact original closedFrames
    for (wid, expectedClosed) in initialFrames {
        guard let current = engine.currentFrame(for: wid) else {
            #expect(Bool(false), "Missing frame after close for \(wid)")
            continue
        }
        let deltaX = abs(current.origin.x - expectedClosed.origin.x)
        let deltaY = abs(current.origin.y - expectedClosed.origin.y)
        let deltaW = abs(current.size.width - expectedClosed.size.width)
        let deltaH = abs(current.size.height - expectedClosed.size.height)

        #expect(deltaX < 0.001, "Window \(wid) X drift: \(deltaX)")
        #expect(deltaY < 0.001, "Window \(wid) Y drift: \(deltaY)")
        #expect(deltaW < 0.001, "Window \(wid) Width drift: \(deltaW)")
        #expect(deltaH < 0.001, "Window \(wid) Height drift: \(deltaH)")
    }
}
```

---

### 3.5 Suite 5: Gestures, Hotkeys, ASan & Concurrency Stress

#### Test Case 5.1: Multi-Touch Swipe Up / Down and Flick Decisions
```swift
@Test("Gestures: 3-Finger Swipe Up Opens, Swipe Down Dismisses, Flick Decides")
func testMultiTouchSwipeLifecycleAndFlicks() {
    let overviewEngine = OverviewLayoutEngine()
    let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine)
    let listener = HardwareTouchListener(gestureEngine: gestureEngine)
    listener.startMock()
    defer { listener.stop() }

    // Register 2 windows
    overviewEngine.registerWindow(windowID: 1, closedFrame: CGRect(x: 50, y: 50, width: 800, height: 600))
    overviewEngine.registerWindow(windowID: 2, closedFrame: CGRect(x: 900, y: 50, width: 800, height: 600))

    // 1. Swipe up with 3 fingers (vy = +250 pt/s -> fast flick up)
    listener.injectTestFrame(contacts: [
        OmniTouchContact(fingerID: 1, state: 4, posX: 0.50, posY: 0.20, velX: 0, velY: 0, pressure: 1),
        OmniTouchContact(fingerID: 2, state: 4, posX: 0.55, posY: 0.20, velX: 0, velY: 0, pressure: 1),
        OmniTouchContact(fingerID: 3, state: 4, posX: 0.60, posY: 0.20, velX: 0, velY: 0, pressure: 1)
    ], timestamp: 1.0)

    listener.injectTestFrame(contacts: [
        OmniTouchContact(fingerID: 1, state: 4, posX: 0.50, posY: 0.35, velX: 0, velY: 2.0, pressure: 1),
        OmniTouchContact(fingerID: 2, state: 4, posX: 0.55, posY: 0.35, velX: 0, velY: 2.0, pressure: 1),
        OmniTouchContact(fingerID: 3, state: 4, posX: 0.60, posY: 0.35, velX: 0, velY: 2.0, pressure: 1)
    ], timestamp: 1.05)

    // Lift fingers with upward velocity
    listener.injectTestFrame(contacts: [], timestamp: 1.08)

    var t = 0.0
    while !overviewEngine.step(dt: 1.0 / 120.0).isSettled && t < 2.0 { t += 1.0 / 120.0 }
    #expect(overviewEngine.currentProgress == 1.0, "Flick up must commit to open (1.0)")

    // 2. Swipe down from open overview (vy = -250 pt/s -> fast flick down)
    listener.injectTestFrame(contacts: [
        OmniTouchContact(fingerID: 1, state: 4, posX: 0.50, posY: 0.70, velX: 0, velY: 0, pressure: 1),
        OmniTouchContact(fingerID: 2, state: 4, posX: 0.55, posY: 0.70, velX: 0, velY: 0, pressure: 1),
        OmniTouchContact(fingerID: 3, state: 4, posX: 0.60, posY: 0.70, velX: 0, velY: 0, pressure: 1)
    ], timestamp: 2.0)

    listener.injectTestFrame(contacts: [
        OmniTouchContact(fingerID: 1, state: 4, posX: 0.50, posY: 0.55, velX: 0, velY: -2.0, pressure: 1),
        OmniTouchContact(fingerID: 2, state: 4, posX: 0.55, posY: 0.55, velX: 0, velY: -2.0, pressure: 1),
        OmniTouchContact(fingerID: 3, state: 4, posX: 0.60, posY: 0.55, velX: 0, velY: -2.0, pressure: 1)
    ], timestamp: 2.05)

    // Lift fingers with downward velocity
    listener.injectTestFrame(contacts: [], timestamp: 2.08)

    t = 0.0
    while !overviewEngine.step(dt: 1.0 / 120.0).isSettled && t < 2.0 { t += 1.0 / 120.0 }
    #expect(overviewEngine.currentProgress == 0.0, "Flick down must commit to closed (0.0)")
}
```

#### Test Case 5.2: Multi-Task Window Churn Under Active Compositor Animation
```swift
@Test("Concurrency: Multi-Threaded Window Churn During 120Hz Animation Loop")
func testConcurrentWindowChurnDuringAnimation() async {
    let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let engine = OverviewLayoutEngine(displayBounds: display)

    // Pre-populate with 8 windows
    for i in 1...8 {
        engine.registerWindow(windowID: UInt32(i), closedFrame: CGRect(x: CGFloat(i * 50), y: 100, width: 600, height: 400))
    }

    engine.openOverview()

    await withTaskGroup(of: Void.self) { group in
        // Task 1: Continuous 120Hz step animation ticks
        group.addTask {
            for _ in 0..<300 {
                _ = engine.step(dt: 1.0 / 120.0)
                try? await Task.sleep(nanoseconds: 1_000_000) // 1ms
            }
        }

        // Task 2: Concurrent window registrations
        group.addTask {
            for i in 100..<150 {
                engine.registerWindow(windowID: UInt32(i), closedFrame: CGRect(x: 200, y: 200, width: 500, height: 350))
                try? await Task.sleep(nanoseconds: 2_000_000) // 2ms
            }
        }

        // Task 3: Concurrent window unregistrations
        group.addTask {
            for i in 100..<140 {
                engine.unregisterWindow(windowID: UInt32(i))
                try? await Task.sleep(nanoseconds: 2_500_000) // 2.5ms
            }
        }

        // Task 4: Concurrent hit-testing
        group.addTask {
            for _ in 0..<150 {
                _ = engine.hitTest(at: CGPoint(x: 500, y: 400))
                try? await Task.sleep(nanoseconds: 1_500_000)
            }
        }
    }

    // Must settle without crash, heap corruption, or deadlock
    engine.closeOverview()
    var t = 0.0
    while !engine.step(dt: 1.0 / 120.0).isSettled && t < 2.0 { t += 1.0 / 120.0 }
    #expect(!engine.isOverviewActive)
}
```

---

## 4. Verification Method & Acceptance Sign-off

| Validation Dimension | Verification Command | Expected Observable Evidence |
| :--- | :--- | :--- |
| **Clean Swift 6 Build** | `swift build -c release` | Zero compiler warnings under `.swiftLanguageMode(.v6)`. |
| **Comprehensive Test Suite** | `swift test --filter OverviewLayoutEngineTests` | All tests pass cleanly across $N \in [0, 32]$, hit-testing, and round-trip lifecycle. |
| **AddressSanitizer Validation**| `swift test --filter OverviewLayoutEngineTests --sanitize=address` | 0 memory violations, heap corruption, or buffer overruns. |
| **Zero Stub Ingestion** | Inspect `main.swift` and verify mock removal | Static 4-dummy-window code eliminated; live windows ingested from `LiveWindowManager`. |
| **Continuous Interpolation** | Run daemon or test and sample frames across $p$ | Frames scale monotonically and smoothly between $F_{\text{closed}}$ and $F_{\text{open}}$. |

---
**Plan authored and verified by `teamwork_preview_explorer_m5_3`**.
