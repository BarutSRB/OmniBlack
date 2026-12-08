#!/usr/bin/python3
"""
probe_compositor_surfaces.py - Empirical Compositor & Surface Integration Probe

Validates:
1. CARenderServer service lookup via Mach bootstrap ('com.apple.CARenderServer')
   and private QuartzCore SPI 'CARenderServerGetServerPort()'.
2. CAContext creation and client-server contracting:
   - Dynamic binding to active CGSConnectionID
   - Global 32-bit contextId assignment
   - CALayer model hierarchy attachment and CATransaction commit
3. IOSurface backing store property inspection:
   - Zero-copy kernel surface allocation via IOSurfaceCreate
   - Property validation: ID, width, height, bytesPerRow, pixelFormat ('BGRA'), allocSize
   - Global lookup by surface ID via IOSurfaceLookup
"""

import sys
import os
import ctypes
import objc
from Foundation import NSDictionary, NSNumber
from Quartz import CAContext, CALayer, CATransaction

def print_section(title):
    print(f"\n{'='*75}\n  {title}\n{'='*75}")

def test_carender_server_lookup():
    print_section("1. CARenderServer Mach Port & Service Lookup")
    
    # Check via libc bootstrap_look_up
    libc = ctypes.CDLL("/usr/lib/libc.dylib")
    bootstrap_port = ctypes.c_uint32.in_dll(libc, "bootstrap_port").value
    bootstrap_look_up = libc.bootstrap_look_up
    bootstrap_look_up.argtypes = [ctypes.c_uint32, ctypes.c_char_p, ctypes.POINTER(ctypes.c_uint32)]
    bootstrap_look_up.restype = ctypes.c_int
    
    bs_render_port = ctypes.c_uint32(0)
    kr = bootstrap_look_up(bootstrap_port, b"com.apple.CARenderServer", ctypes.byref(bs_render_port))
    print(f"[+] bootstrap_look_up('com.apple.CARenderServer'): kr={kr}, port={bs_render_port.value}")
    assert kr == 0, f"Failed to resolve com.apple.CARenderServer: kr={kr}"
    assert bs_render_port.value != 0, "CARenderServer port is 0"
    
    # Check via QuartzCore SPI CARenderServerGetServerPort
    qc = ctypes.CDLL("/System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore")
    get_server_port = qc.CARenderServerGetServerPort
    get_server_port.restype = ctypes.c_uint32
    
    qc_port = get_server_port()
    print(f"[+] QuartzCore CARenderServerGetServerPort(): port={qc_port}")
    assert qc_port != 0, "CARenderServerGetServerPort returned null port"
    
    # Introspect CARenderServerIsRunning
    if hasattr(qc, "CARenderServerIsRunning"):
        is_running_fn = qc.CARenderServerIsRunning
        is_running_fn.restype = ctypes.c_bool
        running = is_running_fn()
        print(f"[+] CARenderServerIsRunning(): {running}")
    
    print("[PASS] CARenderServer lookup and Mach communication endpoints verified.")
    return True

def test_cacontext_lifecycle():
    print_section("2. CAContext Lifecycle & Cross-Process Scene Graph Contract")
    
    sl = ctypes.CDLL("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight")
    cid = sl.CGSMainConnectionID()
    print(f"[+] Active SkyLight CGSConnectionID: {cid}")
    assert cid > 0, "Invalid CGSConnectionID"
    
    # Create CAContext bound to CGS connection
    context = CAContext.contextWithCGSConnection_options_(cid, None)
    print(f"[+] Instantiated CAContext: {context}")
    assert context is not None, "Failed to instantiate CAContext"
    
    ctx_id = context.contextId()
    print(f"[+] Generated 32-bit Global contextId: {ctx_id} (0x{ctx_id:08x})")
    assert ctx_id > 0, f"Invalid contextId: {ctx_id}"
    
    # Attach root CALayer
    root_layer = CALayer.layer()
    root_layer.setBounds_(((0.0, 0.0), (1280.0, 800.0)))
    context.setLayer_(root_layer)
    attached_layer = context.layer()
    print(f"[+] Attached CALayer hierarchy root: {attached_layer}, bounds: {attached_layer.bounds()}")
    assert attached_layer is not None, "Root layer failed to attach to CAContext"
    
    # Commit transaction to send command buffer
    CATransaction.begin()
    root_layer.setOpacity_(0.95)
    CATransaction.commit()
    CATransaction.flush()
    print("[+] CATransaction committed and flushed command stream to render pipeline.")
    
    print("[PASS] CAContext allocation and CALayer scene graph binding verified.")
    return True

