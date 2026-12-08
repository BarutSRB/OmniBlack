import Foundation
import CoreGraphics
import OmniBridge

// =============================================================================
// MARK: - DockReservation & NiriSettings
// =============================================================================

/// Describes a native macOS Dock reservation edge and size.
public struct DockReservation: Sendable, Hashable, Equatable {
    public enum Edge: Sendable, Hashable, Equatable {
        case bottom
        case left
        case right
    }

    public var edge: Edge
    public var size: CGFloat

    public init(edge: Edge, size: CGFloat) {
        self.edge = edge
        self.size = max(0.0, size)
    }
}

/// Configuration settings for NiriLayoutEngine.
public struct NiriSettings: Sendable, Hashable, Equatable, Codable {
    /// Inter-column and inter-window gap in points.
    public var gap: CGFloat

    /// Default width assigned to newly created columns.
    public var defaultWidth: ColumnWidth

    /// Default horizontal centering policy for focused columns.
    public var centerMode: CenterFocusedColumn

    /// Inset applied to individual window frames for hardware border clearance.
    public var windowInset: CGFloat

    public static let `default` = NiriSettings(
        gap: 16.0,
        defaultWidth: .presetOneHalf,
        centerMode: .never,
        windowInset: 0.0
    )

    public init(
        gap: CGFloat = 16.0,
        defaultWidth: ColumnWidth = .presetOneHalf,
        centerMode: CenterFocusedColumn = .never,
        windowInset: CGFloat = 0.0
    ) {
        self.gap = max(0.0, gap)
        self.defaultWidth = defaultWidth
        self.centerMode = centerMode
        self.windowInset = max(0.0, windowInset)
    }
}

// =============================================================================
// MARK: - NiriLayoutEngine
// =============================================================================

/// Tiling engine implementing Niri's infinite horizontal scrolling column ribbon.
/// Manages per-workspace ribbons, centering policies, dynamic column operations,
/// and multi-display coordinate translation.
public final class NiriLayoutEngine: @unchecked Sendable {
    private let lock = NSLock()

    /// Multi-workspace ribbon registry.
    public private(set) var ribbons: [UInt64: NiriRibbon] = [:]

    /// Display bounds cache indexed by display ID.
    public private(set) var displayAreas: [CGDirectDisplayID: CGRect] = [:]

    /// Active workspace ID per display.
    public private(set) var displayActiveWorkspaces: [CGDirectDisplayID: UInt64] = [:]

    /// Floating window IDs excluded from tiling.
    private var floatingWindows: Set<WindowID> = []

    /// Current layout settings.
    public var settings: NiriSettings {
        didSet {
            lock.lock()
            for ribbon in ribbons.values {
                ribbon.centerMode = settings.centerMode
            }
            lock.unlock()
        }
    }

    public init(settings: NiriSettings = .default) {
        self.settings = settings
    }

    // MARK: - Usable Tiling Bounds Calculation

    /// Computes display-specific usable tiling bounds subtracting menu bar,
    /// dock reservations, camera notch insets, and hardware border clearance.
    public static func calculateUsableTilingArea(
        displayBounds: CGRect,
        menuBarHeight: CGFloat = 25.0,
        hasStatusBar: Bool = false,
        statusBarHeight: CGFloat = 32.0,
        dock: DockReservation? = nil,
        notchInsetTop: CGFloat = 0.0,
        borderClearance: CGFloat = 0.0,
        displayID: CGDirectDisplayID? = nil,
        struts: ExclusiveStruts? = nil
    ) -> CGRect {
        var effectiveMB = menuBarHeight
        if let did = displayID, did > 0 {
            let dynamicMB = OmniBridge_GetDisplayMenubarHeight(did)
            if dynamicMB > 0 {
                effectiveMB = dynamicMB
            }
        }
        let topMargin = max(hasStatusBar ? statusBarHeight : effectiveMB, notchInsetTop)

        var leftInset = borderClearance + (struts?.left ?? 0)
        var rightInset = borderClearance + (struts?.right ?? 0)
        let topInset = borderClearance + max(topMargin, struts?.top ?? 0)
        var bottomInset = borderClearance + (struts?.bottom ?? 0)

        if let dock = dock, dock.size > 0 {
            switch dock.edge {
            case .bottom:
                bottomInset += dock.size
            case .left:
                leftInset += dock.size
            case .right:
                rightInset += dock.size
            }
        }

        let x = displayBounds.origin.x + leftInset
        let y = displayBounds.origin.y + topInset
        let width = max(100.0, displayBounds.width - leftInset - rightInset)
        let height = max(100.0, displayBounds.height - topInset - bottomInset)

        return CGRect(x: x, y: y, width: width, height: height)
    }

    // MARK: - Ribbon & Workspace Registry

    /// Retrieves or creates the NiriRibbon for the specified workspace.
    public func ribbon(for workspaceID: UInt64 = 0) -> NiriRibbon {
        lock.lock()
        defer { lock.unlock() }
        if let existing = ribbons[workspaceID] {
            return existing
        }
        let newRibbon = NiriRibbon(
            workspaceID: workspaceID,
            columns: [],
            activeColumnIndex: 0,
            viewOffset: 0.0,
            centerMode: settings.centerMode
        )
        ribbons[workspaceID] = newRibbon
        return newRibbon
    }

