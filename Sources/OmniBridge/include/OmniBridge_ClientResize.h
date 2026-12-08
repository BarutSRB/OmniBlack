#ifndef OMNIBRIDGE_CLIENT_RESIZE_H
#define OMNIBRIDGE_CLIENT_RESIZE_H

#include <stdint.h>
#include <stdbool.h>
#include <mach/mach.h>
#include <mach/message.h>
#include <mach/ndr.h>
#include <CoreGraphics/CoreGraphics.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Resolves the target application's Mach Accessibility server port ("com.apple.axserver")
 * using restricted Mach bootstrap lookup (bootstrap_look_up2 / bootstrap_look_up).
 *
 * @param target_pid Target process ID.
 * @param out_port Pointer to receive the Mach port send right.
 * @return KERN_SUCCESS on success, or a Mach kernel error code.
 */
kern_return_t OmniBridge_LookupClientAXPort(pid_t target_pid, mach_port_t *out_port);

/**
 * Constructs and dispatches a raw Mach message conforming to _AXXMIGAccessibilityClientDefs_subsystem
 * (Routine 860005: _XSetAttributeValue for "AXSize") to command the client application
 * to reflow its internal view hierarchy and reallocate its backing surface at 1:1 crisp dimensions.
 *
 * Completely bypasses public HIServices / public Accessibility mutation APIs.
 *
 * @param ax_port Target application's Mach "com.apple.axserver" port (or MACH_PORT_NULL to auto-lookup).
 * @param target_pid Target process ID.
 * @param window_id Target WindowServer window ID.
 * @param width Requested width in points.
 * @param height Requested height in points.
 * @param timeout_ms Timeout in milliseconds. If 0, operates in non-blocking async fire-and-forget mode.
 * @return KERN_SUCCESS on success, or a Mach / AX error code.
 */
kern_return_t OmniBridge_SendClientResizeMachMsg(
    mach_port_t ax_port,
    pid_t target_pid,
    uint32_t window_id,
    double width,
    double height,
    uint32_t timeout_ms
);

/**
 * Resolves the genuine accessibility element token for a target window ID in a target process.
 *
 * @param target_pid Target process ID.
 * @param window_id Target WindowServer window ID.
 * @param out_element_type Pointer to receive the 4-byte element type (e.g. 'coco' = 0x636f636f).
 * @param out_token_bytes Buffer of at least 8 bytes to receive the resolved element token.
 * @param out_token_len Pointer to receive the token length (typically 8).
 * @return KERN_SUCCESS if matched, or KERN_FAILURE / KERN_INVALID_ARGUMENT.
 */
kern_return_t OmniBridge_ResolveWindowElementToken(
    pid_t target_pid,
    uint32_t window_id,
    uint32_t *out_element_type,
    uint8_t *out_token_bytes,
    uint32_t *out_token_len
);

#ifdef __cplusplus
}
#endif

#endif /* OMNIBRIDGE_CLIENT_RESIZE_H */
