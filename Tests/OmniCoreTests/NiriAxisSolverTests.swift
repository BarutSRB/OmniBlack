import Testing
import CoreGraphics
import Foundation
@testable import OmniCore

@Suite("OmniCore Milestone M2: Niri Axis Solver Tests")
struct NiriAxisSolverTests {

    // MARK: - 1. Single Window Allocations

    @Test("Single window with auto height receives full total height")
    func testSingleWindowAutoHeight() {
        let node = NiriWindowNode(id: 101)
        let totalH: CGFloat = 1000.0
        let heights = NiriAxisSolver.solveHeights(windows: [node], totalHeight: totalH, gap: 10.0)

        #expect(heights.count == 1)
        #expect(heights[101] == 1000.0)
    }

    @Test("Single window with fixed height respects fixed height")
    func testSingleWindowFixedHeight() {
        let node = NiriWindowNode(id: 102, fixedHeight: 450.0)
        let totalH: CGFloat = 1000.0
        let heights = NiriAxisSolver.solveHeights(windows: [node], totalHeight: totalH, gap: 10.0)

        #expect(heights.count == 1)
        #expect(heights[102] == 450.0)
    }

    @Test("Single window clamps fixed height between min and max bounds")
    func testSingleWindowClampedHeight() {
        let nodeTooSmall = NiriWindowNode(id: 103, minHeight: 300.0, maxHeight: 600.0, fixedHeight: 150.0)
        let heights1 = NiriAxisSolver.solveHeights(windows: [nodeTooSmall], totalHeight: 1000.0)
        #expect(heights1[103] == 300.0)

        let nodeTooBig = NiriWindowNode(id: 104, minHeight: 200.0, maxHeight: 500.0, fixedHeight: 800.0)
        let heights2 = NiriAxisSolver.solveHeights(windows: [nodeTooBig], totalHeight: 1000.0)
        #expect(heights2[104] == 500.0)
    }

    // MARK: - 2. Pass 1 & Pass 2 Multi-Window Weight Allocations

    @Test("Two auto windows split available height equally when weights are identical")
    func testTwoWindowsEqualWeights() {
        let w1 = NiriWindowNode(id: 1, weight: 1.0)
        let w2 = NiriWindowNode(id: 2, weight: 1.0)
        let totalH: CGFloat = 1010.0
        let gap: CGFloat = 10.0 // 1 gap = 10pt -> available = 1000pt

        let heights = NiriAxisSolver.solveHeights(windows: [w1, w2], totalHeight: totalH, gap: gap)
        #expect(heights[1] == 500.0)
        #expect(heights[2] == 500.0)
    }

    @Test("Three auto windows split available height proportionally according to weights")
    func testThreeWindowsProportionalWeights() {
        let w1 = NiriWindowNode(id: 1, weight: 1.0)
        let w2 = NiriWindowNode(id: 2, weight: 2.0)
        let w3 = NiriWindowNode(id: 3, weight: 1.0)
        // 2 gaps = 20pt -> available = 1000pt. Total weight = 4.0.
        // w1 = 250, w2 = 500, w3 = 250
        let heights = NiriAxisSolver.solveHeights(windows: [w1, w2, w3], totalHeight: 1020.0, gap: 10.0)

        #expect(heights[1] == 250.0)
        #expect(heights[2] == 500.0)
        #expect(heights[3] == 250.0)
    }

    @Test("Fixed window allocates in Pass 1 and remaining pool is distributed in Pass 2")
    func testFixedAndAutoWindows() {
        let fixedNode = NiriWindowNode(id: 1, fixedHeight: 400.0)
        let autoNode1 = NiriWindowNode(id: 2, weight: 1.0)
        let autoNode2 = NiriWindowNode(id: 3, weight: 1.0)
        // totalHeight = 1020, gap = 10 (2 gaps = 20pt)
        // pool = 1000pt. Pass 1 takes 400pt. Remaining = 600pt.
        // Pass 2 splits 600pt equally -> 300pt each
        let heights = NiriAxisSolver.solveHeights(
            windows: [fixedNode, autoNode1, autoNode2],
            totalHeight: 1020.0,
            gap: 10.0
        )

        #expect(heights[1] == 400.0)
        #expect(heights[2] == 300.0)
        #expect(heights[3] == 300.0)
    }

    // MARK: - 3. Constraint Saturation and Iterative Relaxation

