/*
 * mach_interposer.c
 * Dynamic library interposer for mach_msg and Mach IPC monitoring.
 * Intercepts Mach messages for WindowServer and Dock subsystems with sub-microsecond latency.
 */

#define _GNU_SOURCE
#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>
#include <mach/mach.h>
#include <mach/message.h>

#define DYLD_INTERPOSE(_replacement,_replacee) \
   __attribute__((used)) static struct{ const void* replacement; const void* replacee; } _interpose_##_replacee \
   __attribute__ ((section ("__DATA,__interpose"))) = { (const void*)(unsigned long)&_replacement, (const void*)(unsigned long)&_replacee };

static inline const char *decode_mig_routine_name(mach_msg_id_t id) {
    switch (id) {
        case 29000: return "Rendezvous:GetServerVersion";
        case 29001: return "Rendezvous:CreateSession";
        case 29010: return "Rendezvous:GetSessionPort";
        case 29041: return "Rendezvous:GetServerPID";
        case 30000: return "Services:EventPing";
        case 30001: return "Services:SetUniversalOwner";
        case 30002: return "Services:SetOtherUniversalConnection";
        case 30005: return "Services:TerminateWindow";
        case 30006: return "Services:MoveWindow";
        case 30010: return "Services:OrderWindow";
        case 30012: return "Services:SetWindowLevel";
        case 30013: return "Services:GetWindowLevel";
        case 30014: return "Services:FindWindow";
        case 30033: return "Services:SetWindowTransform";
        case 30034: return "Services:GetWindowTransform";
        case 30310: return "Services:TransactionCommit (Batch)";
        case 30324: return "Services:CopySpaces";
        case 30328: return "Services:SpaceCreate";
        case 30359: return "Services:ManagedDisplaySetCurrentSpace";
        case 30374: return "Services:MoveWindowsToManagedSpace";
        case 30429: return "Services:TransactionCommitAsync";
        case 30430: return "Services:TransactionCommitSync";
        case 30530: return "Services:TransactionCommitSync Reply";
        case 30645: return "Services:WindowRegisterForSystemGestures";
        case 32000: return "WindowServer:NewConnectionPort";
        case 32001: return "WindowServer:ConnectionGetPIDAndVersion";
        case 32012: return "WindowServer:SetSymbolicHotKeyValue";
        case 32028: return "WindowServer:PlaceTap";
        case 32041: return "WindowServer:CopyWindowDescriptionList";
        case 32063: return "WindowServer:GetWindowServerTimebase";
        case 33000: return "ServicesRelocated:InitializeGamma";
        case 33011: return "ServicesRelocated:SetDisplayBrightness";
        case 33023: return "ServicesRelocated:DisplayGetRefreshTiming";
        case 34001: return "ServerRelocated:GetDisplayTransferByTable";
        case 34005: return "ServerRelocated:AcceleratorForDisplayNumber";
        case 35001: return "DDXCGXHMD:HMDPresent";
        case 96500: return "Dock:SetItemTitle";
        case 96501: return "Dock:BounceAppTile";
        case 96505: return "Dock:CopyPreferences";
        case 96506: return "Dock:SetPreferences";
        case 96507: return "Dock:MinimizeWindowWithTitle";
        case 96508: return "Dock:MinimizeManyWindowsWithTitle";
        case 96509: return "Dock:RestoreWindowWithOrder";
        case 96515: return "Dock:RestoreItemAsync";
        case 96518: return "Dock:GetContainerRect";
        case 96519: return "Dock:GetRectAndOrientation";
        case 96547: return "Dock:GetDesktopForDisplayAndSpace";
        case 96548: return "Dock:SetDesktopForDisplayAndSpace";
        default:
            if (id >= 29000 && id <= 29041) return "CGXRendezvous Subsystem";
            if (id >= 30000 && id <= 30648) return "CGXServices Subsystem";
            if (id >= 32000 && id <= 32074) return "CGXWindowServer Subsystem";
            if (id >= 33000 && id <= 33029) return "WSXServicesRelocated Subsystem";
            if (id >= 34000 && id <= 34010) return "WSXServerRelocated Subsystem";
            if (id >= 35000 && id <= 35005) return "DDXCGXHMD Subsystem";
            if (id >= 96500 && id <= 96551) return "Dock MIG Subsystem";
            return "Mach IPC";
    }
}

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
        if ((id >= 29000 && id <= 35005) || (id >= 96500 && id <= 96551)) {
            const char *name = decode_mig_routine_name(id);
            fprintf(stderr, "[MACH_INTERPOSE] Send MsgID: %d (%s) | Size: %u | RemotePort: 0x%x\n",
                    id, name, send_size, msg->msgh_remote_port);
        }
    }
    
    mach_msg_return_t kr = mach_msg(msg, option, send_size, rcv_size, rcv_name, timeout, notify);
    
    if (msg != NULL && (option & MACH_RCV_MSG) && kr == MACH_MSG_SUCCESS) {
        mach_msg_id_t id = msg->msgh_id;
        if ((id >= 29000 && id <= 35700) || (id >= 96500 && id <= 96600)) {
            fprintf(stderr, "[MACH_INTERPOSE] Rcvd Reply MsgID: %d | Size: %u | Ret: %d\n",
                    id, msg->msgh_size, kr);
        }
    }
    return kr;
}

DYLD_INTERPOSE(my_mach_msg, mach_msg);
