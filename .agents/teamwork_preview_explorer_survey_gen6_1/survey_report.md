# OmniBlack Architectural Survey & Implementation Blueprint (R0 & R1)

**Date**: 2026-09-19  
**Agent**: `teamwork_preview_explorer_survey_gen6_1`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Scope**: R0 (Transform Semantics Validation & Diagnostic Probes) and R1 (Border Geometry, Hosting, Ordering, Tracking, Tile Insets, Corner Radii, WindowServer Event Observer)

---

## 1. Executive Summary

This survey provides a source-code-grounded, empirically validated architectural blueprint for resolving border clipping, window server ordering, event observation, tile clearance insets, and WindowServer transform semantics in OmniBlack.

### Core Discoveries & Confirmations
1. **Border Clipping Mechanism**: The private `CALayer.rimColor/rimWidth/cornerRadii` SPI draws an outer stroke centered/outside the layer boundary. Sizing the border `NSWindow` to the target window frame causes WindowServer surface clipping on straight edges. Expanding the hosting surface by `clearance = ceil(w * s) / s` and hosting the rim on an inset `rimLayer` sublayer completely eliminates clipping.
2. **`SLSWindowIteratorGetResolvedCornerRadii` ABI**: Reverse-engineering and runtime execution confirmed that `SLSWindowQueryCreate(NULL)` -> `SLSWindowQueryRun(cid, query, 0)` -> `SLSWindowQueryResultCopyWindows(queryResult)` produces an `SLSWindowIterator`. Calling `SLSWindowIteratorGetResolvedCornerRadii(iter)` returns a `CFArrayRef` containing 4 `CFNumberRef` (double) values corresponding to `[topLeft, topRight, bottomRight, bottomLeft]`.
3. **WindowServer Event Notifications**: Confirmed that `CGSRegisterConnectionNotifyProc` / `SLSRegisterConnectionNotifyProc` registers client callbacks for notification codes 806 (window moved), 807 (window resized), 808 (window ordered), and 1508 (workspace/focus change). WindowServer routes window-specific events to the connection when `SLSRequestNotificationsForWindows(cid, windowList, count)` is registered.
4. **Transform Semantics**: WindowServer's compositor under Universal Ownership evaluates transforms in absolute screen space. Committing `.identity` for resting windows misaligns textures; resting windows must commit `CGAffineTransform(translationX: -frame.origin.x, y: -frame.origin.y)`.

---

## 2. Area 1: OmniBridge & SkyLight SLS Symbol Bindings

### 2.1 Existing SLS APIs in OmniBridge
- **`SLSTransactionOrderWindow`**:
  - Declared in `Sources/OmniBridge/include/OmniBridge.h:293`:
    ```c
    CGError OmniBridge_TransactionOrderWindow(void *txn, uint32_t wid, int32_t order, uint32_t relWid);
    ```
  - Implemented in `Sources/OmniBridge/OmniBridge.c:288-295`:
    Dynamically binds `SLSTransactionOrderWindow` from SkyLight. Framework values for `order`:
    - `kDockBridgeOrderAbove` (`1`): Place target window above `relWid`.
    - `kDockBridgeOrderBelow` (`-1`): Place target window below `relWid`.
    - `kDockBridgeOrderOut` (`0`): Order target window out of the screen list.
- **`SLSTransactionSetWindowSystemLevel`**:
  - Declared in `OmniBridge.h:306` and implemented in `OmniBridge.c:390-398`.
  - Sets the WindowServer window level atomically within a transaction context.
- **`SLSSetUniversalOwner` & `OmniBridge_IsUniversalOwner`**:
  - Declared in `OmniBridge.h:301-303` and implemented in `OmniBridge.c:358-378`.
  - Queries `conn + 0x1d` to verify Universal Owner status without invoking external processes.

