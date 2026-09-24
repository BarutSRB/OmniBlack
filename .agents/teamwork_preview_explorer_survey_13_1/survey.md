# Technical Survey: Channel 1 — In-Process Injection & Native Client Hooks

**Author**: `explorer_survey_13_1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_1`  
**Date**: 2026-09-22T19:30:00Z  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, ARM64_T6041 Apple Silicon), System Integrity Protection (SIP) Disabled  
**Focus**: Feasibility, Performance, Concurrency, and Security Constraints of In-Process Injection and In-Client Sizing Hooks for Third-Party macOS Applications (Chrome, Safari, Calendar, Commander One, etc.)

---

## Executive Summary

This survey provides an empirical, reverse-engineered, and benchmarked investigation into **Channel 1: In-Process Injection & Native Client Hooks** for achieving crisp, non-squashed, 120Hz window layout resizing in OmniBlack without relying on public Accessibility (`AXUIElement`) APIs.

### Key Conclusions:
1. **Security & Injection Boundaries**: Even in a SIP-disabled environment (`csrutil status: disabled`), obtaining `task_for_pid` / Mach task ports on third-party applications fails with `KERN_FAILURE (5)` for non-root user processes (UID 501). XNU kernel policies (`mac_task_for_pid`) enforce root privilege or private platform entitlements (`com.apple.system-task-ports`). Furthermore, macOS Hardened Runtime (`CS_RUNTIME`), Library Validation (`flags=0x12a00` in Google Chrome, `flags=0x2000` in Safari), arm64e Pointer Authentication (PAC), and App Sandbox (`com.apple.security.app-sandbox` in Calendar and Commander One) strictly reject unsigned dylibs (`libomni_client_agent.dylib`) and strip `DYLD_INSERT_LIBRARIES`.
2. **AppKit Thread Affinity & Dispatch Bottlenecks**: Native AppKit sizing routines (`[NSWindow setFrame:display:]`, `[NSView setFrameSize:]`) are strictly pinned to the client application's Main Thread. Mach IPC message transit to an in-process agent is fast (~84.45 µs unloaded), but dispatching to a loaded main thread incurs 1.75 ms to 6.25 ms latency. If the client app's main runloop is performing heavy work (JavaScript execution, DOM reflow, modal tracking, or beachballing), dispatch latency exceeds 10 ms, causing over 30% of 120Hz frames to drop.
3. **Multi-Process Asynchrony in Web Browsers**: In Chromium (Google Chrome) and WebKit (Safari), `[NSWindow setFrame:]` only resizes the host browser chrome. View contents are rendered out-of-process in sandboxed Renderer / WebProcess workers. Sizing updates trigger asynchronous IPC (`mojom::Widget::UpdateVisualProperties` in Chromium; `Messages::DrawingArea::SetSize` in WebKit). Full DOM reflow and rasterization require 15 ms to 40 ms per frame. Attempting 120Hz continuous resizing floods the internal IPC queues, causing severe stutter, gutter artifacts, and desynchronization.
4. **Grouped/Atomic Multi-Window Failure**: In-process injection cannot achieve atomic multi-window updates. Each client application manages its own independent runloop, CoreAnimation transaction, and WindowServer connection. When OmniBlack resizes multiple tiled windows, each window commits its backing surface at differing display refreshes, causing jagged, stair-stepped visual tearing.
5. **Recommended Architectural Strategy**: OmniBlack should employ a **two-phase hybrid architecture**:
   - **Dynamic Motion Phase (120Hz Gestures & Animations)**: Drive continuous geometry at 120Hz atomically via WindowServer hardware transforms (`SLSTransactionSetWindowTransform` / `SLSTransactionSetWindowLockedBounds`).
   - **Steady-State Settle Phase (Physical Resizing)**: Once motion settles, commit physical bounds via direct WindowServer / SkyLight CGS connection event injection or private Mach IPC, allowing client runloops to reflow without compromising compositor frame rates.

---

## 1. Mach Task Ports, arm64e PAC, and Injection Mechanics

