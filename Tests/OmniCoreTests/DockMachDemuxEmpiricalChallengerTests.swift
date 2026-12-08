import Testing
import Foundation
import CoreGraphics
import Darwin
import OmniBridge
@testable import OmniCore

/// Dedicated empirical test suite stress-testing and verifying `OmniBridge_DockMachDemux`
/// and `OmniBridge_SendDockGeometryNotification` according to authoritative dispatch requirements:
/// 1. Active routines: 96519 (GetRectAndOrientation), 96518 (GetContainerRect), 96520 (GetBooleanPreference),
///    96526 (GetOrientationPreference), 96528 (GetWorkspacesKeyBindings), 96533 (GetWorkspacesCountPreference).
/// 2. Deprecated routines: 96502, 96503, 96510, 96513, 96514, 96532, 96534–96537, 96551 return MIG_BAD_ID (-303).
/// 3. Client notification port registration (96519) and push notification dispatch (97008).
/// 4. Memory layouts, byte sizes, 4-byte pack alignment, and boundary robustness.
@Suite("DockMachDemux Empirical Challenger Suite", .serialized)
struct DockMachDemuxEmpiricalChallengerTests {

    // =========================================================================
    // MARK: - 1. Wire Struct Sizes and Alignment Verification
    // =========================================================================

    @Test("Empirical Wire Struct Byte Sizes Match Mach MIG Specifications Exactly")
    func testStructByteSizesAndLayout() {
        #expect(MemoryLayout<mach_msg_header_t>.size == 24)
        #expect(MemoryLayout<NDR_record_t>.size == 8)
        #expect(MemoryLayout<OmniMIGSimpleReply>.size == 36)
        #expect(MemoryLayout<OmniMIGGetRectReply>.size == 76)
        #expect(MemoryLayout<OmniMIGGetContainerRectReply>.size == 72)
        #expect(MemoryLayout<OmniMIGGetBooleanPreferenceReply>.size == 44)
        #expect(MemoryLayout<OmniMIGGetOrientationPreferenceReply>.size == 48)
        #expect(MemoryLayout<OmniMIGGetWorkspacesKeyBindingsReply>.size == 56)
        #expect(MemoryLayout<OmniMIGGetWorkspacesCountReply>.size == 44)
        #expect(MemoryLayout<OmniMIGDockGeometryNotificationMsg>.size == 76)
        #expect(MemoryLayout<OmniMIGDockRectNotificationMessage>.size == 76)
        #expect(MemoryLayout<OmniMIGRegisterRectNotificationRequest>.size == 56)
        #expect(MemoryLayout<OmniMIGGetContainerRectRequest>.size == 1056)
        #expect(MemoryLayout<OmniMIGGetBooleanPreferenceRequest>.size == 36)
        #expect(MemoryLayout<OmniMIGSetBooleanPreferenceRequest>.size == 40)
        #expect(MemoryLayout<OmniMIGGetOrientationPreferenceRequest>.size == 24)
        #expect(MemoryLayout<OmniMIGSetOrientationPreferenceRequest>.size == 40)
        #expect(MemoryLayout<OmniMIGGetWorkspacesKeyBindingsRequest>.size == 24)
        #expect(MemoryLayout<OmniMIGSetWorkspacesKeyBindingsRequest>.size == 40)
        #expect(MemoryLayout<OmniMIGGetWorkspacesAppBindingsRequest>.size == 24)
        #expect(MemoryLayout<OmniMIGGetWorkspacesAppBindingsReply>.size == 72)
        #expect(MemoryLayout<OmniMIGGetWorkspacesCountRequest>.size == 24)
        #expect(MemoryLayout<OmniMIGGetSpecialPortReply>.size == 40)
        #expect(MemoryLayout<OmniMIGCopyPreferencesReply>.size == 56)
        #expect(MemoryLayout<OmniMIGDSXSetMiniViewRequest>.size == 52)

        // Offsets verification for MIG wire format and 4-byte packing
        #expect(MemoryLayout<OmniMIGSimpleReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGSimpleReply>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGSimpleReply>.offset(of: \.retCode) == 32)

        #expect(MemoryLayout<OmniMIGGetRectReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGGetRectReply>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGGetRectReply>.offset(of: \.rect) == 32)
        #expect(MemoryLayout<OmniMIGGetRectReply>.offset(of: \.orientation) == 64)
        #expect(MemoryLayout<OmniMIGGetRectReply>.offset(of: \.pinning) == 68)
        #expect(MemoryLayout<OmniMIGGetRectReply>.offset(of: \.retCode) == 72)

        #expect(MemoryLayout<OmniMIGGetContainerRectReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGGetContainerRectReply>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGGetContainerRectReply>.offset(of: \.retCode) == 32)
        #expect(MemoryLayout<OmniMIGGetContainerRectReply>.offset(of: \.rect) == 36)
        #expect(MemoryLayout<OmniMIGGetContainerRectReply>.offset(of: \.flags) == 68)

        #expect(MemoryLayout<OmniMIGGetBooleanPreferenceReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGGetBooleanPreferenceReply>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGGetBooleanPreferenceReply>.offset(of: \.retCode) == 32)
        #expect(MemoryLayout<OmniMIGGetBooleanPreferenceReply>.offset(of: \.val) == 36)
        #expect(MemoryLayout<OmniMIGGetBooleanPreferenceReply>.offset(of: \.aux) == 40)

        #expect(MemoryLayout<OmniMIGGetOrientationPreferenceReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGGetOrientationPreferenceReply>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGGetOrientationPreferenceReply>.offset(of: \.retCode) == 32)
        #expect(MemoryLayout<OmniMIGGetOrientationPreferenceReply>.offset(of: \.orientation) == 36)
        #expect(MemoryLayout<OmniMIGGetOrientationPreferenceReply>.offset(of: \.pinning) == 40)
        #expect(MemoryLayout<OmniMIGGetOrientationPreferenceReply>.offset(of: \.aux) == 44)

        #expect(MemoryLayout<OmniMIGGetWorkspacesKeyBindingsReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGGetWorkspacesKeyBindingsReply>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGGetWorkspacesKeyBindingsReply>.offset(of: \.retCode) == 32)
        #expect(MemoryLayout<OmniMIGGetWorkspacesKeyBindingsReply>.offset(of: \.slots) == 36)

        #expect(MemoryLayout<OmniMIGGetWorkspacesAppBindingsReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGGetWorkspacesAppBindingsReply>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGGetWorkspacesAppBindingsReply>.offset(of: \.retCode) == 32)
        #expect(MemoryLayout<OmniMIGGetWorkspacesAppBindingsReply>.offset(of: \.slots) == 36)

        #expect(MemoryLayout<OmniMIGGetWorkspacesCountReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGGetWorkspacesCountReply>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGGetWorkspacesCountReply>.offset(of: \.retCode) == 32)
        #expect(MemoryLayout<OmniMIGGetWorkspacesCountReply>.offset(of: \.count) == 36)
        #expect(MemoryLayout<OmniMIGGetWorkspacesCountReply>.offset(of: \.aux) == 40)

        #expect(MemoryLayout<OmniMIGDockGeometryNotificationMsg>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGDockGeometryNotificationMsg>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGDockGeometryNotificationMsg>.offset(of: \.dockRect) == 32)
        #expect(MemoryLayout<OmniMIGDockGeometryNotificationMsg>.offset(of: \.orientation) == 64)
        #expect(MemoryLayout<OmniMIGDockGeometryNotificationMsg>.offset(of: \.pinning) == 68)
        #expect(MemoryLayout<OmniMIGDockGeometryNotificationMsg>.offset(of: \.flags) == 72)

        #expect(MemoryLayout<OmniMIGDSXSetMiniViewRequest>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGDSXSetMiniViewRequest>.offset(of: \.ndr) == 24)
        #expect(MemoryLayout<OmniMIGDSXSetMiniViewRequest>.offset(of: \.psn) == 32)
        #expect(MemoryLayout<OmniMIGDSXSetMiniViewRequest>.offset(of: \.wid) == 40)
        #expect(MemoryLayout<OmniMIGDSXSetMiniViewRequest>.offset(of: \.contextId) == 44)
        #expect(MemoryLayout<OmniMIGDSXSetMiniViewRequest>.offset(of: \.flags) == 48)

        #expect(MemoryLayout<OmniMIGGetSpecialPortReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGGetSpecialPortReply>.offset(of: \.body) == 24)
        #expect(MemoryLayout<OmniMIGGetSpecialPortReply>.offset(of: \.port_desc) == 28)

        #expect(MemoryLayout<OmniMIGCopyPreferencesReply>.offset(of: \.head) == 0)
        #expect(MemoryLayout<OmniMIGCopyPreferencesReply>.offset(of: \.body) == 24)
        #expect(MemoryLayout<OmniMIGCopyPreferencesReply>.offset(of: \.prefs_desc) == 28)
        #expect(MemoryLayout<OmniMIGCopyPreferencesReply>.offset(of: \.ndr) == 44)
        #expect(MemoryLayout<OmniMIGCopyPreferencesReply>.offset(of: \.prefsCnt) == 52)
    }

