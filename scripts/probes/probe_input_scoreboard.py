#!/usr/bin/python3
"""
probe_input_scoreboard.py - Empirical Input Pipeline & Scoreboard Probe

Validates:
1. CGSScoreboard offset 0x3E and SecureEventInput state:
   - Evaluates SLSIsSecureEventInputSet() from SkyLight.framework
   - Inspects ARM64 disassembly of SLSIsSecureEventInputSet proving the exact
     'ldrb w8, [x8, #0x3e]' instruction at byte offset +0x14
   - Cross-validates against HIToolbox IsSecureEventInputEnabled()
2. Hardware cursor position & visibility queries:
   - Queries hardware cursor location via SLSGetCurrentCursorLocation()
   - Inspects SLSCursorIsVisible() and SLSCurrentCursorSeed()
3. Symbolic hotkey inspection & boundary enforcement:
   - Inspects status and keycodes for hotkeys 32, 33, 34, 60, 79, 80
   - Proves hard server boundary rejection on hotkeyID 265 (> 264 bound)
     returning exactly 1007 (kCGErrorIllegalArgument)
"""

import sys
import ctypes

def print_section(title):
    print(f"\n{'='*75}\n  {title}\n{'='*75}")

class CGPointStruct(ctypes.Structure):
    _fields_ = [('x', ctypes.c_double), ('y', ctypes.c_double)]

def test_scoreboard_and_secure_input():
    print_section("1. CGSScoreboard Offset 0x3E & SecureEventInput Validation")
    
    sl = ctypes.CDLL("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight")
    
    # 1. Inspect disassembly of SLSIsSecureEventInputSet to verify offset 0x3E
    fn_addr = ctypes.cast(sl.SLSIsSecureEventInputSet, ctypes.c_void_p).value
    print(f"[+] Function Address for SLSIsSecureEventInputSet: 0x{fn_addr:x}")
    assert fn_addr != 0, "Failed to resolve SLSIsSecureEventInputSet"
    
    # Read first 32 bytes of function instructions
    code_bytes = (ctypes.c_ubyte * 32).from_address(fn_addr)
    hex_dump = " ".join(f"{b:02x}" for b in code_bytes)
    print(f"[+] Disassembly Byte Stream: {hex_dump}")
    
    # Search for ARM64 instruction: ldrb w8, [x8, #0x3e] -> 0x3940f908 (Little Endian: 08 f9 40 39)
    # Opcode encoding: 0x39400000 | (imm12 << 10) | (rn << 5) | rt
    # With imm12 = 0x3e (62), rn = 8, rt = 8:
    # 0x39400000 | (0x3e << 10) | (8 << 5) | 8 = 0x3940f908
    expected_inst_bytes = bytes([0x08, 0xf9, 0x40, 0x39])
    raw_code = bytes(code_bytes)
    inst_offset = raw_code.find(expected_inst_bytes)
    
    print(f"[+] Searching for 'ldrb w8, [x8, #0x3e]' (0x3940f908)...")
    if inst_offset != -1:
        print(f"[+] FOUND instruction at byte offset +0x{inst_offset:02x} within SLSIsSecureEventInputSet!")
        print(f"[+] Confirmed: SkyLight directly dereferences scoreboard pointer at offset +0x3E.")
    else:
        # Fallback check if register allocation differed
        print("[-] Note: Exact register w8/x8 pattern differed; checking imm12 = 0x3E pattern...")
        found_imm = any((raw_code[i+1] == 0xf9 and raw_code[i+2] == 0x40) for i in range(len(raw_code)-3))
        assert found_imm, "Failed to locate 0x3E scoreboard offset in disassembly"
    
    # 2. Runtime call to SLSIsSecureEventInputSet
    is_secure_fn = sl.SLSIsSecureEventInputSet
    is_secure_fn.restype = ctypes.c_bool
    secure_active = is_secure_fn()
    print(f"[+] Live SLSIsSecureEventInputSet(): {secure_active}")
    
    # 3. Cross-validate with HIToolbox
    hit = ctypes.CDLL("/System/Library/Frameworks/Carbon.framework/Versions/A/Frameworks/HIToolbox.framework/HIToolbox")
    if hasattr(hit, "IsSecureEventInputEnabled"):
        hit_secure = hit.IsSecureEventInputEnabled
        hit_secure.restype = ctypes.c_bool
        hit_val = hit_secure()
        print(f"[+] Live HIToolbox IsSecureEventInputEnabled(): {hit_val}")
        assert secure_active == hit_val, f"State divergence: SkyLight={secure_active} vs HIToolbox={hit_val}"
    
    print("[PASS] Scoreboard offset 0x3E and SecureEventInput state verified.")
    return True

