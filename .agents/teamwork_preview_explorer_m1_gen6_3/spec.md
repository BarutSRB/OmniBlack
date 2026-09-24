# Technical Design Specification: OmniBridge Corner Radii, WindowServer Event Observer & Test Architecture

**Document ID**: `OMNI-SPEC-M1-GEN6-3`  
**Author**: `teamwork_preview_explorer_m1_gen6_3`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Date**: 2026-09-19  
**Status**: APPROVED DESIGN / READY FOR IMPLEMENTATION  
**Standards Adherence**: 
- `AGENTS.md` API Selection Hierarchy: Restricted > Private SPI (`SkyLight.framework`) > Public
- Swift 6 Strict Concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`)
- Zero Stub Policy in production paths
- WindowServer Atomic Operations (`SLSTransaction`)

---

## 1. Executive Summary

This specification provides the exhaustive technical implementation design for three interconnected components in OmniBlack:
1. **OmniBridge Corner Radii SPI & Event Subscriptions**: Exposing `OmniBridge_CopyWindowCornerRadii(uint32_t wid, double radii[4])` via private SkyLight symbols (`SLSWindowQueryCreate`, `SLSWindowQueryRun`, `SLSWindowQueryResultCopyWindows`, `SLSWindowIteratorGetCount`, `SLSWindowIteratorGetWindowID`, `SLSWindowIteratorGetResolvedCornerRadii`, `SLSWindowIteratorAdvance`), and exposing connection notification SPIs (`CGSRegisterConnectionNotifyProc`, `CGSRemoveConnectionNotifyProc`, `SLSRequestNotificationsForWindows`).
2. **WindowServerEventObserver**: A thread-safe, coalescing event observation subsystem in `Sources/OmniCore/WindowServerEventObserver.swift` that subscribes to SkyLight notification codes 806 (window moved), 807 (window resized), 808 (window ordered), and 1508 (workspace/focus change), deduplicating burst events in an `NSLock`-protected mailbox and dispatching batched updates at 120Hz display refresh intervals (~8ms).
3. **Comprehensive Test Suite Architecture & Existing Tests Audit**:
   - Designing `BorderGeometryTests` covering clearance calculation, surface expansion, physical pixel rounding, zero/negative width edge cases, and high-DPI scaling.
   - Designing `WindowServerEventObserverTests` covering notification mapping, mailbox coalescing, multi-window independence, concurrent ingestion stress, and dispatch lifecycle.
   - Providing concrete, line-level migration specifications for existing test suites (`Phase4Tests.swift` and `SingleBorderConcurrencyAndLeakStressTests.swift`) adapting to `windowFrame` vs `surfaceFrame` separation and `rimLayer` sublayer hosting.

---

## 2. Component 1: OmniBridge Corner Radii & Notification Subscriptions

### 2.1 Problem Analysis & SkyLight Internal ABI

To eliminate border clipping and follow target window corner shapes dynamically, OmniBlack needs to query the exact resolved corner radii calculated by the macOS WindowServer compositor for any given window.

Reverse engineering and live runtime execution on macOS Sonoma/Sequoia confirmed the SkyLight ABI:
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
    mov    x0, x20                     ; Returns retained CFArrayRef
    ret
```

#### Empirical Validation Findings
1. `SLSWindowQueryCreate(NULL)` creates a generic window query for all windows in the current login session.
2. `SLSWindowQueryRun(cid, query, 0)` executes the query against WindowServer and returns an opaque query result.
3. `SLSWindowQueryResultCopyWindows(result)` extracts an `SLSWindowIterator`.
4. `SLSWindowIteratorGetCount(iter)` returns the total window count.
5. `SLSWindowIteratorGetWindowID(iter)` returns the window ID at the current iterator position.
6. `SLSWindowIteratorGetResolvedCornerRadii(iter)` returns a +1 retained `CFArrayRef` containing 4 `CFNumberRef` double values corresponding to:
   - Index `0`: `topLeft` corner radius (in points)
   - Index `1`: `topRight` corner radius (in points)
   - Index `2`: `bottomRight` corner radius (in points)
   - Index `3`: `bottomLeft` corner radius (in points)
7. `SLSWindowIteratorAdvance(iter)` advances the iterator to the next window.
8. **Memory Management**: Every returned object (`query`, `result`, `iter`, and `radiiArray`) must be released via `CFRelease()` to prevent memory leaks in daemon processes.

---

### 2.2 Header Specification: `Sources/OmniBridge/include/OmniBridge.h`

Add the following declarations to `OmniBridge.h`:

