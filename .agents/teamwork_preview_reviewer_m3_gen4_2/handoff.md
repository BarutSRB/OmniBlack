# Milestone M3 (R3) Review Report: ConfigWatcher & Hot-Reloading

**Reviewer**: `teamwork_preview_reviewer_m3_gen4_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_gen4_2`  
**Date/Timestamp**: `2026-09-19T02:42:00Z`  
**Milestone**: Milestone M3 (R3 - Declarative TOML Configuration Engine & Live Hot-Reloading)  
**Verdict**: **REQUEST_CHANGES**

---

## 1. Observation

### 1.1 Codebase Inspection Findings

#### Finding 1 (Critical): Double-Close & Recycled File Descriptor Race Condition in `ConfigWatcher.swift`
- **File**: `Sources/OmniCore/ConfigWatcher.swift`
- **Lines**: 122–130, 161–169, 175–185, 187–196, 246–251
- **Direct Code Quotes**:
  In `startFileWatcherLocked()`:
  ```swift
  161:         src.setCancelHandler { [weak self, fd] in
  162:             close(fd)
  163:             guard let self = self else { return }
  164:             self.lock.lock()
  165:             if self.fileDescriptor == fd {
  166:                 self.fileDescriptor = -1
  167:             }
  168:             self.lock.unlock()
  169:         }
  ```
  In `stopFileWatcherLocked()`:
  ```swift
  175:     private func stopFileWatcherLocked() {
  176:         if let src = fileSource {
  177:             src.cancel()
  178:             self.fileSource = nil
  179:         }
  180:         if fileDescriptor >= 0 {
  181:             close(fileDescriptor)
  182:             fileDescriptor = -1
  183:         }
  184:         fileInode = 0
  185:     }
  ```
  In `startDirectoryWatcherLocked()` and `stopDirectoryWatcherLocked()`:
  ```swift
  122:         src.setCancelHandler { [weak self, fd] in
  123:             close(fd)
  ...
  187:     private func stopDirectoryWatcherLocked() {
  188:         if let src = dirSource {
  189:             src.cancel()
  190:             self.dirSource = nil
  191:         }
  192:         if dirDescriptor >= 0 {
  193:             close(dirDescriptor)
  194:             dirDescriptor = -1
  195:         }
  196:     }
  ```

#### Finding 2 (Major): Monotonic Rule Accumulation on Hot-Reload in `omniblackd/main.swift`
- **File**: `Sources/omniblackd/main.swift`
- **Lines**: 758–761
- **Direct Code Quote**:
  ```swift
  758:         wm.engine.settings = reloaded.dwindle.toDwindleSettings()
  759:         wm.filterMatrix.floatingBundleIDs.formUnion(reloaded.rules.float)
  760:         wm.filterMatrix.blacklistedOwnerNames.formUnion(reloaded.rules.ignore)
  761:         wm.refreshDisplayGeometries()
  ```
  `formUnion` prevents users from removing floating or ignored rules on hot-reload: deleted rules remain permanently active until daemon restart.

#### Finding 3 (Minor): Potential Data Race on `debounceWorkItem`
- **File**: `Sources/OmniCore/ConfigWatcher.swift`
- **Lines**: 97–98, 220–225
- `debounceWorkItem` is mutated on background `self.queue` in `handleFileSystemEvent` without holding `lock`, but read and set to `nil` in `stop()` on the calling thread under `lock`.

---

### 1.2 Verification Commands & Empirical Results

1. **`swift test --filter ConfigWatcherTests`**:
   - **Result**: Passed (8/8 tests, 1.467s).
2. **`swift test --filter OmniConfigAdversarialTests`**:
   - **Result**: Passed (10/10 tests, 0.788s).
3. **`swift test --filter OmniConfigTests`**:
   - **Result**: Passed (21/21 tests, 0.042s).
4. **`swift test` (Full Suite Execution with Parallel Stress)**:
   - **Result**: **FAILED with POSIX Error 9 `EBADF` directly caused by Finding 1**:
   ```
   ✘ Test "Adversarial: 50 start/stop cycles and 30 re-arms leak ZERO file descriptors" recorded an issue at ConfigWatcherAdversarialStressTests.swift:249:6: Caught error: Error Domain=NSCocoaErrorDomain Code=512 "The file “tmp.1.toml” couldn’t be saved in the folder “ob_adv_leaks_4D103BC8-8C7C-4649-BA04-E9B5AED749D0”." UserInfo={NSFilePath=.../tmp.1.toml, NSUnderlyingError=... {Error Domain=NSPOSIXErrorDomain Code=9 "Bad file descriptor"}}
   ✘ Test "Adversarial: 50 start/stop cycles and 30 re-arms leak ZERO file descriptors" failed after 0.004 seconds with 1 issue.
   ```
5. **`swift build --build-tests -Xswiftc -warnings-as-errors`**:
   - **Result**: Succeeded with exit code 0 (`Build complete! (0.66 secs.)`).
6. **`swift build -c release`**:
   - **Result**: Succeeded with exit code 0 (`Build complete! (1.25 secs.)`).

---

## 2. Logic Chain

1. **Dual-Close Mechanics**:
   - When `stopFileWatcherLocked()` is invoked (either during `stop()` or during inode re-arm in `executeDebouncedReload`), line 181 explicitly calls `close(fileDescriptor)`.
   - Line 177 calls `fileSource?.cancel()`, which schedules the cancel handler on GCD `queue`.
   - When GCD executes the cancel handler, line 162 executes `close(fd)` on the exact same integer file descriptor.
   - This violates POSIX and libdispatch contracts: a descriptor must never be closed both synchronously and inside a `DispatchSource` cancel handler.