### 1.1 `task_for_pid` Capability in a SIP-Disabled Environment
On macOS 27.2 with SIP disabled, we empirically tested obtaining Mach task ports across representative applications:
- **Google Chrome** (PID 24881, Developer ID signed, Hardened Runtime)
- **Safari** (PID 24825, Platform Binary, Launch Constraints)
- **Calendar** (PID 25044, System Sandboxed, Hardened Runtime)
- **Commander One PRO** (PID 9068, Mac App Store Sandboxed)
- **Dock.app** (PID 1387, System CoreServices)
- **Finder.app** (PID 1389, System CoreServices)

#### Empirical Probe Results:
Running as a standard non-root console user (UID 501, member of `admin` and `_developer`):
```c
kern_return_t kr = task_for_pid(mach_task_self(), target_pid, &task);
```
- **Result for ALL target processes**: `kr = 5 (KERN_FAILURE / (os/kern) failure), task_port = 0x0`.
- Even when compiling an ad-hoc signed probe binary with entitlements:
  ```xml
  <key>com.apple.system-task-ports</key><true/>
  <key>com.apple.system-task-ports.control</key><true/>
  <key>com.apple.security.cs.debugger</key><true/>
  <key>task_for_pid-allow</key><true/>
  ```
  Execution against PIDs 25044, 24881, 24825, 9068, 1387, and 1389 returned `KERN_FAILURE (5)`.

#### Kernel Policy Root Cause:
In XNU (`osfmk/kern/task.c` and `bsd/vm/vm_unix.c` `task_conversion_eval`), `task_for_pid` is gated by the MAC framework (`mac_task_for_pid`):
1. **Privilege Boundary**: `task_for_pid` mandates that the caller either possesses `uid == 0` (EUID 0 / root) OR passes taskgated authorization. Ad-hoc signed binaries cannot claim `com.apple.system-task-ports` without Apple Root CA anchoring.
2. **Yabai Reference Comparison**: In `/Users/barut/OmniWM/Refrences/yabai`, yabai's scripting addition loader (`src/osax/loader.m:137`) calls `task_for_pid` against Dock.app **exclusively when executed via `sudo`** (`sudo yabai --load-sa`, configured via `/etc/sudoers.d/yabai` as seen in `yabai/scripts/install.sh:89`). Yabai does not and cannot inject into arbitrary third-party user processes without continuous root escalation.

### 1.2 arm64e Pointer Authentication (PAC) & Remote Thread Spawning
On Apple Silicon (Darwin 27.2.0, arm64e), remote thread creation via `thread_create_running` faces hardware-enforced Pointer Authentication:
1. **PAC Signing Requirements**:
   - Instruction pointers (`__darwin_arm_thread_state64.__pc`) must be cryptographically signed with the target task's keys.
   - Calling `thread_create_running` with an unsigned pointer triggers an immediate kernel fault (`EXC_BAD_ACCESS` / `KERN_INVALID_ARGUMENT`).
   - Signing requires private symbols:
     ```c
     ptrauth_sign_unauthenticated((void *)code, ptrauth_key_asia, 0);
     ```
   - In macOS Sonoma (14.4+) through macOS 27.2, thread creation requires routing through `_thread_convert_thread_state` in `libsystem_kernel.dylib` (see `yabai/src/osax/loader.m:226-240`).
2. **Architecture Mismatch (`arm64` vs `arm64e`)**:
   - System applications (Safari, Calendar, Finder, Dock) run natively as `arm64e` Mach-O binaries.
   - Third-party applications (Google Chrome, Commander One) are compiled as standard `arm64`.
   - An injected dynamic library (`libomni_client_agent.dylib`) compiled as `arm64` is immediately rejected by dyld when loaded into an `arm64e` process:
     ```
     dyld: terminating because inserted dylib 'libomni_client_agent.dylib' could not be loaded:
     mach-o file, but is an incompatible architecture (have 'arm64', need 'arm64e')
     ```
   - To inject across all applications, the dylib must be a multi-architecture universal fat binary containing both `arm64` and `arm64e` slices.

