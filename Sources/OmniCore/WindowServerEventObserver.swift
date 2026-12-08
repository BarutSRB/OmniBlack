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
        case UInt32(kOmniSLSNotifyWindowMoved): // 806
            return .moved(wid: wid, frame: .zero)
        case UInt32(kOmniSLSNotifyWindowResized): // 807
            return .resized(wid: wid, frame: .zero)
        case UInt32(kOmniSLSNotifyWindowOrdered): // 808
            return .ordered(wid: wid)
        case UInt32(kOmniSLSNotifyWindowFocusChanged): // 1508
            return wid == 0 ? .spaceChanged : .focusOrSpaceChanged(wid: wid)
        default:
            return nil
        }
    }
}

// MARK: - WindowServerEventMailbox

/// Thread-safe coalescing mailbox that stores incoming WindowServer events,
/// deduplicating redundant updates by window and event kind while preserving
/// focus notifications alongside geometry changes for the same window.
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
    public weak var delegate: (any WindowServerEventDelegate)?
    public var onEventsDispatched: (@Sendable ([WindowServerEvent]) -> Void)?

    private let queue: DispatchQueue
    private let lock = NSLock()
    private var coalescingTimer: DispatchSourceTimer?
    private var isRunning: Bool = false
    private var trackedWindows: Set<UInt32> = []
    private var registeredEvents: [UInt32] = []

    private static let eventsToWatch: [UInt32] = [
        UInt32(kOmniSLSNotifyWindowMoved),
        UInt32(kOmniSLSNotifyWindowResized),
        UInt32(kOmniSLSNotifyWindowOrdered),
        UInt32(kOmniSLSNotifyWindowFocusChanged)
    ]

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
    @discardableResult
    public func start() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if isRunning { return true }
        guard connectionID > 0 else { return false }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        for eventType in Self.eventsToWatch {
            let status = OmniBridge_RegisterConnectionNotifyProc(
                connectionID,
                omniWindowNotifyProcCallback,
                eventType,
                selfPtr
            )
            guard status == .success else {
                for registeredEvent in registeredEvents {
                    _ = OmniBridge_RemoveConnectionNotifyProc(
                        connectionID,
                        omniWindowNotifyProcCallback,
                        registeredEvent,
                        selfPtr
                    )
                }
                registeredEvents.removeAll()
                return false
            }
            registeredEvents.append(eventType)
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
        return true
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
        for eventType in registeredEvents {
            _ = OmniBridge_RemoveConnectionNotifyProc(
                connectionID,
                omniWindowNotifyProcCallback,
                eventType,
                selfPtr
            )
        }
        registeredEvents.removeAll()
        trackedWindows.removeAll()
    }

    /// Updates the list of application window IDs for which WindowServer should deliver notifications.
    @discardableResult
    public func updateTrackedWindows(_ windowIDs: [UInt32]) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let newSet = Set(windowIDs.filter { $0 > 0 })
        if newSet == trackedWindows { return true }
        guard connectionID > 0 else { return false }

        let array = Array(newSet)
        if !array.isEmpty {
            let status = OmniBridge_RequestNotificationsForWindows(connectionID, array, Int32(array.count))
            guard status == .success else { return false }
        }
        trackedWindows = newSet
        return true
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
