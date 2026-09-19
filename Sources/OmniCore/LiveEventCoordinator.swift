import Foundation
import CoreGraphics
import AppKit
import ApplicationServices
import OmniBridge

// MARK: - LiveEventCoordinator

/// Coordinates live system event ingestion across NSWorkspace notifications,
/// per-application AXObserver callbacks, display hardware reconfigurations,
/// and global keyboard shortcut event taps.
public final class LiveEventCoordinator: @unchecked Sendable {
    private let lock = NSLock()

    public let windowManager: LiveWindowManager
    public private(set) var isRunning: Bool = false

    // State Tracking
    private var appObservers: [pid_t: AXObserver] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var screenParamObserver: NSObjectProtocol?
    private var eventTapPort: CFMachPort?
    private var eventTapRunLoopSource: CFRunLoopSource?
    private var isDisplayCallbackRegistered: Bool = false

    // Keyboard Shortcuts Option
    public var enableShortcuts: Bool

    // Function pointer to private HIServices _AXUIElementGetWindow
    private static let axGetWindowFunction: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = {
        guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY) else {
            return nil
        }
        guard let sym = dlsym(handle, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)
    }()

    public init(
        windowManager: LiveWindowManager,
        enableShortcuts: Bool = false
    ) {
        self.windowManager = windowManager
        self.enableShortcuts = enableShortcuts
    }

    deinit {
        // Cleanup resources
    }

    // MARK: - Lifecycle

    public func start() {
        lock.lock()
        guard !isRunning else {
            lock.unlock()
            return
        }
        isRunning = true
        let shouldRegisterTap = enableShortcuts
        lock.unlock()

        // 1. Initial display geometry setup
        windowManager.refreshDisplayGeometries()

        // 2. Register NSWorkspace lifecycle notifications
        registerWorkspaceNotifications()

        // 3. Attach AXObservers to currently active applications
        attachAXObserversToRunningApps()

        // 4. Register display reconfiguration notifications
        registerDisplayCallbacks()

        // 5. Optionally register global event tap for keybindings
        if shouldRegisterTap {
            registerEventTap()
        }
    }

    public func stop() {
        lock.lock()
        guard isRunning else {
            lock.unlock()
            return
        }
        isRunning = false

        let wObs = workspaceObservers
        workspaceObservers.removeAll()

        let sObs = screenParamObserver
        screenParamObserver = nil

        let aObs = appObservers
        appObservers.removeAll()

        let dispReg = isDisplayCallbackRegistered
        isDisplayCallbackRegistered = false

        let port = eventTapPort
        let source = eventTapRunLoopSource
        eventTapPort = nil
        eventTapRunLoopSource = nil
        lock.unlock()

        // Remove workspace observers
        for token in wObs {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }

        if let scrToken = sObs {
            NotificationCenter.default.removeObserver(scrToken)
        }

        // Remove AX observers
        for (_, obs) in aObs {
            let src = AXObserverGetRunLoopSource(obs)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
        }

        // Remove display callback
        if dispReg {
            CGDisplayRemoveReconfigurationCallback(liveDisplayReconfigCallback, Unmanaged.passUnretained(self).toOpaque())
        }

        // Disable event tap
        if let p = port, let src = source {
            CGEvent.tapEnable(tap: p, enable: false)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
        }
    }

    // MARK: - Window ID Resolution

    public static func getWindowID(from element: AXUIElement) -> CGWindowID? {
        if let fn = axGetWindowFunction {
            var wid: CGWindowID = 0
            if fn(element, &wid) == .success && wid > 0 {
                return wid
            }
        }
        return nil
    }

    // MARK: - Event Ingestion Handlers

    public func handleAppActivated(pid: pid_t) {
        attachAXObserver(to: pid)

        // Query frontmost window
        let appElem = AXUIElementCreateApplication(pid)
        var focusedWinRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedWinRef) == .success,
           let winElem = focusedWinRef, CFGetTypeID(winElem) == AXUIElementGetTypeID() {
            let elem = winElem as! AXUIElement
            if let wid = Self.getWindowID(from: elem) {
                windowManager.handleWindowFocused(wid: wid)
                return
            }
        }

        // Fallback: search window list for frontmost window of this PID
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        if let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] {
            for dict in list {
                if let wpid = (dict[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, wpid == pid,
                   let wid = (dict[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                   let layer = (dict[kCGWindowLayer as String] as? NSNumber)?.int32Value, layer == 0 {
                    windowManager.handleWindowFocused(wid: wid)
                    break
                }
            }
        }
    }

    public func handleAppTerminated(pid: pid_t) {
        detachAXObserver(for: pid)
        _ = try? windowManager.syncWithSystem(animated: true)
    }

    public func handleAXNotification(notification: String, element: AXUIElement) {
        guard let wid = Self.getWindowID(from: element) else {
            // Fallback for creation / destruction if ID cannot be extracted from AX
            if notification == kAXWindowCreatedNotification ||
               notification == kAXUIElementDestroyedNotification {
                _ = try? windowManager.syncWithSystem(animated: true)
            }
            return
        }

        switch notification {
        case kAXWindowCreatedNotification:
            var pid: pid_t = 0
            AXUIElementGetPid(element, &pid)

            var bounds = CGRect(x: 100, y: 100, width: 800, height: 600)
            var posVal: CFTypeRef?
            var sizeVal: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posVal) == .success,
               AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal) == .success,
               let pos = posVal, let size = sizeVal,
               CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() {
                var pt = CGPoint.zero
                var sz = CGSize.zero
                AXValueGetValue(pos as! AXValue, .cgPoint, &pt)
                AXValueGetValue(size as! AXValue, .cgSize, &sz)
                bounds = CGRect(origin: pt, size: sz)
            }

            var titleVal: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleVal)
            let title = titleVal as? String

            let info = WindowInfo(
                id: wid,
                owningPID: pid,
                level: 0,
                bounds: bounds,
                title: title
            )
            windowManager.handleWindowCreated(window: info, animated: true)

        case kAXUIElementDestroyedNotification:
            windowManager.handleWindowDestroyed(wid: wid, animated: true)

        case kAXFocusedWindowChangedNotification:
            windowManager.handleWindowFocused(wid: wid)

        default:
            break
        }
    }

    public func handleDisplayReconfiguration(displayID: CGDirectDisplayID, flags: CGDisplayChangeSummaryFlags) {
        windowManager.refreshDisplayGeometries()
        _ = try? windowManager.syncWithSystem(animated: false)
    }

    // MARK: - Private Observers Setup

    private func registerWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter

        let actToken = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.handleAppActivated(pid: app.processIdentifier)
        }
        workspaceObservers.append(actToken)

        let launchToken = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.attachAXObserver(to: app.processIdentifier)
        }
        workspaceObservers.append(launchToken)

        let termToken = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.handleAppTerminated(pid: app.processIdentifier)
        }
        workspaceObservers.append(termToken)

        let hideToken = center.addObserver(
            forName: NSWorkspace.didHideApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            _ = try? self?.windowManager.syncWithSystem(animated: true)
        }
        workspaceObservers.append(hideToken)

        let unhideToken = center.addObserver(
            forName: NSWorkspace.didUnhideApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            _ = try? self?.windowManager.syncWithSystem(animated: true)
        }
        workspaceObservers.append(unhideToken)
    }

    private func attachAXObserversToRunningApps() {
        for app in NSWorkspace.shared.runningApplications {
            if app.activationPolicy == .regular {
                attachAXObserver(to: app.processIdentifier)
            }
        }
    }

    private func attachAXObserver(to pid: pid_t) {
        lock.lock()
        if appObservers[pid] != nil || pid == getpid() {
            lock.unlock()
            return
        }
        lock.unlock()

        let appElement = AXUIElementCreateApplication(pid)

        var observer: AXObserver?
        let status = AXObserverCreate(pid, liveAXObserverCallback, &observer)
        guard status == .success, let obs = observer else { return }

        let context = Unmanaged.passUnretained(self).toOpaque()

        AXObserverAddNotification(obs, appElement, kAXWindowCreatedNotification as CFString, context)
        AXObserverAddNotification(obs, appElement, kAXUIElementDestroyedNotification as CFString, context)
        AXObserverAddNotification(obs, appElement, kAXFocusedWindowChangedNotification as CFString, context)

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)

        lock.lock()
        appObservers[pid] = obs
        lock.unlock()
    }

    private func detachAXObserver(for pid: pid_t) {
        lock.lock()
        let obs = appObservers.removeValue(forKey: pid)
        lock.unlock()

        if let o = obs {
            let source = AXObserverGetRunLoopSource(o)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    private func registerDisplayCallbacks() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if CGDisplayRegisterReconfigurationCallback(liveDisplayReconfigCallback, context) == .success {
            isDisplayCallbackRegistered = true
        }

        let scrToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.windowManager.refreshDisplayGeometries()
            _ = try? self?.windowManager.syncWithSystem(animated: false)
        }
        screenParamObserver = scrToken
    }

    // MARK: - Global Keybinding Event Tap

    private func registerEventTap() {
        let eventMask = (1 << CGEventType.keyDown.rawValue)
        let context = Unmanaged.passUnretained(self).toOpaque()

        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: liveEventTapCallback,
            userInfo: context
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        self.eventTapPort = port
        self.eventTapRunLoopSource = source
    }

    public func handleKeyCommand(keyCode: Int64, flags: CGEventFlags) -> Bool {
        let isCmd = flags.contains(.maskCommand)
        let isAlt = flags.contains(.maskAlternate)
        let isShift = flags.contains(.maskShift)

        guard isCmd && isAlt else { return false }

        // Key codes: H=4, J=38, K=40, L=37, Return=36, F=3, R=15
        switch keyCode {
        case 4: // H (Left)
            if isShift {
                return windowManager.handleSwap(direction: .left)
            } else {
                return windowManager.handleDirectionalMove(direction: .left) != nil
            }

        case 38: // J (Down)
            if isShift {
                return windowManager.handleSwap(direction: .down)
            } else {
                return windowManager.handleDirectionalMove(direction: .down) != nil
            }

        case 40: // K (Up)
            if isShift {
                return windowManager.handleSwap(direction: .up)
            } else {
                return windowManager.handleDirectionalMove(direction: .up) != nil
            }

        case 37: // L (Right)
            if isShift {
                return windowManager.handleSwap(direction: .right)
            } else {
                return windowManager.handleDirectionalMove(direction: .right) != nil
            }

        case 36: // Return (Toggle Fullscreen Zoom)
            _ = windowManager.toggleFullscreen()
            return true

        case 3: // F (Toggle Floating)
            _ = windowManager.toggleFloating()
            return true

        case 15: // R (Reset Splits)
            windowManager.resetSplits()
            return true

        default:
            return false
        }
    }
}

// MARK: - Global C Callbacks

private func liveAXObserverCallback(
    observer: AXObserver,
    element: AXUIElement,
    notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon = refcon else { return }
    let coordinator = Unmanaged<LiveEventCoordinator>.fromOpaque(refcon).takeUnretainedValue()
    let notifStr = notification as String
    coordinator.handleAXNotification(notification: notifStr, element: element)
}

private func liveDisplayReconfigCallback(
    displayID: CGDirectDisplayID,
    flags: CGDisplayChangeSummaryFlags,
    userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo = userInfo else { return }
    let coordinator = Unmanaged<LiveEventCoordinator>.fromOpaque(userInfo).takeUnretainedValue()
    if !flags.contains(.beginConfigurationFlag) {
        coordinator.handleDisplayReconfiguration(displayID: displayID, flags: flags)
    }
}

private func liveEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let coordinator = Unmanaged<LiveEventCoordinator>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        return Unmanaged.passUnretained(event)
    }

    guard type == .keyDown else { return Unmanaged.passUnretained(event) }

    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags

    let handled = coordinator.handleKeyCommand(keyCode: keyCode, flags: flags)
    if handled {
        return nil // Consume event
    }

    return Unmanaged.passUnretained(event)
}
