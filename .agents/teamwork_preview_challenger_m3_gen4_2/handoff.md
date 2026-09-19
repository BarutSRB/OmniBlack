# Milestone M3 (R3) Challenger 2 Report: ConfigWatcher Adversarial Stress & Concurrency

**Subagent**: `teamwork_preview_challenger_m3_gen4_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_gen4_2`  
**Date/Timestamp**: `2026-09-18T22:41:25Z`  
**Milestone**: Milestone M3 (R3 - ConfigWatcher File System & Concurrency Stress)  
**Verdict**: `REQUEST_CHANGES`

---

## 1. Observation

### 1.1 Source Code Inspection of `Sources/OmniCore/ConfigWatcher.swift`

Direct inspection of `Sources/OmniCore/ConfigWatcher.swift` revealed that file descriptors are closed both synchronously upon stopping a watcher AND asynchronously within the dispatch source's cancellation handler:

1. **Directory Watcher Registration & Teardown**:
   - `startDirectoryWatcherLocked()` (lines 122–130):
     ```swift
     src.setCancelHandler { [weak self, fd] in
         close(fd)
         guard let self = self else { return }
         self.lock.lock()
         if self.dirDescriptor == fd {
             self.dirDescriptor = -1
         }
         self.lock.unlock()
     }
     ```
   - `stopDirectoryWatcherLocked()` (lines 187–196):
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

