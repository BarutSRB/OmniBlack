import Foundation
import CoreGraphics
import OmniBridge

// MARK: - KeyChord

/// Represents an immutable keyboard combination of a virtual key code and modifier flags.
public struct KeyChord: Hashable, Sendable {
    public let keyCode: CGKeyCode
    public let modifiers: CGEventFlags

    public init(keyCode: CGKeyCode, modifiers: CGEventFlags = []) {
        self.keyCode = keyCode
        // Mask to standard modifiers only: Command, Alternate (Option), Control, Shift
        self.modifiers = modifiers.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(keyCode)
        hasher.combine(modifiers.rawValue)
    }

    public static func == (lhs: KeyChord, rhs: KeyChord) -> Bool {
        lhs.keyCode == rhs.keyCode && lhs.modifiers == rhs.modifiers
    }
}

// MARK: - HotkeyAction

/// Standard actions triggered by global keyboard shortcuts.
public enum HotkeyAction: String, Sendable, CaseIterable {
    // Spatial Focus Traversal
    case focusLeft = "focus_left"
    case focusRight = "focus_right"
    case focusUp = "focus_up"
    case focusDown = "focus_down"

    // Window Swapping
    case swapLeft = "swap_left"
    case swapRight = "swap_right"
    case swapUp = "swap_up"
    case swapDown = "swap_down"

    // Physical Window Reparenting / Moving
    case moveLeft = "move_left"
    case moveRight = "move_right"
    case moveUp = "move_up"
    case moveDown = "move_down"

    // Tabbed Containers
    case groupTab = "group_tab"
    case groupTabLeft = "group_tab_left"
    case groupTabRight = "group_tab_right"
    case groupTabUp = "group_tab_up"
    case groupTabDown = "group_tab_down"
    case ungroupTab = "ungroup_tab"
    case cycleTabForward = "cycle_tab_forward"
    case cycleTabBackward = "cycle_tab_backward"

    // Window States
    case toggleFullscreen = "toggle_fullscreen"
    case toggleFloating = "toggle_floating"
    case toggleOverview = "toggle_overview"

    // Layout Manipulation
    case splitRatioGrow = "split_ratio_grow"
    case splitRatioShrink = "split_ratio_shrink"
    case toggleSplit = "toggle_split"
    case reloadConfig = "reload_config"
}

// MARK: - BindingTrigger

/// Trigger mode defining when and how a hotkey fires.
public enum BindingTrigger: Sendable, Hashable {
    case press(allowRepeat: Bool = false)
    case release
    case `repeat`
    case longPress(duration: TimeInterval = 0.4)

    public static let defaultPress = BindingTrigger.press(allowRepeat: false)
}

// MARK: - ConfiguredBinding

/// Association between a KeyChord, its trigger mode, and the target HotkeyAction.
public struct ConfiguredBinding: Sendable, Hashable {
    public let chord: KeyChord
    public let trigger: BindingTrigger
    public let action: HotkeyAction

    public init(chord: KeyChord, trigger: BindingTrigger = .press(allowRepeat: false), action: HotkeyAction) {
        self.chord = chord
        self.trigger = trigger
        self.action = action
    }
}

// MARK: - ChordState

/// Multi-key chord state machine states.
public enum ChordState: Sendable, Equatable {
    case idle
    case inChord(prefix: KeyChord, timestamp: TimeInterval)
    case inSubmap(name: String)
}

// MARK: - SkyLightHotkeyEngine

/// Global keyboard shortcut interceptor operating at the display server compositor level
/// via private SkyLight event tap with watchdog timeouts permanently disabled.
public final class SkyLightHotkeyEngine: @unchecked Sendable {
    private let lock = NSRecursiveLock()

    // Symmetrical Interception State (Feature 38 / R4)
    public private(set) var activeInterceptedKeyCodes = Set<CGKeyCode>()

    // Keybindings mapping
    private var bindings: [KeyChord: HotkeyAction] = [:]
    private var configuredBindings: [KeyChord: ConfiguredBinding] = [:]
    private var customActionHandlers: [String: @Sendable () -> Void] = [:]

    // Multi-key Chords & Submaps
    public private(set) var chordState: ChordState = .idle
    private var chordSequences: [[KeyChord]: HotkeyAction] = [:]
    private var chordPrefixes: Set<KeyChord> = []
    private var submaps: [String: [KeyChord: HotkeyAction]] = [:]

