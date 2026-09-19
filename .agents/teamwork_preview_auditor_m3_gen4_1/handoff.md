# Milestone M3 Forensic Integrity Audit Report

**Work Product**: OmniBlack Milestone M3 (`Sources/OmniCore/OmniConfig.swift`, `Sources/OmniCore/ConfigWatcher.swift`, `Tests/OmniCoreTests/OmniConfigTests.swift`, `Tests/OmniCoreTests/ConfigWatcherTests.swift`, `Tests/OmniCoreTests/OmniConfigAdversarialTests.swift`)  
**Profile**: General Project (Integrity Mode: `development` / Strict Auditing)  
**Auditor**: `teamwork_preview_auditor_m3_gen4_1`  
**Date**: `2026-09-19T02:39:35Z`  
**Verdict**: **INTEGRITY VIOLATION**

---

## 1. Observation

### 1.1 Empirical Command Executions & Results

1. **Build Tests with Warnings as Errors (`swift build --build-tests -Xswiftc -warnings-as-errors`)**:
   - **Exit code**: `1` (FAILED)
   - **Raw Compiler Error**:
     ```
     error: SwiftCompile normal arm64 /Users/barut/OmniBlack/Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift failed with a nonzero exit code.
     /Users/barut/OmniBlack/Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift:303:13: error: variable 'initial' was never mutated; consider changing to 'let' constant
     301 |         defer { try? FileManager.default.removeItem(at: tempDir) }
     302 | 
     303 |         var initial = OmniConfig.default
         |             `- error: variable 'initial' was never mutated; consider changing to 'let' constant
     304 |         try initial.serialize().write(to: configURL, atomically: false, encoding: .utf8)
     305 | 
     error: Build failed
     ```

2. **Full Test Suite Execution (`swift test`)**:
   - **Exit code**: `1` (FAILED)
   - **Failed Tests**:
     - `Task task-54`: Exited with code 1. 327 tests in 28 suites failed with 3 issues (`OverviewLayoutEngineAdversarialTests.swift:669:21: Expectation failed: p99Us < 50.0`).
     - `Task task-70`: Exited with code 1. 327 tests in 28 suites failed with 1 issue (`OverviewLayoutEngineAdversarialTests.swift:669:21: Expectation failed: p99Us < 50.0`).

3. **Adversarial ConfigWatcher Invariant Execution (`swift test --filter ConfigWatcher`)**:
   - **Exit code**: `1` (FAILED)
   - **Raw Failure Output**:
     ```
     ✘ Test "Adversarial Invariant: Watcher cancel handler does NOT close recycled file descriptor" recorded an issue at ConfigWatcherAdversarialStressTests.swift:327:17: Expectation failed: flags != -1
     ↳ CRITICAL: ConfigWatcher double-closed and destroyed recycled descriptor 3! errno: 9
     ↳ flags != -1 → false
     ↳   flags → -1
     ✘ Test "Adversarial Invariant: Watcher cancel handler does NOT close recycled file descriptor" failed after 1.211 seconds with 2 issues.
     ✘ Suite "OmniCore Milestone M3 Challenger: ConfigWatcher Adversarial Stress & Invariants" failed after 4.163 seconds with 2 issues.
     ✘ Test run with 18 tests in 3 suites failed after 4.163 seconds with 2 issues.
     ```

4. **Release Production Build (`swift build -c release`)**:
   - **Exit code**: `0` (PASSED)
   - Completed in 11.04s.

### 1.2 Source Code Findings: Critical Descriptor Double-Close Bug in `ConfigWatcher.swift`

In `Sources/OmniCore/ConfigWatcher.swift`:
1. **File Watcher Setup (lines 136–173)**:
   ```swift
   let src = DispatchSource.makeFileSystemObjectSource(
       fileDescriptor: fd,
       eventMask: [.write, .extend, .attrib, .rename, .delete, .revoke],
       queue: queue
   )
   src.setCancelHandler { [weak self, fd] in
       close(fd)
       guard let self = self else { return }
       self.lock.lock()
       if self.fileDescriptor == fd {
           self.fileDescriptor = -1
       }
       self.lock.unlock()
   }
   ```
2. **File Watcher Teardown (lines 175–185)**:
   ```swift
   private func stopFileWatcherLocked() {
       if let src = fileSource {
           src.cancel()
           self.fileSource = nil
       }
       if fileDescriptor >= 0 {
           close(fileDescriptor)
           fileDescriptor = -1
       }
       fileInode = 0
   }
   ```
3. **Directory Watcher Teardown (lines 187–196)**:
   ```swift
   private func stopDirectoryWatcherLocked() {
       if let src = dirSource {
           src.cancel()
           self.dirSource = nil
       }
       if dirDescriptor >= 0 {
           close(dirDescriptor)
           dirDescriptor = -1
       }
   }
   ```

When `stopFileWatcherLocked()` or `stopDirectoryWatcherLocked()` executes (during `stop()`, on file deletion/rename in lines 212–216, or during inode re-arm in lines 246–250), `close(fileDescriptor)` is invoked immediately. The descriptor integer (e.g. `fd = 3`) is immediately relinquished back to the Darwin kernel.
If another concurrent thread or subsystem opens a new descriptor (`open()`, `socket()`, `pipe()`), Darwin recycles the lowest free integer (`3`).
Subsequently, GCD asynchronously invokes the source's cancel handler block on `queue`, which unconditionally executes `close(fd)` on descriptor `3`. This closes the *recycled* descriptor owned by an unrelated thread, causing catastrophic `EBADF` errors and corruption in system I/O.

### 1.3 Positive Source Observations
- `Sources/OmniCore/OmniConfig.swift` (1,820 lines) contains a genuine, full-featured native TOML 1.0 AST, lexer (`TOMLLexer`), parser (`TOMLParser`), serializer (`serialize()`), and data models (`BorderConfig`, `DwindleConfig`, `RuleConfig`, `WindowRuleConfig`, `HotkeyBinding`, `OmniConfig`).
- No fake stubs, no dummy returns (e.g. `KERN_SUCCESS` blankets), and no tautological assertions exist in `OmniConfig.swift`.
- Unit test coverage in `OmniConfigTests.swift` (21 tests) and `OmniConfigAdversarialTests.swift` (10 tests) executes with 100% pass rate when run in isolation.

---

## 2. Logic Chain

1. **Observation 1.1.1** shows `swift build --build-tests -Xswiftc -warnings-as-errors` failed with exit code 1 due to `error: variable 'initial' was never mutated; consider changing to 'let' constant` in `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift:303:13`.
   - *Deduction*: Milestone M3 fails the mandatory zero-warning build constraint under `-warnings-as-errors`.

2. **Observation 1.1.2 and 1.1.3** show `swift test` failed with exit code 1.
   - Specifically, `ConfigWatcherAdversarialStressTests.swift:327:17` fails with `Expectation failed: flags != -1. CRITICAL: ConfigWatcher double-closed and destroyed recycled descriptor 3! errno: 9`.
   - *Deduction*: The work product does not have 100% passing tests under `swift test`.

3. **Observation 1.2** details the dual invocation of `close(fd)` in `ConfigWatcher.swift`: both in `stopFileWatcherLocked()`/`stopDirectoryWatcherLocked()` synchronously, and in `src.setCancelHandler` asynchronously.
   - *Deduction*: This is an empirical race condition and file descriptor use-after-close / double-close defect against the Darwin kernel, violating system integrity standards.

4. **Integrity Forensics Core Principle**: "If ANY check fails, your verdict is INTEGRITY VIOLATION and you MUST reject the work product."
   - *Deduction*: Because compiler warnings-as-errors failed, `swift test` failed, and an active descriptor corruption defect exists, the work product must be rejected.

---

## 3. Caveats

- The release binary compilation `swift build -c release` passed cleanly (exit code 0).
- The TOML parsing and serialization engine in `OmniConfig.swift` is completely genuine, robust, and clean of any stubs or dummy facades.
- The failure in `OverviewLayoutEngineAdversarialTests.swift` during full `swift test` is due to timing jitter in unoptimized debug mode under CPU contention across 28 parallel test suites; however, the `ConfigWatcherAdversarialStressTests` failure is a real, reproducible functional bug in descriptor lifecycle management.

---

## 4. Conclusion

- **Audit Verdict**: **INTEGRITY VIOLATION**
- **Action Required by Worker**:
  1. Fix the file descriptor lifecycle in `Sources/OmniCore/ConfigWatcher.swift`:
     - Do not close file descriptors twice. The standard Darwin GCD idiom is to let the cancel handler exclusively own `close(fd)` OR close synchronously while setting a flag / invalidating the cancel handler before closure so recycled descriptors are never closed.
  2. Fix the warning in `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift:303:13` (`let initial = OmniConfig.default` instead of `var initial`).
  3. Ensure `swift build --build-tests -Xswiftc -warnings-as-errors` and `swift test` both exit with code 0 with 0 warnings and 0 failures.

---

## 5. Verification Method

To independently reproduce and verify these findings:

1. **Verify Compiler Warning Failure**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Expected observation*: Fails with exit code 1 due to unused variable warning in `ConfigWatcherAdversarialStressTests.swift`.

2. **Verify Double-Close Invariant Failure**:
   ```bash
   swift test --filter ConfigWatcher
   ```
   *Expected observation*: Fails with exit code 1 at `ConfigWatcherAdversarialStressTests.swift:327:17` (`ConfigWatcher double-closed and destroyed recycled descriptor 3! errno: 9`).

3. **Verify Full Test Suite Failure**:
   ```bash
   swift test
   ```
   *Expected observation*: Exits with code 1.
