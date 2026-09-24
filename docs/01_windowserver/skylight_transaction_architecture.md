# SkyLight Private Transaction Architecture: Wire Formats, Coordinate Math, and Compositor Pipeline

**Platform**: macOS 11 through macOS 27.2 (Darwin arm64e, Apple Silicon)  
**Target Engine**: `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight` (Dyld Shared Cache)  
**Display Server**: `WindowServer` (PID 621)  

---

## 1. Executive Summary

In macOS, hardware compositing atomicity is governed not by public AppKit or CoreAnimation APIs, but by a private display server transaction mechanism: **`SLSTransaction`**.

An `SLSTransaction` is a serialized, client-buffered linear command stream targeting the WindowServer compositor directly over Mach IPC. Rather than issuing individual synchronous RPCs per window modification, client processes (such as `Dock.app`, `Finder`, or `OmniBlack`) aggregate multiple geometric transformations, z-order updates, opacity changes, clipping regions, and workspace migrations into a single contiguous byte buffer.

When committed, this buffer is transferred out-of-line (OOL) to WindowServer via Mach MIG routine 30429 (`_XTransactionCommitAsync`) or 30430 (`_XTransactionCommitSync`) / 30310 (`_XTransactionCommit`). WindowServer unmarshals the command stream and atomically commits all scene graph mutations during the subsequent hardware VBlank cycle (60Hz–120Hz ProMotion).

---

## 2. Memory Lifecycle & Transaction Pipeline

```
+-----------------------------------------------------------------------------------------+
|                                    Client Process Space                                 |
+-----------------------------------------------------------------------------------------+
|  SLSTransactionCreate(cid)                                                             |
|       │                                                                                 |
|       ▼                                                                                 |
|  Allocates CFTypeRef (opaque heap buffer, initial capacity ~4KB)                        |
|       │                                                                                 |
|       ├─► SLSTransactionSetWindowTransform(...) ──► [Opcode 0x01] [wid] [48B Matrix]     |
|       ├─► SLSTransactionSetWindowAlpha(...) ──────► [Opcode 0x02] [wid] [float alpha]   |
|       ├─► SLSTransactionOrderWindow(...) ─────────► [Opcode 0x03] [wid] [mode] [relWid] |
|       ├─► SLSTransactionSetWindowLockedBounds(...)► [Opcode 0x04] [wid] [32B CGRect]     |
|       ├─► SLSTransactionMoveWindowsToSpace(...) ──► [Opcode 0x12] [count, wids] [space] |
|       ├─► SLSTransactionSetSpaceTransform(...) ───► [Opcode 0x1C] [spaceID] [48B Matrix] |
|       │                                                                                 |
|       ▼                                                                                 |
|  SLSTransactionCommit(transaction, synchronous)                                         |
+-----------------------------------------------------------------------------------------+
       │
       │ Mach MIG Message: 30429 (Async) or 30430 (Sync) with OOL descriptor
       ▼
+-----------------------------------------------------------------------------------------+
|                                  WindowServer Process Space                             |
+-----------------------------------------------------------------------------------------+
|  MIG Handler: __XTransactionCommitAsync / __XTransactionCommitSync                      |
|       │                                                                                 |
|       ├─► Validates caller connection rights (Bit 25 check for cross-process mutations)  |
|       ├─► Parses linear opcode stream sequentially via PKGTransactionCommit             |
|       ├─► Batches surface mutations into pending compositor scene graph                 |
|       │                                                                                 |
|       ▼                                                                                 |
|  Hardware VBlank Synchronizer (Synchronous: waits for commit; Async: queues to tick)   |
|       │                                                                                 |
|       ▼                                                                                 |
|  Single GPU Compositing Pass (Atomic presentation of all window/space updates)          |
+-----------------------------------------------------------------------------------------+
```

---

## 3. Wire Protocol & Binary Serialization Mechanics

The binary serialization engine embedded within `SkyLight.framework` encodes transaction actions into an append-only linear byte stream using specific encoding helpers:

### 3.1 Dynamic Buffer Resizing (`__SLSTransactionEncode_resize`)
- Validates that `current_offset + required_capacity <= total_capacity`.
- If capacity is exceeded, doubles the buffer allocation via `realloc` and updates internal pointer offsets.

