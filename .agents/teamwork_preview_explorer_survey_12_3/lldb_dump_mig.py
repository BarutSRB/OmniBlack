#!/usr/bin/env python3
"""
lldb_dump_mig.py
Extracts and parses the WindowServer Mach MIG dispatch tables directly from
the dyld shared cache using the LLDB standalone Python API.
"""

import os
import sys
import struct
import json

# Ensure LLDB Python module can be imported
try:
    import lldb
except ImportError:
    import subprocess
    lldb_python = subprocess.check_output(["lldb", "-P"], text=True).strip()
    if os.path.exists(lldb_python) and lldb_python not in sys.path:
        sys.path.insert(0, lldb_python)
    import lldb

def extract_mig_subsystems():
    debugger = lldb.SBDebugger.Create()
    debugger.SetAsync(False)
    target = debugger.CreateTarget("/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer")
    
    if not target.IsValid():
        print("[-] Error: Unable to create LLDB target for WindowServer")
        sys.exit(1)

    # Resolve _CGXCGXServices_subsystem symbol
    syms = target.FindSymbols("_CGXCGXServices_subsystem")
    if not syms.IsValid() or syms.GetSize() == 0:
        print("[-] Error: Symbol _CGXCGXServices_subsystem not found")
        sys.exit(1)

    sym = syms.GetContextAtIndex(0).GetSymbol()
    start_addr = sym.GetStartAddress()
    sec = start_addr.GetSection()
    base_off = start_addr.GetOffset()
    print(f"[+] Found _CGXCGXServices_subsystem in {sec.GetName()} at offset 0x{base_off:x}")

    error = lldb.SBError()
    header_data = target.ReadMemory(start_addr, 32, error)
    if not error.Success():
        print(f"[-] Memory read failed: {error}")
        sys.exit(1)

    server_ptr, start_id, end_id, max_size, reserved = struct.unpack("<QIIQQ", header_data)
    count = end_id - start_id
    print(f"[+] MIG Range: MsgID {start_id} to {end_id} ({count} routines, max reply {max_size} bytes)")

    routines = []
    # Routine descriptor array starts at offset 32 (each entry is 40 bytes)
    for i in range(count):
        msg_id = start_id + i
        entry_addr = lldb.SBAddress(sec, base_off + 32 + (i * 40))
        desc_bytes = target.ReadMemory(entry_addr, 40, error)
        if not error.Success():
            continue
        
        impl_ptr, stub_ptr, pcount, pad, replysize, pad2 = struct.unpack("<QQQQII", desc_bytes)
        raw_stub = stub_ptr & 0x0000FFFFFFFFFFFF
        
        # Resolve symbol name from stub address
        stub_sym = target.ResolveSymbolContextForAddress(
            lldb.SBAddress(raw_stub, target), lldb.eSymbolContextSymbol
        ).GetSymbol()
        stub_name = stub_sym.GetName() if stub_sym.IsValid() else f"stub_sub_{raw_stub:x}"

        routines.append({
            "msg_id": msg_id,
            "index": i,
            "stub_address": hex(raw_stub),
            "stub_name": stub_name,
            "replysize": replysize
        })

    output_path = os.path.join(os.path.dirname(__file__), "windowserver_mig_catalog.json")
    with open(output_path, "w") as f:
        json.dump({
            "subsystem": "_CGXCGXServices_subsystem",
            "start_id": start_id,
            "end_id": end_id,
            "count": count,
            "max_reply_size": max_size,
            "routines": routines
        }, f, indent=2)
    print(f"[+] Successfully exported {len(routines)} MIG routines to {output_path}")

if __name__ == "__main__":
    extract_mig_subsystems()