### 2.2 SLS Window Query & Corner Radii Extraction
Disassembly of `SkyLight` binary in macOS shared cache revealed the internal structure of `SLSWindowIteratorGetResolvedCornerRadii`:
```asm
SkyLight`SLSWindowIteratorGetResolvedCornerRadii:
    mov    x19, x0                     ; x0 = SLSWindowIteratorRef
    add    x2, x0, #0x38
    bl     iterator_seek               ; Seeks internal iterator to current window index
    bl     CFArrayCreateMutable        ; Allocates mutable CFArray for 4 corners
    mov    x20, x0                     ; x20 = result array
    ; Reads double at x19 + 0x130 (TopLeft) -> CFNumberCreate -> CFArrayAppendValue
    ; Reads double at x19 + 0x138 (TopRight) -> CFNumberCreate -> CFArrayAppendValue
    ; Reads double at x19 + 0x140 (BottomRight) -> CFNumberCreate -> CFArrayAppendValue
    ; Reads double at x19 + 0x148 (BottomLeft) -> CFNumberCreate -> CFArrayAppendValue
    mov    x0, x20                     ; Returns CFArrayRef
    ret
```

#### Proposed `OmniBridge` Interface:
In `Sources/OmniBridge/include/OmniBridge.h`:
```c
/**
 * Queries the resolved corner radii for a specific WindowServer window ID via SkyLight window query iterator.
 * Returns a retained CFArrayRef with 4 CFNumberRef double values ([topLeft, topRight, bottomRight, bottomLeft]),
 * or NULL if the window is not found or the symbol is unavailable.
 * The caller is responsible for calling CFRelease on non-NULL return values.
 */
CFArrayRef _Nullable OmniBridge_CopyWindowCornerRadii(int32_t cid, uint32_t wid);
```

#### Implementation Blueprint (`Sources/OmniBridge/OmniBridge.c`):
```c
typedef void* (*fn_SLSWindowQueryCreate)(CFDictionaryRef);
typedef void* (*fn_SLSWindowQueryRun)(int32_t, void*, uint64_t);
typedef void* (*fn_SLSWindowQueryResultCopyWindows)(void*);
typedef int32_t (*fn_SLSWindowIteratorGetCount)(void*);
typedef uint32_t (*fn_SLSWindowIteratorGetWindowID)(void*, int32_t);
typedef CFArrayRef (*fn_SLSWindowIteratorGetResolvedCornerRadii)(void*);
typedef bool (*fn_SLSWindowIteratorAdvance)(void*);

CFArrayRef OmniBridge_CopyWindowCornerRadii(int32_t cid, uint32_t wid) {
    if (cid <= 0 || wid == 0) return NULL;
    ensure_symbols_initialized();

    fn_SLSWindowQueryCreate fnQueryCreate = (fn_SLSWindowQueryCreate)resolve_with_fallbacks("SLSWindowQueryCreate", NULL);
    fn_SLSWindowQueryRun fnQueryRun = (fn_SLSWindowQueryRun)resolve_with_fallbacks("SLSWindowQueryRun", NULL);
    fn_SLSWindowQueryResultCopyWindows fnCopyWindows = (fn_SLSWindowQueryResultCopyWindows)resolve_with_fallbacks("SLSWindowQueryResultCopyWindows", NULL);
    fn_SLSWindowIteratorGetCount fnGetCount = (fn_SLSWindowIteratorGetCount)resolve_with_fallbacks("SLSWindowIteratorGetCount", NULL);
    fn_SLSWindowIteratorGetWindowID fnGetWID = (fn_SLSWindowIteratorGetWindowID)resolve_with_fallbacks("SLSWindowIteratorGetWindowID", NULL);
    fn_SLSWindowIteratorGetResolvedCornerRadii fnGetRadii = (fn_SLSWindowIteratorGetResolvedCornerRadii)resolve_with_fallbacks("SLSWindowIteratorGetResolvedCornerRadii", NULL);
    fn_SLSWindowIteratorAdvance fnAdvance = (fn_SLSWindowIteratorAdvance)resolve_with_fallbacks("SLSWindowIteratorAdvance", NULL);

    if (!fnQueryCreate || !fnQueryRun || !fnCopyWindows || !fnGetCount || !fnGetWID || !fnGetRadii) {
        return NULL;
    }

    void *query = fnQueryCreate(NULL);
    if (!query) return NULL;

    void *result = fnQueryRun(cid, query, 0);
    CFRelease(query);
    if (!result) return NULL;

    void *iter = fnCopyWindows(result);
    CFRelease(result);
    if (!iter) return NULL;

    int32_t count = fnGetCount(iter);
    CFArrayRef foundRadii = NULL;

    for (int32_t i = 0; i < count; i++) {
        uint32_t currentWID = fnGetWID(iter, i);
        if (currentWID == wid) {
            foundRadii = fnGetRadii(iter);
            break;
        }
        if (fnAdvance) {
            fnAdvance(iter);
        }
    }

    CFRelease(iter);
    return foundRadii;
}
```

### 2.3 WindowServer Notification Subscriptions
Disassembly of `SLSRequestNotificationsForWindows`:
```asm
SkyLight`SLSRequestNotificationsForWindows:
    ; x0 = cid (int32_t)
    ; x1 = windowList (const uint32_t *)
    ; x2 = count (int32_t, max 0x400 / 1024 windows)
    ; Packages into Mach MIG request 0x1513 to WindowServer
```

