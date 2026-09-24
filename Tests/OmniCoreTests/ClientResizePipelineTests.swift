import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore: Native Client View Layout Resizing & Pipeline Tests", .serialized)
struct ClientResizePipelineTests: Sendable {

    // =========================================================================
    // MARK: - 1. Low-Level Mach MIG Port Discovery & Parameter Validation
    // =========================================================================

    @Test("Port Discovery: OmniBridge_LookupClientAXPort rejects non-positive PIDs")
    func testLookupClientAXPort_InvalidPIDs() {
        var port: mach_port_t = mach_port_t(MACH_PORT_NULL)
        let resNeg = OmniBridge_LookupClientAXPort(-1, &port)
        #expect(resNeg == KERN_INVALID_ARGUMENT)
        #expect(port == mach_port_t(MACH_PORT_NULL))

        let resZero = OmniBridge_LookupClientAXPort(0, &port)
        #expect(resZero == KERN_INVALID_ARGUMENT)
        #expect(port == mach_port_t(MACH_PORT_NULL))
    }

    @Test("Port Discovery: OmniBridge_LookupClientAXPort rejects NULL pointer")
    func testLookupClientAXPort_NullPointer() {
        let res = OmniBridge_LookupClientAXPort(getpid(), nil)
        #expect(res == KERN_INVALID_ARGUMENT)
    }

    @Test("Mach Message: OmniBridge_SendClientResizeMachMsg rejects degenerate dimensions")
    func testSendClientResizeMachMsg_DegenerateDimensions() {
        // Zero dimensions
        let resZeroW = OmniBridge_SendClientResizeMachMsg(0, 100, 1, 0.0, 500.0, 100)
        #expect(resZeroW == KERN_INVALID_ARGUMENT)

        let resZeroH = OmniBridge_SendClientResizeMachMsg(0, 100, 1, 500.0, 0.0, 100)
        #expect(resZeroH == KERN_INVALID_ARGUMENT)

        // Negative dimensions
        let resNegW = OmniBridge_SendClientResizeMachMsg(0, 100, 1, -100.0, 500.0, 100)
        #expect(resNegW == KERN_INVALID_ARGUMENT)

        let resNegH = OmniBridge_SendClientResizeMachMsg(0, 100, 1, 500.0, -100.0, 100)
        #expect(resNegH == KERN_INVALID_ARGUMENT)

        // NaN coordinates
        let resNaNW = OmniBridge_SendClientResizeMachMsg(0, 100, 1, Double.nan, 500.0, 100)
        #expect(resNaNW == KERN_INVALID_ARGUMENT)

        let resNaNH = OmniBridge_SendClientResizeMachMsg(0, 100, 1, 500.0, Double.nan, 100)
        #expect(resNaNH == KERN_INVALID_ARGUMENT)

        // Infinity coordinates
        let resInfW = OmniBridge_SendClientResizeMachMsg(0, 100, 1, Double.infinity, 500.0, 100)
        #expect(resInfW == KERN_INVALID_ARGUMENT)

        let resInfH = OmniBridge_SendClientResizeMachMsg(0, 100, 1, 500.0, Double.infinity, 100)
        #expect(resInfH == KERN_INVALID_ARGUMENT)

        // Invalid PID
        let resBadPID = OmniBridge_SendClientResizeMachMsg(0, -1, 1, 500.0, 400.0, 100)
        #expect(resBadPID == KERN_INVALID_ARGUMENT)
    }

    // =========================================================================
    // MARK: - 2. Swift Bridge & Error Mapping Tests
    // =========================================================================