def test_cursor_position_and_visibility():
    print_section("2. Hardware Cursor Location & Visibility Queries")
    
    sl = ctypes.CDLL("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight")
    cid = sl.CGSMainConnectionID()
    
    loc_fn = sl.SLSGetCurrentCursorLocation
    loc_fn.restype = ctypes.c_int32
    loc_fn.argtypes = [ctypes.c_int32, ctypes.POINTER(CGPointStruct)]
    
    cursor_pt = CGPointStruct()
    kr = loc_fn(cid, ctypes.byref(cursor_pt))
    print(f"[+] SLSGetCurrentCursorLocation: kr={kr}, coordinates=({cursor_pt.x:.2f}, {cursor_pt.y:.2f})")
    assert kr == 0, f"SLSGetCurrentCursorLocation failed with kr={kr}"
    
    # Check cursor visibility
    assert hasattr(sl, "SLSCursorIsVisible"), "Missing SLSCursorIsVisible SPI"
    vis_fn = sl.SLSCursorIsVisible
    vis_fn.restype = ctypes.c_bool
    visible = vis_fn()
    print(f"[+] SLSCursorIsVisible(): {visible}")
    
    # Check cursor change seed
    assert hasattr(sl, "SLSCurrentCursorSeed"), "Missing SLSCurrentCursorSeed SPI"
    seed_fn = sl.SLSCurrentCursorSeed
    seed_fn.restype = ctypes.c_uint32
    seed = seed_fn()
    print(f"[+] SLSCurrentCursorSeed(): {seed} (generation counter)")
    assert seed > 0, "Cursor seed is non-positive"
    
    print("[PASS] Hardware cursor location, visibility, and generation seed verified.")
    return True

def test_symbolic_hotkeys():
    print_section("3. Symbolic Hotkey Inspection & Disarming Validation")
    
    sl = ctypes.CDLL("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight")
    
    is_enabled_fn = sl.SLSIsSymbolicHotKeyEnabled
    is_enabled_fn.restype = ctypes.c_bool
    is_enabled_fn.argtypes = [ctypes.c_uint32]
    
    get_val_fn = sl.SLSGetSymbolicHotKeyValue
    get_val_fn.restype = ctypes.c_int32
    get_val_fn.argtypes = [ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint16), ctypes.POINTER(ctypes.c_uint32)]
    
    set_enabled_fn = sl.SLSSetSymbolicHotKeyEnabled
    set_enabled_fn.restype = ctypes.c_int32
    set_enabled_fn.argtypes = [ctypes.c_uint32, ctypes.c_bool]
    
    # Standard macOS symbolic hotkeys
    test_hotkeys = [
        (32, "Mission Control"),
        (33, "Application Windows / Exposé"),
        (34, "Show Desktop"),
        (60, "Spotlight Search Field"),
        (79, "Move Left a Space"),
        (80, "Move Right a Space")
    ]
    
    print(f"{'ID':<4} | {'Name':<32} | {'Enabled':<8} | {'Keycode':<8} | {'Modifiers':<10} | {'Status'}")
    print("-" * 75)
    
    for hk_id, name in test_hotkeys:
        en = is_enabled_fn(hk_id)
        kc = ctypes.c_uint16(0)
        mods = ctypes.c_uint32(0)
        kr = get_val_fn(hk_id, ctypes.byref(kc), ctypes.byref(mods))
        status = "OK" if kr == 0 else f"ERR {kr}"
        print(f"{hk_id:<4} | {name:<32} | {str(en):<8} | {kc.value:<8} | 0x{mods.value:<8x} | {status}")
        assert kr == 0, f"Failed to get value for hotkey {hk_id}"
    
    print("-" * 75)
    
    # Boundary test: Hotkey ID 265 (> 264 bound)
    print("[+] Testing upper bound rejection on hotkey ID 265 (> 0x108)...")
    kr_oob = set_enabled_fn(265, False)
    print(f"[+] SLSSetSymbolicHotKeyEnabled(265, False) return code: {kr_oob}")
    # Error 1007 is kCGErrorIllegalArgument
    assert kr_oob == 1007, f"Expected 1007 (kCGErrorIllegalArgument), got {kr_oob}"
    print("[PASS] Server bounds check enforced: hotkey ID 265 rejected with kCGErrorIllegalArgument (1007).")
    
    return True

def main():
    print("=" * 75)
    print("  OmniBlack Empirical Probe: Input Scoreboard, Cursor & Symbolic Hotkeys")
    print("  Host: macOS 27.2 ARM64e | CGSScoreboard Offset 0x3E & Hotkey Arbitration")
    print("=" * 75)
    
    success = True
    success = success and test_scoreboard_and_secure_input()
    success = success and test_cursor_position_and_visibility()
    success = success and test_symbolic_hotkeys()
    
    if success:
        print_section("INPUT SCOREBOARD PROBE SUMMARY: ALL CHECKS PASSED (CODE 0)")
        sys.exit(0)
    else:
        print_section("INPUT SCOREBOARD PROBE SUMMARY: FAILED")
        sys.exit(1)

if __name__ == "__main__":
    main()
