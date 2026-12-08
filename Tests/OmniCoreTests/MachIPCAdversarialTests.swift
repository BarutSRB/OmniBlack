import Testing
import Foundation
import CoreGraphics
import OmniBridge
@testable import OmniCore

extension Phase5IntegrationTests {
    @Suite("OmniCore Mach IPC Adversarial & Stress Challenge", .serialized)
    struct MachIPCAdversarialTests {

        final class AdversarialRecorder: @unchecked Sendable {
            private let lock = NSLock()
            var bounces: [(bundleID: String, op: Int32)] = []
            var minimizes: [(wid: UInt32, title: String, txId: Int32)] = []
            var restores: [(wid: UInt32, orderWid: UInt32, op: Int32, txId: Int32)] = []
            var setDesktops: [(displayId: UInt32, spaceUUID: String, path: String)] = []
            var getDesktopHandler: (@Sendable (UInt32, String) -> String?)?

            func clear() {
                lock.lock()
                defer { lock.unlock() }
                bounces.removeAll()
                minimizes.removeAll()
                restores.removeAll()
                setDesktops.removeAll()
                getDesktopHandler = nil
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

            func recordSetDesktop(displayId: UInt32, spaceUUID: String, path: String) {
                lock.lock()
                defer { lock.unlock() }
                setDesktops.append((displayId, spaceUUID, path))
            }

            func resolveDesktop(displayId: UInt32, spaceUUID: String) -> String? {
                lock.lock()
                defer { lock.unlock() }
                return getDesktopHandler?(displayId, spaceUUID)
            }
        }

        private static let recorder = AdversarialRecorder()

        private static func registerTestCallbacks() {
            recorder.clear()
            var callbacks = OmniMIGCallbacks(
                bounce: { bundleIDPtr, op, userData in
                    guard let userData else { return }
                    let rec = Unmanaged<AdversarialRecorder>.fromOpaque(userData).takeUnretainedValue()
                    let bId = bundleIDPtr != nil ? String(cString: bundleIDPtr!) : ""
                    rec.recordBounce(bundleID: bId, op: op)
                },
                minimize: { wid, titlePtr, txId, userData in
                    guard let userData else { return }
                    let rec = Unmanaged<AdversarialRecorder>.fromOpaque(userData).takeUnretainedValue()
                    let title = titlePtr != nil ? String(cString: titlePtr!) : ""
                    rec.recordMinimize(wid: wid, title: title, txId: txId)
                },
                restore: { wid, orderWid, op, txId, userData in
                    guard let userData else { return }
                    let rec = Unmanaged<AdversarialRecorder>.fromOpaque(userData).takeUnretainedValue()
                    rec.recordRestore(wid: wid, orderWid: orderWid, op: op, txId: txId)
                },
                getDesktop: { displayId, spaceUUIDPtr, userData in
                    guard let userData else { return nil }
                    let rec = Unmanaged<AdversarialRecorder>.fromOpaque(userData).takeUnretainedValue()
                    let uuid = spaceUUIDPtr != nil ? String(cString: spaceUUIDPtr!) : ""
                    guard let path = rec.resolveDesktop(displayId: displayId, spaceUUID: uuid) else {
                        return nil
                    }
                    return path.withCString { strdup($0).map { UnsafePointer($0) } }
                },
                setDesktop: { displayId, spaceUUIDPtr, pathPtr, userData in
                    guard let userData else { return }
                    let rec = Unmanaged<AdversarialRecorder>.fromOpaque(userData).takeUnretainedValue()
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
        // MARK: - 1. Routine 96501 BounceAppTile Adversarial Boundary Tests
        // =========================================================================

        @Test("Adversarial 96501: Empty Bundle ID")
        func testBounceAppTileEmptyBundleID() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            var req = OmniMIGBounceAppTileRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            req.head.msgh_size = mach_msg_size_t(0x28 + 4)
            req.head.msgh_remote_port = 1001
            req.head.msgh_id = 96501
            req.bundleIdLen = 0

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
            #expect(Self.recorder.bounces.count == 1)
            #expect(Self.recorder.bounces[0].bundleID == "")
        }

        @Test("Adversarial 96501: 200-Byte Bundle ID Buffer Overrun Resistance")
        func testBounceAppTile200ByteBundleID() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            let longBundleID = String(repeating: "a", count: 200)
            let utf8 = Array(longBundleID.utf8CString)

            var req = OmniMIGBounceAppTileRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            req.head.msgh_remote_port = 1002
            req.head.msgh_id = 96501
            req.bundleIdLen = mach_msg_type_number_t(200)

            withUnsafeMutableBytes(of: &req.bundleId) { bytes in
                for i in 0..<200 {
                    bytes[i] = UInt8(bitPattern: utf8[i])
                }
            }

            let alignedLen = (req.bundleIdLen + 3) & ~3
            let opOffset = 0x28 + Int(alignedLen)
            let totalSize = opOffset + MemoryLayout<Int32>.size
            req.head.msgh_size = mach_msg_size_t(totalSize)

            withUnsafeMutableBytes(of: &req) { ptr in
                ptr.storeBytes(of: Int32(3), toByteOffset: opOffset, as: Int32.self)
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
            #expect(rep.retCode == KERN_SUCCESS)
            #expect(Self.recorder.bounces.count == 1)
            #expect(Self.recorder.bounces[0].bundleID == longBundleID)
            #expect(Self.recorder.bounces[0].op == 3)
        }

        @Test("Adversarial 96501: Extreme Negative / Zero Operation Codes")
        func testBounceAppTileExtremeOperationCodes() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            let testOps: [Int32] = [0, -1, Int32.min, Int32.max]
            for op in testOps {
                var req = OmniMIGBounceAppTilePSNRequest()
                req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGBounceAppTilePSNRequest>.size)
                req.head.msgh_remote_port = 1003
                req.head.msgh_id = 96501
                req.psn = OmniMIGProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 0) // zero lowLongOfPSN to prevent bundleIdLen confusion
                req.bounce_type = op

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
            }
            #expect(Self.recorder.bounces.count == 4)
            #expect(Self.recorder.bounces.map { $0.op } == testOps)
        }