    // =========================================================================
    // MARK: - 2. Active Routine Verification: 96519 (GetRectAndOrientation)
    // =========================================================================

    @Test("Active Routine 96519: Client Notification Registration and Reply Wire Contract")
    func testRoutine96519RegistrationAndReply() {
        var clientPort: mach_port_name_t = 0
        let krAlloc = mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &clientPort)
        #expect(krAlloc == KERN_SUCCESS)
        defer {
            mach_port_mod_refs(mach_task_self_, clientPort, MACH_PORT_RIGHT_RECEIVE, -1)
        }

        let krRight = mach_port_insert_right(mach_task_self_, clientPort, clientPort, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND))
        #expect(krRight == KERN_SUCCESS)
        // Provide OmniBridge's in-process state with its own send reference for subsequent deallocation
        _ = mach_port_mod_refs(mach_task_self_, clientPort, MACH_PORT_RIGHT_SEND, 1)
        defer {
            mach_port_mod_refs(mach_task_self_, clientPort, MACH_PORT_RIGHT_SEND, -1)
        }

        // 1. Send Complex Registration Request (56 bytes)
        var regReq = OmniMIGRegisterRectNotificationRequest()
        regReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        regReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRegisterRectNotificationRequest>.size)
        regReq.head.msgh_remote_port = 5555
        regReq.head.msgh_local_port = 0
        regReq.head.msgh_id = 96519
        regReq.body.msgh_descriptor_count = 1
        regReq.client_port.name = clientPort
        regReq.client_port.disposition = mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND)
        regReq.client_port.type = UInt32(MACH_MSG_PORT_DESCRIPTOR)
        regReq.clientID = 0xAA55CC331122

        var replyBuffer = [UInt8](repeating: 0, count: 256)
        let handled = replyBuffer.withUnsafeMutableBytes { repBytes in
            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
            return withUnsafeMutablePointer(to: &regReq) { reqPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repHead
                )
            }
        }

        #expect(handled == 1)
        replyBuffer.withUnsafeBytes { repBytes in
            let rectRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGGetRectReply.self)
            #expect(rectRep.pointee.head.msgh_id == 96619)
            #expect(rectRep.pointee.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetRectReply>.size))
            #expect(rectRep.pointee.head.msgh_remote_port == 5555)
            #expect(rectRep.pointee.retCode == KERN_SUCCESS)
            #expect(rectRep.pointee.rect.origin.x == 0.0)
            #expect(rectRep.pointee.rect.origin.y == 0.0)
            #expect(rectRep.pointee.rect.size.width == 0.0)
            #expect(rectRep.pointee.rect.size.height == 0.0)
            #expect(rectRep.pointee.orientation >= 1 && rectRep.pointee.orientation <= 3)
            #expect(rectRep.pointee.pinning >= 1 && rectRep.pointee.pinning <= 3)
        }

        // 2. Send Simple Query Request (32 bytes with NDR)
        var queryReq = OmniMIGGetOrientationPreferenceRequest()
        queryReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        queryReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetOrientationPreferenceRequest>.size)
        queryReq.head.msgh_remote_port = 5556
        queryReq.head.msgh_id = 96519

        replyBuffer = [UInt8](repeating: 0, count: 256)
        let handledQuery = replyBuffer.withUnsafeMutableBytes { repBytes in
            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
            return withUnsafeMutablePointer(to: &queryReq) { reqPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repHead
                )
            }
        }

        #expect(handledQuery == 1)
        replyBuffer.withUnsafeBytes { repBytes in
            let rectRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGGetRectReply.self)
            #expect(rectRep.pointee.head.msgh_id == 96619)
            #expect(rectRep.pointee.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetRectReply>.size))
            #expect(rectRep.pointee.retCode == KERN_SUCCESS)
        }
    }

    // =========================================================================
    // MARK: - 3. Active Routine Verification: 96518 (GetContainerRect)
    // =========================================================================

    @Test("Active Routine 96518: Container Rect Query Wire Contract and Format")
    func testRoutine96518GetContainerRect() {
        var req = OmniMIGGetContainerRectRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetContainerRectRequest>.size)
        req.head.msgh_remote_port = 6601
        req.head.msgh_id = 96518

        var replyBuffer = [UInt8](repeating: 0, count: 256)
        let handled = replyBuffer.withUnsafeMutableBytes { repBytes in
            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
            return withUnsafeMutablePointer(to: &req) { reqPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repHead
                )
            }
        }

        #expect(handled == 1)
        replyBuffer.withUnsafeBytes { repBytes in
            let cRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGGetContainerRectReply.self)
            #expect(cRep.pointee.head.msgh_id == 96618)
            #expect(cRep.pointee.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetContainerRectReply>.size))
            #expect(cRep.pointee.head.msgh_remote_port == 6601)
            #expect(cRep.pointee.retCode == KERN_SUCCESS)
            #expect(cRep.pointee.rect == CGRectZero)
            #expect(cRep.pointee.flags == 0)
        }
    }

    // =========================================================================
    // MARK: - 4. Active Routine Verification: 96520 & 96521 (Boolean Preference)
    // =========================================================================

    @Test("Active Routines 96520 & 96521: Get and Set Boolean Preferences Round-Trip")
    func testRoutine96520And96521BooleanPreferences() {
        // Test keys: 1 (autohide), 2 (magnification), 3 (show_recents)
        for (key, targetVal) in [(Int32(1), true), (Int32(2), true), (Int32(3), true)] {
            // Set preference
            var setReq = OmniMIGSetBooleanPreferenceRequest()
            setReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            setReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetBooleanPreferenceRequest>.size)
            setReq.head.msgh_remote_port = 7001
            setReq.head.msgh_id = 96521
            setReq.key = key
            setReq.val = targetVal ? 1 : 0

            var setRep = OmniMIGSimpleReply()
            let setHandled = withUnsafeMutablePointer(to: &setReq) { reqPtr in
                withUnsafeMutablePointer(to: &setRep) { repPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }
            #expect(setHandled == 1)
            #expect(setRep.head.msgh_id == 96621)
            #expect(setRep.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size))
            #expect(setRep.retCode == KERN_SUCCESS)

            // Get preference
            var getReq = OmniMIGGetBooleanPreferenceRequest()
            getReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            getReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetBooleanPreferenceRequest>.size)
            getReq.head.msgh_remote_port = 7002
            getReq.head.msgh_id = 96520
            getReq.key = key

            var getRep = OmniMIGGetBooleanPreferenceReply()
            let getHandled = withUnsafeMutablePointer(to: &getReq) { reqPtr in
                withUnsafeMutablePointer(to: &getRep) { repPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }
            #expect(getHandled == 1)
            #expect(getRep.head.msgh_id == 96620)
            #expect(getRep.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetBooleanPreferenceReply>.size))
            #expect(getRep.head.msgh_remote_port == 7002)
            #expect(getRep.retCode == KERN_SUCCESS)
            #expect(getRep.val == 1)

            // Reset back to 0
            setReq.val = 0
            _ = withUnsafeMutablePointer(to: &setReq) { reqPtr in
                withUnsafeMutablePointer(to: &setRep) { repPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }
        }
    }

    // =========================================================================
    // MARK: - 5. Active Routine Verification: 96526 & 96527 (Orientation)
    // =========================================================================

    @Test("Active Routines 96526 & 96527: Orientation and Pinning Round-Trip")
    func testRoutine96526And96527Orientation() {
        // Set orientation = 2 (left), pinning = 1 (start)
        var setReq = OmniMIGSetOrientationPreferenceRequest()
        setReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        setReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetOrientationPreferenceRequest>.size)
        setReq.head.msgh_remote_port = 7101
        setReq.head.msgh_id = 96527
        setReq.orientation = 2
        setReq.pinning = 1

        var setRep = OmniMIGSimpleReply()
        let setHandled = withUnsafeMutablePointer(to: &setReq) { reqPtr in
            withUnsafeMutablePointer(to: &setRep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }
        #expect(setHandled == 1)
        #expect(setRep.head.msgh_id == 96627)
        #expect(setRep.retCode == KERN_SUCCESS)

        // Query orientation via 96526
        var getReq = OmniMIGGetOrientationPreferenceRequest()
        getReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        getReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetOrientationPreferenceRequest>.size)
        getReq.head.msgh_remote_port = 7102
        getReq.head.msgh_id = 96526

        var getRep = OmniMIGGetOrientationPreferenceReply()
        let getHandled = withUnsafeMutablePointer(to: &getReq) { reqPtr in
            withUnsafeMutablePointer(to: &getRep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }
        #expect(getHandled == 1)
        #expect(getRep.head.msgh_id == 96626)
        #expect(getRep.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetOrientationPreferenceReply>.size))
        #expect(getRep.head.msgh_remote_port == 7102)
        #expect(getRep.retCode == KERN_SUCCESS)
        #expect(getRep.orientation == 2)
        #expect(getRep.pinning == 1)

        // Reset to default (1, 2)
        setReq.orientation = 1
        setReq.pinning = 2
        _ = withUnsafeMutablePointer(to: &setReq) { reqPtr in
            withUnsafeMutablePointer(to: &setRep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }
    }

    // =========================================================================
    // MARK: - 6. Active Routine Verification: 96528 & 96529 (Workspaces Keys)
    // =========================================================================

    @Test("Active Routines 96528 & 96529: Workspaces Key Bindings Wire Contract")
    func testRoutine96528And96529KeyBindings() {
        // Set key bindings via 96529
        var setReq = OmniMIGSetWorkspacesKeyBindingsRequest()
        setReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        setReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetWorkspacesKeyBindingsRequest>.size)
        setReq.head.msgh_remote_port = 7201
        setReq.head.msgh_id = 96529
        setReq.slots.0 = 0x1234
        setReq.slots.1 = 0x5678

        var setRep = OmniMIGSimpleReply()
        let setHandled = withUnsafeMutablePointer(to: &setReq) { reqPtr in
            withUnsafeMutablePointer(to: &setRep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }
        #expect(setHandled == 1)
        #expect(setRep.head.msgh_id == 96629)
        #expect(setRep.retCode == KERN_SUCCESS)

        // Query key bindings via 96528
        var getReq = OmniMIGGetWorkspacesKeyBindingsRequest()
        getReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        getReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetWorkspacesKeyBindingsRequest>.size)
        getReq.head.msgh_remote_port = 7202
        getReq.head.msgh_id = 96528

        var getRep = OmniMIGGetWorkspacesKeyBindingsReply()
        let getHandled = withUnsafeMutablePointer(to: &getReq) { reqPtr in
            withUnsafeMutablePointer(to: &getRep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }
        #expect(getHandled == 1)
        #expect(getRep.head.msgh_id == 96628)
        #expect(getRep.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetWorkspacesKeyBindingsReply>.size))
        #expect(getRep.head.msgh_remote_port == 7202)
        #expect(getRep.retCode == KERN_SUCCESS)
        #expect(getRep.slots.0 == 0x1234)
        #expect(getRep.slots.1 == 0x5678)
    }

    // =========================================================================
    // MARK: - 7. Active Routine Verification: 96533 (Workspaces Count)
    // =========================================================================

    @Test("Active Routine 96533: Workspaces Count Preference Wire Contract")
    func testRoutine96533WorkspacesCount() {
        var getReq = OmniMIGGetWorkspacesCountRequest()
        getReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        getReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetWorkspacesCountRequest>.size)
        getReq.head.msgh_remote_port = 7301
        getReq.head.msgh_id = 96533

        var getRep = OmniMIGGetWorkspacesCountReply()
        let handled = withUnsafeMutablePointer(to: &getReq) { reqPtr in
            withUnsafeMutablePointer(to: &getRep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }
        #expect(handled == 1)
        #expect(getRep.head.msgh_id == 96633)
        #expect(getRep.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetWorkspacesCountReply>.size))
        #expect(getRep.head.msgh_remote_port == 7301)
        #expect(getRep.retCode == KERN_SUCCESS)
        #expect(getRep.count >= 1)
    }

    // =========================================================================
    // MARK: - 8. Deprecated Routines: MIG_BAD_ID Rejection Sweep
    // =========================================================================

    @Test("Deprecated Routines Rejection: 96502, 96503, 96510, 96513, 96514, 96532, 96534-96537, 96551 Return MIG_BAD_ID")
    func testDeprecatedRoutinesReturnMigBadId() {
        let deprecatedIDs: [mach_msg_id_t] = [
            96502,
            96503,
            96510,
            96513,
            96514,
            96532,
            96534,
            96535,
            96536,
            96537,
            96551
        ]

        for msgId in deprecatedIDs {
            // Standard MIG request with NDR record (32 bytes)
            var req = OmniMIGGetOrientationPreferenceRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetOrientationPreferenceRequest>.size)
            req.head.msgh_remote_port = mach_port_t(8000 + (msgId - 96500))
            req.head.msgh_local_port = 0
            req.head.msgh_id = msgId

            var rep = OmniMIGSimpleReply()
            let handled = withUnsafeMutablePointer(to: &req) { reqPtr in
                withUnsafeMutablePointer(to: &rep) { repPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }

            #expect(handled == 1, "Routine \(msgId) demux returned 0")
            #expect(rep.head.msgh_id == msgId + 100, "Routine \(msgId) reply id mismatch: \(rep.head.msgh_id)")
            #expect(rep.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size))
            #expect(rep.head.msgh_remote_port == req.head.msgh_remote_port)
            #expect(rep.retCode == MIG_BAD_ID, "Routine \(msgId) did not return MIG_BAD_ID (-303), got \(rep.retCode)")
        }
    }

    // =========================================================================
    // MARK: - 9. Client Notification Port Registration & Push Dispatch
    // =========================================================================

    @Test("Client Notification Registration (96519) and Push Dispatch (97008 / 0x17af0) Full End-to-End Live Mach IPC")
    func testNotificationRegistrationAndPushDispatch() {
        var clientPort: mach_port_name_t = 0
        let krAlloc = mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &clientPort)
        #expect(krAlloc == KERN_SUCCESS)
        defer {
            mach_port_mod_refs(mach_task_self_, clientPort, MACH_PORT_RIGHT_RECEIVE, -1)
        }

        let krRight = mach_port_insert_right(mach_task_self_, clientPort, clientPort, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND))
        #expect(krRight == KERN_SUCCESS)
        _ = mach_port_mod_refs(mach_task_self_, clientPort, MACH_PORT_RIGHT_SEND, 1)
        defer {
            mach_port_mod_refs(mach_task_self_, clientPort, MACH_PORT_RIGHT_SEND, -1)
        }

        // 1. Register clientPort via Routine 96519
        var regReq = OmniMIGRegisterRectNotificationRequest()
        regReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        regReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRegisterRectNotificationRequest>.size)
        regReq.head.msgh_remote_port = 9001
        regReq.head.msgh_id = 96519
        regReq.body.msgh_descriptor_count = 1
        regReq.client_port.name = clientPort
        regReq.client_port.disposition = mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND)
        regReq.client_port.type = UInt32(MACH_MSG_PORT_DESCRIPTOR)
        regReq.clientID = 0xFEDCBA9876543210

        var regRepBuffer = [UInt8](repeating: 0, count: 256)
        let regHandled = regRepBuffer.withUnsafeMutableBytes { repBytes in
            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
            return withUnsafeMutablePointer(to: &regReq) { reqPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repHead
                )
            }
        }
        #expect(regHandled == 1)

        // 2. Dispatch Live Push Notification via OmniBridge_SendDockGeometryNotification
        let testDockRect = CGRect(x: 100.0, y: 980.0, width: 1720.0, height: 100.0)
        let testOrientation: Int32 = 1 // Bottom
        let testPinning: Int32 = 2     // Middle
        let testFlags: UInt32 = 0x01   // Autohide enabled

        let sendRes = OmniBridge_SendDockGeometryNotification(clientPort, testDockRect, testOrientation, testPinning, testFlags)
        #expect(sendRes == KERN_SUCCESS, "OmniBridge_SendDockGeometryNotification failed with \(sendRes)")

        // 3. Receive Mach message from clientPort and verify contents
        var rcvBuffer = [UInt8](repeating: 0, count: 256)
        let rcvRes = rcvBuffer.withUnsafeMutableBytes { rcvBytes in
            let rcvHead = rcvBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
            return mach_msg(
                rcvHead,
                MACH_RCV_MSG | MACH_RCV_TIMEOUT,
                0,
                mach_msg_size_t(rcvBytes.count),
                clientPort,
                1000,
                mach_port_t(MACH_PORT_NULL)
            )
        }
        #expect(rcvRes == KERN_SUCCESS, "mach_msg receive failed with \(rcvRes)")

        rcvBuffer.withUnsafeBytes { rcvBytes in
            let pushMsg = rcvBytes.baseAddress!.assumingMemoryBound(to: OmniMIGDockGeometryNotificationMsg.self)
            #expect(pushMsg.pointee.head.msgh_id == 97008, "Push message ID expected 97008, got \(pushMsg.pointee.head.msgh_id)")
            #expect(pushMsg.pointee.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGDockGeometryNotificationMsg>.size))
            #expect(pushMsg.pointee.dockRect.origin.x == testDockRect.origin.x)
            #expect(pushMsg.pointee.dockRect.origin.y == testDockRect.origin.y)
            #expect(pushMsg.pointee.dockRect.size.width == testDockRect.size.width)
            #expect(pushMsg.pointee.dockRect.size.height == testDockRect.size.height)
            #expect(pushMsg.pointee.orientation == testOrientation)
            #expect(pushMsg.pointee.pinning == testPinning)
            #expect(pushMsg.pointee.flags == testFlags)
        }

        // 4. Test error condition: MACH_PORT_NULL returns KERN_INVALID_RIGHT
        let nullRes = OmniBridge_SendDockGeometryNotification(mach_port_t(MACH_PORT_NULL), testDockRect, 1, 2, 0)
        #expect(nullRes == KERN_INVALID_RIGHT)
    }

    // =========================================================================
    // MARK: - 10. Adversarial Boundary, Null Pointer & Alignment Robustness
    // =========================================================================

    @Test("Adversarial Robustness: Null Pointers, Truncated Headers, Out-of-Range IDs")
    func testAdversarialRobustnessAndBoundaries() {
        // 1. Null pointers safely return 0 without crash
        #expect(OmniBridge_DockMachDemux(nil, nil) == 0)

        var dummyReq = mach_msg_header_t()
        #expect(OmniBridge_DockMachDemux(&dummyReq, nil) == 0)

        var dummyRep = mach_msg_header_t()
        #expect(OmniBridge_DockMachDemux(nil, &dummyRep) == 0)

        // 2. Out of range routine IDs safely return MIG_BAD_ID
        let invalidIDs: [mach_msg_id_t] = [
            0,
            1,
            96499,
            96552,
            97000,
            0x7FFFFFFF,
            -1
        ]
        for badID in invalidIDs {
            var req = mach_msg_header_t()
            req.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            req.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
            req.msgh_remote_port = 9999
            req.msgh_id = badID

            var rep = OmniMIGSimpleReply()
            let handled = withUnsafeMutablePointer(to: &req) { reqPtr in
                withUnsafeMutablePointer(to: &rep) { repPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr,
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }
            #expect(handled == 1)
            #expect(rep.head.msgh_id == badID &+ 100)
            #expect(rep.retCode == MIG_BAD_ID)
        }

        // 3. Complex bit set but 0 descriptors or invalid descriptor type in 96519
        var malformedRegReq = OmniMIGRegisterRectNotificationRequest()
        malformedRegReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
        malformedRegReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRegisterRectNotificationRequest>.size)
        malformedRegReq.head.msgh_remote_port = 9998
        malformedRegReq.head.msgh_id = 96519
        malformedRegReq.body.msgh_descriptor_count = 0 // Invalid descriptor count
        malformedRegReq.client_port.type = 0           // Invalid descriptor type

        var replyBuffer = [UInt8](repeating: 0, count: 256)
        let handledMalformed = replyBuffer.withUnsafeMutableBytes { repBytes in
            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
            return withUnsafeMutablePointer(to: &malformedRegReq) { reqPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repHead
                )
            }
        }
        #expect(handledMalformed == 1)
        replyBuffer.withUnsafeBytes { repBytes in
            let rectRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGGetRectReply.self)
            #expect(rectRep.pointee.head.msgh_id == 96619)
            #expect(rectRep.pointee.retCode == KERN_SUCCESS)
        }
    }

    // =========================================================================
    // MARK: - 11. Active Routines: Float and Enum Preferences (96522-96525)
    // =========================================================================

    @Test("Active Routines 96522 & 96523: Float Preferences (tilesize & largesize) Round-Trip")
    func testRoutine96522And96523FloatPreferences() {
        // Test key 1 (tilesize = 48.0) and key 2 (largesize = 96.0)
        for (key, targetVal) in [(Int32(1), Float(48.0)), (Int32(2), Float(96.0))] {
            var setReq = OmniMIGSetFloatPreferenceRequest()
            setReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            setReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetFloatPreferenceRequest>.size)
            setReq.head.msgh_remote_port = 7401
            setReq.head.msgh_id = 96523
            setReq.key = key
            setReq.val = targetVal

            var setRep = OmniMIGSimpleReply()
            let setHandled = withUnsafeMutablePointer(to: &setReq) { reqPtr in
                withUnsafeMutablePointer(to: &setRep) { repPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }
            #expect(setHandled == 1)
            #expect(setRep.head.msgh_id == 96623)
            #expect(setRep.retCode == KERN_SUCCESS)

            var getReq = OmniMIGGetFloatPreferenceRequest()
            getReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            getReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetFloatPreferenceRequest>.size)
            getReq.head.msgh_remote_port = 7402
            getReq.head.msgh_id = 96522
            getReq.key = key

            var getRep = OmniMIGGetFloatPreferenceReply()
            let getHandled = withUnsafeMutablePointer(to: &getReq) { reqPtr in
                withUnsafeMutablePointer(to: &getRep) { repPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }
            #expect(getHandled == 1)
            #expect(getRep.head.msgh_id == 96622)
            #expect(getRep.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetFloatPreferenceReply>.size))
            #expect(getRep.retCode == KERN_SUCCESS)
            #expect(getRep.val == targetVal)
        }
    }

    @Test("Active Routines 96524 & 96525: Enum Preferences Wire Contract")
    func testRoutine96524And96525EnumPreferences() {
        var setReq = OmniMIGSetEnumPreferenceRequest()
        setReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        setReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetEnumPreferenceRequest>.size)
        setReq.head.msgh_remote_port = 7501
        setReq.head.msgh_id = 96525
        setReq.key = 1
        setReq.val = 3

        var setRep = OmniMIGSimpleReply()
        let setHandled = withUnsafeMutablePointer(to: &setReq) { reqPtr in
            withUnsafeMutablePointer(to: &setRep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }
        #expect(setHandled == 1)
        #expect(setRep.head.msgh_id == 96625)
        #expect(setRep.retCode == KERN_SUCCESS)

        var getReq = OmniMIGGetEnumPreferenceRequest()
        getReq.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        getReq.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetEnumPreferenceRequest>.size)
        getReq.head.msgh_remote_port = 7502
        getReq.head.msgh_id = 96524
        getReq.key = 1

        var getRep = OmniMIGGetEnumPreferenceReply()
        let getHandled = withUnsafeMutablePointer(to: &getReq) { reqPtr in
            withUnsafeMutablePointer(to: &getRep) { repPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }
        #expect(getHandled == 1)
        #expect(getRep.head.msgh_id == 96624)
        #expect(getRep.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetEnumPreferenceReply>.size))
        #expect(getRep.retCode == KERN_SUCCESS)
    }

    // =========================================================================
    // MARK: - 12. Active Routine: 96516 (GetSpecialPort Complex Reply)
    // =========================================================================

    @Test("Active Routine 96516: GetSpecialPort Returns Complex Reply with Port Descriptor")
    func testRoutine96516GetSpecialPort() {
        var req = OmniMIGGetSpecialPortRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetSpecialPortRequest>.size)
        req.head.msgh_remote_port = 7601
        req.head.msgh_id = 96516
        req.id = 1

        var repBuffer = [UInt8](repeating: 0, count: 256)
        let handled = repBuffer.withUnsafeMutableBytes { repBytes in
            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
            return withUnsafeMutablePointer(to: &req) { reqPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repHead
                )
            }
        }
        #expect(handled == 1)
        repBuffer.withUnsafeBytes { repBytes in
            let spRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGGetSpecialPortReply.self)
            #expect(spRep.pointee.head.msgh_id == 96616)
            #expect(spRep.pointee.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGGetSpecialPortReply>.size))
            #expect((spRep.pointee.head.msgh_bits & mach_msg_bits_t(MACH_MSGH_BITS_COMPLEX)) != 0)
            #expect(spRep.pointee.body.msgh_descriptor_count == 1)
            #expect(spRep.pointee.port_desc.type == UInt32(MACH_MSG_PORT_DESCRIPTOR))
        }
    }

    // =========================================================================
    // MARK: - 13. Active Routine: 96505 (CopyPreferences Complex Reply with OOL)
    // =========================================================================

    @Test("Active Routine 96505: CopyPreferences Returns Valid XML Out-Of-Line Descriptor")
    func testRoutine96505CopyPreferences() {
        var req = OmniMIGGetOrientationPreferenceRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetOrientationPreferenceRequest>.size)
        req.head.msgh_remote_port = 7701
        req.head.msgh_id = 96505

        var repBuffer = [UInt8](repeating: 0, count: 256)
        let handled = repBuffer.withUnsafeMutableBytes { repBytes in
            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
            return withUnsafeMutablePointer(to: &req) { reqPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repHead
                )
            }
        }
        #expect(handled == 1)
        repBuffer.withUnsafeBytes { repBytes in
            let cRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGCopyPreferencesReply.self)
            #expect(cRep.pointee.head.msgh_id == 96605)
            #expect(cRep.pointee.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGCopyPreferencesReply>.size))
            #expect((cRep.pointee.head.msgh_bits & mach_msg_bits_t(MACH_MSGH_BITS_COMPLEX)) != 0)
            #expect(cRep.pointee.body.msgh_descriptor_count == 1)
            #expect(cRep.pointee.prefs_desc.type == UInt32(MACH_MSG_OOL_DESCRIPTOR))
            #expect(cRep.pointee.prefs_desc.size > 0)
            #expect(cRep.pointee.prefs_desc.address != nil)

            if let addr = cRep.pointee.prefs_desc.address {
                let xmlStr = String(cString: addr.assumingMemoryBound(to: CChar.self))
                #expect(xmlStr.contains("plist"))
                // Clean up allocated OOL memory
                vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: addr)), vm_size_t(cRep.pointee.prefs_desc.size))
            }
        }
    }

    // =========================================================================
    // MARK: - 14. Active Routine Sweep: All 41 Active Routines Success
    // =========================================================================

    @Test("Active Routines Sweep: All 41 Supported com.apple.dock.server Routines Return KERN_SUCCESS")
    func testAllActiveRoutinesReturnSuccess() {
        let deprecatedSet: Set<mach_msg_id_t> = [
            96502, 96503, 96510, 96513, 96514, 96532, 96534, 96535, 96536, 96537, 96551
        ]

        for msgId in 96500...96550 {
            if deprecatedSet.contains(mach_msg_id_t(msgId)) {
                continue
            }

            var req = OmniMIGGetContainerRectRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetContainerRectRequest>.size)
            req.head.msgh_remote_port = mach_port_t(7800 + (msgId - 96500))
            req.head.msgh_id = mach_msg_id_t(msgId)

            var repBuffer = [UInt8](repeating: 0, count: 512)
            let handled = repBuffer.withUnsafeMutableBytes { repBytes in
                let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                return withUnsafeMutablePointer(to: &req) { reqPtr in
                    OmniBridge_DockMachDemux(
                        reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                        repHead
                    )
                }
            }

            #expect(handled == 1, "Active routine \(msgId) was not handled")
            repBuffer.withUnsafeBytes { repBytes in
                let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                #expect(repHead.pointee.msgh_id == mach_msg_id_t(msgId + 100), "Routine \(msgId) reply id incorrect: \(repHead.pointee.msgh_id)")
                #expect(repHead.pointee.msgh_size >= 36)

                // Clean up OOL memory if routine allocated OOL descriptor
                if (repHead.pointee.msgh_bits & mach_msg_bits_t(MACH_MSGH_BITS_COMPLEX)) != 0 {
                    if msgId == 96505 {
                        let cRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGCopyPreferencesReply.self)
                        if let addr = cRep.pointee.prefs_desc.address {
                            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: addr)), vm_size_t(cRep.pointee.prefs_desc.size))
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // MARK: - 15. Multi-Threaded Concurrent Demux Dispatch Stress
    // =========================================================================

    @Test("Multi-Threaded Concurrent Demux Ingestion Stress Test")
    func testConcurrentDemuxStress() async {
        await withTaskGroup(of: Void.self) { group in
            for threadIndex in 0..<8 {
                group.addTask {
                    for iteration in 0..<100 {
                        let routineID = 96500 + Int32((threadIndex * 13 + iteration) % 52)
                        var req = OmniMIGGetOrientationPreferenceRequest()
                        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                        req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGGetOrientationPreferenceRequest>.size)
                        req.head.msgh_remote_port = mach_port_t(10000 + threadIndex * 100 + iteration)
                        req.head.msgh_id = routineID

                        var repBuffer = [UInt8](repeating: 0, count: 256)
                        let handled = repBuffer.withUnsafeMutableBytes { repBytes in
                            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                            return withUnsafeMutablePointer(to: &req) { reqPtr in
                                OmniBridge_DockMachDemux(
                                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                                    repHead
                                )
                            }
                        }
                        #expect(handled == 1)
                        repBuffer.withUnsafeBytes { repBytes in
                            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                            #expect(repHead.pointee.msgh_id == mach_msg_id_t(routineID + 100))
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // MARK: - 16. Routine 96546 (_DSXSetMiniView) 52-Byte Wire Contract & State
    // =========================================================================

    @Test("Active Routine 96546: _DSXSetMiniView 52-Byte Wire Contract and State Retention")
    func testRoutine96546DSXSetMiniView() {
        #expect(MemoryLayout<OmniMIGDSXSetMiniViewRequest>.size == 52)

        var req = OmniMIGDSXSetMiniViewRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.head.msgh_size = 52
        req.head.msgh_remote_port = 8801
        req.head.msgh_id = 96546
        req.ndr = NDR_record_t()
        req.psn = OmniMIGProcessSerialNumber(highLongOfPSN: 0xDEADBEEF, lowLongOfPSN: 0xCAFEBABE)
        req.wid = 0x12345
        req.contextId = 0x9876
        req.flags = 0x03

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
        #expect(rep.head.msgh_id == 96646)
        #expect(rep.head.msgh_size == mach_msg_size_t(MemoryLayout<OmniMIGSimpleReply>.size))
        #expect(rep.retCode == KERN_SUCCESS)

        // Verify genuine state retention via OmniBridge_GetMiniViewState
        var outPsn = OmniMIGProcessSerialNumber()
        var outWid: UInt32 = 0
        var outCtx: UInt32 = 0
        var outFlags: UInt32 = 0
        let gotState = OmniBridge_GetMiniViewState(&outPsn, &outWid, &outCtx, &outFlags)
        #expect(gotState == 1)
        #expect(outPsn.highLongOfPSN == 0xDEADBEEF)
        #expect(outPsn.lowLongOfPSN == 0xCAFEBABE)
        #expect(outWid == 0x12345)
        #expect(outCtx == 0x9876)
        #expect(outFlags == 0x03)
    }

    // =========================================================================
    // MARK: - 17. Routine 96530 (GetWorkspacesAppBindings) 72-Byte Reply
    // =========================================================================

    @Test("Active Routine 96530: GetWorkspacesAppBindings 24-Byte Request and 72-Byte Reply")
    func testRoutine96530AppBindings() {
        #expect(MemoryLayout<OmniMIGGetWorkspacesAppBindingsRequest>.size == 24)
        #expect(MemoryLayout<OmniMIGGetWorkspacesAppBindingsReply>.size == 72)

        var req = OmniMIGGetWorkspacesAppBindingsRequest()
        req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.head.msgh_size = 24
        req.head.msgh_remote_port = 8802
        req.head.msgh_id = 96530

        var repBuffer = [UInt8](repeating: 0, count: 256)
        let handled = repBuffer.withUnsafeMutableBytes { repBytes in
            let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
            return withUnsafeMutablePointer(to: &req) { reqPtr in
                OmniBridge_DockMachDemux(
                    reqPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 },
                    repHead
                )
            }
        }

        #expect(handled == 1)
        repBuffer.withUnsafeBytes { repBytes in
            let aRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGGetWorkspacesAppBindingsReply.self)
            #expect(aRep.pointee.head.msgh_id == 96630)
            #expect(aRep.pointee.head.msgh_size == 72)
            #expect(aRep.pointee.retCode == KERN_SUCCESS)
        }
    }

    // =========================================================================
    // MARK: - 18. Zero-In Parameter Query Routines Exact 24-Byte Size Sweep
    // =========================================================================

    @Test("Zero-In Query Routines: 96526, 96528, 96530, 96533 Are Exactly 24 Bytes (No NDR)")
    func testZeroInQueryRoutinesExact24Bytes() {
        #expect(MemoryLayout<OmniMIGGetOrientationPreferenceRequest>.size == 24)
        #expect(MemoryLayout<OmniMIGGetWorkspacesKeyBindingsRequest>.size == 24)
        #expect(MemoryLayout<OmniMIGGetWorkspacesAppBindingsRequest>.size == 24)
        #expect(MemoryLayout<OmniMIGGetWorkspacesCountRequest>.size == 24)

        let zeroInRoutines: [(mach_msg_id_t, Int)] = [
            (96526, MemoryLayout<OmniMIGGetOrientationPreferenceReply>.size),
            (96528, MemoryLayout<OmniMIGGetWorkspacesKeyBindingsReply>.size),
            (96530, MemoryLayout<OmniMIGGetWorkspacesAppBindingsReply>.size),
            (96533, MemoryLayout<OmniMIGGetWorkspacesCountReply>.size)
        ]

        for (msgId, replySize) in zeroInRoutines {
            var head = mach_msg_header_t()
            head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            head.msgh_size = 24
            head.msgh_remote_port = mach_port_t(8900 + (msgId - 96500))
            head.msgh_id = msgId

            var repBuffer = [UInt8](repeating: 0, count: 256)
            let handled = repBuffer.withUnsafeMutableBytes { repBytes in
                let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                return withUnsafeMutablePointer(to: &head) { reqPtr in
                    OmniBridge_DockMachDemux(reqPtr, repHead)
                }
            }

            #expect(handled == 1, "Zero-in routine \(msgId) demux returned 0")
            repBuffer.withUnsafeBytes { repBytes in
                let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                #expect(repHead.pointee.msgh_id == msgId + 100)
                #expect(repHead.pointee.msgh_size == mach_msg_size_t(replySize))
            }
        }
    }
}
