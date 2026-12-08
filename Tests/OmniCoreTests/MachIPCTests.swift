import Testing
import Foundation
import CoreGraphics
import OmniBridge
@testable import OmniCore

extension Phase5IntegrationTests {
    @Suite("OmniCore Mach IPC Real Deserialization & Dispatch Tests")
    struct MachIPCTests {

    // Helper class for recording C callbacks
    final class CallbackRecorder: @unchecked Sendable {
        private let lock = NSLock()
        var bounces: [(bundleID: String, op: Int32)] = []
        var minimizes: [(wid: UInt32, title: String, txId: Int32)] = []
        var restores: [(wid: UInt32, orderWid: UInt32, op: Int32, txId: Int32)] = []
        var getDesktopHandler: ((UInt32, String) -> String?)?
        var setDesktops: [(displayId: UInt32, spaceUUID: String, path: String)] = []

        func clear() {
            lock.lock()
            defer { lock.unlock() }
            bounces.removeAll()
            minimizes.removeAll()
            restores.removeAll()
            getDesktopHandler = nil
            setDesktops.removeAll()
        }

        func recordBounce(bundleID: String, op: Int32) {
            lock.lock()
            defer { lock.unlock() }
            bounces.append((bundleID, op))
        }

        func recordMinimize(wid: UInt32, title: String, txId: Int32) {
            lock.lock()
            defer { lock.unlock() }
            minimizes.append((wid, title, txId))
        }

        func recordRestore(wid: UInt32, orderWid: UInt32, op: Int32, txId: Int32) {
            lock.lock()
            defer { lock.unlock() }
            restores.append((wid, orderWid, op, txId))
        }

        func resolveDesktop(displayId: UInt32, spaceUUID: String) -> String? {
            lock.lock()
            defer { lock.unlock() }
            return getDesktopHandler?(displayId, spaceUUID)
        }

        func recordSetDesktop(displayId: UInt32, spaceUUID: String, path: String) {
            lock.lock()
            defer { lock.unlock() }
            setDesktops.append((displayId, spaceUUID, path))
        }
    }

    private static let recorder = CallbackRecorder()

    private static func registerTestCallbacks() {
        recorder.clear()
        var callbacks = OmniMIGCallbacks(
            bounce: { bundleIDPtr, op, userData in
                guard let userData else { return }
                let rec = Unmanaged<CallbackRecorder>.fromOpaque(userData).takeUnretainedValue()
                let bId = bundleIDPtr != nil ? String(cString: bundleIDPtr!) : ""
                rec.recordBounce(bundleID: bId, op: op)
            },
            minimize: { wid, titlePtr, txId, userData in
                guard let userData else { return }
                let rec = Unmanaged<CallbackRecorder>.fromOpaque(userData).takeUnretainedValue()
                let title = titlePtr != nil ? String(cString: titlePtr!) : ""
                rec.recordMinimize(wid: wid, title: title, txId: txId)
            },
            restore: { wid, orderWid, op, txId, userData in
                guard let userData else { return }
                let rec = Unmanaged<CallbackRecorder>.fromOpaque(userData).takeUnretainedValue()
                rec.recordRestore(wid: wid, orderWid: orderWid, op: op, txId: txId)
            },
            getDesktop: { displayId, spaceUUIDPtr, userData in
                guard let userData else { return nil }
                let rec = Unmanaged<CallbackRecorder>.fromOpaque(userData).takeUnretainedValue()
                let uuid = spaceUUIDPtr != nil ? String(cString: spaceUUIDPtr!) : ""
                guard let path = rec.resolveDesktop(displayId: displayId, spaceUUID: uuid) else {
                    return nil
                }
                return path.withCString { strdup($0).map { UnsafePointer($0) } }
            },
            setDesktop: { displayId, spaceUUIDPtr, pathPtr, userData in
                guard let userData else { return }
                let rec = Unmanaged<CallbackRecorder>.fromOpaque(userData).takeUnretainedValue()
                let uuid = spaceUUIDPtr != nil ? String(cString: spaceUUIDPtr!) : ""
                let path = pathPtr != nil ? String(cString: pathPtr!) : ""
                rec.recordSetDesktop(displayId: displayId, spaceUUID: uuid, path: path)
            }
        )
        let statePtr = Unmanaged.passUnretained(recorder).toOpaque()
        OmniBridge_SetMIGCallbacks(&callbacks, statePtr)
    }

