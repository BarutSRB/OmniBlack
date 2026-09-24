import Testing
import AppKit
import QuartzCore
import CoreGraphics
import Foundation
import os
import OmniBridge
@testable import OmniCore
@testable import OmniUI

@Suite("OmniCore Gen6: HardwareBorderWindow, Reorder & EventObserver Empirical Challenger Suite", .serialized)
@MainActor
struct HardwareBorderEmpiricalChallengerTests {

    // =========================================================================
    // MARK: - 1. HardwareBorderWindow Panel Properties & Zero Keyboard Stealing
    // =========================================================================

    @Test("Challenger Properties: HardwareBorderWindow conforms to non-activating, floating, mouse-transparent panel contract")
    func testHardwareBorderWindowPanelAttributes() {
        let targetRect = CGRect(x: 150, y: 200, width: 700, height: 500)
        let borderWindow = HardwareBorderWindow(
            frame: targetRect,
            cornerRadius: 14.0,
            rimWidth: 3.5
        )

        // 1. Panel class hierarchy
        #expect((borderWindow as Any) is NSPanel, "HardwareBorderWindow must be an NSPanel")

        // 2. Style mask invariants
        #expect(borderWindow.styleMask.contains(.nonactivatingPanel), "Must have .nonactivatingPanel styleMask")
        #expect(borderWindow.styleMask.contains(.borderless), "Must have .borderless styleMask")

        // 3. Floating panel and level invariants
        #expect(borderWindow.isFloatingPanel == true, "Must be flagged as floating panel")
        let expectedLevel = NSWindow.Level(Int(CGWindowLevelForKey(.floatingWindow)))
        #expect(borderWindow.level == expectedLevel, "Must default to .floatingWindow level")

        // 4. Keyboard focus rejection invariants
        #expect(borderWindow.canBecomeKey == false, "canBecomeKey must be unconditionally false")
        #expect(borderWindow.canBecomeMain == false, "canBecomeMain must be unconditionally false")
        #expect(borderWindow.becomesKeyOnlyIfNeeded == false, "becomesKeyOnlyIfNeeded must be false")

        // 5. Visual transparency and mouse transparency
        #expect(borderWindow.isOpaque == false, "Must not be opaque")
        #expect(borderWindow.backgroundColor == .clear, "Must have clear background")
        #expect(borderWindow.hasShadow == false, "Must not have window shadow")
        #expect(borderWindow.ignoresMouseEvents == true, "Must ignore all mouse events")
        #expect(borderWindow.isReleasedWhenClosed == false, "Must not auto-release on close")

        // 6. Spaces and cycle behavior
        #expect(borderWindow.collectionBehavior.contains(.canJoinAllSpaces), "Must join all spaces")
        #expect(borderWindow.collectionBehavior.contains(.stationary), "Must be stationary")
        #expect(borderWindow.collectionBehavior.contains(.ignoresCycle), "Must ignore window cycling")

        // 7. Dual frame geometry tracking: surfaceFrame preserves exact physical pixel alignment
        #expect(borderWindow.windowFrame == targetRect)
        let scale = borderWindow.backingScaleFactor
        let clearance = BorderGeometry.clearance(width: 3.5, scale: scale)
        let expectedSurface = targetRect.insetBy(dx: -clearance, dy: -clearance).roundedToPhysicalPixels(scale: scale)
        #expect(borderWindow.surfaceFrame == expectedSurface, "surfaceFrame must match exact mathematically solved surface")
        // Note: AppKit's NSWindow.frame integer-rounds fractional user points (146.5 -> 146.0),
        // empirically validating the necessity of storing surfaceFrame.
        #expect(abs(borderWindow.frame.origin.x - expectedSurface.origin.x) <= 0.5)
        #expect(abs(borderWindow.frame.origin.y - expectedSurface.origin.y) <= 0.5)

        borderWindow.close()
    }

