import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Milestone M3: ConfigWatcher Hot-Reload & Debouncing", .serialized)
struct ConfigWatcherTests {

    // MARK: - WATCH-01: Auto File Creation

    @Test("ConfigWatcher: Auto-creates directory and default config file if missing")
    func testConfigWatcherAutoFileCreation() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_watch01_\(UUID().uuidString)")
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(!FileManager.default.fileExists(atPath: configURL.path))
        let watcher = ConfigWatcher(configURL: configURL)
        defer { watcher.stop() }

        #expect(FileManager.default.fileExists(atPath: configURL.path))
        let loaded = try OmniConfig.loadThrowing(from: configURL)
        #expect(loaded == OmniConfig.default)
        #expect(watcher.currentConfig == OmniConfig.default)
    }

    // MARK: - WATCH-02: Lifecycle Management

    @Test("ConfigWatcher: Start and stop lifecycle transitions and idempotent calls")
    func testConfigWatcherStartStopLifecycle() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_watch02_\(UUID().uuidString)")
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let watcher = ConfigWatcher(configURL: configURL)
        #expect(!watcher.isRunning)

        watcher.start()
        #expect(watcher.isRunning)

        // Multiple starts should be idempotent
        watcher.start()
        #expect(watcher.isRunning)

        watcher.stop()
        #expect(!watcher.isRunning)

        // Multiple stops should be idempotent
        watcher.stop()
        #expect(!watcher.isRunning)

        // Restarting works cleanly
        watcher.start()
        #expect(watcher.isRunning)
        watcher.stop()
    }

    // MARK: - WATCH-03: Manual Synchronous Reload

    @Test("ConfigWatcher: Synchronous reloadNow updates currentConfig and fires callback")
    func testConfigWatcherManualReloadNow() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_watch03_\(UUID().uuidString)")
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let watcher = ConfigWatcher(configURL: configURL)
        watcher.start()
        defer { watcher.stop() }

        final class CallbackTracker: @unchecked Sendable {
            private let lock = NSLock()
            var invoked = false
            var receivedWidth: CGFloat = 0

            func record(cfg: OmniConfig) {
                lock.lock()
                defer { lock.unlock() }
                invoked = true
                receivedWidth = cfg.borders.width
            }

            var snapshot: (Bool, CGFloat) {
                lock.lock()
                defer { lock.unlock() }
                return (invoked, receivedWidth)
            }
        }

        let tracker = CallbackTracker()
        watcher.onConfigReloaded = { cfg in
            tracker.record(cfg: cfg)
        }

        // Write custom config directly to disk
        var custom = OmniConfig.default
        custom.borders.width = 7.75
        try custom.serialize().write(to: configURL, atomically: true, encoding: .utf8)

        let reloaded = watcher.reloadNow()
        #expect(reloaded.borders.width == 7.75)
        #expect(watcher.currentConfig.borders.width == 7.75)

        let (invoked, width) = tracker.snapshot
        #expect(invoked)
        #expect(width == 7.75)
    }

    // MARK: - WATCH-04: Single File Modification

    @Test("ConfigWatcher: In-place write triggers background debounced reload")
    func testConfigWatcherSingleFileModification() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_watch04_\(UUID().uuidString)")
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(80))
        watcher.start()
        defer { watcher.stop() }

        final class Box: @unchecked Sendable {
            private let lock = NSLock()
            var reloadedWidth: CGFloat?

            func set(_ w: CGFloat) {
                lock.lock()
                reloadedWidth = w
                lock.unlock()
            }

            var value: CGFloat? {
                lock.lock()
                defer { lock.unlock() }
                return reloadedWidth
            }
        }

        let box = Box()
        watcher.onConfigReloaded = { cfg in
            box.set(cfg.borders.width)
        }

        var custom = OmniConfig.default
        custom.borders.width = 8.5
        try custom.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        // Wait for 80ms debounce + margin
        try await Task.sleep(nanoseconds: 200_000_000)

        #expect(box.value == 8.5)
        #expect(watcher.currentConfig.borders.width == 8.5)
    }

    // MARK: - WATCH-05: Rapid Burst Debouncing (20 writes -> 1 reload)

    @Test("ConfigWatcher: Rapid burst of 20 modifications triggers callback exactly once after debounce")
    func testConfigWatcherRapidModificationDebounce() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_watch05_\(UUID().uuidString)")
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(150))
        watcher.start()
        defer { watcher.stop() }

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            var count = 0
            var finalWidth: CGFloat = 0

            func increment(width: CGFloat) {
                lock.lock()
                defer { lock.unlock() }
                count += 1
                finalWidth = width
            }

            var snapshot: (Int, CGFloat) {
                lock.lock()
                defer { lock.unlock() }
                return (count, finalWidth)
            }
        }

        let counter = Counter()
        watcher.onConfigReloaded = { cfg in
            counter.increment(width: cfg.borders.width)
        }

        // Fire 20 rapid in-place writes synchronously in a tight loop (<5ms)
        for i in 1...20 {
            var cfg = OmniConfig.default
            cfg.borders.width = CGFloat(i)
            try cfg.serialize().write(to: configURL, atomically: false, encoding: .utf8)
        }

        // Wait for debounce window (150ms) + buffer to settle under parallel test load
        try await Task.sleep(nanoseconds: 400_000_000)

        let (totalCount, width) = counter.snapshot
        #expect(totalCount == 1, "Expected exactly 1 debounced callback for 20 rapid writes, got \(totalCount)")
        #expect(width == 20.0)
        #expect(watcher.currentConfig.borders.width == 20.0)
    }

    // MARK: - WATCH-06: Debounce Timing Window

    @Test("ConfigWatcher: Debounce delay respects configured window")
    func testConfigWatcherDebounceTimingWindow() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_watch06_\(UUID().uuidString)")
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let debounceMs = 100
        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(debounceMs))
        watcher.start()
        defer { watcher.stop() }

        final class TimeTracker: @unchecked Sendable {
            private let lock = NSLock()
            var writeInstant: ContinuousClock.Instant?
            var callbackInstant: ContinuousClock.Instant?

            func recordWrite(_ inst: ContinuousClock.Instant) {
                lock.lock(); writeInstant = inst; lock.unlock()
            }

            func recordCallback(_ inst: ContinuousClock.Instant) {
                lock.lock(); callbackInstant = inst; lock.unlock()
            }

            var elapsedMs: Double? {
                lock.lock()
                defer { lock.unlock() }
                guard let w = writeInstant, let c = callbackInstant else { return nil }
                let dur = c - w
                return Double(dur.components.attoseconds) / 1_000_000_000_000_000.0 + Double(dur.components.seconds) * 1000.0
            }
        }

        let tracker = TimeTracker()
        watcher.onConfigReloaded = { _ in
            tracker.recordCallback(ContinuousClock.now)
        }

        var cfg = OmniConfig.default
        cfg.borders.width = 11.0
        tracker.recordWrite(ContinuousClock.now)
        try cfg.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        // Poll for callback up to 600ms
        for _ in 0..<12 {
            if tracker.elapsedMs != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000) // 50ms
        }

        guard let elapsed = tracker.elapsedMs else {
            Issue.record("Callback was never called within test timeout")
            return
        }

        // Expected to fire around 100ms (allow lower bound 70ms, upper bound 800ms for parallel CPU scheduling)
        #expect(elapsed >= 70.0, "Callback fired too early (\(elapsed)ms < 70ms)")
        #expect(elapsed <= 800.0, "Callback fired too late (\(elapsed)ms > 800ms)")
    }

    // MARK: - WATCH-07: Atomic Replacement via Rename (Vim / VSCode save pattern)

    @Test("ConfigWatcher: Detects atomic replacement via rename and reloads new configuration")
    func testConfigWatcherAtomicReplacementViaRename() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_watch07_\(UUID().uuidString)")
        let configURL = tempDir.appendingPathComponent("config.toml")
        let tmpURL = tempDir.appendingPathComponent("config.toml.tmp")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(80))
        watcher.start()
        defer { watcher.stop() }

        final class AtomicBox: @unchecked Sendable {
            private let lock = NSLock()
            var width: CGFloat?

            func record(_ w: CGFloat) {
                lock.lock(); width = w; lock.unlock()
            }

            var value: CGFloat? {
                lock.lock(); defer { lock.unlock() }; return width
            }
        }

        let box = AtomicBox()
        watcher.onConfigReloaded = { cfg in
            box.record(cfg.borders.width)
        }

        // Simulate atomic editor save: write to tmp file then rename over target
        var cfg = OmniConfig.default
        cfg.borders.width = 13.5
        try cfg.serialize().write(to: tmpURL, atomically: false, encoding: .utf8)
        let renameRet = rename(tmpURL.path, configURL.path)
        #expect(renameRet == 0)

        try await Task.sleep(nanoseconds: 250_000_000)

        #expect(box.value == 13.5)
        #expect(watcher.currentConfig.borders.width == 13.5)
    }

    // MARK: - WATCH-08: Multi-Stage Atomic Save & Inode Re-Arm

    @Test("ConfigWatcher: Re-arms file descriptor on new inode after atomic rename for subsequent writes")
    func testConfigWatcherMultiStageAtomicSaveRearm() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_watch08_\(UUID().uuidString)")
        let configURL = tempDir.appendingPathComponent("config.toml")
        let tmpURL = tempDir.appendingPathComponent("config.toml.tmp")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(80))
        watcher.start()
        defer { watcher.stop() }

        final class MultiBox: @unchecked Sendable {
            private let lock = NSLock()
            var widths: [CGFloat] = []

            func add(_ w: CGFloat) {
                lock.lock(); widths.append(w); lock.unlock()
            }

            var snapshot: [CGFloat] {
                lock.lock(); defer { lock.unlock() }; return widths
            }
        }

        let box = MultiBox()
        watcher.onConfigReloaded = { cfg in
            box.add(cfg.borders.width)
        }

        // Stage 1: Atomic Rename Save
        var cfg1 = OmniConfig.default
        cfg1.borders.width = 6.5
        try cfg1.serialize().write(to: tmpURL, atomically: false, encoding: .utf8)
        _ = rename(tmpURL.path, configURL.path)

        var stage1Captured = false
        for _ in 0..<10 {
            if box.snapshot.contains(6.5) { stage1Captured = true; break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        #expect(stage1Captured, "Stage 1 atomic rename reload was not captured")

        // Stage 2: In-place standard write on the new inode
        var cfg2 = OmniConfig.default
        cfg2.borders.width = 9.25
        try cfg2.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        var stage2Captured = false
        for _ in 0..<10 {
            if box.snapshot.contains(9.25) { stage2Captured = true; break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        #expect(stage2Captured, "Watcher failed to detect subsequent write on new inode after atomic replace!")
        #expect(watcher.currentConfig.borders.width == 9.25)
    }
}