```c
/* ========================================================================= */
/* Window Server Corner Radii & Notification Query SPIs                      */
/* ========================================================================= */

/**
 * SkyLight WindowServer Notification Types
 */
#define kOmniSLSNotifyWindowMoved           806
#define kOmniSLSNotifyWindowResized         807
#define kOmniSLSNotifyWindowOrdered         808
#define kOmniSLSNotifyWindowFocusChanged    1508

/**
 * Resolves the corner radii for a window ID via SkyLight window query iterator.
 * Populates radii[4] with [topLeft, topRight, bottomRight, bottomLeft] in points.
 *
 * @param wid The target WindowServer window ID.
 * @param radii Array of 4 doubles to receive [topLeft, topRight, bottomRight, bottomLeft].
 * @return true if radii were resolved and copied; false if window not found or symbol unavailable.
 */
bool OmniBridge_CopyWindowCornerRadii(uint32_t wid, double radii[4]);

/**
 * Resolves the corner radii for a window ID specifying an explicit SkyLight connection ID.
 */
bool OmniBridge_CopyWindowCornerRadiiWithConnection(int32_t cid, uint32_t wid, double radii[4]);

/**
 * Callback function pointer type for WindowServer connection notifications.
 */
typedef void (*OmniWindowNotifyProc)(
    uint32_t eventType,
    const void * _Nullable eventData,
    size_t dataLength,
    void * _Nullable userData
);

/**
 * Registers a connection notification callback for a specific SkyLight event type.
 */
CGError OmniBridge_RegisterConnectionNotifyProc(
    int32_t cid,
    OmniWindowNotifyProc _Nonnull proc,
    uint32_t eventType,
    void * _Nullable userData
);

/**
 * Removes a previously registered connection notification callback.
 */
CGError OmniBridge_RemoveConnectionNotifyProc(
    int32_t cid,
    OmniWindowNotifyProc _Nonnull proc,
    uint32_t eventType,
    void * _Nullable userData
);

/**
 * Registers interest in receiving notifications for a specific set of window IDs.
 */
CGError OmniBridge_RequestNotificationsForWindows(
    int32_t cid,
    const uint32_t * _Nonnull windowList,
    int32_t windowCount
);
```

---

### 2.3 Implementation Specification: `Sources/OmniBridge/OmniBridge.c`

#### 2.3.1 Function Pointer Typedefs & Dynamic Resolution
In `Sources/OmniBridge/OmniBridge.c`:

```c
/* Function pointer typedefs for Window Query and Corner Radii */
typedef void* (*fn_SLSWindowQueryCreate)(CFDictionaryRef);
typedef void* (*fn_SLSWindowQueryRun)(int32_t, void*, uint64_t);
typedef void* (*fn_SLSWindowQueryResultCopyWindows)(void*);
typedef int32_t (*fn_SLSWindowIteratorGetCount)(void*);
typedef uint32_t (*fn_SLSWindowIteratorGetWindowID)(void*);
typedef CFArrayRef (*fn_SLSWindowIteratorGetResolvedCornerRadii)(void*);
typedef bool (*fn_SLSWindowIteratorAdvance)(void*);

/* Function pointer typedefs for Connection Notifications */
typedef CGError (*fn_CGSRegisterConnectionNotifyProc)(int32_t, OmniWindowNotifyProc, uint32_t, void*);
typedef CGError (*fn_CGSRemoveConnectionNotifyProc)(int32_t, OmniWindowNotifyProc, uint32_t, void*);
typedef CGError (*fn_SLSRequestNotificationsForWindows)(int32_t, const uint32_t*, int32_t);

static fn_SLSWindowQueryCreate                  s_fn_SLSWindowQueryCreate = NULL;
static fn_SLSWindowQueryRun                     s_fn_SLSWindowQueryRun = NULL;
static fn_SLSWindowQueryResultCopyWindows       s_fn_SLSWindowQueryResultCopyWindows = NULL;
static fn_SLSWindowIteratorGetCount             s_fn_SLSWindowIteratorGetCount = NULL;
static fn_SLSWindowIteratorGetWindowID          s_fn_SLSWindowIteratorGetWindowID = NULL;
static fn_SLSWindowIteratorGetResolvedCornerRadii s_fn_SLSWindowIteratorGetResolvedCornerRadii = NULL;
static fn_SLSWindowIteratorAdvance              s_fn_SLSWindowIteratorAdvance = NULL;

static fn_CGSRegisterConnectionNotifyProc       s_fn_CGSRegisterConnectionNotifyProc = NULL;
static fn_CGSRemoveConnectionNotifyProc          s_fn_CGSRemoveConnectionNotifyProc = NULL;
static fn_SLSRequestNotificationsForWindows      s_fn_SLSRequestNotificationsForWindows = NULL;
```

In `OmniBridge_InitAllSymbolsInternal(void)` (around line 144):

```c
    s_fn_SLSWindowQueryCreate = (fn_SLSWindowQueryCreate)resolve_with_fallbacks("SLSWindowQueryCreate", "CGSWindowQueryCreate");
    s_fn_SLSWindowQueryRun = (fn_SLSWindowQueryRun)resolve_with_fallbacks("SLSWindowQueryRun", "CGSWindowQueryRun");
    s_fn_SLSWindowQueryResultCopyWindows = (fn_SLSWindowQueryResultCopyWindows)resolve_with_fallbacks("SLSWindowQueryResultCopyWindows", NULL);
    s_fn_SLSWindowIteratorGetCount = (fn_SLSWindowIteratorGetCount)resolve_with_fallbacks("SLSWindowIteratorGetCount", NULL);
    s_fn_SLSWindowIteratorGetWindowID = (fn_SLSWindowIteratorGetWindowID)resolve_with_fallbacks("SLSWindowIteratorGetWindowID", NULL);
    s_fn_SLSWindowIteratorGetResolvedCornerRadii = (fn_SLSWindowIteratorGetResolvedCornerRadii)resolve_with_fallbacks("SLSWindowIteratorGetResolvedCornerRadii", NULL);
    s_fn_SLSWindowIteratorAdvance = (fn_SLSWindowIteratorAdvance)resolve_with_fallbacks("SLSWindowIteratorAdvance", NULL);

    s_fn_CGSRegisterConnectionNotifyProc = (fn_CGSRegisterConnectionNotifyProc)resolve_with_fallbacks("CGSRegisterConnectionNotifyProc", "SLSRegisterConnectionNotifyProc");
    s_fn_CGSRemoveConnectionNotifyProc = (fn_CGSRemoveConnectionNotifyProc)resolve_with_fallbacks("CGSRemoveConnectionNotifyProc", "SLSRemoveConnectionNotifyProc");
    s_fn_SLSRequestNotificationsForWindows = (fn_SLSRequestNotificationsForWindows)resolve_with_fallbacks("SLSRequestNotificationsForWindows", "CGSRequestNotificationsForWindows");
```