### 3.2 LEB128 Packed Integer Encoding (`__SLSTransactionEncode_packed64`)
WindowServer uses variable-length 7-bit Little-Endian Base 128 (LEB128) encoding for space IDs and counts:
- Values $< 0x80$ (0 to 127) are serialized as a single byte.
- Values $\ge 0x80$ set the high-order bit (`0x80`) as a continuation flag and emit 7 payload bits per byte:
  ```c
  void __SLSTransactionEncode_packed64(StreamRef *stream, uint64_t val) {
      do {
          uint8_t byte = val & 0x7F;
          val >>= 7;
          if (val != 0) byte |= 0x80;
          stream_append_byte(stream, byte);
      } while (val != 0);
  }
  ```

### 3.3 UUID Packing (`__ZL32_SLSTransactionEncode_UUIDString`)
Display identifiers passed as standard 36-character UUID strings (`xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`) are parsed into compact 16-byte raw `uuid_t` binary representations before emission into the wire buffer.

### 3.4 Matrix Serialization (`__SLSTransactionEncode_matrix48`)
Affine transform matrices are encoded as 6 consecutive IEEE-754 64-bit double-precision floating point values:
`[a: f64] [b: f64] [c: f64] [d: f64] [tx: f64] [ty: f64]` (48 bytes contiguous).

---

## 4. Complete Opcode Catalog

Disassembly of `SkyLight.framework` reveals the authoritative opcode table:

| Opcode (Hex) | Opcode (Dec) | Routine Name | Wire Payload Structure | Description |
|---|---|---|---|---|
| `0x01` | 1 | `SLSTransactionSetWindowTransform` | `[wid: u32] [flags: u32] [reserved: i32] [matrix: 48B]` | Applies 2D affine transform matrix directly to window backing surface. |
| `0x02` | 2 | `SLSTransactionSetWindowAlpha` | `[wid: u32] [alpha: float32]` | Modulates window surface opacity ($0.0 \dots 1.0$). |
| `0x03` | 3 | `SLSTransactionOrderWindow` | `[wid: u32] [mode: i32] [relWid: u32]` | Orders window Above (+1), Below (-1), or Out (0) relative to `relWid`. |
| `0x04` | 4 | `SLSTransactionSetWindowLockedBounds` | `[wid: u32] [originX: f64] [originY: f64] [width: f64] [height: f64]` | Locks window nominal geometry and screen positioning. |
| `0x05` | 5 | `SLSTransactionClearWindowLockedBounds` | `[wid: u32]` | Clears locked geometry constraint on window. |
| `0x06` | 6 | `SLSTransactionSetWindowShape` | `[wid: u32] [offsetX: f32] [offsetY: f32] [shapeRegionHandle: u64]` | Sets custom clipping geometry polygon for window. |
| `0x08` | 8 | `SLSTransactionSetWindowSystemAlpha` | `[wid: u32] [alpha: float32]` | Sets system-level compositing opacity override. |
| `0x0A` | 10 | `SLSTransactionSetWindowSystemLevel` | `[wid: u32] [level: i32]` | Assigns window to an arbitrary system display level tier. |
| `0x0C` | 12 | `SLSTransactionMoveWindowWithGroup` | `[wid: u32] [deltaX: f64] [deltaY: f64]` | Translates window and all attached movement group children. |
| `0x0E` | 14 | `SLSTransactionOrderWindowGroup` | `[wid: u32] [mode: i32] [relWid: u32]` | Z-orders an entire window group atomically. |
| `0x12` | 18 | `SLSTransactionMoveWindowsToManagedSpace` | `[count: u32] [wids: u32*count] [spaceID: packed64]` | Reassociates an array of windows with a managed space ID. |
| `0x1C` | 28 | `SLSTransactionSetSpaceTransform` | `[spaceID: packed64] [type: u32] [matrix: 48B]` | Transforms all window surfaces assigned to the workspace. |
| `0x1D` | 29 | `SLSTransactionSetSpaceShape` | `[spaceID: packed64] [shapeRegionHandle: u64]` | Sets clipping region for the entire virtual space. |
| `0x1E` | 30 | `SLSTransactionSetSpaceOrderingWeight` | `[spaceID: packed64] [weight: float32]` | Modifies global z-ordering priority of the workspace. |
| `0x1F` | 31 | `SLSTransactionSetSpaceAbsoluteLevel` | `[spaceID: packed64] [level: i32]` | Overrides base window server display level for the workspace. |
| `0x20` | 32 | `SLSTransactionSetSpaceAlpha` | `[spaceID: packed64] [alpha: float32]` | Modulates global opacity of all content on the workspace. |
| `0x23` | 35 | `SLSTransactionWillSwitchSpaces` | `[spaceCount: u32] [spaceIDs: packed64*spaceCount]` | Pre-warms window compositor caches before space switch. |
| `0x2A` | 42 | `SLSTransactionSetManagedDisplayCurrentSpace` | `[displayUUID: 16B] [spaceID: packed64]` | Atomically binds a managed display to active workspace ID. |
| `0x2C` | 44 | `SLSTransactionSetSpaceReveal` | `[spaceID: packed64] [flags: u32]` | Controls space presentation flags during Mission Control reveals. |
| `0x8C` | 140 | `SLSTransactionSetWindowTrustedForObscuring` | `[wid: u32] [isTrusted: u8]` | Sets window obscuration trust bit atomically within `SLSTransactionCommit` (Client VA `0x18274A7E8`, Server VA `0x182A65EB0`). Permitted to obscure underlying surfaces without security penalty or redrawing stalls. |
| `0x8E` | 142 | `SLSTransactionSetWindowTouchCornerResizeRegion` | `[wid: u32] [regionHandle: packed64]` | Attaches `CFSTR("kPkgCornerTouchResizeRegion")` to CGXWindow and triggers `_PKGEventsWindowRegionsDidChange` for hardware-accelerated direct-touch corner resize hit-testing (Client VA `0x182746194`, Server VA `0x182A660B0`). |

