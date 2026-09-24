import Testing
import AppKit
import QuartzCore
import CoreGraphics
import Foundation
import OmniBridge
import OmniCore
import OmniUI

@Suite("Milestone M2 Challenger: Single-Border Concurrency & Leak Stress Tests", .serialized)
@MainActor
struct SingleBorderConcurrencyAndLeakStressTests {

    // MARK: - 1. High-Throughput Concurrent Focus & Unfocus Churn

    @Test("Challenger Concurrency: 500 rapid concurrent focus and unfocus operations maintain singleton invariant without race or deadlock")
    func testConcurrentFocusAndUnfocusStress() async throws {
        let manager = HardwareBorderManager(
            connectionID: WindowServerConnection.current.connectionID,
            singleBorderOnly: true
        )

        // Seed initial focus to create the singleton window
        let seedFrame = CGRect(x: 100, y: 100, width: 800, height: 600)
        manager.focusWindow(id: 1000, frame: seedFrame, animated: false)

        guard let initialBorder = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist after initial focusWindow")
            return
        }

        let workerCount = 10
        let opsPerWorker = 50

        // Execute concurrent tasks interleaving focusWindow, unfocusActiveWindow, and property mutations
        await withTaskGroup(of: Void.self) { group in
            for workerID in 0..<workerCount {
                group.addTask { @MainActor in
                    for op in 0..<opsPerWorker {
                        let wid = UInt32(1001 + (workerID * opsPerWorker) + op)
                        let frame = CGRect(
                            x: CGFloat(100 + (op % 10) * 10),
                            y: CGFloat(100 + (op % 10) * 10),
                            width: CGFloat(400 + (op % 20) * 5),
                            height: CGFloat(300 + (op % 20) * 5)
                        )

                        switch op % 4 {
                        case 0:
                            manager.focusWindow(id: wid, frame: frame, animated: false)
                            #expect(manager.currentlyFocusedWindowID == wid)
                            #expect(manager.activeBorderWindow === initialBorder)
                            #expect(manager.activeBorderWindow?.isAttached == true)
                        case 1:
                            manager.unfocusActiveWindow()
                            #expect(manager.currentlyFocusedWindowID == nil)
                            #expect(manager.activeBorderWindow === initialBorder)
                            #expect(manager.activeBorderWindow?.isAttached == false)
                        case 2:
                            // Dynamic property update interleaved
                            manager.borderWidth = CGFloat(2.0 + Double(op % 5))
                            manager.cornerRadius = CGFloat(6.0 + Double(op % 8))
                        case 3:
                            // Re-focus after unfocus
                            manager.focusWindow(id: wid, frame: frame, animated: false)
                            #expect(manager.currentlyFocusedWindowID == wid)
                            #expect(manager.activeBorderWindow === initialBorder)
                        default:
                            break
                        }
                    }
                }
            }
        }