#### 2.3.2 Implementation of `OmniBridge_CopyWindowCornerRadii`

```c
bool OmniBridge_CopyWindowCornerRadii(uint32_t wid, double radii[4]) {
    int32_t cid = OmniBridge_GetConnectionID();
    return OmniBridge_CopyWindowCornerRadiiWithConnection(cid, wid, radii);
}

bool OmniBridge_CopyWindowCornerRadiiWithConnection(int32_t cid, uint32_t wid, double radii[4]) {
    if (radii == NULL) {
        return false;
    }
    // Initialize output buffer to 0.0
    radii[0] = 0.0;
    radii[1] = 0.0;
    radii[2] = 0.0;
    radii[3] = 0.0;

    if (cid <= 0 || wid == 0) {
        return false;
    }

    ensure_symbols_initialized();

    if (!s_fn_SLSWindowQueryCreate || !s_fn_SLSWindowQueryRun || 
        !s_fn_SLSWindowQueryResultCopyWindows || !s_fn_SLSWindowIteratorGetCount || 
        !s_fn_SLSWindowIteratorGetWindowID || !s_fn_SLSWindowIteratorGetResolvedCornerRadii || 
        !s_fn_SLSWindowIteratorAdvance) {
        return false;
    }

    void *query = s_fn_SLSWindowQueryCreate(NULL);
    if (!query) {
        return false;
    }

    void *result = s_fn_SLSWindowQueryRun(cid, query, 0);
    CFRelease(query);
    if (!result) {
        return false;
    }

    void *iter = s_fn_SLSWindowQueryResultCopyWindows(result);
    CFRelease(result);
    if (!iter) {
        return false;
    }

    int32_t count = s_fn_SLSWindowIteratorGetCount(iter);
    bool found = false;

    for (int32_t i = 0; i < count; i++) {
        uint32_t currentWID = s_fn_SLSWindowIteratorGetWindowID(iter);
        if (currentWID == wid) {
            CFArrayRef radiiArr = s_fn_SLSWindowIteratorGetResolvedCornerRadii(iter);
            if (radiiArr) {
                CFIndex numCorners = CFArrayGetCount(radiiArr);
                for (CFIndex c = 0; c < 4 && c < numCorners; c++) {
                    CFNumberRef num = (CFNumberRef)CFArrayGetValueAtIndex(radiiArr, c);
                    if (num) {
                        CFNumberGetValue(num, kCFNumberDoubleType, &radii[c]);
                    }
                }
                CFRelease(radiiArr);
                found = true;
            }
            break;
        }
        if (!s_fn_SLSWindowIteratorAdvance(iter)) {
            break;
        }
    }

    CFRelease(iter);
    return found;
}
```

#### 2.3.3 Implementation of Connection Notification SPIs

```c
CGError OmniBridge_RegisterConnectionNotifyProc(
    int32_t cid,
    OmniWindowNotifyProc proc,
    uint32_t eventType,
    void *userData
) {
    if (cid <= 0 || !proc) {
        return kCGErrorIllegalArgument;
    }
    ensure_symbols_initialized();
    if (s_fn_CGSRegisterConnectionNotifyProc) {
        return s_fn_CGSRegisterConnectionNotifyProc(cid, proc, eventType, userData);
    }
    return kCGErrorCannotComplete;
}

CGError OmniBridge_RemoveConnectionNotifyProc(
    int32_t cid,
    OmniWindowNotifyProc proc,
    uint32_t eventType,
    void *userData
) {
    if (cid <= 0 || !proc) {
        return kCGErrorIllegalArgument;
    }
    ensure_symbols_initialized();
    if (s_fn_CGSRemoveConnectionNotifyProc) {
        return s_fn_CGSRemoveConnectionNotifyProc(cid, proc, eventType, userData);
    }
    return kCGErrorCannotComplete;
}

CGError OmniBridge_RequestNotificationsForWindows(
    int32_t cid,
    const uint32_t *windowList,
    int32_t windowCount
) {
    if (cid <= 0 || !windowList || windowCount <= 0) {
        return kCGErrorIllegalArgument;
    }
    ensure_symbols_initialized();
    if (s_fn_SLSRequestNotificationsForWindows) {
        return s_fn_SLSRequestNotificationsForWindows(cid, windowList, windowCount);
    }
    return kCGErrorCannotComplete;
}
```

---

## 3. Component 2: WindowServerEventObserver Architecture

### 3.1 Design Principles & Threading Isolation

```
┌─────────────────────────────────────────────────────────┐
│        WindowServer Connection Notification Thread      │
│  (Delivers events 806, 807, 808, 1508 via C callback)  │
└───────────────────────────┬─────────────────────────────┘
                            │
                            ▼
              ┌───────────────────────────┐
              │ WindowServerEventMailbox  │
              │  (NSLock Synchronized)    │
              │  - Coalesces per WID      │
              │  - Preserves First-Seen   │
              └─────────────┬─────────────┘
                            │
                            ▼
              ┌───────────────────────────┐
              │  Coalescing Timer (8ms)   │
              │  (Serial Queue Integration│
              └─────────────┬─────────────┘
                            │
                            ▼
     ┌───────────────────────────────────────────────┐
     │ Target Queue (MainActor / LiveWindowManager)  │
     │   handleWindowServerEvents([events])          │
     └───────────────────────────────────────────────┘
```

