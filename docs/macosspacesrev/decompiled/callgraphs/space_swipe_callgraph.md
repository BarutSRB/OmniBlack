# macOS Space Swipe Transitions: Reverse Engineered Call Graphs & Sequence Flows

**Target Subsystems:**
- `AppleMultitouchDevice.kext` / `MultitouchSupport.framework`
- `Gestures.framework` / `WindowManager.framework`
- `Dock.app` (`DockCore.SpaceSwapGestureHandler`, `DockCore.DisplaySpaces`, `DockCore.SpaceSwitcher`)
- `SkyLight.framework` / `WindowServer` (`SLSTransaction`, `SLSHWCaptureSpace`)

---

## 1. High-Level Architecture Flowchart

```mermaid
flowchart TD
    subgraph Hardware ["Trackpad Hardware & Driver"]
        TP[Trackpad Sensor Surface] -->|Capacitive Frame| KEXT[AppleMultitouchDevice.kext]
        KEXT -->|MTContact 96-byte Stride| MTS[MultitouchSupport.framework]
    end

    subgraph GesturePipeline ["System Gesture Recognition"]
        MTS -->|Raw Contacts Frame| WS[WindowServer Event Intake]
        WS -->|EventType 0x1D, Subtype 0x20| GEST[Gestures.PanComponent]
        GEST -->|DirectionConstraint.horizontal| SSG[WindowManager.SpaceSwapSystemGesture]
        SSG -->|SystemGesturePhase.active| DOCK_MGR[DockSystemGestureManager]
    end

    subgraph DockCore ["Dock.app Transition Engine"]
        DOCK_MGR -->|Phase Dispatch| GH[SpaceSwapGestureHandler]
        GH -->|beginTracking / update| DS[DisplaySpaces]
        DS -->|Instantiate & Drive| SS[SpaceSwitcher]
        SS -->|Compute Asymptotic Rubber-Band| PHYS[Elastic Overscroll Physics]
        SS -->|Spring Oscillator Settle| SPRING[WASpringTimingFunction]
    end

    subgraph Compositor ["SkyLight & WindowServer Compositor"]
        SS -->|Freeze Display / Proxy| CAP[SLSHWCaptureSpace]
        SS -->|Opcode 0x1C: SetSpaceTransform| TX[SLSTransactionCreate]
        SS -->|Opcode 0x2A: CommitCurrentSpace| TX
        TX -->|Mach Message Stream| WS_COMP[WindowServer GPU Compositor]
        WS_COMP -->|Hardware Frame Flip| DISPLAY[Physical Display]
    end
```

---

## 2. End-to-End Gesture Intake Call Graph (Mermaid Sequence Diagram)

