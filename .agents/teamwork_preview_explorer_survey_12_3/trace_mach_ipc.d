#!/usr/sbin/dtrace -s
#pragma D option quiet
#pragma D option defaultargs
#pragma D option bufsize=16m

/*
 * trace_mach_ipc.d
 * Live Mach IPC message monitor for WindowServer & OmniBlack.
 * Captures MIG message IDs (30000-30648, 96500-96551) with microsecond timestamps.
 */

dtrace:::BEGIN
{
    printf("%-20s %-8s %-16s %-8s %-8s %-8s %-8s %s\n",
           "TIME_US", "PID", "PROCESS", "TRAP", "MSG_ID", "SIZE", "REMOTE", "MIG_ROUTINE");
}

syscall::mach_msg_trap:entry,
syscall::mach_msg2_trap:entry
/execname == "WindowServer" || execname == "omniblackd" || execname == "Dock"/
{
    /* Copy in 24-byte mach_msg_header_t */
    this->hdr = (mach_msg_header_t *)copyin(arg0, sizeof(mach_msg_header_t));
    this->id  = this->hdr->msgh_id;
    this->sz  = this->hdr->msgh_size;
    this->rp  = this->hdr->msgh_remote_port;

    /* Decode primary WindowServer & Dock MIG routines */
    this->name = (this->id == 30001) ? "SetUniversalOwner" :
                 (this->id == 30002) ? "SetOtherUniversalConnection" :
                 (this->id == 30310) ? "TransactionCommit (Batch)" :
                 (this->id == 30429) ? "TransactionCommitAsync" :
                 (this->id == 30430) ? "TransactionCommitSync" :
                 (this->id == 30530) ? "TransactionCommitSync Reply" :
                 (this->id == 32000) ? "CGSWindowServer Base" :
                 (this->id == 96500) ? "Dock:SetItemTitle" :
                 (this->id == 96501) ? "Dock:BounceAppTile" :
                 (this->id == 96507) ? "Dock:MinimizeWindow" :
                 (this->id == 96519) ? "Dock:GetRectAndOrientation" :
                 (this->id >= 30000 && this->id <= 30648) ? "CGXServices Routine" :
                 (this->id >= 96500 && this->id <= 96551) ? "Dock MIG Routine" : "Mach Msg";

    /* Log matching subsystem traffic */
    if (this->id >= 29000 && this->id <= 35005 || this->id >= 96500 && this->id <= 96551) {
        printf("%-20llu %-8d %-16s %-8s %-8d %-8d 0x%-6x %s\n",
               timestamp / 1000, pid, execname, probefunc, this->id, this->sz, this->rp, this->name);
    }
}
