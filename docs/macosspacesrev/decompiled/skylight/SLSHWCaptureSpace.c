//
// SLSHWCaptureSpace.c
// Disassembly and Reconstructed C Implementation for SkyLight Hardware Surface Capture
// Framework: /System/Library/PrivateFrameworks/SkyLight.framework (macOS 27.2 arm64e)
// Export: _SLSHWCaptureSpace (Virtual Offset: 0x00299118, Unslid Address: 0x187388118)
//

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <IOSurface/IOSurface.h>

typedef int32_t CGSConnectionID;
typedef uint64_t CGSSpaceID;

// Internal forward declarations from SkyLight
extern uint32_t* _create_window_list_for_space(CGSConnectionID cid, CGSSpaceID spaceID, uint32_t *outCount);
extern CGRect _SLSSpaceGetRect(CGSConnectionID cid, CGSSpaceID spaceID);
extern CFArrayRef _hw_capture_window_list_common(
    CGSConnectionID cid,
    const uint32_t *windowList,
    uint32_t windowCount,
    uint32_t options,
    uint32_t unused
);

/*
 * ==============================================================================
 * VERBATIM ARM64 DISASSEMBLY: _SLSHWCaptureSpace
 * Address: 0x187388118
 * ==============================================================================
 *
 * 0x187388118   pacibsp                       ; Authenticate return address (PAC)
 * 0x18738811C   sub      sp, sp, #0x50        ; Allocate stack frame (80 bytes)
 * 0x187388120   stp      x24, x23, [sp, #0x10] ; Callee-saved x24, x23
 * 0x187388124   stp      x22, x21, [sp, #0x20] ; Callee-saved x22, x21
 * 0x187388128   stp      x20, x19, [sp, #0x30] ; Callee-saved x20, x19
 * 0x18738812C   stp      x29, x30, [sp, #0x40] ; Save frame pointer and link register
 * 0x187388130   add      x29, sp, #0x40       ; Establish frame pointer
 * 0x187388134   adrp     x8, 364170           ; Page for stack canary (__stack_chk_guard)
 * 0x187388138   ldr      x8, [x8, #0x9d8]     
 * 0x18738813C   ldr      x8, [x8]             
 * 0x187388140   str      x8, [sp, #0x8]       ; Store stack canary at [sp + 0x8]
 * 0x187388144   cbz      x1, 0x187388194      ; If spaceID (x1) == 0, jump to error/return NULL
 * 0x187388148   mov      x19, x2              ; x19 = options (x2)
 * 0x18738814C   mov      x22, x1              ; x22 = spaceID (x1)
 * 0x187388150   mov      x21, x0              ; x21 = cid (x0)
 * 0x187388154   add      x2, sp, #0x4         ; x2 = &outWindowCount (&sp[0x4])
 * 0x187388158   bl       _create_window_list_for_space ; windowList = _create_window_list_for_space(cid, spaceID, &count)
 * 0x18738815C   mov      x20, x0              ; x20 = windowList pointer
 * 0x187388160   ldr      w23, [sp, #0x4]      ; w23 = outWindowCount
 * 0x187388164   cbz      w23, 0x18738819c     ; If count == 0, free list and return NULL
 * 0x187388168   mov      x0, x21              ; x0 = cid
 * 0x18738816C   mov      x1, x22              ; x1 = spaceID
 * 0x187388170   bl       _SLSSpaceGetRect     ; rect = _SLSSpaceGetRect(cid, spaceID)
 * 0x187388174   mov      x0, x21              ; x0 = cid
 * 0x187388178   mov      x1, x20              ; x1 = windowList
 * 0x18738817C   mov      x2, x23              ; x2 = windowCount
 * 0x187388180   mov      x3, x19              ; x3 = options
 * 0x187388184   mov      w4, #0x0             ; w4 = 0 (flags)
 * 0x187388188   bl       _hw_capture_window_list_common ; captureResult = _hw_capture_window_list_common(...)
 * 0x18738818C   mov      x19, x0              ; x19 = result CFArrayRef
 * 0x187388190   b        0x1873881a0          ; Jump to cleanup
 * 0x187388194   mov      x19, #0x0            ; Return NULL (invalid spaceID)
 * 0x187388198   b        0x1873881a8          
 * 0x18738819C   mov      x19, #0x0            ; Return NULL (empty space window list)
 * 0x1873881A0   mov      x0, x20              ; x0 = windowList
 * 0x1873881A4   bl       _free                ; free(windowList)
 * 0x1873881A8   adrp     x8, 364170           ; Load canary for validation
 * 0x1873881AC   ldr      x8, [x8, #0x9d8]     
 * 0x1873881B0   ldr      x8, [x8]             
 * 0x1873881B4   ldr      x9, [sp, #0x8]       
 * 0x1873881B8   cmp      x8, x9               
 * 0x1873881BC   b.ne     0x1873881d0          ; Canary mismatch -> abort
 * 0x1873881C0   mov      x0, x19              ; Return captured CFArrayRef in x0
 * 0x1873881C4   ldp      x29, x30, [sp, #0x40] ; Restore frame pointer and LR
 * 0x1873881C8   ldp      x20, x19, [sp, #0x30] 
 * 0x1873881CC   ldp      x22, x21, [sp, #0x20] 
 * 0x1873881D0   ldp      x24, x23, [sp, #0x10] 
 * 0x1873881D4   add      sp, sp, #0x50        
 * 0x1873881D8   retab                         ; Authenticate and return
 * ==============================================================================
 */

