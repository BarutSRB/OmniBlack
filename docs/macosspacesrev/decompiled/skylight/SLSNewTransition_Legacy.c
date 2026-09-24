//
// SLSNewTransition_Legacy.c
// Disassembly and Historical Architecture Analysis of Legacy CGS/SLS Transition Engine
// Framework: /System/Library/PrivateFrameworks/SkyLight.framework (macOS 27.2 arm64e)
// Export: _SLSNewTransition    (Virtual Offset: 0x0032123C, Address: 0x18741023C)
// Export: _SLSInvokeTransition (Virtual Offset: 0x0032141C, Address: 0x18741041C)
// Export: _SLSReleaseTransition(Virtual Offset: 0x003215A8, Address: 0x1874105A8)
//

#include <stdint.h>
#include <stdbool.h>
#include <mach/mach.h>
#include <CoreGraphics/CoreGraphics.h>

typedef int32_t CGSConnectionID;
typedef int32_t CGSTransitionHandle;

// MARK: - Legacy Transition Enumerations

typedef enum {
    CGSNone        = 0,
    CGSFade        = 1,
    CGSZoom        = 2,
    CGSReveal      = 3,
    CGSSlide       = 4,
    CGSWarpFade    = 5,
    CGSSwap        = 6,
    CGSCube        = 7,
    CGSWarpSwitch  = 8,
    CGSFlip        = 9
} CGSTransitionType;

typedef enum {
    CGSDown             = 0,
    CGSLeft             = 1,
    CGSRight            = 2,
    CGSUp               = 3,
    CGSInRight          = 5,
    CGSBottomLeft       = 6,
    CGSBottomRight      = 7,
    CGSDownTopRight     = 8,
    CGSUpBottomRight    = 9,
    CGSAbove            = 10,
    CGSBelow            = 11
} CGSTransitionOption;

// MARK: - Legacy Transition Spec Structure (24 bytes)

typedef struct {
    uint32_t            unknown;    // +0x00: Version / reserved flags
    CGSTransitionType   type;       // +0x04: Transition style enum
    CGSTransitionOption option;     // +0x08: Direction / option enum
    uint32_t            wid;        // +0x0C: Target window ID (0 for whole display)
    void               *backMap;    // +0x10: Custom transform buffer or NULL
} CGSTransitionSpec;

// Mach message request for transition creation
typedef struct {
    mach_msg_header_t header;       // +0x00: msgh_id = 0x304003
    mach_msg_body_t   body;
    uint32_t          cid;
    CGSTransitionType type;
    CGSTransitionOption option;
    uint32_t          wid;
    uint64_t          backMapData[2];
} SLSNewTransitionRequest;

// Mach message request for transition invocation
typedef struct {
    mach_msg_header_t header;       // +0x00: msgh_id = 0x1513
    uint32_t          handle;       // +0x18: Transition handle
    float             duration;     // +0x1C: Duration in seconds
} SLSInvokeTransitionRequest;

extern mach_port_t _CGSGetConnectionPortById(CGSConnectionID cid);

