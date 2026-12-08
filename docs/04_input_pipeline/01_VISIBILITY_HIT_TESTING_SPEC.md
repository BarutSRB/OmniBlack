# Compositor Responsibility 4: Visibility, Occlusion Culling & Spatial Hit Testing

**Subsystems**: `WindowServer` Spatial Hit Engine, `SkyLight.framework`, `QuartzCore.framework`  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary

Visibility and spatial hit testing determine which window receives hardware input events (pointer clicks, scrolls, hover packets) and which pixels must be composited onto the physical display. 

In macOS, hit testing is not delegated to client applications. Instead, `WindowServer` maintains an authoritative server-side scene graph and spatial index:
1. Hardware mouse coordinates $(x, y)$ are evaluated top-down through the window stacking hierarchy.
2. Windows are evaluated against active space membership, display bounds, tag masks (`kCGSIgnoreForEventsTagBit`), and custom polygonal event shape regions (`SLSSetWindowEventShape`).
3. Occlusion culling algorithms analyze opaque sub-regions, skipping obscured pixels in the Metal fragment shader to conserve GPU memory bandwidth.
4. Security-sensitive overlays (status bars, custom borders) assert the Obscuration Trust Bit (Opcode `0x8C`) to avoid throttling background application frame rates.

This specification details:
- The top-down spatial scene graph traversal algorithm.
- Wire format and disassembly analysis of `_XFindWindow` (MIG 30014 / `SLSFindWindowAndOwner`).
- Window occlusion culling and opaque region geometry calculation.
- Visibility state flags (`kCGWindowIsOnscreen`, tag bits).
- Obscuration trust bit mechanics (`SLSTransactionSetWindowTrustedForObscuring`).

---

## 2. Server-Side Spatial Hit-Testing Engine

When a hardware pointer packet arrives, WindowServer executes a top-down spatial intersection pass:

```
Screen Point (x, y)
       │
       ▼
Check Global Display Geometry: SLSGetDisplayBounds(did)
       │
       ▼
Traverse Stacking Hierarchy in Descending Priority Tier Order:
(Shield -> LockScreen -> Overlay -> Status -> MainMenu -> Floating -> Normal -> Desktop)
       │
       ▼ For each CGXWindow in current tier (frontmost to rearmost):
┌────────────────────────────────────────────────────────────────────────┐
│ 1. Is window mapped to the active Space? (SLSSpaceGetType)             │
│    - If NO ──► Skip to next window                                     │
│                                                                        │
│ 2. Does (x, y) lie within the Window Presentation Quad?                │
│    - Evaluates: [x, y, 1] * T_window_inverse                           │
│    - If outside bounds [0, 0, fw, fh] ──► Skip to next window          │
│                                                                        │
│ 3. Does window hold kCGSIgnoreForEventsTagBit (0x00002000)?            │
│    - If YES ──► Pass through (click transparent; evaluate below)       │
│                                                                        │
│ 4. Test Event Shape Region (SLSSetWindowEventShape / CGSRegionRef):    │
│    - If point falls within transparent hole ──► Pass through           │
│    - If point falls within solid shape ──► HIT FOUND!                  │
└────────────────────────────────────────────────────────────────────────┘
       │
       ▼
HIT FOUND: Returns (CGSWindowID wid, CGSConnectionID ownerCID, CGPoint localPoint)
Dispatch event packet directly to owner's Mach event port: CGSGetEventPort(ownerCID)
```

---

## 3. Disassembly & Wire Format of `_XFindWindow` (MIG 30014)

The low-level C API `SLSFindWindowAndOwner` dispatches to Mach MIG routine `30014` in Subsystem 30000 (`_CGXCGXServices_subsystem`).

### 3.1 Request & Reply Wire Layouts

```c
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t head;             /* 24 bytes: msgh_id = 30014 */
    NDR_record_t      ndr;              /*  8 bytes */
    uint32_t          target_space;     /*  4 bytes: 0 = current active space */
    uint32_t          search_flags;     /*  4 bytes: hit testing options */
    float             point_x;          /*  4 bytes: global desktop X coordinate */
    float             point_y;          /*  4 bytes: global desktop Y coordinate */
    uint32_t          reserved;         /*  4 bytes */
    uint64_t          reserved64;       /*  8 bytes */
} CGXFindWindowRequest;                 /* Total Size: 56 bytes */

typedef struct {
    mach_msg_header_t head;             /* 24 bytes: msgh_id = 30114 */
    NDR_record_t      ndr;              /*  8 bytes */
    kern_return_t     status;           /*  4 bytes: 0 = KERN_SUCCESS */
    uint32_t          hit_wid;          /*  4 bytes: CGSWindowID of hit window */
    int32_t           owner_cid;        /*  4 bytes: CGSConnectionID of owner */
    float             local_x;          /*  4 bytes: hit point X in local window coordinates */
    float             local_y;          /*  4 bytes: hit point Y in local window coordinates */
    uint32_t          hit_tags;         /*  4 bytes: window attribute tag flags */
} CGXFindWindowReply;                   /* Total Size: 60 bytes */
#pragma pack(pop)
```

