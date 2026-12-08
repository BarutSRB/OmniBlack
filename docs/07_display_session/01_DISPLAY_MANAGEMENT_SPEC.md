# Compositor Responsibility 9: Display Engine, HiDPI Modes & Topology Persistence

**Subsystems**: `CoreDisplay.framework`, `SkyLight.framework` (`_WSXServicesRelocated_subsystem`), IOKit Graphics  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary

Display management in macOS bridges the hardware GPU display scanout controllers with the compositor’s virtual scene graph. A display server replacement must enumerate physical display modes, calculate HiDPI scaling factors, synchronize with ProMotion 120Hz refresh rates, and persist multi-monitor desktop arrangements across hardware disconnects and reboots.

This specification details:
1. **Display Mode Enumeration & Introspection**: Discovery of hardware display modes via `SLDisplayCopyAllDisplayModes` and extraction of attributes (logical points, raster pixels, pixel density, refresh rates).
2. **HiDPI Scaling & Backing Store Resolution**: Logical coordinate mapping and dynamic resolution overrides via MIG routine 32065 (`_XSetWindowBackingStoreOverrideResolution`).
3. **Hardware Refresh Rate Negotiation & ProMotion/VRR**: Timing query structures (`RefreshTiming`, MIG 33023) and Variable Refresh Rate (VRR) introspection.
4. **Multi-Monitor Configuration & Persistence**: Atomic display reconfiguration transactions (`SLSBeginDisplayConfiguration` -> `SLSConfigureDisplayOrigin` -> `SLSCompleteDisplayConfiguration` / MIG 33009).
5. **Deterministic Hardware Identity Matching**: Generating composite hardware keys (`VendorID:ProductID:SerialNumber:UUID`) to preserve display layouts across cable re-plugs and port swaps.

---

## 2. Display Mode Enumeration & Attribute Extraction

In `SkyLight.framework`, display mode capabilities are exposed through opaque `SLDisplayModeRef` handles:

```c
CFArrayRef SLDisplayCopyAllDisplayModes(CGDirectDisplayID did);
```

### 2.1 Mode Attribute Extraction Functions

| Function Name | Return Type | Description |
|---|---|---|
| `SLDisplayModeGetWidth(mode)` | `int32_t` | Logical desktop width in points (e.g. 1512). |
| `SLDisplayModeGetHeight(mode)` | `int32_t` | Logical desktop height in points (e.g. 982). |
| `SLDisplayModeGetPixelWidth(mode)` | `int32_t` | Physical raster framebuffer width (e.g. 3024). |
| `SLDisplayModeGetPixelHeight(mode)` | `int32_t` | Physical raster framebuffer height (e.g. 1964). |
| `SLDisplayModeGetPixelDensity(mode)` | `double` | Pixel scaling factor: `1.0` (standard) or `2.0` (Retina HiDPI). |
| `SLDisplayModeGetRefreshRate(mode)` | `double` | Display refresh rate in Hertz (e.g. `60.0`, `120.0`). |
| `SLDisplayModeGetIODisplayModeID(mode)`| `int32_t` | Kernel driver mode index. |
| `SLDisplayModeGetIOFlags(mode)` | `uint32_t` | Hardware capability flags (safe, default, stretched). |
| `SLDisplayModeIsUsableForDesktopGUI(mode)`| `bool` | Filters out non-GUI video scanout modes. |

---

## 3. HiDPI Scaling & Resolution Override

macOS decouples logical UI point geometry from physical hardware pixels:

$$\text{Framebuffer Pixels} = \text{Logical Points} \times \text{Pixel Density}$$

### 3.1 Mixed-DPI Windows & Backing Store Overrides (MIG 32065)
When a window spans across a Retina (2x) display and an external non-Retina (1x) display:
- Default behavior: WindowServer rasterizes at the primary display’s scale factor and downsamples on the secondary display.
- **Dynamic HiDPI Override (`_XSetWindowBackingStoreOverrideResolution`, MIG 32065)**:
  * Allows the compositor to force a specific scale factor (e.g. 2.0) on a per-window basis, guaranteeing crisp rendering regardless of display assignment.

---