    @Test("Min height saturation locks candidate and relaxes over remaining windows")
    func testMinHeightSaturationAndRelaxation() {
        // Available pool = 1000pt (total 1010, gap 10).
        // If unconstrained: w1 (weight 1) would get 250, w2 (weight 3) would get 750.
        // But w1 has minHeight = 400!
        // Iteration 1: ideal for w1 is 250 < 400. Lock w1 at 400.
        // Remaining pool = 1000 - 400 = 600.
        // Iteration 2: w2 gets all 600.
        let w1 = NiriWindowNode(id: 1, minHeight: 400.0, weight: 1.0)
        let w2 = NiriWindowNode(id: 2, weight: 3.0)

        let heights = NiriAxisSolver.solveHeights(windows: [w1, w2], totalHeight: 1010.0, gap: 10.0)
        #expect(heights[1] == 400.0)
        #expect(heights[2] == 600.0)
    }

    @Test("Max height saturation locks candidate and relaxes over remaining windows")
    func testMaxHeightSaturationAndRelaxation() {
        // Available pool = 1000pt.
        // Weights: w1 = 3.0, w2 = 1.0. Unconstrained ideal: w1 = 750, w2 = 250.
        // But w1 has maxHeight = 550!
        // Iteration 1: ideal for w1 is 750 > 550. Lock w1 at 550.
        // Remaining pool = 1000 - 550 = 450.
        // Iteration 2: w2 gets 450.
        let w1 = NiriWindowNode(id: 1, maxHeight: 550.0, weight: 3.0)
        let w2 = NiriWindowNode(id: 2, weight: 1.0)

        let heights = NiriAxisSolver.solveHeights(windows: [w1, w2], totalHeight: 1010.0, gap: 10.0)
        #expect(heights[1] == 550.0)
        #expect(heights[2] == 450.0)
    }

    // MARK: - 4. Tabbed Mode Allocations

    @Test("Tabbed mode gives every window the full column height")
    func testTabbedModeFullHeight() {
        let w1 = NiriWindowNode(id: 10, fixedHeight: 200.0)
        let w2 = NiriWindowNode(id: 20, minHeight: 100.0, maxHeight: 300.0)
        let w3 = NiriWindowNode(id: 30, weight: 5.0)

        let heights = NiriAxisSolver.solveHeights(
            windows: [w1, w2, w3],
            totalHeight: 1200.0,
            gap: 15.0,
            displayMode: .tabbed
        )

        #expect(heights.count == 3)
        #expect(heights[10] == 1200.0)
        #expect(heights[20] == 1200.0)
        #expect(heights[30] == 1200.0)
    }

    // MARK: - 5. Full Column CGRect Layout

    @Test("solveColumn constructs contiguous non-overlapping frames in normal mode")
    func testSolveColumnNormal() {
        let w1 = NiriWindowNode(id: 1, weight: 1.0)
        let w2 = NiriWindowNode(id: 2, weight: 1.0)
        let colBounds = CGRect(x: 100, y: 50, width: 600, height: 810)
        let gap: CGFloat = 10.0

        let solved = NiriAxisSolver.solveColumn(
            windows: [w1, w2],
            columnBounds: colBounds,
            gap: gap,
            displayMode: .normal
        )

        let r1 = solved[1]!
        let r2 = solved[2]!

        #expect(abs(r1.origin.x - 100.0) < 0.001)
        #expect(abs(r1.origin.y - 50.0) < 0.001)
        #expect(abs(r1.width - 600.0) < 0.001)
        #expect(abs(r1.height - 400.0) < 0.001)

        #expect(abs(r2.origin.x - 100.0) < 0.001)
        #expect(abs(r2.origin.y - 460.0) < 0.001)
        #expect(abs(r2.width - 600.0) < 0.001)
        #expect(abs(r2.height - 400.0) < 0.001)
    }

    @Test("solveColumn constructs coincident stacked frames in tabbed mode")
    func testSolveColumnTabbed() {
        let w1 = NiriWindowNode(id: 1)
        let w2 = NiriWindowNode(id: 2)
        let colBounds = CGRect(x: 200, y: 100, width: 800, height: 900)

        let solved = NiriAxisSolver.solveColumn(
            windows: [w1, w2],
            columnBounds: colBounds,
            gap: 12.0,
            displayMode: .tabbed
        )

        #expect(solved[1] == colBounds)
        #expect(solved[2] == colBounds)
    }
}