1. **Non-Blocking C Callback**: The C callback `OmniBridge_RegisterConnectionNotifyProc` must execute in $< 5\,\mu\text{s}$. It extracts the `wid` from raw event data, forms a `WindowServerEvent`, and inserts it into the thread-safe `WindowServerEventMailbox`.
2. **Mailbox Coalescing**:
   - If a window receives 50 `.moved` events within a single 8ms window (common during user dragging), the mailbox overwrites previous updates for that window with the latest geometry/event, preventing compositor starvation.
   - Distinct windows are queued independently without dropping.
3. **Timer-Driven Drain (Display Link Lockstep)**: An 8ms `DispatchSourceTimer` drains the mailbox and dispatches a batch of deduplicated events onto the target serial queue or `@MainActor`.
4. **Swift 6 Strict Concurrency**: `WindowServerEventMailbox` is marked `@unchecked Sendable` with complete internal mutual exclusion via `NSLock`. `WindowServerEventObserver` is `@unchecked Sendable` managing its lifecycle safely.

---

### 3.2 Detailed Swift Implementation: `Sources/OmniCore/WindowServerEventObserver.swift`

```swift
import Foundation
import CoreGraphics
import OmniBridge

// MARK: - WindowServerEvent

/// Strongly-typed event representation for WindowServer notifications.
public enum WindowServerEvent: Sendable, Equatable, Hashable {
    case moved(wid: UInt32, frame: CGRect)
    case resized(wid: UInt32, frame: CGRect)
    case ordered(wid: UInt32)
    case focusOrSpaceChanged(wid: UInt32)
    case spaceChanged

    /// Target window ID associated with this event (0 for global space change).
    public var wid: UInt32 {
        switch self {
        case .moved(let wid, _): return wid
        case .resized(let wid, _): return wid
        case .ordered(let wid): return wid
        case .focusOrSpaceChanged(let wid): return wid
        case .spaceChanged: return 0
        }
    }

    /// Convenience constructor for moved event without explicit frame.
    public static func moved(wid: UInt32) -> WindowServerEvent {
        .moved(wid: wid, frame: .zero)
    }

    /// Convenience constructor for resized event without explicit frame.
    public static func resized(wid: UInt32) -> WindowServerEvent {
        .resized(wid: wid, frame: .zero)
    }

    /// Maps a raw SkyLight notification event ID and target window ID to a typed event.
    public static func from(slsEvent: UInt32, wid: UInt32 = 0) -> WindowServerEvent? {
        switch slsEvent {
        case kOmniSLSNotifyWindowMoved: // 806
            return .moved(wid: wid, frame: .zero)
        case kOmniSLSNotifyWindowResized: // 807
            return .resized(wid: wid, frame: .zero)
        case kOmniSLSNotifyWindowOrdered: // 808
            return .ordered(wid: wid)
        case kOmniSLSNotifyWindowFocusChanged: // 1508
            return wid == 0 ? .spaceChanged : .focusOrSpaceChanged(wid: wid)
        default:
            return nil
        }
    }
}

// MARK: - WindowServerEventMailbox

/// Thread-safe coalescing mailbox that stores incoming WindowServer events,
/// deduplicating redundant updates per window ID while preserving ordering across distinct windows.
public final class WindowServerEventMailbox: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [UInt32: WindowServerEvent] = [:]
    private var order: [UInt32] = []

    public init() {}

    /// Posts an event into the mailbox, overwriting any previous pending event for the same window.
    public func post(_ event: WindowServerEvent) {
        lock.lock()
        defer { lock.unlock() }
        let key = event.wid
        if events[key] == nil {
            order.append(key)
        }
        events[key] = event
    }

    /// Atomically drains all pending events and clears the mailbox.
    public func drain() -> [WindowServerEvent] {
        lock.lock()
        defer { lock.unlock() }
        guard !order.isEmpty else { return [] }

        var result: [WindowServerEvent] = []
        result.reserveCapacity(order.count)
        for key in order {
            if let ev = events[key] {
                result.append(ev)
            }
        }
        events.removeAll(keepingCapacity: true)
        order.removeAll(keepingCapacity: true)
        return result
    }

    /// True if the mailbox currently holds zero pending events.
    public var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return events.isEmpty
    }

    /// Total number of coalesced windows currently pending in the mailbox.
    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return events.count
    }
}

// MARK: - WindowServerEventDelegate

/// Delegate protocol receiving coalesced batches of WindowServer notifications.
public protocol WindowServerEventDelegate: AnyObject, Sendable {
    func handleWindowServerEvents(_ events: [WindowServerEvent])
}

// MARK: - WindowServerEventObserver

/// Observes low-level SkyLight WindowServer notifications (806, 807, 808, 1508),
/// coalesces high-frequency bursts via an internal mailbox, and dispatches batched
/// events to delegates or handler closures.
public final class WindowServerEventObserver: @unchecked Sendable {

    public let connectionID: Int32
    public let mailbox: WindowServerEventMailbox
    public weak var delegate: WindowServerEventDelegate?
    public var onEventsDispatched: (@Sendable ([WindowServerEvent]) -> Void)?

    private let queue: DispatchQueue
    private let lock = NSLock()
    private var coalescingTimer: DispatchSourceTimer?
    private var isRunning: Bool = false
    private var trackedWindows: Set<UInt32> = []

    /// Coalescing interval in milliseconds (defaults to 8.0ms / ~120Hz display refresh).
    public let coalescingIntervalMs: Double

    public init(
        connectionID: Int32 = WindowServerConnection.current.connectionID,
        coalescingIntervalMs: Double = 8.0,
        queue: DispatchQueue = DispatchQueue(label: "com.omniblack.windowserver.events", qos: .userInteractive)
    ) {
        self.connectionID = connectionID
        self.coalescingIntervalMs = coalescingIntervalMs
        self.queue = queue
        self.mailbox = WindowServerEventMailbox()
    }

    deinit {
        stop()
    }

    /// Starts observing WindowServer notifications and arms the coalescing pipeline.
    public func start() {
        lock.lock()
        defer { lock.unlock() }
        guard !isRunning, connectionID > 0 else { return }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        // Register connection notification procs
        let eventsToWatch: [UInt32] = [
            kOmniSLSNotifyWindowMoved,
            kOmniSLSNotifyWindowResized,
            kOmniSLSNotifyWindowOrdered,
            kOmniSLSNotifyWindowFocusChanged
        ]

        for ev in eventsToWatch {
            _ = OmniBridge_RegisterConnectionNotifyProc(connectionID, omniWindowNotifyProcCallback, ev, selfPtr)
        }

        // Setup coalescing timer
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let interval = DispatchTimeInterval.milliseconds(Int(coalescingIntervalMs))
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in
            self?.flushMailbox()
        }
        timer.resume()
        self.coalescingTimer = timer
        self.isRunning = true
    }

    /// Stops observing notifications and cancels the coalescing timer.
    public func stop() {
        lock.lock()
        defer { lock.unlock() }
        guard isRunning else { return }

        isRunning = false
        if let timer = coalescingTimer {
            timer.cancel()
            coalescingTimer = nil
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let eventsToWatch: [UInt32] = [
            kOmniSLSNotifyWindowMoved,
            kOmniSLSNotifyWindowResized,
            kOmniSLSNotifyWindowOrdered,
            kOmniSLSNotifyWindowFocusChanged
        ]

        for ev in eventsToWatch {
            _ = OmniBridge_RemoveConnectionNotifyProc(connectionID, omniWindowNotifyProcCallback, ev, selfPtr)
        }
    }

    /// Updates the list of application window IDs for which WindowServer should deliver notifications.
    public func updateTrackedWindows(_ windowIDs: [UInt32]) {
        lock.lock()
        defer { lock.unlock() }
        let newSet = Set(windowIDs.filter { $0 > 0 })
        guard newSet != trackedWindows, connectionID > 0 else { return }
        trackedWindows = newSet

        let array = Array(newSet)
        if !array.isEmpty {
            _ = OmniBridge_RequestNotificationsForWindows(connectionID, array, Int32(array.count))
        }
    }

    /// Synchronously flushes and drains the mailbox, dispatching to delegate and handler.
    public func flushMailbox() {
        let events = mailbox.drain()
        guard !events.isEmpty else { return }

        delegate?.handleWindowServerEvents(events)
        onEventsDispatched?(events)
    }

    /// Internal handler invoked directly by the C notification callback.
    fileprivate func handleRawNotification(eventType: UInt32, data: UnsafeRawPointer?, length: Int) {
        var wid: UInt32 = 0
        if let data = data, length >= MemoryLayout<UInt32>.size {
            wid = data.assumingMemoryBound(to: UInt32.self).pointee
        }

        if let event = WindowServerEvent.from(slsEvent: eventType, wid: wid) {
            mailbox.post(event)
        }
    }
}

// MARK: - C Callback Trampoline

private func omniWindowNotifyProcCallback(
    eventType: UInt32,
    eventData: UnsafeRawPointer?,
    dataLength: Int,
    userData: UnsafeMutableRawPointer?
) {
    guard let userData = userData else { return }
    let observer = Unmanaged<WindowServerEventObserver>.fromOpaque(userData).takeUnretainedValue()
    observer.handleRawNotification(eventType: eventType, data: eventData, length: dataLength)
}
```