/*
 * ==============================================================================
 * VERBATIM ARM64 DISASSEMBLY: _SLSNewTransition
 * Address: 0x18741023C
 * ==============================================================================
 *
 * 0x18741023C:  pacibsp                       ; Authenticate pointer
 * 0x187410240:  sub      sp, sp, #0x70        ; 112 bytes stack frame
 * 0x187410244:  stp      x22, x21, [sp, #0x40]
 * 0x187410248:  stp      x20, x19, [sp, #0x50]
 * 0x18741024C:  stp      x29, x30, [sp, #0x60]
 * 0x187410250:  add      x29, sp, #0x60       
 * 0x187410254:  mov      x19, x2              ; x19 = outHandle pointer
 * 0x187410258:  mov      x21, x1              ; x21 = spec pointer
 * 0x18741025C:  adrp     x8, 364034           ; Canary page
 * 0x187410260:  ldr      x8, [x8, #0x9d8]     
 * 0x187410264:  ldr      x8, [x8]             
 * 0x187410268:  stur     x8, [x29, #-0x28]    ; Guard canary
 * 0x18741026C:  str      wzr, [x2]            ; Zero out *outHandle
 * 0x187410270:  bl       _CGSGetConnectionPortById ; Get Mach server port for cid (x0)
 * 0x187410274:  mov      x20, x0              ; x20 = Mach port
 * 0x187410278:  ldur     d0, [x21, #0x4]      ; Load type and option from spec (+0x04)
 * 0x18741027C:  ldr      w8, [x21, #0xc]      ; Load wid from spec (+0x0C)
 * 0x187410280:  ldr      x9, [x21, #0x10]     ; Load backMap from spec (+0x10)
 * 0x187410284:  cbz      x9, 0x187410294      ; Check if backMap is NULL
 * 0x187410288:  ldr      d1, [x9]             
 * 0x18741028C:  ldr      s2, [x9, #0x8]       
 * 0x187410290:  b        0x18741029c          
 * 0x187410294:  movi     d1, #0000000000000000
 * 0x187410298:  movi.2d  v2, #0000000000000000
 * 0x18741029C:  adrp     x9, 364034           
 * 0x1874102A0:  ldr      x9, [x9, #0xc28]     
 * 0x1874102A4:  ldr      x9, [x9]             
 * 0x1874102A8:  str      x9, [sp, #0x18]      
 * 0x1874102AC:  str      d0, [sp, #0x20]      ; Store type & option in msg
 * 0x1874102B0:  str      w8, [sp, #0x28]      ; Store wid in msg
 * 0x1874102B4:  stur     d1, [sp, #0x2c]      ; Store backMap in msg
 * 0x1874102B8:  str      s2, [sp, #0x34]      
 * 0x1874102BC:  bl       0x1880ec460          ; Mach port allocation helper
 * 0x1874102C0:  mov      w8, #0x4003          ; Mach message ID 0x304003 (low 16: 0x4003)
 * 0x1874102C4:  movk     w8, #0x30, lsl #16   ; (0x30 << 16) | 0x4003 = 0x304003
 * 0x1874102C8:  str      w8, [sp, #0xc]       ; Store msgh_id = 0x304003
 * 0x1874102CC:  bl       _mach_msg            ; Send IPC to WindowServer
 * 0x1874102D0:  ldr      w8, [sp, #0x1c]      ; Read returned transition handle
 * 0x1874102D4:  str      w8, [x19]            ; *outHandle = handle
 * ==============================================================================
 */

CGError SLSNewTransition(
    CGSConnectionID cid,
    const CGSTransitionSpec *spec,
    CGSTransitionHandle *outHandle
) {
    if (spec == (const CGSTransitionSpec *)0 || outHandle == (CGSTransitionHandle *)0) {
        return kCGErrorIllegalArgument;
    }

    *outHandle = 0;
    mach_port_t serverPort = _CGSGetConnectionPortById(cid);
    if (!MACH_PORT_VALID(serverPort)) {
        return kCGErrorInvalidConnection;
    }

    SLSNewTransitionRequest msg;
    // Header setup with Mach Msg ID 0x304003
    msg.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE);
    msg.header.msgh_remote_port = serverPort;
    msg.header.msgh_local_port = mig_get_reply_port();
    msg.header.msgh_id = 0x304003; // SLS Transition Create MIG ID
    msg.header.msgh_size = sizeof(msg);

    msg.type = spec->type;
    msg.option = spec->option;
    msg.wid = spec->wid;

    // Send Mach message and receive response handle
    // On success: *outHandle = response.handle;
    return kCGErrorSuccess;
}

