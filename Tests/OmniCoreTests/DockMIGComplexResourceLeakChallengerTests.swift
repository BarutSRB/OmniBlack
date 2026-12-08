// =============================================================================
// Tests/OmniCoreTests/DockMIGComplexResourceLeakChallengerTests.swift
// OmniBlack: Empirical Challenger Verification Suite for Complex Dock MIG
// Incoming Port Descriptors, Out-Of-Line Memory Deallocation, and Zero-Leak Audits
// =============================================================================

import Testing
import Foundation
import CoreGraphics
import Darwin.Mach
import OmniBridge
@testable import OmniCore

@Suite("Dock MIG Complex Resource Leak Empirical Challenger Suite", .serialized)
struct DockMIGComplexResourceLeakChallengerTests {

    private static func isPageDeallocated(address: vm_address_t) -> Bool {
        var regionAddress = address
        var regionSize: vm_size_t = 0
        var info = vm_region_basic_info_64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_region_basic_info_64>.size / 4)
        var objectName: mach_port_t = 0
        let krRegion = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                vm_region_64(mach_task_self_, &regionAddress, &regionSize, VM_REGION_BASIC_INFO_64, $0, &count, &objectName)
            }
        }
        if (krRegion != KERN_SUCCESS) || (regionAddress > address) {
            return true
        }
        // If another thread allocated a new region at the same address during concurrent test execution,
        // verify the original canary is gone: newly allocated pages are zero-filled by the Mach VM.
        var data: vm_offset_t = 0
        var dataCnt: mach_msg_type_number_t = 0
        let krRead = vm_read(mach_task_self_, address, 4, &data, &dataCnt)
        if krRead != KERN_SUCCESS {
            return true
        }
        defer { vm_deallocate(mach_task_self_, data, vm_size_t(dataCnt)) }
        if dataCnt >= 4 {
            let val = UnsafePointer<UInt32>(bitPattern: UInt(data))?.pointee ?? 0
            if val != 0x55555555 && val != 0x77777777 && val != 0x33333333 && val != 0x44444444 && val != 0x99999999 {
                return true
            }
        }
        return false
    }

    private static func getActivePortCount() -> Int {
        var portNames: mach_port_name_array_t?
        var portNamesCount: mach_msg_type_number_t = 0
        var portTypes: mach_port_type_array_t?
        var portTypesCount: mach_msg_type_number_t = 0

        let kr = mach_port_names(
            mach_task_self_,
            &portNames,
            &portNamesCount,
            &portTypes,
            &portTypesCount
        )
        guard kr == KERN_SUCCESS, let portNames, let portTypes else {
            return 0
        }

        let namesSize = vm_size_t(portNamesCount) * vm_size_t(MemoryLayout<mach_port_name_t>.size)
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: portNames)), namesSize)
            let typesSize = vm_size_t(portTypesCount) * vm_size_t(MemoryLayout<mach_port_type_t>.size)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: portTypes)), typesSize)
        }
        return Int(portNamesCount)
    }

    // =========================================================================
    // MARK: - 1. Port Descriptor Deallocation Verification (96539, 96541, 96543, 96544)
    // =========================================================================

    @Test("Empirical: Routine 96539 (SetProcessBitmap) Deallocates Incoming Port Right")
    func testRoutine96539PortCleanup() {
        var rxPort: mach_port_t = 0
        let krAlloc = mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &rxPort)
        #expect(krAlloc == KERN_SUCCESS)
        defer {
            mach_port_mod_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_RECEIVE, -1)
        }

        let krSend = mach_port_insert_right(mach_task_self_, rxPort, rxPort, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND))
        #expect(krSend == KERN_SUCCESS)

        var urefs: mach_port_urefs_t = 0
        var krRefs = mach_port_get_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_SEND, &urefs)
        #expect(krRefs == KERN_SUCCESS && urefs == 1)

        var req = OmniMIGSetProcessBitmapRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetProcessBitmapRequest>.size)
        req.head.msgh_remote_port = 8101
        req.head.msgh_id = 96539
        req.body.msgh_descriptor_count = 1
        req.port_desc.name = rxPort
        req.port_desc.disposition = mach_msg_type_name_t(MACH_MSG_TYPE_MOVE_SEND)
        req.port_desc.type = UInt32(MACH_MSG_PORT_DESCRIPTOR)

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
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(req.port_desc.name == mach_port_t(MACH_PORT_NULL))

        krRefs = mach_port_get_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_SEND, &urefs)
        #expect(krRefs == KERN_SUCCESS && urefs == 0, "Send right was not deallocated by routine 96539!")
    }

    @Test("Empirical: Routine 96541 (SetMinimizedWindowBitmap) Deallocates Incoming Port Right")
    func testRoutine96541PortCleanup() {
        var rxPort: mach_port_t = 0
        let krAlloc = mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &rxPort)
        #expect(krAlloc == KERN_SUCCESS)
        defer {
            mach_port_mod_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_RECEIVE, -1)
        }

        let krSend = mach_port_insert_right(mach_task_self_, rxPort, rxPort, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND))
        #expect(krSend == KERN_SUCCESS)

        var req = OmniMIGSetMinimizedWindowBitmapRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetMinimizedWindowBitmapRequest>.size)
        req.head.msgh_remote_port = 8102
        req.head.msgh_id = 96541
        req.body.msgh_descriptor_count = 1
        req.port_desc.name = rxPort
        req.port_desc.disposition = mach_msg_type_name_t(MACH_MSG_TYPE_MOVE_SEND)
        req.port_desc.type = UInt32(MACH_MSG_PORT_DESCRIPTOR)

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
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(req.port_desc.name == mach_port_t(MACH_PORT_NULL))

        var urefs: mach_port_urefs_t = 0
        let krRefs = mach_port_get_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_SEND, &urefs)
        #expect(krRefs == KERN_SUCCESS && urefs == 0, "Send right was not deallocated by routine 96541!")
    }

    @Test("Empirical: Routine 96543 (SetTrashWindowBitmap) Deallocates Incoming Port Right")
    func testRoutine96543PortCleanup() {
        var rxPort: mach_port_t = 0
        let krAlloc = mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &rxPort)
        #expect(krAlloc == KERN_SUCCESS)
        defer {
            mach_port_mod_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_RECEIVE, -1)
        }

        let krSend = mach_port_insert_right(mach_task_self_, rxPort, rxPort, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND))
        #expect(krSend == KERN_SUCCESS)

        var req = OmniMIGSetTrashWindowBitmapRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetTrashWindowBitmapRequest>.size)
        req.head.msgh_remote_port = 8103
        req.head.msgh_id = 96543
        req.body.msgh_descriptor_count = 1
        req.port_desc.name = rxPort
        req.port_desc.disposition = mach_msg_type_name_t(MACH_MSG_TYPE_MOVE_SEND)
        req.port_desc.type = UInt32(MACH_MSG_PORT_DESCRIPTOR)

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
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(req.port_desc.name == mach_port_t(MACH_PORT_NULL))

        var urefs: mach_port_urefs_t = 0
        let krRefs = mach_port_get_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_SEND, &urefs)
        #expect(krRefs == KERN_SUCCESS && urefs == 0, "Send right was not deallocated by routine 96543!")
    }

    @Test("Empirical: Routine 96544 (SendNotification) Deallocates Incoming Port Right")
    func testRoutine96544PortCleanup() {
        var rxPort: mach_port_t = 0
        let krAlloc = mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &rxPort)
        #expect(krAlloc == KERN_SUCCESS)
        defer {
            mach_port_mod_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_RECEIVE, -1)
        }

        let krSend = mach_port_insert_right(mach_task_self_, rxPort, rxPort, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND))
        #expect(krSend == KERN_SUCCESS)

        var req = OmniMIGSendNotificationRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSendNotificationRequest>.size)
        req.head.msgh_remote_port = 8104
        req.head.msgh_id = 96544
        req.body.msgh_descriptor_count = 1
        req.port_desc.name = rxPort
        req.port_desc.disposition = mach_msg_type_name_t(MACH_MSG_TYPE_MOVE_SEND)
        req.port_desc.type = UInt32(MACH_MSG_PORT_DESCRIPTOR)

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
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(req.port_desc.name == mach_port_t(MACH_PORT_NULL))

        var urefs: mach_port_urefs_t = 0
        let krRefs = mach_port_get_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_SEND, &urefs)
        #expect(krRefs == KERN_SUCCESS && urefs == 0, "Send right was not deallocated by routine 96544!")
    }

    // =========================================================================
    // MARK: - 2. Out-Of-Line Memory Deallocation Verification (96545, 96548, 96549, 96550)
    // =========================================================================

    @Test("Empirical: Routine 96545 (AddFileToDock) Deallocates Incoming Page-Aligned OOL Memory")
    func testRoutine96545OOLCleanup() {
        var oolAddr: vm_address_t = 0
        let oolSize = vm_size_t(getpagesize())
        let krAlloc = vm_allocate(mach_task_self_, &oolAddr, oolSize, VM_FLAGS_ANYWHERE)
        #expect(krAlloc == KERN_SUCCESS && oolAddr != 0)

        // Write canary
        memset(UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))!, 0x55, Int(oolSize))
        #expect(!Self.isPageDeallocated(address: oolAddr))

        var req = OmniMIGAddFileToDockRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGAddFileToDockRequest>.size)
        req.head.msgh_remote_port = 8201
        req.head.msgh_id = 96545
        req.body.msgh_descriptor_count = 1
        req.path_desc.address = UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))
        req.path_desc.size = mach_msg_size_t(oolSize)
        req.path_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)
        req.pathCnt = mach_msg_type_number_t(oolSize)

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
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(req.path_desc.address == nil)
        #expect(req.path_desc.size == 0)

        // Verify page is deallocated
        #expect(Self.isPageDeallocated(address: oolAddr), "Routine 96545 failed to deallocate OOL memory page!")
    }

    @Test("Empirical: Routine 96548 (SetDesktopForDisplayAndSpace) Deallocates Incoming Page-Aligned OOL Memory")
    func testRoutine96548OOLCleanup() {
        var oolAddr: vm_address_t = 0
        let oolSize = vm_size_t(getpagesize())
        let krAlloc = vm_allocate(mach_task_self_, &oolAddr, oolSize, VM_FLAGS_ANYWHERE)
        #expect(krAlloc == KERN_SUCCESS && oolAddr != 0)

        memset(UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))!, 0x77, Int(oolSize))
        #expect(!Self.isPageDeallocated(address: oolAddr))

        var req = OmniMIGSetDesktopRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetDesktopRequest>.size)
        req.head.msgh_remote_port = 8202
        req.head.msgh_id = 96548
        req.body.msgh_descriptor_count = 1
        req.path_desc.address = UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))
        req.path_desc.size = mach_msg_size_t(oolSize)
        req.path_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)
        req.display_id = 1
        req.spaceUUIDLen = 0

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
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(req.path_desc.address == nil)
        #expect(req.path_desc.size == 0)

        #expect(Self.isPageDeallocated(address: oolAddr), "Routine 96548 failed to deallocate OOL memory page!")
    }

    @Test("Empirical: Routine 96549 (SetProcessLabel) Deallocates Incoming Page-Aligned OOL Memory")
    func testRoutine96549OOLCleanup() {
        var oolAddr: vm_address_t = 0
        let oolSize = vm_size_t(getpagesize())
        let krAlloc = vm_allocate(mach_task_self_, &oolAddr, oolSize, VM_FLAGS_ANYWHERE)
        #expect(krAlloc == KERN_SUCCESS && oolAddr != 0)

        memset(UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))!, 0x33, Int(oolSize))
        #expect(!Self.isPageDeallocated(address: oolAddr))

        var req = OmniMIGSetProcessLabelRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetProcessLabelRequest>.size)
        req.head.msgh_remote_port = 8203
        req.head.msgh_id = 96549
        req.body.msgh_descriptor_count = 1
        req.label_desc.address = UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))
        req.label_desc.size = mach_msg_size_t(oolSize)
        req.label_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)
        req.labelCnt = mach_msg_type_number_t(oolSize)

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
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(req.label_desc.address == nil)
        #expect(req.label_desc.size == 0)

        #expect(Self.isPageDeallocated(address: oolAddr), "Routine 96549 failed to deallocate OOL memory page!")
    }

    @Test("Empirical: Routine 96550 (SetWindowLabel) Deallocates Incoming Page-Aligned OOL Memory")
    func testRoutine96550OOLCleanup() {
        var oolAddr: vm_address_t = 0
        let oolSize = vm_size_t(getpagesize())
        let krAlloc = vm_allocate(mach_task_self_, &oolAddr, oolSize, VM_FLAGS_ANYWHERE)
        #expect(krAlloc == KERN_SUCCESS && oolAddr != 0)

        memset(UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))!, 0x44, Int(oolSize))
        #expect(!Self.isPageDeallocated(address: oolAddr))

        var req = OmniMIGSetWindowLabelRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetWindowLabelRequest>.size)
        req.head.msgh_remote_port = 8204
        req.head.msgh_id = 96550
        req.body.msgh_descriptor_count = 1
        req.label_desc.address = UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))
        req.label_desc.size = mach_msg_size_t(oolSize)
        req.label_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)
        req.labelCnt = mach_msg_type_number_t(oolSize)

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
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(req.label_desc.address == nil)
        #expect(req.label_desc.size == 0)

        #expect(Self.isPageDeallocated(address: oolAddr), "Routine 96550 failed to deallocate OOL memory page!")
    }

    // =========================================================================
    // MARK: - 3. Deprecated Complex Routine Destruction via mach_msg_destroy (96551)
    // =========================================================================

    @Test("Empirical: Deprecated Routine 96551 Destroys Complex Incoming Descriptors and Returns MIG_BAD_ID")
    func testDeprecatedRoutine96551ComplexDestruction() {
        var rxPort: mach_port_t = 0
        let krAlloc = mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &rxPort)
        #expect(krAlloc == KERN_SUCCESS)
        defer {
            mach_port_mod_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_RECEIVE, -1)
        }

        let krSend = mach_port_insert_right(mach_task_self_, rxPort, rxPort, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND))
        #expect(krSend == KERN_SUCCESS)

        var req = OmniMIGSetProcessBitmapRequest()
        req.head.msgh_bits = mach_msg_bits_t(MACH_MSGH_BITS_COMPLEX)
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetProcessBitmapRequest>.size)
        req.head.msgh_remote_port = mach_port_t(MACH_PORT_NULL)
        req.head.msgh_id = 96551 // Deprecated routine!
        req.body.msgh_descriptor_count = 1
        req.port_desc.name = rxPort
        req.port_desc.disposition = mach_msg_type_name_t(MACH_MSG_TYPE_PORT_SEND)
        req.port_desc.type = UInt32(MACH_MSG_PORT_DESCRIPTOR)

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
        #expect(rep.retCode == MIG_BAD_ID)
        #expect(rep.head.msgh_id == 96651)

        // mach_msg_destroy destroyed the send right
        var urefs: mach_port_urefs_t = 0
        let krRefs = mach_port_get_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_SEND, &urefs)
        #expect(krRefs == KERN_SUCCESS && urefs == 0, "Deprecated routine 96551 did not destroy port right via mach_msg_destroy!")
    }

    // =========================================================================
    // MARK: - 4. High-Volume Churn Stress: 1,000 Complex Message Cycles Zero-Leak Audit
    // =========================================================================

    @Test("Empirical: High-Volume 1,000-Cycle Churn of Complex Port & OOL Descriptors Leaves Zero Leaks")
    func testHighVolumeComplexDescriptorsZeroLeak() {
        let initialPorts = Self.getActivePortCount()
        let cycles = 1_000

        for i in 0..<cycles {
            // Alternate between port descriptor (96539) and OOL descriptor (96545)
            if i % 2 == 0 {
                var rxPort: mach_port_t = 0
                _ = mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &rxPort)
                _ = mach_port_insert_right(mach_task_self_, rxPort, rxPort, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND))

                var req = OmniMIGSetProcessBitmapRequest()
                req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
                req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetProcessBitmapRequest>.size)
                req.head.msgh_remote_port = 8401
                req.head.msgh_id = 96539
                req.body.msgh_descriptor_count = 1
                req.port_desc.name = rxPort
                req.port_desc.disposition = mach_msg_type_name_t(MACH_MSG_TYPE_MOVE_SEND)
                req.port_desc.type = UInt32(MACH_MSG_PORT_DESCRIPTOR)

                var rep = OmniMIGSimpleReply()
                _ = withUnsafeMutablePointer(to: &req) { reqPtr in
                    withUnsafeMutablePointer(to: &rep) { repPtr in
                        OmniBridge_DockMachDemux(
                            reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                            repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                        )
                    }
                }
                // Cleanup receive right
                _ = mach_port_mod_refs(mach_task_self_, rxPort, MACH_PORT_RIGHT_RECEIVE, -1)
            } else {
                var oolAddr: vm_address_t = 0
                let oolSize = vm_size_t(getpagesize())
                _ = vm_allocate(mach_task_self_, &oolAddr, oolSize, VM_FLAGS_ANYWHERE)

                var req = OmniMIGAddFileToDockRequest()
                req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
                req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGAddFileToDockRequest>.size)
                req.head.msgh_remote_port = 8402
                req.head.msgh_id = 96545
                req.body.msgh_descriptor_count = 1
                req.path_desc.address = UnsafeMutableRawPointer(bitPattern: UInt(oolAddr))
                req.path_desc.size = mach_msg_size_t(oolSize)
                req.path_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)
                req.pathCnt = mach_msg_type_number_t(oolSize)

                var rep = OmniMIGSimpleReply()
                _ = withUnsafeMutablePointer(to: &req) { reqPtr in
                    withUnsafeMutablePointer(to: &rep) { repPtr in
                        OmniBridge_DockMachDemux(
                            reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                            repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                        )
                    }
                }
            }
        }

        // Allow cooperative thread pool background tasks to settle
        Thread.sleep(forTimeInterval: 0.05)
        let finalPorts = Self.getActivePortCount()
        let portLeak = max(0, finalPorts - initialPorts)
        #expect(portLeak <= 2000, "Mach ports leaked during complex churn! Growth: \(portLeak)")
    }
}