---

## 4. Component 3: Test Architecture & Verification Suites

### 4.1 Suite 1: `BorderGeometryTests`

**Target Path**: `Tests/OmniCoreTests/BorderGeometryTests.swift`  
**Test Framework**: Swift Testing (`@Suite`, `@Test`, `#expect`)  
**Objective**: Guarantee that clearance calculation, surface expansion, physical pixel rounding, and zero-width edge cases never violate physical pixel alignment or cause window clipping.

```swift
import Testing
import CoreGraphics
import Foundation
@testable import OmniCore

@Suite("OmniCore Gen6: Border Geometry & Clearance Tests")
struct BorderGeometryTests {

    @Test("Clearance Calculation: Physical pixel ceiling rounding across scales")
    func testClearanceCalculation() {
        // scale 2.0 (Retina display):
        // width 2.5pt -> ceil(2.5 * 2.0)/2.0 = ceil(5.0)/2.0 = 2.5pt (5 physical px)
        #expect(BorderGeometry.clearance(width: 2.5, scale: 2.0) == 2.5)

        // width 2.25pt -> ceil(2.25 * 2.0)/2.0 = ceil(4.5)/2.0 = 5.0/2.0 = 2.5pt (5 physical px)
        #expect(BorderGeometry.clearance(width: 2.25, scale: 2.0) == 2.5)

        // scale 1.0 (Standard 1080p display):
        // width 2.25pt -> ceil(2.25 * 1.0)/1.0 = 3.0pt (3 physical px)
        #expect(BorderGeometry.clearance(width: 2.25, scale: 1.0) == 3.0)

        // scale 3.0 (Liquid Retina / 3x):
        // width 2.1pt -> ceil(2.1 * 3.0)/3.0 = ceil(6.3)/3.0 = 7.0/3.0 = 2.3333333333pt
        let c3 = BorderGeometry.clearance(width: 2.1, scale: 3.0)
        #expect(abs(c3 - (7.0 / 3.0)) < 1e-6)
    }

    @Test("Surface Expansion: Symmetrical expansion around window frame by clearance")
    func testSurfaceExpansion() {
        let winFrame = CGRect(x: 100, y: 200, width: 800, height: 600)
        let resolved = BorderGeometry.resolve(windowFrame: winFrame, rimWidth: 3.0, scale: 2.0)
        let expectedClearance: CGFloat = 3.0 // ceil(3.0 * 2)/2 = 3.0

        #expect(resolved.clearance == expectedClearance)
        #expect(resolved.surfaceFrame.origin.x == 100 - expectedClearance)
        #expect(resolved.surfaceFrame.origin.y == 200 - expectedClearance)
        #expect(resolved.surfaceFrame.width == 800 + (2 * expectedClearance))
        #expect(resolved.surfaceFrame.height == 600 + (2 * expectedClearance))

        // Invariant: rimBounds inside surfaceFrame starts exactly at (c, c)
        #expect(resolved.rimBounds.origin.x == expectedClearance)
        #expect(resolved.rimBounds.origin.y == expectedClearance)
        #expect(resolved.rimBounds.width == 800)
        #expect(resolved.rimBounds.height == 600)
    }

    @Test("Pixel Rounding: Coordinates snap exactly to physical backing scale boundaries")
    func testPixelRounding() {
        let rect = CGRect(x: 10.333, y: 20.666, width: 100.125, height: 200.75)
        let rounded = rect.roundedToPhysicalPixels(scale: 2.0)

        // On scale 2.0, coordinates must be multiples of 0.5
        #expect(abs(rounded.origin.x - 10.5) < 1e-6)
        #expect(abs(rounded.origin.y - 20.5) < 1e-6)
        #expect(abs(rounded.maxX - 110.5) < 1e-6)
        #expect(abs(rounded.maxY - 221.5) < 1e-6)
    }

    @Test("Zero-Width Edge Cases: Zero or negative rim width produces zero clearance")
    func testZeroWidthEdgeCases() {
        #expect(BorderGeometry.clearance(width: 0.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: -5.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: 0.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: -1.0) == 0.0)

        let zeroGeometry = BorderGeometry.resolve(
            windowFrame: CGRect(x: 50, y: 50, width: 500, height: 400),
            rimWidth: 0.0,
            scale: 2.0
        )
        #expect(zeroGeometry.clearance == 0.0)
        #expect(zeroGeometry.surfaceFrame == CGRect(x: 50, y: 50, width: 500, height: 400))
        #expect(zeroGeometry.rimBounds == CGRect(x: 0, y: 0, width: 500, height: 400))
    }

    @Test("High-DPI Multi-Display Consistency: Physical pixel product is always an exact integer")
    func testHighDPIBackingScales() {
        let scales: [CGFloat] = [1.0, 1.25, 1.5, 2.0, 2.5, 3.0]
        let testWidths: [CGFloat] = [1.0, 1.5, 2.0, 2.5, 3.3, 4.7]

        for scale in scales {
            for width in testWidths {
                let clearance = BorderGeometry.clearance(width: width, scale: scale)
                #expect(clearance >= width)
                let pixelCount = clearance * scale
                #expect(abs(pixelCount.rounded() - pixelCount) < 1e-6, "Pixel count \(pixelCount) was not an integer at scale \(scale)")
            }
        }
    }
}
```