### 3.2 C Function Prototype (`SkyLight.framework`)
```c
CGError SLSFindWindowAndOwner(
    int32_t cid,
    uint32_t targetSpace,
    uint32_t searchFlags,
    const CGPoint *point,
    CGPoint *outWindowLocalPoint,
    uint32_t *outWindowID,
    int32_t *outOwnerCID
);
```

- If no application window is hit, `status` returns `0`, `hit_wid` returns `0`, and `owner_cid` returns WindowServer’s own connection ID (`0x103`), indicating the click hit the desktop background.

---

## 4. Window Occlusion Culling & GPU Fill-Rate Optimization

WindowServer’s Metal compositor maintains real-time occlusion geometry to minimize fragment shader execution on Apple Silicon GPU cores.

### 4.1 Occlusion Region Compilation
For every window in the scene graph:
1. `_CARenderContextCopyOpaqueRegion`: Extracts the union of fully opaque rectangular bounds within the window’s layer tree.
2. `_CARenderContextCopyBoundsRegion`: Extracts the complete enclosing silhouette.
3. **Occlusion Accumulator**:
   - The compositor traverses windows from front to back.
   - For window $W_i$, its visible region is computed as:
     $$\mathbf{R}_{\text{visible}}(W_i) = \mathbf{R}_{\text{bounds}}(W_i) \setminus \bigcup_{j < i} \mathbf{R}_{\text{opaque}}(W_j)$$
   - If $\mathbf{R}_{\text{visible}}(W_i) = \emptyset$, window $W_i$ is completely occluded. WindowServer marks its draw pass as culled and skips binding its `IOSurface` texture entirely.

---

## 5. Visibility State Flags & Event Pass-Through

WindowServer tracks window visibility through a combination of 64-bit tag words and dynamic state bits:

### 5.1 Authoritative Visibility Bitmasks

| Tag Bit Constant | Hex Mask | Meaning & Impact on Compositor |
|---|---|---|
| `kCGSWindowTagSticky` | `0x0000000000000001ULL` | Window is visible across all virtual desktop spaces. |
| `kCGSWindowTagTransparent` | `0x0000000000000200ULL` | Surface contains alpha transparency; excluded from opaque occlusion culling. |
| `kCGSWindowTagNoShadow` | `0x0000000000000100ULL` | Disables hardware drop shadow generation. |
| `kCGSIgnoreForEventsTagBit` | `0x0000000000002000ULL` | **Click-Through / Pass-Through**. Window is visually rendered but completely invisible to spatial hit testing. Clicks pass to windows below. |
| `kCGSWindowTagStageManagerExclude`| `0x0000020000000000ULL` | Excludes window from Stage Manager grouping sets. |

### 5.2 Arbitrary Shape Masking (`SLSSetWindowEventShape`)
Applications can carve arbitrary transparent holes or complex non-rectangular borders by binding a `CGSRegionRef`:
```c
CGSRegionRef hitRegion = CGSNewRegionWithRect(&activeRect);
SLSSetWindowEventShape(cid, wid, 0.0, 0.0, hitRegion);
CFRelease(hitRegion);
```
Pointer clicks striking outside `hitRegion` pass directly to underlying windows, even if the point falls inside the window's nominal rectangular bounds.

---

## 6. The Obscuration Trust Bit (`SLSTransactionSetWindowTrustedForObscuring`, Opcode `0x8C`)

To prevent malicious overlays from intercepting sensitive UI (e.g. clickjacking or phishing over system password dialogs), WindowServer monitors foreign windows positioned above target surfaces.

### 6.1 Security Throttling Defense
If an untrusted window obscures a native security prompt or high-priority view:
1. WindowServer throttles the underlying application's draw loop.
2. The obscured view may freeze or fail to register input.

### 6.2 Bypassing Throttling for Compositor Overlays
OmniBlack renders hardware borders, status bars, and floating indicator panels directly adjacent to or over foreign windows. To prevent these decorations from triggering security throttling:
```c
SLSTransactionSetWindowTrustedForObscuring(txn, wid, true);
```
- **Opcode**: `0x8C` (`140`).
- **Wire Payload**: `[wid: uint32_t] [isTrusted: uint8_t] [padding: uint8_t * 3]`.
- **Compositor Execution**: WindowServer flags the `CGXWindow` record with the trusted obscuration attribute. The window is permitted to composite above other processes without incurring redraw throttling or security stalls. Requires Universal Ownership (`com.apple.private.skylight.universal-owner`).