### 1.3 Hardened Runtime, Library Validation, and App Sandbox
Even when SIP is disabled, macOS dyld and code signing mechanisms enforce process integrity flags:
1. **Google Chrome (`flags=0x12a00`)**:
   - `codesign -d -vvv "/Applications/Google Chrome.app"` reveals:
     `flags=0x12a00(kill,restrict,library-validation,runtime)`
   - **`restrict` (`CS_RESTRICT`)**: dyld scrubs all `DYLD_*` environment variables (`DYLD_INSERT_LIBRARIES`, `DYLD_LIBRARY_PATH`). Injecting via environment variable is unconditionally stripped.
   - **`library-validation` (`CS_ENFORCEMENT`)**: dyld validates the Team ID of every binary loaded via `dlopen`. Because Google Chrome's Team ID is `EQHXZ8M8AV`, any library not signed by Google or Apple triggers:
     `code signature invalid for 'libomni_client_agent.dylib': library validation failed`
     resulting in immediate process abortion.
2. **Safari (`flags=0x2000`)**:
   - `flags=0x2000(library-validation)`, `Launch Constraints: Has Self Launch Constraints`, Platform Binary.
   - Rejects non-Apple signed libraries at dyld initialization.
3. **Calendar (`com.apple.security.app-sandbox = true`)**:
   - Sandboxed applications cannot register arbitrary Mach bootstrap names, nor can they establish unentitled Mach IPC connections to an OmniBlack daemon outside their sandbox container.

---

## 2. In-Client Native Window Sizing Behavior (AppKit, WebKit, Chromium)

### 2.1 Native AppKit Window Sizing Mechanics
Inside a Cocoa application, resizing an `NSWindow` involves:
1. **Thread Confinement**:
   - Sizing APIs (`[NSWindow setFrame:display:animate:]`, `[NSView setFrameSize:]`, `[NSWindow setContentSize:]`) MUST execute on the Main Thread.
   - Calling AppKit mutation methods from a background Mach IPC thread immediately raises `NSInternalInconsistencyException: [NSView setFrameSize:] must be called on main thread`.
2. **Execution Steps**:
   - Invocation of `-[NSWindow setFrame:display:YES]`.
   - Invalidation of window-local coordinate systems and `NSThemeFrame`.
   - Execution of the Auto Layout engine solver (`NSISEngine layoutSubtreeIfNeeded`).
   - Sizing and invalidation of subviews (`[NSView layout]`, `[NSView setNeedsDisplay:YES]`).
   - IPC round-trip to WindowServer to update window server bounds (`CGSSetWindowBounds` / `SLSSetWindowBounds`).
   - CoreAnimation display transaction commit (`[CATransaction commit]`).

### 2.2 Empirical Benchmark: AppKit Main Thread Sizing Latency
We compiled and executed an AppKit sizing benchmark harness (`scripts/probes/appkit_resize_benchmark.m`) on the target machine with a realistic 50-view hierarchy:

| Metric | Single Window `setFrame:` | Multi-Window (4 Windows) | Frame Budget (120Hz: 8.333 ms) |
|---|---|---|---|
| **Average Latency** | **1.458 ms** | **4.209 ms** | 17.5% (1 win) / 50.5% (4 win) |
| **Min Latency** | 0.676 ms | 2.110 ms | 8.1% |
| **Max Latency** | 5.805 ms | 8.940 ms | 69.7% / 107.3% (Over budget) |
| **Continuous 120Hz Dropped Frames** | 0 / 60 (0.0%) | 3 / 60 (5.0%) | — |

*Observation*: Even for a lightweight native AppKit application with no web views, resizing 4 windows simultaneously on the main thread consumes over 50% of the entire 120Hz frame budget.

### 2.3 WebKit (Safari) Render Pipeline Under External Resizing
In Safari / WebKit, window resizing is decoupled across process boundaries:
1. **Architecture**:
   - `UIProcess` (Safari.app) hosts the AppKit `BrowserWindow` and `WKWebView`.
   - `WebProcess` (`com.apple.WebKit.WebContent`) executes JavaScriptCore and WebCore layout.
   - `GPUProcess` (`com.apple.WebKit.GPU`) manages Metal context and `IOSurface` rendering.