## 4. Hardware Refresh Timing & ProMotion / VRR Negotiation

Apple Silicon displays support ProMotion (10Hz–120Hz dynamic refresh) and Variable Refresh Rate (VRR / Adaptive Sync).

### 4.1 Refresh Timing Query (MIG 33023)
The low-level C API `SLSDisplayGetRefreshTiming` dispatches to Mach MIG routine `33023` in Subsystem 33000 (`_WSXServicesRelocated_subsystem`):

```c
typedef struct {
    double   period;      /* 8 bytes: Frame interval in seconds (0.008333s for 120Hz) */
    uint32_t hostTime;    /* 4 bytes: Host timebase sync marker */
    uint32_t rate;        /* 4 bytes: Nominal integer refresh rate (e.g. 120, 60) */
    uint32_t reserved;    /* 4 bytes */
} RefreshTiming;

CGError SLSDisplayGetRefreshTiming(CGDirectDisplayID did, RefreshTiming *outTiming);
```

### 4.2 ProMotion & VRR Introspection Functions
- `SLSIsDisplayModeVRR(SLDisplayModeRef mode) -> bool`: Returns `true` if display supports adaptive sync.
- `SLSIsDisplayModeProMotion(SLDisplayModeRef mode) -> bool`: Returns `true` if display hardware is Apple ProMotion capable.
- `SLSGetDisplayModeMinRefreshRate(SLDisplayModeRef mode) -> double`: Queries the minimum idle refresh floor (e.g. 24.0Hz or 48.0Hz).

---

## 5. Multi-Monitor Configuration Transactions (`CGSDisplayConfigRef`)

Modifying multi-monitor arrangements requires atomic batching to prevent transient video glitches:

```
                      [ SLSBeginDisplayConfiguration(&configRef) ]
                                          │
                                          ├─► Allocates transaction record (magic 0xbeefcafe)
                                          │
                      [ SLSConfigureDisplayOrigin(configRef, did, x, y) ]
                                          │
                                          ├─► Sets display origin in unified virtual desktop space
                                          │
                      [ SLSCompleteDisplayConfiguration(configRef, option) ]
                                          │
                                          ▼ MIG 33009 (_XCompleteDisplayConfiguration)
                                  WindowServer Process
                                          │
                                          ├─► Validates new desktop bounding envelope
                                          ├─► Re-maps GPU scanout framebuffers
                                          ├─► Re-associates virtual spaces
                                          └─► Broadcasts kCGDisplayReconfigurationNotification
```

### 5.1 Configuration Options
- `kCGConfigureForSession` (`1`): Applies arrangement temporarily for the current login session only.
- `kCGConfigurePermanently` (`2`): Persists arrangement to NVRAM / user preferences via MIG 32008 (`_XSavePerUserConfigurationData`).

---

## 6. Deterministic Hardware Identity Matching

Display IDs (`CGDirectDisplayID`) are dynamic integers assigned at boot. If cables are reconnected to different Thunderbolt ports, display IDs can swap, breaking saved window positions.

### 6.1 Composite Hardware Identity Key
OmniBlack synthesizes an immutable, persistent composite hardware key for each display:

$$\text{HardwareKey} = \text{VendorID} : \text{ProductID} : \text{SerialNumber} : \text{UUID}$$

#### Key Extraction Call Sequence:
1. `SLSCopyDisplayUUID(did, &uuidRef)`: Retrieves persistent display UUID.
2. `SLSCopyDisplayInfoDictionary(did)` (MIG 29030 / 33027): Reads raw EDID characteristics:
   - `DisplayVendorID` (e.g. `0x0610` for Apple)
   - `DisplayProductID` (e.g. `0x9234` for Studio Display)
   - `DisplaySerialNumber` (Unique hardware serial number)

### 6.2 Global Topology Signature
To match a saved multi-monitor profile:
```swift
let topologyKey = displays
    .map { $0.hardwareKey }
    .sorted()
    .joined(separator: "|")
```
When a display is plugged in or awakened from sleep, OmniBlack calculates `topologyKey`, resolves the corresponding workspace layout profile from disk, and applies the arrangement atomically via `SLSCompleteDisplayConfiguration`.
