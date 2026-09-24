#!/usr/bin/env python3
"""
ws_probe.py
Non-disruptive breakpoint monitor for SkyLight transaction calls.
Crucial: Breakpoint callbacks return False so LLDB immediately resumes execution.
"""

import lldb
import time

def transaction_callback(frame, bp_loc, extra_args, dict):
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
    
    # Return False to resume execution immediately (PREVENTS WATCHDOG TIMEOUTS)
    return False

def setup_breakpoints(target):
    bp = target.BreakpointCreateByName("SLSTransactionCommit", "SkyLight")
    bp.SetScriptCallbackFunction("ws_probe.transaction_callback")
    bp.SetAutoContinue(True)
    print(f"[+] Configured non-stopping breakpoint on SLSTransactionCommit (ID: {bp.GetID()})")