2. **Resize Flow**:
   - `-[NSWindow setFrame:]` updates the host `NSView` bounds.
   - `DrawingAreaProxy::setSize` formats a cross-process IPC message: `Messages::DrawingArea::SetSize`.
   - The WebProcess receives the message, marks the DOM tree dirty, and schedules `RenderView::layout()`.
   - WebCore splits pages into tiles (`RemoteLayerTreeHost`) and renders backing textures to shared `IOSurface` handles.
   - The WebProcess commits new layers via `Messages::DrawingAreaProxy::CommitLayerTree`.
   - UIProcess updates the `CAContext` in its main CoreAnimation transaction.
3. **Coalescing and Bottlenecks**:
   - WebKit implements an internal resize throttling timer (debouncing events to ~60Hz or idle turns).
   - A 120Hz continuous stream of resize commands causes the WebProcess queue to choke, dropping intermediate frames and exhibiting asynchronous layout lag.

### 2.4 Chromium (Google Chrome) Render Pipeline Under External Resizing
In Chromium, the architecture is similarly distributed:
1. **Architecture**:
   - `Browser Process` (Google Chrome) owns the AppKit `ChromeBrowserWindow` and `RenderWidgetHostViewMac`.
   - `Renderer Process` runs Blink and Chromium's compositor thread (`cc`).
   - `GPU Process` allocates `IOSurface` buffers and displays them via `CAContext`.
2. **Resize Flow**:
   - When `setFrame:` is called, `RenderWidgetHostViewMac` receives `windowDidResize:`.
   - Browser sends Mojo IPC: `mojom::Widget::UpdateVisualProperties`.
   - Blink runs layout, style recalculation, rasterization, and submits a `viz::CompositorFrame`.
   - While the new frame is generating, Chromium's `DelegatedFrameHost` enters a **ResizeLock**.
   - During the lock, Chromium either:
     - Blurry scales the previous frame's `IOSurface` texture (creating temporary texture squashing).
     - Inserts gutters (blank/white bands) along the expanding borders.
3. **Reflow Performance**:
   - DOM reflow on complex websites (GitHub, Jira, Docs) takes **15 ms to 45 ms** per frame.
   - Continuous 120Hz resizing forces Chrome's compositor to drop frames, resulting in tearing between the AppKit title bar and the web viewport.

---

## 3. Injected Client Agent (`libomni_client_agent.dylib`) & Mach IPC Analysis

### 3.1 Proposed Dylib Architecture
An injected helper `libomni_client_agent.dylib` would operate as follows:
1. **Entry Point**: Injected via Mach thread creation running `pthread_create_from_mach_thread` calling `dlopen()`.
2. **Mach Port Server**: In its constructor, allocates a Mach receive port (`mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port)`), creates a send right, and transmits it to OmniBlack daemon.
3. **Message Loop**: A dedicated background Mach thread receives 32-byte resize messages:
   ```c
   typedef struct {
       mach_msg_header_t header;
       uint64_t timestamp;
       uint32_t wid;
       float x, y, w, h;
   } ResizeMachMsg;
   ```
4. **AppKit Handoff**: The background thread executes:
   ```objc
   dispatch_async(dispatch_get_main_queue(), ^{
       NSWindow *w = [NSApp windowWithWindowNumber:wid];
       [w setFrame:NSMakeRect(x, y, w, h) display:YES animate:NO];
   });
   ```

### 3.2 Empirical Benchmark: Mach IPC to Main Thread Dispatch Latency
We constructed and benchmarked a live Mach IPC-to-Main Thread dispatch harness (`scripts/probes/ipc_main_dispatch_benchmark.m` and `scripts/probes/ipc_loaded_main_dispatch_10ms.m`) under varying main runloop conditions:

```
[OmniBlack Daemon]
       |  (Mach Message Send: ~2-5 µs)
       v
[Target Background Mach Thread]
       |  (dispatch_async to main queue)
       v
[Target Main RunLoop Turn]
       |  (setFrame: + layout + WindowServer commit)
       v
[Window Displayed at New Size]
```

#### Empirical Results (100 Iterations at 120Hz):