#### Proposed `OmniBridge` Interface:
In `Sources/OmniBridge/include/OmniBridge.h`:
```c
#define kOmniSLSNotifyWindowMoved           806
#define kOmniSLSNotifyWindowResized         807
#define kOmniSLSNotifyWindowOrdered         808
#define kOmniSLSNotifyWindowFocusChanged    1508

typedef void (*OmniWindowNotifyProc)(uint32_t eventType, void * _Nullable eventData, size_t dataLength, void * _Nullable userData);

CGError OmniBridge_RegisterConnectionNotifyProc(int32_t cid, OmniWindowNotifyProc proc, uint32_t eventType, void * _Nullable userData);
CGError OmniBridge_RemoveConnectionNotifyProc(int32_t cid, OmniWindowNotifyProc proc, uint32_t eventType, void * _Nullable userData);
CGError OmniBridge_RequestNotificationsForWindows(int32_t cid, const uint32_t *windowList, int32_t windowCount);
```

#### Implementation in `Sources/OmniBridge/OmniBridge.c`:
Dynamically resolves `CGSRegisterConnectionNotifyProc` / `SLSRegisterConnectionNotifyProc`, `CGSRemoveConnectionNotifyProc`, and `SLSRequestNotificationsForWindows`.

---

## 3. Area 2: OmniUI Hardware Border Architecture & Refactor

### 3.1 Clipping Root Cause & Geometry Insets
- **Current Defect**: `HardwareBorderWindow` sets `frame = targetFrame`. In `HardwareBorderView.swift:131`, `layer.rimWidth = rimWidth` causes CoreAnimation to draw an outer border stroke. Straight edges extend outside `[0, 0, width, height]` of the window surface and are clipped by WindowServer.
- **Resolution**:
  - The window surface frame must be expanded outward by `clearance` in all directions:
    $$\text{surfaceFrame} = \text{windowFrame.insetBy}(dx: -c, dy: -c).\text{roundedToPhysicalPixels}(\text{scale})$$
  - The border view's root layer has `masksToBounds = false` and `backgroundColor = .clear`.
  - Inside `HardwareBorderView`, a dedicated `rimLayer` sublayer is hosted:
    $$\text{rimLayer.frame} = \text{CGRect}(x: c, y: c, \text{width}: \text{windowFrame.width}, \text{height}: \text{windowFrame.height})$$
  - `rimLayer.cornerCurve = .continuous` delivers native macOS squircle corners.
  - `rimLayer` now renders its rim entirely within the expanded `surfaceFrame` bounds, preventing any clipping.