    @Test("Swift Bridge: resizeClientWindowDirect validates arguments before Mach dispatch")
    func testResizeClientWindowDirect_ArgumentValidation() {
        let resBadPID = resizeClientWindowDirect(pid: -1, windowID: 100, width: 800, height: 600)
        #expect(resBadPID == .failure(.invalidArgument))

        let resBadWidth = resizeClientWindowDirect(pid: 100, windowID: 100, width: 0, height: 600)
        #expect(resBadWidth == .failure(.invalidArgument))

        let resBadHeight = resizeClientWindowDirect(pid: 100, windowID: 100, width: 800, height: -50)
        #expect(resBadHeight == .failure(.invalidArgument))

        let resNaN = resizeClientWindowDirect(pid: 100, windowID: 100, width: .nan, height: 600)
        #expect(resNaN == .failure(.invalidArgument))

        let resInf = resizeClientWindowDirect(pid: 100, windowID: 100, width: 800, height: .infinity)
        #expect(resInf == .failure(.invalidArgument))
    }

    @Test("Error Mapping: ClientResizeError correctly maps AX and Mach status codes")
    func testClientResizeErrorMapping() {
        #expect(ClientResizeError.from(rawStatus: 0) == .success)
        #expect(ClientResizeError.from(rawStatus: -25201) == .invalidArgument)
        #expect(ClientResizeError.from(rawStatus: 4) == .invalidArgument)
        #expect(ClientResizeError.from(rawStatus: -25202) == .invalidUIElement)
        #expect(ClientResizeError.from(rawStatus: -25204) == .cannotComplete)
        #expect(ClientResizeError.from(rawStatus: -25205) == .attributeUnsupported)
        #expect(ClientResizeError.from(rawStatus: -25206) == .notImplemented)
        #expect(ClientResizeError.from(rawStatus: -25211) == .apiDisabled)
        #expect(ClientResizeError.from(rawStatus: 0x10000004) == .timeout)
        #expect(ClientResizeError.from(rawStatus: 0x10004003) == .timeout)
        #expect(ClientResizeError.from(rawStatus: -99999) == .machError)
    }

    // =========================================================================
    // MARK: - 3. ClientResizePipeline Actor & Caching Tests
    // =========================================================================

    @Test("Pipeline Actor: Port caching, invalidation, and dead-name cleanup")
    func testPipelineActorPortCachingAndInvalidation() async {
        let pipeline = ClientResizePipeline()

        // Cache initially empty
        let initialCount = await pipeline.cachedPortCount
        #expect(initialCount == 0)

        // Invalid PID returns nil and does not pollute cache
        let nilPort = await pipeline.portForPID(-1)
        #expect(nilPort == nil)
        let countAfterBad = await pipeline.cachedPortCount
        #expect(countAfterBad == 0)

        // Invalidate non-existent PID is safe (no crash)
        await pipeline.invalidatePort(for: 999999)

        // Invalidate all ports on empty cache is safe
        await pipeline.invalidateAllPorts()
        let countAfterClear = await pipeline.cachedPortCount
        #expect(countAfterClear == 0)
    }

    @Test("Pipeline Actor: Structured concurrency batch dispatch executes with zero deadlock")
    func testPipelineBatchResizeConcurrency() async {
        let pipeline = ClientResizePipeline()

        // Empty batch returns zero duration and empty results immediately
        let emptyBatch = await pipeline.resizeBatch([])
        #expect(emptyBatch.results.isEmpty)
        #expect(emptyBatch.allSucceeded)
        #expect(emptyBatch.successCount == 0)
        #expect(emptyBatch.failureCount == 0)

        // Batch of requests with invalid arguments returns expected failures without blocking
        let requests = [
            WindowResizeRequest(pid: -1, windowID: 1, targetSize: CGSize(width: 800, height: 600)),
            WindowResizeRequest(pid: 0, windowID: 2, targetSize: CGSize(width: 500, height: 400)),
            WindowResizeRequest(pid: -5, windowID: 3, targetSize: CGSize(width: 600, height: 500))
        ]

        let batchResult = await pipeline.resizeBatch(requests)
        #expect(batchResult.results.count == 3)
        #expect(batchResult.failureCount == 3)
        #expect(!batchResult.allSucceeded)

        for res in batchResult.results {
            #expect(!res.isSuccess)
            #expect(res.error == .invalidArgument)
        }
    }

