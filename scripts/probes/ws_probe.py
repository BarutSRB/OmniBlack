#!/usr/bin/env python3
"""
ws_probe.py - Non-stopping LLDB runtime probe for WindowServer and SkyLight transactions.
Guarantees zero-hang execution by using auto-continue callbacks that return False immediately.
Safe for live WindowServer (PID 621) without triggering launchd watchdog timeout.
"""

import lldb
import time
import sys

def transaction_commit_callback(frame, bp_loc, extra_args, dict):
    """
    Breakpoint callback for SLSTransactionCommit.
    Extracts transaction pointer and synchronous flag without halting target.
    """
    thread = frame.GetThread()
    process = thread.GetProcess()
    txn_ptr = frame.FindRegister("x0").GetValue()
    sync_flag = frame.FindRegister("x1").GetValueAsUnsigned()
    
    timestamp = time.strftime("%H:%M:%S", time.localtime())
    print(f"[{timestamp}] [PID {process.GetProcessID()}] SLSTransactionCommit(txn={txn_ptr}, sync={sync_flag})")
    
    # Return False to resume execution immediately (NO WATCHDOG PANIC)
    return False

def window_transform_callback(frame, bp_loc, extra_args, dict):
    """
    Breakpoint callback for SLSSetWindowTransform / SLSTransactionSetWindowTransform.
    """
    thread = frame.GetThread()
    process = thread.GetProcess()
    wid = frame.FindRegister("x1").GetValueAsUnsigned()
    flags = frame.FindRegister("x2").GetValueAsUnsigned()
    
    timestamp = time.strftime("%H:%M:%S", time.localtime())
    print(f"[{timestamp}] [PID {process.GetProcessID()}] SetWindowTransform(wid={wid}, flags=0x{flags:x})")
    return False

def setup_breakpoints(target):
    # 1. SLSTransactionCommit breakpoint
    bp1 = target.BreakpointCreateByName("SLSTransactionCommit", "SkyLight")
    bp1.SetScriptCallbackFunction("ws_probe.transaction_commit_callback")
    bp1.SetAutoContinue(True)
    print(f"[+] Configured non-stopping breakpoint on SLSTransactionCommit (ID: {bp1.GetID()})")

    # 2. SLSTransactionSetWindowTransform breakpoint
    bp2 = target.BreakpointCreateByName("SLSTransactionSetWindowTransform", "SkyLight")
    bp2.SetScriptCallbackFunction("ws_probe.window_transform_callback")
    bp2.SetAutoContinue(True)
    print(f"[+] Configured non-stopping breakpoint on SLSTransactionSetWindowTransform (ID: {bp2.GetID()})")

def __lldb_init_module(debugger, dict):
    target = debugger.GetSelectedTarget()
    if target.IsValid():
        setup_breakpoints(target)
        print("[+] ws_probe loaded into LLDB target successfully.")
    else:
        print("[!] Note: Target not yet loaded. Run setup_breakpoints(target) once attached.")

if __name__ == "__main__":
    print("ws_probe.py: LLDB Python probe script.")
    print("Usage within LLDB: command script import scripts/probes/ws_probe.py")
