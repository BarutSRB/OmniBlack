# Milestone M3 Iteration 2 Reviewer 2 Handoff Report: ConfigWatcher & Hot-Reload Verification

**Agent**: `teamwork_preview_reviewer_m3_r2_gen4_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_r2_gen4_2`  
**Date**: `2026-09-19T02:57:30Z`  
**Target Focus**: `ConfigWatcher.swift` Resource Lifecycle, Concurrency Synchronization, and Daemon Hot-Reload Logic  
**Verdict**: **`APPROVE`**

---

## 1. Observation

Direct inspection of the source code and independent verification execution yielded the following observations:

### A. File Descriptor Ownership and Cancel Handlers (`Sources/OmniCore/ConfigWatcher.swift`)
1. **Cancel Handler Ownership**:
   - `startDirectoryWatcherLocked()` (lines 122–124):
     ```swift
     src.setCancelHandler { [fd] in
         close(fd)
     }
     ```
   - `startFileWatcherLocked()` (lines 155–157):
     ```swift
     src.setCancelHandler { [fd] in
         close(fd)
     }
     ```
   Both cancel handlers capture `[fd]` exclusively by value (`Int32`). Neither handler captures `self`, acquires `self.lock`, or mutates `self.fileDescriptor` or `self.fileInode`.
2. **No Synchronous `close()` While Dispatch Source Is Active**:
   - `stopFileWatcherLocked()` (lines 163–172):
     ```swift
     private func stopFileWatcherLocked() {
         if let src = fileSource {
             src.cancel()
             self.fileSource = nil
         } else if fileDescriptor >= 0 {
             close(fileDescriptor)
         }
         fileDescriptor = -1
         fileInode = 0
     }
     ```
   - `stopDirectoryWatcherLocked()` (lines 174–182):
     ```swift
     private func stopDirectoryWatcherLocked() {
         if let src = dirSource {
             src.cancel()
             self.dirSource = nil
         } else if dirDescriptor >= 0 {
             close(dirDescriptor)
         }
         dirDescriptor = -1
     }
     ```
   When `fileSource` or `dirSource` is non-nil, `src.cancel()` is invoked and synchronous `close()` is bypassed. Kernel closure of `fd` is deferred until GCD invokes the cancel handler. Synchronous `close()` is only reachable as a fallback when an fd was opened without an attached dispatch source.

### B. Synchronization of `debounceWorkItem` (`Sources/OmniCore/ConfigWatcher.swift`)
- In `handleFileSystemEvent(fromFile:)` (lines 206–213):
  ```swift
  self.lock.lock()
  self.debounceWorkItem?.cancel()
  let item = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      self.executeDebouncedReload()
  }
  self.debounceWorkItem = item
  self.lock.unlock()
  ```
- In `stop()` (lines 91–98):
  ```swift
  lock.lock()
  defer { lock.unlock() }

  guard isRunning else { return }
  isRunning = false

  debounceWorkItem?.cancel()
  debounceWorkItem = nil
  ```
  Both access and mutation of `debounceWorkItem` are strictly synchronized within `self.lock`.

### C. Daemon Hot-Reload Rule Replacement (`Sources/omniblackd/main.swift`)
- In `main.swift` (lines 754–763):
  ```swift
  configWatcher.onConfigReloaded = { [weak windowManager, weak borderManager, weak hotkeyEngine] reloaded in
      print("[+] Configuration hot-reloaded from \(configWatcher.configURL.path)")
      hotkeyEngine?.loadBindings(from: reloaded.hotkeys)
      if let wm = windowManager {
          wm.engine.settings = reloaded.dwindle.toDwindleSettings()
          wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
          wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)
          wm.refreshDisplayGeometries()
          _ = try? wm.syncWithSystem(animated: true)
      }
  ```
  `wm.filterMatrix.floatingBundleIDs` and `wm.filterMatrix.blacklistedOwnerNames` are assigned via direct set union of static defaults and current configuration (`.union(...)`), replacing the prior cumulative mutation (`.formUnion(...)`).

### D. Independent Build and Test Execution Results
1. `swift test`:
   - Command: `swift test`
   - Exit code: 0
   - Output: `✔ Test run with 353 tests in 30 suites passed after 6.463 seconds.`
2. `swift build --build-tests -Xswiftc -warnings-as-errors`:
   - Command: `swift build --build-tests -Xswiftc -warnings-as-errors`
   - Exit code: 0
   - Output: `Build complete! (6.16 secs.)` with 0 warnings and 0 errors under Swift 6 strict concurrency.
3. `swift build -c release`:
   - Command: `swift build -c release`
   - Exit code: 0
   - Output: `Build complete! (10.57 secs.)`
