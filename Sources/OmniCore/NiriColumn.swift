import Foundation
import CoreGraphics

// =============================================================================
// MARK: - ColumnWidth
// =============================================================================

/// Defines the horizontal dimension of a Niri column.
public enum ColumnWidth: Sendable, Hashable, Equatable, Codable {
    /// Proportion of the usable display working area width in range (0.0, 1.0].
    case proportion(CGFloat)
    /// Fixed width in logical points (clamped to >= 10.0).
    case fixed(CGFloat)

    /// Standard preset widths
    public static let presetOneThird: ColumnWidth   = .proportion(1.0 / 3.0)
    public static let presetOneHalf: ColumnWidth    = .proportion(0.5)
    public static let presetTwoThirds: ColumnWidth  = .proportion(2.0 / 3.0)
    public static let presetFull: ColumnWidth       = .proportion(1.0)

    public static let defaultPresets: [ColumnWidth] = [
        .presetOneThird,
        .presetOneHalf,
        .presetTwoThirds,
        .presetFull
    ]

    /// Resolves the actual width in points for a given viewport width.
    public func resolvedWidth(for viewportWidth: CGFloat) -> CGFloat {
        switch self {
        case .proportion(let p):
            let clampedP = max(0.05, min(1.0, p))
            return max(10.0, clampedP * viewportWidth)
        case .fixed(let f):
            return max(10.0, f)
        }
    }

    /// Cycles to the next preset width.
    public func nextPreset(presets: [ColumnWidth] = ColumnWidth.defaultPresets) -> ColumnWidth {
        guard !presets.isEmpty else { return self }
        if let idx = presets.firstIndex(of: self) {
            let nextIdx = (idx + 1) % presets.count
            return presets[nextIdx]
        }
        // Custom width: advance to next larger preset, or wrap to first
        switch self {
        case .proportion(let p):
            for preset in presets {
                if case .proportion(let pp) = preset, pp > p + 0.001 {
                    return preset
                }
            }
            return presets[0]
        case .fixed:
            return presets[0]
        }
    }

    /// Cycles to the previous preset width.
    public func prevPreset(presets: [ColumnWidth] = ColumnWidth.defaultPresets) -> ColumnWidth {
        guard !presets.isEmpty else { return self }
        if let idx = presets.firstIndex(of: self) {
            let prevIdx = (idx - 1 + presets.count) % presets.count
            return presets[prevIdx]
        }
        // Custom width: retreat to next smaller preset, or wrap to last
        switch self {
        case .proportion(let p):
            for preset in presets.reversed() {
                if case .proportion(let pp) = preset, pp < p - 0.001 {
                    return preset
                }
            }
            return presets[presets.count - 1]
        case .fixed:
            return presets[presets.count - 1]
        }
    }
}

// =============================================================================
// MARK: - ColumnDisplayMode
// =============================================================================

/// Controls internal vertical arrangement of windows inside a column.
public enum ColumnDisplayMode: String, Sendable, Hashable, Equatable, Codable {
    /// Windows are vertically tiled with gaps according to the 2-pass axis solver.
    case normal
    /// Windows share the full column bounds as tabs. Exactly one tab is active/focused.
    case tabbed
}

// =============================================================================
// MARK: - NiriColumn
// =============================================================================

/// A vertical column in the Niri ribbon containing one or more window nodes.
public struct NiriColumn: Sendable, Hashable, Equatable, Codable, Identifiable {
    /// Unique column identifier.
    public let id: UUID

    /// Display mode: vertically tiled (.normal) or stacked tabs (.tabbed).
    public var displayMode: ColumnDisplayMode

    /// Column width specification (proportional or fixed).
    public var width: ColumnWidth

    /// Saved width before the column was maximized to full viewport width.
    public var unmaximizedWidth: ColumnWidth?

    /// Whether this column is currently maximized to full viewport width.
    public var isMaximized: Bool {
        unmaximizedWidth != nil
    }

    /// Ordered windows in this column (top-to-bottom in normal mode).
    public var windows: [NiriWindowNode]

    /// Zero-based index of the currently active/focused window tile.
    public var activeTileIndex: Int

    /// The currently active window in this column.
    public var activeWindow: NiriWindowNode? {
        guard !windows.isEmpty, activeTileIndex >= 0 && activeTileIndex < windows.count else {
            return nil
        }
        return windows[activeTileIndex]
    }

    /// The active window's WindowID, if present.
    public var activeWindowID: WindowID? {
        activeWindow?.id
    }

    public init(
        id: UUID = UUID(),
        displayMode: ColumnDisplayMode = .normal,
        width: ColumnWidth = .presetOneHalf,
        unmaximizedWidth: ColumnWidth? = nil,
        windows: [NiriWindowNode] = [],
        activeTileIndex: Int = 0
    ) {
        self.id = id
        self.displayMode = displayMode
        self.width = width
        self.unmaximizedWidth = unmaximizedWidth
        self.windows = windows
        self.activeTileIndex = max(0, min(windows.isEmpty ? 0 : windows.count - 1, activeTileIndex))
    }

    /// Toggles the active column width between its saved width and full viewport width (.proportion(1.0)).
    public mutating func toggleMaximize() {
        if let saved = unmaximizedWidth {
            self.width = saved
            self.unmaximizedWidth = nil
        } else {
            self.unmaximizedWidth = self.width
            self.width = .proportion(1.0)
        }
    }

    /// Cycles the column width to the next preset.
    public mutating func nextPresetWidth(presets: [ColumnWidth] = ColumnWidth.defaultPresets) {
        self.unmaximizedWidth = nil
        self.width = self.width.nextPreset(presets: presets)
    }

    /// Cycles the column width to the previous preset.
    public mutating func prevPresetWidth(presets: [ColumnWidth] = ColumnWidth.defaultPresets) {
        self.unmaximizedWidth = nil
        self.width = self.width.prevPreset(presets: presets)
    }

    /// Appends or inserts a window into this column.
    public mutating func addWindow(_ window: NiriWindowNode, at index: Int? = nil) {
        if let idx = index, idx >= 0 && idx <= windows.count {
            windows.insert(window, at: idx)
            activeTileIndex = idx
        } else {
            windows.append(window)
            activeTileIndex = windows.count - 1
        }
    }

    /// Removes a window by WindowID.
    @discardableResult
    public mutating func removeWindow(id: WindowID) -> NiriWindowNode? {
        guard let idx = windows.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = windows.remove(at: idx)
        if windows.isEmpty {
            activeTileIndex = 0
        } else if activeTileIndex >= windows.count {
            activeTileIndex = windows.count - 1
        }
        return removed
    }

    /// Selects active window by index.
    public mutating func selectTile(index: Int) {
        guard !windows.isEmpty else {
            activeTileIndex = 0
            return
        }
        activeTileIndex = max(0, min(windows.count - 1, index))
    }

    /// Selects active window by WindowID.
    @discardableResult
    public mutating func selectWindow(id: WindowID) -> Bool {
        guard let idx = windows.firstIndex(where: { $0.id == id }) else { return false }
        activeTileIndex = idx
        return true
    }

    /// Cycles the active tab/tile forward or backward.
    public mutating func cycleTab(forward: Bool = true) {
        guard !windows.isEmpty else { return }
        if forward {
            activeTileIndex = (activeTileIndex + 1) % windows.count
        } else {
            activeTileIndex = (activeTileIndex - 1 + windows.count) % windows.count
        }
    }
}
