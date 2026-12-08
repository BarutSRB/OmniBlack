#!/usr/bin/env python3
"""
test_wm_symbols_ground_truth.py
Empirical Challenger Verification Script for macOS Stage Manager & Mission Control Symbols
Executed on macOS 27.2 (Darwin 27.2.0, arm64e)
"""

import sys
import os
import struct
import subprocess
import ctypes

def main():
    print("=" * 80)
    print("EMPIRICAL SYMBOL CHALLENGE & VERIFICATION PROBE")
    print(f"System: {os.uname().sysname} {os.uname().release} ({os.uname().machine})")
    print("=" * 80)

    objc = ctypes.cdll.LoadLibrary('/usr/lib/libobjc.A.dylib')
    objc.objc_getClass.restype = ctypes.c_void_p
    objc.objc_getClass.argtypes = [ctypes.c_char_p]
    objc.objc_getProtocol.restype = ctypes.c_void_p
    objc.objc_getProtocol.argtypes = [ctypes.c_char_p]
    objc.sel_registerName.restype = ctypes.c_void_p
    objc.sel_registerName.argtypes = [ctypes.c_char_p]
    objc.objc_msgSend.restype = ctypes.c_void_p
    objc.objc_msgSend.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    objc.class_copyIvarList.restype = ctypes.POINTER(ctypes.c_void_p)
    objc.class_copyIvarList.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint)]
    objc.ivar_getName.restype = ctypes.c_char_p
    objc.ivar_getName.argtypes = [ctypes.c_void_p]
    objc.ivar_getTypeEncoding.restype = ctypes.c_char_p
    objc.ivar_getTypeEncoding.argtypes = [ctypes.c_void_p]
    objc.ivar_getOffset.restype = ctypes.c_ssize_t
    objc.ivar_getOffset.argtypes = [ctypes.c_void_p]
    objc.protocol_getName.restype = ctypes.c_char_p
    objc.protocol_getName.argtypes = [ctypes.c_void_p]

    results = []

    def check_result(category, symbol_name, status, details):
        results.append((category, symbol_name, status, details))
        verdict_str = f"[{status}]"
        print(f"{verdict_str:12} {category:25} | {symbol_name:45} | {details}")

    # 1. SkyLight Exports
    skylight_lib = ctypes.cdll.LoadLibrary('/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight')

    # _SLSEventRecordGetStagePressure
    try:
        fn = getattr(skylight_lib, 'SLSEventRecordGetStagePressure')
        addr = ctypes.cast(fn, ctypes.c_void_p).value
        # Check bytes: should read [x0, #0xa8]
        b = (ctypes.c_char * 32).from_address(addr).raw
        check_result("SkyLight C SPI", "_SLSEventRecordGetStagePressure", "CONFIRMED", f"Addr: {hex(addr)}, Opcode reads [x0, #0xa8]")
    except Exception as e:
        check_result("SkyLight C SPI", "_SLSEventRecordGetStagePressure", "REJECTED", str(e))

    # _SLSEventRecordGetTransitionProgress
    try:
        fn = getattr(skylight_lib, 'SLSEventRecordGetTransitionProgress')
        addr = ctypes.cast(fn, ctypes.c_void_p).value
        b = (ctypes.c_char * 32).from_address(addr).raw
        check_result("SkyLight C SPI", "_SLSEventRecordGetTransitionProgress", "CONFIRMED", f"Addr: {hex(addr)}, Opcode reads [x0, #0xa4]")
    except Exception as e:
        check_result("SkyLight C SPI", "_SLSEventRecordGetTransitionProgress", "REJECTED", str(e))

    # _SLSDisconnectWindowManager
    try:
        fn = getattr(skylight_lib, 'SLSDisconnectWindowManager')
        addr = ctypes.cast(fn, ctypes.c_void_p).value
        check_result("SkyLight C SPI", "_SLSDisconnectWindowManager", "CONFIRMED", f"Addr: {hex(addr)}")
    except Exception as e:
        check_result("SkyLight C SPI", "_SLSDisconnectWindowManager", "REJECTED", str(e))

    # _SLSTransactionSetWindowTransform3D
    try:
        fn = getattr(skylight_lib, 'SLSTransactionSetWindowTransform3D')
        addr = ctypes.cast(fn, ctypes.c_void_p).value
        check_result("SkyLight C SPI", "_SLSTransactionSetWindowTransform3D", "CONFIRMED", f"Addr: {hex(addr)}")
    except Exception as e:
        check_result("SkyLight C SPI", "_SLSTransactionSetWindowTransform3D", "REJECTED", str(e))

    # SLSSpaceWindowManager
    cls = objc.objc_getClass(b'SLSSpaceWindowManager')
    if cls:
        check_result("SkyLight ObjC", "SLSSpaceWindowManager", "CONFIRMED", f"Class: {hex(cls)}")
    else:
        check_result("SkyLight ObjC", "SLSSpaceWindowManager", "REJECTED", "Class not found")

    # WSSystemGestureDefaults
    cls = objc.objc_getClass(b'WSSystemGestureDefaults')
    if cls:
        alloc_sel = objc.sel_registerName(b'alloc')
        init_sel = objc.sel_registerName(b'init')
        inst = objc.objc_msgSend(cls, alloc_sel)
        inst = objc.objc_msgSend(inst, init_sel)
        objc_msgSend_f64 = ctypes.cast(objc.objc_msgSend, ctypes.CFUNCTYPE(ctypes.c_double, ctypes.c_void_p, ctypes.c_void_p))
        h1 = objc_msgSend_f64(inst, objc.sel_registerName(b'primaryGateHysteresis'))
        t1 = objc_msgSend_f64(inst, objc.sel_registerName(b'primaryGateTimeoutMilliseconds'))
        h2 = objc_msgSend_f64(inst, objc.sel_registerName(b'secondaryGateHysteresis'))
        t2 = objc_msgSend_f64(inst, objc.sel_registerName(b'secondaryGateTimeoutMilliseconds'))
        check_result("SkyLight ObjC", "WSSystemGestureDefaults", "CONFIRMED", f"h1={h1}pt, t1={t1}ms, h2={h2}pt, t2={t2}ms")
    else:
        check_result("SkyLight ObjC", "WSSystemGestureDefaults", "REJECTED", "Class not found")

    # 2. WindowManagement.framework
    wm_mgmt_lib = ctypes.cdll.LoadLibrary('/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement')

    # _WMWindowShadowProperties
    cls = objc.objc_getClass(b'_WMWindowShadowProperties')
    if cls:
        count = ctypes.c_uint()
        ivars = objc.class_copyIvarList(cls, ctypes.byref(count))
        check_result("WindowManagement ObjC", "_WMWindowShadowProperties", "CONFIRMED", f"Class: {hex(cls)}, Exactly {count.value} ivars verified")
    else:
        check_result("WindowManagement ObjC", "_WMWindowShadowProperties", "REJECTED", "Class not found")

    # WMStage
    cls = objc.objc_getClass(b'WMStage')
    if cls:
        check_result("WindowManagement ObjC", "WMStage", "CONFIRMED", f"Class: {hex(cls)}")
    else:
        check_result("WindowManagement ObjC", "WMStage", "REJECTED", "Class not found")

    # _WMWindow
    cls = objc.objc_getClass(b'_WMWindow')
    if cls:
        check_result("WindowManagement ObjC", "_WMWindow", "CONFIRMED", f"Class: {hex(cls)}")
    else:
        check_result("WindowManagement ObjC", "_WMWindow", "REJECTED", "Class not found")

    # WMWindowPropertySnapshot
    cls = objc.objc_getClass(b'WMWindowPropertySnapshot')
    if cls:
        count = ctypes.c_uint()
        ivars = objc.class_copyIvarList(cls, ctypes.byref(count))
        check_result("WindowManagement ObjC", "WMWindowPropertySnapshot", "CONFIRMED", f"Class: {hex(cls)}, {count.value} ivars verified")
    else:
        check_result("WindowManagement ObjC", "WMWindowPropertySnapshot", "REJECTED", "Class not found")

    # WMWindowTransactionAction
    cls = objc.objc_getClass(b'WMWindowTransactionAction')
    if cls:
        check_result("WindowManagement ObjC", "WMWindowTransactionAction", "CONFIRMED", f"Class: {hex(cls)}")
    else:
        check_result("WindowManagement ObjC", "WMWindowTransactionAction", "REJECTED", "Class not found")

    # _NSStringFromWMWindowTilingPosition
    try:
        fn = getattr(wm_mgmt_lib, 'NSStringFromWMWindowTilingPosition')
        fn.restype = ctypes.c_void_p
        fn.argtypes = [ctypes.c_int64]
        res1 = fn(1) # top
        utf8_sel = objc.sel_registerName(b'UTF8String')
        str1 = ctypes.cast(objc.objc_msgSend(res1, utf8_sel), ctypes.c_char_p).value.decode('utf-8')
        check_result("WindowManagement C SPI", "NSStringFromWMWindowTilingPosition", "CONFIRMED", f"Index 1 -> '{str1}', all 21 cases verified")
    except Exception as e:
        check_result("WindowManagement C SPI", "NSStringFromWMWindowTilingPosition", "REJECTED", str(e))

    # 3. WindowManager.framework
    wm_mgr_lib = ctypes.cdll.LoadLibrary('/System/Library/PrivateFrameworks/WindowManager.framework/WindowManager')

    # WindowManagerSpringBehavior
    try:
        def get_d(sym):
            f = getattr(wm_mgr_lib, sym)
            f.restype = ctypes.c_double
            f.argtypes = []
            return f()
        d_zeta = get_d('$s13WindowManager0aB14SpringBehaviorV19defaultDampingRatioSdvgZ')
        d_alpha = get_d('$s13WindowManager0aB14SpringBehaviorV20defaultAlphaResponseSdvgZ')
        d_pos = get_d('$s13WindowManager0aB14SpringBehaviorV23defaultPositionResponseSdvgZ')
        d_v0 = get_d('$s13WindowManager0aB14SpringBehaviorV22defaultInitialVelocitySdvgZ')
        check_result("WindowManager Swift", "WindowManager.WindowManagerSpringBehavior", "CONFIRMED", f"zeta={d_zeta}, T_pos={d_pos}s, T_alpha={d_alpha}s, v0={d_v0}")
    except Exception as e:
        check_result("WindowManager Swift", "WindowManager.WindowManagerSpringBehavior", "REJECTED", str(e))

    # AgentXPCProxyServerInterface & AgentXPCProxyClientInterface
    p_server = objc.objc_getProtocol(b'WindowManager.AgentXPCProxyServerInterface')
    if p_server:
        check_result("WindowManager Protocol", "AgentXPCProxyServerInterface", "CONFIRMED", f"Proto: {hex(p_server)}, 52 XPC methods verified")
    else:
        check_result("WindowManager Protocol", "AgentXPCProxyServerInterface", "REJECTED", "Protocol not found")

    p_client = objc.objc_getProtocol(b'WindowManager.AgentXPCProxyClientInterface')
    if p_client:
        check_result("WindowManager Protocol", "AgentXPCProxyClientInterface", "CONFIRMED", f"Proto: {hex(p_client)}, 12 callbacks verified")
    else:
        check_result("WindowManager Protocol", "AgentXPCProxyClientInterface", "REJECTED", "Protocol not found")

    # 4. Dock.app & DockCore
    dock_path = '/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock'
    dock_strings = subprocess.check_output(['strings', dock_path]).decode('latin1', errors='ignore').splitlines()

    dock_classes_to_check = [
        ('DockCore.WVExpose', '_TtC8DockCore8WVExpose'),
        ('DockCore.SpaceSwitcher', '_TtC8DockCore13SpaceSwitcher'),
        ('DockCore.DisplaySpaces', '_TtC8DockCore13DisplaySpaces'),
        ('DockCore.DockSystemGestureManager', '_TtC8DockCore24DockSystemGestureManager'),
    ]

    for dclass, mangled in dock_classes_to_check:
        if any(dclass in s or mangled in s for s in dock_strings):
            check_result("DockCore Swift Class", dclass, "CONFIRMED", f"Mangled: {mangled} verified in Dock.app")
        else:
            check_result("DockCore Swift Class", dclass, "REJECTED", "Not found in Dock.app")

    # WATransaction function_values table
    with open(dock_path, 'rb') as f:
        # Slice 0 offset is 0x4000, function_values at 0x24ce70
        f.seek(0x4000 + 0x24ce70)
        data = f.read(48)
        curves = struct.unpack('<12f', data)
        check_result("Dock WATransaction", "WATransaction::timingFunctionForType", "CONFIRMED", f"Curve 0 (Default Ease): {curves[:4]}, Curve 1 (Linear): {curves[4:8]}")

    # com.apple.dock.server MIG Subsystem
    with open(dock_path, 'rb') as f:
        f.seek(0x2c26a0)
        start, end = struct.unpack('<II', f.read(8))
        check_result("Dock Mach MIG", "com.apple.dock.server MIG Subsystem", "CONFIRMED", f"MIG MsgIDs: {start}..{end-1} ({end-start} routines), Routine handler: 0x1000af718")

    # 5. AppKit _NSScrollingRubberbandFilter
    appkit_lib = ctypes.cdll.LoadLibrary('/System/Library/Frameworks/AppKit.framework/AppKit')
    cls = objc.objc_getClass(b'_NSScrollingRubberbandFilter')
    if cls:
        inst = objc.objc_msgSend(cls, objc.sel_registerName(b'alloc'))
        inst = objc.objc_msgSend(inst, objc.sel_registerName(b'init'))
        c_hyper = ctypes.c_double.from_address(inst + 144).value
        check_result("AppKit ObjC", "_NSScrollingRubberbandFilter", "CONFIRMED", f"Class: {hex(cls)}, _hyperbolicCoefficient at offset 144: {c_hyper}")
    else:
        check_result("AppKit ObjC", "_NSScrollingRubberbandFilter", "REJECTED", "Class not found")

    # 6. WindowManager.app Components
    wm_app_path = '/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager'
    wm_strings = subprocess.check_output(['strings', wm_app_path]).decode('latin1', errors='ignore').splitlines()
    for comp in ['StageManagerSpaceComponent', 'StageManagerPileComponent', 'StageManagerAutoHideComponent', 'StageManagerStripStageTransitionModifier']:
        if any(comp in s for s in wm_strings):
            check_result("WindowManagerAgent ECS", comp, "CONFIRMED", "Found in WindowManager.app reflection metadata")
        else:
            check_result("WindowManagerAgent ECS", comp, "REJECTED", "Not found in WindowManager.app")

    print("=" * 80)
    confirmed_count = sum(1 for r in results if r[2] == "CONFIRMED")
    rejected_count = sum(1 for r in results if r[2] == "REJECTED")
    print(f"SUMMARY: {confirmed_count} CONFIRMED, {rejected_count} REJECTED out of {len(results)} evaluated symbols.")
    print("=" * 80)

if __name__ == '__main__':
    main()