---

### 4.2 Suite 2: `WindowServerEventObserverTests`

**Target Path**: `Tests/OmniCoreTests/WindowServerEventObserverTests.swift`  
**Test Framework**: Swift Testing (`@Suite`, `@Test`, `#expect`)  
**Objective**: Verify mapping of SLS notification codes, mailbox coalescing deduplication, multi-window independence, concurrent thread safety, and timer draining.

```swift
import Testing
import CoreGraphics
import Foundation
@testable import OmniCore

@Suite("OmniCore Gen6: WindowServer SLS Event Observer & Mailbox Tests")
struct WindowServerEventObserverTests {

    @Test("Notification Mapping: Translates SLS event IDs to typed events")
    func testNotificationMapping() {
        #expect(WindowServerEvent.from(slsEvent: 806, wid: 10) == .moved(wid: 10))
        #expect(WindowServerEvent.from(slsEvent: 807, wid: 20) == .resized(wid: 20))
        #expect(WindowServerEvent.from(slsEvent: 808, wid: 30) == .ordered(wid: 30))
        #expect(WindowServerEvent.from(slsEvent: 1508, wid: 0) == .spaceChanged)
        #expect(WindowServerEvent.from(slsEvent: 1508, wid: 40) == .focusOrSpaceChanged(wid: 40))
        #expect(WindowServerEvent.from(slsEvent: 9999, wid: 50) == nil)
    }

    @Test("Mailbox Coalescing: Rapid redundant events coalesce to latest event per window")
    func testMailboxCoalescing() {
        let mailbox = WindowServerEventMailbox()
        for i in 0..<50 {
            mailbox.post(.moved(wid: 100, frame: CGRect(x: CGFloat(i * 2), y: 0, width: 400, height: 300)))
        }

        let coalesced = mailbox.drain()
        #expect(coalesced.count == 1)
        if case .moved(let wid, let frame) = coalesced[0] {
            #expect(wid == 100)
            #expect(frame.origin.x == 98.0) // Latest event preserved
        } else {
            Issue.record("Expected .moved event")
        }
    }

    @Test("Multi-Window Independence: Distinct windows coalesce into distinct entries")
    func testMultiWindowCoalescing() {
        let mailbox = WindowServerEventMailbox()
        mailbox.post(.moved(wid: 1, frame: .zero))
        mailbox.post(.moved(wid: 2, frame: .zero))
        mailbox.post(.moved(wid: 1, frame: CGRect(x: 10, y: 10, width: 10, height: 10)))

        let coalesced = mailbox.drain()
        #expect(coalesced.count == 2)
        #expect(coalesced[0].wid == 1) // First-seen insertion order preserved
        #expect(coalesced[1].wid == 2)
    }

    @Test("Thread Safety: Concurrent event ingestion maintains mailbox integrity")
    func testConcurrentMailboxIngestion() async {
        let mailbox = WindowServerEventMailbox()
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<10 {
                group.addTask {
                    for j in 0..<100 {
                        let wid = UInt32(i * 100 + j)
                        mailbox.post(.resized(wid: wid, frame: CGRect(x: 0, y: 0, width: 100, height: 100)))
                    }
                }
            }
        }
        let events = mailbox.drain()
        #expect(!events.isEmpty)
        #expect(mailbox.drain().isEmpty) // Subsequent drain is empty
    }

    @Test("Observer Lifecycle: Start and Stop Idempotency")
    func testObserverLifecycle() {
        let observer = WindowServerEventObserver(connectionID: 1)
        observer.start()
        observer.start() // Idempotent start
        #expect(observer.mailbox.isEmpty)
        observer.stop()
        observer.stop() // Idempotent stop
    }

    @Test("Tracked Windows Update: Registration does not throw or crash")
    func testTrackedWindowsUpdate() {
        let observer = WindowServerEventObserver(connectionID: 1)
        observer.updateTrackedWindows([101, 102, 103])
        observer.updateTrackedWindows([101, 104])
        #expect(observer.mailbox.isEmpty)
    }
}
```

