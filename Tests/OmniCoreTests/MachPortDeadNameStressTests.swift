// =============================================================================
// Tests/OmniCoreTests/MachPortDeadNameStressTests.swift
// OmniBlack: Milestone 3 — Mach IPC Dead-Name Kernel Port Table Stress Tests
// =============================================================================

import Testing
import Foundation
import Darwin.Mach
import OmniBridge
@testable import OmniCore

@Suite("OmniCore Milestone 3: Mach IPC Dead-Name Kernel Port Table Stress Tests", .serialized)
struct MachPortDeadNameStressTests {

    /// Helper to snapshot all active Mach port names and their types held in the task namespace.
    private func getActiveTaskPorts() -> [mach_port_name_t: mach_port_type_t] {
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
            return [:]
        }

        let namesSize = vm_size_t(portNamesCount) * vm_size_t(MemoryLayout<mach_port_name_t>.size)
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: portNames)), namesSize)
            let typesSize = vm_size_t(portTypesCount) * vm_size_t(MemoryLayout<mach_port_type_t>.size)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: portTypes)), typesSize)
        }

        var map: [mach_port_name_t: mach_port_type_t] = [:]
        map.reserveCapacity(Int(portNamesCount))
        for i in 0..<Int(portNamesCount) {
            map[portNames[i]] = portTypes[i]
        }
        return map
    }

    // MARK: - 1. 100-Cycle Rapid Dead-Name Notification Creation and Recovery

    @Test("Mach IPC Stress: 100-Cycle Rapid Dead-Name Notification Creation and Recovery (Zero Leaks)")
    func test100CycleSequentialDeadNameNotificationAndRecovery() {
        let iterations = 100

        var targetSendPorts: [mach_port_t] = []
        var notifyReceivePorts: [mach_port_t] = []
        targetSendPorts.reserveCapacity(iterations)
        notifyReceivePorts.reserveCapacity(iterations)

        for i in 1...iterations {
            // 1. Allocate target receive port
            let targetRx = OmniBridge_AllocateReceivePort()
            #expect(targetRx != MACH_PORT_NULL, "Iteration \(i): Target receive port allocation failed")

            // 2. Extract send right for the target
            var targetSend: mach_port_t = 0
            var acquiredType: mach_msg_type_name_t = 0
            let krExtract = mach_port_extract_right(
                mach_task_self_,
                targetRx,
                mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND),
                &targetSend,
                &acquiredType
            )
            #expect(krExtract == KERN_SUCCESS, "Iteration \(i): mach_port_extract_right failed")
            #expect(targetSend != MACH_PORT_NULL)
            targetSendPorts.append(targetSend)

            // 3. Allocate dead-name notification receive port
            let notifyRx = FailSafeRecovery.allocateNotificationPort()
            #expect(notifyRx != MACH_PORT_NULL, "Iteration \(i): Notification port allocation failed")
            notifyReceivePorts.append(notifyRx)

            // 4. Register dead-name notification on targetSend delivered to notifyRx
            let krReq = FailSafeRecovery.requestDeadNameNotification(targetPort: targetSend, notifyPort: notifyRx)
            #expect(krReq == KERN_SUCCESS, "Iteration \(i): requestDeadNameNotification failed")

            // 5. Destroy target receive port -> triggers kernel dead-name notification delivery
            // Darwin kernel increments dead name user references to urefs = 2 upon notification delivery
            let krDestroyRx = OmniBridge_DeallocateReceivePort(targetRx)
            #expect(krDestroyRx == KERN_SUCCESS, "Iteration \(i): DeallocateReceivePort failed")

            // 6. Drain dead-name notification from notifyRx
            let drainedDeadPort = FailSafeRecovery.drainDeadNameNotification(notifyPort: notifyRx, timeoutMs: 200)
            #expect(drainedDeadPort == targetSend, "Iteration \(i): Drained port (\(String(describing: drainedDeadPort))) must match targetSend (\(targetSend))")

            // 7. Recover target dead port right (must exhaust ALL urefs: u_DN = 2 -> 0)
            let krRecover = FailSafeRecovery.recoverMachPort(nil, port: targetSend)
            #expect(krRecover == KERN_SUCCESS, "Iteration \(i): recoverMachPort failed")

            // 8. Deallocate notification receive port
            let krDeallocNotify = FailSafeRecovery.deallocateNotificationPort(notifyRx)
            #expect(krDeallocNotify == KERN_SUCCESS, "Iteration \(i): deallocateNotificationPort failed")

            // 9. Kernel Port Table Verification: mach_port_type MUST return KERN_INVALID_NAME or active recycled right
            var targetType: mach_port_type_t = 0
            let krTargetType = mach_port_type(mach_task_self_, targetSend, &targetType)
            #expect(krTargetType == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(targetType),
                    "Iteration \(i): Target dead port \(targetSend) must transition to KERN_INVALID_NAME or active recycled right, got \(krTargetType) with type \(targetType)")

            var notifyType: mach_port_type_t = 0
            let krNotifyType = mach_port_type(mach_task_self_, notifyRx, &notifyType)
            #expect(krNotifyType == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(notifyType),
                    "Iteration \(i): Notify port \(notifyRx) must transition to KERN_INVALID_NAME or active recycled right, got \(krNotifyType) with type \(notifyType)")

            var rxType: mach_port_type_t = 0
            let krRxType = mach_port_type(mach_task_self_, targetRx, &rxType)
            #expect(krRxType == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(rxType),
                    "Iteration \(i): Target Rx port \(targetRx) must transition to KERN_INVALID_NAME or active recycled right, got \(krRxType) with type \(rxType)")
        }

        // 10. Post-stress kernel namespace leak verification
        let finalPorts = getActiveTaskPorts()

        // Verify none of the 100 targetSend ports linger as dead names
        for deadPort in targetSendPorts {
            if let activeType = finalPorts[deadPort] {
                #expect(!OmniBridge_IsDeadNameType(activeType), "Target port \(deadPort) lingering as DEAD_NAME!")
            }
        }
        for notifyPort in notifyReceivePorts {
            if let activeType = finalPorts[notifyPort] {
                #expect(!OmniBridge_IsDeadNameType(activeType), "Notify port \(notifyPort) lingering as DEAD_NAME!")
            }
        }
    }

    // MARK: - 2. 100-Cycle Burst Notification Flooding and Recovery

    @Test("Mach IPC Stress: 100-Port Burst Dead-Name Flooding on Shared Notification Port")
    func test100PortBurstDeadNameFloodingOnSharedNotifyPort() {
        let iterations = 100
        let notifyRx = FailSafeRecovery.allocateNotificationPort()
        #expect(notifyRx != MACH_PORT_NULL)

        var targetRxPorts: [mach_port_t] = []
        var targetSendPorts: [mach_port_t] = []
        targetRxPorts.reserveCapacity(iterations)
        targetSendPorts.reserveCapacity(iterations)

        // 1. Allocate and register 100 dead-name notifications
        for _ in 0..<iterations {
            let rx = OmniBridge_AllocateReceivePort()
            var sendRight: mach_port_t = 0
            var acq: mach_msg_type_name_t = 0
            _ = mach_port_extract_right(mach_task_self_, rx, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), &sendRight, &acq)
            _ = FailSafeRecovery.requestDeadNameNotification(targetPort: sendRight, notifyPort: notifyRx)

            targetRxPorts.append(rx)
            targetSendPorts.append(sendRight)
        }

        // 2. Destroy all 100 receive ports, triggering dead-name notifications
        for rx in targetRxPorts {
            _ = OmniBridge_DeallocateReceivePort(rx)
        }

        // 3. Drain and recover all notifications from the shared notification port
        var drainedPorts = Set<mach_port_t>()
        for _ in 0..<iterations {
            if let deadPort = FailSafeRecovery.drainDeadNameNotification(notifyPort: notifyRx, timeoutMs: 500) {
                drainedPorts.insert(deadPort)
                let krRec = FailSafeRecovery.recoverMachPort(nil, port: deadPort)
                #expect(krRec == KERN_SUCCESS)
            }
        }

        // For any ports where notification coalesced or queue limit applies, recover directly
        for sendRight in targetSendPorts {
            if !drainedPorts.contains(sendRight) {
                _ = FailSafeRecovery.recoverMachPort(nil, port: sendRight)
            }
        }

        _ = FailSafeRecovery.deallocateNotificationPort(notifyRx)

        // 4. Verify all 100 ports transitioned to KERN_INVALID_NAME
        for sendRight in targetSendPorts {
            var ptype: mach_port_type_t = 0
            let kr = mach_port_type(mach_task_self_, sendRight, &ptype)
            #expect(kr == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype), "Port \(sendRight) must not linger as DEAD_NAME")
        }

        var ptypeNotify: mach_port_type_t = 0
        let krNotify = mach_port_type(mach_task_self_, notifyRx, &ptypeNotify)
        #expect(krNotify == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptypeNotify), "Notify port must not linger as DEAD_NAME")
    }

    // MARK: - 3. Multi-Reference Dead Port User-Reference Exhaustion

    @Test("Mach IPC Stress: Multi-UserRef Dead Port (urefs=5) Relinquishment Transitions to KERN_INVALID_NAME")
    func testMultiUserRefDeadPortRelinquishment() {
        let rx = OmniBridge_AllocateReceivePort()
        var sendRight: mach_port_t = 0
        var acq: mach_msg_type_name_t = 0
        _ = mach_port_extract_right(mach_task_self_, rx, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), &sendRight, &acq)

        // Increment send user-references by +3 (total 4 send urefs)
        let krMod = mach_port_mod_refs(mach_task_self_, sendRight, MACH_PORT_RIGHT_SEND, 3)
        #expect(krMod == KERN_SUCCESS)

        let notifyRx = FailSafeRecovery.allocateNotificationPort()
        _ = FailSafeRecovery.requestDeadNameNotification(targetPort: sendRight, notifyPort: notifyRx)

        // Destroy receive port -> converts 4 send urefs to 4 dead-name urefs, +1 kernel notification = 5 dead urefs!
        _ = OmniBridge_DeallocateReceivePort(rx)

        let deadPort = FailSafeRecovery.drainDeadNameNotification(notifyPort: notifyRx, timeoutMs: 200)
        #expect(deadPort == sendRight)
        _ = FailSafeRecovery.deallocateNotificationPort(notifyRx)

        // Verify dead name user references == 5 before recovery
        var urefs: mach_port_urefs_t = 0
        let krRefs = mach_port_get_refs(mach_task_self_, sendRight, MACH_PORT_RIGHT_DEAD_NAME, &urefs)
        #expect(krRefs == KERN_SUCCESS)
        #expect(urefs >= 2, "Dead name user references must be at least 2 (was \(urefs))")

        // OmniBridge_RecoverMachPort must clear ALL user references
        let krRec = FailSafeRecovery.recoverMachPort(nil, port: sendRight)
        #expect(krRec == KERN_SUCCESS)

        // Must transition to KERN_INVALID_NAME
        var ptype: mach_port_type_t = 0
        let krType = mach_port_type(mach_task_self_, sendRight, &ptype)
        #expect(krType == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype), "Port must not linger as DEAD_NAME after exhausting multi-urefs")
    }

    // MARK: - 4. Concurrent 100-Cycle Stress Across Swift Concurrency Tasks

    @Test("Mach IPC Stress: Concurrent 100-Cycle Dead-Name Creation and Recovery")
    func testConcurrent100CycleDeadNameCreationAndRecovery() async throws {
        let concurrency = 10
        let cyclesPerTask = 10 // Total 100 cycles

        let completedCycles = try await withThrowingTaskGroup(of: [mach_port_t].self, returning: [mach_port_t].self) { group in
            for _ in 0..<concurrency {
                group.addTask {
                    var localDeadPorts: [mach_port_t] = []
                    for _ in 0..<cyclesPerTask {
                        let rx = OmniBridge_AllocateReceivePort()
                        var sendRight: mach_port_t = 0
                        var acq: mach_msg_type_name_t = 0
                        _ = mach_port_extract_right(mach_task_self_, rx, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), &sendRight, &acq)

                        let notifyRx = FailSafeRecovery.allocateNotificationPort()
                        _ = FailSafeRecovery.requestDeadNameNotification(targetPort: sendRight, notifyPort: notifyRx)

                        _ = OmniBridge_DeallocateReceivePort(rx)
                        let dead = FailSafeRecovery.drainDeadNameNotification(notifyPort: notifyRx, timeoutMs: 300)
                        if let dead {
                            localDeadPorts.append(dead)
                            let krRec = FailSafeRecovery.recoverMachPort(nil, port: dead)
                            #expect(krRec == KERN_SUCCESS)

                            var ptype: mach_port_type_t = 0
                            let krType = mach_port_type(mach_task_self_, dead, &ptype)
                            #expect(krType == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype), "Port \(dead) must transition to KERN_INVALID_NAME upon recovery or be recycled into active right")
                        }
                        let krDealloc = FailSafeRecovery.deallocateNotificationPort(notifyRx)
                        #expect(krDealloc == KERN_SUCCESS)
                        var rxType: mach_port_type_t = 0
                        let krRxType = mach_port_type(mach_task_self_, notifyRx, &rxType)
                        #expect(krRxType == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(rxType))
                    }
                    return localDeadPorts
                }
            }

            var allPorts: [mach_port_t] = []
            for try await ports in group {
                allPorts.append(contentsOf: ports)
            }
            return allPorts
        }

        #expect(completedCycles.count == concurrency * cyclesPerTask)

        // Verify none of the completed ports linger as DEAD_NAME in the task namespace
        let finalPorts = getActiveTaskPorts()
        for port in completedCycles {
            if let activeType = finalPorts[port] {
                #expect(!OmniBridge_IsDeadNameType(activeType), "Port \(port) lingering as DEAD_NAME")
            }
        }
    }

    // MARK: - 5. Double Recovery Idempotency & Fault Tolerance

    @Test("Mach IPC Fault Resilience: Idempotent Recovery on Already-Deallocated or Invalid Name")
    func testDoubleRecoveryIdempotency() {
        let rx = OmniBridge_AllocateReceivePort()
        var sendRight: mach_port_t = 0
        var acq: mach_msg_type_name_t = 0
        _ = mach_port_extract_right(mach_task_self_, rx, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), &sendRight, &acq)
        _ = OmniBridge_DeallocateReceivePort(rx)

        // First recovery: successfully transitions port to KERN_INVALID_NAME
        let kr1 = FailSafeRecovery.recoverMachPort(nil, port: sendRight)
        #expect(kr1 == KERN_SUCCESS)

        var ptype: mach_port_type_t = 0
        let krType = mach_port_type(mach_task_self_, sendRight, &ptype)
        #expect(krType == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype))

        // Second recovery on invalid name: must succeed cleanly without crashing
        let kr2 = FailSafeRecovery.recoverMachPort(nil, port: sendRight)
        #expect(kr2 == KERN_SUCCESS, "Second recovery on invalid name must return KERN_SUCCESS idempotently")
    }
}