    /// Removes a workspace ribbon from the registry.
    public func removeWorkspace(workspaceID: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        ribbons.removeValue(forKey: workspaceID)
    }

    /// Associates an active workspace with a display.
    public func setActiveWorkspace(_ workspaceID: UInt64, for displayID: CGDirectDisplayID = 0) {
        lock.lock()
        defer { lock.unlock() }
        displayActiveWorkspaces[displayID] = workspaceID
    }

    /// Configures the usable tiling bounds for a display.
    public func setDisplayArea(_ area: CGRect, for displayID: CGDirectDisplayID = 0) {
        lock.lock()
        defer { lock.unlock() }
        displayAreas[displayID] = area
    }

    // MARK: - Floating Exclusions

    public func setFloating(windowID: WindowID, isFloating: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if isFloating {
            floatingWindows.insert(windowID)
        } else {
            floatingWindows.remove(windowID)
        }
    }

    public func isFloating(windowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return floatingWindows.contains(windowID)
    }

    // MARK: - Window Management

    /// Adds a window to a workspace ribbon. If columnID is specified, appends to that column;
    /// otherwise, appends to the active column or creates a new column when
    /// startNewColumn is true.
    public func addWindow(
        windowID: WindowID,
        to workspaceID: UInt64 = 0,
        columnID: UUID? = nil,
        startNewColumn: Bool = false,
        columnWidth: ColumnWidth? = nil,
        fixedHeight: CGFloat? = nil,
        minHeight: CGFloat? = nil,
        maxHeight: CGFloat? = nil,
        weight: Double = 1.0
    ) {
        lock.lock()
        defer { lock.unlock() }

        let rib = ribbons[workspaceID] ?? {
            let r = NiriRibbon(workspaceID: workspaceID, centerMode: settings.centerMode)
            ribbons[workspaceID] = r
            return r
        }()
        let previousCameraX = currentCameraX(for: rib, workspaceID: workspaceID)
        let previousColumnIndex = rib.activeColumnIndex

        let node = NiriWindowNode(
            id: windowID,
            minHeight: minHeight,
            maxHeight: maxHeight,
            fixedHeight: fixedHeight,
            weight: weight
        )

        // Check if window already exists in this ribbon to prevent duplicates
        for colIdx in 0..<rib.columns.count {
            if rib.columns[colIdx].windows.contains(where: { $0.id == windowID }) {
                _ = rib.columns[colIdx].removeWindow(id: windowID)
                if rib.columns[colIdx].windows.isEmpty {
                    rib.removeColumn(at: colIdx)
                }
                break
            }
        }

        if let colID = columnID, let idx = rib.columns.firstIndex(where: { $0.id == colID }) {
            rib.columns[idx].addWindow(node)
            if let cw = columnWidth {
                rib.columns[idx].width = cw
            }
            rib.activeColumnIndex = idx
        } else if !startNewColumn, !rib.columns.isEmpty, rib.activeColumnIndex < rib.columns.count {
            // Add as a new tile in the active column
            rib.columns[rib.activeColumnIndex].addWindow(node)
            if let cw = columnWidth {
                rib.columns[rib.activeColumnIndex].width = cw
            }
        } else {
            // Create a brand new column
            let col = NiriColumn(
                width: columnWidth ?? settings.defaultWidth,
                windows: [node],
                activeTileIndex: 0
            )
            if startNewColumn, !rib.columns.isEmpty {
                rib.insertColumn(col, at: rib.activeColumnIndex + 1)
            } else {
                rib.appendColumn(col)
            }
        }
        updateCameraAfterFocus(
            in: rib,
            workspaceID: workspaceID,
            previousCameraX: previousCameraX,
            previousColumnIndex: previousColumnIndex
        )
    }

    /// Removes a window from any workspace ribbon it belongs to.
    @discardableResult
    public func removeWindow(windowID: WindowID, from workspaceID: UInt64? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let targets: [NiriRibbon]
        if let ws = workspaceID, let r = ribbons[ws] {
            targets = [r]
        } else {
            targets = Array(ribbons.values)
        }

        var found = false
        for rib in targets {
            let priorProjection = cameraProjection(for: rib, workspaceID: rib.workspaceID)
            let priorFocusedColumnID = rib.activeColumn?.id
            let priorFocusedScreenX: CGFloat? = priorProjection.map { projection in
                let index = max(0, min(rib.columns.count - 1, rib.activeColumnIndex))
                return projection.positions[index] - projection.baseX - CGFloat(rib.viewOffset)
            }
            var removedColumn = false
            var colIdx = 0
            while colIdx < rib.columns.count {
                if rib.columns[colIdx].windows.contains(where: { $0.id == windowID }) {
                    _ = rib.columns[colIdx].removeWindow(id: windowID)
                    found = true
                    if rib.columns[colIdx].windows.isEmpty {
                        rib.removeColumn(at: colIdx)
                        removedColumn = true
                        // Do not increment colIdx since elements shifted
                        continue
                    }
                }
                colIdx += 1
            }
            if removedColumn,
               let priorFocusedColumnID,
               let priorFocusedScreenX,
               let newIndex = rib.columns.firstIndex(where: { $0.id == priorFocusedColumnID }),
               let projection = cameraProjection(for: rib, workspaceID: rib.workspaceID) {
                let cameraX = projection.positions[newIndex] - priorFocusedScreenX
                rib.viewOffset = Double(cameraX - projection.baseX)
            }
        }
        return found
    }