2. **Atomic Save Re-Arm Desynchronization & Destruction**:
   - During an atomic save (`rename(tmp, config.toml)`), `executeDebouncedReload` executes:
     ```swift
     stopFileWatcherLocked()
     startFileWatcherLocked()
     ```
   - In `stopFileWatcherLocked()`, `fd` (e.g. 7) is closed synchronously.
   - In `startFileWatcherLocked()`, `open()` is called immediately. Because POSIX guarantees the kernel allocates the lowest available integer descriptor, the kernel reallocates **fd 7**.
   - `self.fileDescriptor` is updated to 7, and `self.fileSource` is set to `src2`.
   - Next, libdispatch runs the cancel handler of the old `src1`. Its captured `fd` is 7. It executes `close(7)`!
   - This closes the newly opened descriptor belonging to `src2`!
   - Furthermore, lines 165–167 check `if self.fileDescriptor == fd` (7 == 7 -> true) and mutate `self.fileDescriptor = -1`!
   - Consequently, `src2` is left monitoring an invalidated/closed descriptor, and `self.fileDescriptor` becomes -1.

3. **Collision with Concurrent File Operations (`EBADF`)**:
   - If between synchronous `close(fd)` and the cancel handler executing `close(fd)`, another thread opens a file (such as Cocoa's `write(to:)`), the kernel assigns that recycled fd to the other thread.
   - When the cancel handler fires, it closes the other thread's newly opened descriptor, causing subsequent write or sync operations to abort with `POSIX Error 9 (EBADF - Bad file descriptor)`.
   - This exact failure occurred during the full parallel test run in `testFileDescriptorLeakChecks` (line 249).

4. **Correct LibDispatch Architecture**:
   - As documented by Apple's Grand Central Dispatch API guidelines, `setCancelHandler` is designed specifically to be the sole owner of descriptor cleanup, because the kernel kqueue may retain references until cancellation completes.
   - Closing must happen **either** exclusively in `setCancelHandler`, **or** synchronously when no dispatch source exists.
   - `IPCSocketServer.swift` (lines 225–231) implements this correctly:
     ```swift
     if let src = acceptSource {
         src.cancel()
         self.acceptSource = nil
     } else if serverFD >= 0 {
         close(serverFD)
     }
     serverFD = -1
     ```

---

## 3. Caveats

1. **Standalone vs. Parallel Suite Flakiness**:
   - When `ConfigWatcherTests` or `testFileDescriptorLeakChecks` are run in isolation, the race window is narrow and may pass. Under high-throughput multi-threaded suite loads (`swift test`), the descriptor recycling collision triggers deterministically.
2. **Reviewer Boundary**:
   - Per reviewer constraints, this reviewer did not modify production code in `Sources/OmniCore/ConfigWatcher.swift` or `Sources/omniblackd/main.swift`.
3. **Peer Challenger TOML Failures**:
   - 3 failures observed in `TOMLParserStressAndFuzzTests.swift` (`1._0`, `DEAD_BEEF`, `[[` inline arrays) pertain to the TOML parser in `OmniConfig.swift`, which is within the scope of Reviewer 1.

---

## 4. Conclusion

While `ConfigWatcher.swift` successfully fulfills requirements for dual-layer monitoring, 100ms debouncing, and Last-Known-Good configuration preservation, the presence of a **Critical Double-Close File Descriptor Race Condition** causes descriptor destruction on atomic re-arms and intermittent `EBADF` aborts in concurrent operations.

**Verdict**: **REQUEST_CHANGES**

### Actionable Remediation Items:
1. **Fix `ConfigWatcher.swift` File Descriptor Lifecycle**:
   - In `stopFileWatcherLocked()`:
     ```swift
     if let src = fileSource {
         src.cancel()
         self.fileSource = nil
     } else if fileDescriptor >= 0 {
         close(fileDescriptor)
     }
     fileDescriptor = -1
     fileInode = 0
     ```
   - In `startFileWatcherLocked()`:
     ```swift
     src.setCancelHandler { [fd] in
         close(fd)
     }
     ```
     Remove the synchronous `close(fileDescriptor)` from `stopFileWatcherLocked()` when `fileSource != nil`, and remove the `self.fileDescriptor = -1` mutation from the cancel handler.
   - Apply identical symmetry to `stopDirectoryWatcherLocked()` and `startDirectoryWatcherLocked()`.
2. **Fix Rule Reloading in `Sources/omniblackd/main.swift`**:
   - Replace `.formUnion(...)` with full assignment:
     ```swift
     wm.filterMatrix.floatingBundleIDs = Set(reloaded.rules.float)
     wm.filterMatrix.blacklistedOwnerNames = Set(reloaded.rules.ignore)
     ```
3. **Protect `debounceWorkItem` against Thread Contention**:
   - Synchronize reads and cancellations of `debounceWorkItem` under `lock` or on `queue`.

---

## 5. Verification Method

To independently verify after fixes are applied:

1. **Verify Full Concurrency & Stress Invariants**:
   ```bash
   swift test --filter ConfigWatcherAdversarialStressTests
   ```
2. **Verify Leak Safety and Rapid Re-Arming**:
   ```bash
   swift test --filter testFileDescriptorLeakChecks
   swift test --filter testCancelHandlerRecycledDescriptorSafety
   ```
3. **Verify Strict Concurrency Zero Warnings**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
4. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
5. **Invalidation Conditions**:
   - Any recurrence of `Error Domain=NSPOSIXErrorDomain Code=9 "Bad file descriptor"`.
   - Any crash or closed descriptor during rapid sequential `start()` / `stop()` cycles.
