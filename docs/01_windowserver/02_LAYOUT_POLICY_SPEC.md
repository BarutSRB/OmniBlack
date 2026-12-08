# Compositor Responsibility 2: Layout Policy & Screen-to-Surface Coordinate Geometry

**Subsystems**: `WindowServer` Compositor, `SkyLight.framework`, `QuartzCore.framework`  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary

In a standalone compositor or external window manager, the layout policy establishes how logical window frames in global desktop space map to physical surface quads submitted to the GPU compositor. 

On macOS, window geometry is split into two fundamentally decoupled representations:
1. **The Client Layout Frame** (`(fx, fy, fw, fh)`): The nominal rectangular geometry known to the application process (`[NSWindow frame]`, autolayout engine, content views).
2. **The Server Presentation Surface** (`(vx, vy, vw, vh)`): The visual quad rendered by the GPU Metal compositor, governed by `SLSTransactionSetWindowTransform` (Opcode `0x01`), locked bounds, and surface clipping.

This document details the authoritative mathematical model of WindowServer's coordinate transformation pipeline, provides the formal proof of the **Non-Identity Resting Transform Invariant** ($T(-fx, -fy) \ne \mathbf{I}$), exposes the mathematical root cause of the "Identity Trap", and defines multi-monitor global virtual desktop space normalization.

---

## 2. Coordinate Spaces & Geometric Hierarchy

WindowServer operates across three discrete two-dimensional Cartesian spaces:

```
+---------------------------------------------------------------------------------------------------+
| 1. Global Virtual Desktop Space (S_global)                                                        |
|    - Unified coordinate plane spanning all physical and virtual displays.                         |
|    - Origin (0, 0) is fixed at the TOP-LEFT of the Primary Display (Menu Bar Display).            |
|    - Displays positioned to the left have NEGATIVE X coordinates: x_disp < 0.                    |
|    - Displays positioned above have NEGATIVE Y coordinates: y_disp < 0.                           |
+---------------------------------------------------------------------------------------------------+
                                                │
                                                ▼  T_window (Opcode 0x01: 2D Affine Matrix)
+---------------------------------------------------------------------------------------------------+
| 2. Backing Store Surface Space (S_surface)                                                        |
|    - Local raster coordinate space of the allocated IOSurface backing buffer.                     |
|    - Origin (0, 0) corresponds to the TOP-LEFT pixel of the window's backing store.               |
|    - Dimensions: (pw, ph) = (fw * scale, fh * scale), where scale = 2.0 on Retina.                |
+---------------------------------------------------------------------------------------------------+
                                                │
                                                ▼  T_display (Hardware Display Controller Matrix)
+---------------------------------------------------------------------------------------------------+
| 3. Physical GPU Framebuffer Space (S_device)                                                      |
|    - Hardware scanout raster array for target display controller (e.g. 3024 x 1964 @ 120Hz).      |
+---------------------------------------------------------------------------------------------------+
```

---

## 3. Screen-to-Surface Mathematical Formulation

WindowServer's Metal compositor processes pixels by mapping global screen sample coordinates $(x_s, y_s)$ back into the window's backing store texture coordinates $(u, v)$ via inverse sampling.

### 3.1 The Fundamental Mapping Equations

Let:
- $(fx, fy, fw, fh)$ be the nominal window frame in global desktop coordinates.
- $(vx, vy, vw, vh)$ be the desired visual presentation frame on screen.
- $s_x = \frac{fw}{vw}$ be the horizontal scaling factor.
- $s_y = \frac{fh}{vh}$ be the vertical scaling factor.

For any arbitrary point $(x_s, y_s)$ in global desktop space, the corresponding backing store coordinate $(u, v)$ is given by:

$$u = (x_s - vx) \cdot s_x = x_s \cdot s_x - vx \cdot s_x$$

$$v = (y_s - vy) \cdot s_y = y_s \cdot s_y - vy \cdot s_y$$

In matrix form:

$$\begin{bmatrix} u \\ v \\ 1 \end{bmatrix} = \begin{bmatrix} s_x & 0 & 0 \\ 0 & s_y & 0 \\ -vx \cdot s_x & -vy \cdot s_y & 1 \end{bmatrix} \begin{bmatrix} x_s \\ y_s \\ 1 \end{bmatrix}$$

---

## 4. Proof of the Non-Identity Resting Transform Invariant

### 4.1 Definition: The Resting State
A window is in its **resting state** when its visual presentation frame exactly matches its nominal layout frame:
$$(vx, vy) = (fx, fy)$$
$$(vw, vh) = (fw, fh) \implies s_x = 1.0, \quad s_y = 1.0$$

### 4.2 Substitution into Fundamental Equations
Substituting the resting conditions into the mapping equations:

$$u = (x_s - fx) \cdot 1.0 = x_s - fx$$

$$v = (y_s - fy) \cdot 1.0 = y_s - fy$$

In affine matrix notation ($[a, b, c, d, tx, ty]$):
$$a = 1.0, \quad b = 0.0, \quad c = 0.0, \quad d = 1.0$$
$$tx = -fx, \quad ty = -fy$$

$$\mathbf{M}_{\text{resting}} = \begin{bmatrix} 1.0 & 0.0 \\ 0.0 & 1.0 \\ -fx & -fy \end{bmatrix} = \text{Translation}(-fx, -fy)$$

