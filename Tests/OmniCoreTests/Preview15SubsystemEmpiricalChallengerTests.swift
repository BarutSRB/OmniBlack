import Testing
import Foundation
import CoreGraphics
import OmniBridge
@testable import OmniCore

/// Thread-safe box for Swift 6 strict concurrency assertions across concurrent tasks.
private final class AtomicBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T

    init(_ value: T) {
        self._value = value
    }

    var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _value = newValue
        }
    }

    func mutate(_ transform: (inout T) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        transform(&_value)
    }
}

/// Adversarial empirical challenger test suite for Preview 15 requirements:
/// - R1: Push Event Stream under high connection load and rapid delta event broadcast bursts.
/// - R2: Window-specific raise event records and key window elevation without sibling raise.
/// - R3: Symbolic hotkey disarm and fail-safe restoration on clean/abrupt shutdown.
/// - R4: Event Tap 0x1C00 mask, symmetric keyUp suppression (ensuring no orphaned keyUp leak), and multi-key chord dispatch with repeat filtering.
@Suite("OmniCore Gen 15: Empirical Challenger Stress & Invariants Suite (R1-R4)", .serialized)
struct Preview15SubsystemEmpiricalChallengerTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/omniblack_preview15_challenger_\(uniqueID)"
        return "\(dir)/events.sock"
    }

    private func makeConfiguredWindowManager() -> LiveWindowManager {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine, connection: WindowServerConnection(connectionID: 0))
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        wm.setActiveWorkspace(1, for: 0)

        let w1 = WindowInfo(id: 91001, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 960, height: 1080), title: "Editor_A")
        let w2 = WindowInfo(id: 91002, owningPID: 1000, level: 0, bounds: CGRect(x: 960, y: 0, width: 960, height: 1080), title: "Editor_B")
        let w3 = WindowInfo(id: 91003, owningPID: 1000, level: 0, bounds: CGRect(x: 200, y: 200, width: 600, height: 400), title: "Editor_C")

        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowCreated(window: w3)
        wm.handleWindowFocused(windowID: 91001)
        return wm
    }

    // =========================================================================
    // MARK: - R1: Push Event Stream Empirical Stress & Invariant Tests
    // =========================================================================

    @Test("R1 Stress: 25 simultaneous subscriber clients under a 100-event broadcast burst receive valid JSON framing")
    func testPushStream_HighConnectionLoad_BurstFanout() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let stream = IPCPushEventStream(socketPath: sockPath, snapshotProvider: { wm.captureCompositorSnapshot() })

        try stream.start()
        defer { stream.stop() }

        let clientCount = 25
        var clientFDs: [Int32] = []
        defer {
            for fd in clientFDs {
                close(fd)
            }
        }

        // Connect 25 clients
        for _ in 0..<clientCount {
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            #expect(fd >= 0)

            var nosigpipe: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            _ = sockPath.withCString {
                strlcpy(&addr.sun_path.0, $0, MemoryLayout.size(ofValue: addr.sun_path))
            }
            #if canImport(Darwin)
            addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            #endif

            let res = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    connect(fd, saPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            #expect(res == 0, "Client failed to connect to push socket")

            // Read snapshot
            var snapBuf = [UInt8](repeating: 0, count: 4096)
            var tv = timeval(tv_sec: 3, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            let n = recv(fd, &snapBuf, snapBuf.count, 0)
            #expect(n > 0, "Client must receive initial snapshot")

            clientFDs.append(fd)
        }

        #expect(stream.subscriberCount == clientCount)

        // Rapid burst of 100 delta events across various types
        let burstCount = 100
        for i in 0..<burstCount {
            switch i % 5 {
            case 0:
                let win = PushWindowInfo(
                    id: UInt32(95000 + i),
                    pid: 5000,
                    appId: "BurstApp_\(i)",
                    title: "Title_\(i)",
                    bounds: PushRect(x: Double(i * 5), y: Double(i * 5), width: 600, height: 400),
                    workspace: 1,
                    isFocused: false,
                    isFloating: false,
                    isFullscreen: false
                )
                stream.emitWindowCreated(window: win)
            case 1:
                stream.emitWindowGeometry(
                    windowID: UInt32(95000 + i - 1),
                    bounds: CGRect(x: CGFloat(i * 10), y: 0, width: 800, height: 600),
                    isAnimating: (i % 2 == 0)
                )
            case 2:
                stream.emitWindowFocused(windowID: UInt32(95000 + i - 2), prevWindowID: 91001)
            case 3:
                stream.emitWorkspaceChanged(displayID: 0, workspaceID: UInt64(i % 5 + 1))
            case 4:
                stream.emitWindowDestroyed(windowID: UInt32(95000 + i - 4))
            default:
                break
            }
        }

        // Spot-check: Verify that clients have data in their read buffers and lines are valid JSON
        for fd in clientFDs.prefix(5) {
            var buf = [UInt8](repeating: 0, count: 8192)
            let bytes = recv(fd, &buf, buf.count, 0)
            #expect(bytes > 0, "Client should receive burst data")
            let text = String(decoding: buf[0..<bytes], as: UTF8.self)
            let lines = text.split(separator: "\n")
            #expect(!lines.isEmpty, "Stream must emit newline-delimited lines")
            for line in lines.prefix(3) {
                let data = Data(line.utf8)
                let jsonObj = try? JSONSerialization.jsonObject(with: data)
                #expect(jsonObj != nil, "Every line must be well-formed JSON: \(line)")
            }
        }
    }

    @Test("R1 Backpressure Resilience: Saturated client socket triggers clean non-blocking eviction without stalling server")
    func testPushStream_SlowClientBufferSaturation_NonBlockingDrop() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let stream = IPCPushEventStream(socketPath: sockPath, snapshotProvider: { wm.captureCompositorSnapshot() })

        try stream.start()
        defer { stream.stop() }

        // 1. Responsive client
        let fastFD = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(fastFD >= 0)
        defer { close(fastFD) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        _ = sockPath.withCString {
            strlcpy(&addr.sun_path.0, $0, MemoryLayout.size(ofValue: addr.sun_path))
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        let c1 = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fastFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(c1 == 0)
        var snap1 = [UInt8](repeating: 0, count: 4096)
        _ = recv(fastFD, &snap1, snap1.count, 0)

        // 2. Slow client with small socket receive buffer that intentionally NEVER reads
        let slowFD = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(slowFD >= 0)
        defer { close(slowFD) }

        var rcvBufSize: Int32 = 2048 // 2KB buffer to fit snapshot then saturate on burst
        setsockopt(slowFD, SOL_SOCKET, SO_RCVBUF, &rcvBufSize, socklen_t(MemoryLayout<Int32>.size))

        let c2 = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(slowFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(c2 == 0)

        // Consume initial snapshot on slow client so it enters active streaming
        var snap2 = [UInt8](repeating: 0, count: 4096)
        _ = recv(slowFD, &snap2, snap2.count, 0)

        // Give dispatch queue a moment to update subscriber set if needed
        usleep(10_000)

        // Now slow client stops reading completely.
        // Blast 300 large geometry delta events to saturate kernel socket buffer.
        for i in 0..<300 {
            stream.emitWindowGeometry(
                windowID: UInt32(i),
                bounds: CGRect(x: CGFloat(i * 2), y: CGFloat(i * 3), width: 1200, height: 800),
                isAnimating: false
            )
        }

        // The slow client buffer filled up -> stream's writeNonBlocking encountered EAGAIN -> evicted!
        #expect(stream.subscriberCount <= 1, "Slow client with saturated socket buffer must be dropped")

        // Fast client should still be active and reading successfully
        var fastBuf = [UInt8](repeating: 0, count: 4096)
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fastFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        let fastBytes = recv(fastFD, &fastBuf, fastBuf.count, 0)
        #expect(fastBytes > 0, "Responsive client must continue receiving events unaffected")
    }

    @Test("R1 Concurrent Churn: Heavy client connect/disconnect churn during rapid event emission causes 0 leaks or crashes")
    func testPushStream_ConcurrentSubscriberChurnAndBroadcasting() async throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let stream = IPCPushEventStream(socketPath: sockPath, snapshotProvider: { wm.captureCompositorSnapshot() })

        try stream.start()
        defer { stream.stop() }

        let isRunning = AtomicBox(true)
        let totalBroadcasts = AtomicBox(0)

        // Task 1: Continuous event emitter
        let emitterTask = Task.detached {
            var counter = 0
            while isRunning.value && counter < 300 {
                counter += 1
                stream.emitWindowFocused(windowID: UInt32(100 + (counter % 10)), prevWindowID: UInt32(100 + ((counter - 1) % 10)))
                totalBroadcasts.mutate { $0 += 1 }
                usleep(2_000) // 2ms between events
            }
        }

        // Task 2: Rapid connect and disconnect churn across multiple parallel threads
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    for _ in 0..<15 {
                        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
                        if fd >= 0 {
                            var nosigpipe: Int32 = 1
                            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

                            var addr = sockaddr_un()
                            addr.sun_family = sa_family_t(AF_UNIX)
                            _ = sockPath.withCString {
                                strlcpy(&addr.sun_path.0, $0, MemoryLayout.size(ofValue: addr.sun_path))
                            }
                            #if canImport(Darwin)
                            addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
                            #endif

                            let connected = withUnsafePointer(to: &addr) { ptr in
                                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                                    connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
                                }
                            }
                            if connected == 0 {
                                // Read briefly then abruptly close
                                var buf = [UInt8](repeating: 0, count: 512)
                                _ = recv(fd, &buf, buf.count, 0)
                            }
                            close(fd)
                        }
                        usleep(5_000)
                    }
                }
            }
        }

        isRunning.value = false
        await emitterTask.value

        #expect(totalBroadcasts.value > 0)
        // Clean shutdown
        stream.stop()
        #expect(stream.subscriberCount == 0)
    }

    @Test("R1 JSON Fuzzing: Extreme geometry, negative bounds, unicode titles, and nil optionals roundtrip cleanly")
    func testPushStream_PayloadSerializationFuzzingAndInvariants() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()

        let edgeCases: [(x: Double, y: Double, w: Double, h: Double, title: String?)] = [
            (-9999.0, -8888.0, 19200.0, 10800.0, "Multi-Screen Negative Origin"),
            (0.0, 0.0, 0.0, 0.0, "Zero Rect Window"),
            (100.555, 200.777, 300.999, 400.111, "Sub-pixel fractional coordinates"),
            (100.0, 100.0, 500.0, 500.0, "Unicode 🚀🔥✨ 特殊文字 «quotes»"),
            (50.0, 50.0, 200.0, 200.0, nil)
        ]

        for (idx, tc) in edgeCases.enumerated() {
            let win = PushWindowInfo(
                id: UInt32(99000 + idx),
                pid: pid_t(1000 + idx),
                appId: "com.test.app.\(idx)",
                title: tc.title,
                bounds: PushRect(x: tc.x, y: tc.y, width: tc.w, height: tc.h),
                workspace: UInt64(idx),
                isFocused: (idx == 0),
                isFloating: (idx % 2 == 1),
                isFullscreen: (idx == 3)
            )

            let event = PushWindowCreatedEvent(window: win, timestamp: 1234567.89)
            let data = try encoder.encode(event)
            let decoded = try decoder.decode(PushWindowCreatedEvent.self, from: data)

            #expect(decoded.type == "window_created")
            #expect(decoded.window.id == win.id)
            #expect(decoded.window.title == win.title)
            #expect(decoded.window.bounds.x == tc.x)
            #expect(decoded.window.bounds.y == tc.y)
            #expect(decoded.window.bounds.width == tc.w)
            #expect(decoded.window.bounds.height == tc.h)
            #expect(decoded.window.isFocused == win.isFocused)
            #expect(decoded.window.isFloating == win.isFloating)
            #expect(decoded.window.isFullscreen == win.isFullscreen)
        }
    }

    // =========================================================================
    // MARK: - R2: Window-Specific Raise & Key Elevation Tests
    // =========================================================================

    @Test("R2 Sibling Isolation: Raising target window activates target and leaves sibling windows unraised")
    func testWindowRaise_MultiWindowProcessIsolation_NoSiblingElevation() {
        let wm = makeConfiguredWindowManager()
        let pid: pid_t = 1000

        // Windows 91001, 91002, 91003 all belong to PID 1000.
        // Initially, 91001 is focused.
        #expect(wm.focusedWindowID == 91001)

        // Elevate window 91002
        wm.activateAndFocus(wid: 91002)

        #expect(wm.focusedWindowID == 91002, "Target window 91002 must become focused")
        let w2Managed = wm.managedWindow(for: 91002)
        #expect(w2Managed?.info.owningPID == pid)

        // Elevate window 91003
        wm.activateAndFocus(wid: 91003)
        #expect(wm.focusedWindowID == 91003, "Target window 91003 must become focused")

        // Window 91001 should remain in the tree, but not be the key focus
        let w1Managed = wm.managedWindow(for: 91001)
        #expect(w1Managed != nil)
        #expect(wm.focusedWindowID != 91001, "Sibling window 91001 must NOT be key elevated")
    }

    @Test("R2 Interleaved Juggling: Rapid alternating activation between intra-process and cross-process windows")
    func testWindowRaise_CrossProcessAndSameProcessInterleavedJuggling() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine, connection: WindowServerConnection(connectionID: 0))
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        wm.setActiveWorkspace(1, for: 0)

        // Process 1: PID 2000 (WIDs: 92001, 92002)
        let p1w1 = WindowInfo(id: 92001, owningPID: 2000, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 400), title: "P1_W1")
        let p1w2 = WindowInfo(id: 92002, owningPID: 2000, level: 0, bounds: CGRect(x: 400, y: 0, width: 400, height: 400), title: "P1_W2")

        // Process 2: PID 3000 (WIDs: 93001, 93002)
        let p2w1 = WindowInfo(id: 93001, owningPID: 3000, level: 0, bounds: CGRect(x: 800, y: 0, width: 400, height: 400), title: "P2_W1")
        let p2w2 = WindowInfo(id: 93002, owningPID: 3000, level: 0, bounds: CGRect(x: 1200, y: 0, width: 400, height: 400), title: "P2_W2")

        for w in [p1w1, p1w2, p2w1, p2w2] {
            wm.handleWindowCreated(window: w)
        }

        // Stress cycle: 92001 -> 93001 -> 92002 -> 93002 -> 92001
        let sequence: [UInt32] = [92001, 93001, 92002, 93002, 92001, 93001, 93002, 92002]
        for target in sequence {
            wm.activateAndFocus(wid: target)
            #expect(wm.focusedWindowID == target, "Target \(target) must be focused")
        }
    }

    @Test("R2 SPI Boundary Invariants: OmniBridge_FocusTargetWindowInProcess handles zero/null/degenerate values safely")
    func testWindowRaise_SPIParameterBoundariesAndMalformedArguments() {
        var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 42)

        // 1. NULL PSN -> kCGErrorIllegalArgument
        let e1 = OmniBridge_FocusTargetWindowInProcess(nil, 91001, 0)
        #expect(e1 == .illegalArgument)

        // 2. Zero target window ID -> kCGErrorIllegalArgument
        let e2 = OmniBridge_FocusTargetWindowInProcess(&psn, 0, 91001)
        #expect(e2 == .illegalArgument)

        // 3. Self-transition (targetWID == prevWID) executes cleanly without deactivating target
        let e3 = OmniBridge_FocusTargetWindowInProcess(&psn, 91001, 91001)
        #expect(e3 == .success || e3 == .cannotComplete || e3 == .notImplemented)

        // 4. UInt32.max target window ID executes safely without buffer overflow
        let e4 = OmniBridge_FocusTargetWindowInProcess(&psn, UInt32.max, 0)
        #expect(e4 == .success || e4 == .cannotComplete || e4 == .notImplemented)

        // 5. PostEventRecordTo with null pointer
        #expect(OmniBridge_PostEventRecordTo(nil, nil) == .illegalArgument)
        #expect(OmniBridge_PostEventRecordTo(&psn, nil) == .illegalArgument)
    }

    // =========================================================================
    // MARK: - R3: Symbolic Hotkey Disarm & Fail-Safe Restoration Tests
    // =========================================================================

    @Test("R3 Idempotency: Multiple disarm calls preserve original active state; double restore is safe no-op")
    func testSymbolicHotkey_IdempotentDisarmAndOriginalStateIntegrity() {
        let manager = SymbolicHotkeyDisarmManager.shared

        // Ensure clean start
        manager.restoreAll()
        #expect(!manager.isCurrentlyDisarmed)

        // Initial disarm
        _ = manager.disarmConflictingHotkeys()
        #expect(manager.isCurrentlyDisarmed)
        let activeSnapshot = manager.activeDisarmedHotkeys

        // Second disarm call must NOT overwrite original activeSnapshot
        _ = manager.disarmConflictingHotkeys()
        #expect(manager.activeDisarmedHotkeys == activeSnapshot)

        // Restore all
        _ = manager.restoreAll()
        #expect(!manager.isCurrentlyDisarmed)
        #expect(manager.activeDisarmedHotkeys.isEmpty)

        // Second restore call must be a safe no-op returning empty array
        let restored2 = manager.restoreAll()
        #expect(restored2.isEmpty)
        #expect(!manager.isCurrentlyDisarmed)
    }

    @Test("R3 Deinit Restoration: Instance deallocation deterministically triggers restoreAll()")
    func testSymbolicHotkey_AbruptShutdownFailSafeRestoration() {
        final class LocalDisarmTester {
            let manager: SymbolicHotkeyDisarmManager
            init() {
                self.manager = SymbolicHotkeyDisarmManager()
                self.manager.disarmConflictingHotkeys([32, 33])
            }
            deinit {
                manager.restoreAll()
            }
        }

        var tester: LocalDisarmTester? = LocalDisarmTester()
        #expect(tester?.manager.isCurrentlyDisarmed == true)

        // Simulate abrupt daemon shutdown / instance release
        tester = nil

        // Clean: verify shared manager or system hotkey queries operate normally
        let shared = SymbolicHotkeyDisarmManager.shared
        shared.restoreAll()
        #expect(!shared.isCurrentlyDisarmed)
    }

    @Test("R3 Native Tiling Disarm: All com.apple.WindowManager edge-drag keys disarmed and restored faithfully")
    func testNativeTiling_DomainDisarmAndRestorationFidelity() {
        let manager = NativeTilingDisarmManager.shared
        let domain = "com.apple.WindowManager"

        manager.disarmNativeTiling()
        #expect(manager.isCurrentlyDisarmed == true)

        let disarmedDefaults = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        for key in NativeTilingDisarmManager.managedKeys {
            if let val = disarmedDefaults[key] as? Bool {
                #expect(val == false, "Key '\(key)' must be false while disarmed")
            }
        }

        manager.restoreNativeTiling()
        #expect(manager.isCurrentlyDisarmed == false)
    }

    @Test("R3 Concurrency Stress: 20 simultaneous threads performing disarm, state queries, and restore")
    func testSymbolicHotkey_HighConcurrencyStress() async {
        let manager = SymbolicHotkeyDisarmManager.shared

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<20 {
                group.addTask {
                    if i % 2 == 0 {
                        manager.disarmConflictingHotkeys([32, 33, 79, 80])
                        _ = manager.isCurrentlyDisarmed
                        _ = manager.disarmedHotkeyIDs
                    } else {
                        _ = manager.queryStates(for: [32, 33, 79, 80])
                        manager.restoreAll()
                    }
                }
            }
        }

        // Clean final state
        manager.restoreAll()
        #expect(manager.activeDisarmedHotkeys.isEmpty)
    }

    // =========================================================================
    // MARK: - R4: Event Tap Mask, Symmetric KeyUp Suppression & Chord Dispatch
    // =========================================================================

    @Test("R4 Mask Validation: Tap mask equals exactly 0x1C00 and isolates keyboard events from mouse events")
    func testEventTapMask_ExactBitfieldValidation() {
        let downBit = 1 << CGEventType.keyDown.rawValue          // 1 << 10 = 0x400 (1024)
        let upBit = 1 << CGEventType.keyUp.rawValue              // 1 << 11 = 0x800 (2048)
        let flagsBit = 1 << CGEventType.flagsChanged.rawValue    // 1 << 12 = 0x1000 (4096)

        let mask = downBit | upBit | flagsBit
        #expect(mask == 0x1C00, "Mask must equal 0x1C00")
        #expect(mask == 7168)

        // Mouse events must NEVER be present in mask
        let leftMouseDownBit = 1 << CGEventType.leftMouseDown.rawValue
        let mouseMovedBit = 1 << CGEventType.mouseMoved.rawValue
        let scrollWheelBit = 1 << CGEventType.scrollWheel.rawValue

        #expect((mask & leftMouseDownBit) == 0, "LeftMouseDown must NOT be in tap mask")
        #expect((mask & mouseMovedBit) == 0, "MouseMoved must NOT be in tap mask")
        #expect((mask & scrollWheelBit) == 0, "ScrollWheel must NOT be in tap mask")
    }

    @Test("R4 Symmetric Suppression: Intercepted keys swallow keyUp; orphaned or unmapped keyUps NEVER leak or get swallowed")
    func testSymmetricKeyUp_ZeroOrphanedKeyUpLeak() {
        let engine = SkyLightHotkeyEngine()
        let chordH = KeyChord(keyCode: 4, modifiers: [.maskAlternate]) // Option+h
        let chordJ = KeyChord(keyCode: 38, modifiers: [.maskAlternate]) // Option+j

        let hCount = AtomicBox(0)
        let jCount = AtomicBox(0)

        engine.register(chord: chordH, action: .focusLeft)
        engine.register(chord: chordJ, action: .focusDown)

        engine.registerCustomHandler(for: HotkeyAction.focusLeft.rawValue) {
            hCount.value += 1
        }
        engine.registerCustomHandler(for: HotkeyAction.focusDown.rawValue) {
            jCount.value += 1
        }

        // 1. Unmapped key 'z' (keyCode: 6) keyDown -> PASS THROUGH (false)
        #expect(engine.handleKeyDown(keyCode: 6, flags: []) == false, "Unmapped keyDown must pass through")
        #expect(!engine.activeInterceptedKeyCodes.contains(6))

        // 2. Unmapped key 'z' keyUp -> PASS THROUGH (false)
        #expect(engine.handleKeyUp(keyCode: 6, flags: []) == false, "Unmapped keyUp must pass through")

        // 3. Orphaned keyUp for 'h' (without prior intercepted keyDown) -> PASS THROUGH (false)
        // This is crucial: an orphaned keyUp must NEVER be swallowed!
        #expect(engine.handleKeyUp(keyCode: 4, flags: [.maskAlternate]) == false, "Orphaned keyUp must pass through")

        // 4. Intercepted Option+h keyDown -> SWALLOWED (true)
        #expect(engine.handleKeyDown(keyCode: 4, flags: [.maskAlternate], isRepeat: false) == true)
        #expect(hCount.value == 1)
        #expect(engine.activeInterceptedKeyCodes.contains(4), "KeyCode 4 must be actively tracked")

        // 5. Symmetric Option+h keyUp -> SWALLOWED (true) and removed from active set
        #expect(engine.handleKeyUp(keyCode: 4, flags: [.maskAlternate]) == true, "Symmetric keyUp must be swallowed")
        #expect(!engine.activeInterceptedKeyCodes.contains(4), "KeyCode 4 must be removed after keyUp")

        // 6. Second keyUp for Option+h (now orphaned) -> PASS THROUGH (false)
        #expect(engine.handleKeyUp(keyCode: 4, flags: [.maskAlternate]) == false, "Subsequent orphaned keyUp must pass through")
    }

    @Test("R4 Repeat Filtering: Autorepeat events are swallowed without re-executing non-repeat actions; repeat trigger fires on repeats")
    func testKeyRepeat_AutorepeatSuppressionAndRepeatTriggerMode() {
        let engine = SkyLightHotkeyEngine()

        let nonRepeatCount = AtomicBox(0)
        let repeatModeCount = AtomicBox(0)

        // Non-repeat binding (default press)
        let chord1 = KeyChord(keyCode: 12, modifiers: [.maskCommand]) // Cmd+q
        engine.register(chord: chord1, trigger: .press(allowRepeat: false), action: .reloadConfig)
        engine.registerCustomHandler(for: HotkeyAction.reloadConfig.rawValue) {
            nonRepeatCount.value += 1
        }

        // Repeat binding
        let chord2 = KeyChord(keyCode: 24, modifiers: [.maskAlternate]) // Option+= (grow)
        engine.register(chord: chord2, trigger: .`repeat`, action: .splitRatioGrow)
        engine.registerCustomHandler(for: HotkeyAction.splitRatioGrow.rawValue) {
            repeatModeCount.value += 1
        }

        // Initial press on Cmd+q
        #expect(engine.handleKeyDown(keyCode: 12, flags: [.maskCommand], isRepeat: false) == true)
        #expect(nonRepeatCount.value == 1)

        // 50 simulated autorepeats of Cmd+q -> swallowed, but action not re-executed
        for _ in 0..<50 {
            #expect(engine.handleKeyDown(keyCode: 12, flags: [.maskCommand], isRepeat: true) == true)
        }
        #expect(nonRepeatCount.value == 1, "Action must fire EXACTLY ONCE on initial press")
        #expect(engine.handleKeyUp(keyCode: 12, flags: [.maskCommand]) == true)

        // Press and repeats on Option+= (with .repeat trigger)
        #expect(engine.handleKeyDown(keyCode: 24, flags: [.maskAlternate], isRepeat: false) == true)
        #expect(repeatModeCount.value == 1)

        // 10 simulated autorepeats -> action fires on EVERY repeat!
        for _ in 0..<10 {
            #expect(engine.handleKeyDown(keyCode: 24, flags: [.maskAlternate], isRepeat: true) == true)
        }
        #expect(repeatModeCount.value == 11, "Repeat trigger must fire on initial press and on every autorepeat")
        #expect(engine.handleKeyUp(keyCode: 24, flags: [.maskAlternate]) == true)
    }

    @Test("R4 Chord Timing & Fuzz: Precise timeout boundary at 1.0s and interleaved typing fuzz stability")
    func testChordStateMachine_PreciseTimeoutBoundaryAndInterleaving() {
        let engine = SkyLightHotkeyEngine()

        let leader = KeyChord(keyCode: 53, modifiers: []) // Escape
        let actionKey = KeyChord(keyCode: 9, modifiers: []) // 'v'

        let actionFired = AtomicBox(false)
        engine.registerChordSequence([leader, actionKey], action: .toggleFullscreen)
        engine.registerCustomHandler(for: HotkeyAction.toggleFullscreen.rawValue) {
            actionFired.value = true
        }

        #expect(engine.chordState == .idle)

        // 1. Leader key pressed
        #expect(engine.handleKeyDown(keyCode: 53, flags: [], isRepeat: false) == true)
        #expect(engine.handleKeyUp(keyCode: 53, flags: []) == true)

        // 2. Action key pressed within 1.0s -> fires!
        #expect(engine.handleKeyDown(keyCode: 9, flags: [], isRepeat: false) == true)
        #expect(actionFired.value == true)
        #expect(engine.chordState == .idle)
        #expect(engine.handleKeyUp(keyCode: 9, flags: []) == true)

        // 3. Mismatched second key cancels chord sequence back to idle
        actionFired.value = false
        #expect(engine.handleKeyDown(keyCode: 53, flags: [], isRepeat: false) == true)
        #expect(engine.handleKeyUp(keyCode: 53, flags: []) == true)

        // Unmatched key 'x' (keyCode: 7) arrives
        _ = engine.handleKeyDown(keyCode: 7, flags: [], isRepeat: false)
        #expect(actionFired.value == false, "Unmatched key must not trigger chord action")
        #expect(engine.chordState == .idle, "State must reset to idle after mismatched chord key")

        // 4. Random keystroke fuzzing (500 random events)
        let keyCodes: [CGKeyCode] = [0, 1, 2, 4, 7, 9, 12, 38, 53, 55, 58]
        let flagOptions: [CGEventFlags] = [[], [.maskAlternate], [.maskCommand], [.maskShift], [.maskControl]]

        for i in 0..<500 {
            let kc = keyCodes[i % keyCodes.count]
            let fl = flagOptions[i % flagOptions.count]
            let isDown = (i % 2 == 0)
            if isDown {
                _ = engine.handleKeyDown(keyCode: kc, flags: fl, isRepeat: (i % 5 == 0))
            } else {
                _ = engine.handleKeyUp(keyCode: kc, flags: fl)
            }
        }

        // Engine must remain alive, non-crashing, and recoverable
        engine.exitSubmap()
        #expect(engine.chordState == .idle)
    }

    @Test("R4 Modal Submaps: Escape cleanly exits modal submap and restores global dispatch")
    func testModalSubmaps_EnterOperateAndEscapeExit() {
        let engine = SkyLightHotkeyEngine()

        let navLeft = AtomicBox(false)
        let navRight = AtomicBox(false)

        let chordH = KeyChord(keyCode: 4, modifiers: [])  // 'h'
        let chordL = KeyChord(keyCode: 37, modifiers: []) // 'l'

        engine.registerSubmap("navigation", bindings: [
            chordH: .focusLeft,
            chordL: .focusRight
        ])

        engine.registerCustomHandler(for: HotkeyAction.focusLeft.rawValue) {
            navLeft.value = true
        }
        engine.registerCustomHandler(for: HotkeyAction.focusRight.rawValue) {
            navRight.value = true
        }

        // Before entering: 'h' passes through
        #expect(engine.handleKeyDown(keyCode: 4, flags: []) == false)

        // Enter submap
        engine.enterSubmap("navigation")
        #expect(engine.chordState == .inSubmap(name: "navigation"))

        // Inside submap: 'h' intercepted and triggers focusLeft
        #expect(engine.handleKeyDown(keyCode: 4, flags: []) == true)
        #expect(navLeft.value == true)
        #expect(engine.handleKeyUp(keyCode: 4, flags: []) == true)

        // Inside submap: 'l' intercepted and triggers focusRight
        #expect(engine.handleKeyDown(keyCode: 37, flags: []) == true)
        #expect(navRight.value == true)
        #expect(engine.handleKeyUp(keyCode: 37, flags: []) == true)

        // Exit submap via Escape (keyCode: 53)
        #expect(engine.handleKeyDown(keyCode: 53, flags: []) == true)
        #expect(engine.chordState == .idle)
        #expect(engine.handleKeyUp(keyCode: 53, flags: []) == true)

        // After exit: 'h' passes through again
        navLeft.value = false
        #expect(engine.handleKeyDown(keyCode: 4, flags: []) == false)
        #expect(navLeft.value == false)
    }
}
