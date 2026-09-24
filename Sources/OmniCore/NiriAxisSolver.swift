import Foundation
import CoreGraphics

// =============================================================================
// MARK: - NiriAxisSolver
// =============================================================================

/// 2-pass vertical constraint solver for Niri columns.
/// Allocates fixed heights in Pass 1, then iteratively relaxes auto-sized heights
/// based on relative weights and min/max height bounds in Pass 2 until monotonic convergence.
public enum NiriAxisSolver: Sendable {

    /// Solves the vertical heights for all windows in a column.
    /// - Parameters:
    ///   - windows: The ordered list of window nodes in the column.
    ///   - totalHeight: Total usable vertical height in points.
    ///   - gap: Inter-window vertical gap in points.
    ///   - displayMode: Column display mode (.normal or .tabbed).
    /// - Returns: Dictionary mapping each WindowID to its resolved height in points.
    public static func solveHeights(
        windows: [NiriWindowNode],
        totalHeight: CGFloat,
        gap: CGFloat = 0.0,
        displayMode: ColumnDisplayMode = .normal
    ) -> [WindowID: CGFloat] {
        guard !windows.isEmpty else { return [:] }

        // In tabbed mode: Every window receives full column height
        if displayMode == .tabbed {
            var heights: [WindowID: CGFloat] = [:]
            let h = max(1.0, totalHeight)
            for w in windows {
                heights[w.id] = h
            }
            return heights
        }

        let n = windows.count
        if n == 1 {
            let w = windows[0]
            var h: CGFloat = totalHeight
            if let fixed = w.fixedHeight {
                h = fixed
            }
            if let minH = w.minHeight { h = max(h, minH) }
            if let maxH = w.maxHeight { h = min(h, maxH) }
            return [w.id: max(1.0, h)]
        }

        let totalGaps = max(0.0, CGFloat(n - 1) * gap)
        var remainingPool = totalHeight - totalGaps
        var resolvedHeights: [WindowID: CGFloat] = [:]
        var activeWindows: [NiriWindowNode] = []

        // ---------------------------------------------------------------------
        // Pass 1: Fixed Height Reservation & Exact Constraints
        // ---------------------------------------------------------------------
        for w in windows {
            if let fixed = w.fixedHeight {
                var h = fixed
                if let minH = w.minHeight { h = max(h, minH) }
                if let maxH = w.maxHeight { h = min(h, maxH) }
                let clampedH = max(1.0, h)
                resolvedHeights[w.id] = clampedH
                remainingPool -= clampedH
            } else if let minH = w.minHeight, let maxH = w.maxHeight, minH >= maxH {
                let clampedH = max(1.0, minH)
                resolvedHeights[w.id] = clampedH
                remainingPool -= clampedH
            } else {
                activeWindows.append(w)
            }
        }

        // ---------------------------------------------------------------------
        // Pass 2: Iterative Proportional Relaxation with Monotonic Clamping
        // ---------------------------------------------------------------------
        while !activeWindows.isEmpty {
            if remainingPool <= 0 {
                // Height pool exhausted: assign minimum heights to remaining windows
                for w in activeWindows {
                    let minH = w.minHeight ?? 1.0
                    resolvedHeights[w.id] = max(1.0, minH)
                }
                activeWindows.removeAll()
                break
            }

            let totalWeight = activeWindows.reduce(0.0) { $0 + max(0.0001, $1.weight) }
            var worstCandidateIndex: Int?
            var worstViolationDelta: CGFloat = 0.0
            var worstIsMin: Bool = true

            // Test candidate allocations to detect constraint violations
            for (idx, w) in activeWindows.enumerated() {
                let weightFraction = CGFloat(max(0.0001, w.weight) / totalWeight)
                let ideal = remainingPool * weightFraction

                if let minH = w.minHeight, ideal < minH {
                    let delta = minH - ideal
                    if delta > worstViolationDelta {
                        worstViolationDelta = delta
                        worstCandidateIndex = idx
                        worstIsMin = true
                    }
                } else if let maxH = w.maxHeight, ideal > maxH {
                    let delta = ideal - maxH
                    if delta > worstViolationDelta {
                        worstViolationDelta = delta
                        worstCandidateIndex = idx
                        worstIsMin = false
                    }
                }
            }

            if let idx = worstCandidateIndex {
                // Lock the worst-violating candidate and restart relaxation
                let w = activeWindows.remove(at: idx)
                let lockedH: CGFloat
                if worstIsMin {
                    lockedH = max(1.0, w.minHeight ?? 1.0)
                } else {
                    lockedH = max(1.0, w.maxHeight ?? 1.0)
                }
                resolvedHeights[w.id] = lockedH
                remainingPool -= lockedH
            } else {
                // No violations: all remaining windows satisfy their constraints
                for w in activeWindows {
                    let weightFraction = CGFloat(max(0.0001, w.weight) / totalWeight)
                    let h = max(1.0, remainingPool * weightFraction)
                    resolvedHeights[w.id] = h
                }
                activeWindows.removeAll()
                break
            }
        }

        return resolvedHeights
    }

    /// Solves the full geometric CGRect bounds for each window within the column.
    /// - Parameters:
    ///   - windows: The ordered list of window nodes.
    ///   - columnBounds: The bounding rectangle of the column in screen or ribbon coordinates.
    ///   - gap: Inter-window vertical gap in points.
    ///   - displayMode: Column display mode (.normal or .tabbed).
    /// - Returns: Dictionary mapping each WindowID to its resolved CGRect frame.
    public static func solveColumn(
        windows: [NiriWindowNode],
        columnBounds: CGRect,
        gap: CGFloat = 0.0,
        displayMode: ColumnDisplayMode = .normal
    ) -> [WindowID: CGRect] {
        guard !windows.isEmpty else { return [:] }

        if displayMode == .tabbed {
            var result: [WindowID: CGRect] = [:]
            for w in windows {
                result[w.id] = columnBounds
            }
            return result
        }

        let heights = solveHeights(
            windows: windows,
            totalHeight: columnBounds.height,
            gap: gap,
            displayMode: displayMode
        )

        var result: [WindowID: CGRect] = [:]
        var currentY = columnBounds.origin.y

        for w in windows {
            let h = heights[w.id] ?? max(1.0, columnBounds.height / CGFloat(windows.count))
            result[w.id] = CGRect(
                x: columnBounds.origin.x,
                y: currentY,
                width: columnBounds.width,
                height: h
            )
            currentY += h + gap
        }

        return result
    }
}
