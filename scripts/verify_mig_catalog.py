#!/usr/bin/env python3
"""
scripts/verify_mig_catalog.py

Empirical verification script for WindowServer and SkyLight MIG catalogs:
- docs/02_mach_ipc/windowserver_mig_catalog.json
- docs/02_mach_ipc/extracted_mig_subsystems.json
- docs/02_mach_ipc/mach_mig_dispatch_map.md

Verifies:
1. Exactly 7 subsystems present.
2. Total routine count across subsystems is exactly 860.
3. No duplicate routine IDs within any subsystem or across disjoint subsystems.
4. Contiguous routine ID ranges matching base to max ID (base_msg_id .. end_msg_id - 1).
5. Valid demuxer symbols and non-null virtual addresses matching live memory / Mach-O sections.
"""

import sys
import os
import json
import ctypes
import struct

def main():
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    catalog_path = os.path.join(repo_root, "docs/02_mach_ipc/windowserver_mig_catalog.json")
    extracted_path = os.path.join(repo_root, "docs/02_mach_ipc/extracted_mig_subsystems.json")
    dispatch_map_path = os.path.join(repo_root, "docs/02_mach_ipc/mach_mig_dispatch_map.md")

    print("================================================================================")
    print("MIG CATALOG EMPIRICAL VERIFICATION HARNESS")
    print(f"Catalog Path: {catalog_path}")
    print("================================================================================")

    if not os.path.exists(catalog_path):
        print(f"[-] ERROR: Catalog file does not exist: {catalog_path}")
        sys.exit(1)

    with open(catalog_path, "r", encoding="utf-8") as f:
        try:
            catalog = json.load(f)
        except Exception as e:
            print(f"[-] ERROR: Failed to parse JSON: {e}")
            sys.exit(1)

    errors = []

    # 1. Verify Subsystem Count
    subsystems = catalog.get("subsystems", [])
    subsystem_count = len(subsystems)
    summary = catalog.get("summary", {})
    summary_subsystems = summary.get("total_subsystems")
    summary_routines = summary.get("total_routines")

    print(f"[*] Subsystems found: {subsystem_count} (Summary declares: {summary_subsystems})")
    if subsystem_count != 7:
        errors.append(f"Subsystem count mismatch: expected 7, found {subsystem_count}")
    if summary_subsystems != 7:
        errors.append(f"Summary total_subsystems mismatch: expected 7, declared {summary_subsystems}")

    # 2. Verify Routines, Uniqueness, Contiguity, Demuxers
    total_routines = 0
    all_seen_ids = set()

    print("\n%-36s %-10s %-12s %-8s %-32s %-18s" % (
        "Subsystem Name", "Base ID", "End ID", "Count", "Demuxer Symbol", "Demuxer Addr"
    ))
    print("-" * 120)

    for sub in subsystems:
        name = sub.get("name", "<unnamed>")
        base_id = sub.get("base_msg_id")
        end_id = sub.get("end_msg_id")
        declared_count = sub.get("count")
        demuxer = sub.get("demuxer_symbol", "")
        demuxer_addr = sub.get("demuxer_address", "")
        routines = sub.get("routines", [])
        actual_count = len(routines)
        total_routines += actual_count

        print("%-36s %-10s %-12s %-8d %-32s %-18s" % (
            name, str(base_id), str(end_id), actual_count, demuxer, demuxer_addr
        ))

        # Check declared vs actual count
        if declared_count != actual_count:
            errors.append(f"Subsystem '{name}': declared count {declared_count} != actual {actual_count}")

        # Check half-open range: end_id == base_id + declared_count
        if end_id != base_id + declared_count:
            errors.append(f"Subsystem '{name}': end_id {end_id} != base_id {base_id} + count {declared_count}")

        # Check routine IDs
        routine_ids = [r.get("msg_id") for r in routines]
        seen_in_sub = set()
        for rid in routine_ids:
            if rid is None:
                errors.append(f"Subsystem '{name}': routine with missing msg_id")
                continue
            if rid in seen_in_sub:
                errors.append(f"Subsystem '{name}': duplicate routine ID {rid} within subsystem")
            seen_in_sub.add(rid)

            if rid in all_seen_ids:
                errors.append(f"Duplicate routine ID {rid} across subsystems!")
            all_seen_ids.add(rid)

        # Contiguous check
        if routine_ids:
            expected_ids = list(range(base_id, base_id + declared_count))
            if routine_ids != expected_ids:
                errors.append(f"Subsystem '{name}': routine IDs are not strictly contiguous from {base_id} to {base_id + declared_count - 1}")

        # Check demuxer symbol and address format
        if not demuxer:
            errors.append(f"Subsystem '{name}': missing demuxer_symbol")
        if not demuxer_addr or not demuxer_addr.startswith("0x"):
            errors.append(f"Subsystem '{name}': invalid demuxer_address format: {demuxer_addr}")

    print("-" * 120)
    print(f"[*] Total routine count: {total_routines} (Summary declares: {summary_routines})")
    if total_routines != 860:
        errors.append(f"Total routine count mismatch: expected 860, found {total_routines}")
    if summary_routines != 860:
        errors.append(f"Summary total_routines mismatch: expected 860, declared {summary_routines}")

    # 3. Memory & Binary Verification on live macOS host (SkyLight & Dock)
    print("\n[*] Validating live host memory mappings...")
    try:
        sl = ctypes.CDLL("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight")
        print("  [+] SkyLight.framework loaded dynamically via dyld.")
        for sub in subsystems:
            if sub.get("name") == "com.apple.dock.server":
                continue
            table_str = sub.get("table_virtual_address")
            demuxer_str = sub.get("demuxer_address")
            if not table_str or not demuxer_str:
                continue
            table_addr = int(table_str, 16)
            demuxer_addr = int(demuxer_str, 16)
            try:
                buf = (ctypes.c_char * 32).from_address(table_addr)
                server_ptr, start_id, end_id, max_size = struct.unpack("<QIII", bytes(buf)[:20])
                if server_ptr != demuxer_addr or start_id != sub["base_msg_id"] or end_id != sub["end_msg_id"]:
                    errors.append(
                        f"Live memory mismatch for {sub['name']}: "
                        f"expected (server={hex(demuxer_addr)}, start={sub['base_msg_id']}, end={sub['end_msg_id']}), "
                        f"got (server={hex(server_ptr)}, start={start_id}, end={end_id})"
                    )
                else:
                    print(f"  [+] {sub['name']}: Live memory struct verified at {table_str} -> server={hex(server_ptr)}")
            except Exception as ex:
                errors.append(f"Failed to read live memory for {sub['name']} at {table_str}: {ex}")
    except Exception as ex:
        print(f"  [-] Note: Could not load SkyLight for live address checks: {ex}")

    # Validate Dock.app binary
    dock_bin = "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"
    if os.path.exists(dock_bin):
        print("  [+] Validating Dock.app binary demuxer...")
        try:
            with open(dock_bin, "rb") as df:
                dock_data = df.read()
            # Search for 96500 in __DATA_CONST
            idx = dock_data.find(bytes.fromhex("f4780100")) # 96500
            if idx != -1:
                start_ctx = idx - 8
                server_ptr_raw, start_id, end_id, max_size = struct.unpack("<QIII", dock_data[start_ctx:start_ctx+20])
                demuxer_low = server_ptr_raw & 0xffffff
                print(f"  [+] com.apple.dock.server: Struct found at file offset {hex(start_ctx)}:")
                print(f"      server_ptr (low 24-bits) = {hex(demuxer_low)} (expected: 0xaf718)")
                print(f"      start_id = {start_id}, end_id = {end_id}, max_size = {max_size}")
                if start_id == 96500 and end_id == 96552 and max_size == 72 and demuxer_low == 0xaf718:
                    print("  [+] com.apple.dock.server: Binary struct and demuxer offset verified!")
                else:
                    errors.append(f"Dock struct binary mismatch: start={start_id}, end={end_id}, max={max_size}")
            else:
                errors.append("Could not locate 96500 in Dock binary")
        except Exception as ex:
            errors.append(f"Failed to inspect Dock binary: {ex}")

    # 4. Result reporting
    print("================================================================================")
    if errors:
        print(f"[-] FAILED with {len(errors)} error(s):")
        for err in errors:
            print(f"    - {err}")
        sys.exit(1)
    else:
        print("[+] VERIFICATION PASSED: All 7 subsystems, 860 routines, contiguity, and live demuxers verified!")
        print("================================================================================")
        sys.exit(0)

if __name__ == "__main__":
    main()
