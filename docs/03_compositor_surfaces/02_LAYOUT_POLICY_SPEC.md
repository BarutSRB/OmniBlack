# Compositor Responsibility 2: Layout Policy & Screen-to-Surface Coordinate Geometry

> **Canonical Specification Reference**: See complete mathematical derivations, assembly listings, and proofs in [docs/01_windowserver/02_LAYOUT_POLICY_SPEC.md](../01_windowserver/02_LAYOUT_POLICY_SPEC.md).

**Subsystems**: `WindowServer` Compositor, `SkyLight.framework`, `QuartzCore.framework`  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary & Core Invariant

The layout policy for an external compositor or display server translates nominal window geometry into the exact GPU transformation matrices processed by `WindowServer`'s Metal rendering pipeline.

### Core Mathematical Invariant: Non-Identity Resting Transform
$$\mathbf{M}_{\text{resting}} = \text{Translation}(-fx, -fy) \ne \mathbf{I} \quad (\forall fx \ne 0 \lor fy \ne 0)$$

Under native WindowServer semantics, the resting transform for a window positioned at $(fx, fy)$ is **not** the identity matrix $\mathbf{I} = [1, 0, 0, 1, 0, 0]$, but rather the negative origin translation.

---

## 2. Screen-to-Surface Coordinate Transformation Pipeline

WindowServer samples backing textures by mapping global screen coordinates $(x_s, y_s)$ back into the local backing store coordinates $(u, v)$:

$$u = (x_s - vx) \cdot \frac{fw}{vw}$$
$$v = (y_s - vy) \cdot \frac{fh}{vh}$$

Where:
- $(fx, fy, fw, fh)$ is the nominal frame known to the client process.
- $(vx, vy, vw, vh)$ is the visual frame presented on display.

### 2.1 The Identity Trap Proof
Passing $\mathbf{I}$ ($tx = 0, ty = 0$) causes:
$$u(fx) = fx \cdot 1.0 + 0 = fx \ne 0$$
$$v(fy) = fy \cdot 1.0 + 0 = fy \ne 0$$
This displaces the window by $(+fx, +fy)$, throwing it off-screen.

---

## 3. Multi-Monitor Coordinate Space Normalization

1. **Global Desktop Coordinate Space**:
   - The primary display's top-left corner is anchored at `(0, 0)`.
   - Secondary monitors arranged to the left or above receive negative coordinates.
   - For a monitor at `(-1920, 0)`, a resting window at origin `(-1920, 100)` receives resting transform translation:
     $$tx = -(-1920) = +1920, \quad ty = -(100) = -100$$
2. **Determinant & Singularity Safety**:
   - $\det(\mathbf{M}) = s_x \cdot s_y \ne 0$.
   - Dimensions are clamped to $vw \ge 1.0, vh \ge 1.0$ before generating matrix payloads.