---

## 5. Window Geometry, Surface Transforms, and Coordinate Math

### 5.1 The Three Coordinate Spaces

Window management on macOS involves three distinct geometric spaces:

```
1. Global Display Space (Screen Points)
   Origin (0,0) at primary display top-left. Secondary displays extend in positive or negative coordinates.
   ┌────────────────────────────────────────────────────────┐
   │ Screen Space (x_s, y_s)                                │
   │                                                        │
   │         ┌──────────────────────┐                       │
   │         │ Target Window        │                       │
   │         │ Nominal Frame        │                       │
   │         │ (fx, fy, fw, fh)     │                       │
   │         │                      │                       │
   │         └──────────────────────┘                       │
   └────────────────────────────────────────────────────────┘

2. Presented / Visual Rect Space
   The animated on-screen geometry: (vx, vy, vw, vh).
   May be scaled or translated during gestures and animations.

3. Backing Surface Buffer Space (Pixels / Local Points)
   Origin (0,0) at top-left of window's IOSurface.
   Surface Dimensions: (pw, ph).
```

### 5.2 Mathematical Formulation: Absolute Semantics

In CoreGraphics row-vector convention, point transformation is evaluated as:
$$P' = P \cdot M = \begin{bmatrix} x & y & 1 \end{bmatrix} \begin{bmatrix} a & b & 0 \\ c & d & 0 \\ tx & ty & 1 \end{bmatrix} = \begin{bmatrix} a x + c y + tx, & b x + d y + ty, & 1 \end{bmatrix}$$

WindowServer's hardware compositor operates under **Absolute Screen-to-Surface Semantics** ($T \times S$):
The matrix maps global display coordinates $(x_s, y_s)$ to window-local backing store coordinates $(u, v)$:
$$u = (x_s - vx) \cdot s_x = x_s \cdot s_x - vx \cdot s_x$$
$$v = (y_s - vy) \cdot s_y = y_s \cdot s_y - vy \cdot s_y$$

Where the scale factors represent surface pixels per screen point:
$$s_x = \frac{pw}{vw}, \quad s_y = \frac{ph}{vh}$$

Matrix Formulation:
$$M_{\text{absolute}} = \text{Translation}(-vx, -vy) \times \text{Scale}(s_x, s_y)$$

$$\begin{bmatrix} a & b \\ c & d \\ tx & ty \end{bmatrix} = \begin{bmatrix} s_x & 0 \\ 0 & s_y \\ -vx \cdot s_x & -vy \cdot s_y \end{bmatrix}$$

### 5.3 Proof of the Resting Transform Invariant

**Theorem**: Under Absolute Screen-to-Surface Semantics, for any window located at nominal frame $(fx, fy, fw, fh)$ where $(fx, fy) \neq (0, 0)$, the resting transform is **strictly non-identity**:
$$\text{RestingTransform} = \text{Translation}(-fx, -fy) \neq \mathbf{I}$$

**Proof**:
1. At rest, the presented visual frame matches the physical frame: $(vx, vy) = (fx, fy)$ and $(vw, vh) = (pw, ph)$.
2. Therefore, scale factors $s_x = 1.0$ and $s_y = 1.0$.
3. Substituting into the matrix equation:
   $$tx = -fx \cdot 1.0 = -fx$$
   $$ty = -fy \cdot 1.0 = -fy$$
   $$a = 1.0, \quad d = 1.0, \quad b = 0.0, \quad c = 0.0$$