### 4.3 Boundary Verification
Evaluating the window's top-left origin $(x_s, y_s) = (fx, fy)$:
$$u = fx - fx = 0.0$$
$$v = fy - fy = 0.0$$
Evaluating the bottom-right corner $(x_s, y_s) = (fx + fw, fy + fh)$:
$$u = (fx + fw) - fx = fw$$
$$v = (fy + fh) - fy = fh$$

The entire global presentation envelope maps 1:1 onto the local backing store dimensions $[0, fw] \times [0, fh]$.

### 4.4 Theorem & Invariant
$$\mathbf{M}_{\text{resting}} \equiv \text{Translation}(-fx, -fy) \ne \mathbf{I} \quad (\forall fx \ne 0 \lor fy \ne 0)$$

**Conclusion**: The resting transform in WindowServer's compositor is **strictly non-identity**. The translation vector must exactly negate the nominal frame origin coordinates $(-fx, -fy)$.

---

## 5. The "Identity Trap" Analysis

The most pervasive failure mode in macOS compositor reverse engineering occurs when a developer assumes that resetting a window to its untransformed state requires passing the standard identity matrix $\mathbf{I} = [1, 0, 0, 1, 0, 0]$ to `SLSTransactionSetWindowTransform`.

### 5.1 Mathematical Breakdown of the Failure
Suppose a window is positioned at nominal frame $(fx, fy) = (500, 300)$ with dimensions $(800, 600)$.  
If the developer applies $\mathbf{I}$:
$$a = 1.0, \quad d = 1.0, \quad tx = 0.0, \quad ty = 0.0$$

Now, evaluate the backing store coordinates at the window's screen origin $(x_s, y_s) = (500, 300)$:
$$u = 500 \cdot 1.0 + 0.0 = 500 \ne 0$$
$$v = 300 \cdot 1.0 + 0.0 = 300 \ne 0$$

### 5.2 Visual Consequence
The compositor samples the window's texture at an offset of $+500$ pixels horizontally and $+300$ pixels vertically:
1. The top-left $500 \times 300$ area of the window is clipped entirely outside the backing store.
2. The remaining visual surface is displaced by $(+500, +300)$ relative to its layout frame.
3. If the window is near the display edge, it is thrown completely off-screen, appearing to vanish or instantly glitch into the corner.

### 5.3 Architectural Invariant in OmniBlack
OmniBlack’s `WindowVisualTransform` encapsulates this rule strictly:
```swift
public func matrix(for visualFrame: CGRect, nominalFrame: CGRect) -> CGAffineTransform {
    let sx = nominalFrame.width / max(visualFrame.width, 1.0)
    let sy = nominalFrame.height / max(visualFrame.height, 1.0)
    let tx = -visualFrame.origin.x * sx
    let ty = -visualFrame.origin.y * sy
    return CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: tx, ty: ty)
}
```

---

## 6. Multi-Monitor Topology & Coordinate Space Normalization

In multi-display configurations, WindowServer integrates all monitors into a continuous global coordinate grid.

### 6.1 Topology Geometry Example

```
      Display 3 (External Left)               Display 1 (Primary Built-in)
  Origin: (-1920, 120), 1920 x 1080             Origin: (0, 0), 2560 x 1440
+-----------------------------------+     +-----------------------------------------+
|                                   |     | [Menu Bar]                              |
| (-1920, 120)                      |     | (0, 0)                                  |
|                                   |     |                                         |
|                                   |     |                                         |
|                      (-1, 1199)   |     |                              (2559, 1439)|
+-----------------------------------+     +-----------------------------------------+
                                                                │
                                                                ▼
                                                      Display 2 (External Bottom)
                                                  Origin: (320, 1440), 1920 x 1080
                                                  +-----------------------------------+
                                                  | (320, 1440)                       |
                                                  |                                   |
                                                  |                        (2239, 2519)|
                                                  +-----------------------------------+
```

### 6.2 Negative Coordinates & Clamping
- Windows residing on Display 3 have negative origin coordinates: $fx \in [-1920, 0)$.
- The resting transform translation vector becomes **positive**:
  $$tx = -(-1920) = +1920$$
  $$ty = -(120) = -120$$
- When a window spans a multi-monitor boundary:
  - WindowServer allocates a single contiguous `IOSurface` sized to $(fw, fh)$.
  - The compositor's display engine splits presentation across the two GPU scanout pipelines, executing two texture sample passes with their respective display-space offsets.

---

## 7. Layout Policy Constraints & WindowManager Integration

When executing tiling layout policies (Hyprland Dwindle or Niri Ribbon):
1. **Separation of Concerns**:
   - `OmniCore` determines the target layout frame $(fx, fy, fw, fh)$ and animation trajectory $(vx, vy, vw, vh)$.
   - `LiveWindowManager` commits visual frames via `SLSTransactionSetWindowTransform` at 120Hz during spring animations.
   - Upon animation completion, `ClientResizePipeline` negotiates nominal geometry with the client application via `_WMClientResizeWindowRequest`.
2. **Singularity Prevention**:
   - Width and height must be strictly positive: $vw \ge 1.0, vh \ge 1.0$.
   - Matrix determinant $\det(\mathbf{M}) = a \cdot d - b \cdot c = s_x \cdot s_y \ne 0$.
   - Transforms approaching zero area are clamped to an epsilon threshold ($\epsilon = 0.001$) to prevent GPU divide-by-zero exceptions in the vertex pipeline.