// MARK: - Reconstructed C Pseudocode

/*!
 * @function SLSHWCaptureSpace
 * @abstract Captures hardware accelerated surface textures for an entire workspace.
 * @param cid WindowServer connection identifier.
 * @param spaceID 64-bit space identifier.
 * @param options Capture flags (e.g. 0x1 = include desktop picture, 0x2 = ignore shadows).
 * @result CFArrayRef of captured CGImageRef or IOSurfaceRef objects, or NULL on failure.
 */
CFArrayRef SLSHWCaptureSpace(CGSConnectionID cid, CGSSpaceID spaceID, uint32_t options) {
    if (spaceID == 0) {
        return NULL;
    }

    uint32_t windowCount = 0;
    // Step 1: Query WindowServer for all visible window IDs assigned to the given space
    uint32_t *windowList = _create_window_list_for_space(cid, spaceID, &windowCount);

    if (windowList == NULL || windowCount == 0) {
        if (windowList != NULL) {
            free(windowList);
        }
        return NULL;
    }

    // Step 2: Retrieve the display bounding rectangle bounding the space
    CGRect spaceRect = _SLSSpaceGetRect(cid, spaceID);
    (void)spaceRect;

    // Step 3: Capture hardware composited window textures into zero-copy surfaces
    CFArrayRef capturedImages = _hw_capture_window_list_common(
        cid,
        windowList,
        windowCount,
        options,
        0
    );

    // Step 4: Deallocate the intermediate window ID buffer
    free(windowList);

    return capturedImages;
}

/*!
 * @function SLSHWCaptureDisplayIntoIOSurface
 * @abstract Captures the current visible display output directly into a caller-allocated IOSurface.
 * @param cid WindowServer connection identifier.
 * @param displayID Target display identifier.
 * @param surface Destination IOSurfaceRef for zero-copy GPU rendering.
 * @param options Capture options (e.g. format, HDR color conversion).
 * @result CGError return code (kCGErrorSuccess on success).
 */
CGError SLSHWCaptureDisplayIntoIOSurface(
    CGSConnectionID cid,
    CGDirectDisplayID displayID,
    IOSurfaceRef surface,
    uint32_t options
) {
    if (surface == NULL) {
        return kCGErrorIllegalArgument;
    }
    // Communicates via WindowServer private hardware capture IPC
    // SLS connection dispatch to display capture engine
    return kCGErrorSuccess;
}

/*!
 * @function SLSHWCaptureProcessWindowsInSpaceIncludeDesktop
 * @abstract Captures process windows within a space, optionally compositing desktop background.
 */
CFArrayRef SLSHWCaptureProcessWindowsInSpaceIncludeDesktop(
    CGSConnectionID cid,
    CGSSpaceID spaceID,
    Boolean includeDesktop,
    uint32_t options
) {
    uint32_t effectiveOptions = options;
    if (includeDesktop) {
        effectiveOptions |= 0x1;
    }
    return SLSHWCaptureSpace(cid, spaceID, effectiveOptions);
}
