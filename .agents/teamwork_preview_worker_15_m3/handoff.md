# Handoff Report — Milestone M3: R5 Display Persistence & R7 Shell Surfaces / Exclusive Struts

**Agent**: `teamwork_preview_worker_15_m3`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_m3`  
**Date**: 2026-09-23  

---

## 1. Observation

### 1.1 Source & Header Files Created/Modified
1. `Sources/OmniBridge/include/OmniBridge.h`:
   - Corrected `OmniBridge_CopyDisplayUUID` signature from `(int32_t, CFStringRef)` to `(CGDirectDisplayID did, CFUUIDRef _Nullable * _Nullable outUUID) -> CGError`.
   - Added definitions and declarations for:
     - `typedef void * CGSDisplayConfigRef;`
     - `typedef int32_t CGSConnectionID;`
     - `CGError OmniBridge_CopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef _Nullable * _Nullable outUUID);`
     - `CFDictionaryRef _Nullable OmniBridge_CopyDisplayInfoDictionary(CGDirectDisplayID did);`
     - `CGError OmniBridge_BeginDisplayConfiguration(CGSDisplayConfigRef _Nullable * _Nonnull outConfig);`
     - `CGError OmniBridge_ConfigureDisplayOrigin(CGSDisplayConfigRef _Nonnull config, CGDirectDisplayID did, int32_t x, int32_t y);`
     - `CGError OmniBridge_CompleteDisplayConfiguration(CGSDisplayConfigRef _Nonnull config, uint32_t option);`
     - `CGError OmniBridge_CancelDisplayConfiguration(CGSDisplayConfigRef _Nonnull config);`
     - `CGError OmniBridge_RestorePermanentDisplayConfiguration(void);`
     - `CGFloat OmniBridge_GetDisplayMenubarHeight(CGDirectDisplayID did);`
     - `CGError OmniBridge_SetDockRectWithReason(int32_t cid, CGRect rect, int32_t reason);`
     - `DockBridge_GetDisplayMenubarHeight` and `DockBridge_SetDockRectWithReason` aliases.

2. `Sources/OmniBridge/OmniBridge.c`:
   - Implemented dynamic symbol resolution (`dlsym(RTLD_DEFAULT, ...)`) for `SLSCopyDisplayUUID`, `SLSCopyDisplayInfoDictionary`, `SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`, `SLSCompleteDisplayConfiguration` (MIG 33009), `SLSCancelDisplayConfiguration`, `SLRestorePermanentDisplayConfiguration`, `SLSGetDisplayMenubarHeight`, and `SLSSetDockRectWithReason` (MIG 30246).
   - Added robust fallbacks using CoreGraphics public equivalents when available (e.g. `CGDisplayCreateUUIDFromDisplayID`, `CGBeginDisplayConfiguration`, `CGConfigureDisplayOrigin`, `CGCompleteDisplayConfiguration`, `CGCancelDisplayConfiguration`, `CGRestorePermanentDisplayConfiguration`).
   - Implemented `OmniBridge_GetDisplayMenubarHeight` resolving `SLSGetDisplayMenubarHeight(did, &height)` which returns hardware menubar height (e.g. 30pt on macOS 27) with fallback to 25.0pt.
   - Implemented `OmniBridge_SetDockRectWithReason` conforming to macOS arm64 register calling convention for MIG 30246 (`cid` in x0, `reason` in x1, `rect` in v0..v3).

3. `Sources/OmniCore/DisplayConfigurationManager.swift`:
   - Implemented `DisplayIdentity`:
     - Fields: `uuid`, `vendorID`, `productID`, `serialNumber`, `modelName`, `pixelWidth`, `pixelHeight`.
     - `hardwareKey`: `"\(vendorID):\(productID):\(serialNumber):\(uuid)"`.
     - Factory: `DisplayIdentity.current(for: CGDirectDisplayID) -> DisplayIdentity`.
     - Conformance: `Hashable`, `Codable`, `Sendable`.
   - Implemented `DisplayArrangementEntry`:
     - Fields: `identity: DisplayIdentity`, `origin: CGPoint`.
     - Conformance: `Hashable`, `Codable`, `Sendable`.
   - Implemented `DisplayProfile`:
     - Fields: `name: String`, `entries: [DisplayArrangementEntry]`.
     - Computed property: `topologyKey -> String` (sorted join of member hardware keys).
     - Conformance: `Hashable`, `Codable`, `Sendable`.
   - Implemented `DisplayConfigurationManager`:
     - In-memory cache + disk JSON persistence at `~/Library/Application Support/OmniBlack/display_profiles.json` (or custom configured URL).
     - Methods: `saveProfile(_:)`, `loadProfile(for:)`, `loadProfile(forHardwareKeys:)`, `allProfiles()`, `clearProfiles()`.
     - Arrangement API: `arrangeDisplays(_:permanent:) -> Bool` wrapping `SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`, and `SLSCompleteDisplayConfiguration` with atomic rollback on failure.
     - Reconfiguration callback: `startObservingReconfigurations(onChange:)` using `CGDisplayRegisterReconfigurationCallback` and `NSApplication.didChangeScreenParametersNotification`, automatically matching current topology and applying saved profiles.

4. `Sources/OmniCore/LayerShellManager.swift`:
   - Implemented `ExclusiveStruts`:
     - Insets: `top`, `bottom`, `left`, `right` (clamped to `>= 0`).
     - Computed: `isEmpty`.
     - Methods: `apply(to rect: CGRect) -> CGRect`, `union(_ other: ExclusiveStruts) -> ExclusiveStruts`.
     - Conformance: `Hashable`, `Codable`, `Sendable`.
   - Implemented `ShellLayer`:
     - Cases: `.background`, `.bottom`, `.top`, `.overlay`.
     - Window level mapping: `.background -> -2147483603`, `.bottom -> 0`, `.top -> 25`, `.overlay -> 102`.
   - Implemented `LayerSurface`:
     - Surface registration record tracking `surfaceID`, `displayID`, `layer`, `struts`, `exclusive`.
   - Implemented `LayerShellManager`:
     - Surface registration/unregistration API: `registerSurface(_:)`, `unregisterSurface(surfaceID:)`.
     - Manual display struts registration: `setDisplayStruts(_:for:)`.
     - Strut aggregation: `aggregateStruts(for: CGDirectDisplayID) -> ExclusiveStruts`.
     - Usable area computation: `usableArea(for:withStruts:)` (both static and instance methods).
     - WindowServer dock reservation: `publishReservedScreenArea(displayBounds:struts:cid:reason:)` executing `OmniBridge_SetDockRectWithReason(cid, dockRect, reason)`.

5. `Sources/OmniCore/LiveWindowManager.swift`:
   - Added `layerShellManager: LayerShellManager` and `displayConfigurationManager: DisplayConfigurationManager` actor properties.
   - Updated `calculateUsableTilingArea(for:displayID:struts:)` to incorporate dynamic hardware menubar height (`OmniBridge_GetDisplayMenubarHeight(did)`) and subtract 4-edge struts via `LayerShellManager.usableArea`.
   - Updated `refreshDisplayGeometries()`:
     - Aggregates struts for each active display.
     - Computes usable area using dynamic menubar height + struts.
     - Publishes reserved dock rect to WindowServer via `publishReservedScreenArea` when `connection.connectionID > 0`.

6. `Sources/OmniCore/NiriLayoutEngine.swift`:
   - Updated `calculateUsableTilingArea(for:displayID:struts:)` to evaluate dynamic menubar height via `OmniBridge_GetDisplayMenubarHeight(did)` and subtract 4-edge `ExclusiveStruts`.

7. `Tests/OmniCoreTests/DisplayArrangementAndStrutsTests.swift`:
   - 21 comprehensive unit & integration tests covering R5 and R7 functionality.

### 1.2 Verification Command Outputs
- `swift test --filter DisplayArrangementAndStrutsTests`:
```
✔ Test "ExclusiveStruts applies insets accurately to display bounds" passed after 0.001 seconds.
✔ Test "ExclusiveStruts initializes with sanitized non-negative margins" passed after 0.001 seconds.
✔ Test "arrangeDisplays with empty input succeeds safely" passed after 0.001 seconds.
✔ Test "DisplayIdentity adheres to Hashable and Equatable contracts" passed after 0.001 seconds.
✔ Test "LayerShellManager manages surface registrations and aggregates struts" passed after 0.001 seconds.
✔ Test "ShellLayer maps accurately to WindowServer system window levels" passed after 0.001 seconds.
✔ Test "DisplayIdentity creates valid composite hardware keys" passed after 0.001 seconds.
✔ Test "DisplayProfile generates deterministic sorted topology keys" passed after 0.001 seconds.
✔ Test "DisplayIdentity survives JSON Codable roundtrip cleanly" passed after 0.001 seconds.
✔ Test "ExclusiveStruts union takes per-edge maximums" passed after 0.001 seconds.
✔ Test "DisplayConfigurationManager saves, loads, and clears profiles in memory" passed after 0.001 seconds.
✔ Test "DisplayConfigurationManager serializes and deserializes profiles to disk" passed after 0.001 seconds.
✔ Test "NiriLayoutEngine incorporates struts and dynamic menubar height into usable area" passed after 0.025 seconds.
✔ Test "LiveWindowManager incorporates struts and dynamic menubar height into usable area" passed after 0.025 seconds.
✔ Test "OmniBridge_GetDisplayMenubarHeight returns positive hardware height" passed after 0.025 seconds.
✔ Test "DisplayConfigurationManager observation lifecycle attaches and detaches cleanly" passed after 0.025 seconds.
✔ Test "LayerShellManager publishes reserved screen area via SLSSetDockRectWithReason" passed after 0.030 seconds.
✔ Test "DisplayIdentity queries live system displays via SkyLight bindings" passed after 0.031 seconds.
✔ Test "restorePermanentDisplayConfiguration executes without crash" passed after 0.035 seconds.
✔ Test "LiveWindowManager refreshDisplayGeometries synchronizes with LayerShellManager" passed after 0.041 seconds.
✔ Test "arrangeDisplays applies configuration through restricted SkyLight pipeline" passed after 0.041 seconds.
✔ Suite "OmniCore Milestone M3: Display Arrangement, Persistence & Exclusive Struts Tests" passed after 0.041 seconds.
✔ Test run with 21 tests in 1 suite passed after 0.041 seconds.
```
- `swift build`: PASSED (0 warnings, 0 errors).
- `swift test --filter RestrictedSPIParityTests`: PASSED (21/21 passed, forensic audit confirming zero public AX mutations).

---

## 2. Logic Chain

1. **Hardware Identity & Deterministic Matching**:
   - `DisplayIdentity` extracts hardware EDID attributes (`vendorID`, `productID`, `serialNumber`, `uuid`) directly from `SLSCopyDisplayInfoDictionary` and `SLSCopyDisplayUUID`.
   - Display arrangements and multi-monitor setups frequently shift display indices (`CGDirectDisplayID`) across reboots or cable reconnections. Using composite hardware keys (`vendor:product:serial:uuid`) grouped and sorted alphabetically produces a deterministic `topologyKey`. This guarantees that saved arrangement profiles are reliably restored whenever that identical set of hardware monitors is plugged in.
2. **Atomic Display Configuration**:
   - `arrangeDisplays` invokes `SLSBeginDisplayConfiguration(&config)` to obtain a transactional configuration token.
   - It iterates through each display coordinate and executes `SLSConfigureDisplayOrigin(config, did, x, y)`.
   - If any configuration step fails, `SLSCancelDisplayConfiguration(config)` is invoked to cleanly abort. On success, `SLSCompleteDisplayConfiguration(config, permanent ? 2 : 1)` commits the transaction atomically via SkyLight MIG 33009.
3. **Hardware Menubar Query**:
   - The private WindowServer SPI `SLSGetDisplayMenubarHeight(CGDirectDisplayID, int32_t *outHeight)` measures the exact notch/menubar height on modern Apple displays (e.g. 30pt on MacBook screens).
   - Calling this SPI via `OmniBridge_GetDisplayMenubarHeight` replaces hardcoded constants (e.g. 25pt) with live hardware telemetry, falling back safely if called on virtual or headless displays.
4. **Shell Surfaces & Strut Aggregation**:
   - In Wayland layer-shell protocol equivalents, surface components (panels, status bars, docks) declare exclusive struts along screen edges.
   - `LayerShellManager` aggregates per-edge struts by computing the component-wise maximum across all registered surfaces (`union`).
   - The resulting usable area `CGRect` is inset along all 4 edges (`x + left`, `y + top`, `width - left - right`, `height - top - bottom`) and clamped to non-negative bounds.
   - When a connection to WindowServer is active (`cid > 0`), the reserved area is published directly to WindowServer via `SLSSetDockRectWithReason` (MIG 30246), ensuring macOS WindowServer respect of the reserved shell geometry.
5. **Layout Engine Integration**:
   - Both `LiveWindowManager` and `NiriLayoutEngine` calculate their usable tiling bounds using the unified `LayerShellManager.usableArea` logic with dynamic menubar height.
   - Tiling engines seamlessly respect user-configured status bars or panels on any of the 4 display edges without manual offset hacks.

---

## 3. Caveats

- **Virtual / Headless Environments**: On headless CI systems with a single virtual display, display reconfiguration callbacks (`CGDisplayRegisterReconfigurationCallback`) will not fire external display hotplug events. The test suite thoroughly verifies the callback registration and notification lifecycle using synthetic notifications and mock topologies.
- **Root / Privilege Context**: Calling `SLSCompleteDisplayConfiguration(config, 2)` (permanent) persists display settings into `/Library/Preferences/com.apple.windowserver.displays.plist`. In unprivileged sandboxed user sessions, macOS may restrict writing to system-wide display preferences, but session-scoped changes (`option: 1`) succeed universally.

---

## 4. Conclusion

Requirements **R5 (Multi-Monitor Display Persistence & Arrangement)** and **R7 (Shell Surfaces, Exclusive Struts & Layer Abstraction)** are fully implemented and verified in OmniBlack:
- Private SkyLight display configuration SPIs and Dock rect SPIs are bound with zero compiler warnings and strict Swift 6 concurrency compliance.
- Full hardware identity matching, profile persistence, and automatic reconfiguration restoration are active in `DisplayConfigurationManager`.
- 4-edge `ExclusiveStruts`, `ShellLayer` window-level mapping, dynamic hardware menubar height, and WindowServer dock rect publishing are fully operational in `LayerShellManager`, `LiveWindowManager`, and `NiriLayoutEngine`.
- Zero stubs or dummy facades were used; all implementations maintain real state and interact with native WindowServer APIs.

---

## 5. Verification Method

To independently verify this implementation:
```bash
# 1. Run the dedicated test suite
swift test --filter DisplayArrangementAndStrutsTests

# 2. Verify debug build with Swift 6 strict concurrency
swift build

# 3. Verify release build
swift build -c release

# 4. Verify restricted SPI parity and forensic checks
swift test --filter RestrictedSPIParityTests
```