    /// Focuses a window across a ribbon.
    @discardableResult
    public func focusWindow(windowID: WindowID, in workspaceID: UInt64 = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID] else { return false }
        let previousCameraX = currentCameraX(for: rib, workspaceID: workspaceID)
        let previousColumnIndex = rib.activeColumnIndex
        guard rib.focusWindow(id: windowID) else { return false }
        updateCameraAfterFocus(
            in: rib,
            workspaceID: workspaceID,
            previousCameraX: previousCameraX,
            previousColumnIndex: previousColumnIndex
        )
        return true
    }

    /// Focuses a specific column index within a workspace ribbon.
    public func focusColumn(index: Int, in workspaceID: UInt64 = 0) {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID] else { return }
        let previousCameraX = currentCameraX(for: rib, workspaceID: workspaceID)
        let previousColumnIndex = rib.activeColumnIndex
        rib.focusColumn(index: index)
        updateCameraAfterFocus(
            in: rib,
            workspaceID: workspaceID,
            previousCameraX: previousCameraX,
            previousColumnIndex: previousColumnIndex
        )
    }

    /// Moves the active column in the specified direction within a workspace ribbon.
    @discardableResult
    public func moveColumn(direction: Direction, workspaceID: UInt64 = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
        let previousCameraX = currentCameraX(for: rib, workspaceID: workspaceID)
        let previousColumnIndex = rib.activeColumnIndex
        guard rib.moveColumn(index: previousColumnIndex, direction: direction) else { return false }
        updateCameraAfterFocus(
            in: rib,
            workspaceID: workspaceID,
            previousCameraX: previousCameraX,
            previousColumnIndex: previousColumnIndex
        )
        return true
    }

    // MARK: - Dynamic Column Operations (Feature 9)

    /// Consumes a window into the adjacent column.
    /// - If direction is .right: consumes top window from right neighbor into active column.
    /// - If direction is .left: consumes top window from left neighbor into active column.
    /// - If active column has only 1 window and merges outward, moves it to neighbor.
    @discardableResult
    public func consumeWindow(direction: Direction, workspaceID: UInt64 = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }

        let curIdx = rib.activeColumnIndex
        let targetIdx: Int
        switch direction {
        case .right: targetIdx = curIdx + 1
        case .left: targetIdx = curIdx - 1
        default: return false
        }

        guard targetIdx >= 0 && targetIdx < rib.columns.count else { return false }

        // Pull top/active window from target neighbor into current column
        guard !rib.columns[targetIdx].windows.isEmpty else { return false }
        let focusedID = rib.columns[curIdx].activeWindowID
        let windowToMove = rib.columns[targetIdx].windows.removeFirst()
        rib.columns[curIdx].addWindow(windowToMove)
        if let focusedID {
            _ = rib.columns[curIdx].selectWindow(id: focusedID)
        }

        // If target neighbor column is now empty, remove it
        if rib.columns[targetIdx].windows.isEmpty {
            rib.removeColumn(at: targetIdx)
            if targetIdx < curIdx {
                rib.activeColumnIndex = max(0, curIdx - 1)
            }
        }

        return true
    }

    /// Expels a window from the active column into a newly created adjacent column.
    /// - If direction is .right: inserts new column to the right.
    /// - If direction is .left: inserts new column to the left.
    @discardableResult
    public func expelWindow(direction: Direction, workspaceID: UInt64 = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }

        let curIdx = rib.activeColumnIndex
        guard rib.columns[curIdx].windows.count > 1 else { return false }

        // Remove the active window (or bottom window)
        let activeIdx = rib.columns[curIdx].activeTileIndex
        let expelled = rib.columns[curIdx].windows.remove(at: activeIdx)
        if rib.columns[curIdx].activeTileIndex >= rib.columns[curIdx].windows.count {
            rib.columns[curIdx].activeTileIndex = rib.columns[curIdx].windows.count - 1
        }

        let newColumn = NiriColumn(
            width: settings.defaultWidth,
            windows: [expelled],
            activeTileIndex: 0
        )

        let insertIdx: Int
        switch direction {
        case .right: insertIdx = curIdx + 1
        case .left: insertIdx = curIdx
        default: insertIdx = curIdx + 1
        }

        rib.insertColumn(newColumn, at: insertIdx)
        rib.focusColumn(index: curIdx + (insertIdx <= curIdx ? 1 : 0))
        return true
    }

    /// Toggles active column between .normal and .tabbed display modes.
    @discardableResult
    public func toggleTabMode(workspaceID: UInt64 = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
        let curIdx = rib.activeColumnIndex
        let currentMode = rib.columns[curIdx].displayMode
        rib.columns[curIdx].displayMode = (currentMode == .normal) ? .tabbed : .normal
        return true
    }

    /// Cycles the active column's width through preset values (1/3, 1/2, 2/3, 1/1).
    @discardableResult
    public func cyclePresetWidth(forward: Bool = true, workspaceID: UInt64 = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
        let curIdx = rib.activeColumnIndex
        if forward {
            rib.columns[curIdx].nextPresetWidth()
        } else {
            rib.columns[curIdx].prevPresetWidth()
        }
        return true
    }

    /// Sets the active column's width in the specified workspace ribbon.
    @discardableResult
    public func setColumnWidth(_ width: ColumnWidth, workspaceID: UInt64 = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
        let curIdx = rib.activeColumnIndex
        guard curIdx >= 0 && curIdx < rib.columns.count else { return false }
        rib.columns[curIdx].width = width
        return true
    }

    /// Cycles the active tab in the focused column.
    @discardableResult
    public func cycleTab(forward: Bool = true, workspaceID: UInt64 = 0) -> WindowID? {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return nil }
        let curIdx = rib.activeColumnIndex
        rib.columns[curIdx].cycleTab(forward: forward)
        return rib.columns[curIdx].activeWindowID
    }

    /// Moves a window spatially in the given direction.
    @discardableResult
    public func moveWindow(windowID: WindowID, direction: Direction, in workspaceID: UInt64 = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }

        guard let (colIdx, _) = rib.columnContaining(windowID: windowID) else { return false }
        guard let tileIdx = rib.columns[colIdx].windows.firstIndex(where: { $0.id == windowID }) else { return false }

        switch direction {
        case .up:
            guard tileIdx > 0 else { return false }
            rib.columns[colIdx].windows.swapAt(tileIdx, tileIdx - 1)
            rib.columns[colIdx].activeTileIndex = tileIdx - 1
            return true

        case .down:
            guard tileIdx < rib.columns[colIdx].windows.count - 1 else { return false }
            rib.columns[colIdx].windows.swapAt(tileIdx, tileIdx + 1)
            rib.columns[colIdx].activeTileIndex = tileIdx + 1
            return true

        case .left:
            let windowNode = rib.columns[colIdx].windows.remove(at: tileIdx)
            if rib.columns[colIdx].windows.isEmpty {
                rib.removeColumn(at: colIdx)
            }
            let targetColIdx = colIdx - 1
            if targetColIdx >= 0 {
                rib.columns[targetColIdx].addWindow(windowNode)
                rib.activeColumnIndex = targetColIdx
            } else {
                let newCol = NiriColumn(width: settings.defaultWidth, windows: [windowNode], activeTileIndex: 0)
                rib.insertColumn(newCol, at: 0)
            }
            return true

        case .right:
            let windowNode = rib.columns[colIdx].windows.remove(at: tileIdx)
            let colWasRemoved: Bool
            if rib.columns[colIdx].windows.isEmpty {
                rib.removeColumn(at: colIdx)
                colWasRemoved = true
            } else {
                colWasRemoved = false
            }
            let targetColIdx = colWasRemoved ? colIdx : (colIdx + 1)
            if targetColIdx < rib.columns.count {
                rib.columns[targetColIdx].addWindow(windowNode)
                rib.activeColumnIndex = targetColIdx
            } else {
                let newCol = NiriColumn(width: settings.defaultWidth, windows: [windowNode], activeTileIndex: 0)
                rib.appendColumn(newCol)
            }
            return true
        }
    }

    // MARK: - Tier 3: In-Place Window Swapping & Dynamic Sizing

    /// Swaps a window with the active tile in an adjacent column (.left/.right) in-place
    /// without moving or restructuring the columns.
    @discardableResult
    public func swapWindowInPlace(
        windowID: WindowID,
        direction: Direction,
        in workspaceID: UInt64 = 0
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
        guard let (colIdx, _) = rib.columnContaining(windowID: windowID) else { return false }
        guard let tileIdx = rib.columns[colIdx].windows.firstIndex(where: { $0.id == windowID }) else { return false }

        let targetColIdx: Int
        switch direction {
        case .left:
            targetColIdx = colIdx - 1
        case .right:
            targetColIdx = colIdx + 1
        default:
            return false
        }

        guard targetColIdx >= 0 && targetColIdx < rib.columns.count else { return false }
        guard !rib.columns[targetColIdx].windows.isEmpty else { return false }
        let previousCameraX = currentCameraX(for: rib, workspaceID: workspaceID)
        let previousColumnIndex = rib.activeColumnIndex

        if rib.columns[colIdx].windows.count == 1 && rib.columns[targetColIdx].windows.count == 1 {
            rib.columns.swapAt(colIdx, targetColIdx)
            rib.activeColumnIndex = targetColIdx
            updateCameraAfterFocus(
                in: rib,
                workspaceID: workspaceID,
                previousCameraX: previousCameraX,
                previousColumnIndex: previousColumnIndex
            )
            return true
        }

        let rawNeighborIdx = rib.columns[targetColIdx].activeTileIndex
        let neighborTileIdx = max(0, min(rib.columns[targetColIdx].windows.count - 1, rawNeighborIdx))
        let currentWindowNode = rib.columns[colIdx].windows[tileIdx]
        let neighborWindowNode = rib.columns[targetColIdx].windows[neighborTileIdx]

        rib.columns[colIdx].windows[tileIdx] = neighborWindowNode
        rib.columns[targetColIdx].windows[neighborTileIdx] = currentWindowNode

        // Focus tracks the moved window
        rib.activeColumnIndex = targetColIdx
        rib.columns[targetColIdx].activeTileIndex = neighborTileIdx
        updateCameraAfterFocus(
            in: rib,
            workspaceID: workspaceID,
            previousCameraX: previousCameraX,
            previousColumnIndex: previousColumnIndex
        )

        return true
    }

    /// Toggles the active column width between its saved width and full viewport width (.proportion(1.0)).
    @discardableResult
    public func maximizeColumn(workspaceID: UInt64 = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
        let curIdx = rib.activeColumnIndex
        guard curIdx >= 0 && curIdx < rib.columns.count else { return false }
        rib.columns[curIdx].toggleMaximize()
        return true
    }

    /// Measures visible neighbor columns sharing the viewport, calculates remaining available width,
    /// and expands the active column to fill it.
    @discardableResult
    public func expandColumnToAvailableWidth(
        workspaceID: UInt64 = 0,
        displayID: CGDirectDisplayID = 0
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
        let k = rib.activeColumnIndex
        guard k >= 0 && k < rib.columns.count else { return false }

        let effectiveDid = (displayID != 0) ? displayID : (displayActiveWorkspaces.first(where: { $0.value == workspaceID })?.key ?? 0)
        let defaultArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        let usableArea = displayAreas[effectiveDid] ?? defaultArea
        let viewportWidth = usableArea.width
        let gap = settings.gap
        let n = rib.columns.count

        if n == 1 {
            rib.columns[k].width = .proportion(1.0)
            return true
        }

        var columnWidths: [CGFloat] = []
        var columnWorldXs: [CGFloat] = []
        var currentX: CGFloat = 0.0

        for col in rib.columns {
            let w = col.width.resolvedWidth(for: viewportWidth)
            columnWidths.append(w)
            columnWorldXs.append(currentX)
            currentX += w + gap
        }

        let baseCameraX = computeBaseCameraX(
            ribbon: rib,
            columnWorldXs: columnWorldXs,
            columnWidths: columnWidths,
            k: k,
            viewportWidth: viewportWidth,
            gap: gap
        )

        let currentCameraX = baseCameraX + CGFloat(rib.viewOffset)
        let viewportLeft = currentCameraX
        let viewportRight = currentCameraX + viewportWidth

        var visibleNeighborWidth: CGFloat = 0.0
        var visibleNeighborCount = 0

        for i in 0..<n where i != k {
            let colLeft = columnWorldXs[i]
            let colRight = colLeft + columnWidths[i]
            if max(viewportLeft, colLeft) < min(viewportRight, colRight) {
                visibleNeighborWidth += columnWidths[i]
                visibleNeighborCount += 1
            }
        }

        if visibleNeighborCount == 0 {
            let neighborIdx = (k > 0) ? (k - 1) : (k + 1)
            visibleNeighborWidth = columnWidths[neighborIdx]
            visibleNeighborCount = 1
        }

        let requiredGaps = CGFloat(visibleNeighborCount) * gap
        let availableWidth = max(50.0, viewportWidth - visibleNeighborWidth - requiredGaps)

        rib.columns[k].width = .fixed(availableWidth)
        return true
    }

    /// Re-centers the camera projection to the active column.
    @discardableResult
    public func centerColumn(
        workspaceID: UInt64 = 0,
        displayID: CGDirectDisplayID = 0
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
        let k = max(0, min(rib.columns.count - 1, rib.activeColumnIndex))

        let effectiveDid = (displayID != 0) ? displayID : (displayActiveWorkspaces.first(where: { $0.value == workspaceID })?.key ?? 0)
        let defaultArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        let usableArea = displayAreas[effectiveDid] ?? defaultArea
        let viewportWidth = usableArea.width
        let gap = settings.gap

        var columnWidths: [CGFloat] = []
        var columnWorldXs: [CGFloat] = []
        var currentX: CGFloat = 0.0

        for col in rib.columns {
            let w = col.width.resolvedWidth(for: viewportWidth)
            columnWidths.append(w)
            columnWorldXs.append(currentX)
            currentX += w + gap
        }

        let activeX = columnWorldXs[k]
        let activeW = columnWidths[k]

        let baseCameraX = computeBaseCameraX(
            ribbon: rib,
            columnWorldXs: columnWorldXs,
            columnWidths: columnWidths,
            k: k,
            viewportWidth: viewportWidth,
            gap: gap
        )

        let targetCameraX = (activeW >= viewportWidth) ? activeX : (activeX - (viewportWidth - activeW) / 2.0)
        rib.viewOffset = Double(targetCameraX - baseCameraX)
        return true
    }

    /// Centers the visible bounding cluster of columns within the viewport.
    @discardableResult
    public func centerVisibleColumns(
        workspaceID: UInt64 = 0,
        displayID: CGDirectDisplayID = 0
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let rib = ribbons[workspaceID], !rib.columns.isEmpty else { return false }
        let k = max(0, min(rib.columns.count - 1, rib.activeColumnIndex))

        let effectiveDid = (displayID != 0) ? displayID : (displayActiveWorkspaces.first(where: { $0.value == workspaceID })?.key ?? 0)
        let defaultArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        let usableArea = displayAreas[effectiveDid] ?? defaultArea
        let viewportWidth = usableArea.width
        let gap = settings.gap
        let n = rib.columns.count

        var columnWidths: [CGFloat] = []
        var columnWorldXs: [CGFloat] = []
        var currentX: CGFloat = 0.0

        for col in rib.columns {
            let w = col.width.resolvedWidth(for: viewportWidth)
            columnWidths.append(w)
            columnWorldXs.append(currentX)
            currentX += w + gap
        }

        let baseCameraX = computeBaseCameraX(
            ribbon: rib,
            columnWorldXs: columnWorldXs,
            columnWidths: columnWidths,
            k: k,
            viewportWidth: viewportWidth,
            gap: gap
        )

        let currentCameraX = baseCameraX + CGFloat(rib.viewOffset)
        let viewportLeft = currentCameraX
        let viewportRight = currentCameraX + viewportWidth

        var visibleIndices: [Int] = []
        for i in 0..<n {
            let colLeft = columnWorldXs[i]
            let colRight = colLeft + columnWidths[i]
            if max(viewportLeft, colLeft) < min(viewportRight, colRight) {
                visibleIndices.append(i)
            }
        }

        if visibleIndices.isEmpty {
            visibleIndices = [k]
        }

        let firstIdx = visibleIndices.first!
        let lastIdx = visibleIndices.last!
        let clusterLeft = columnWorldXs[firstIdx]
        let clusterRight = columnWorldXs[lastIdx] + columnWidths[lastIdx]
        let clusterWidth = clusterRight - clusterLeft

        let targetCameraX = clusterLeft - (viewportWidth - clusterWidth) / 2.0
        rib.viewOffset = Double(targetCameraX - baseCameraX)
        return true
    }

    /// Dynamically adjusts fixedHeight on NiriWindowNode by delta and re-solves via NiriAxisSolver.
    @discardableResult
    public func setWindowHeight(
        windowID: WindowID,
        delta: CGFloat,
        in workspaceID: UInt64 = 0,
        displayID: CGDirectDisplayID = 0
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let targetWorkspace: UInt64
        let rib: NiriRibbon
        if let r = ribbons[workspaceID], r.columnContaining(windowID: windowID) != nil {
            targetWorkspace = workspaceID
            rib = r
        } else if let (ws, r) = ribbons.first(where: { $0.value.columnContaining(windowID: windowID) != nil }) {
            targetWorkspace = ws
            rib = r
        } else {
            return false
        }

        guard let (colIdx, _) = rib.columnContaining(windowID: windowID) else { return false }
        guard let tileIdx = rib.columns[colIdx].windows.firstIndex(where: { $0.id == windowID }) else { return false }

        let effectiveDid = (displayID != 0) ? displayID : (displayActiveWorkspaces.first(where: { $0.value == targetWorkspace })?.key ?? 0)
        let defaultArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        let usableHeight = (displayAreas[effectiveDid] ?? defaultArea).height

        let currentH: CGFloat
        if let fixed = rib.columns[colIdx].windows[tileIdx].fixedHeight {
            currentH = fixed
        } else {
            let solvedHeights = NiriAxisSolver.solveHeights(
                windows: rib.columns[colIdx].windows,
                totalHeight: usableHeight,
                gap: settings.gap,
                displayMode: rib.columns[colIdx].displayMode
            )
            currentH = solvedHeights[windowID] ?? (usableHeight / CGFloat(max(1, rib.columns[colIdx].windows.count)))
        }

        var newH = currentH + delta
        if let maxH = rib.columns[colIdx].windows[tileIdx].maxHeight {
            newH = min(newH, maxH)
        }
        if let minH = rib.columns[colIdx].windows[tileIdx].minHeight {
            newH = max(newH, minH)
        }
        newH = max(20.0, newH)

        rib.columns[colIdx].windows[tileIdx].fixedHeight = newH
        return true
    }

    /// Resets fixedHeight on NiriWindowNode to nil (restoring auto-proportional height sizing) and re-solves.
    @discardableResult
    public func resetWindowHeight(
        windowID: WindowID,
        in workspaceID: UInt64 = 0
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let rib: NiriRibbon
        if let r = ribbons[workspaceID], r.columnContaining(windowID: windowID) != nil {
            rib = r
        } else if let (_, r) = ribbons.first(where: { $0.value.columnContaining(windowID: windowID) != nil }) {
            rib = r
        } else {
            return false
        }

        guard let (colIdx, _) = rib.columnContaining(windowID: windowID) else { return false }
        guard let tileIdx = rib.columns[colIdx].windows.firstIndex(where: { $0.id == windowID }) else { return false }

        rib.columns[colIdx].windows[tileIdx].fixedHeight = nil
        return true
    }

    // MARK: - Cross-Display Window Migration (Feature 11)

    /// Migrates a window from one display to another display/workspace.
    @discardableResult
    public func moveWindowToDisplay(
        windowID: WindowID,
        fromDisplay: CGDirectDisplayID,
        toDisplay: CGDirectDisplayID,
        targetWorkspace: UInt64
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let sourceWorkspace = displayActiveWorkspaces[fromDisplay] ?? 0
        guard let sourceRibbon = ribbons[sourceWorkspace] else { return false }
        guard let (colIdx, _) = sourceRibbon.columnContaining(windowID: windowID) else { return false }
        guard let windowNode = sourceRibbon.columns[colIdx].removeWindow(id: windowID) else { return false }

        if sourceRibbon.columns[colIdx].windows.isEmpty {
            sourceRibbon.removeColumn(at: colIdx)
        }

        // Add to target ribbon
        let targetRibbon = ribbons[targetWorkspace] ?? {
            let r = NiriRibbon(workspaceID: targetWorkspace, centerMode: settings.centerMode)
            ribbons[targetWorkspace] = r
            return r
        }()

        displayActiveWorkspaces[toDisplay] = targetWorkspace

        if !targetRibbon.columns.isEmpty, targetRibbon.activeColumnIndex < targetRibbon.columns.count {
            targetRibbon.columns[targetRibbon.activeColumnIndex].addWindow(windowNode)
        } else {
            let col = NiriColumn(width: settings.defaultWidth, windows: [windowNode], activeTileIndex: 0)
            targetRibbon.appendColumn(col)
        }

        return true
    }

    // MARK: - Camera Helpers

    private func cameraProjection(
        for ribbon: NiriRibbon,
        workspaceID: UInt64
    ) -> (viewWidth: CGFloat, positions: [CGFloat], widths: [CGFloat], baseX: CGFloat)? {
        guard !ribbon.columns.isEmpty else { return nil }
        let displayID = displayActiveWorkspaces.first(where: { $0.value == workspaceID })?.key ?? 0
        let viewWidth = max(1.0, (displayAreas[displayID] ?? displayAreas[0])?.width ?? 1920.0)
        let widths = ribbon.columns.map { $0.width.resolvedWidth(for: viewWidth) }
        var positions: [CGFloat] = []
        positions.reserveCapacity(widths.count)
        var x: CGFloat = 0
        for width in widths {
            positions.append(x)
            x += width + settings.gap
        }
        let activeIndex = max(0, min(ribbon.columns.count - 1, ribbon.activeColumnIndex))
        let baseX = computeBaseCameraX(
            ribbon: ribbon,
            columnWorldXs: positions,
            columnWidths: widths,
            k: activeIndex,
            viewportWidth: viewWidth,
            gap: settings.gap
        )
        return (viewWidth, positions, widths, baseX)
    }

    private func currentCameraX(for ribbon: NiriRibbon, workspaceID: UInt64) -> CGFloat? {
        guard let projection = cameraProjection(for: ribbon, workspaceID: workspaceID) else { return nil }
        return projection.baseX + CGFloat(ribbon.viewOffset)
    }

    private func updateCameraAfterFocus(
        in ribbon: NiriRibbon,
        workspaceID: UInt64,
        previousCameraX: CGFloat?,
        previousColumnIndex: Int
    ) {
        guard let previousCameraX,
              let projection = cameraProjection(for: ribbon, workspaceID: workspaceID) else { return }
        let targetIndex = max(0, min(ribbon.columns.count - 1, ribbon.activeColumnIndex))
        guard targetIndex != previousColumnIndex else { return }

        let targetX = projection.positions[targetIndex]
        let targetWidth = projection.widths[targetIndex]
        let viewWidth = projection.viewWidth
        let centeredX = targetWidth >= viewWidth
            ? targetX
            : targetX - (viewWidth - targetWidth) / 2.0

        let cameraX: CGFloat
        if ribbon.centerMode == .always || targetWidth >= viewWidth {
            cameraX = centeredX
        } else if ribbon.centerMode == .onOverflow {
            let neighborIndex = previousColumnIndex > targetIndex
                ? min(targetIndex + 1, ribbon.columns.count - 1)
                : max(targetIndex - 1, 0)
            let neighborX = projection.positions[neighborIndex]
            let neighborWidth = projection.widths[neighborIndex]
            let span = max(targetX + targetWidth, neighborX + neighborWidth) - min(targetX, neighborX)
            cameraX = span + settings.gap * 2.0 > viewWidth
                ? centeredX
                : cameraXToReveal(
                    columnX: targetX,
                    columnWidth: targetWidth,
                    from: previousCameraX,
                    viewWidth: viewWidth
                )
        } else {
            cameraX = cameraXToReveal(
                columnX: targetX,
                columnWidth: targetWidth,
                from: previousCameraX,
                viewWidth: viewWidth
            )
        }
        ribbon.viewOffset = Double(cameraX - projection.baseX)
    }

    private func cameraXToReveal(
        columnX: CGFloat,
        columnWidth: CGFloat,
        from currentX: CGFloat,
        viewWidth: CGFloat
    ) -> CGFloat {
        let padding = max(0.0, min(settings.gap, (viewWidth - columnWidth) / 2.0))
        let alignLeft = columnX - padding
        let alignRight = columnX + columnWidth + padding - viewWidth
        if alignLeft >= currentX && alignRight <= currentX {
            return currentX
        }
        return abs(alignLeft - currentX) <= abs(alignRight - currentX)
            ? alignLeft
            : alignRight
    }

    private func computeBaseCameraX(
        ribbon: NiriRibbon,
        columnWorldXs: [CGFloat],
        columnWidths: [CGFloat],
        k: Int,
        viewportWidth: CGFloat,
        gap: CGFloat
    ) -> CGFloat {
        let n = ribbon.columns.count
        guard k >= 0 && k < n else { return 0.0 }
        let activeX = columnWorldXs[k]
        let activeW = columnWidths[k]

        switch ribbon.centerMode {
        case .always:
            if activeW >= viewportWidth {
                return activeX
            } else {
                return activeX - (viewportWidth - activeW) / 2.0
            }

        case .never:
            let padding = max(0.0, min(gap, (viewportWidth - activeW) / 2.0))
            return activeX - padding

        case .onOverflow:
            if n <= 1 {
                if activeW >= viewportWidth {
                    return activeX
                } else {
                    return activeX - (viewportWidth - activeW) / 2.0
                }
            } else {
                let neighborIdx = (k > 0) ? (k - 1) : (k + 1)
                let minX = min(activeX, columnWorldXs[neighborIdx])
                let maxX = max(activeX + activeW, columnWorldXs[neighborIdx] + columnWidths[neighborIdx])
                let combinedSpan = maxX - minX

                if combinedSpan <= viewportWidth {
                    // Both columns fit comfortably on screen: fit without centering
                    return minX - max(0.0, (viewportWidth - combinedSpan) / 2.0)
                } else {
                    // Overflow: center the active column
                    if activeW >= viewportWidth {
                        return activeX
                    } else {
                        return activeX - (viewportWidth - activeW) / 2.0
                    }
                }
            }
        }
    }

    // MARK: - Layout Calculation (solve)

    /// Solves the layout for a given workspace and display, mapping ribbon-local column
    /// geometries to global Quartz coordinates under the active centering policy.
    public func solve(
        workspaceID: UInt64 = 0,
        displayID: CGDirectDisplayID = 0
    ) -> [WindowID: CGRect] {
        lock.lock()
        defer { lock.unlock() }

        guard let ribbon = ribbons[workspaceID], !ribbon.columns.isEmpty else {
            return [:]
        }

        let defaultArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        let usableArea = displayAreas[displayID] ?? defaultArea
        let viewportWidth = usableArea.width
        let gap = settings.gap
        let n = ribbon.columns.count

        // 1. Compute column widths and world X coordinates along the ribbon
        var columnWidths: [CGFloat] = []
        var columnWorldXs: [CGFloat] = []
        var currentX: CGFloat = 0.0

        for col in ribbon.columns {
            let w = col.width.resolvedWidth(for: viewportWidth)
            columnWidths.append(w)
            columnWorldXs.append(currentX)
            currentX += w + gap
        }

        // 2. Determine base camera position under the centering policy
        let k = max(0, min(n - 1, ribbon.activeColumnIndex))

        let baseCameraX = computeBaseCameraX(
            ribbon: ribbon,
            columnWorldXs: columnWorldXs,
            columnWidths: columnWidths,
            k: k,
            viewportWidth: viewportWidth,
            gap: gap
        )

        // 3. Apply continuous viewOffset to camera
        let cameraX = baseCameraX + CGFloat(ribbon.viewOffset)

        // 4. Solve each column's vertical layout and project to screen coordinates
        var solved: [WindowID: CGRect] = [:]

        for i in 0..<n {
            let col = ribbon.columns[i]
            let colX = usableArea.origin.x + (columnWorldXs[i] - cameraX)
            let colW = columnWidths[i]

            let colBounds = CGRect(
                x: colX,
                y: usableArea.origin.y,
                width: colW,
                height: usableArea.height
            )

            let colSolved = NiriAxisSolver.solveColumn(
                windows: col.windows,
                columnBounds: colBounds,
                gap: gap,
                displayMode: col.displayMode
            )

            for (wid, rect) in colSolved {
                guard !floatingWindows.contains(wid) else { continue }
                if settings.windowInset > 0 {
                    solved[wid] = rect.insetBy(dx: settings.windowInset, dy: settings.windowInset)
                } else {
                    solved[wid] = rect
                }
            }
        }

        return solved
    }

    /// Retrieves active column index, column snapping points relative to active column, and viewport width.
    public func ribbonSwipeData(
        for workspaceID: UInt64 = 0,
        displayID: CGDirectDisplayID = 0
    ) -> (activeColumn: Int, snappingPoints: [Double], viewportWidth: Double)? {
        lock.lock()
        defer { lock.unlock() }

        guard let ribbon = ribbons[workspaceID], !ribbon.columns.isEmpty else {
            return nil
        }

        let defaultArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        let usableArea = displayAreas[displayID] ?? defaultArea
        let viewportWidth = Double(usableArea.width)
        let gap = Double(settings.gap)

        var columnWorldXs: [Double] = []
        var currentX: Double = 0.0
        for col in ribbon.columns {
            columnWorldXs.append(currentX)
            let w = Double(col.width.resolvedWidth(for: CGFloat(viewportWidth)))
            currentX += w + gap
        }

        let activeIdx = max(0, min(ribbon.columns.count - 1, ribbon.activeColumnIndex))
        let activeX = columnWorldXs[activeIdx]

        // Snapping points relative to active column so rest offset is 0.0,
        // and swiping left (dx < 0) advances toward higher column indices (snapping point < 0)
        let snappingPoints = columnWorldXs.map { activeX - $0 }

        return (
            activeColumn: activeIdx,
            snappingPoints: snappingPoints.isEmpty ? [0.0] : snappingPoints,
            viewportWidth: viewportWidth
        )
    }
}