4. Testing window origin $(fx, fy)$:
   $$u = fx \cdot 1.0 - fx = 0$$
   $$v = fy \cdot 1.0 - fy = 0$$
   The top-left corner of the window in global display space maps correctly to the $(0, 0)$ origin of the window's backing IOSurface.
5. Testing far corner $(fx + fw, fy + fh)$:
   $$u = (fx + fw) \cdot 1.0 - fx = fw$$
   $$v = (fy + fh) \cdot 1.0 - fy = fh$$
   The bottom-right corner maps to $(fw, fh)$.
6. **Contradiction of Identity**:
   If client code instead commits the identity matrix $\mathbf{I}$ ($tx = 0, ty = 0$):
   $$u = fx \cdot 1.0 + 0 = fx \neq 0$$
   $$v = fy \cdot 1.0 + 0 = fy \neq 0$$
   The WindowServer compositor maps display coordinates $(fx, fy)$ into local surface coordinate $(fx, fy)$, displacing the surface by $(fx, fy)$ pixels and causing the window to jump to the top-left of the screen.
   **Q.E.D.**

### 5.4 Mathematical Invariants & Safety Bounds

To ensure numerical stability and invertibility under IEEE-754 floating-point operations:
1. **Dimension Clamping**: Dimensions must satisfy $\text{width} \ge 0.001$, $\text{height} \ge 0.001$.
2. **Scale Clamping**: Scale factors must satisfy $s_x, s_y \in [0.001, 1000.0]$.
3. **Determinant Regularization**: $\det(M) = ad - bc \ge 10^{-6}$. If degenerate, scale diagonal entries are clamped to positive lower bounds.

---

## 6. Layer Ordering & Window Level Hierarchy

Z-ordering in WindowServer is partitioned across distinct window level tiers. `SLSTransactionSetWindowSystemLevel` assigns a window to any tier:

| Level Constant | Value (Hex / Dec) | Description |
|---|---|---|
| `kCGDesktopWindowLevel` | `0x80000018` / `-2147483624` | Lowest level; behind all desktop icons and wallpaper surfaces. |
| `kCGDesktopIconWindowLevel` | `0x8000002c` / `-2147483604` | Desktop file and folder icons. |
| `kCGBackstopMenuLevel` | `-20` | Menu bar backdrop shield. |
| `kCGNormalWindowLevel` | `0` | Standard application windows (tiled and floating). |
| `kCGFloatingWindowLevel` | `3` | Floating panels and toolbars (`NSPanel.level = .floating`). |
| `kCGTornOffMenuWindowLevel` | `3` | Detached menus. |
| `kCGModalPanelWindowLevel` | `8` | Modal alert dialogs and app sheets. |
| `kCGUtilityWindowLevel` | `19` | Inspector panels. |
| `kCGDockWindowLevel` | `20` | macOS Dock surface and OmniBlack status/border overlays. |
| `kCGMainMenuWindowLevel` | `24` | Global top menu bar. |
| `kCGStatusWindowLevel` | `25` | Menu extra status items (right side of menu bar). |
| `kCGPopUpMenuWindowLevel` | `101` | Contextual menus and dropdown popups. |
| `kCGOverlayWindowLevel` | `102` | On-screen display (OSD) overlays (volume/brightness). |
| `kCGHelpWindowLevel` | `200` | Tooltips and help balloons. |
| `kCGDraggingWindowLevel` | `500` | Drag-and-drop ghost image overlays. |
| `kCGScreenSaverWindowLevel`| `1000` | Screen saver window. |
| `kCGShieldWindowLevel` | `2147483600` | Screen Time shield overlays and display blackout curtains. |
| `kCGCursorWindowLevel` | `2147483630` | Hardware mouse cursor layer. |

Ordering within a level tier:
- `SLSTransactionOrderWindow(txn, wid, 1, 0)`: Raises `wid` to top of its tier.
- `SLSTransactionOrderWindow(txn, wid, -1, 0)`: Lowers `wid` to bottom of its tier.
- `SLSTransactionOrderWindow(txn, wid, 1, relWid)`: Places `wid` directly above `relWid`.
- `SLSTransactionOrderWindow(txn, wid, -1, relWid)`: Places `wid` directly below `relWid`.
- `SLSTransactionOrderWindow(txn, wid, 0, 0)`: Orders `wid` out of the display tree.

---

