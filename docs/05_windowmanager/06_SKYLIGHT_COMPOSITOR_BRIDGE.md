# SkyLight Compositor Bridge & Low-Level SPIs

## 1. Overview & Architectural Role

`SkyLight.framework` (`/System/Library/PrivateFrameworks/SkyLight.framework`) provides the low-level compositor primitives and Mach IPC clients connecting the user-space window manager (`WindowManager.app` or OmniBlack) directly to the kernel and display compositor (`WindowServer`).

Rather than manipulating window surfaces through slow public APIs, the window manager registers with SkyLight as an authoritative space manager via `SLSSpaceWindowManager` and batches state mutations through `SLSTransaction`.

---

## 2. Master Compositor Interface: `SLSSpaceWindowManager`

`SLSSpaceWindowManager` is an Objective-C class exposed in SkyLight that governs display spaces, dragging contexts, and window visibility:

```objc
@protocol SLSSpaceWindowManagerDelegate;

@interface SLSSpaceWindowManager : NSObject

@property (nonatomic, weak) id<SLSSpaceWindowManagerDelegate> delegate;
@property (nonatomic, readonly) uint32_t connectionID;
@property (nonatomic) uint64_t capabilities;
@property (nonatomic, readonly) NSDictionary<NSNumber *, SLSWindowManagerSpace *> *spaces;
@property (nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *displayCurrentSpaces;
@property (nonatomic, readonly) NSDictionary<NSString *, NSArray<NSNumber *> *> *displaySpaceList;

- (instancetype)initWithConnectionID:(uint32_t)cid 
                            delegate:(id<SLSSpaceWindowManagerDelegate>)delegate 
                        capabilities:(uint64_t)capabilities;

- (void)activate;
- (void)synchronize;
- (void)invalidate;

// Batched Mutations via SLSTransactionRef
- (void)addWindows:(NSArray<NSNumber *> *)windows 
          toSpaces:(NSArray<NSNumber *> *)spaces 
      removingFrom:(uint32_t)options 
       transaction:(SLSTransactionRef)transaction;

- (void)moveDraggedWindow:(uint32_t)windowID 
                  toPoint:(CGPoint)point 
            mouseLocation:(CGPoint)mouse 
                timestamp:(uint64_t)timestamp 
              transaction:(SLSTransactionRef)transaction;

- (void)rebuildMenuBarOnSpace:(uint64_t)spaceID 
              frontConnection:(uint32_t)frontCID 
                  transaction:(SLSTransactionRef)transaction;

- (void)requestSpaceSwitchForWindow:(uint32_t)windowID 
                        transaction:(SLSTransactionRef)transaction;

- (void)setGlobalWindowVisibilityList:(NSArray<NSNumber *> *)windowIDs 
                          transaction:(SLSTransactionRef)transaction;

@end
```

### 2.1 Delegate Callback Protocol: `SLSSpaceWindowManagerDelegate`
```objc
@protocol SLSSpaceWindowManagerDelegate <NSObject>
@optional
- (void)spaceWindowManager:(SLSSpaceWindowManager *)manager 
            didCreateSpace:(uint64_t)spaceID 
                      type:(uint32_t)type;

- (void)spaceWindowManager:(SLSSpaceWindowManager *)manager 
           didDestroySpace:(uint64_t)spaceID;

- (void)spaceWindowManager:(SLSSpaceWindowManager *)manager 
          didChangeCurrent:(uint64_t)newSpaceID 
                  forSpace:(uint64_t)oldSpaceID 
                 onDisplay:(NSString *)displayUUID;
@end
```

---

## 3. Disassembly Analysis: `SLSDisconnectWindowManager` (Magic `0x776d`)

When `WindowManager.app` or an external manager terminates cleanly, it deregisters its authoritative status in WindowServer by invoking `SLSDisconnectWindowManager()`.

### 3.1 Disassembled Assembly (arm64e)
Disassembly from `SkyLight.framework` (dyld shared cache):

```assembly
; Function: _SLSDisconnectWindowManager
; Purpose: Unregisters the calling connection as the authoritative WindowManager
; Address in Dyld Shared Cache: 0x1959bc214

stp   x29, x30, [sp, #-0x30]!
mov   x29, sp
bl    _CGSGetMainConnectionMachPort   ; Obtains the Mach send right for WindowServer
mov   w19, w0                         ; Save Mach port to w19

; Construct raw Mach message on stack
mov   w8, #0x13                       ; msgh_bits: MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0)
str   w8, [sp, #0x8]                  ; msgh_bits
mov   w8, #0x18                       ; msgh_size: 24 bytes (Header only)
str   w8, [sp, #0xc]                  ; msgh_size
str   w19, [sp, #0x10]                ; msgh_remote_port
str   wzr, [sp, #0x14]                ; msgh_local_port (MACH_PORT_NULL)
str   wzr, [sp, #0x18]                ; msgh_voucher_port

; Set Magic MsgID: 0x776d ("wm" in ASCII = 30573 decimal)
mov   w8, #0x776d                     ; Magic Opcode 'wm'
str   w8, [sp, #0x1c]                 ; msgh_id

; Issue mach_msg system call
mov   x0, sp                          ; msg header pointer
mov   w1, #0x1                        ; MACH_SEND_MSG (1)
mov   w2, #0x18                       ; send_size (24 bytes)
mov   w3, wzr                         ; receive_limit (0)
mov   w4, wzr                         ; receive_name (MACH_PORT_NULL)
mov   w5, wzr                         ; timeout (0)
mov   w6, wzr                         ; notify_port (MACH_PORT_NULL)
bl    _mach_msg                       ; Invoke Mach trap

ldp   x29, x30, [sp], #0x30
ret
```