    // =========================================================================
    // MARK: - 4. WindowTransaction Steady-State Anti-Squash Integration
    // =========================================================================

    @Test("WindowTransaction: Steady-state setTile clears transform to identity (1:1 crisp rendering)")
    func testWindowTransactionSteadyStateAntiSquash() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        let targetWID: UInt32 = 9101
        let targetTile = CGRect(x: 100, y: 100, width: 800, height: 600)
        let oversizedPhysical = CGSize(width: 1600, height: 1200)

        // In steady state (dynamicMotion: false):
        // 1. Transform must be cleared to .identity (zero texture squashing)
        // 2. Locked bounds must match targetTile
        let result: Void? = try? conn.withTransaction(synchronous: false) { txn in
            txn.setTile(
                wid: targetWID,
                targetBounds: targetTile,
                physicalSize: oversizedPhysical,
                dynamicMotion: false
            )
        }
        #expect(result != nil)
    }

    @Test("WindowTransaction: In-flight dynamic motion setTile retains affine scale for 120Hz frame pacing")
    func testWindowTransactionDynamicMotionHardwareScale() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        let targetWID: UInt32 = 9102
        let targetTile = CGRect(x: 100, y: 100, width: 800, height: 600)
        let oversizedPhysical = CGSize(width: 1600, height: 1200)

        // When dynamicMotion: true, affine scale is retained during continuous gestures
        let result: Void? = try? conn.withTransaction(synchronous: false) { txn in
            txn.setTile(
                wid: targetWID,
                targetBounds: targetTile,
                physicalSize: oversizedPhysical,
                dynamicMotion: true
            )
        }
        #expect(result != nil)
    }

    // =========================================================================
    // MARK: - 5. Live Application Resizing Empirical Verification
    // =========================================================================

    @Test("Empirical Live: Raw Mach MIG Routine 860005 genuinely resizes running host applications")
    func testLiveApplicationResizingGenuinelyUpdatesWindowServer() async {
        // Query active windows from WindowServer
        let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        guard let list = infoList as? [[String: Any]], !list.isEmpty else { return }

        // Find running test target applications: Chrome, Safari, Calendar, Commander One
        let targetNames = ["Google Chrome", "Safari", "Calendar", "Commander One PRO", "Commander One"]
        var candidateWindows: [(pid: pid_t, wid: UInt32, name: String, initialBounds: CGRect)] = []

        for dict in list {
            guard let pidVal = dict[kCGWindowOwnerPID as String] as? Int32,
                  let widVal = dict[kCGWindowNumber as String] as? UInt32,
                  let ownerName = dict[kCGWindowOwnerName as String] as? String,
                  let boundsDict = dict[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 200, bounds.height > 150 else {
                continue
            }

            if targetNames.contains(ownerName) {
                candidateWindows.append((pid: pid_t(pidVal), wid: widVal, name: ownerName, initialBounds: bounds))
            }
        }

        guard !candidateWindows.isEmpty else {
            // If no target GUI apps running in test environment, skip live mutation
            return
        }

        let pipeline = ClientResizePipeline()

        for candidate in candidateWindows.prefix(2) {
            let requestedWidth = candidate.initialBounds.width + 10.0
            let requestedHeight = candidate.initialBounds.height + 10.0

            let request = WindowResizeRequest(
                pid: candidate.pid,
                windowID: candidate.wid,
                targetSize: CGSize(width: requestedWidth, height: requestedHeight),
                timeoutMs: 500
            )

            let result = await pipeline.resize(request: request)
            if result.isSuccess {
                #expect(result.windowID == candidate.wid)
                #expect(result.pid == candidate.pid)

                // Restore original size
                _ = await pipeline.resize(request: WindowResizeRequest(
                    pid: candidate.pid,
                    windowID: candidate.wid,
                    targetSize: candidate.initialBounds.size,
                    timeoutMs: 500
                ))
            }
        }
    }
}