    private static func cleanupTestCallbacks() {
        OmniBridge_ClearMIGCallbacks()
        recorder.clear()
    }

    // =========================================================================
    // MARK: - 1. Routine 96501: BounceAppTile Deserialization Tests
    // =========================================================================

    @Test("MIG 96501: Deserializes Bundle ID String and Bounce Operation")
    func testBounceAppTileStringPayload() {
        Self.registerTestCallbacks()
        defer { Self.cleanupTestCallbacks() }

        var req = OmniMIGBounceAppTileRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.head.msgh_remote_port = 1111
        req.head.msgh_local_port = 0
        req.head.msgh_id = 96501

        let bundleIDStr = "com.apple.Safari"
        req.bundleIdLen = mach_msg_type_number_t(bundleIDStr.utf8.count)

        withUnsafeMutableBytes(of: &req.bundleId) { bytes in
            let utf8 = bundleIDStr.utf8CString
            for i in 0..<utf8.count {
                bytes[i] = UInt8(bitPattern: utf8[i])
            }
        }

        let alignedLen = (req.bundleIdLen + 3) & ~3
        let opOffset = 0x28 + Int(alignedLen)
        let totalSize = opOffset + MemoryLayout<Int32>.size
        req.head.msgh_size = mach_msg_size_t(totalSize)

        // Write bounce_type (2 = continuous/critical)
        withUnsafeMutableBytes(of: &req) { ptr in
            ptr.storeBytes(of: Int32(2), toByteOffset: opOffset, as: Int32.self)
        }

        var rep = OmniMIGSimpleReply()
        let handled = withUnsafeMutablePointer(to: &req) { reqPtr in
            withUnsafeMutablePointer(to: &rep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }

        #expect(handled == 1)
        #expect(rep.head.msgh_id == 96601)
        #expect(rep.head.msgh_size == 36)
        #expect(rep.retCode == KERN_SUCCESS)

        #expect(Self.recorder.bounces.count == 1)
        #expect(Self.recorder.bounces[0].bundleID == "com.apple.Safari")
        #expect(Self.recorder.bounces[0].op == 2)
    }

    @Test("MIG 96501: Deserializes Legacy PSN Bounce Request")
    func testBounceAppTilePSNPayload() {
        Self.registerTestCallbacks()
        defer { Self.cleanupTestCallbacks() }

        var req = OmniMIGBounceAppTilePSNRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGBounceAppTilePSNRequest>.size)
        req.head.msgh_remote_port = 2222
        req.head.msgh_id = 96501
        req.psn = OmniMIGProcessSerialNumber(highLongOfPSN: 0x1234, lowLongOfPSN: 0x5678)
        req.bounce_type = 1 // Informational

        var rep = OmniMIGSimpleReply()
        let handled = withUnsafeMutablePointer(to: &req) { reqPtr in
            withUnsafeMutablePointer(to: &rep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }

        #expect(handled == 1)
        #expect(rep.head.msgh_id == 96601)
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(Self.recorder.bounces.count == 1)
        #expect(Self.recorder.bounces[0].op == 1)
    }

    // =========================================================================
    // MARK: - 2. Routine 96507: MinimizeWindowWithTitle Deserialization Tests
    // =========================================================================

    @Test("MIG 96507: Deserializes Complex Message with OOL Window Title Descriptor")
    func testMinimizeWindowWithTitlePayload() {
        Self.registerTestCallbacks()
        defer { Self.cleanupTestCallbacks() }

        let titleString = "Terminal — Active Zsh Shell"
        let titleUtf8 = Array(titleString.utf8CString)

        var req = OmniMIGMinimizeWindowRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGMinimizeWindowRequest>.size)
        req.head.msgh_remote_port = 3333
        req.head.msgh_id = 96507

        req.body.msgh_descriptor_count = 1
        req.psn = OmniMIGProcessSerialNumber(highLongOfPSN: 0x10, lowLongOfPSN: 0x20)
        req.wid = 0x42A
        req.titleCnt = mach_msg_type_number_t(titleUtf8.count)
        req.transaction_id = 777

        titleUtf8.withUnsafeBufferPointer { buf in
            req.title_desc.address = UnsafeMutableRawPointer(mutating: buf.baseAddress)
            req.title_desc.size = mach_msg_size_t(buf.count)
            req.title_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)

            var rep = OmniMIGSimpleReply()
            let handled = withUnsafeMutablePointer(to: &req) { reqPtr in
                withUnsafeMutablePointer(to: &rep) { repPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }

            #expect(handled == 1)
            #expect(rep.head.msgh_id == 96607)
            #expect(rep.head.msgh_size == 36)
            #expect(rep.retCode == KERN_SUCCESS)
        }

        #expect(Self.recorder.minimizes.count == 1)
        #expect(Self.recorder.minimizes[0].wid == 0x42A)
        #expect(Self.recorder.minimizes[0].title == titleString)
        #expect(Self.recorder.minimizes[0].txId == 777)
    }