    // Release & Long-press tracking
    private var pendingReleaseKeys = Set<CGKeyCode>()
    private var pendingReleaseBindings: [CGKeyCode: HotkeyAction] = [:]
    private var longPressStartTimes: [CGKeyCode: (startTime: TimeInterval, action: HotkeyAction, duration: TimeInterval)] = [:]
    private var longPressFired = Set<CGKeyCode>()
    private var longPressTimers: [CGKeyCode: DispatchSourceTimer] = [:]

    // Modifier Transition Tracking
    public private(set) var currentFlags: CGEventFlags = []
    public var onModifierTransition: (@Sendable (CGKeyCode, CGEventFlags, Bool) -> Void)?
    public var onChordStateChanged: (@Sendable (ChordState) -> Void)?

    // Subsystems
    private weak var windowManager: LiveWindowManager?
    public let connectionID: Int32
    public var onOverviewToggle: (@Sendable () -> Void)?
    public var onConfigReloadRequested: (@Sendable () -> Void)?

    // Event Tap Handle
    private var eventTapPort: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    public private(set) var isListening: Bool = false

    public init(
        windowManager: LiveWindowManager? = nil,
        config: OmniConfig? = nil,
        connectionID: Int32 = OmniBridge_GetConnectionID()
    ) {
        self.windowManager = windowManager
        self.connectionID = connectionID
        if let cfg = config {
            loadBindings(from: cfg.hotkeys)
        } else {
            loadBindings(from: OmniConfig.defaultHotkeys)
        }
    }

    deinit {
        stop()
    }

    // MARK: - KeyChord String Parsing

    /// Translates human-readable shortcut strings (e.g. `"Option+Shift+Left Arrow"`, `"Control+Option+h"`) into a `KeyChord`.
    public static func parse(binding: String) -> KeyChord? {
        let trimmed = binding.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // A leading '+' is only valid if the binding is the standalone "+" key.
        // Malformed sequences like "+h", "++", "+++", "+space", "+Option+h" are rejected.
        if trimmed != "+" && trimmed.hasPrefix("+") {
            return nil
        }

        let modifierString: String
        let keyPart: String

        if trimmed == "+" {
            modifierString = ""
            keyPart = "+"
        } else if trimmed.hasSuffix("++") {
            let prefixEnd = trimmed.index(trimmed.endIndex, offsetBy: -2)
            modifierString = String(trimmed[..<prefixEnd])
            // Must have a non-empty modifier preceding "++" that does not end in '+'
            // e.g. "Option++" is valid, but "++", "+++", "Option+++" are invalid.
            if modifierString.isEmpty || modifierString.hasSuffix("+") {
                return nil
            }
            keyPart = "+"
        } else if trimmed.hasSuffix("+") {
            // Trailing '+' without a following key is incomplete/invalid (e.g. "Option+", "Shift+")
            return nil
        } else {
            guard let lastPlus = trimmed.lastIndex(of: "+") else {
                // Single key without modifiers
                modifierString = ""
                keyPart = trimmed
                guard let keyCode = keyCode(for: keyPart) else { return nil }
                return KeyChord(keyCode: keyCode, modifiers: [])
            }
            // Leading '+' without modifiers (e.g. "+h") is invalid
            if lastPlus == trimmed.startIndex {
                return nil
            }
            modifierString = String(trimmed[..<lastPlus])
            // Consecutive pluses before the key (e.g. "Option++h") produce a trailing '+' in modifierString
            if modifierString.hasSuffix("+") {
                return nil
            }
            keyPart = String(trimmed[trimmed.index(after: lastPlus)...]).trimmingCharacters(in: .whitespaces)
        }

        var flags: CGEventFlags = []
        if !modifierString.isEmpty {
            let modParts = modifierString.components(separatedBy: "+").map { $0.trimmingCharacters(in: .whitespaces) }
            for part in modParts {
                if part.isEmpty { return nil }
                switch part.lowercased() {
                case "option", "alt", "opt":
                    flags.insert(.maskAlternate)
                case "shift":
                    flags.insert(.maskShift)
                case "control", "ctrl":
                    flags.insert(.maskControl)
                case "command", "cmd", "super":
                    flags.insert(.maskCommand)
                default:
                    // Unknown modifier -> invalid binding
                    return nil
                }
            }
        }

        guard let code = keyCode(for: keyPart) else {
            return nil
        }

        return KeyChord(keyCode: code, modifiers: flags)
    }