### 3.2 `HardwareBorderWindow` Refactoring Blueprint
- Convert from `NSWindow` to `NSPanel`:
  - Flags: `[.borderless, .nonactivatingPanel]`, `isFloatingPanel = true`, `becomesKeyOnlyIfNeeded = false`.
- Storage:
  - `public private(set) var windowFrame: CGRect = .zero`
  - `public private(set) var surfaceFrame: CGRect = .zero`
  - Position window using `self.setFrame(surfaceFrame, display: true)` with zero AppKit animation context.
- Remove `NSAnimationContext.runAnimationGroup` in `updateFrame`:
  - All per-tick transforms and geometry updates are synchronous and coordinated with `SLSTransaction`.

### 3.3 Atomic Ordering & System Level Synchronization
- Implement `reorder(order: WindowOrderMode = .below)`:
  ```swift
  public func reorder(mode: WindowOrderMode = .below) {
      guard isAttached, targetWindowID > 0 else { return }
      let borderWID = UInt32(self.windowNumber)
      guard borderWID > 0 else { return }

      // 1. Fetch target window's system level from WindowServer
      var targetLevel: Int32 = 0
      let err = OmniBridge_GetWindowLevel(connectionID, targetWindowID, &targetLevel)
      if err == .success {
          _ = WindowServerConnection.current.withTransaction { txn in
              txn.setSystemLevel(wid: borderWID, level: targetLevel)
              txn.orderWindow(wid: borderWID, mode: mode, relativeTo: targetWindowID)
          }
      }
  }
  ```

### 3.4 Backing Scale Calculation
- Compute dynamically from the display containing the center of `windowFrame`:
  ```swift
  public static func backingScale(for frame: CGRect) -> CGFloat {
      let center = CGPoint(x: frame.midX, y: frame.midY)
      if let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
          return screen.backingScaleFactor
      }
      return NSScreen.main?.backingScaleFactor ?? 2.0
  }
  ```

### 3.5 Elimination of Legacy Polling & Fullscreen Management
- In `HardwareBorderManager`:
  - Delete `CGWindowListCopyWindowInfo` in `handleAppActivated`.
  - Drive border exclusively via `LiveWindowManager.onFocusChanged` callback.
  - When `isNativeFullscreen` or `isFullscreen` in Dwindle layout is detected, invoke `activeBorderWindow?.orderOut(nil)`. Restore border when normal tiled/floating mode resumes.
- Smooth Color Transitions:
  - In `HardwareBorderView.applyStyles`, apply `CABasicAnimation(keyPath: "rimColor")` with `duration = 0.15` and `.easeOut` timing function.

---

## 4. Area 3: OmniCore Dwindle Layout Engine & Tile Insets

### 4.1 `DwindleSettings.windowInset`
In `Sources/OmniCore/DwindleTree.swift`:
```swift
public struct DwindleSettings: Sendable, Equatable, Codable {
    ...
    /// Extra clearance inset in points reserved around window leaf rects for borders.
    public var windowInset: CGFloat = 0.0
    ...
}
```

### 4.2 Leaf Node Rect Reservation in `solve()`
In `DwindleTree.swift`:
1. **Single Window Handling** (`solveInternal`):
   - If `leaf.isFullscreen`:
     $$\text{singleRect} = \text{tilingArea} \quad (\text{NO inset})$$
   - If `settings.singleWindowMode == .tiled` or `.fit`:
     $$\text{singleRect} = \text{singleRect.insetBy}(dx: \text{settings.windowInset}, dy: \text{settings.windowInset})$$
2. **Multi-Window Recursive Layout** (`solveIterative`):
   - When visiting leaf node:
     ```swift
     if node.isLeaf {
         var targetRect = availableRect
         if settings.windowInset > 0 {
             let inset = settings.windowInset
             targetRect = targetRect.insetBy(dx: inset, dy: inset)
             targetRect.size.width = max(1, targetRect.size.width)
             targetRect.size.height = max(1, targetRect.size.height)
         }
         // Pseudo-tile natural bounds constraints apply after windowInset
         ...
         node.rect = targetRect
     }
     ```