4. Targeted `ConfigWatcher` test run:
   - Command: `swift test --filter ConfigWatcher`
   - Exit code: 0
   - Output: `✔ Test run with 18 tests in 3 suites passed after 4.176 seconds.`
   - Key adversarial tests passed:
     - `testRapidSequentialAtomicRenames`: passed (0.526s)
     - `testTemporaryFileDeletionAndRecreation`: passed (0.508s)
     - `testHighConcurrencyReadWriteBursts`: passed (0.208s)
     - `testDebounceWindowAccuracy`: passed (0.649s)
     - `testFileDescriptorLeakChecks`: passed (1.081s) — 0 leaked file descriptors across 50 start/stop cycles and 30 re-arms.
     - `testCancelHandlerRecycledDescriptorSafety`: passed (1.199s) — 0 recycled descriptor destructions across 10 probe cycles.

---

## 2. Logic Chain

1. **Elimination of Recycled Descriptor Destruction (`EBADF` Errno 9)**:
   - *Observation A.1 & A.2*: `stopFileWatcherLocked()` and `stopDirectoryWatcherLocked()` invoke `src.cancel()` without closing the underlying descriptor immediately, delegating `close(fd)` exclusively to `src.setCancelHandler { [fd] in close(fd) }`.
   - *Reasoning*: Grand Central Dispatch requires that the file descriptor attached to a `DispatchSourceFileSystemObject` remain open while the dispatch source is alive. Closing an active descriptor synchronously causes Darwin to recycle the descriptor integer for subsequent `open()` calls. When GCD's cancel handler subsequently executes, any newly allocated resource sharing that integer would be closed asynchronously. Exclusive cancel handler closure guarantees the kernel holds the descriptor allocated until GCD releases its reference, completely eliminating recycled descriptor corruption.

2. **Atomic Re-Arm Race Immunity**:
   - *Observation A.1*: Cancel handlers capture `[fd]` by value and contain zero references to `self.fileDescriptor` or `self.fileInode`.
   - *Reasoning*: During an atomic save recovery, `stopFileWatcherLocked()` cancels the old source, and `startFileWatcherLocked()` immediately allocates a new source and sets `self.fileDescriptor = newFd`. Because the old cancel handler does not mutate `self.fileDescriptor = -1`, there is zero risk of an asynchronous cancel handler from a previous inode overwriting or invalidating the new file descriptor.

3. **Data-Race-Free Debounce Dispatch**:
   - *Observation B*: `debounceWorkItem?.cancel()` and reassignment to `self.debounceWorkItem` are encapsulated inside `self.lock.lock()` / `self.lock.unlock()`.
   - *Reasoning*: File system events arrive concurrently on the serial background queue while `stop()` or manual reloads may occur concurrently on other threads. By placing all access to `debounceWorkItem` under `self.lock`, data races are eliminated under Swift 6 strict concurrency.

4. **Deterministic Hot-Reload Rule Replacement**:
   - *Observation C*: `wm.filterMatrix.floatingBundleIDs` and `blacklistedOwnerNames` are computed as `WindowFilterMatrix.default...union(reloaded.rules...)`.
   - *Reasoning*: In previous revisions, using `formUnion` caused deleted rules in `config.toml` to persist indefinitely in running daemon memory. Assigning the newly computed union of built-in defaults and current config ensures rules can be dynamically added, altered, or removed during hot-reload without lingering state.

5. **Zero Integrity Violations**:
   - *Observation D*: Source inspection confirms real system-level logic (POSIX `stat`, `open`, `fcntl`, `close`, GCD `DispatchSource.makeFileSystemObjectSource`, `NSLock`), with zero hardcoded test outputs, zero facade methods, and complete real test assertions.

---

## 3. Caveats

No caveats. All investigated areas meet the architectural specifications and pass all adversarial test cases cleanly.

---

## 4. Conclusion

**Verdict**: **`APPROVE`**

The implementation of `ConfigWatcher.swift` and daemon hot-reload integration in `omniblackd/main.swift` satisfies all functional, concurrency, and adversarial robustness requirements:
- File descriptor lifecycle adheres strictly to GCD invariants with exclusive cancel handler closure.
- Cancel handlers capture file descriptors by value, avoiding races against atomic re-arm cycles.
- Debounce dispatch work item mutations are thread-safely synchronized under `NSLock`.
- Rule hot-reloads replace active sets cleanly using default unions, ensuring deterministic rule removal.
- The entire project builds with zero warnings under Swift 6 strict concurrency (`warnings-as-errors`), passes release compilation, and passes 100% of all 353 test cases in the test suite.

---

## 5. Verification Method

To independently reproduce and verify this review:

1. **Verify Swift 6 Strict Concurrency**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Expected Result*: Exit code 0, 0 warnings, 0 errors.

2. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected Result*: Exit code 0 (`Build complete!`).

3. **Verify ConfigWatcher Baseline and Adversarial Suites**:
   ```bash
   swift test --filter ConfigWatcher
   ```
   *Expected Result*: 18/18 tests pass across 3 suites with 0 descriptor leaks and 0 recycled descriptor destructions.

4. **Verify Full Test Suite**:
   ```bash
   swift test
   ```
   *Expected Result*: 353/353 tests pass across 30 suites.
