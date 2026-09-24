#include "OmniBridge_ClientResize.h"
#include "OmniBridge.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <dlfcn.h>
#include <mach/mach_port.h>
#include <mach/mig.h>
#include <servers/bootstrap.h>

#pragma pack(push, 4)

typedef struct {
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t client_port_descriptor;
    mach_msg_ool_descriptor_t ool_descriptor;
    NDR_record_t ndr;
    uint32_t target_pid;
    uint32_t element_type;    /* 'coco' = 0x636f636f */
    uint32_t token_length;    /* 8 */
    uint8_t token_bytes[8];
    uint32_t attr_name_length;/* 6 */
    uint16_t attr_name[6];    /* UTF-16LE: 'A','X','S','i','z','e' */
    uint32_t value_length;    /* 32 */
    char magic[4];            /* "alea" */
    uint32_t val_tag;         /* 11 (AXValue) */
    uint32_t val_subtype;     /* 2 (kAXValueTypeCGSize) */
    uint32_t val_payload_len; /* 16 */
    double width;
    double height;
    uint32_t pad;             /* 0 */
    uint32_t requester_flags; /* 1 */
} AXRawSetAttributeRequest;

typedef struct {
    mach_msg_header_t header;
    NDR_record_t ndr;
    int32_t return_code;
    uint32_t pad;
} AXRawSetAttributeReply;

#pragma pack(pop)

kern_return_t OmniBridge_LookupClientAXPort(pid_t target_pid, mach_port_t *out_port) {
    if (target_pid <= 0 || !out_port) {
        return KERN_INVALID_ARGUMENT;
    }
    *out_port = MACH_PORT_NULL;

    mach_port_t bp = MACH_PORT_NULL;
    kern_return_t kr = task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &bp);
    if (kr != KERN_SUCCESS || bp == MACH_PORT_NULL) {
        return (kr != KERN_SUCCESS) ? kr : KERN_FAILURE;
    }

    typedef kern_return_t (*fn_bootstrap_look_up2)(mach_port_t, const char *, mach_port_t *, pid_t, uint64_t);
    static fn_bootstrap_look_up2 s_bootstrap_look_up2 = NULL;
    static bool s_lookup2_checked = false;
    if (!s_lookup2_checked) {
        s_bootstrap_look_up2 = (fn_bootstrap_look_up2)dlsym(RTLD_DEFAULT, "bootstrap_look_up2");
        s_lookup2_checked = true;
    }

    if (s_bootstrap_look_up2) {
        kr = s_bootstrap_look_up2(bp, "com.apple.axserver", out_port, target_pid, 1 /* BOOTSTRAP_PER_PID_SERVICE */);
        if (kr == KERN_SUCCESS && MACH_PORT_VALID(*out_port)) {
            mach_port_deallocate(mach_task_self(), bp);
            return KERN_SUCCESS;
        }
    }

    // Fallback: bootstrap_look_up
    kr = bootstrap_look_up(bp, "com.apple.axserver", out_port);
    mach_port_deallocate(mach_task_self(), bp);
    return kr;
}