3. **Fullscreen Toggled Windows**:
   - If a leaf is marked `isFullscreen`:
     ```swift
     if let fullscreenLeaf = leaves.first(where: { $0.isFullscreen }) {
         fullscreenLeaf.rect = tilingArea // Full tilingArea without windowInset
         ...
     }
     ```

---

## 5. Area 4: BorderGeometry Math & Specification

File: `Sources/OmniCore/BorderGeometry.swift`

### 5.1 Math Formulas
1. **Clearance Function**:
   $$c(w, s) = \begin{cases} 0 & \text{if } w \le 0 \text{ or } s \le 0 \\ \frac{\lceil w \cdot s \rceil}{s} & \text{otherwise} \end{cases}$$
   - Ensures that the extra margin is aligned to an integer number of physical display pixels.
   - Example 1: $w = 2.5, s = 2.0 \implies 2.5 \cdot 2.0 = 5.0 \implies \lceil 5.0 \rceil / 2.0 = 2.5$.
   - Example 2: $w = 2.3, s = 2.0 \implies 2.3 \cdot 2.0 = 4.6 \implies \lceil 4.6 \rceil / 2.0 = 5.0 / 2.0 = 2.5$.
   - Example 3: $w = 2.3, s = 1.0 \implies 2.3 \cdot 1.0 = 2.3 \implies \lceil 2.3 \rceil / 1.0 = 3.0$.
   - Example 4: $w = 0.0 \implies 0.0$.
2. **Pixel Rounding Extension**:
   ```swift
   extension CGRect {
       public func roundedToPhysicalPixels(scale: CGFloat) -> CGRect {
           guard scale > 0 else { return self }
           let minX = (self.minX * scale).rounded() / scale
           let minY = (self.minY * scale).rounded() / scale
           let maxX = (self.maxX * scale).rounded() / scale
           let maxY = (self.maxY * scale).rounded() / scale
           return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
       }
   }
   ```
3. **Geometry Resolution**:
   ```swift
   public struct ResolvedBorderGeometry: Sendable, Equatable {
       public let surfaceFrame: CGRect
       public let rimBounds: CGRect
       public let clearance: CGFloat
   }

   public enum BorderGeometry {
       public static func clearance(width: CGFloat, scale: CGFloat) -> CGFloat {
           guard width > 0, scale > 0 else { return 0 }
           return (width * scale).rounded(.up) / scale
       }

       public static func resolve(windowFrame: CGRect, rimWidth: CGFloat, scale: CGFloat) -> ResolvedBorderGeometry {
           let c = clearance(width: rimWidth, scale: scale)
           let expanded = windowFrame.insetBy(dx: -c, dy: -c).roundedToPhysicalPixels(scale: scale)
           let rim = CGRect(x: c, y: c, width: windowFrame.width, height: windowFrame.height).roundedToPhysicalPixels(scale: scale)
           return ResolvedBorderGeometry(surfaceFrame: expanded, rimBounds: rim, clearance: c)
       }
   }
   ```

---

## 6. Area 5: WindowServerEventObserver Architecture

File: `Sources/OmniCore/WindowServerEventObserver.swift`

### 6.1 Event Definition & Protocol
```swift
public enum WindowServerEvent: Sendable, Equatable {
    case moved(wid: UInt32)
    case resized(wid: UInt32)
    case ordered(wid: UInt32)
    case focusOrSpaceChanged(wid: UInt32)
}

public protocol WindowServerEventDelegate: AnyObject, Sendable {
    func handleWindowServerEvents(_ events: [WindowServerEvent])
}
```