    /// Resolves macOS virtual keycode for character or symbolic key name.
    public static func keyCode(for name: String) -> CGKeyCode? {
        let lower = name.lowercased()

        switch lower {
        // Arrow Keys
        case "left arrow", "left", "leftarrow", "left-arrow": return 123
        case "right arrow", "right", "rightarrow", "right-arrow": return 124
        case "down arrow", "down", "downarrow", "down-arrow": return 125
        case "up arrow", "up", "uparrow", "up-arrow": return 126

        // Whitespace & Navigation
        case "space": return 49
        case "return", "enter": return 36
        case "tab": return 48
        case "backspace", "delete": return 51
        case "forwarddelete", "forward-delete", "forward delete", "del": return 117
        case "escape", "esc": return 53
        case "pageup", "page up", "page-up": return 116
        case "pagedown", "page down", "page-down": return 121
        case "home": return 115
        case "end": return 119

        // Brackets & Punctuation
        case "bracketleft", "[", "leftbracket": return 33
        case "bracketright", "]", "rightbracket": return 30
        case "minus", "-", "hyphen": return 27
        case "equal", "=", "plus", "+": return 24
        case "semicolon", ";": return 41
        case "quote", "'", "\"": return 39
        case "comma", ",": return 43
        case "period", ".": return 47
        case "slash", "/": return 44
        case "backslash", "\\": return 42
        case "backquote", "`", "grave", "tilde", "~": return 50

        // Alphabet
        case "a": return 0
        case "s": return 1
        case "d": return 2
        case "f": return 3
        case "h": return 4
        case "g": return 5
        case "z": return 6
        case "x": return 7
        case "c": return 8
        case "v": return 9
        case "b": return 11
        case "q": return 12
        case "w": return 13
        case "e": return 14
        case "r": return 15
        case "y": return 16
        case "t": return 17
        case "1": return 18
        case "2": return 19
        case "3": return 20
        case "4": return 21
        case "6": return 22
        case "5": return 23
        case "9": return 25
        case "7": return 26
        case "8": return 28
        case "0": return 29
        case "o": return 31
        case "u": return 32
        case "i": return 34
        case "p": return 35
        case "l": return 37
        case "j": return 38
        case "k": return 40
        case "n": return 45
        case "m": return 46

        // Function keys
        case "f1": return 122
        case "f2": return 120
        case "f3": return 99
        case "f4": return 118
        case "f5": return 96
        case "f6": return 97
        case "f7": return 98
        case "f8": return 100
        case "f9": return 101
        case "f10": return 109
        case "f11": return 103
        case "f12": return 111

        default:
            return nil
        }
    }

    // MARK: - Bindings Management

    /// Loads bindings from configuration models.
    public func loadBindings(from hotkeyConfigs: [HotkeyBinding]) {
        lock.lock()
        defer { lock.unlock() }

        bindings.removeAll()
        configuredBindings.removeAll()
        chordSequences.removeAll()
        chordPrefixes.removeAll()
        submaps.removeAll()
        chordState = .idle

        for item in hotkeyConfigs {
            guard let chord = Self.parse(binding: item.binding) else { continue }
            if let action = HotkeyAction(rawValue: item.action) {
                bindings[chord] = action
                configuredBindings[chord] = ConfiguredBinding(chord: chord, trigger: .defaultPress, action: action)
            }
        }
    }

    /// Registers or overrides a single key combination with default press trigger.
    public func register(chord: KeyChord, action: HotkeyAction) {
        lock.lock()
        defer { lock.unlock() }
        bindings[chord] = action
        configuredBindings[chord] = ConfiguredBinding(chord: chord, trigger: .defaultPress, action: action)
    }

    /// Registers a configured binding with explicit trigger mode.
    public func register(binding: ConfiguredBinding) {
        lock.lock()
        defer { lock.unlock() }
        configuredBindings[binding.chord] = binding
        bindings[binding.chord] = binding.action
    }