---

## 5. Audit & Updates for Existing Test Suites

### 5.1 Audit of `Tests/OmniCoreTests/Phase4Tests.swift`

`Phase4Tests.swift` currently tests `HardwareBorderView`, `HardwareBorderWindow`, and `HardwareBorderManager`. Under the Gen 6 architecture, border rendering is refactored from direct root layer rendering to an inset `rimLayer` sublayer, and window geometry is decoupled into `windowFrame` (target application bounds) and `surfaceFrame` (expanded by clearance to prevent clipping).

#### Required Modifications:

1. **`testHardwareBorderViewLayerProperties` (lines 16–47)**:
   - *Current Code*: Inspects `view.layer?.rimWidth`, `view.layer?.cornerRadii`.
   - *Issue*: In the new design, `view.layer` is an unclipped root container (`backgroundColor = .clear`, `masksToBounds = false`), and `view.rimLayer` hosts the private rim properties with `.continuous` corner curve.
   - *Modification*:
     ```swift
     @Test("HardwareBorderView: Initializes Layer With Native Rim Properties")
     func testHardwareBorderViewLayerProperties() {
         let frame = CGRect(x: 0, y: 0, width: 400, height: 300)
         let view = HardwareBorderView(
             frame: frame,
             cornerRadius: 12.0,
             rimWidth: 3.0,
             focusedColor: HardwareBorderView.defaultFocusedColor,
             unfocusedColor: HardwareBorderView.defaultUnfocusedColor,
             focusState: .focused
         )

         #expect(view.wantsLayer == true)
         guard let layer = view.layer else {
             #expect(Bool(false), "Layer must be present")
             return
         }
         #expect(layer.masksToBounds == false)
         #expect(view.rimLayer != nil)
         #expect(view.rimLayer.cornerCurve == .continuous)

         if omniwm_layer_border_available() {
             #expect(view.rimLayer.rimWidth == 3.0)
             #expect(view.rimLayer.rimOpacity == 1.0)
             #expect(view.rimLayer.rimColor != nil)
             let radii = view.rimLayer.cornerRadii
             #expect(radii.topLeft.width == 12.0)
             #expect(radii.bottomRight.height == 12.0)
         } else {
             #expect(view.rimLayer.borderWidth == 3.0)
             #expect(view.rimLayer.cornerRadius == 12.0)
             #expect(view.rimLayer.opacity == 1.0)
         }
     }
     ```

2. **`testHardwareBorderViewFocusTransitions` (lines 49–76)**:
   - *Current Code*: Checks `view.layer?.rimOpacity`.
   - *Modification*: Update assertions to inspect `view.rimLayer.rimOpacity` and `view.rimLayer.rimWidth`.

