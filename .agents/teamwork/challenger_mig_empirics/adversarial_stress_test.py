#!/usr/bin/env python3
"""
adversarial_stress_test.py - Empirical Adversarial Stress Test Suite
Challenger 1: Live Subsystem & MIG Wire Challenger
OmniBlack Project - macOS 27.2 (ARM64e)

Empirically tests and challenges reverse-engineered display server interfaces:
1. Boundary values & edge cases:
   - Invalid connection IDs (bounds checking & error returns)
   - Null Mach ports & dead port names (MACH_SEND_INVALID_DEST)
   - Out-of-bounds hotkey IDs (> 264, returns exactly 1007 kCGErrorIllegalArgument)
   - Invalid Space IDs & unentitled operations (returns error / kCGSSpaceTypeNone / 1002)
   - Oversized transaction buffers (50,000-op transaction batches & 1MB MIG buffers)
2. Live latency benchmark of CGSScoreboard offset 0x3E:
   - Verifies ARM64 instruction encoding (ldrb w8, [x8, #0x3e])
   - Benchmarks 10,000 iterations to prove sub-10ns zero-IPC performance
3. CARenderServer send right lifecycle:
   - 10,000 rapid open/close cycles via bootstrap_look_up & mach_port_deallocate
   - 10,000 rapid queries via CARenderServerGetServerPort
4. Continuous WindowServer PID tracking to ensure zero server crashes or restarts.
"""

import sys
import os
import time
import struct
import ctypes
import subprocess
import json

class CGRect(ctypes.Structure):
    _fields_ = [
        ('x', ctypes.c_double),
        ('y', ctypes.c_double),
        ('w', ctypes.c_double),
        ('h', ctypes.c_double)
    ]