    // =========================================================================
    // MARK: - 3. Routine 96508: MinimizeManyWindowsWithTitle Deserialization Tests
    // =========================================================================

    @Test("MIG 96508: Deserializes Complex Message with OOL Window IDs Descriptor")
    func testMinimizeManyWindowsWithTitlePayload() {
        Self.registerTestCallbacks()
        defer { Self.cleanupTestCallbacks() }

        var wids: [UInt32] = [101, 202, 303, 404]

        var req = OmniMIGMinimizeManyWindowsRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGMinimizeManyWindowsRequest>.size)
        req.head.msgh_remote_port = 4444
        req.head.msgh_id = 96508

        req.body.msgh_descriptor_count = 1
        req.psn = OmniMIGProcessSerialNumber(highLongOfPSN: 0x1, lowLongOfPSN: 0x2)
        req.widsCnt = mach_msg_type_number_t(wids.count)
        req.transaction_id = 888

        wids.withUnsafeMutableBufferPointer { buf in
            req.wids_desc.address = UnsafeMutableRawPointer(buf.baseAddress)
            req.wids_desc.size = mach_msg_size_t(buf.count * MemoryLayout<UInt32>.size)
            req.wids_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)

            var rep = OmniMIGSimpleReply()
            let handled = withUnsafeMutablePointer(to: &req) { reqPtr in
                withUnsafeMutablePointer(to: &rep) { repPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }

            #expect(handled == 1)
            #expect(rep.head.msgh_id == 96608)
            #expect(rep.retCode == KERN_SUCCESS)
        }

        #expect(Self.recorder.minimizes.count == 4)
        #expect(Self.recorder.minimizes[0].wid == 101)
        #expect(Self.recorder.minimizes[1].wid == 202)
        #expect(Self.recorder.minimizes[2].wid == 303)
        #expect(Self.recorder.minimizes[3].wid == 404)
        for min in Self.recorder.minimizes {
            #expect(min.txId == 888)
        }
    }

    // =========================================================================
    // MARK: - 4. Routine 96509: RestoreWindowWithOrder Deserialization Tests
    // =========================================================================

    @Test("MIG 96509: Deserializes Target WID, Order WID, Operation, and Transaction ID")
    func testRestoreWindowWithOrderPayload() {
        Self.registerTestCallbacks()
        defer { Self.cleanupTestCallbacks() }

        var req = OmniMIGRestoreWindowRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size)
        req.head.msgh_remote_port = 5555
        req.head.msgh_id = 96509

