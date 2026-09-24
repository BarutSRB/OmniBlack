#!/usr/sbin/dtrace -s
#pragma D option quiet
#pragma D option defaultargs
#pragma D option bufsize=16m

/*
 * trace_mach_ipc.d
 * Live Mach IPC message monitor for WindowServer, SkyLight, Dock, and OmniBlack.
 * Traces MIG message IDs across all 7 subsystems (29000-35005, 96500-96551) with microsecond precision.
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

    /* Decode primary WindowServer, SkyLight & Dock MIG routines */
    this->name = (this->id == 29000) ? "Rendezvous:GetServerVersion" :
                 (this->id == 29001) ? "Rendezvous:CreateSession" :
                 (this->id == 29010) ? "Rendezvous:GetSessionPort" :
                 (this->id == 29041) ? "Rendezvous:GetServerPID" :
                 (this->id == 30000) ? "Services:EventPing" :
                 (this->id == 30001) ? "Services:SetUniversalOwner" :
                 (this->id == 30002) ? "Services:SetOtherUniversalConnection" :
                 (this->id == 30005) ? "Services:TerminateWindow" :
                 (this->id == 30006) ? "Services:MoveWindow" :
                 (this->id == 30010) ? "Services:OrderWindow" :
                 (this->id == 30012) ? "Services:SetWindowLevel" :
                 (this->id == 30014) ? "Services:FindWindow" :
                 (this->id == 30033) ? "Services:SetWindowTransform" :
                 (this->id == 30310) ? "Services:TransactionCommit (Batch)" :
                 (this->id == 30324) ? "Services:CopySpaces" :
                 (this->id == 30328) ? "Services:SpaceCreate" :
                 (this->id == 30359) ? "Services:ManagedDisplaySetCurrentSpace" :
                 (this->id == 30374) ? "Services:MoveWindowsToManagedSpace" :
                 (this->id == 30429) ? "Services:TransactionCommitAsync" :
                 (this->id == 30430) ? "Services:TransactionCommitSync" :
                 (this->id == 30530) ? "Services:TransactionCommitSync Reply" :
                 (this->id == 30645) ? "Services:WindowRegisterForSystemGestures" :
                 (this->id == 32000) ? "WindowServer:NewConnectionPort" :
                 (this->id == 32001) ? "WindowServer:ConnectionGetPIDAndVersion" :
                 (this->id == 32012) ? "WindowServer:SetSymbolicHotKeyValue" :
                 (this->id == 32028) ? "WindowServer:PlaceTap" :
                 (this->id == 32041) ? "WindowServer:CopyWindowDescriptionList" :
                 (this->id == 32063) ? "WindowServer:GetWindowServerTimebase" :
                 (this->id == 33000) ? "ServicesRelocated:InitializeGamma" :
                 (this->id == 33011) ? "ServicesRelocated:SetDisplayBrightness" :
                 (this->id == 33023) ? "ServicesRelocated:DisplayGetRefreshTiming" :
                 (this->id == 34001) ? "ServerRelocated:GetDisplayTransferByTable" :
                 (this->id == 34005) ? "ServerRelocated:AcceleratorForDisplayNumber" :
                 (this->id == 35001) ? "DDXCGXHMD:HMDPresent" :
                 (this->id == 96500) ? "Dock:SetItemTitle" :
                 (this->id == 96501) ? "Dock:BounceAppTile" :
                 (this->id == 96505) ? "Dock:CopyPreferences" :
                 (this->id == 96506) ? "Dock:SetPreferences" :
                 (this->id == 96507) ? "Dock:MinimizeWindowWithTitle" :
                 (this->id == 96508) ? "Dock:MinimizeManyWindowsWithTitle" :
                 (this->id == 96509) ? "Dock:RestoreWindowWithOrder" :
                 (this->id == 96515) ? "Dock:RestoreItemAsync" :
                 (this->id == 96518) ? "Dock:GetContainerRect" :
                 (this->id == 96519) ? "Dock:GetRectAndOrientation" :
                 (this->id == 96547) ? "Dock:GetDesktopForDisplayAndSpace" :
                 (this->id == 96548) ? "Dock:SetDesktopForDisplayAndSpace" :
                 (this->id >= 29000 && this->id <= 29041) ? "CGXRendezvous Subsystem Routine" :
                 (this->id >= 30000 && this->id <= 30648) ? "CGXServices Subsystem Routine" :
                 (this->id >= 32000 && this->id <= 32074) ? "CGXWindowServer Subsystem Routine" :
                 (this->id >= 33000 && this->id <= 33029) ? "WSXServicesRelocated Subsystem Routine" :
                 (this->id >= 34000 && this->id <= 34010) ? "WSXServerRelocated Subsystem Routine" :
                 (this->id >= 35000 && this->id <= 35005) ? "DDXCGXHMD Subsystem Routine" :
                 (this->id >= 96500 && this->id <= 96551) ? "Dock MIG Routine" : "Mach Message";

    /* Filter to display server subsystems */
    if ((this->id >= 29000 && this->id <= 35005) || (this->id >= 96500 && this->id <= 96551)) {
        printf("%-20llu %-8d %-16s %-8s %-8d %-8d 0x%-6llx %s\n",
               timestamp / 1000, pid, execname, probefunc, this->id, this->sz, (uint64_t)(uintptr_t)this->rp, this->name);
    }
}