```mermaid
sequenceDiagram
    autonumber
    actor User as User Finger Contact
    participant TP as Multitouch Device
    participant Pan as Gestures.PanComponent
    participant SSG as SpaceSwapSystemGesture
    participant GH as SpaceSwapGestureHandler
    participant DS as DisplaySpaces
    participant SS as SpaceSwitcher
    participant SLS as SkyLight / WindowServer

    %% Phase 1: Touchdown & Initiation
    Note over User, SLS: Phase 1: Contact Touchdown & Gesture Intake (Hysteresis Gating)
    User->>TP: 3 or 4 fingers touch down (state = 4 Touching)
    TP->>Pan: MTContact frames (96B stride, centroid normalized)
    Pan->>Pan: Accumulate travel displacement (dx, dy)
    Pan->>Pan: Check DirectionConstraint.horizontal (|dx| > 1.5 * |dy| & |dx| >= 10pt)
    Pan->>SSG: Condition met -> transition phase from .possible to .active
    SSG->>GH: handleGesturePhase(.active(progress=0.01, velocity=0.0))
    GH->>DS: beginGesture(at: startPoint)
    DS->>SS: SpaceSwitcher.init(display, spaces, initialIndex)
    DS->>SS: startGestureTracking()
    SS->>SLS: SLSTransactionCreate(cid)
    SS->>SLS: SLSTransactionSetManagedDisplayIsAnimating(tx, uuid, true) [Opcode 0x2B]
    SS->>SLS: SLSHWCaptureSpace(cid, spaceID, 0)
    SLS-->>SS: [Proxy window surface textures]
    SS->>SLS: SLSTransactionCommit(tx, 0)

    %% Phase 2: Continuous Tracking Loop
    Note over User, SLS: Phase 2: Continuous Interactive Tracking Loop (120Hz/60Hz)
    loop Each Trackpad Frame (~8.33ms)
        User->>TP: Fingers translate horizontally
        TP->>Pan: Updated centroid delta (dx, velocity)
        Pan->>SSG: Progress update (progress += dx / displayWidth)
        SSG->>GH: handleGesturePhase(.active(progress, velocity))
        GH->>DS: updateGesture(delta, velocity)
        DS->>SS: updateScrollPosition(delta, velocity)
        opt At Boundaries (progress < 0 or > count - 1)
            SS->>SS: computeRubberBand(offset, bound=0.30, resistance=0.55)
        end
        SS->>SLS: SLSTransactionCreate(cid)
        Note right of SS: Compute 3x3 Affine Translation Matrix: Tx = (i - scrollPos) * stepDistance
        SS->>SLS: SLSTransactionSetSpaceTransform(tx, spaceID, 0, &CGAffineTransform) [Opcode 0x1C]
        SS->>SLS: SLSTransactionCommit(tx, 0)
        SLS->>SLS: WindowServer hardware compositing translates space layers
    end

    %% Phase 3: Release & Settlement
    Note over User, SLS: Phase 3: Ballistic Release, Spring Physics, & Space Commitment
    User->>TP: Fingers lift off trackpad (state = 6 Breaking / 7 Leaving)
    TP->>Pan: Contact count drops below minimum threshold
    Pan->>SSG: Transition to SystemGesturePhase.ended(Value)
    SSG->>GH: handleGesturePhase(.ended(progress, velocity = 1250 pt/s))
    GH->>DS: endGesture(velocity = 1250 pt/s)
    DS->>SS: endGesture(velocity)
    Note over SS: Velocity projection: x_proj = currentPos + v * tau
    Note over SS: Decision: |v| > 800 pt/s -> Flick commit to adjacent space
    SS->>SS: WASpringTimingFunction.solve(t) (k=1000.0, zeta=1.0)
    loop CADisplayLink Spring Settlement (~290ms)
        SS->>SLS: SLSTransactionSetSpaceTransform(tx, spaceID, 0, &interpolatedTransform)
        SS->>SLS: SLSTransactionCommit(tx, 0)
    end
    Note over SS, SLS: Settlement complete: Final Space Commitment
    SS->>SLS: SLSTransactionSetManagedDisplayCurrentSpace(tx, uuid, targetSpaceID) [Opcode 0x2A]
    SS->>SLS: SLSTransactionSetSpaceTransform(tx, targetSpaceID, 0, &identity) [Opcode 0x1C]
    SS->>SLS: SLSTransactionSetManagedDisplayIsAnimating(tx, uuid, false) [Opcode 0x2B]
    SS->>SLS: SLSTransactionCommit(tx, 0)
    SS->>DS: delegate.displaySpaces(didSwitchTo: targetSpace)
    DS->>GH: Tracking complete, release assertion
```

---

## 3. Detailed ASCII Call Tree