        // Invariant check: Across all 500 interleaved concurrent operations,
        // the active border window instance identity must remain strictly identical
        #expect(manager.activeBorderWindow === initialBorder, "Singleton instance identity mutated during concurrent churn!")

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == nil)
    }

    // MARK: - 2. WindowServer Single-Window Surface Integrity & Zero Background Leaks

    @Test("Challenger Surface Integrity: Exactly ONE border window exists across 100 window transitions with zero background leaks")
    func testZeroBackgroundSurfacesAcross100Transitions() {
        let manager = HardwareBorderManager(
            connectionID: WindowServerConnection.current.connectionID,
            singleBorderOnly: true
        )

        var observedWindows: [HardwareBorderWindow] = []

        for i in 1...100 {
            let wid = UInt32(2000 + i)
            let frame = CGRect(x: CGFloat(i * 5), y: CGFloat(i * 5), width: 640, height: 480)

            manager.focusWindow(id: wid, frame: frame, animated: false)

            guard let active = manager.activeBorderWindow else {
                Issue.record("activeBorderWindow missing for window \(wid)")
                return
            }

            if observedWindows.isEmpty {
                observedWindows.append(active)
            } else {
                // Invariant: At no point may a second HardwareBorderWindow instance be allocated
                #expect(active === observedWindows[0], "Multiple HardwareBorderWindow instances detected! Leaked window at step \(i)")
            }

            #expect(manager.currentlyFocusedWindowID == wid)
            #expect(active.targetWindowID == wid)
            #expect(active.isAttached == true)
        }

        // Exactly one unique instance was ever observed
        #expect(observedWindows.count == 1)

        // Verify unfocus retains singleton and clears attachment
        manager.unfocusActiveWindow()
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.activeBorderWindow?.isAttached == false)
        #expect(manager.activeBorderWindow?.targetWindowID == 0)
        #expect(manager.activeBorderWindow === observedWindows[0])

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
    }

    // MARK: - 3. Concurrent Multi-Threaded Property Mutation Stress

    @Test("Challenger Concurrency: Concurrent property mutation and focus shifts maintain consistent view state")
    func testConcurrentPropertyMutationAndFocus() async {
        let manager = HardwareBorderManager(
            connectionID: WindowServerConnection.current.connectionID,
            cornerRadius: 12.0,
            rimWidth: 3.0,
            focusedColor: HardwareBorderView.defaultFocusedColor
        )

        let initialFrame = CGRect(x: 200, y: 200, width: 700, height: 500)
        manager.focusWindow(id: 3001, frame: initialFrame, animated: false)

        guard let border = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow missing")
            return
        }

        // Concurrently mutate colors, widths, and corner radii while shifting focus
        await withTaskGroup(of: Void.self) { group in
            // Task A: Mutates borderWidth
            group.addTask { @MainActor in
                for w in stride(from: 1.0, through: 10.0, by: 0.5) {
                    manager.borderWidth = CGFloat(w)
                    #expect(manager.borderWidth == CGFloat(w))
                    #expect(manager.rimWidth == CGFloat(w))
                    #expect(border.borderWidth == CGFloat(w))
                    #expect(border.borderView.rimWidth == CGFloat(w))
                }
            }

            // Task B: Mutates cornerRadius
            group.addTask { @MainActor in
                for r in stride(from: 0.0, through: 20.0, by: 1.0) {
                    manager.cornerRadius = CGFloat(r)
                    #expect(manager.cornerRadius == CGFloat(r))
                    #expect(border.cornerRadius == CGFloat(r))
                    #expect(border.borderView.cornerRadius == CGFloat(r))
                }
            }

            // Task C: Mutates activeColor
            group.addTask { @MainActor in
                let colors = [
                    CGColor(srgbRed: 1.0, green: 0.0, blue: 0.0, alpha: 1.0),
                    CGColor(srgbRed: 0.0, green: 1.0, blue: 0.0, alpha: 1.0),
                    CGColor(srgbRed: 0.0, green: 0.0, blue: 1.0, alpha: 1.0),
                    CGColor(srgbRed: 1.0, green: 1.0, blue: 0.0, alpha: 1.0),
                ]
                for color in colors {
                    manager.activeColor = color
                    #expect(manager.activeColor == color)
                    #expect(manager.focusedColor == color)
                    #expect(border.activeColor == color)
                    #expect(border.borderView.focusedColor == color)
                }
            }

            // Task D: Shifts focus between two windows
            group.addTask { @MainActor in
                for step in 0..<20 {
                    let wid = UInt32(3000 + (step % 2))
                    let frame = CGRect(x: 100 + CGFloat(step), y: 100, width: 600, height: 400)
                    manager.focusWindow(id: wid, frame: frame, animated: false)
                }
            }
        }

        #expect(manager.activeBorderWindow === border)
        manager.removeAllBorders()
    }

    // MARK: - 4. Rapid Focus Churn with Bounds Query Fallback & Inactive Updates

    @Test("Challenger Robustness: Inactive window frame updates and zero-dimension bounds do not corrupt active border")
    func testInactiveWindowUpdatesAndInvalidBoundsFallback() {
        let manager = HardwareBorderManager(
            connectionID: WindowServerConnection.current.connectionID
        )

        let validFrame = CGRect(x: 50, y: 50, width: 500, height: 400)
        manager.focusWindow(id: 4001, frame: validFrame, animated: false)

        #expect(manager.currentlyFocusedWindowID == 4001)
        #expect(manager.activeBorderWindow?.windowFrame == validFrame)
        let clearance = BorderGeometry.clearance(width: manager.rimWidth, scale: manager.activeBorderWindow?.backingScaleFactor ?? 2.0)
        #expect(manager.activeBorderWindow?.surfaceFrame == validFrame.insetBy(dx: -clearance, dy: -clearance).roundedToPhysicalPixels(scale: manager.activeBorderWindow?.backingScaleFactor ?? 2.0))

        // Attempting to update frame for an INACTIVE window (e.g. 4002) must NOT alter active border frame
        let inactiveFrame = CGRect(x: 999, y: 999, width: 100, height: 100)
        manager.updateWindowFrame(id: 4002, frame: inactiveFrame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 4001)
        #expect(manager.activeBorderWindow?.windowFrame == validFrame, "Active border frame was corrupted by update for inactive window!")

        // Unfocusing an inactive window (4002) must NOT unfocus active window (4001)
        manager.unfocusWindow(id: 4002)
        #expect(manager.currentlyFocusedWindowID == 4001)
        #expect(manager.activeBorderWindow?.isAttached == true)

        // Unfocusing the active window (4001) detaches and orders out
        manager.unfocusWindow(id: 4001)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.activeBorderWindow?.isAttached == false)

        // Attempting to focus non-existent window with invalid bounds triggers unfocus / orderOut
        manager.focusWindow(id: 999_999_998, frame: CGRect(x: 100, y: 100, width: 0, height: 0), animated: false)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.activeBorderWindow?.isAttached == false)

        manager.focusWindow(id: 999_999_999, frame: CGRect(x: 100, y: 100, width: 0, height: 200), animated: false)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.activeBorderWindow?.isAttached == false)

        manager.removeAllBorders()
    }

    // MARK: - 5. Enable/Disable Lifecycle and Border Property Clamping

    @Test("Challenger Lifecycle: isEnabled toggle tears down borders, and property clamping prevents invalid values")
    func testLifecycleToggleAndClamping() {
        let manager = HardwareBorderManager(
            connectionID: WindowServerConnection.current.connectionID
        )

        // Verify clamping on manager initialization and mutation
        manager.cornerRadius = -25.0
        #expect(manager.cornerRadius == 0.0)

        manager.rimWidth = -10.0
        #expect(manager.rimWidth == 0.5)

        manager.borderWidth = 0.0
        #expect(manager.borderWidth == 0.5)

        // Focus window while enabled
        manager.focusWindow(id: 5001, frame: CGRect(x: 100, y: 100, width: 400, height: 300), animated: false)
        #expect(manager.currentlyFocusedWindowID == 5001)
        #expect(manager.activeBorderWindow != nil)

        // Disable manager: must tear down all borders immediately
        manager.isEnabled = false
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == nil)

        // While disabled, focusWindow calls must be no-ops
        manager.focusWindow(id: 5002, frame: CGRect(x: 200, y: 200, width: 400, height: 300), animated: false)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.activeBorderWindow == nil)

        // Re-enable manager: subsequent focus restores active border
        manager.isEnabled = true
        manager.focusWindow(id: 5003, frame: CGRect(x: 300, y: 300, width: 400, height: 300), animated: false)
        #expect(manager.currentlyFocusedWindowID == 5003)
        #expect(manager.activeBorderWindow != nil)
        #expect(manager.activeBorderWindow?.targetWindowID == 5003)

        manager.removeAllBorders()
    }
}