        // =========================================================================
        // MARK: - 2. Routine 96507 MinimizeWindow Adversarial Boundary Tests
        // =========================================================================

        @Test("Adversarial 96507: Null OOL Title Descriptor Address Does Not Crash")
        func testMinimizeNullOOLDescriptorAddress() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            var req = OmniMIGMinimizeWindowRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGMinimizeWindowRequest>.size)
            req.head.msgh_remote_port = 2001
            req.head.msgh_id = 96507

            req.body.msgh_descriptor_count = 1
            req.title_desc.address = nil
            req.title_desc.size = 0
            req.title_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)
            req.wid = 0x55AA
            req.titleCnt = 100 // claims 100 bytes but address is nil
            req.transaction_id = 42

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
            #expect(Self.recorder.minimizes.count == 1)
            #expect(Self.recorder.minimizes[0].wid == 0x55AA)
            #expect(Self.recorder.minimizes[0].title == "") // Empty title extracted safely
            #expect(Self.recorder.minimizes[0].txId == 42)
        }

        @Test("Adversarial 96507: Maximum Window ID (0xFFFFFFFF) and Negative Transaction ID")
        func testMinimizeMaxWIDAndNegativeTxID() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            var req = OmniMIGMinimizeWindowRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGMinimizeWindowRequest>.size)
            req.head.msgh_remote_port = 2002
            req.head.msgh_id = 96507

            req.body.msgh_descriptor_count = 1
            req.title_desc.address = nil
            req.title_desc.size = 0
            req.title_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)
            req.wid = 0xFFFFFFFF
            req.titleCnt = 0
            req.transaction_id = UInt32(bitPattern: -1)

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
            #expect(Self.recorder.minimizes.count == 1)
            #expect(Self.recorder.minimizes[0].wid == 0xFFFFFFFF)
            #expect(Self.recorder.minimizes[0].txId == -1)
        }

        @Test("Adversarial 96507: Zero Window ID Discarded Safely Without Dispatch")
        func testMinimizeZeroWindowIDDiscarded() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            var req = OmniMIGMinimizeWindowRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGMinimizeWindowRequest>.size)
            req.head.msgh_remote_port = 2003
            req.head.msgh_id = 96507
            req.wid = 0 // Invalid Window ID
            req.transaction_id = 100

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
            #expect(Self.recorder.minimizes.isEmpty) // Correctly not dispatched
        }

        @Test("Adversarial 96507: Untrusted titleCnt Clamped Against OOL Descriptor Size")
        func testMinimizeWindowOOLTitleClampedToDescriptorSize() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            let titleStr = "Safari Window"
            var titleBytes = Array(titleStr.utf8)
            titleBytes.append(0)

            titleBytes.withUnsafeMutableBufferPointer { buf in
                var req = OmniMIGMinimizeWindowRequest()
                req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
                req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGMinimizeWindowRequest>.size)
                req.head.msgh_remote_port = 2004
                req.head.msgh_id = 96507

                req.body.msgh_descriptor_count = 1
                req.title_desc.address = UnsafeMutableRawPointer(mutating: buf.baseAddress)
                req.title_desc.size = mach_msg_size_t(buf.count) // exact size of buffer
                req.title_desc.type = mach_msg_descriptor_type_t(MACH_MSG_OOL_DESCRIPTOR)
                req.wid = 0x1234
                req.titleCnt = 2000 // Untrusted: exceeds title_desc.size!
                req.transaction_id = 77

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
            }

            #expect(Self.recorder.minimizes.count == 1)
            #expect(Self.recorder.minimizes[0].wid == 0x1234)
            #expect(Self.recorder.minimizes[0].title == "Safari Window")
            #expect(Self.recorder.minimizes[0].txId == 77)
        }

        // =========================================================================
        // MARK: - 3. Routine 96508 MinimizeManyWindows Boundary Tests
        // =========================================================================

        @Test("Adversarial 96508: Null OOL WIDs Descriptor Address Does Not Crash")
        func testMinimizeManyNullDescriptor() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            var req = OmniMIGMinimizeManyWindowsRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGMinimizeManyWindowsRequest>.size)
            req.head.msgh_remote_port = 3001
            req.head.msgh_id = 96508
            req.body.msgh_descriptor_count = 1
            req.wids_desc.address = nil
            req.wids_desc.size = 0
            req.widsCnt = 500
            req.transaction_id = 999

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
            #expect(Self.recorder.minimizes.isEmpty)
        }

        @Test("Adversarial 96508: Array of Boundary WIDs Dispatched Accurately")
        func testMinimizeManyBoundaryWIDs() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            var wids: [UInt32] = [1, 2, 0x1000, 0x7FFFFFFF, 0xFFFFFFFF]
            var req = OmniMIGMinimizeManyWindowsRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGMinimizeManyWindowsRequest>.size)
            req.head.msgh_remote_port = 3002
            req.head.msgh_id = 96508
            req.body.msgh_descriptor_count = 1
            req.widsCnt = mach_msg_type_number_t(wids.count)
            req.transaction_id = 456

            wids.withUnsafeMutableBufferPointer { buf in
                req.wids_desc.address = UnsafeMutableRawPointer(mutating: buf.baseAddress)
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
                #expect(rep.retCode == KERN_SUCCESS)
            }

            #expect(Self.recorder.minimizes.count == wids.count)
            #expect(Self.recorder.minimizes.map { $0.wid } == wids)
            #expect(Self.recorder.minimizes.allSatisfy { $0.txId == 456 })
        }

        @Test("Adversarial 96508: Untrusted widsCnt Clamped Against OOL Descriptor Size")
        func testMinimizeManyWindowsOOLWidsClampedToDescriptorSize() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            var wids: [UInt32] = [0x101, 0x102]
            var req = OmniMIGMinimizeManyWindowsRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGMinimizeManyWindowsRequest>.size)
            req.head.msgh_remote_port = 3003
            req.head.msgh_id = 96508
            req.body.msgh_descriptor_count = 1
            req.widsCnt = 50000 // Untrusted: claims 50,000 WIDs
            req.transaction_id = 888

            wids.withUnsafeMutableBufferPointer { buf in
                req.wids_desc.address = UnsafeMutableRawPointer(mutating: buf.baseAddress)
                req.wids_desc.size = mach_msg_size_t(buf.count * MemoryLayout<UInt32>.size) // Only 8 bytes (2 WIDs)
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
                #expect(rep.retCode == KERN_SUCCESS)
            }

            // Must clamp to 2 and not iterate 50,000 times!
            #expect(Self.recorder.minimizes.count == 2)
            #expect(Self.recorder.minimizes.map { $0.wid } == [0x101, 0x102])
            #expect(Self.recorder.minimizes.allSatisfy { $0.txId == 888 })
        }

        // =========================================================================
        // MARK: - 4. Routine 96509 RestoreWindow Adversarial Boundary Tests
        // =========================================================================

        @Test("Adversarial 96509: Max WID, Boundary Ordering, and Min/Max Transaction IDs")
        func testRestoreWindowBoundaryValues() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            let scenarios: [(wid: UInt32, orderWid: UInt32, op: Int32, txId: Int32)] = [
                (0xFFFFFFFF, 0xFFFFFFFF, kDockBridgeOrderAbove, 0),
                (0x1, 0x0, kDockBridgeOrderBelow, -1),
                (0x100, 0x200, kDockBridgeOrderOut, Int32.min),
                (0xABC, 0xDEF, 9999, Int32.max)
            ]

            for s in scenarios {
                var req = OmniMIGRestoreWindowRequest()
                req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGRestoreWindowRequest>.size)
                req.head.msgh_remote_port = 4001
                req.head.msgh_id = 96509
                req.wid = s.wid
                req.order_window = s.orderWid
                req.operation = s.op
                req.transaction_id = UInt32(bitPattern: s.txId)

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
            }

            #expect(Self.recorder.restores.count == scenarios.count)
            for (i, s) in scenarios.enumerated() {
                #expect(Self.recorder.restores[i].wid == s.wid)
                #expect(Self.recorder.restores[i].orderWid == s.orderWid)
                #expect(Self.recorder.restores[i].op == s.op)
                #expect(Self.recorder.restores[i].txId == s.txId)
            }
        }

        // =========================================================================
        // MARK: - 5. Routine 96547 & 96548 Desktop Configuration Adversarial Tests
        // =========================================================================

        @Test("Adversarial 96548: Null OOL Wallpaper Descriptor Address Does Not Crash")
        func testSetDesktopNullOOLAddress() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            var req = OmniMIGSetDesktopRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE)) | MACH_MSGH_BITS_COMPLEX
            req.head.msgh_size = mach_msg_size_t(MemoryLayout<OmniMIGSetDesktopRequest>.size)
            req.head.msgh_remote_port = 5001
            req.head.msgh_id = 96548
            req.body.msgh_descriptor_count = 1
            req.path_desc.address = nil
            req.path_desc.size = 100 // claims 100 bytes but nil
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
            #expect(Self.recorder.setDesktops.count == 1)
            #expect(Self.recorder.setDesktops[0].path == "") // Empty string safely extracted
        }

        @Test("Adversarial 96547: Truncated 36-Byte Request Does Not Read Out-of-Bounds spaceUUIDLen")
        func testRoutine96547TruncatedMessage36Bytes() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            // 36 bytes: head (24) + ndr (8) + display_id (4), spaceUUIDLen (offset 0x24) omitted
            var buffer = [UInt8](repeating: 0, count: 36)
            buffer.withUnsafeMutableBytes { rawBytes in
                let head = rawBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                head.pointee.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                head.pointee.msgh_size = 36
                head.pointee.msgh_remote_port = 5002
                head.pointee.msgh_id = 96547

                // display_id at offset 0x20 (byte 32)
                let dispPtr = rawBytes.baseAddress!.advanced(by: 32).assumingMemoryBound(to: UInt32.self)
                dispPtr.pointee = 7
            }

            var rep = OmniMIGSimpleReply()
            let handled = buffer.withUnsafeMutableBytes { rawBytes in
                let head = rawBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                return withUnsafeMutablePointer(to: &rep) { repPtr in
                    OmniBridge_DockMachDemux(
                        head,
                        repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                    )
                }
            }

            #expect(handled == 1)
            #expect(rep.retCode == KERN_SUCCESS)
        }

        @Test("Adversarial 96547: Integer Wrap-Around Protection on spaceUUIDLen 0xFFFFFFF0")
        func testRoutine96547IntegerOverflowWrapAround() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            // Construct 44-byte request with spaceUUIDLen = 0xFFFFFFF0
            var req = OmniMIGGetDesktopRequest()
            req.head.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
            req.head.msgh_size = 44
            req.head.msgh_remote_port = 5003
            req.head.msgh_id = 96547
            req.display_id = 1
            req.spaceUUIDLen = 0xFFFFFFF0 // Attempt 32-bit unsigned overflow: 0x2C + 0xFFFFFFF0 = 0x1C (28 <= 44)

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
        }

        // =========================================================================
        // MARK: - 6. Bare Header Fallback Sweep Across All 52 Routines (96500–96551)
        // =========================================================================

        @Test("Adversarial: Complete 52-Routine Bare Header Request Sweep Fallback to KERN_SUCCESS")
        func testBareHeaderSweepAllRoutines() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            let deprecatedSet: Set<mach_msg_id_t> = [
                96502, 96503, 96510, 96513, 96514, 96532, 96534, 96535, 96536, 96537, 96551
            ]

            for msgId in 96500...96551 {
                var req = mach_msg_header_t()
                req.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                req.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size) // 24 bytes only!
                req.msgh_remote_port = mach_port_t(6000 + (msgId - 96500))
                req.msgh_local_port = 0
                req.msgh_id = mach_msg_id_t(msgId)

                // Large reply buffer to safely capture standard or getRect reply
                var repBuffer = [UInt8](repeating: 0, count: 256)
                let handled = repBuffer.withUnsafeMutableBytes { repBytes in
                    let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                    return withUnsafeMutablePointer(to: &req) { reqPtr in
                        OmniBridge_DockMachDemux(reqPtr, repHead)
                    }
                }

                #expect(handled == 1, "Routine \(msgId) demux failed")

                repBuffer.withUnsafeBytes { repBytes in
                    let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                    #expect(repHead.pointee.msgh_id == mach_msg_id_t(msgId + 100))
                    #expect(repHead.pointee.msgh_remote_port == req.msgh_remote_port)

                    let isComplex = (repHead.pointee.msgh_bits & mach_msg_bits_t(MACH_MSGH_BITS_COMPLEX)) != 0
                    let retCode: kern_return_t
                    if isComplex && msgId == 96505 {
                        let cRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGCopyPreferencesReply.self)
                        retCode = KERN_SUCCESS
                        if let addr = cRep.pointee.prefs_desc.address {
                            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: addr)), vm_size_t(cRep.pointee.prefs_desc.size))
                        }
                    } else if isComplex && msgId == 96547 {
                        let dRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGGetDesktopReply.self)
                        retCode = KERN_SUCCESS
                        if let addr = dRep.pointee.path_desc.address {
                            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: addr)), vm_size_t(dRep.pointee.path_desc.size))
                        }
                    } else {
                        let simpleRep = repBytes.baseAddress!.assumingMemoryBound(to: OmniMIGSimpleReply.self)
                        retCode = simpleRep.pointee.retCode
                    }

                    let expectedCode: kern_return_t = deprecatedSet.contains(mach_msg_id_t(msgId)) ? MIG_BAD_ID : KERN_SUCCESS
                    #expect(retCode == expectedCode, "Routine \(msgId) returned \(retCode)")
                }
            }
        }

        // =========================================================================
        // MARK: - 7. Out-of-Range Message IDs Handled with MIG_BAD_ID
        // =========================================================================

        @Test("Adversarial: Out-of-Range Message IDs Safely Rejected with MIG_BAD_ID")
        func testOutOfRangeMsgIDs() {
            let outOfRangeIDs: [mach_msg_id_t] = [
                0,
                96499,
                96552,
                100000,
                0x7FFFFFFF,
                -1
            ]

            for msgId in outOfRangeIDs {
                var req = mach_msg_header_t()
                req.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
                req.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
                req.msgh_remote_port = 7777
                req.msgh_id = msgId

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
                #expect(rep.head.msgh_id == msgId &+ 100)
                #expect(rep.retCode == MIG_BAD_ID)
            }
        }

        // =========================================================================
        // MARK: - 8. Pseudo-Random Mutation / Fuzzing Harness (500 Iterations)
        // =========================================================================

        @Test("Adversarial: 500-Cycle Pseudo-Random Mach Message Mutation Fuzz Harness")
        func testRandomMutationFuzzHarness() {
            Self.registerTestCallbacks()
            defer { Self.cleanupTestCallbacks() }

            // Deterministic LCG pseudo-random generator
            var seed: UInt64 = 0xDEADBEEFCAFE1337
            func lcgRandom() -> UInt64 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return seed
            }

            var requestBuffer = [UInt8](repeating: 0, count: 4096)
            var replyBuffer = [UInt8](repeating: 0, count: 1024)

            for cycle in 0..<500 {
                // Generate semi-valid to completely malformed headers
                let msgId: UInt32 = (cycle % 4 == 0)
                    ? UInt32(96500 + Int(lcgRandom() % 52)) // valid dock range
                    : UInt32(truncatingIfNeeded: lcgRandom()) // arbitrary range

                let msgSize: UInt32 = UInt32(MemoryLayout<mach_msg_header_t>.size + Int(lcgRandom() % 512))
                let msghBits: UInt32 = (cycle % 3 == 0) ? UInt32(MACH_MSGH_BITS_COMPLEX) : 0

                // Fill buffer with pseudo-random bytes
                for i in 0..<Int(msgSize) {
                    requestBuffer[i] = UInt8(truncatingIfNeeded: lcgRandom())
                }

                // Overlay valid header bounds
                requestBuffer.withUnsafeMutableBytes { reqBytes in
                    let head = reqBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                    head.pointee.msgh_bits = msghBits
                    head.pointee.msgh_size = msgSize
                    head.pointee.msgh_remote_port = mach_port_t(truncatingIfNeeded: lcgRandom())
                    head.pointee.msgh_local_port = 0
                    head.pointee.msgh_id = mach_msg_id_t(bitPattern: msgId)
                }

                replyBuffer.withUnsafeMutableBytes { repBytes in
                    memset(repBytes.baseAddress!, 0, 1024)
                    let repHead = repBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                    requestBuffer.withUnsafeMutableBytes { reqBytes in
                        let reqHead = reqBytes.baseAddress!.assumingMemoryBound(to: mach_msg_header_t.self)
                        // Should never crash or hang
                        _ = OmniBridge_DockMachDemux(reqHead, repHead)
                    }
                }
            }

            // Verify demuxer survived all 500 iterations cleanly
            #expect(true)
        }
    }
}
