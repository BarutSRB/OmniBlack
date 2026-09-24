#!/usr/bin/env python3
"""
lldb_dump_mig.py
Extracts and parses WindowServer and SkyLight Mach MIG dispatch tables directly from
the dyld shared cache using the LLDB standalone Python API.
Operates offline with zero target execution and zero process suspension.
"""

import sys
import os
import json
import struct

SUBSYSTEMS_TO_EXTRACT = [
    ("_CGXCGXServices_subsystem", 30000),
    ("_CGXCGXWindowServer_subsystem", 32000),
    ("_WSXServicesRelocated_subsystem", 33000),
    ("_CGXCGXRendezvous_subsystem", 29000),
    ("_WSXServerRelocated_subsystem", 34000),
    ("_DDXCGXHMD_subsystem", 35000),
]

def extract_subsystem(target, sym_name):
    import lldb
    syms = target.FindSymbols(sym_name)
    if not syms.IsValid() or syms.GetSize() == 0:
        print(f"[-] Warning: Symbol {sym_name} not found in target")
        return None

    sym = syms.GetContextAtIndex(0).GetSymbol()
    sa = sym.GetStartAddress()
    file_addr = sa.GetFileAddress()
    print(f"[+] Found {sym_name} at file address 0x{file_addr:x}")

    error = lldb.SBError()
    header_data = target.ReadMemory(sa, 32, error)
    if not error.Success():
        print(f"[-] Memory read failed for {sym_name} header: {error}")
        return None

    server_ptr, start_id, end_id, max_size, reserved = struct.unpack("<QIIQQ", header_data)
    count = end_id - start_id
    print(f"    MIG Range: MsgID {start_id} to {end_id} ({count} routines, max reply {max_size} bytes)")

    routines = []
    base_offset = file_addr + 32
    for i in range(count):
        msg_id = start_id + i
        desc_addr = base_offset + (i * 40)
        desc_bytes = target.ReadMemory(lldb.SBAddress(desc_addr, target), 40, error)
        if not error.Success() or len(desc_bytes) < 40:
            continue
        
        impl_ptr, stub_ptr, argc, descr_count, arg_descr, replysize, padding = struct.unpack("<QQIIQII", desc_bytes)
        raw_stub = stub_ptr & 0x0000FFFFFFFFFFFF

        routines.append({
            "msg_id": msg_id,
            "index": i,
            "stub_raw_pointer": hex(raw_stub),
            "argc": argc,
            "descr_count": descr_count,
            "max_reply_size": replysize
        })

    return {
        "subsystem": sym_name,
        "start_id": start_id,
        "end_id": end_id,
        "count": count,
        "max_reply_size": max_size,
        "table_address": hex(file_addr),
        "routines": routines
    }

def main():
    import lldb
    target_path = "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer"
    debugger = lldb.SBDebugger.Create()
    debugger.SetAsync(False)
    target = debugger.CreateTarget(target_path)
    
    if not target.IsValid():
        print(f"[-] Error: Unable to create LLDB target for {target_path}")
        sys.exit(1)

    print(f"[+] Loaded target: {target_path}")
    all_results = {}
    for sym_name, _ in SUBSYSTEMS_TO_EXTRACT:
        result = extract_subsystem(target, sym_name)
        if result:
            all_results[sym_name] = result

    output_file = "/Users/barut/OmniBlack/docs/02_mach_ipc/extracted_mig_subsystems.json"
    with open(output_file, "w") as f:
        json.dump(all_results, f, indent=2)
    print(f"[+] Dump complete: {output_file} written with {len(all_results)} subsystems and {sum(s['count'] for s in all_results.values())} routines.")

if __name__ == "__main__":
    main()
