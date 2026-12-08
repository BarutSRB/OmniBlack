# Compositor Responsibility 8: Frame Scheduling, VBlank Timebase & Transaction Commit Loop

**Subsystems**: `WindowServer` Display Link Engine, `SkyLight.framework` (`SLSTransaction`), Metal Present Queue  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary

Frame scheduling governs when and how window state changes (transforms, alpha, order, clipping) transition from user-space layout engines into physical photon presentation on display panels. 

On macOS, frame scheduling operates through an atomic batching architecture:
1. Client mutations are serialized into a packed binary opcode stream (`SLSTransaction`).
2. The opcode stream is transmitted out-of-line (OOL) to `WindowServer` via Mach MIG routine 30429 (`_XTransactionCommitAsync`) or 30430 (`_XTransactionCommitSync`).
3. WindowServer deserializes opcodes, batches scene updates, enforces cross-process fences (`CAFenceHandle`), and synchronizes GPU rendering with hardware Vertical Blanking (VBlank) interrupts at 120Hz (Apple ProMotion) or 60Hz.

This specification details:
- The binary wire format and deserialization mechanics of `_XTransactionCommitAsync`.
- Out-of-line opcode stream parsing and LEB128 variable-length integer encoding.
- Cross-process fencing and watchdog timeout mechanics.
- VBlank timebase derivation and frame delta clamping equations.
- The lockstep presentation loop executing in OmniBlack.

---

## 2. The `_XTransactionCommitAsync` Opcode Stream Handler (MIG 30429)

Compositor mutations are not submitted via individual IPC calls. Instead, dozens of modifications targeting multiple windows are aggregated into a single atomic transaction.

```
Client Process (OmniBlack Master Daemon)
       │
       ├─► Allocates SLSTransactionRef (Dynamic buffer, default 4096B)
       ├─► Appends binary opcodes:
       │     [0x01: Transform] [0x02: Alpha] [0x03: Order] [0x0D: CornerRadii]
       │
       ▼ SLSTransactionCommit(txn, synchronous = 0)
+---------------------------------------------------------------------------------------------------+
| Mach IPC Message: MIG 30429 (_XTransactionCommitAsync)                                            |
+---------------------------------------------------------------------------------------------------+
|  Header: msgh_id = 30429, msgh_bits = MACH_MSGH_BITS_COMPLEX                                     |
|  Descriptor Count = 1 (mach_msg_ool_descriptor_t)                                                |
|  OOL Data: Pointer to serialized opcode byte stream                                               |
|  Flags: commit flags | Seed: display configuration seed | Inline length                           |
+---------------------------------------------------------------------------------------------------+
       │
       ▼
WindowServer (PID 621)
       │
       ├─► Demuxer: CGXServices_server_routine -> __XTransactionCommitAsync                        |
       ├─► Validates audit_token_t: Asserts Bit 25 (Universal Owner) for foreign window targets   |
       ├─► Deserialization Engine: PKGTransactionCommit                                             |
       │     - Traverses 8-byte aligned opcode records                                              |
       │     - Unpacks LEB128 encoded integers (__SLSTransactionEncode_packed64)                    |
       │     - Extracts 48-byte IEEE-754 double matrices (__SLSTransactionEncode_matrix48)         |
       │     - Extracts 16-byte UUID structures                                                     |
       ├─► Merges mutations into pending compositor scene graph transaction                         |
       ├─► Evaluates fences: if method == 2 (fenced), pauses present until CAFenceHandle signals   |
       └─► Commits scene graph to Metal Compositor render pass before VBlank deadline               |
```

### 2.1 MIG Wire Message Structure

```c
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes: msgh_id = 30429, COMPLEX */
    mach_msg_body_t           body;       /*  4 bytes: msgh_descriptor_count = 1 */
    mach_msg_ool_descriptor_t ool_data;   /* 16 bytes: out-of-line memory buffer */
    NDR_record_t              ndr;        /*  8 bytes: NDR_record byte order format */
    uint32_t                  flags;      /*  4 bytes: commit options / flush flags */
    uint64_t                  seed;       /*  8 bytes: display configuration seed */
    uint32_t                  inline_len; /*  4 bytes: inline auxiliary data length */
} CGXTransactionCommitAsyncRequest;
#pragma pack(pop)
```

- **Asynchronous Execution**: `_XTransactionCommitAsync` returns `KERN_SUCCESS` immediately after queueing the OOL descriptor, releasing the caller without blocking for display link completion.
- **Synchronous Alternative (`_XTransactionCommitSync`, MIG 30430)**: Blocks the calling thread until the hardware display scanout has presented the frame and returns the new display commit seed in reply message `30530`.

### 2.2 Wire Stream Encoding Format (LEB128 & Alignment)
Within the out-of-line buffer, opcodes are laid out sequentially:
1. **Opcode Header**: 2 bytes (`uint16_t opcode`).
2. **Payload Length**: 2 bytes (`uint16_t length`).
3. **Data Payload**: Variable size, padded to 8-byte boundary.
4. **LEB128 Encoding**: 64-bit integer arguments (such as space IDs or timestamps) are packed using Little-Endian Base 128 encoding (`__SLSTransactionEncode_packed64`), compressing 8-byte integers into 1–10 bytes.