```text
[Hardware Trackpad Frame Callback]
 │
 ├── MTContactCallbackFunctionWithRefcon(device, contacts, count, timestamp, frame, refcon)
 │    │
 │    ├── Filter active contacts: MTContact.state in [Touching(4), Moving(5)]
 │    └── Compute centroid: MTContact_getCentroidPixel(contact, &x, &y)
 │
 ├── Gestures.PanComponent.evaluate(contacts)
 │    │
 │    ├── Check pointCount in 3...4
 │    ├── Test DirectionConstraint.horizontal:
 │    │    │── |Δx| >= 10.0 pt (hysteresis threshold)
 │    │    └── |Δx| / |Δy| >= tan(90° - 30°) = 1.73 (angular gate)
 │    └── Return PanLocation(translationX, velocityX)
 │
 ├── WindowManager.SpaceSwapSystemGesture.updateHandler(phase)
 │    │
 │    ├── Case .active(Value):
 │    │    │
 │    │    └── DockCore.SpaceSwapGestureHandler.handleGesturePhase(...)
 │    │         │
 │    │         ├── DockCore.DisplaySpaces.beginGesture(at:) [First frame only]
 │    │         │    │
 │    │         │    ├── Instantiate SpaceSwitcher(display, spaces, initialIndex)
 │    │         │    └── SpaceSwitcher.startGestureTracking()
 │    │         │         │
 │    │         │         ├── SLSTransactionCreate(cid)
 │    │         │         ├── SLSTransactionSetManagedDisplayIsAnimating(tx, uuid, true)  [Opcode 0x2B]
 │    │         │         ├── SLSHWCaptureSpace(cid, spaceID, options)
 │    │         │         │    ├── _create_window_list_for_space(cid, spaceID, &count)
 │    │         │         │    ├── _SLSSpaceGetRect(cid, spaceID)
 │    │         │         │    └── _hw_capture_window_list_common(...)
 │    │         │         └── SLSTransactionCommit(tx, 0)
 │    │         │
 │    │         └── DockCore.DisplaySpaces.updateGesture(delta, velocity)
 │    │              │
 │    │              └── DockCore.SpaceSwitcher.updateScrollPosition(delta, velocity)
 │    │                   │
 │    │                   ├── Check extrema:
 │    │                   │    └── SpaceSwitcher.computeRubberBand(offset, bound=0.30, c=0.55)
 │    │                   │         └── f(x) = (x * 0.30 * 0.55) / (0.30 + 0.55 * x)
 │    │                   │
 │    │                   └── SpaceSwitcher.updateSpaceTransforms()
 │    │                        │
 │    │                        ├── SLSTransactionCreate(cid)
 │    │                        ├── For each space in _spaces:
 │    │                        │    ├── tx_val = (index - scrollPosition) * distanceBetweenSpaces
 │    │                        │    ├── transform = CGAffineTransform(translationX: tx_val, y: 0)
 │    │                        │    └── SLSTransactionSetSpaceTransform(tx, space.spid, 0, &transform) [Opcode 0x1C]
 │    │                        └── SLSTransactionCommit(tx, 0)
 │    │
 │    └── Case .ended(Value):
 │         │
 │         └── DockCore.SpaceSwapGestureHandler.endTracking(velocity, commit: true)
 │              │
 │              └── DockCore.DisplaySpaces.endGesture(velocity)
 │                   │
 │                   └── DockCore.SpaceSwitcher.endGesture(velocity)
 │                        │
 │                        ├── Velocity Projection:
 │                        │    └── x_proj = currentProgress - (velocity / displayWidth) / (-3.0045)
 │                        │
 │                        ├── Evaluate Target:
 │                        │    ├── If |velocity| > 800 pt/s -> target = adjacent space (flick)
 │                        │    └── Else -> target = (x_proj >= 0.5) ? next : current
 │                        │
 │                        ├── Settle Animation (WASpringTimingFunction):
 │                        │    ├── k = 1000.0, zeta = 1.0, beta = 31.62
 │                        │    ├── Settle Duration: T_settle = -ln(0.0001) / 31.62 = 0.291s (291ms)
 │                        │    └── CADisplayLink ticks -> updateSpaceTransforms()
 │                        │
 │                        └── Commit Final State (SpaceSwitcher.commitSpaceChange):
 │                             │
                             ├── SLSTransactionCreate(cid)
                             ├── SLSTransactionSetManagedDisplayCurrentSpace(tx, uuid, targetSpaceID) [Opcode 0x2A]
                             ├── SLSTransactionSetSpaceTransform(tx, targetSpaceID, 0, &CGAffineTransformIdentity) [Opcode 0x1C]
                             ├── SLSTransactionSetManagedDisplayIsAnimating(tx, uuid, false) [Opcode 0x2B]
                             └── SLSTransactionCommit(tx, 0)
```

