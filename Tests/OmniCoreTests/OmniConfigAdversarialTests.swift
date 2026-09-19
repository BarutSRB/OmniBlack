import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
import OmniUI

@Suite("OmniCore Milestone M3 Challenger: TOML Syntax Errors & Adversarial Resilience", .serialized)
struct OmniConfigAdversarialTests {

    // MARK: - ADV-01: Syntax Error - Unclosed String Quote

    @Test("Adversarial: Unclosed string quote throws TOMLError with exact line and column")
    func testSyntaxErrorUnclosedStringQuote() {
        let malformed = """
        color = "#33D17A
        [dwindle]
        """

        #expect(throws: TOMLError.self) {
            _ = try OmniConfig.parseThrowing(toml: malformed)
        }

        do {
            _ = try OmniConfig.parseThrowing(toml: malformed)
            Issue.record("Expected unclosed string literal to throw TOMLError")
        } catch let err as TOMLError {
            #expect(err.line == 1, "Expected error on line 1, got \(String(describing: err.line))")
            #expect(err.column != nil, "Expected non-nil column coordinate")
            if case .unterminatedString(let pos) = err {
                #expect(pos.line == 1)
            }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    // MARK: - ADV-02: Syntax Error - Malformed Table Headers

    @Test("Adversarial: Malformed table headers (unclosed brackets, empty headers, mismatched brackets)")
    func testSyntaxErrorMalformedTableHeaders() {
        // Unclosed single bracket
        let unclosed = """
        [borders
        width = 2.0
        """
        #expect(throws: TOMLError.self) {
            _ = try OmniConfig.parseThrowing(toml: unclosed)
        }
        do {
            _ = try OmniConfig.parseThrowing(toml: unclosed)
        } catch let err as TOMLError {
            #expect(err.line == 1)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        // Mismatched brackets [[header]
        let mismatched = """
        [[hotkeys]
        binding = "Option+h"
        """
        #expect(throws: TOMLError.self) {
            _ = try OmniConfig.parseThrowing(toml: mismatched)
        }
        do {
            _ = try OmniConfig.parseThrowing(toml: mismatched)
        } catch let err as TOMLError {
            #expect(err.line == 1)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        // Empty header []
        let emptyHeader = """
        []
        key = "val"
        """
        #expect(throws: TOMLError.self) {
            _ = try OmniConfig.parseThrowing(toml: emptyHeader)
        }
        do {
            _ = try OmniConfig.parseThrowing(toml: emptyHeader)
        } catch let err as TOMLError {
            #expect(err.line == 1)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    // MARK: - ADV-03: Syntax Error - Missing Equals Sign

    @Test("Adversarial: Missing equals sign in key-value pair reports line number")
    func testSyntaxErrorMissingEqualsSign() {
        let missingEq = """
        [borders]
        width 2.5
        """

        #expect(throws: TOMLError.self) {
            _ = try OmniConfig.parseThrowing(toml: missingEq)
        }

        do {
            _ = try OmniConfig.parseThrowing(toml: missingEq)
        } catch let err as TOMLError {
            #expect(err.line == 2, "Expected error on line 2, got \(String(describing: err.line))")
            if case .unexpectedToken(let tok, let exp, _) = err {
                #expect(exp == "=")
                #expect(tok == "2.5")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    // MARK: - ADV-04: Syntax Error - Type Mismatches

    @Test("Adversarial: Type mismatch errors for number, boolean, and array")
    func testSyntaxErrorTypeMismatches() {
        // String for float
        let strForFloat = """
        [borders]
        width = "thick"
        """
        #expect(throws: TOMLError.self) {
            _ = try OmniConfig.parseThrowing(toml: strForFloat)
        }

        // Number for boolean
        let numForBool = """
        [dwindle]
        smartSplit = 123
        """
        #expect(throws: TOMLError.self) {
            _ = try OmniConfig.parseThrowing(toml: numForBool)
        }

        // Scalar for array
        let scalarForArray = """
        [rules]
        float = "com.apple.Notes"
        """
        #expect(throws: TOMLError.self) {
            _ = try OmniConfig.parseThrowing(toml: scalarForArray)
        }
    }

    // MARK: - ADV-05: Syntax Error - Duplicate Keys in Table

    @Test("Adversarial: Duplicate key in same section triggers duplicateKey error")
    func testSyntaxErrorDuplicateKeysInTable() {
        let duplicate = """
        [borders]
        width = 2.0
        width = 4.0
        """

        #expect(throws: TOMLError.self) {
            _ = try OmniConfig.parseThrowing(toml: duplicate)
        }

        do {
            _ = try OmniConfig.parseThrowing(toml: duplicate)
        } catch let err as TOMLError {
            #expect(err.line == 3, "Expected duplicate key error on line 3, got \(String(describing: err.line))")
            if case .duplicateKey(let k, _) = err {
                #expect(k == "width")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    // MARK: - ADV-06: Adversarial Hex Colors

    @Test("Adversarial: Invalid hex color formats return nil without crashing")
    func testAdversarialHexColors() {
        // Non-hex characters
        #expect(CGColor.parseHex("#GGGGGG") == nil)
        #expect(CGColor.parseHex("ZZZZZZ") == nil)

        // Truncated length
        #expect(CGColor.parseHex("#123") == nil)
        #expect(CGColor.parseHex("#1234") == nil)
        #expect(CGColor.parseHex("#12345") == nil)

        // Invalid 7-character length
        #expect(CGColor.parseHex("#1234567") == nil)

        // Overflow length (> 8 chars)
        #expect(CGColor.parseHex("#123456789") == nil)

        // Empty string and single hash
        #expect(CGColor.parseHex("") == nil)
        #expect(CGColor.parseHex("#") == nil)
    }

    // MARK: - ADV-07: Corrupted File Write Resilience (Last-Known-Good)

    @Test("Adversarial: Malformed TOML write preserves Last-Known-Good active configuration")
    func testConfigWatcherCorruptedFileWriteResilience() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_corrupt_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var initial = OmniConfig.default
        initial.borders.width = 4.25
        try initial.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(80))
        watcher.start()
        defer { watcher.stop() }

        #expect(watcher.currentConfig.borders.width == 4.25)

        // Write completely malformed TOML
        let corrupted = """
        [borders
        width = "not a number
        [[hotkeys
        """
        try corrupted.write(to: configURL, atomically: false, encoding: .utf8)

        // Wait for debounce window + buffer
        try await Task.sleep(nanoseconds: 250_000_000)

        // Invariant: currentConfig MUST retain last known good configuration
        #expect(watcher.currentConfig.borders.width == 4.25, "Active configuration was corrupted by invalid TOML write!")
    }

    // MARK: - ADV-08: Binary Noise Resilience

    @Test("Adversarial: Non-UTF8 binary garbage write does not crash watcher and preserves config")
    func testConfigWatcherBinaryNoiseResilience() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_binary_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var initial = OmniConfig.default
        initial.borders.width = 5.5
        try initial.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(80))
        watcher.start()
        defer { watcher.stop() }