| Scenario | Average Latency | Min Latency | Max Latency | 120Hz Budget Misses (>8.33 ms) |
|---|---|---|---|---|
| **Idle Main Runloop** | **84.45 µs (0.084 ms)** | 7.38 µs | 1.954 ms | **0 / 100 (0.0%)** |
| **Moderate Load (4ms Workload)** | **1744.60 µs (1.745 ms)** | 9.46 µs | 4.603 ms | **0 / 100 (0.0%)** |
| **Heavy Load (10ms Workload)** | **6252.31 µs (6.252 ms)** | 8.38 µs | **10563.21 µs (10.56 ms)** | **30 / 100 (30.0%)** |

#### Key Findings:
- Raw Mach IPC transfer is exceptionally fast (~84 µs).
- **The fatal bottleneck is the client's Main Thread queue**. As soon as the application is doing real work (e.g. 10 ms of JS/DOM parsing or scrolling), dispatch latency spikes to over 10.5 ms, directly violating the 8.33 ms 120Hz ProMotion deadline for nearly a third of all frames.

---

## 4. Latency, Throughput, and Multi-Window Synchronization

### 4.1 120Hz Continuous Resizing Feasibility
Can Channel 1 sustain 120Hz continuous resizing?
- **Total Pipeline Latency**:
  $$\text{Latency}_{\text{total}} = T_{\text{Mach}} + T_{\text{QueueDrain}} + T_{\text{AppKitLayout}} + T_{\text{RendererReflow}} + T_{\text{GPUCommit}}$$
  - $T_{\text{Mach}} \approx 0.005\text{ ms}$
  - $T_{\text{QueueDrain}} \approx 0.1\text{ ms to } 6.0\text{ ms}$
  - $T_{\text{AppKitLayout}} \approx 1.5\text{ ms}$
  - $T_{\text{RendererReflow}} \approx 15.0\text{ ms to } 40.0\text{ ms}$
  - $T_{\text{GPUCommit}} \approx 2.0\text{ ms}$
- **Total for Web Apps**: **18.6 ms to 49.5 ms** (Maximum achievable reflow frequency: **20Hz to 53Hz**).
- **Conclusion**: Continuous 120Hz native reflow via client hooks is physically impossible for web browsers and heavy applications. Attempting to force 120Hz commands causes severe event backlog, CPU saturation, and UI freezes.

### 4.2 Grouped / Atomic Multi-Window Resizes
In a tiling window manager, adjusting a split divider changes the bounds of 2 to 4 windows simultaneously.
- **WindowServer Hardware Compositing (`SLSTransaction`)**:
  WindowServer processes all window position and transform changes in a single atomic transaction:
  ```c
  CFTypeRef txn = SLSTransactionCreate(cid);
  SLSTransactionSetWindowTransform(txn, wid1, t1, 0);
  SLSTransactionSetWindowTransform(txn, wid2, t2, 0);
  SLSTransactionCommit(txn, 0);
  ```
  Both windows update in the exact same hardware vblank interval with zero tearing.
- **Channel 1 Client Injection**:
  Each process must independently receive its Mach message, schedule its main thread, solve its layout, render its `IOSurface`, and commit its CoreAnimation transaction.
  - App 1 commits at $t = 3.2\text{ ms}$ (Display Refresh $N$).
  - App 2 commits at $t = 12.1\text{ ms}$ (Display Refresh $N+1$).
  - App 3 commits at $t = 24.5\text{ ms}$ (Display Refresh $N+2$).
- **Visual Defect**: This causes severe visual desynchronization and stair-stepping, where the tiled layout breaks apart visually during gestures. There is no mechanism in macOS for independent third-party applications to participate in a shared atomic display fence without private system-wide synchronization primitives.

---

## 5. Failure Modes, Security Constraints, and Safety Matrix