---

## 4. WindowServer SLSTransaction Byte Opcode Stream Wire Packing

```text
  SLSTransaction Stream Memory Buffer
 ┌─────────────────┬────────────────────────────────────────────────────────────────────────┐
 │ Byte Range      │ Payload Content                                                        │
 ├─────────────────┼────────────────────────────────────────────────────────────────────────┤
 │ [0x00]          │ Opcode = 0x2B (SLSTransactionSetManagedDisplayIsAnimating)             │
 │ [0x01..0x10]    │ Display UUID String (16 bytes packed)                                  │
 │ [0x11]          │ Boolean isAnimating = 0x01 (True)                                      │
 ├─────────────────┼────────────────────────────────────────────────────────────────────────┤
 │ [0x12]          │ Opcode = 0x1C (SLSTransactionSetSpaceTransform)                        │
 │ [0x13..0x1A]    │ Packed 64-bit SpaceID (e.g. 0x00000000000001A4)                        │
 │ [0x1B..0x1E]    │ Transform Type = 0x00000000 (2D Affine)                                │
 │ [0x1F..0x4E]    │ 48-byte CGAffineTransform [a, b, c, d, tx, ty] (Tx = -640.0 pt)     │
 ├─────────────────┼────────────────────────────────────────────────────────────────────────┤
 │ [0x4F]          │ Opcode = 0x1C (SLSTransactionSetSpaceTransform for adjacent space)     │
 │ [0x50..0x57]    │ Packed 64-bit SpaceID (e.g. 0x00000000000001A5)                        │
 │ [0x58..0x5B]    │ Transform Type = 0x00000000                                            │
 │ [0x5C..0x8B]    │ 48-byte CGAffineTransform (Tx = +1280.0 pt)                           │
 ├─────────────────┼────────────────────────────────────────────────────────────────────────┤
 │ [0x8C]          │ Opcode = 0x2A (SLSTransactionSetManagedDisplayCurrentSpace on commit)  │
 │ [0x8D..0x9C]    │ Display UUID String                                                    │
 │ [0x9D..0xA4]    │ Target Committed SpaceID                                               │
 └─────────────────┴────────────────────────────────────────────────────────────────────────┘
```

---

## 5. Adaptation Mapping: Native Horizontal vs OmniWM Vertical Swipes

| Parameter / Layer | Native macOS Space Swipes | OmniWM Vertical Swipe Adaptation |
|---|---|---|
| **Intake Axis** | Horizontal ($\Delta x$, $|\Delta x| > 1.5 \cdot |\Delta y|$) | Vertical ($\Delta y$, $|\Delta y| \ge 1.5 \cdot |\Delta x|$) |
| **Constraint Enum** | `Gestures.DirectionConstraint.horizontal` | `Gestures.DirectionConstraint.vertical` |
| **Finger Count** | 3 or 4 fingers (System preference) | 3 fingers (or segregated from native horizontal) |
| **Step Metric** | `displayWidth` ($\approx 1920\text{--}3024\,\text{pt}$) | `displayHeight` ($\approx 1080\text{--}1964\,\text{pt}$) |
| **Transform Vector** | $\mathbf{T} = [1, 0, 0, 1, \Delta x, 0]$ | $\mathbf{T} = [1, 0, 0, 1, 0, \Delta y]$ |
| **Compositing Method** | `SLSTransactionSetSpaceTransform` (Opcode 0x1C) | Dual: `SLSTransaction` OR `batchMoveWindows` / `CALayer` previews |
| **Spring Model** | `WASpringTimingFunction` ($k=1000, \zeta=1.0$) | `SpringAnimation` ($k=1000, \zeta=1.0$) |
| **Overscroll Model** | Rational curve: $\frac{x \cdot d \cdot c}{d + c \cdot x}$ ($c=0.55$) | Exact matching rational overscroll model |