    /// Convenience for registering a chord with trigger mode and action.
    public func register(chord: KeyChord, trigger: BindingTrigger, action: HotkeyAction) {
        register(binding: ConfiguredBinding(chord: chord, trigger: trigger, action: action))
    }

    /// Registers a multi-key chord sequence (e.g. [prefix, next] -> action).
    public func registerChordSequence(_ chords: [KeyChord], action: HotkeyAction) {
        lock.lock()
        defer { lock.unlock() }
        guard chords.count >= 2 else {
            if let single = chords.first {
                register(chord: single, action: action)
            }
            return
        }
        chordSequences[chords] = action
        if let prefix = chords.first {
            chordPrefixes.insert(prefix)
        }
    }

    /// Registers a named modal submap (e.g. "resize" mode).
    public func registerSubmap(_ name: String, bindings submapBindings: [KeyChord: HotkeyAction]) {
        lock.lock()
        defer { lock.unlock() }
        submaps[name] = submapBindings
    }

    /// Enters a named modal submap.
    public func enterSubmap(_ name: String) {
        lock.lock()
        defer { lock.unlock() }
        setChordState(.inSubmap(name: name))
    }

    /// Exits any active modal submap or chord sequence, returning to .idle.
    public func exitSubmap() {
        lock.lock()
        defer { lock.unlock() }
        setChordState(.idle)
    }

    private func setChordState(_ newState: ChordState) {
        chordState = newState
        let handler = onChordStateChanged
        handler?(newState)
    }

    /// Registers a custom closure handler for an action string.
    public func registerCustomHandler(for action: String, handler: @escaping @Sendable () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        customActionHandlers[action] = handler
    }