### 3.2 WindowServer Teardown Semantics
When WindowServer receives Mach message ID `0x776d` (30573):
1. Confirms the sending connection holds WindowManager authorization (Connection flag bit 26).
2. Clears bit 26 (`0x04000000`) on `CGXConnection->flags`.
3. Releases the retained pointer to the active `CGXSpaceWindowManager` instance.
4. Resets any temporary space occlusion masks and unfreezes pending client display fences.

---

## 4. Disassembly Analysis: `SLSEventRecordGetStagePressure`

Edge-peeking gestures in Stage Manager track physical trackpad pressure through private event records:

### 4.1 Disassembled Assembly (arm64e)
```assembly
; Function: _SLSEventRecordGetStagePressure
; Input: x0 = pointer to CGEventRecord / IOHIDEvent struct
; Output: s0 = IEEE-754 32-bit float pressure value (0.0 .. 1.0)
; Address in Dyld Shared Cache: 0x1959da4f0

ldr   w8, [x0, #0x8]       ; Offset +0x08: Event Type field
cmp   w8, #0x1d            ; 0x1d = 29 decimal (kCGEventGesture)
b.ne  loc_zero

ldr   w8, [x0, #0x88]      ; Offset +0x88 (136): Event Subtype field
cmp   w8, #0x20            ; 0x20 = 32 decimal (Stage Manager Pressure Gesture)
b.ne  loc_zero

ldr   s0, [x0, #0xa8]      ; Offset +0xa8 (168): 32-bit float pressure payload
ret

loc_zero:
fmov  s0, wzr              ; Return 0.0f
ret
```

### 4.2 Structural Layout of Stage Pressure Event Record

```c
#pragma pack(push, 4)
typedef struct {
    uint8_t   pad0[8];              /* 0x00..0x07 */
    uint32_t  eventType;            /* 0x08..0x0B: 29 (kCGEventGesture) */
    uint8_t   pad1[124];            /* 0x0C..0x87 */
    uint32_t  eventSubtype;         /* 0x88..0x8B: 32 (Stage Manager Gesture) */
    uint8_t   pad2[28];             /* 0x8C..0xA7 */
    float     stagePressure;        /* 0xA8..0xAB: Float value [0.0 .. 1.0] */
    uint8_t   pad3[84];             /* 0xAC..0xFF */
} SLSStagePressureEventRecord;
#pragma pack(pop)
```

---

## 5. Atomic Batching via `SLSTransaction`

WindowServer avoids individual per-window IPC overhead by batching state mutations through `SLSTransaction`.

```
Client Process (OmniBlack / WindowManager.app)
  │
  ├─► SLSTransactionCreate(cid) -> CFTypeRef transaction
  ├─► SLSTransactionSetWindowTransform(tx, wid, flags, reserved, &matrix)
  ├─► SLSTransactionOrderWindow(tx, wid, mode, relWid)
  ├─► SLSTransactionSetSpaceTransform(tx, spaceID, type, &matrix)
  ├─► SLSTransactionSetManagedDisplayCurrentSpace(tx, displayUUID, spaceID)
  │
  └─► SLSTransactionCommit(tx, synchronous)
        │
        │ Mach MIG 30429 (_XTransactionCommitAsync) or 30430 (_XTransactionCommitSync)
        │ OOL Memory Descriptor: Contiguous Serialized Opcode Command Stream
        ▼
WindowServer (PID 414 / 621)
  │
  ├─► Demuxer: CGXServices_server_routine (30000..30647)
  ├─► Routine: __XTransactionCommitAsync / __XTransactionCommitSync
  ├─► Caller Validation: Checks audit_token_t for Bit 25 (Universal Owner)
  ├─► Unmarshalling: Iterates opcode stream sequentially via PKGTransactionCommit
  │
  ▼
Hardware VBlank Boundary (60Hz / 120Hz ProMotion)
  │
  ├─► Evaluates composite transformation: T_screen = T_space * T_window
  ├─► Re-projects all participating surfaces within single Metal render pass
  └─► Hardware scanout swap (Zero tearing, zero intermediate state presentation)
```

### 5.1 The Resting Transform Invariant
Under WindowServer's **Absolute Screen-to-Surface Semantics**, the transformation matrix maps global screen coordinates $(x_s, y_s)$ to surface pixels $(u, v)$:
$$u = x_s - fx, \quad v = y_s - fy$$

Therefore, for any window at nominal origin $(fx, fy)$, the resting matrix is strictly:
$$\mathbf{M}_{\text{resting}} = \begin{bmatrix} 1 & 0 & 0 \\ 0 & 1 & 0 \\ -fx & -fy & 1 \end{bmatrix} \ne \mathbf{I}$$

**Critical Hazard**: Passing Identity ($\mathbf{I}$) causes WindowServer to map $(fx, fy)$ to $(fx, fy)$, displacing the surface by $(fx, fy)$ and visually throwing the window off-screen!

---

## 6. External Compositor Boundary Enforcement

OmniBlack interfaces with SkyLight strictly out-of-process:
1. Allocates an independent connection via `CGSNewConnection()`.
2. Binds to `SLSSpaceWindowManager` using restricted entitlement `com.apple.private.skylight.windowmanager`.
3. Dispatches layout geometries atomically via `SLSTransactionCommitAsync` (30429).
4. No application injection, code hooking, or memory patching is ever executed.