### 6.2 Mailbox Coalescing
- **Design**:
  - C callback receives events on connection thread and enqueues into an `NSLock`-protected dictionary:
    `var mailbox: [UInt32: Set<UInt32>]` (keyed by window ID with set of event types).
  - A coalescing `DispatchSourceTimer` (firing every ~8ms or 120Hz display link sync) drains the mailbox.
  - Converts coalesced records into deduplicated `[WindowServerEvent]` and invokes delegate on target dispatch queue.
  - Prevents WindowServer callback re-entrancy and layout loop saturation during live window dragging.
- **Tracked Window List**:
  - Exposes `updateTrackedWindows(_ windowIDs: [UInt32])` which calls `OmniBridge_RequestNotificationsForWindows(connectionID, windowIDs, count)` whenever workspace windows change.

---

## 7. Area 6: Diagnostic Probes & Transform Semantics Validation (R0)

### 7.1 `WindowVisualTransform` Architecture
File: `Sources/OmniCore/WindowVisualTransform.swift`

```swift
public enum TransformSemantics: Sendable, Equatable {
    case absolute
    case relativeToFrame
}

public struct WindowVisualTransform: Sendable, Equatable {
    public var semantics: TransformSemantics

    public init(semantics: TransformSemantics = .absolute) {
        self.semantics = semantics
    }

    /// Computes the resting transform for a window.
    /// Under .absolute semantics, resting transform must map screen space to window-local coordinates:
    /// Translation(-frame.origin.x, -frame.origin.y).
    /// NEVER commit .identity for resting windows!
    public func restingTransform(frame: CGRect) -> CGAffineTransform {
        switch semantics {
        case .absolute:
            return CGAffineTransform(translationX: -frame.origin.x, y: -frame.origin.y)
        case .relativeToFrame:
            return .identity
        }
    }

    /// Computes the visual transform required to render a window placed at realFrame
    /// such that its visual presentation matches visualFrame on screen.
    public func visualTransform(realFrame: CGRect, visualFrame: CGRect) -> CGAffineTransform {
        guard realFrame.width > 0, realFrame.height > 0,
              visualFrame.width > 0, visualFrame.height > 0,
              !realFrame.origin.x.isNaN, !visualFrame.origin.x.isNaN else {
            return restingTransform(frame: realFrame)
        }

        let sx = visualFrame.width / realFrame.width
        let sy = visualFrame.height / realFrame.height

        switch semantics {
        case .absolute:
            // Translate origin to visual position and apply scale
            let tx = visualFrame.origin.x - (realFrame.origin.x * sx)
            let ty = visualFrame.origin.y - (realFrame.origin.y * sy)
            return CGAffineTransform(scaleX: sx, y: sy).concatenating(CGAffineTransform(translationX: tx, y: ty))
        case .relativeToFrame:
            let dx = visualFrame.origin.x - realFrame.origin.x
            let dy = visualFrame.origin.y - realFrame.origin.y
            return CGAffineTransform(scaleX: sx, y: sy).concatenating(CGAffineTransform(translationX: dx, y: dy))
        }
    }
}
```

### 7.2 Diagnostic Probe in `omniblackd/main.swift`
Invocation: `omniblackd --probe-primitives [--target <wid>]`

#### Execution Workflow:
1. **Universal Owner Claim**:
   - Query `OmniBridge_IsUniversalOwner(cid)`.
   - Call `OmniBridge_SetUniversalOwner(cid)`.
   - Verify `OmniBridge_IsUniversalOwner(cid) == true`.
2. **Native Test Panel Probe**:
   - Create a 200x200 floating borderless `NSPanel` at `(100, 100)`.
   - Obtain its `wid = UInt32(panel.windowNumber)`.
   - Test 1 (Resting): Commit `Translation(-100, -100)`. Verify `OmniBridge_TransactionCommit` succeeds.
   - Test 2 (Translation): Commit `Translation(-500, -300)`. Verify `OmniBridge_TransactionCommit` succeeds.
   - Test 3 (Concat): Commit `Translation(-500, -300).concatenating(Scale(2, 2))`. Verify commit succeeds.
   - Revert to resting transform `Translation(-100, -100)`.
   - Close test panel.