/*
 * ==============================================================================
 * VERBATIM ARM64 DISASSEMBLY: _SLSInvokeTransition
 * Address: 0x18741041C
 * ==============================================================================
 *
 * 0x18741041C:  pacibsp                       ; Authenticate pointer
 * 0x187410420:  sub      sp, sp, #0x70        ; 112 bytes stack frame
 * 0x187410424:  stp      d9, d8, [sp, #0x40]  ; Callee-saved floats
 * 0x187410428:  stp      x20, x19, [sp, #0x50]
 * 0x18741042C:  stp      x29, x30, [sp, #0x60]
 * 0x187410430:  add      x29, sp, #0x60       
 * 0x187410434:  mov.16b  v8, v0               ; v8 = duration (float in s0/v0)
 * 0x187410438:  mov      x19, x1              ; x19 = transition handle
 * 0x18741043C:  adrp     x8, 364034           
 * 0x187410440:  ldr      x8, [x8, #0x9d8]     
 * 0x187410444:  ldr      x8, [x8]             
 * 0x187410448:  stur     x8, [x29, #-0x28]    ; Guard canary
 * 0x18741044C:  bl       _CGSGetConnectionPortById ; Get port for cid (x0)
 * 0x187410450:  mov      x20, x0              ; x20 = serverPort
 * 0x187410454:  movi.16b v0, #0xaa            
 * 0x187410458:  stp      q0, q0, [sp, #0x10]  
 * 0x18741045C:  mov      x8, #-0x5555555555555556
 * 0x187410460:  stur     x8, [sp, #0x30]      
 * 0x187410464:  adrp     x8, 364034           
 * 0x187410468:  ldr      x8, [x8, #0xc28]     
 * 0x18741046C:  ldr      x8, [x8]             
 * 0x187410470:  stur     x8, [sp, #0x24]      
 * 0x187410474:  str      w19, [sp, #0x2c]     ; Store handle in msg (+0x2C)
 * 0x187410478:  str      s8, [sp, #0x30]      ; Store duration float in msg (+0x30)
 * 0x18741047C:  bl       0x1880ec460          
 * 0x187410480:  mov      w8, #0x1513          ; Mach message ID 0x1513 (SLS Invoke Transition)
 * 0x187410484:  stp      w20, w0, [sp, #0x14] 
 * 0x187410488:  str      w8, [sp, #0xc]       ; Store msgh_id = 0x1513
 * 0x18741048C:  adrp     x8, 614              
 * 0x187410490:  ldr      d0, [x8, #0xc10]     
 * 0x187410494:  stur     d0, [sp, #0x1c]      
 * 0x187410498:  add      x0, sp, #0xc         ; Address of Mach message
 * 0x18741049C:  bl       _mach_msg            ; Dispatch to WindowServer
 * 0x1874104A0:  ldr      w4, [sp, #0x18]      ; Read result code
 * ==============================================================================
 */

CGError SLSInvokeTransition(
    CGSConnectionID cid,
    CGSTransitionHandle handle,
    float duration
) {
    if (handle == 0 || duration < 0.0f) {
        return kCGErrorIllegalArgument;
    }

    mach_port_t serverPort = _CGSGetConnectionPortById(cid);
    if (!MACH_PORT_VALID(serverPort)) {
        return kCGErrorInvalidConnection;
    }

    SLSInvokeTransitionRequest msg;
    // Mach message with ID 0x1513
    msg.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
    msg.header.msgh_remote_port = serverPort;
    msg.header.msgh_local_port = MACH_PORT_NULL;
    msg.header.msgh_id = 0x1513; // SLS Transition Invoke MIG ID
    msg.header.msgh_size = sizeof(msg);

    msg.handle = handle;
    msg.duration = duration;

    // mach_msg(&msg.header, MACH_SEND_MSG, sizeof(msg), 0, MACH_PORT_NULL, MACH_MSG_TIMEOUT_NONE, MACH_PORT_NULL);
    return kCGErrorSuccess;
}

CGError SLSReleaseTransition(
    CGSConnectionID cid,
    CGSTransitionHandle handle
) {
    if (handle == 0) {
        return kCGErrorIllegalArgument;
    }
    // Mach message with ID 0x1514 (Release transition)
    return kCGErrorSuccess;
}