    public var registeredBindingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return bindings.count
    }

    // MARK: - Modifier Transition Helpers

    public static func modifierMask(for keyCode: CGKeyCode) -> CGEventFlags? {
        switch keyCode {
        case 54, 55: return .maskCommand
        case 56, 60: return .maskShift
        case 57: return .maskAlphaShift
        case 58, 61: return .maskAlternate
        case 59, 62: return .maskControl
        case 63: return .maskSecondaryFn
        default: return nil
        }
    }

    public static func isModifierPressed(keyCode: CGKeyCode, newFlags: CGEventFlags, oldFlags: CGEventFlags) -> Bool {
        guard let mask = modifierMask(for: keyCode) else {
            return false
        }
        let wasActive = oldFlags.contains(mask)
        let isActive = newFlags.contains(mask)
        return isActive && !wasActive
    }

    // MARK: - Dispatch & Key Interception

    /// Handles a raw keyDown event. Returns `true` if handled and intercepted (should be swallowed), `false` to pass through.
    @discardableResult
    public func handleKeyDown(keyCode: CGKeyCode, flags: CGEventFlags, isRepeat: Bool = false) -> Bool {
        let chord = KeyChord(keyCode: keyCode, modifiers: flags)
        let now = Date().timeIntervalSinceReferenceDate

        lock.lock()
        defer { lock.unlock() }

        // 1. Check Submap State
        if case .inSubmap(let submapName) = chordState {
            if let submapBindings = submaps[submapName], let action = submapBindings[chord] {
                executeAction(action)
                activeInterceptedKeyCodes.insert(keyCode)
                return true
            }
            if keyCode == 53 /* Escape */ {
                setChordState(.idle)
                activeInterceptedKeyCodes.insert(keyCode)
                return true
            }
        }

        // 2. Check Multi-Key Chord State Machine (prefix timeout: 1.0s)
        if case .inChord(let prefix, let prefixTime) = chordState {
            if now - prefixTime <= 1.0 {
                let sequence = [prefix, chord]
                if let action = chordSequences[sequence] {
                    setChordState(.idle)
                    executeAction(action)
                    activeInterceptedKeyCodes.insert(keyCode)
                    return true
                } else {
                    // Unmatched second key within 1.0s resets chord state
                    setChordState(.idle)
                }
            } else {
                // Expired chord sequence (> 1.0s timeout)
                setChordState(.idle)
            }
        }

        // 3. Check if this chord starts a chord sequence
        if chordPrefixes.contains(chord) {
            setChordState(.inChord(prefix: chord, timestamp: now))
            activeInterceptedKeyCodes.insert(keyCode)
            return true
        }

        // 4. Check Configured Bindings with explicit triggers
        if let configured = configuredBindings[chord] {
            switch configured.trigger {
            case .press(let allowRepeat):
                if isRepeat && !allowRepeat {
                    activeInterceptedKeyCodes.insert(keyCode)
                    return true // Swallow repeat without re-executing
                }
                executeAction(configured.action)
                activeInterceptedKeyCodes.insert(keyCode)
                return true

            case .`repeat`:
                executeAction(configured.action)
                activeInterceptedKeyCodes.insert(keyCode)
                return true

            case .release:
                pendingReleaseKeys.insert(keyCode)
                pendingReleaseBindings[keyCode] = configured.action
                activeInterceptedKeyCodes.insert(keyCode)
                return true

            case .longPress(let duration):
                activeInterceptedKeyCodes.insert(keyCode)
                if !isRepeat {
                    startLongPressTimer(keyCode: keyCode, action: configured.action, duration: duration)
                }
                return true
            }
        }

        // 5. Standard Bindings Fallback (default press)
        if let action = bindings[chord] {
            if isRepeat {
                activeInterceptedKeyCodes.insert(keyCode)
                return true // Swallow repeat without re-executing
            }
            executeAction(action)
            activeInterceptedKeyCodes.insert(keyCode)
            return true
        }

        return false
    }

    /// Handles a raw keyUp event.
    /// Performs symmetrical keyUp suppression for intercepted hotkeys, release triggers, and cancels long-press timers.
    @discardableResult
    public func handleKeyUp(keyCode: CGKeyCode, flags: CGEventFlags) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        // Cancel pending long-press timer if any
        cancelLongPressTimer(keyCode: keyCode)

        // Check if there is a pending release action
        if pendingReleaseKeys.remove(keyCode) != nil, let action = pendingReleaseBindings.removeValue(forKey: keyCode) {
            executeAction(action)
            _ = activeInterceptedKeyCodes.remove(keyCode)
            return true // Swallow keyUp
        }

        // Symmetric event suppression:
        // When a key was intercepted on keyDown, swallow its keyUp symmetrically!
        if activeInterceptedKeyCodes.remove(keyCode) != nil {
            return true // Swallow keyUp
        }

        return false // Pass through non-intercepted keyUp
    }

    /// Handles a raw flagsChanged event for modifier transition tracking.
    @discardableResult
    public func handleFlagsChanged(keyCode: CGKeyCode, flags: CGEventFlags) -> Bool {
        lock.lock()
        let oldFlags = currentFlags
        currentFlags = flags
        let handler = onModifierTransition
        lock.unlock()

        let isDown = Self.isModifierPressed(keyCode: keyCode, newFlags: flags, oldFlags: oldFlags)
        handler?(keyCode, flags, isDown)

        let chord = KeyChord(keyCode: keyCode, modifiers: flags)
        lock.lock()
        let action = bindings[chord] ?? configuredBindings[chord]?.action
        lock.unlock()

        if let act = action, isDown {
            executeAction(act)
            lock.lock()
            activeInterceptedKeyCodes.insert(keyCode)
            lock.unlock()
            return true
        }

        return false
    }

    /// Convenience wrapper for backward compatibility with existing callers.
    @discardableResult
    public func handleKeyEvent(keyCode: CGKeyCode, flags: CGEventFlags) -> Bool {
        handleKeyDown(keyCode: keyCode, flags: flags, isRepeat: false)
    }

    // MARK: - Long Press Management

    private func startLongPressTimer(keyCode: CGKeyCode, action: HotkeyAction, duration: TimeInterval) {
        cancelLongPressTimer(keyCode: keyCode)
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global())
        timer.schedule(deadline: .now() + duration)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            self.longPressFired.insert(keyCode)
            self.cancelLongPressTimer(keyCode: keyCode)
            self.lock.unlock()
            self.executeAction(action)
        }
        longPressTimers[keyCode] = timer
        longPressStartTimes[keyCode] = (Date().timeIntervalSinceReferenceDate, action, duration)
        timer.resume()
    }

    private func cancelLongPressTimer(keyCode: CGKeyCode) {
        if let timer = longPressTimers.removeValue(forKey: keyCode) {
            timer.cancel()
        }
        longPressStartTimes.removeValue(forKey: keyCode)
    }

    /// Triggers long press check for synchronous testing without real-time delays.
    package func checkLongPress(keyCode: CGKeyCode, elapsed: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = longPressStartTimes[keyCode] else { return false }
        if elapsed >= entry.duration {
            longPressFired.insert(keyCode)
            cancelLongPressTimer(keyCode: keyCode)
            executeAction(entry.action)
            return true
        }
        return false
    }

    // MARK: - Action Execution Helper

    private func executeAction(_ targetAction: HotkeyAction) {
        lock.lock()
        let wm = windowManager
        let overviewHandler = onOverviewToggle
        let reloadHandler = onConfigReloadRequested
        let customHandler = customActionHandlers[targetAction.rawValue]
        lock.unlock()

        if let custom = customHandler {
            custom()
            return
        }

        switch targetAction {
        case .focusLeft:
            _ = wm?.handleDirectionalMove(direction: .left)
        case .focusRight:
            _ = wm?.handleDirectionalMove(direction: .right)
        case .focusUp:
            _ = wm?.handleDirectionalMove(direction: .up)
        case .focusDown:
            _ = wm?.handleDirectionalMove(direction: .down)

        case .swapLeft:
            _ = wm?.handleSwap(direction: .left)
        case .swapRight:
            _ = wm?.handleSwap(direction: .right)
        case .swapUp:
            _ = wm?.handleSwap(direction: .up)
        case .swapDown:
            _ = wm?.handleSwap(direction: .down)

        case .moveLeft:
            _ = wm?.handleMoveWindow(direction: .left)
        case .moveRight:
            _ = wm?.handleMoveWindow(direction: .right)
        case .moveUp:
            _ = wm?.handleMoveWindow(direction: .up)
        case .moveDown:
            _ = wm?.handleMoveWindow(direction: .down)

        case .groupTab, .groupTabRight:
            _ = wm?.handleGroupInDirection(direction: .right)
        case .groupTabLeft:
            _ = wm?.handleGroupInDirection(direction: .left)
        case .groupTabUp:
            _ = wm?.handleGroupInDirection(direction: .up)
        case .groupTabDown:
            _ = wm?.handleGroupInDirection(direction: .down)
        case .ungroupTab:
            _ = wm?.handleUngroup()
        case .cycleTabForward:
            _ = wm?.handleCycleTab(forward: true)
        case .cycleTabBackward:
            _ = wm?.handleCycleTab(forward: false)

        case .toggleFullscreen:
            _ = wm?.toggleFullscreen()
        case .toggleFloating:
            _ = wm?.toggleFloating()
        case .toggleOverview:
            overviewHandler?()

        case .splitRatioGrow:
            adjustSplitRatio(delta: 0.05)
        case .splitRatioShrink:
            adjustSplitRatio(delta: -0.05)
        case .toggleSplit:
            toggleSplit()
        case .reloadConfig:
            reloadHandler?()
        }
    }

    private func adjustSplitRatio(delta: CGFloat) {
        guard let wm = windowManager, let focused = wm.focusedWindowID else { return }
        let managed = wm.managedWindow(for: focused)
        let ws = managed?.workspaceID ?? 0
        let tree = wm.engine.tree(for: ws)
        if tree.adjustSplitRatio(windowID: focused, delta: delta) {
            _ = try? wm.syncWithSystem(animated: true)
        }
    }

    private func toggleSplit() {
        guard let wm = windowManager, let focused = wm.focusedWindowID else { return }
        let managed = wm.managedWindow(for: focused)
        let ws = managed?.workspaceID ?? 0
        let tree = wm.engine.tree(for: ws)
        if tree.toggleSplit(windowID: focused) {
            _ = try? wm.syncWithSystem(animated: true)
        }
    }

    /// Re-enables the event tap if disabled by system timeout or user input.
    public func reEnableTap() {
        lock.lock()
        defer { lock.unlock() }
        if let tap = eventTapPort {
            OmniBridge_EnableEventTap(tap, true)
        }
    }

    // MARK: - Private SkyLight Event Tap Installation

    /// Starts global event tapping via private SkyLight SPI with timeout disabled.
    @discardableResult
    public func start(location: CGEventTapLocation = .cgSessionEventTap) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard !isListening else { return true }

        if connectionID > 0 {
            _ = OmniBridge_SetGlobalHotKeyOperatingMode(connectionID, Int32(kOmniGlobalHotKeyEnable))
        }

        // Expanded mask: keyDown (10), keyUp (11), flagsChanged (12) -> 0x1C00 (7168)
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) |
                                (1 << CGEventType.keyUp.rawValue) |
                                (1 << CGEventType.flagsChanged.rawValue)
        let contextPtr = Unmanaged.passUnretained(self).toOpaque()

        // Create tap using restricted SkyLight _SLSEventTapCreate (falling back to CGEventTapCreate)
        // Prefer .cgSessionEventTap to intercept all user session hotkeys
        guard let unmanagedTap = OmniBridge_CreateEventTap(
            location,
            .headInsertEventTap,
            .defaultTap,
            mask,
            hotkeyTapEventCallback,
            contextPtr
        ) else {
            return false
        }
        let tap = unmanagedTap.takeRetainedValue()

        // Permanently disable timeout termination via private SkyLight _SLSSetEventTapTimeout
        OmniBridge_SetEventTapTimeout(tap, 0.0)

        // Enable tap via private SkyLight SLEventTapEnable / CGEventTapEnable
        OmniBridge_EnableEventTap(tap, true)

        // Attach to main runloop in commonModes and defaultMode to ensure execution in all runloop loops
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let mainLoop = CFRunLoopGetMain()
        let currentLoop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(mainLoop, source, .commonModes)
        CFRunLoopAddSource(mainLoop, source, .defaultMode)
        if currentLoop != mainLoop {
            CFRunLoopAddSource(currentLoop, source, .commonModes)
            CFRunLoopAddSource(currentLoop, source, .defaultMode)
        }

        self.eventTapPort = tap
        self.runLoopSource = source
        self.isListening = true
        return true
    }

    /// Stops global event tapping and releases mach port sources.
    public func stop() {
        lock.lock()
        defer { lock.unlock() }

        guard isListening else { return }

        for (_, timer) in longPressTimers {
            timer.cancel()
        }
        longPressTimers.removeAll()
        longPressStartTimes.removeAll()
        longPressFired.removeAll()
        pendingReleaseKeys.removeAll()
        pendingReleaseBindings.removeAll()
        activeInterceptedKeyCodes.removeAll()
        chordState = .idle

        if let tap = eventTapPort {
            OmniBridge_EnableEventTap(tap, false)
            CFMachPortInvalidate(tap)
        }

        if let source = runLoopSource {
            let mainLoop = CFRunLoopGetMain()
            let currentLoop = CFRunLoopGetCurrent()
            CFRunLoopRemoveSource(mainLoop, source, .commonModes)
            CFRunLoopRemoveSource(mainLoop, source, .defaultMode)
            if currentLoop != mainLoop {
                CFRunLoopRemoveSource(currentLoop, source, .commonModes)
                CFRunLoopRemoveSource(currentLoop, source, .defaultMode)
            }
            self.runLoopSource = nil
        }

        if connectionID > 0 {
            _ = OmniBridge_SetGlobalHotKeyOperatingMode(connectionID, Int32(kOmniGlobalHotKeyEnable))
        }

        self.eventTapPort = nil
        self.isListening = false
    }
}

// MARK: - Global C Event Tap Callback

package func hotkeyTapEventCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon = refcon else {
        return Unmanaged.passUnretained(event)
    }

    let engine = Unmanaged<SkyLightHotkeyEngine>.fromOpaque(refcon).takeUnretainedValue()

    // Automatically recover if tap was disabled; return nil as event is not valid
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        engine.reEnableTap()
        return nil
    }

    let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
    let flags = event.flags

    switch type {
    case .keyDown:
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if engine.handleKeyDown(keyCode: keyCode, flags: flags, isRepeat: isRepeat) {
            // Return nil to suppress the event from propagating to client applications
            return nil
        }
        return Unmanaged.passUnretained(event)

    case .keyUp:
        if engine.handleKeyUp(keyCode: keyCode, flags: flags) {
            // Symmetrically swallow keyUp for intercepted keys
            return nil
        }
        return Unmanaged.passUnretained(event)

    case .flagsChanged:
        if engine.handleFlagsChanged(keyCode: keyCode, flags: flags) {
            return nil
        }
        return Unmanaged.passUnretained(event)

    default:
        return Unmanaged.passUnretained(event)
    }
}
