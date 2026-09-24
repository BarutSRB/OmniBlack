/*
 * mach_interposer.c
 * Dynamic library interposer for tracing client Mach IPC messages sent to WindowServer.
 * Uses DYLD_INTERPOSE to intercept mach_msg / mach_msg_overwrite.
 */

#define _GNU_SOURCE
#include <stdio.h>
#include <stdint.h>
#include <mach/mach.h>
#include <mach/message.h>

#define DYLD_INTERPOSE(_replacement,_replacee) \
   __attribute__((used)) static struct{ const void* replacement; const void* replacee; } _interpose_##_replacee \
   __attribute__ ((section ("__DATA,__interpose"))) = { (const void*)(unsigned long)&_replacement, (const void*)(unsigned long)&_replacee };

mach_msg_return_t my_mach_msg(
    mach_msg_header_t *msg,
    mach_msg_option_t option,
    mach_msg_size_t send_size,
    mach_msg_size_t rcv_size,
    mach_port_name_t rcv_name,
    mach_msg_timeout_t timeout,
    mach_port_name_t notify)
{
    if (msg != NULL && (option & MACH_SEND_MSG)) {
        mach_msg_id_t id = msg->msgh_id;
        if ((id >= 30000 && id <= 30648) || (id >= 96500 && id <= 96551)) {
            fprintf(stderr, "[MACH_INTERPOSE] Send MsgID: %d | Size: %u | RemotePort: 0x%x\n",
                    id, send_size, msg->msgh_remote_port);
        }
    }
    
    mach_msg_return_t kr = mach_msg(msg, option, send_size, rcv_size, rcv_name, timeout, notify);
    
    if (msg != NULL && (option & MACH_RCV_MSG) && kr == MACH_MSG_SUCCESS) {
        mach_msg_id_t id = msg->msgh_id;
        if (id >= 30000 && id <= 30700) {
            fprintf(stderr, "[MACH_INTERPOSE] Rcvd Reply MsgID: %d | Size: %u\n", id, msg->msgh_size);
        }
    }
    return kr;
}

DYLD_INTERPOSE(my_mach_msg, mach_msg);