## 7. Critical ABI Rules & Calling Conventions

1. **`CGAffineTransform` Pointer Rule**:
   `SLSTransactionSetWindowTransform` accepts `const CGAffineTransform *`.
   Passing `CGAffineTransform` by value spills across registers `q0..q2` and triggers `SIGSEGV` in `_sigtramp` (`SLSTransactionSetWindowTransform+184`).
2. **Transaction Ownership**:
   `SLSTransactionCreate` returns a retained `CFTypeRef`. If `SLSTransactionCommit` succeeds or fails, the caller is responsible for releasing the reference via `CFRelease` (or `Unmanaged.fromOpaque(ptr).release()`).
3. **Synchronous Delivery**:
   Setting `synchronous = 1` causes the caller to block via Mach RPC until the display compositor swaps buffers at the VBlank boundary. Setting `synchronous = 0` queues the byte stream asynchronously, returning in sub-microsecond time.
4. **`SLSTransactionSetWindowTransform` 5-Argument Signature**:
   Requires exactly 5 parameters: `void *transaction`, `uint32_t wid`, `uint32_t flags`, `int32_t reserved`, `const CGAffineTransform *matrix`. Flags govern scale anchoring and coordinate normalization.
5. **`SLSTransactionSetWindowTransform3D` 3-Argument Signature**:
   Requires exactly 3 parameters: `void *transaction`, `uint32_t wid`, `const void *transform3D` (16-element 128-byte CATransform3D matrix). Disassembly confirms it serializes under Opcode `0x88` directly to WindowServer compositor without AppKit CALayer wrapping.
6. **`SLSWindowQueryCreate` Single Allocator Argument**:
   Takes exactly 1 parameter: `CFAllocatorRef allocator` (`kCFAllocatorDefault` or `NULL`). Passing multiple arguments corrupts the caller stack frame.
7. **`SLSWindowQuerySetValue` PAC Trap (VA `0x182B14CC4`)**:
   Disassembly at `0x182B14CC4` confirms `blraa x9, x8` executes on unauthenticated shared cache function pointers, causing immediate `SIGBUS 138` crashes. Filtering window queries through key-value filters is permanently deprecated; client code must run unfiltered `SLSWindowQueryRun` and iterate results using `SLSWindowIterator` (`SLSWindowIteratorGetWindowID`, `SLSWindowIteratorGetTags`, `SLSWindowIteratorGetResolvedCornerRadii`).
8. **Cleansed Window Description Array and Dictionary Copies**:
   - `_SLSWindowDescriptionDictionaryCreateCleansedCopy` (with fallback `_SLSWindowDescriptionCreateCleansedCopyStrippingRestrictedValues`): Sanitizes individual window dictionaries by stripping restricted property keys.
   - `_SLSWindowDescriptionArrayCreateCleansedCopy` (with fallback `_SLSWindowDescriptionArrayCreateCleansedCopyStrippingDefaultUncapturable`): Sanitizes arrays produced by `CGWindowListCreateDescriptionFromArray` without triggering entitlement traps.
9. **Direct-Touch Corner Resize Hit-Testing (Opcode `0x8E`)**:
   Attaches a hardware region directly to the `CGXWindow` (`kPkgCornerTouchResizeRegion`) and triggers `_PKGEventsWindowRegionsDidChange`. This permits hardware-accelerated corner resize hit-testing directly inside the WindowServer kernel thread, bypassing window client event loop lag.
10. **Atomic Window Obscuration Trust (Opcode `0x8C`)**:
    Sets the window obscuration bit atomically in `SLSTransactionCommit`. Trusted windows are exempt from obscuration security throttling, enabling high-performance hardware borders and desktop shell bars to composite seamlessly across all spaces.
11. **`SLSCopyLegacyCursorData` Struct Return ABI**:
    Disassembly confirms `SLSCopyLegacyCursorData` returns a 48-byte `SLSLegacyCursorData` structure by value via the ARM64 indirect result register `x8` (`stp q0, q0, [x8]; str xzr, [x8, #32]`). Declaring it as returning a pointer (`CFTypeRef`) fails to allocate stack storage or bind `x8`, causing arbitrary memory overwrite.
12. **`SLSGetCornerTouchResizeRegionLegacy` Calling Convention**:
    Takes exactly 1 argument: `uint32_t wid` in `w0`, returning the `CFTypeRef` region pointer directly in `x0` (`_ZL17get_window_regionjPK10__CFStringPP15CGSRegionObject`). It does NOT accept a connection ID `cid` or an out-pointer parameter.