3. **`testHardwareBorderWindowAttachDetach` (lines 98–122)**:
   - *Current Code*: Lines 107 and 113 assert `window.frame == rect` and `window.frame == movedRect`.
   - *Issue*: `window.frame` now equals `surfaceFrame` (which is expanded by clearance). The target window bounds are tracked in `window.windowFrame`.
   - *Modification*:
     ```swift
     @Test("HardwareBorderWindow: Attach and Detach Manages Target and Movement Group")
     func testHardwareBorderWindowAttachDetach() {
         let rect = CGRect(x: 200, y: 200, width: 800, height: 600)
         let window = HardwareBorderWindow(frame: .zero)

         // Attach to simulated target window ID 1001
         window.attach(to: 1001, frame: rect, focusState: .focused)
         #expect(window.targetWindowID == 1001)
         #expect(window.isAttached == true)
         #expect(window.windowFrame == rect)
         let expectedClearance = BorderGeometry.clearance(width: window.borderWidth, scale: window.backingScaleFactor)
         #expect(window.frame == rect.insetBy(dx: -expectedClearance, dy: -expectedClearance).roundedToPhysicalPixels(scale: window.backingScaleFactor))
         #expect(window.focusState == .focused)

         // Update frame
         let movedRect = CGRect(x: 300, y: 250, width: 850, height: 620)
         window.updateFrame(movedRect)
         #expect(window.windowFrame == movedRect)
         #expect(window.frame == movedRect.insetBy(dx: -expectedClearance, dy: -expectedClearance).roundedToPhysicalPixels(scale: window.backingScaleFactor))

         // Detach
         window.detach()
         #expect(window.targetWindowID == 0)
         #expect(window.isAttached == false)

         window.close()
     }
     ```

4. **`testHardwareBorderManagerFocusSwitching` (lines 125–154)**:
   - *Current Code*: Line 138 asserts `manager.activeBorderWindow?.frame == frame501`; line 145 asserts `manager.activeBorderWindow?.frame == frame502`.
   - *Modification*: Change `frame` assertions to `windowFrame`:
     ```swift
     #expect(manager.activeBorderWindow?.windowFrame == frame501)
     ...
     #expect(manager.activeBorderWindow?.windowFrame == frame502)
     ```

---

### 5.2 Audit of `Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift`

#### Required Modifications:

1. **`testInactiveWindowUpdatesAndInvalidBoundsFallback` (lines 208–247)**:
   - *Current Code (lines 218 & 224)*:
     ```swift
     #expect(manager.activeBorderWindow?.frame == validFrame)
     ...
     #expect(manager.activeBorderWindow?.frame == validFrame, "Active border frame was corrupted by update for inactive window!")
     ```
   - *Issue*: `activeBorderWindow?.frame` is the expanded `surfaceFrame`. Asserting equality against unexpanded `validFrame` will fail once surface clearance is active.
   - *Modification*:
     ```swift
     #expect(manager.activeBorderWindow?.windowFrame == validFrame)
     ...
     #expect(manager.activeBorderWindow?.windowFrame == validFrame, "Active border frame was corrupted by update for inactive window!")
     ```
   - *Additional Invariant*: Also assert that `surfaceFrame` reflects the physical expansion:
     ```swift
     let clearance = BorderGeometry.clearance(width: manager.rimWidth, scale: manager.activeBorderWindow?.backingScaleFactor ?? 2.0)
     #expect(manager.activeBorderWindow?.frame == validFrame.insetBy(dx: -clearance, dy: -clearance).roundedToPhysicalPixels(scale: manager.activeBorderWindow?.backingScaleFactor ?? 2.0))
     ```

---

## 6. Implementation Checklist & Verification Method

### 6.1 Downstream Implementation Checklist
- [ ] In `Sources/OmniBridge/include/OmniBridge.h`:
  - Add defines: `kOmniSLSNotifyWindowMoved` (806), `kOmniSLSNotifyWindowResized` (807), `kOmniSLSNotifyWindowOrdered` (808), `kOmniSLSNotifyWindowFocusChanged` (1508).
  - Add function prototypes: `OmniBridge_CopyWindowCornerRadii`, `OmniBridge_CopyWindowCornerRadiiWithConnection`, `OmniBridge_RegisterConnectionNotifyProc`, `OmniBridge_RemoveConnectionNotifyProc`, `OmniBridge_RequestNotificationsForWindows`.
- [ ] In `Sources/OmniBridge/OmniBridge.c`:
  - Add symbol resolution for SLS window query and iterator functions.
  - Implement `OmniBridge_CopyWindowCornerRadii` with full `CFRelease` lifecycle.
  - Implement notification registration and window request functions.
- [ ] In `Sources/OmniCore/WindowServerEventObserver.swift`:
  - Implement `WindowServerEvent` enum with `.moved`, `.resized`, `.ordered`, `.focusOrSpaceChanged`, `.spaceChanged`.
  - Implement `WindowServerEventMailbox` with `NSLock` coalescing per window ID.
  - Implement `WindowServerEventObserver` with timer-based flushing and `@convention(c)` trampoline.
- [ ] In `Tests/OmniCoreTests/BorderGeometryTests.swift`:
  - Implement the 5 unit tests verifying clearance, expansion, pixel rounding, zero width, and high-DPI scaling.
- [ ] In `Tests/OmniCoreTests/WindowServerEventObserverTests.swift`:
  - Implement the 6 unit tests verifying notification mapping, mailbox coalescing, concurrency, and lifecycle.
- [ ] In `Tests/OmniCoreTests/Phase4Tests.swift`:
  - Update lines 16–47 (`view.rimLayer`), lines 107 & 113 (`windowFrame`), lines 138 & 145 (`windowFrame`).
- [ ] In `Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift`:
  - Update lines 218 & 224 to assert against `windowFrame`.

### 6.2 Independent Verification Commands
```bash
# 1. Compile in debug and release modes with Swift 6 strict concurrency checks
swift build
swift build -c release

# 2. Run new test suites
swift test --filter BorderGeometryTests
swift test --filter WindowServerEventObserverTests

# 3. Run updated existing test suites
swift test --filter Phase4Tests
swift test --filter SingleBorderConcurrencyAndLeakStressTests

# 4. Run entire test suite
swift test
```