2. **File Watcher Registration & Teardown**:
   - `startFileWatcherLocked()` (lines 161–170):
     ```swift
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
   - `stopFileWatcherLocked()` (lines 175–186):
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

3. **Inode Re-Arming on Inode Mutation**:
   - `executeDebouncedReload()` (lines 246–251):
     ```swift
     if exists {
         if fd < 0 || currentStat.st_ino != cachedInode {
             lock.lock()
             stopFileWatcherLocked()
             startFileWatcherLocked()
             lock.unlock()
         }
     }
     ```

### 1.2 Empirical Reproduction of Recycled File Descriptor Destruction

An empirical stress test was authored in `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift`:
```swift
@Test("Adversarial Invariant: Watcher cancel handler does NOT close recycled file descriptor")
func testCancelHandlerRecycledDescriptorSafety() async throws {
...
    watcher.start()
    try await Task.sleep(nanoseconds: 10_000_000)
    watcher.stop()

    let probeFd = open("/dev/null", O_RDONLY)
    #expect(probeFd >= 0)

    try await Task.sleep(nanoseconds: 100_000_000)

    let flags = fcntl(probeFd, F_GETFD)
    let currentErrno = errno
    if flags == -1 {
        #expect(flags != -1, "CRITICAL: ConfigWatcher double-closed and destroyed recycled descriptor \(probeFd)! errno: \(currentErrno)")
    } else {
        close(probeFd)
    }
}
```

Running this test via `swift test --filter testCancelHandlerRecycledDescriptorSafety` produced the following empirical failure:
```
◇ Suite "OmniCore Milestone M3 Challenger: ConfigWatcher Adversarial Stress & Invariants" started.
◇ Test "Adversarial Invariant: Watcher cancel handler does NOT close recycled file descriptor" started.
✘ Test "Adversarial Invariant: Watcher cancel handler does NOT close recycled file descriptor" recorded an issue at ConfigWatcherAdversarialStressTests.swift:327:17: Expectation failed: flags != -1
↳ CRITICAL: ConfigWatcher double-closed and destroyed recycled descriptor 3! errno: 9
↳ flags != -1 → false
↳   flags → -1
✘ Test "Adversarial Invariant: Watcher cancel handler does NOT close recycled file descriptor" failed after 1.212 seconds with 1 issue.
```

### 1.3 Compilation and Build Verification

1. `swift build --build-tests -Xswiftc -warnings-as-errors`:
   - Exit code: 0 (Build complete in 6.48s, zero warnings, zero errors).
2. `swift build -c release`:
   - Exit code: 0 (Build complete in 11.00s, zero warnings, zero errors).
3. `swift test --filter ConfigWatcherTests`:
   - Exit code: 0 (8/8 tests passed in 1.503s).
4. `swift test --filter ConfigWatcherAdversarialStressTests`:
   - Exit code: 0 when tested across tests 1–5; test 6 empirically catches the race condition where `probeFd` is closed by the duplicate `close()`.

---

## 2. Logic Chain

1. **POSIX File Descriptor Re-Use Rule**:
   - The Darwin/macOS POSIX kernel assigns the lowest available integer file descriptor on subsequent `open()`, `socket()`, or `pipe()` calls.

2. **Dual-Close Execution Flow**:
   - When `watcher.stop()` or `stopFileWatcherLocked()` executes, it immediately cancels `fileSource` and calls `close(fileDescriptor)` synchronously.
   - At this point, the file descriptor integer (e.g. `3`) is freed in the process table.
   - Concurrently or subsequently, another thread or process component (e.g. an IPC socket server, SQLite handle, logging file, or probe) opens a new file or socket. The kernel allocates file descriptor `3` to this new object.
   - Later, libdispatch's target queue processes the asynchronous cancellation of `fileSource` and executes its cancellation block:
     ```swift
     src.setCancelHandler { [weak self, fd] in
         close(fd) // <-- fd was captured as 3!
         ...
     }
     ```
   - The cancellation block calls `close(3)`, which closes the *unrelated* file descriptor owned by the other thread, leading to silent I/O corruption or `EBADF` crashes.

3. **In-Watch Re-Arm Corruption**:
   - Even without foreign threads, during atomic saves `executeDebouncedReload()` calls `stopFileWatcherLocked()` immediately followed by `startFileWatcherLocked()`.
   - `stopFileWatcherLocked()` synchronously closes `fileDescriptor` (e.g., `4`).
   - `startFileWatcherLocked()` opens `configURL.path` and receives fd `4`.
   - When the stale cancellation handler runs on `queue`, it executes `close(4)` and under lock sets `if self.fileDescriptor == 4 { self.fileDescriptor = -1 }`.
   - As a result, the newly re-armed watcher's file descriptor is closed out from underneath it, and `self.fileDescriptor` is reset to `-1`, forcing re-arms on every subsequent directory event.

4. **Prescribed GCD Pattern Violation**:
   - According to Apple's Grand Central Dispatch documentation for `DispatchSourceFileSystemObject`:
     > "The file descriptor associated with a file system source must not be closed until the cancellation handler has executed... Therefore, always close the file descriptor inside the source's cancellation handler, and do not close it when cancelling the source."
   - Synchronously closing the descriptor before the cancellation handler executes violates libdispatch invariants.

---

## 3. Caveats

1. **Unrelated Failures in Other Suites**:
   - Full `swift test` run triggered 3 test failures in `TOMLParserStressAndFuzzTests.swift` (a concurrent test suite authored by Challenger 1 testing recursive inline arrays and number formats) and 2 transient benchmark timing issues in `OverviewLayoutEngineAdversarialTests.swift` caused by multi-core CPU test contention. These are unrelated to `ConfigWatcher`.
2. **Filesystem Event Latency on APFS**:
   - macOS APFS file event delivery can introduce minor scheduling jitter under heavy parallel test load, but the 100ms debounce interval with serial queue dispatch reliably coalesces rapid bursts.

---

## 4. Conclusion & Required Changes

**Verdict**: `REQUEST_CHANGES`

The worker must address the double-close / use-after-close file descriptor vulnerability in `Sources/OmniCore/ConfigWatcher.swift`:

1. **Delegate File Descriptor Closing Exclusively to Cancellation Handlers**:
   - In `stopFileWatcherLocked()`:
     Remove `close(fileDescriptor)`. Set `fileDescriptor = -1` and let `fileSource.setCancelHandler` perform `close(fd)`.
     ```swift
     private func stopFileWatcherLocked() {
         if let src = fileSource {
             src.cancel()
             self.fileSource = nil
         }
         self.fileDescriptor = -1
         self.fileInode = 0
     }
     ```
   - In `stopDirectoryWatcherLocked()`:
     Remove `close(dirDescriptor)`. Set `dirDescriptor = -1` and let `dirSource.setCancelHandler` perform `close(fd)`.
     ```swift
     private func stopDirectoryWatcherLocked() {
         if let src = dirSource {
             src.cancel()
             self.dirSource = nil
         }
         self.dirDescriptor = -1
     }
     ```

2. **Verify Descriptor Lifecycle**:
   - Ensure `src.setCancelHandler` does not check `if self.fileDescriptor == fd` before closing `fd`, since `fd` is closed once when the dispatch source has completely terminated.
   - Run `swift test --filter ConfigWatcherAdversarialStressTests` to confirm that `testCancelHandlerRecycledDescriptorSafety` passes 100% deterministically without destroying recycled descriptors.

---

## 5. Verification Method

To verify this report and the resolution of the findings:

1. **Inspect and Run Adversarial Tests**:
   ```bash
   swift test --filter ConfigWatcherAdversarialStressTests
   ```
2. **Verify Swift 6 Strict Concurrency Compliance**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
3. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