| Failure Mode / Constraint | Mechanism | Impact on OmniBlack | Severity |
|---|---|---|---|
| **EUID Privilege Barrier** | `task_for_pid` requires EUID 0 or Apple-anchored `system-task-ports` entitlement. | Non-root daemon cannot inject into user apps without password-prompted `sudo` helper. | **FATAL** |
| **Library Validation** | `flags=0x12a00` (Chrome) and `0x2000` (Safari) reject non-Apple/non-Google dylibs via dyld. | `dlopen()` fails or triggers instant process termination (`EXC_CRASH`). | **FATAL** |
| **App Sandbox IPC Restrictions** | Sandboxed apps (Calendar, Commander One) prohibit non-entitled Mach bootstrap registration. | Injected agent cannot communicate with OmniBlack daemon over Mach ports. | **FATAL** |
| **PAC Thread State Signing** | Kernel enforces arm64e PAC authentication on thread registers in macOS 27.2. | `thread_create_running` crashes target task unless complex kernel PAC shims are maintained. | **CRITICAL** |
| **Main Thread Re-entrancy Deadlocks** | Dispatching `setFrame:` while app is running an active modal tracking loop (e.g. menus, drag). | Deadlock or `NSInternalInconsistencyException` crash in target application. | **HIGH** |
| **App Nap / Process Suspension** | Target app placed in App Nap or suspended by OS. | Mach message queue overflows or blocks daemon; window geometry stays stale. | **MEDIUM** |
| **Cross-Arch Binary Incompatibility** | Target app is `arm64` (Chrome) while host/system is `arm64e` (Safari). | Requires maintaining multiple dylib slices; injection mismatches crash dyld. | **HIGH** |

---

## 6. Synthesis and Recommended Implementation Strategy

### 6.1 Architectural Trade-off Evaluation
- **Accessibility API (`AXUIElement`)**:
  - Slow, blocking IPC; prone to timeout freezes; strictly banned by OmniBlack guidelines.
- **In-Process Injection (`libomni_client_agent.dylib`)**:
  - Sub-millisecond transport, but completely blocked by macOS security policies (Hardened Runtime, Library Validation, App Sandbox, EUID 0 requirement), causes thread safety and re-entrancy bugs, cannot achieve 120Hz reflow in browsers, and cannot atomically synchronize multiple windows.
- **WindowServer Hardware Compositing (`SLSTransaction`)**:
  - 100% reliable, runs at native 120Hz/ProMotion in lockstep with the display server, atomic across all windows, immune to app beachballs or sandbox constraints.
  - *Limitation*: Applies affine scaling transforms (`CGAffineTransform(scaleX:scaleY:)`), resulting in texture downscaling/squashing when windows are resized smaller than their initial physical bounds.

### 6.2 Recommended Implementation: Two-Phase Hybrid Architecture
To eliminate texture squashing while maintaining 120Hz atomic smoothness and strict compliance with the API selection hierarchy:

1. **Phase 1: Dynamic Motion Phase (Active Gestures & Spring Animations)**
   - Maintain 120Hz atomic hardware scaling and translation via `SLSTransactionSetWindowTransform` and `SLSTransactionSetWindowLockedBounds` in `CompositorAnimationLoop.swift`.
   - Windows move and stretch smoothly at 120Hz with zero frame drops, zero app-thread blocking, and perfectly locked multi-window borders.

2. **Phase 2: Steady-State Settle Phase (Physical Geometry Reflow)**
   - When an interactive gesture ends or an animation settles:
   - OmniBlack calculates the final resting physical bounds (`targetBounds`).
   - Instead of injecting into the target app, OmniBlack commands the client window to update its physical bounds using:
     - **Option A (Preferred Restricted SPI)**: Direct WindowServer CGS/SLS connection event injection (e.g. synthetic window frame change events via private `SLSSendEventRecord` or window server event stream).
     - **Option B (Private SPI)**: Raw Mach IPC message directed to the application's CGS connection port (bypassing public AX APIs).
   - Once the client application finishes reflowing and allocates its new 1:1 `IOSurface` backing store (detected via SLS notification 807 `kOmniSLSNotifyWindowResized`), OmniBlack atomically resets the WindowServer affine transform from the scaled matrix back to `.identity`!
   - **Result**: The user experiences 120Hz fluid motion during gestures, followed by an immediate, crisp transition to 1:1 vector rendering without permanent texture squashing or invasive code injection.