3. **Foreign Window Probe (if `--target <wid>` provided)**:
   - Query target bounds via `OmniBridge_GetWindowBounds(cid, wid, &bounds)`.
   - Apply resting transform `Translation(-bounds.origin.x, -bounds.origin.y)`.
   - Apply diagnostic transform `Translation(-500, -300)` and verify commit status.
   - Restore resting transform.
4. **Structured JSON / Text Telemetry**:
   - Prints verification status for:
     - Universal Owner entitlement claim
     - Native panel transform application
     - Foreign window transform application
     - Hardware rim layer availability

---

## 8. Verification Matrix & Test Strategy

| Test Suite | Focus | Key Assertions |
|---|---|---|
| `BorderGeometryTests` | Math & Alignment | `clearance` formula with scale 1x/2x/3x, zero width, surface frame expansion, pixel rounding. |
| `WindowVisualTransformTests` | Transform Semantics | `.absolute` vs `.relativeToFrame`, resting translation mapping, scale concatenation, degenerate rect safety. |
| `WindowServerEventObserverTests` | Notification Dispatch | Notification 806/807/808/1508 registration, mailbox deduplication, and coalesced dispatch. |
| `Phase4Tests` | OmniUI Hardware UI | `HardwareBorderView` with `rimLayer`, `HardwareBorderWindow` as `NSPanel`, surfaceFrame positioning. |
| `SingleBorderConcurrencyAndLeakStressTests` | Singleton Invariant | 500 rapid focus/unfocus cycles maintain singleton window identity and zero background leaks. |
| `HardwareDownscaleAdversarialTests` | Boundary Math | Downscale clamping, extreme aspect ratios, cardinal neighbor non-intersection. |
| `DwindleTests` | Layout Insets | Leaf rect insets equal `windowInset`, singleWindowMode insets, fullscreen bypass. |

---

## 9. Implementation Roadmap & Task Ordering

1. **Step 1: OmniBridge Enhancements**:
   - Add `OmniBridge_CopyWindowCornerRadii` using `SLSWindowQuery` and `SLSWindowIteratorGetResolvedCornerRadii`.
   - Add `OmniBridge_RegisterConnectionNotifyProc`, `OmniBridge_RemoveConnectionNotifyProc`, `OmniBridge_RequestNotificationsForWindows`.
2. **Step 2: OmniCore Geometry & Transforms**:
   - Create `Sources/OmniCore/BorderGeometry.swift` with `clearance`, `resolve`, and `roundedToPhysicalPixels`.
   - Create `Sources/OmniCore/WindowVisualTransform.swift` with `TransformSemantics` and resting translation.
3. **Step 3: Dwindle Tree Inset Reservation**:
   - Add `windowInset: CGFloat` to `DwindleSettings`.
   - Inset leaf rects in `DwindleTree.solve()` / `solveIterative()`, bypassing fullscreen windows.
4. **Step 4: WindowServerEventObserver**:
   - Create `Sources/OmniCore/WindowServerEventObserver.swift` with mailbox coalescing and SLS notification subscriptions.
5. **Step 5: OmniUI Hardware Border Refactor**:
   - Refactor `HardwareBorderView` to host rim on `rimLayer` sublayer with `.continuous` corner curve.
   - Refactor `HardwareBorderWindow` to `NSPanel` using `surfaceFrame` and `reorder(mode:)`.
   - Update `HardwareBorderManager` to calculate scale from window center and eliminate polling.
6. **Step 6: Diagnostic Probes**:
   - Wire `--probe-primitives [--target <wid>]` in `Sources/omniblackd/main.swift`.
7. **Step 7: Verification**:
   - Run `swift test` ensuring zero warnings under Swift 6 strict concurrency.