        req.psn = OmniMIGProcessSerialNumber(highLongOfPSN: 0x99, lowLongOfPSN: 0x88)
        req.wid = 0x2048
        req.order_window = 0x1024
        req.operation = kDockBridgeOrderAbove // 1
        req.transaction_id = 555

        var rep = OmniMIGSimpleReply()
        let handled = withUnsafeMutablePointer(to: &req) { reqPtr in
            withUnsafeMutablePointer(to: &rep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }

        #expect(handled == 1)
        #expect(rep.head.msgh_id == 96609)
        #expect(rep.head.msgh_size == 36)
        #expect(rep.retCode == KERN_SUCCESS)

        #expect(Self.recorder.restores.count == 1)
        #expect(Self.recorder.restores[0].wid == 0x2048)
        #expect(Self.recorder.restores[0].orderWid == 0x1024)
        #expect(Self.recorder.restores[0].op == kDockBridgeOrderAbove)
        #expect(Self.recorder.restores[0].txId == 555)
    }

    // =========================================================================
    // MARK: - 5. Routine 96547: GetDesktopForDisplayAndSpace Complex Reply
    // =========================================================================

    @Test("MIG 96547: Returns Complex Reply with Out-Of-Line Wallpaper Path Descriptor")
    func testGetDesktopForDisplayAndSpaceComplexReply() {
        Self.registerTestCallbacks()
        defer { Self.cleanupTestCallbacks() }

        let expectedPath = "/Library/Desktop Pictures/Obsidian Horizon.png"
        Self.recorder.getDesktopHandler = { did, uuid in
            if did == 1 && uuid == "SPACE-UUID-777" {
                return expectedPath
            }
            return nil
        }

        var req = OmniMIGGetDesktopRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetDesktopRequest>.size)
        req.head.msgh_remote_port = 6666
        req.head.msgh_id = 96547

        req.display_id = 1
        let uuidStr = "SPACE-UUID-777"
        req.spaceUUIDLen = mach_msg_type_number_t(uuidStr.utf8.count)
        withUnsafeMutableBytes(of: &req.spaceUUID) { bytes in
            let utf8 = uuidStr.utf8CString
            for i in 0..<utf8.count {
                bytes[i] = UInt8(bitPattern: utf8[i])
            }
        }