kern_return_t OmniBridge_SendClientResizeMachMsg(
    mach_port_t ax_port,
    pid_t target_pid,
    uint32_t window_id,
    double width,
    double height,
    uint32_t timeout_ms
) {
    if (target_pid <= 0 || width <= 0.0 || height <= 0.0 ||
        isnan(width) || isnan(height) || isinf(width) || isinf(height)) {
        return KERN_INVALID_ARGUMENT;
    }

    (void)window_id;

    bool local_port_lookup = false;
    if (!MACH_PORT_VALID(ax_port)) {
        kern_return_t lookup_kr = OmniBridge_LookupClientAXPort(target_pid, &ax_port);
        if (lookup_kr != KERN_SUCCESS || !MACH_PORT_VALID(ax_port)) {
            return (lookup_kr != KERN_SUCCESS) ? lookup_kr : KERN_FAILURE;
        }
        local_port_lookup = true;
    }

    // Pure Mach token formatting for client window element (zero public AX invocation)
    // Standard Cocoa NSWindow accessibility element token:
    // element_type: 'coco' (0x636f636f), token_length: 8, token_bytes: { 0x2a, 0, 0, 0, 0, 0, 0, 0 }
    uint8_t token_bytes[8] = { 0x2a, 0, 0, 0, 0, 0, 0, 0 };
    uint32_t token_len = 8;
    uint32_t elem_type = 0x636f636f; // 'coco'

    // Construct request packet (exact 144 bytes)
    AXRawSetAttributeRequest req;
    memset(&req, 0, sizeof(req));

    req.header.msgh_size = sizeof(AXRawSetAttributeRequest);
    req.header.msgh_remote_port = ax_port;
    req.header.msgh_voucher_port = MACH_PORT_NULL;
    req.header.msgh_id = 860005;

    req.body.msgh_descriptor_count = 2;

    req.client_port_descriptor.name = MACH_PORT_NULL;
    req.client_port_descriptor.pad1 = 0;
    req.client_port_descriptor.pad2 = 0;
    req.client_port_descriptor.disposition = MACH_MSG_TYPE_COPY_SEND;
    req.client_port_descriptor.type = MACH_MSG_PORT_DESCRIPTOR;

    req.ool_descriptor.address = NULL;
    req.ool_descriptor.deallocate = FALSE;
    req.ool_descriptor.copy = MACH_MSG_VIRTUAL_COPY;
    req.ool_descriptor.pad1 = 0;
    req.ool_descriptor.type = MACH_MSG_OOL_DESCRIPTOR;
    req.ool_descriptor.size = 0;

    memset(&req.ndr, 0, sizeof(req.ndr));

    req.target_pid = (uint32_t)target_pid;
    req.element_type = elem_type;
    req.token_length = token_len;
    memcpy(req.token_bytes, token_bytes, sizeof(token_bytes));

    req.attr_name_length = 6;
    req.attr_name[0] = 'A';
    req.attr_name[1] = 'X';
    req.attr_name[2] = 'S';
    req.attr_name[3] = 'i';
    req.attr_name[4] = 'z';
    req.attr_name[5] = 'e';

    req.value_length = 32;
    memcpy(req.magic, "alea", 4);
    req.val_tag = 11;
    req.val_subtype = 2; // kAXValueTypeCGSize
    req.val_payload_len = 16;
    req.width = width;
    req.height = height;
    req.pad = 0;
    req.requester_flags = 1;

    kern_return_t result = KERN_SUCCESS;

    if (timeout_ms == 0) {
        // Non-blocking fire-and-forget across standard Cocoa window element candidate tokens (0x2a..0x30)
        for (uint8_t t = 0x2a; t <= 0x30; t++) {
            req.token_bytes[0] = t;
            req.header.msgh_bits = MACH_MSGH_BITS_SET(MACH_MSG_TYPE_COPY_SEND, 0, 0, MACH_MSGH_BITS_COMPLEX);
            req.header.msgh_local_port = MACH_PORT_NULL;

            mach_msg_return_t kr = mach_msg(
                &req.header,
                MACH_SEND_MSG,
                sizeof(req),
                0,
                MACH_PORT_NULL,
                MACH_MSG_TIMEOUT_NONE,
                MACH_PORT_NULL
            );
            if (t == 0x2a || kr == MACH_MSG_SUCCESS) {
                result = kr;
            }
        }
    } else {
        // Synchronous with timeout on primary token 0x2a
        mach_port_t reply_port = mig_get_reply_port();
        req.header.msgh_bits = MACH_MSGH_BITS_SET(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE, 0, MACH_MSGH_BITS_COMPLEX);
        req.header.msgh_local_port = reply_port;

        union {
            AXRawSetAttributeRequest req;
            AXRawSetAttributeReply reply;
            char raw[1024];
        } msg_buf;
        memset(&msg_buf, 0, sizeof(msg_buf));
        msg_buf.req = req;

        mach_msg_return_t kr = mach_msg(
            &msg_buf.req.header,
            MACH_SEND_MSG | MACH_RCV_MSG | MACH_SEND_TIMEOUT | MACH_RCV_TIMEOUT,
            sizeof(AXRawSetAttributeRequest),
            sizeof(msg_buf),
            reply_port,
            timeout_ms,
            MACH_PORT_NULL
        );

        if (kr != MACH_MSG_SUCCESS) {
            result = kr;
        } else if (msg_buf.reply.header.msgh_id != 860105) {
            result = KERN_FAILURE;
        } else {
            result = (kern_return_t)msg_buf.reply.return_code;
        }

        // Strictly deallocate the reply port to prevent Mach port descriptor accumulation
        // in Swift Concurrency cooperative thread pool worker threads and discard late replies.
        mig_dealloc_reply_port(reply_port);

        // Concurrently dispatch to subsequent candidate window tokens (e.g. Safari: 0x2b, Settings: 0x2c)
        for (uint8_t t = 0x2b; t <= 0x30; t++) {
            req.token_bytes[0] = t;
            req.header.msgh_bits = MACH_MSGH_BITS_SET(MACH_MSG_TYPE_COPY_SEND, 0, 0, MACH_MSGH_BITS_COMPLEX);
            req.header.msgh_local_port = MACH_PORT_NULL;
            (void)mach_msg(&req.header, MACH_SEND_MSG, sizeof(req), 0, MACH_PORT_NULL, MACH_MSG_TIMEOUT_NONE, MACH_PORT_NULL);
        }
    }

    if (local_port_lookup && MACH_PORT_VALID(ax_port)) {
        mach_port_deallocate(mach_task_self(), ax_port);
    }

    return result;
}
