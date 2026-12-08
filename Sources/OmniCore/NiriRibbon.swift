import Foundation
import CoreGraphics

// =============================================================================
// MARK: - CenterFocusedColumn
// =============================================================================

/// Policy governing horizontal camera centering for the focused column.
public enum CenterFocusedColumn: String, Sendable, Hashable, Equatable, Codable {
    /// Always centers the focused column horizontally in the viewport.
    case always
    /// Preserves adjacent pair visibility when both fit in viewport; centers on overflow.
    case onOverflow
    /// Minimal camera movement necessary to keep focused column fully visible.
    case never
}

// =============================================================================
// MARK: - NiriRibbon
// =============================================================================

/// Represents the infinite horizontal ribbon of columns for a single workspace.
public final class NiriRibbon: @unchecked Sendable, Codable, Equatable {
    /// The workspace ID associated with this ribbon.
    public let workspaceID: UInt64

    /// The list of columns laid out horizontally from left to right.
    public var columns: [NiriColumn]

    /// Zero-based index of the currently active/focused column.
    public var activeColumnIndex: Int

    /// Continuous camera X offset in points relative to the base resting column position.
    public var viewOffset: Double

    /// Centering policy for this ribbon.
    public var centerMode: CenterFocusedColumn

    /// The currently active column, if one exists.
    public var activeColumn: NiriColumn? {
        guard !columns.isEmpty, activeColumnIndex >= 0 && activeColumnIndex < columns.count else {
            return nil
        }
        return columns[activeColumnIndex]
    }

    /// The active window ID in this ribbon.
    public var activeWindowID: WindowID? {
        activeColumn?.activeWindowID
    }

    public init(
        workspaceID: UInt64,
        columns: [NiriColumn] = [],
        activeColumnIndex: Int = 0,
        viewOffset: Double = 0.0,
        centerMode: CenterFocusedColumn = .onOverflow
    ) {
        self.workspaceID = workspaceID
        self.columns = columns
        self.activeColumnIndex = max(0, min(columns.isEmpty ? 0 : columns.count - 1, activeColumnIndex))
        self.viewOffset = viewOffset
        self.centerMode = centerMode
    }

    public static func == (lhs: NiriRibbon, rhs: NiriRibbon) -> Bool {
        lhs.workspaceID == rhs.workspaceID &&
        lhs.columns == rhs.columns &&
        lhs.activeColumnIndex == rhs.activeColumnIndex &&
        lhs.viewOffset == rhs.viewOffset &&
        lhs.centerMode == rhs.centerMode
    }

    /// Sets the active column index, clamping to valid bounds.
    public func focusColumn(index: Int) {
        guard !columns.isEmpty else {
            activeColumnIndex = 0
            return
        }
        activeColumnIndex = max(0, min(columns.count - 1, index))
    }

    /// Focuses a window by its WindowID anywhere within the ribbon.
    @discardableResult
    public func focusWindow(id: WindowID) -> Bool {
        for (colIdx, _) in columns.enumerated() {
            if columns[colIdx].selectWindow(id: id) {
                activeColumnIndex = colIdx
                return true
            }
        }
        return false
    }

    /// Finds the column containing the given window ID.
    public func columnContaining(windowID: WindowID) -> (index: Int, column: NiriColumn)? {
        for (idx, col) in columns.enumerated() {
            if col.windows.contains(where: { $0.id == windowID }) {
                return (idx, col)
            }
        }
        return nil
    }

    /// Appends a column to the right edge of the ribbon and focuses it.
    public func appendColumn(_ column: NiriColumn) {
        columns.append(column)
        activeColumnIndex = columns.count - 1
    }

    /// Inserts a column at the specified index and focuses it.
    public func insertColumn(_ column: NiriColumn, at index: Int) {
        let clamped = max(0, min(columns.count, index))
        columns.insert(column, at: clamped)
        activeColumnIndex = clamped
    }

    /// Removes a column at the specified index.
    @discardableResult
    public func removeColumn(at index: Int) -> NiriColumn? {
        guard index >= 0 && index < columns.count else { return nil }
        let removed = columns.remove(at: index)
        if columns.isEmpty {
            activeColumnIndex = 0
        } else if index < activeColumnIndex {
            activeColumnIndex -= 1
        } else if activeColumnIndex >= columns.count {
            activeColumnIndex = columns.count - 1
        }
        return removed
    }

    /// Moves the column at `index` in the specified direction (.left or .right).
    @discardableResult
    public func moveColumn(index: Int, direction: Direction) -> Bool {
        guard !columns.isEmpty, index >= 0 && index < columns.count else { return false }
        switch direction {
        case .left:
            guard index > 0 else { return false }
            columns.swapAt(index, index - 1)
            activeColumnIndex = index - 1
            return true
        case .right:
            guard index < columns.count - 1 else { return false }
            columns.swapAt(index, index + 1)
            activeColumnIndex = index + 1
            return true
        default:
            return false
        }
    }
}