        #expect(watcher.currentConfig.borders.width == 5.5)

        // Write 2KB of non-UTF8 binary data
        let binaryNoise = Data((0..<2048).map { _ in UInt8.random(in: 0x80...0xFF) })
        try binaryNoise.write(to: configURL)

        try await Task.sleep(nanoseconds: 250_000_000)

        #expect(watcher.currentConfig.borders.width == 5.5, "Active configuration was corrupted by binary noise!")
    }

    // MARK: - ADV-09: Zero-Byte File Resilience

    @Test("Adversarial: Zero-byte file write preserves active configuration without crashing")
    func testConfigWatcherZeroByteFileResilience() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_zerobyte_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var initial = OmniConfig.default
        initial.borders.width = 6.75
        try initial.serialize().write(to: configURL, atomically: false, encoding: .utf8)

        let watcher = ConfigWatcher(configURL: configURL, debounceInterval: .milliseconds(80))
        watcher.start()
        defer { watcher.stop() }

        #expect(watcher.currentConfig.borders.width == 6.75)

        // Truncate to 0 bytes (transient editor save behavior)
        try Data().write(to: configURL)

        try await Task.sleep(nanoseconds: 250_000_000)

        #expect(watcher.currentConfig.borders.width == 6.75, "Active configuration was corrupted by zero-byte file!")
    }

    // MARK: - ADV-10: Concurrent Reload Stress (50 Tasks)

    @Test("Adversarial: 50 concurrent tasks invoking reloadNow under Swift 6 strict concurrency")
    func testConfigWatcherConcurrentReloadStress() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_stress_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let configURL = tempDir.appendingPathComponent("config.toml")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let watcher = ConfigWatcher(configURL: configURL)
        watcher.start()
        defer { watcher.stop() }

        // Spawn 50 concurrent tasks calling reloadNow while background writes happen
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 1...50 {
                group.addTask {
                    if i % 5 == 0 {
                        var cfg = OmniConfig.default
                        cfg.borders.width = CGFloat(i)
                        try? cfg.serialize().write(to: configURL, atomically: true, encoding: .utf8)
                    }
                    _ = watcher.reloadNow()
                }
            }
            try await group.waitForAll()
        }

        #expect(watcher.currentConfig.borders.width >= 1.0)
    }
}