---

## 3. Cross-Process Fencing (`CAFenceHandle`)

When coordinating window animations between multiple independent processes (e.g. tiling an AppKit window while expanding a SwiftUI border overlay), unsynchronized commits produce visual jitter.

```
       Master Process (OmniBlack)                    Client Window (AppKit)
                │                                               │
                ├─► Allocates CAFenceHandle                     │
                ├─► Exports fence port right                    │
                ├─► Passes fence port over Mach IPC ───────────►│
                │                                               ├─► [context addFence:fence]
                ├─► SLSTransactionCommitUsingMethod(txn, 2)     ├─► [CATransaction commit]
                │   (Method 2 = Fenced Transaction)             │   (Signals fence on draw done)
                │                                               │
                ▼                                               ▼
     ┌─────────────────────────────────────────────────────────────────┐
     │                      WindowServer Compositor                    │
     │  - Receives master transaction (Method 2)                       │
     │  - HOLDS PRESENTATION until fence port receives client signal   │
     │  - Watchdog: If client hangs, 250ms timeout drops fence and     │
     │    forces composition to preserve 120Hz display link cadence    │
     └─────────────────────────────────────────────────────────────────┘
```

### 3.1 Watchdog Safety Timeout
WindowServer guarantees that an unresponsive client application cannot freeze the entire system desktop. If a transaction includes a fence handle and the client fails to signal completion within **250 milliseconds**, WindowServer logs a fence timeout, drops the fence requirement, and renders the existing back-buffer.

---

## 4. VBlank Display Link Timebase & Frame Equations

Apple Silicon displays dynamically modulate refresh rates between 10Hz, 24Hz, 60Hz, and 120Hz (ProMotion).

### 4.1 Frame Duration & Period Bounds
At 120Hz, each frame interval $\tau$ is:
$$\tau_{\text{120Hz}} = \frac{1}{120} \approx 8.3333 \text{ ms}$$
At 60Hz:
$$\tau_{\text{60Hz}} = \frac{1}{60} \approx 16.6667 \text{ ms}$$

### 4.2 Frame Delta Clamping ($\Delta t$)
When calculating spring physics (Hyprland Dwindle or Niri Ribbon), variations in scheduling latency must not cause numerical instability or divergence. OmniBlack enforces strict delta bounds:

$$\Delta t_{\text{raw}} = t_{\text{current}} - t_{\text{last}}$$
$$\Delta t = \min\left(0.05, \max\left(0.001, \Delta t_{\text{raw}}\right)\right)$$

- **Lower Bound ($0.001$s / 1ms)**: Prevents division-by-zero or infinite velocity calculation if two display link callbacks trigger in rapid succession.
- **Upper Bound ($0.05$s / 50ms)**: Clamps physics stepping during system hitches, preventing spring animations from "exploding" past equilibrium.

### 4.3 Target Presentation Time Calculation
$$t_{\text{presentation}} = t_{\text{now}} + \Delta t_{\text{vsync}}$$
Where $\Delta t_{\text{vsync}}$ is the duration until the next hardware VBlank interrupt reported by `CVDisplayLinkGetNominalOutputVideoRefreshPeriod`.

---

## 5. The Lockstep Compositor Loop Architecture

In OmniBlack, the display link loop runs on a dedicated high-priority thread (`com.apple.omniblack.displaylink`):

```swift
final class CompositorAnimationLoop: @unchecked Sendable {
    private func displayLinkCallback(now: UInt64, targetTime: UInt64) {
        let dt = calculateClampedDelta(now: now)
        
        // 1. Step Physics Simulation
        physicsEngine.step(dt: dt)
        
        // 2. Open Atomic SkyLight Transaction
        guard let txn = SLSTransactionCreate(connectionID) else { return }
        
        // 3. Batch Visual Transforms for All Active Windows
        for window in activeWindows {
            let visualFrame = window.currentVisualGeometry
            let transform = windowTransformer.matrix(for: visualFrame, nominalFrame: window.nominalFrame)
            SLSTransactionSetWindowTransform(txn, window.wid, 0, 0, &transform)
        }
        
        // 4. Batch Hardware Border Decoration Sync
        for border in activeBorders {
            let borderTransform = border.computeTransform()
            SLSTransactionSetWindowTransform(txn, border.wid, 0, 0, &borderTransform)
            SLSTransactionOrderWindowGroup(txn, border.masterWID, 1, 0)
        }
        
        // 5. Commit Atomically Before VBlank Deadline
        SLSTransactionCommit(txn, 0 /* async */)
    }
}
```

By completing all matrix math and committing the `SLSTransaction` prior to the hardware VBlank rising edge, the GPU executes a single render pass that swaps all window surfaces simultaneously, guaranteeing zero visual tearing, zero micro-stutter, and zero frame drops.