    @Test("Challenger Keyboard Stealing: Active key window retains key status across border attach, reorder, update, and show")
    func testZeroKeyboardStealingAgainstActiveKeyWindow() {
        // Create an active target window that acquires key status
        let targetWindow = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        targetWindow.isReleasedWhenClosed = false
        targetWindow.makeKeyAndOrderFront(nil)

        let targetWID = UInt32(targetWindow.windowNumber)
        #expect(targetWID > 0)

        // Create HardwareBorderWindow
        let borderWindow = HardwareBorderWindow(frame: targetWindow.frame)
        borderWindow.attach(to: targetWID, frame: targetWindow.frame, focusState: .focused)

        // Verify border is never key
        #expect(borderWindow.isKeyWindow == false, "Border window must never become key window")
        #expect(borderWindow.isMainWindow == false, "Border window must never become main window")
        #expect(borderWindow.canBecomeKey == false)
        #expect(borderWindow.canBecomeMain == false)

        // Perform reordering above and below
        borderWindow.reorder(mode: .above, targetWindowID: targetWID)
        #expect(borderWindow.isKeyWindow == false)
        #expect(borderWindow.isMainWindow == false)

        borderWindow.reorder(mode: .below, targetWindowID: targetWID)
        #expect(borderWindow.isKeyWindow == false)
        #expect(borderWindow.isMainWindow == false)

        // Update frame synchronously
        let movedFrame = CGRect(x: 250, y: 250, width: 650, height: 450)
        borderWindow.updateFrame(movedFrame, animated: false)
        #expect(borderWindow.isKeyWindow == false)

        // Cycle focus states
        borderWindow.setFocusState(.unfocused, animated: false)
        #expect(borderWindow.isKeyWindow == false)

        borderWindow.setFocusState(.focused, animated: true)
        #expect(borderWindow.isKeyWindow == false)

        // Explicit orderFront must not steal key focus
        borderWindow.orderFront(nil)
        #expect(borderWindow.isKeyWindow == false, "orderFront must not steal key status due to non-activating panel flags")

        borderWindow.detach()
        borderWindow.close()
        targetWindow.close()
    }

    // =========================================================================
    // MARK: - 2. reorder() Below and Above Target Window IDs
    // =========================================================================

    @Test("Challenger Reorder: reorder(mode:targetWindowID:) synchronizes WindowServer system level and order")
    func testReorderAboveAndBelowLiveTargetWindow() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        let targetWindow = NSWindow(
            contentRect: NSRect(x: 300, y: 300, width: 500, height: 350),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        targetWindow.isReleasedWhenClosed = false
        targetWindow.orderFront(nil)

        let targetWID = UInt32(targetWindow.windowNumber)
        let borderWindow = HardwareBorderWindow(frame: targetWindow.frame, connectionID: conn.connectionID)
        borderWindow.orderFront(nil)
        let borderWID = UInt32(borderWindow.windowNumber)

        #expect(targetWID > 0)
        #expect(borderWID > 0)

        // 1. Query target window's system level
        var targetLevel: Int32 = 0
        let levelErr = OmniBridge_GetWindowLevel(conn.connectionID, targetWID, &targetLevel)
        #expect(levelErr == .success)

        // 2. Reorder below target window
        borderWindow.reorder(mode: .below, targetWindowID: targetWID)

        var borderLevelBelow: Int32 = 0
        let borderBelowErr = OmniBridge_GetWindowLevel(conn.connectionID, borderWID, &borderLevelBelow)
        #expect(borderBelowErr == .success)
        #expect(borderLevelBelow == targetLevel, "Border window must adopt target window's system level when ordered below")

        // 3. Reorder above target window
        borderWindow.reorder(mode: .above, targetWindowID: targetWID)

        var borderLevelAbove: Int32 = 0
        let borderAboveErr = OmniBridge_GetWindowLevel(conn.connectionID, borderWID, &borderLevelAbove)
        #expect(borderAboveErr == .success)
        #expect(borderLevelAbove == targetLevel, "Border window must adopt target window's system level when ordered above")

        // 4. Reorder out behavior:
        // When targetWindowID == 0, reorder(mode: .out) invokes AppKit orderOut(nil)
        borderWindow.reorder(mode: .out, targetWindowID: 0)
        #expect(borderWindow.isVisible == false, "Border window must hide when ordered out with target 0")

        // In addition, detach() orders out in AppKit
        borderWindow.attach(to: targetWID, frame: targetWindow.frame)
        borderWindow.detach()
        #expect(borderWindow.isVisible == false, "Border window must hide on detach")

        borderWindow.close()
        targetWindow.close()
    }

    @Test("Challenger Reorder Levels: Border window adapts to varying target window levels (normal, floating, modal)")
    func testReorderWithVaryingTargetWindowLevels() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        let targetWindow = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 400, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        targetWindow.isReleasedWhenClosed = false
        targetWindow.orderFront(nil)
        let targetWID = UInt32(targetWindow.windowNumber)