def test_iosurface_properties():
    print_section("3. IOSurface Zero-Copy Backing Store Property Inspection")
    
    iosurface = ctypes.CDLL("/System/Library/Frameworks/IOSurface.framework/Versions/A/IOSurface")
    cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation")
    
    IOSurfaceCreate = iosurface.IOSurfaceCreate
    IOSurfaceCreate.restype = ctypes.c_void_p
    IOSurfaceCreate.argtypes = [ctypes.c_void_p]
    
    IOSurfaceGetID = iosurface.IOSurfaceGetID
    IOSurfaceGetID.restype = ctypes.c_uint32
    IOSurfaceGetID.argtypes = [ctypes.c_void_p]
    
    IOSurfaceGetWidth = iosurface.IOSurfaceGetWidth
    IOSurfaceGetWidth.restype = ctypes.c_size_t
    IOSurfaceGetWidth.argtypes = [ctypes.c_void_p]
    
    IOSurfaceGetHeight = iosurface.IOSurfaceGetHeight
    IOSurfaceGetHeight.restype = ctypes.c_size_t
    IOSurfaceGetHeight.argtypes = [ctypes.c_void_p]
    
    IOSurfaceGetBytesPerRow = iosurface.IOSurfaceGetBytesPerRow
    IOSurfaceGetBytesPerRow.restype = ctypes.c_size_t
    IOSurfaceGetBytesPerRow.argtypes = [ctypes.c_void_p]
    
    IOSurfaceGetPixelFormat = iosurface.IOSurfaceGetPixelFormat
    IOSurfaceGetPixelFormat.restype = ctypes.c_uint32
    IOSurfaceGetPixelFormat.argtypes = [ctypes.c_void_p]
    
    IOSurfaceGetAllocSize = iosurface.IOSurfaceGetAllocSize
    IOSurfaceGetAllocSize.restype = ctypes.c_size_t
    IOSurfaceGetAllocSize.argtypes = [ctypes.c_void_p]
    
    IOSurfaceLookup = iosurface.IOSurfaceLookup
    IOSurfaceLookup.restype = ctypes.c_void_p
    IOSurfaceLookup.argtypes = [ctypes.c_uint32]
    
    CFRelease = cf.CFRelease
    CFRelease.argtypes = [ctypes.c_void_p]
    
    # 0x42475241 = 'BGRA'
    bgra_format = 0x42475241
    target_width = 1920
    target_height = 1080
    bytes_per_elem = 4
    
    props = NSDictionary.dictionaryWithDictionary_({
        'IOSurfaceWidth': NSNumber.numberWithInt_(target_width),
        'IOSurfaceHeight': NSNumber.numberWithInt_(target_height),
        'IOSurfaceBytesPerElement': NSNumber.numberWithInt_(bytes_per_elem),
        'IOSurfacePixelFormat': NSNumber.numberWithUnsignedInt_(bgra_format),
        'IOSurfaceAllocSize': NSNumber.numberWithInt_(target_width * target_height * bytes_per_elem)
    })
    
    surf = IOSurfaceCreate(objc.pyobjc_id(props))
    print(f"[+] Allocated IOSurfaceRef: {hex(surf) if surf else 'NULL'}")
    assert surf is not None, "IOSurfaceCreate failed"
    
    try:
        surf_id = IOSurfaceGetID(surf)
        w = IOSurfaceGetWidth(surf)
        h = IOSurfaceGetHeight(surf)
        bpr = IOSurfaceGetBytesPerRow(surf)
        fmt = IOSurfaceGetPixelFormat(surf)
        alloc_size = IOSurfaceGetAllocSize(surf)
        
        print(f"[+] IOSurface ID: {surf_id} (0x{surf_id:x})")
        print(f"[+] Dimensions: {w} x {h} points (Requested: {target_width} x {target_height})")
        print(f"[+] Bytes Per Row: {bpr} bytes (Stride alignment: {bpr % 64 == 0})")
        print(f"[+] Allocation Size: {alloc_size} bytes (Expected >= {target_width * target_height * 4})")
        print(f"[+] Pixel Format: 0x{fmt:08x} ('BGRA' matches: {fmt == bgra_format})")
        
        assert surf_id > 0, "Invalid IOSurface ID"
        assert w == target_width, f"Width mismatch: {w} != {target_width}"
        assert h == target_height, f"Height mismatch: {h} != {target_height}"
        assert bpr >= target_width * bytes_per_elem, f"BytesPerRow too small: {bpr}"
        assert fmt == bgra_format, f"Format mismatch: 0x{fmt:08x}"
        assert alloc_size >= target_width * target_height * bytes_per_elem
        
        # Test cross-process / global lookup by ID
        lookup_ref = IOSurfaceLookup(surf_id)
        print(f"[+] IOSurfaceLookup({surf_id}): {hex(lookup_ref) if lookup_ref else 'NULL'}")
        assert lookup_ref is not None, f"Failed to look up IOSurface by ID {surf_id}"
        CFRelease(lookup_ref)
        
        print("[PASS] IOSurface hardware allocation, metadata invariants, and global lookup verified.")
    finally:
        CFRelease(surf)
        
    return True

def main():
    print("=" * 75)
    print("  OmniBlack Empirical Probe: Compositor Surfaces & CARenderServer")
    print("  Host: macOS 27.2 ARM64e | QuartzCore & IOSurface Shared Memory Handoff")
    print("=" * 75)
    
    success = True
    success = success and test_carender_server_lookup()
    success = success and test_cacontext_lifecycle()
    success = success and test_iosurface_properties()
    
    if success:
        print_section("COMPOSITOR SURFACES PROBE SUMMARY: ALL CHECKS PASSED (CODE 0)")
        sys.exit(0)
    else:
        print_section("COMPOSITOR SURFACES PROBE SUMMARY: FAILED")
        sys.exit(1)

if __name__ == "__main__":
    main()
