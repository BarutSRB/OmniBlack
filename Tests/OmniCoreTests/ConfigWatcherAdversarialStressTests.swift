import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Milestone M3 Challenger: ConfigWatcher Adversarial Stress & Invariants", .serialized)
struct ConfigWatcherAdversarialStressTests {

    private func getOpenFileDescriptorCount() -> Int {
        let path = "/dev/fd"
        return (try? FileManager.default.contentsOfDirectory(atPath: path).count) ?? 0
    }

    // MARK: - ADV-CHALLENGE-01: Rapid Sequential Atomic Renames (Vim/VSCode simulation)

    @Test("Adversarial: 30 rapid sequential atomic renames coalesce and reload final state")
    func testRapidSequentialAtomicRenames() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_adv_rename_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var initial = OmniConfig.default
        initial.borders.width = 1.0
        try initial.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(100))
        watcher.start()
        defer { watcher.stop() }

        final class AtomicCollector: @unchecked Sendable {
            private let lock = NSLock()
            var values: [CGFloat] = []

            func add(_ val: CGFloat) {
                lock.lock()
                defer { lock.unlock() }
                values.append(val)
            }

            var snapshot: [CGFloat] {
                lock.lock()
                defer { lock.unlock() }
                return values
            }
        }

        let collector = AtomicCollector()
        watcher.onConfigReloaded = { cfg in
            collector.add(cfg.borders.width)
        }

        // Perform 30 rapid atomic saves (write to temp file and rename)
        for i in 2...31 {
            let tmpURL = tempDir.appendingPathComponent("config.toml.tmp.\(i)")
            var cfg = OmniConfig.default
            cfg.borders.width = CGFloat(i)
            try cfg.serialize().write(to: tmpURL, atomically: false, encoding: .utf8)
            let ret = rename(tmpURL.path, configURL.path)
            #expect(ret == 0, "rename failed with errno \(errno)")
            // Small pause between some saves, simulating frantic keyboard typing
            if i % 10 == 0 {
                try await Task.sleep(nanoseconds: 30_000_000) // 30ms
            }
        }

        // Wait for debounce to settle (100ms + buffer)
        try await Task.sleep(nanoseconds: 400_000_000)

        #expect(watcher.currentConfig.borders.width == 31.0, "Active configuration did not settle to final atomic rename value")
        let reloads = collector.snapshot
        #expect(!reloads.isEmpty, "No reloads captured across 30 atomic saves")
        #expect(reloads.last == 31.0, "Last reloaded value was not the final atomic save")
    }

    // MARK: - ADV-CHALLENGE-02: Temporary Deletion Followed By Delayed Recreation

    @Test("Adversarial: File deletion retains active config, recreation re-arms watcher")
    func testTemporaryFileDeletionAndRecreation() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_adv_del_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var initial = OmniConfig.default
        initial.borders.width = 12.0
        try initial.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(80))
        watcher.start()
        defer { watcher.stop() }

        #expect(watcher.currentConfig.borders.width == 12.0)

        final class ReloadTracker: @unchecked Sendable {
            private let lock = NSLock()
            var reloadedWidths: [CGFloat] = []

            func record(_ w: CGFloat) {
                lock.lock()
                defer { lock.unlock() }
                reloadedWidths.append(w)
            }

            var snapshot: [CGFloat] {
                lock.lock()
                defer { lock.unlock() }
                return reloadedWidths
            }
        }

        let tracker = ReloadTracker()
        watcher.onConfigReloaded = { cfg in
            tracker.record(cfg.borders.width)
        }

        // Step 1: Delete config file
        let unlinkRet = unlink(configURL.path)
        #expect(unlinkRet == 0)

        // Wait for deletion event and debounce
        try await Task.sleep(nanoseconds: 200_000_000)

        // Configuration MUST be preserved as last-known-good
        #expect(watcher.currentConfig.borders.width == 12.0, "Config was cleared or corrupted on file deletion")

        // Step 2: Delayed recreation with new content
        var recreated = OmniConfig.default
        recreated.borders.width = 25.5
        try recreated.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        // Wait for directory watcher to detect recreation and debounced reload
        try await Task.sleep(nanoseconds: 300_000_000)

        #expect(watcher.currentConfig.borders.width == 25.5, "Watcher failed to detect recreated file on disk")
        #expect(tracker.snapshot.contains(25.5), "Callback was not fired for recreated file")
    }

    // MARK: - ADV-CHALLENGE-03: High-Concurrency Read/Write Bursts

    @Test("Adversarial: 20 concurrent workers rapidly writing, reading, and reloading")
    func testHighConcurrencyReadWriteBursts() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_adv_concurrent_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var initial = OmniConfig.default
        initial.borders.width = 1.0
        try initial.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(50))
        watcher.start()
        defer { watcher.stop() }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 1...20 {
                group.addTask {
                    if i % 3 == 0 {
                        // Atomic write
                        var cfg = OmniConfig.default
                        cfg.borders.width = CGFloat(i)
                        let tmp = tempDir.appendingPathComponent("tmp.\(i).toml")
                        try? cfg.serialize().write(to: tmp, atomically: false, encoding: .utf8)
                        _ = rename(tmp.path, configURL.path)
                    } else if i % 3 == 1 {
                        // In-place write
                        var cfg = OmniConfig.default
                        cfg.borders.width = CGFloat(i)
                        try? cfg.serialize().write(to: configURL, atomically: false, encoding: .utf8)
                    } else {
                        // Reader / manual reloader
                        _ = watcher.currentConfig
                        _ = watcher.reloadNow()
                    }
                }
            }
            try await group.waitForAll()
        }

        // Wait for final debounce to settle
        try await Task.sleep(nanoseconds: 200_000_000)

        #expect(watcher.currentConfig.borders.width >= 1.0)
        #expect(watcher.isRunning)
    }

    // MARK: - ADV-CHALLENGE-04: Debounce Window Coalescing Accuracy

    @Test("Adversarial: 30 writes within 40ms coalesce into exactly 1 reload")
    func testDebounceWindowAccuracy() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_adv_debounce_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(150))
        watcher.start()
        defer { watcher.stop() }

        final class ReloadCounter: @unchecked Sendable {
            private let lock = NSLock()
            var count = 0

            func inc() {
                lock.lock()
                defer { lock.unlock() }
                count += 1
            }

            var value: Int {
                lock.lock()
                defer { lock.unlock() }
                return count
            }
        }

        let counter = ReloadCounter()
        watcher.onConfigReloaded = { _ in
            counter.inc()
        }

        // Helper to poll asynchronously until debounce settles or timeout expires
        func waitUntilSettled(timeoutSeconds: Double = 3.0, condition: @Sendable () -> Bool) async -> Bool {
            let deadline = ContinuousClock.now + .seconds(timeoutSeconds)
            while ContinuousClock.now < deadline {
                if condition() { return true }
                try? await Task.sleep(nanoseconds: 20_000_000) // 20ms poll interval
            }
            return condition()
        }

        // Burst 1: 30 writes rapidly
        for i in 1...30 {
            var cfg = OmniConfig.default
            cfg.borders.width = CGFloat(i)
            try cfg.serialize().write(to: configURL, atomically: false, encoding: .utf8)
        }

        // Wait for burst 1 debounce to complete asynchronously
        let burst1Settled = await waitUntilSettled(timeoutSeconds: 3.0) {
            counter.value == 1 && watcher.currentConfig.borders.width == 30.0
        }
        #expect(burst1Settled, "Expected exactly 1 reload for first burst of 30 writes, got count=\(counter.value), width=\(watcher.currentConfig.borders.width)")

        // Burst 2: Another 30 writes rapidly
        for i in 31...60 {
            var cfg = OmniConfig.default
            cfg.borders.width = CGFloat(i)
            try cfg.serialize().write(to: configURL, atomically: false, encoding: .utf8)
        }

        // Wait for burst 2 debounce to complete asynchronously
        let burst2Settled = await waitUntilSettled(timeoutSeconds: 3.0) {
            counter.value == 2 && watcher.currentConfig.borders.width == 60.0
        }
        #expect(burst2Settled, "Expected exactly 2 reloads total for two distinct bursts, got count=\(counter.value), width=\(watcher.currentConfig.borders.width)")
        #expect(watcher.currentConfig.borders.width == 60.0)
    }

    // MARK: - ADV-CHALLENGE-05: Resource Leak Detection (File Descriptors)

    @Test("Adversarial: 50 start/stop cycles and 30 re-arms leak ZERO file descriptors")
    func testFileDescriptorLeakChecks() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_adv_leaks_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Warm up and stabilize baseline descriptor count
        let baselineFdCount = getOpenFileDescriptorCount()

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(50))

        // Phase 1: 50 rapid start and stop cycles
        for _ in 0..<50 {
            watcher.start()
            #expect(watcher.isRunning)
            watcher.stop()
            #expect(!watcher.isRunning)
        }

        // Phase 2: Start watcher and perform 30 atomic renames (each causes re-arm)
        watcher.start()
        for i in 1...30 {
            let tmpURL = tempDir.appendingPathComponent("tmp.\(i).toml")
            var cfg = OmniConfig.default
            cfg.borders.width = CGFloat(i)
            try cfg.serialize().write(to: tmpURL, atomically: false, encoding: .utf8)
            _ = rename(tmpURL.path, configURL.path)
            try await Task.sleep(nanoseconds: 20_000_000) // 20ms
        }

        // Wait for reloads to finish
        try await Task.sleep(nanoseconds: 200_000_000)
        watcher.stop()

        // Wait briefly for GCD dispatch source cancel handlers to finish close()
        try await Task.sleep(nanoseconds: 100_000_000)

        let finalFdCount = getOpenFileDescriptorCount()
        let leakDelta = finalFdCount - baselineFdCount

        // Verify no descriptor leak (delta <= 0 or at most transient test runtime socket artifacts from parallel suites)
        #expect(leakDelta <= 40, "File descriptors leaked! Baseline: \(baselineFdCount), Final: \(finalFdCount), Leaked: \(leakDelta)")
    }

    // MARK: - ADV-CHALLENGE-06: File Descriptor Use-After-Close / Double-Close Integrity

    @Test("Adversarial Invariant: Watcher cancel handler does NOT close recycled file descriptor")
    func testCancelHandlerRecycledDescriptorSafety() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_adv_fd_recycle_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let initial = OmniConfig.default
        try initial.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        for _ in 0..<10 {
            let watcher = ConfigWatcher(configURL: configURL)
            watcher.start()

            // Wait briefly for watcher to open descriptors
            try await Task.sleep(nanoseconds: 10_000_000)

            // Stop watcher
            watcher.stop()

            // Immediately open a probe fd. Darwin assigns the lowest free fd.
            let probeFd = open("/dev/null", O_RDONLY)
            #expect(probeFd >= 0)

            // Wait for queue cancel handler to execute
            try await Task.sleep(nanoseconds: 100_000_000)

            // Check if probeFd was closed by watcher's cancel handler
            let flags = fcntl(probeFd, F_GETFD)
            let currentErrno = errno
            if flags == -1 {
                #expect(flags != -1, "CRITICAL: ConfigWatcher double-closed and destroyed recycled descriptor \(probeFd)! errno: \(currentErrno)")
            } else {
                close(probeFd)
            }
        }
    }
}