        var rep = OmniMIGGetDesktopReply()
        let handled = withUnsafeMutablePointer(to: &req) { reqPtr in
            withUnsafeMutablePointer(to: &rep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }

        #expect(handled == 1)
        #expect(rep.head.msgh_id == 96647)
        #expect((rep.head.msgh_bits & MACH_MSGH_BITS_COMPLEX) != 0)
        #expect(rep.head.msgh_size == 56)
        #expect(rep.body.msgh_descriptor_count == 1)
        #expect(rep.path_desc.type == mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR))
        #expect(rep.path_desc.address != nil)

        if let addr = rep.path_desc.address {
            let returnedPath = String(cString: addr.assumingMemoryBound(to: CChar.self))
            #expect(returnedPath == expectedPath)
            // Clean up the vm_allocated memory
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: addr)), vm_size_t(rep.path_desc.size))
        }
    }

    // =========================================================================
    // MARK: - 6. Routine 96548: SetDesktopForDisplayAndSpace Deserialization Tests
    // =========================================================================

    @Test("MIG 96548: Deserializes Display ID, Space UUID, and OOL Wallpaper Path")
    func testSetDesktopForDisplayAndSpacePayload() {
        Self.registerTestCallbacks()
        defer { Self.cleanupTestCallbacks() }

        let wallpaperPath = "/System/Library/Desktop Pictures/Solid Obsidian.heic"
        let pathUtf8 = Array(wallpaperPath.utf8CString)

        var req = OmniMIGSetDesktopRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetDesktopRequest>.size)
        req.head.msgh_remote_port = 7777
        req.head.msgh_id = 96548

        req.body.msgh_descriptor_count = 1
        req.display_id = 2
        let uuidStr = "SPACE-UUID-888"
        req.spaceUUIDLen = mach_msg_type_number_t(uuidStr.utf8.count)
        withUnsafeMutableBytes(of: &req.spaceUUID) { bytes in
            let utf8 = uuidStr.utf8CString
            for i in 0..<utf8.count {
                bytes[i] = UInt8(bitPattern: utf8[i])
            }
        }

        var oolAddr: vm_address_t = 0
        let oolSize = vm_size_t(pathUtf8.count)
        let krAlloc = vm_allocate(mach_task_self_, &oolAddr, oolSize, VM_FLAGS_ANYWHERE)
        #expect(krAlloc == KERN_SUCCESS)
        memcpy(UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))!, pathUtf8, pathUtf8.count)

        req.path_desc.address = UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))
        req.path_desc.size = mach_msg_size_t(oolSize)
        req.path_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)

        var rep = OmniMIGSimpleReply()
        let handled = withUnsafeMutablePointer(to: &req) { reqPtr in
            withUnsafeMutablePointer(to: &rep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }

        #expect(handled == 1)
        #expect(rep.head.msgh_id == 96648)
        #expect(rep.retCode == KERN_SUCCESS)

        #expect(Self.recorder.setDesktops.count == 1)
        #expect(Self.recorder.setDesktops[0].displayId == 2)
        #expect(Self.recorder.setDesktops[0].spaceUUID == "SPACE-UUID-888")
        #expect(Self.recorder.setDesktops[0].path == wallpaperPath)
    }

    // =========================================================================
    // MARK: - 7. Telemetry & Lockless Atomic Request Counters
    // =========================================================================

    @Test("Lockless Atomic MIG Request Counters Track Active Ingestion")
    func testMIGLocklessTelemetryCounters() {
        OmniBridge_ResetMIGCounters()
        #expect(OmniBridge_GetMIGRequestCount(96501) == 0)
        #expect(OmniBridge_GetMIGRequestCount(96507) == 0)
        #expect(OmniBridge_GetMIGRequestCount(96509) == 0)

        var req = mach_msg_header_t()
        req.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
        req.msgh_remote_port = 1234
        var rep = OmniMIGSimpleReply()

        // Send 5 to 96501
        req.msgh_id = 96501
        for _ in 0..<5 {
            _ = withUnsafeMutablePointer(to: &req) { reqPtr in
                withUnsafeMutablePointer(to: &rep) { repPtr in
                    OmniBridge_DockMachDemux(reqPtr, repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 })
                }
            }
        }

        // Send 3 to 96507
        req.msgh_id = 96507
        for _ in 0..<3 {
            _ = withUnsafeMutablePointer(to: &req) { reqPtr in
                withUnsafeMutablePointer(to: &rep) { repPtr in
                    OmniBridge_DockMachDemux(reqPtr, repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 })
                }
            }
        }

        // Send 7 to 96509
        req.msgh_id = 96509
        for _ in 0..<7 {
            _ = withUnsafeMutablePointer(to: &req) { reqPtr in
                withUnsafeMutablePointer(to: &rep) { repPtr in
                    OmniBridge_DockMachDemux(reqPtr, repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 })
                }
            }
        }

        #expect(OmniBridge_GetMIGRequestCount(96501) == 5)
        #expect(OmniBridge_GetMIGRequestCount(96507) == 3)
        #expect(OmniBridge_GetMIGRequestCount(96509) == 7)

        OmniBridge_ResetMIGCounters()
        #expect(OmniBridge_GetMIGRequestCount(96501) == 0)
        #expect(OmniBridge_GetMIGRequestCount(96507) == 0)
        #expect(OmniBridge_GetMIGRequestCount(96509) == 0)
    }
}
}