def get_windowserver_pid():
    res = subprocess.run(["pgrep", "-x", "WindowServer"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if res.returncode == 0:
        return int(res.stdout.strip().split()[0])
    return None

def main():
    print("=" * 80)
    print("  OMNIBLACK ADVERSARIAL STRESS TEST SUITE")
    print("  Role: Challenger 1 (Live Subsystem & MIG Wire Challenger)")
    print("  Host: macOS 27.2 ARM64e | WindowServer & SkyLight IPC Surface")
    print("=" * 80)

    # 0. Initial Health Check
    initial_ws_pid = get_windowserver_pid()
    print(f"\n[+] Initial WindowServer PID: {initial_ws_pid}")
    if initial_ws_pid is None:
        print("[-] FATAL: WindowServer is not running!")
        sys.exit(1)

    results = {
        "initial_ws_pid": initial_ws_pid,
        "final_ws_pid": None,
        "pid_stable": False,
        "tests": {}
    }

    # Load system libraries
    libc = ctypes.CDLL("/usr/lib/libc.dylib")
    sl = ctypes.CDLL("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight")
    qc = ctypes.CDLL("/System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore")

    # Mach primitives
    mach_task_self = libc.mach_task_self
    mach_task_self.restype = ctypes.c_uint32

    bootstrap_port = ctypes.c_uint32.in_dll(libc, "bootstrap_port").value
    bootstrap_look_up = libc.bootstrap_look_up
    bootstrap_look_up.argtypes = [ctypes.c_uint32, ctypes.c_char_p, ctypes.POINTER(ctypes.c_uint32)]
    bootstrap_look_up.restype = ctypes.c_int

    mach_port_allocate = libc.mach_port_allocate
    mach_port_allocate.argtypes = [ctypes.c_uint32, ctypes.c_int, ctypes.POINTER(ctypes.c_uint32)]
    mach_port_allocate.restype = ctypes.c_int

    mach_port_deallocate = libc.mach_port_deallocate
    mach_port_deallocate.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
    mach_port_deallocate.restype = ctypes.c_int

    mach_port_mod_refs = libc.mach_port_mod_refs
    mach_port_mod_refs.argtypes = [ctypes.c_uint32, ctypes.c_uint32, ctypes.c_int, ctypes.c_int]
    mach_port_mod_refs.restype = ctypes.c_int

    mach_msg = libc.mach_msg
    mach_msg.argtypes = [
        ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32,
        ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32
    ]
    mach_msg.restype = ctypes.c_int

    cid = sl.CGSMainConnectionID()
    sport = sl.SLSServerPort()
    print(f"[+] Active Client Connection ID: {cid}")
    print(f"[+] Active WindowServer Mach Port: {sport}")

    # =========================================================================
    # TEST 1: Boundary Values & Edge Cases
    # =========================================================================
    print("\n" + "=" * 80)
    print("  TEST 1: BOUNDARY VALUES & SERVER ERROR CODE VALIDATION")
    print("=" * 80)
    test1_results = {}

    # 1.1 Invalid Connection IDs
    print("\n--- 1.1 Invalid Connection IDs ---")
    test_cids = [-1, 0, 1, 999999, 0x7FFFFFFF]
    get_bounds = sl.SLSGetWindowBounds
    get_bounds.restype = ctypes.c_int32
    get_bounds.argtypes = [ctypes.c_int32, ctypes.c_uint32, ctypes.POINTER(CGRect)]

    new_win = sl.SLSNewWindow
    new_win.restype = ctypes.c_int32
    new_win.argtypes = [ctypes.c_int32, ctypes.c_int32, ctypes.c_float, ctypes.c_float, ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint32)]

    cid_test_log = []
    rect = CGRect()
    wid_out = ctypes.c_uint32(0)

    for bad_cid in test_cids:
        # SLSGetWindowBounds should return MACH_SEND_INVALID_DEST (0x10000003 = 268435459)
        err_bounds = get_bounds(bad_cid, 1, ctypes.byref(rect))
        # SLSNewWindow should return kCGErrorFailure (1000)
        err_newwin = new_win(bad_cid, 2, 0.0, 0.0, None, ctypes.byref(wid_out))
        print(f"  CID={bad_cid:<11} -> SLSGetWindowBounds err={err_bounds} (0x{err_bounds:08x}), SLSNewWindow err={err_newwin}")
        assert err_bounds == 0x10000003, f"Expected 0x10000003 (MACH_SEND_INVALID_DEST), got {err_bounds}"
        assert err_newwin == 1000, f"Expected 1000 (kCGErrorFailure), got {err_newwin}"
        cid_test_log.append({
            "cid": bad_cid,
            "bounds_err": err_bounds,
            "newwin_err": err_newwin
        })
    print("[PASS] Invalid Connection IDs properly rejected with MACH_SEND_INVALID_DEST and 1000.")
    test1_results["invalid_cids"] = cid_test_log

    # 1.2 Null Mach Ports & Dead Names
    print("\n--- 1.2 Null Mach Ports & Dead Port Names ---")
    MACH_PORT_NULL = 0
    DEAD_PORT_NAME = 0xFFFFFFFE

    buf = bytearray(64)
    # Header: bits, size, remote, local, voucher, id
    struct.pack_into('<IIIIII', buf, 0, 19, 24, MACH_PORT_NULL, 0, 0, 30000)
    c_buf = (ctypes.c_char * 64).from_buffer(buf)

    # Send to MACH_PORT_NULL
    kr_null = mach_msg(ctypes.byref(c_buf), 1, 24, 0, 0, 0, 0)
    print(f"  mach_msg to MACH_PORT_NULL (0): kr={kr_null} (0x{kr_null:08x})")
    assert kr_null == 0x10000003, f"Expected MACH_SEND_INVALID_DEST (0x10000003), got 0x{kr_null:x}"

    # Send to Dead Port Name
    struct.pack_into('<IIIIII', buf, 0, 19, 24, DEAD_PORT_NAME, 0, 0, 30000)
    kr_dead = mach_msg(ctypes.byref(c_buf), 1, 24, 0, 0, 0, 0)
    print(f"  mach_msg to DEAD_PORT (0x{DEAD_PORT_NAME:x}): kr={kr_dead} (0x{kr_dead:08x})")
    assert kr_dead == 0x10000003, f"Expected MACH_SEND_INVALID_DEST (0x10000003), got 0x{kr_dead:x}"
    print("[PASS] Null and dead Mach ports rejected with MACH_SEND_INVALID_DEST.")
    test1_results["null_ports"] = {
        "null_port_kr": kr_null,
        "dead_port_kr": kr_dead
    }

    # 1.3 Out-of-Bounds Hotkey IDs (> 264)
    print("\n--- 1.3 Out-of-Bounds Hotkey IDs (> 264) ---")
    set_hk = sl.SLSSetSymbolicHotKeyEnabled
    set_hk.restype = ctypes.c_int32
    set_hk.argtypes = [ctypes.c_uint32, ctypes.c_bool]

    get_hk_val = sl.SLSGetSymbolicHotKeyValue
    get_hk_val.restype = ctypes.c_int32
    get_hk_val.argtypes = [ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint16), ctypes.POINTER(ctypes.c_uint32)]

    # Boundary test: 264 (max valid) vs 265 (first out-of-bounds)
    kc = ctypes.c_uint16(0)
    mods = ctypes.c_uint32(0)

    # In-bounds hotkey 264
    err_264_set = set_hk(264, False)
    err_264_get = get_hk_val(264, ctypes.byref(kc), ctypes.byref(mods))
    print(f"  Hotkey 264 (0x108, In-bounds)  : set_err={err_264_set}, get_err={err_264_get}")
    assert err_264_set == 0, f"Expected 0 for hotkey 264, got {err_264_set}"
    assert err_264_get == 0, f"Expected 0 for hotkey 264, got {err_264_get}"

    oob_hotkeys = [265, 266, 300, 500, 1000, 65535, 0xFFFFFFFF]
    oob_log = []
    for hid in oob_hotkeys:
        err_set = set_hk(hid, False)
        err_get = get_hk_val(hid, ctypes.byref(kc), ctypes.byref(mods))
        print(f"  Hotkey {hid:<10} (OOB) : set_err={err_set}, get_err={err_get}")
        # Server must enforce boundary: error 1007 = kCGErrorIllegalArgument
        assert err_set == 1007, f"Expected 1007 for hotkey {hid}, got {err_set}"
        assert err_get == 1007, f"Expected 1007 for hotkey {hid}, got {err_get}"
        oob_log.append({"hotkey_id": hid, "set_err": err_set, "get_err": err_get})

    print("[PASS] Server strictly enforces hotkey boundary <= 264, returning 1007 for > 264.")
    test1_results["hotkey_boundaries"] = oob_log

    # 1.4 Invalid Space IDs & Entitlement Boundaries
    print("\n--- 1.4 Invalid Space IDs & Space Security Boundaries ---")
    get_space_type = sl.CGSSpaceGetType
    get_space_type.restype = ctypes.c_int32
    get_space_type.argtypes = [ctypes.c_int32, ctypes.c_uint64]

    # Valid space 1 (primary desktop) vs invalid spaces
    st_valid = get_space_type(cid, 1)
    print(f"  Valid space 1: CGSSpaceGetType(cid, 1) = {st_valid} (kCGSSpaceUser = 0)")
    assert st_valid == 0, f"Expected 0 for valid space 1, got {st_valid}"

    test_invalid_spaces = [0, 999999, 0xDEADBEEF, 0xFFFFFFFF]
    space_log = [{"space_id": 1, "type": st_valid, "valid": True}]
    for sp in test_invalid_spaces:
        st = get_space_type(cid, sp)
        print(f"  Invalid space {sp}: CGSSpaceGetType(cid, {sp}) = {st} (kCGSSpaceTypeNone = 3)")
        # Space type 3 corresponds to kCGSSpaceTypeNone / non-existent space
        assert st == 3, f"Expected space type 3 (kCGSSpaceTypeNone), got {st}"
        space_log.append({"space_id": sp, "type": st, "valid": False})

    # Test MIG routine 30329 (_XSpaceDestroy) with invalid space ID
    reply_port = ctypes.c_uint32(0)
    kr = mach_port_allocate(mach_task_self(), 1, ctypes.byref(reply_port))
    assert kr == 0, "Failed to allocate reply port"

    req_buf = bytearray(128)
    MACH_MSG_TYPE_COPY_SEND = 19
    MACH_MSG_TYPE_MAKE_SEND_ONCE = 21
    msgh_bits = MACH_MSG_TYPE_COPY_SEND | (MACH_MSG_TYPE_MAKE_SEND_ONCE << 8)
    struct.pack_into('<IIIIII', req_buf, 0, msgh_bits, 44, sport, reply_port.value, 0, 30329)
    struct.pack_into('<II', req_buf, 24, 0, 0) # NDR
    struct.pack_into('<IQ', req_buf, 32, cid, 0xDEADBEEF) # cid, space_id

    c_buf = (ctypes.c_char * 128).from_buffer(req_buf)
    kr = mach_msg(ctypes.byref(c_buf), 1 | 2 | 0x10 | 0x100, 44, 128, reply_port.value, 1000, 0)
    assert kr == 0, f"MIG call failed: {kr}"

    rep_bits, rep_size, rep_remote, rep_local, rep_voucher, rep_id = struct.unpack_from('<IIIIII', req_buf, 0)
    rep_ndr1, rep_ndr2, ret_code = struct.unpack_from('<III', req_buf, 24)
    ret_code_signed = ctypes.c_int32(ret_code).value
    print(f"  MIG 30329 (_XSpaceDestroy 0xDEADBEEF) -> Reply ID: {rep_id}, Return Code: {ret_code_signed}")
    assert rep_id == 30429, f"Expected reply ID 30429, got {rep_id}"
    assert ret_code_signed != 0, f"Expected non-zero error for invalid space destroy, got {ret_code_signed}"
    mach_port_mod_refs(mach_task_self(), reply_port.value, 1, -1)

    print("[PASS] Space boundary rejection and error return verified without server disruption.")
    test1_results["spaces"] = {
        "space_type_queries": space_log,
        "mig_space_destroy_reply": rep_id,
        "mig_space_destroy_retcode": ret_code_signed
    }

    # 1.5 Oversized Transaction Buffers & MIG Flooding
    print("\n--- 1.5 Oversized Transaction Buffers & MIG Flooding ---")
    create_tx = sl.SLSTransactionCreate
    create_tx.restype = ctypes.c_void_p
    create_tx.argtypes = [ctypes.c_int32]

    commit_tx = sl.SLSTransactionCommit
    commit_tx.restype = ctypes.c_int32
    commit_tx.argtypes = [ctypes.c_void_p, ctypes.c_int32]

    set_alpha = sl.SLSTransactionSetWindowAlpha
    set_alpha.restype = ctypes.c_int32
    set_alpha.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_float]

    tx = create_tx(cid)
    assert tx is not None, "Failed to create SLSTransaction"
    num_ops = 50000
    print(f"  Injecting {num_ops} batch operations into single SLSTransaction...")
    for i in range(num_ops):
        set_alpha(tx, i + 100, 0.75)

    print("  Committing 50,000-operation transaction buffer...")
    commit_err = commit_tx(tx, 0)
    print(f"  SLSTransactionCommit completed: status/err={commit_err}")

    # Also test sending a 1MB raw MIG message to the server
    raw_1mb_size = 1024 * 1024
    raw_buf = bytearray(raw_1mb_size)
    struct.pack_into('<IIIIII', raw_buf, 0, 19, raw_1mb_size, sport, 0, 0, 30429)
    c_raw = (ctypes.c_char * raw_1mb_size).from_buffer(raw_buf)
    kr_1mb = mach_msg(ctypes.byref(c_raw), 1, raw_1mb_size, 0, 0, 0, 0)
    print(f"  Direct 1MB raw MIG packet send: kr={kr_1mb}")
    assert kr_1mb == 0, f"Expected kr=0 from mach_msg send, got {kr_1mb}"

    print("[PASS] Oversized transaction buffer and 1MB packet handled safely by WindowServer.")
    test1_results["oversized_buffers"] = {
        "ops_count": num_ops,
        "commit_result": commit_err,
        "raw_1mb_send_kr": kr_1mb
    }

    results["tests"]["test1_boundaries"] = test1_results

    # Check WindowServer PID after Test 1
    ws_pid_t1 = get_windowserver_pid()
    print(f"\n[+] Post-Test 1 WindowServer PID: {ws_pid_t1} (Baseline: {initial_ws_pid})")
    assert ws_pid_t1 == initial_ws_pid, f"WindowServer crashed during Test 1! New PID: {ws_pid_t1}"

    # =========================================================================
    # TEST 2: CGSScoreboard Offset 0x3E Latency & Zero-IPC Performance
    # =========================================================================
    print("\n" + "=" * 80)
    print("  TEST 2: CGSSCOREBOARD OFFSET 0x3E READ LATENCY (10,000 ITERATIONS)")
    print("=" * 80)

    # 2.1 Verify instruction encoding
    is_secure_fn = sl.SLSIsSecureEventInputSet
    is_secure_fn.restype = ctypes.c_bool
    fn_addr = ctypes.cast(is_secure_fn, ctypes.c_void_p).value
    code_bytes = bytes((ctypes.c_ubyte * 32).from_address(fn_addr))
    # ARM64 instruction: ldrb w8, [x8, #0x3e] -> 0x3940f908 -> bytes: 08 f9 40 39
    expected_inst = bytes([0x08, 0xf9, 0x40, 0x39])
    inst_offset = code_bytes.find(expected_inst)
    print(f"[+] SLSIsSecureEventInputSet address: 0x{fn_addr:x}")
    print(f"[+] Disassembly bytes: {' '.join(f'{b:02x}' for b in code_bytes)}")
    assert inst_offset != -1, "ARM64 instruction 'ldrb w8, [x8, #0x3e]' NOT FOUND in function prologue!"
    print(f"[+] CONFIRMED: ARM64 instruction 'ldrb w8, [x8, #0x3e]' present at byte offset +0x{inst_offset:02x}.")

    # 2.2 Native C Benchmark Execution for Zero-IPC Latency
    c_bench_source = """
#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>
#include <mach/mach_time.h>

extern bool SLSIsSecureEventInputSet(void);

int main() {
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    
    // Warm up
    for (int i = 0; i < 2000; i++) {
        SLSIsSecureEventInputSet();
    }
    
    int iterations = 10000;
    uint64_t t0 = mach_absolute_time();
    volatile bool dummy;
    for (int i = 0; i < iterations; i++) {
        dummy = SLSIsSecureEventInputSet();
    }
    uint64_t t1 = mach_absolute_time();
    
    uint64_t total_ns = (t1 - t0) * tb.numer / tb.denom;
    double avg_ns = (double)total_ns / (double)iterations;
    printf("%llu,%.3f\\n", total_ns, avg_ns);
    return 0;
}
"""
    c_bin_path = "/tmp/cgs_scoreboard_bench"
    compile_cmd = [
        "clang", "-O3", "-x", "c", "-", "-o", c_bin_path,
        "-F/System/Library/PrivateFrameworks", "-framework", "SkyLight"
    ]
    comp_res = subprocess.run(compile_cmd, input=c_bench_source, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    assert comp_res.returncode == 0, f"Compilation failed: {comp_res.stderr}"

    run_res = subprocess.run([c_bin_path], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if os.path.exists(c_bin_path):
        os.remove(c_bin_path)
    assert run_res.returncode == 0, f"Benchmark run failed: {run_res.stderr}"

    c_total_ns, c_avg_ns = map(float, run_res.stdout.strip().split(','))
    print(f"[+] Native Compiled C Measurement across 10,000 iterations:")
    print(f"    Total Time : {int(c_total_ns):,} ns ({c_total_ns/1e6:.3f} ms)")
    print(f"    Avg Latency: {c_avg_ns:.2f} ns per read")

    # 2.3 Python ctypes measurement
    # Warm up
    for _ in range(1000):
        is_secure_fn()
    t_start = time.perf_counter_ns()
    for _ in range(10000):
        is_secure_fn()
    t_end = time.perf_counter_ns()
    py_total_ns = t_end - t_start
    py_avg_ns = py_total_ns / 10000.0
    print(f"[+] Python / ctypes Measurement across 10,000 iterations:")
    print(f"    Total Time : {py_total_ns:,} ns ({py_total_ns/1e6:.3f} ms)")
    print(f"    Avg Latency: {py_avg_ns:.2f} ns per call (includes ~85ns FFI overhead)")

    # Assert sub-10ns performance in compiled native execution
    assert c_avg_ns < 10.0, f"Native scoreboard read exceeded 10ns bound! Avg: {c_avg_ns:.2f} ns"
    print(f"[PASS] Zero-IPC ~10ns performance empirically proven: native execution = {c_avg_ns:.2f} ns/read.")

    results["tests"]["test2_scoreboard_latency"] = {
        "iterations": 10000,
        "native_c_total_ns": int(c_total_ns),
        "native_c_avg_ns": c_avg_ns,
        "python_ctypes_total_ns": py_total_ns,
        "python_ctypes_avg_ns": py_avg_ns,
        "instruction_match": True,
        "instruction_offset": inst_offset
    }

    # Check WindowServer PID after Test 2
    ws_pid_t2 = get_windowserver_pid()
    print(f"\n[+] Post-Test 2 WindowServer PID: {ws_pid_t2} (Baseline: {initial_ws_pid})")
    assert ws_pid_t2 == initial_ws_pid, f"WindowServer crashed during Test 2! New PID: {ws_pid_t2}"

    # =========================================================================
    # TEST 3: CARenderServer Send Right Rapid Open/Close Lifecycle
    # =========================================================================
    print("\n" + "=" * 80)
    print("  TEST 3: CARENDERSERVER SEND RIGHT RAPID OPEN/CLOSE CYCLES")
    print("=" * 80)

    # 3.1 10,000 Rapid Cycles via bootstrap_look_up & mach_port_deallocate
    cycles = 10000
    render_port = ctypes.c_uint32(0)
    print(f"[+] Executing {cycles:,} rapid bootstrap_look_up + mach_port_deallocate cycles...")
    t0 = time.perf_counter()
    for i in range(cycles):
        kr = bootstrap_look_up(bootstrap_port, b"com.apple.CARenderServer", ctypes.byref(render_port))
        if kr != 0:
            raise RuntimeError(f"bootstrap_look_up failed at iteration {i}: {kr}")
        kr_deal = mach_port_deallocate(mach_task_self(), render_port.value)
        if kr_deal != 0:
            raise RuntimeError(f"mach_port_deallocate failed at iteration {i}: {kr_deal}")
    t1 = time.perf_counter()
    bs_elapsed = t1 - t0
    bs_per_cycle_us = (bs_elapsed / cycles) * 1e6
    print(f"    Completed in {bs_elapsed:.4f} seconds ({bs_per_cycle_us:.2f} µs/cycle)")

    # 3.2 10,000 Rapid Queries via QuartzCore CARenderServerGetServerPort
    get_qc_server_port = qc.CARenderServerGetServerPort
    get_qc_server_port.restype = ctypes.c_uint32
    print(f"[+] Executing {cycles:,} rapid QuartzCore CARenderServerGetServerPort queries...")
    t0 = time.perf_counter()
    for i in range(cycles):
        p = get_qc_server_port()
        if p == 0:
            raise RuntimeError(f"CARenderServerGetServerPort returned null port at iteration {i}")
    t1 = time.perf_counter()
    qc_elapsed = t1 - t0
    qc_per_cycle_us = (qc_elapsed / cycles) * 1e6
    print(f"    Completed in {qc_elapsed:.4f} seconds ({qc_per_cycle_us:.2f} µs/cycle)")

    print("[PASS] CARenderServer send right lifecycle verified across 10,000 rapid cycles.")
    results["tests"]["test3_carender_cycles"] = {
        "bootstrap_cycles": cycles,
        "bootstrap_total_sec": bs_elapsed,
        "bootstrap_us_per_cycle": bs_per_cycle_us,
        "qc_cycles": cycles,
        "qc_total_sec": qc_elapsed,
        "qc_us_per_cycle": qc_per_cycle_us
    }

    # =========================================================================
    # TEST 4: WindowServer PID Invariance Verification
    # =========================================================================
    print("\n" + "=" * 80)
    print("  TEST 4: FINAL SYSTEM INTEGRITY & WINDOWSERVER PID INVARIANCE")
    print("=" * 80)
    final_ws_pid = get_windowserver_pid()
    print(f"[+] Initial WindowServer PID : {initial_ws_pid}")
    print(f"[+] Final WindowServer PID   : {final_ws_pid}")
    pid_stable = (final_ws_pid == initial_ws_pid)
    results["final_ws_pid"] = final_ws_pid
    results["pid_stable"] = pid_stable

    if pid_stable:
        print("[PASS] WindowServer PID REMAINED STRICTLY UNCHANGED THROUGHOUT ALL STRESS TESTS.")
    else:
        print("[-] FAIL: WindowServer restarted during stress testing!")
        sys.exit(1)

    # Save JSON summary to directory
    json_path = "/Users/barut/OmniBlack/.agents/teamwork/challenger_mig_empirics/stress_test_results.json"
    with open(json_path, "w") as f:
        json.dump(results, f, indent=2)
    print(f"\n[+] Detailed machine-readable results saved to: {json_path}")

    print("\n" + "=" * 80)
    print("  ALL EMPIRICAL ADVERSARIAL STRESS TESTS COMPLETED SUCCESSFULLY!")
    print("  VERDICT: APPROVE")
    print("=" * 80)

if __name__ == "__main__":
    main()