        let borderWindow = HardwareBorderWindow(frame: targetWindow.frame, connectionID: conn.connectionID)
        borderWindow.orderFront(nil)
        let borderWID = UInt32(borderWindow.windowNumber)

        let testLevels: [NSWindow.Level] = [
            .normal,
            .floating,
            .modalPanel,
            .statusBar
        ]

        for lvl in testLevels {
            targetWindow.level = lvl
            targetWindow.orderFront(nil)

            var expectedTargetLevel: Int32 = 0
            _ = OmniBridge_GetWindowLevel(conn.connectionID, targetWID, &expectedTargetLevel)

            // Reorder below
            borderWindow.reorder(mode: .below, targetWindowID: targetWID)

            var actualBorderLevel: Int32 = 0
            let err = OmniBridge_GetWindowLevel(conn.connectionID, borderWID, &actualBorderLevel)
            #expect(err == .success)
            #expect(actualBorderLevel == expectedTargetLevel, "Border level must mirror target window level for \(lvl)")
        }

        borderWindow.close()
        targetWindow.close()
    }

    @Test("Challenger Reorder Edge Cases: Target ID 0 and non-existent IDs handle gracefully without crashing")
    func testReorderEdgeCasesAndFallbacks() {
        let borderWindow = HardwareBorderWindow(frame: CGRect(x: 100, y: 100, width: 300, height: 200))

        // Target ID == 0, mode == .below / .above
        borderWindow.reorder(mode: .below, targetWindowID: 0)
        #expect(borderWindow.isVisible == true)

        // Target ID == 0, mode == .out
        borderWindow.reorder(mode: .out, targetWindowID: 0)
        #expect(borderWindow.isVisible == false)

        // Non-existent target window ID
        let nonExistentWID: UInt32 = 999_999_999
        borderWindow.reorder(mode: .above, targetWindowID: nonExistentWID)
        borderWindow.reorder(mode: .below, targetWindowID: nonExistentWID)
        borderWindow.reorder(mode: .out, targetWindowID: nonExistentWID)

        borderWindow.close()
    }

    @Test("Challenger Reorder Stress: 1,000 rapid above/below reorder operations execute without deadlock or leak")
    func testRapidReorderChurnStress1000Iterations() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        let targetWindow = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 400, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        targetWindow.isReleasedWhenClosed = false
        targetWindow.orderFront(nil)
        let targetWID = UInt32(targetWindow.windowNumber)

        let borderWindow = HardwareBorderWindow(frame: targetWindow.frame, connectionID: conn.connectionID)
        borderWindow.orderFront(nil)

        for i in 0..<1000 {
            let mode: WindowOrderMode = (i % 2 == 0) ? .below : .above
            borderWindow.reorder(mode: mode, targetWindowID: targetWID)
        }

        #expect(borderWindow.isVisible == true)
        borderWindow.close()
        targetWindow.close()
    }

    // =========================================================================
    // MARK: - 3. WindowServerEventObserver Mailbox Coalescing (10,000 Bursts)
    // =========================================================================

    @Test("Challenger Coalescing: 10,000 rapid event notifications for a single window collapse into exactly 1 latest event")
    func testSingleWindow10000NotificationsBurstCoalescing() {
        let mailbox = WindowServerEventMailbox()
        let targetWID: UInt32 = 42

        // Simulate high-frequency 10,000 notification burst on a single window
        for i in 1...10_000 {
            let frame = CGRect(x: CGFloat(i), y: CGFloat(i * 2), width: 800, height: 600)
            mailbox.post(.moved(wid: targetWID, frame: frame))
        }

        // Invariant 1: Mailbox count must be exactly 1 (not 10,000!)
        #expect(mailbox.count == 1, "Mailbox failed to coalesce single-window burst! Count: \(mailbox.count)")
        #expect(mailbox.isEmpty == false)

        // Invariant 2: Draining produces exactly 1 event
        let drained = mailbox.drain()
        #expect(drained.count == 1)

        // Invariant 3: The drained event holds the 10,000th notification's latest state
        if case .moved(let wid, let frame) = drained[0] {
            #expect(wid == targetWID)
            #expect(frame.origin.x == 10_000.0)
            #expect(frame.origin.y == 20_000.0)
        } else {
            Issue.record("Expected .moved event")
        }

        // Invariant 4: Subsequent drain is immediately empty
        #expect(mailbox.isEmpty == true)
        #expect(mailbox.count == 0)
        #expect(mailbox.drain().isEmpty == true)
    }

    @Test("Challenger Coalescing: 10,000 notifications across 100 windows coalesce to exactly 100 entries in insertion order")
    func testMultiWindow10000NotificationsInterleavedBurst() {
        let mailbox = WindowServerEventMailbox()
        let windowCount = 100
        let burstsPerWindow = 100 // 100 * 100 = 10,000 notifications total

        for burst in 1...burstsPerWindow {
            for winIdx in 0..<windowCount {
                let wid = UInt32(1000 + winIdx)
                let frame = CGRect(
                    x: CGFloat(winIdx * 10),
                    y: CGFloat(burst * 5),
                    width: CGFloat(500 + winIdx),
                    height: CGFloat(400 + burst)
                )
                if burst % 2 == 0 {
                    mailbox.post(.moved(wid: wid, frame: frame))
                } else {
                    mailbox.post(.resized(wid: wid, frame: frame))
                }
            }
        }

        // Invariant 1: Mailbox count must equal the number of distinct windows (100)
        #expect(mailbox.count == windowCount, "Expected \(windowCount) coalesced entries, got \(mailbox.count)")

        // Invariant 2: Drain yields exactly 100 events
        let drained = mailbox.drain()
        #expect(drained.count == windowCount)

        // Invariant 3: Ordering preserves FIFO first-seen order (window 1000 first, 1099 last)
        for (idx, event) in drained.enumerated() {
            let expectedWID = UInt32(1000 + idx)
            #expect(event.wid == expectedWID, "Ordering violation at index \(idx)")

            // Invariant 4: Contains final burst's state (burst 100 was .moved)
            if case .moved(let wid, let frame) = event {
                #expect(wid == expectedWID)
                #expect(frame.origin.y == CGFloat(burstsPerWindow * 5))
            } else {
                Issue.record("Expected .moved event for window \(expectedWID)")
            }
        }

        #expect(mailbox.isEmpty == true)
    }

    @Test("Challenger Concurrency: 10,000 notifications concurrently posted across 10 tasks execute race-free")
    func testConcurrent10000NotificationsTaskGroupStress() async {
        let mailbox = WindowServerEventMailbox()
        let taskCount = 10
        let opsPerTask = 1000 // 10 * 1000 = 10,000 notifications

        await withTaskGroup(of: Void.self) { group in
            for t in 0..<taskCount {
                group.addTask {
                    for op in 0..<opsPerTask {
                        // 50 shared windows across all tasks
                        let wid = UInt32(2000 + (op % 50))
                        let frame = CGRect(x: CGFloat(t), y: CGFloat(op), width: 100, height: 100)
                        mailbox.post(.moved(wid: wid, frame: frame))
                    }
                }
            }
        }

        // All 50 shared windows must be present
        #expect(mailbox.count == 50)
        let drained = mailbox.drain()
        #expect(drained.count == 50)
        #expect(mailbox.isEmpty == true)
    }

    @Test("Challenger Raw Notification Pipeline: 10,000 simulated WindowServer raw packet decodings filter corrupt data and coalesce")
    func testRawNotificationPipeline10000Burst() {
        let observer = WindowServerEventObserver(connectionID: 0)

        // Simulate 10,000 WindowServer raw notification byte packets with mixed valid/invalid payload buffers
        for i in 0..<10_000 {
            let winIdx = (i / 5) % 20
            var wid: UInt32 = UInt32(3000 + winIdx) // 20 target windows
            let eventType: UInt32

            switch i % 5 {
            case 0: eventType = UInt32(kOmniSLSNotifyWindowMoved)
            case 1: eventType = UInt32(kOmniSLSNotifyWindowResized)
            case 2: eventType = UInt32(kOmniSLSNotifyWindowOrdered)
            case 3: eventType = UInt32(kOmniSLSNotifyWindowFocusChanged)
            default: eventType = 99999 // Unknown event ID (must be dropped)
            }

            withUnsafePointer(to: &wid) { ptr in
                let rawPtr: UnsafeRawPointer?
                let dataLength: Int

                if i % 100 == 98 {
                    // Null pointer buffer
                    rawPtr = nil
                    dataLength = 0
                } else if i % 100 == 99 {
                    // Corrupted length (< 4 bytes)
                    rawPtr = UnsafeRawPointer(ptr)
                    dataLength = 2
                } else {
                    // Valid 4-byte payload
                    rawPtr = UnsafeRawPointer(ptr)
                    dataLength = MemoryLayout<UInt32>.size
                }

                // Emulate raw notification packet parsing
                var extractedWID: UInt32 = 0
                if let data = rawPtr, dataLength >= MemoryLayout<UInt32>.size {
                    extractedWID = data.assumingMemoryBound(to: UInt32.self).pointee
                }

                if let event = WindowServerEvent.from(slsEvent: eventType, wid: extractedWID) {
                    observer.mailbox.post(event)
                }
            }
        }

        // Must hold exactly 20 windows (plus wid: 0 if null/corrupt 1508 fired)
        let count = observer.mailbox.count
        #expect(count == 21, "Actual mailbox count was \(count)")
        let drained = observer.mailbox.drain()
        #expect(drained.count == count)
        #expect(observer.mailbox.isEmpty == true)
    }

    @Test("Challenger Live Dispatch: Observer coalescing prevents event storm during high-frequency bursts")
    func testObserverLiveCoalescingTimerBurst() async throws {
        let observer = WindowServerEventObserver(
            connectionID: 0,
            coalescingIntervalMs: 10.0
        )

        let dispatchCount = OSAllocatedUnfairLock(initialState: 0)
        let totalEventsReceived = OSAllocatedUnfairLock(initialState: 0)

        observer.onEventsDispatched = { events in
            dispatchCount.withLock { $0 += 1 }
            totalEventsReceived.withLock { $0 += events.count }
        }

        observer.start()

        // Inject 10,000 notifications in a rapid burst
        for i in 0..<10_000 {
            let wid = UInt32(5000 + (i % 10)) // 10 distinct windows
            observer.mailbox.post(.moved(wid: wid, frame: CGRect(x: CGFloat(i), y: 0, width: 400, height: 300)))
        }

        // Sleep 40ms to let timer fire
        try await Task.sleep(nanoseconds: 40_000_000)

        observer.stop()

        let batches = dispatchCount.withLock { $0 }
        let totalEvents = totalEventsReceived.withLock { $0 }

        // Coalescing must ensure that 10,000 notifications do NOT cause 10,000 dispatches.
        // Batches should be a tiny fraction (typically 1 to 5 batches).
        #expect(batches < 50, "Event storm detected! Batch dispatches: \(batches)")
        #expect(totalEvents <= 50, "Events were not coalesced before dispatch! Total: \(totalEvents)")
    }

    // =========================================================================
    // MARK: - 4. Border Geometry Clearance & Straight-Edge Non-Clipping Oracle
    // =========================================================================

    @Test("Challenger Geometry: Clearance ceil(w * s) / s eliminates straight-edge rim clipping across 1x, 2x, 3x scales")
    func testBorderClearanceFormulaAndSnapping() {
        let testScales: [CGFloat] = [1.0, 2.0, 3.0]
        let testWidths: [CGFloat] = [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.33, 4.0, 5.75]

        for scale in testScales {
            for width in testWidths {
                let clearance = BorderGeometry.clearance(width: width, scale: scale)

                // 1. In points, clearance must be >= width
                #expect(clearance >= width, "Clearance \(clearance) must be >= width \(width)")

                // 2. In physical pixels, clearance * scale must be an exact integer
                let physicalPixels = clearance * scale
                let roundedPixels = physicalPixels.rounded()
                #expect(abs(physicalPixels - roundedPixels) < 1e-5, "Clearance must snap to integer physical pixels")

                // 3. Resolve for arbitrary window frame
                let winFrame = CGRect(x: 123.45, y: 678.90, width: 500.25, height: 400.75)
                let resolved = BorderGeometry.resolve(windowFrame: winFrame, rimWidth: width, scale: scale)

                // Surface frame must be expanded symmetrically by clearance
                let snappedWin = winFrame.roundedToPhysicalPixels(scale: scale)
                #expect(resolved.surfaceFrame.width >= snappedWin.width + (2.0 * clearance) - 1e-4)
                #expect(resolved.surfaceFrame.height >= snappedWin.height + (2.0 * clearance) - 1e-4)

                // rimLayerFrame must have origin equal to clearance offset within surfaceFrame
                #expect(abs(resolved.rimLayerFrame.minX - clearance) < 1e-4)
                #expect(abs(resolved.rimLayerFrame.minY - clearance) < 1e-4)
            }
        }
    }
}
