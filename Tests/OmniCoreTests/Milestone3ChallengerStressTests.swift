import XCTest
import CoreGraphics
import Foundation
@testable import OmniCore

final class Milestone3ChallengerStressTests: XCTestCase {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/ob_challenger_m3_\(uniqueID)"
        return "\(dir)/omniblack_\(uniqueID).sock"
    }

    private func makeConfiguredWindowManager() -> LiveWindowManager {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 401, owningPID: 4000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Safari")
        let w2 = WindowInfo(id: 402, owningPID: 4001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "Terminal")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowFocused(windowID: 401)
        return wm
    }

    // MARK: - 1. get_state JSON Schema Validation (Raw Dictionary Verification)

    func testGetStateJSONSchemaValidationRawAndTyped() throws {
        let socketPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: socketPath, windowManager: wm)

        server.animationsEnabledProvider = { true }
        server.motionPolicySettingsProvider = {
            MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        }
        server.compositorStateProvider = {
            CompositorStatePayload(
                isRunning: true,
                isIdle: false,
                idleDurationMs: 0.0,
                activeSpringsCount: 2
            )
        }
        server.borderLiveStateProvider = {
            BorderLiveStatePayload(
                active: true,
                targetWID: 401,
                order: "below",
                rimColor: "#33D17A",
                width: 3.0,
                enabled: true,
                color: "#33D17A",
                radius: 12.0,
                followSystemAXBorders: false
            )
        }

        try server.start()
        defer { server.stop() }

        // Query get_state via socket client
        let responseStr = try IPCSocketClient.send(command: "get_state", socketPath: socketPath)
        guard let data = responseStr.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            XCTFail("get_state did not return valid JSON dictionary: \(responseStr)")
            return
        }

        // --- Schema Validation: Top-level keys ---
        XCTAssertEqual(json["status"] as? String, "ok", "Expected status ok")
        XCTAssertEqual(json["jsonrpc"] as? String, "2.0", "Expected JSON-RPC 2.0 version")
        XCTAssertEqual(json["focusedWindowID"] as? UInt32 ?? (json["focusedWindowID"] as? NSNumber)?.uint32Value, 401)
        XCTAssertEqual(json["managedCount"] as? Int, 2)

        // 1. animations_enabled (Presence & Type: Bool)
        guard let animsEnabled = json["animations_enabled"] as? Bool else {
            XCTFail("Missing or invalid type for animations_enabled; expected Bool, got: \(String(describing: json["animations_enabled"]))")
            return
        }
        XCTAssertTrue(animsEnabled)

        // 2. motion_policy_state (Presence & Type: [String: Any])
        guard let motionPolicy = json["motion_policy_state"] as? [String: Any] else {
            XCTFail("Missing or invalid type for motion_policy_state; expected [String: Any], got: \(String(describing: json["motion_policy_state"]))")
            return
        }
        guard let reduceMotion = motionPolicy["reduce_motion"] as? Bool,
              let isUniversalOwner = motionPolicy["is_universal_owner"] as? Bool,
              let noAnimationsFlag = motionPolicy["no_animations_flag"] as? Bool,
              let effectiveEnabled = motionPolicy["effective_enabled"] as? Bool else {
            XCTFail("motion_policy_state fields missing or wrong types: \(motionPolicy)")
            return
        }
        XCTAssertFalse(reduceMotion)
        XCTAssertTrue(isUniversalOwner)
        XCTAssertFalse(noAnimationsFlag)
        XCTAssertTrue(effectiveEnabled)

        // 3. compositor (Presence & Type: [String: Any])
        guard let comp = json["compositor"] as? [String: Any] else {
            XCTFail("Missing or invalid type for compositor; expected [String: Any], got: \(String(describing: json["compositor"]))")
            return
        }
        guard let isRunning = comp["is_running"] as? Bool,
              let isIdle = comp["is_idle"] as? Bool,
              let idleDurationMs = (comp["idle_duration_ms"] as? NSNumber)?.doubleValue,
              let activeSpringsCount = (comp["active_springs_count"] as? NSNumber)?.intValue else {
            XCTFail("compositor fields missing or wrong types: \(comp)")
            return
        }
        XCTAssertTrue(isRunning)
        XCTAssertFalse(isIdle)
        XCTAssertEqual(idleDurationMs, 0.0)
        XCTAssertEqual(activeSpringsCount, 2)

        // 4. border (Presence & Type: [String: Any])
        guard let border = json["border"] as? [String: Any] else {
            XCTFail("Missing or invalid type for border; expected [String: Any], got: \(String(describing: json["border"]))")
            return
        }
        guard let borderActive = border["active"] as? Bool,
              let targetWID = (border["target_wid"] as? NSNumber)?.uint32Value,
              let borderOrder = border["order"] as? String,
              let rimColor = border["rim_color"] as? String,
              let borderWidth = (border["width"] as? NSNumber)?.doubleValue else {
            XCTFail("border fields missing or wrong types: \(border)")
            return
        }
        XCTAssertTrue(borderActive)
        XCTAssertEqual(targetWID, 401)
        XCTAssertEqual(borderOrder, "below")
        XCTAssertEqual(rimColor, "#33D17A")
        XCTAssertEqual(borderWidth, 3.0)

        // Backward-compatibility keys in border payload
        XCTAssertEqual(border["enabled"] as? Bool, true)
        XCTAssertEqual(border["color"] as? String, "#33D17A")
        XCTAssertEqual((border["radius"] as? NSNumber)?.doubleValue, 12.0)
        XCTAssertEqual(border["follow_system_ax_borders"] as? Bool, false)

        // Also test JSON-RPC method request
        let rpcReq = "{\"jsonrpc\":\"2.0\",\"id\":555,\"method\":\"get_state\"}"
        let rpcResp = try IPCSocketClient.send(command: rpcReq, socketPath: socketPath)
        guard let rpcData = rpcResp.data(using: .utf8),
              let rpcJson = try JSONSerialization.jsonObject(with: rpcData) as? [String: Any] else {
            XCTFail("JSON-RPC get_state did not return valid JSON")
            return
        }
        XCTAssertEqual(rpcJson["id"] as? Int, 555)
        XCTAssertNotNil(rpcJson["result"] as? [String: Any])
        guard let resultDict = rpcJson["result"] as? [String: Any] else {
            XCTFail("Missing result in JSON-RPC envelope")
            return
        }
        XCTAssertTrue(resultDict.keys.contains("animations_enabled"))
        XCTAssertTrue(resultDict.keys.contains("motion_policy_state"))
        XCTAssertTrue(resultDict.keys.contains("compositor"))
        XCTAssertTrue(resultDict.keys.contains("border"))
    }

    // MARK: - 2. set_animations Valid Mutations & Invalid Parameter Validation

    func testSetAnimationsValidFlagMutations() throws {
        let socketPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: socketPath)

        final class AnimStateCapture: @unchecked Sendable {
            private let lock = NSLock()
            var enabled: Bool?
            var windowMove: String?
            var overview: String?
            var windowOpen: String?
            var windowClose: String?
            var workspaces: String?

            func update(e: Bool?, wm: String?, ov: String?, wo: String?, wc: String?, ws: String?) {
                lock.lock()
                defer { lock.unlock() }
                if let e = e { enabled = e }
                if let wm = wm { windowMove = wm }
                if let ov = ov { overview = ov }
                if let wo = wo { windowOpen = wo }
                if let wc = wc { windowClose = wc }
                if let ws = ws { workspaces = ws }
            }

            func snapshot() -> (Bool?, String?, String?, String?, String?, String?) {
                lock.lock()
                defer { lock.unlock() }
                return (enabled, windowMove, overview, windowOpen, windowClose, workspaces)
            }
        }

        let capture = AnimStateCapture()
        server.onAnimationsUpdate = { e, wm, ov, wo, wc, ws in
            capture.update(e: e, wm: wm, ov: ov, wo: wo, wc: wc, ws: ws)
        }
        server.animationsEnabledProvider = { capture.snapshot().0 ?? true }

        try server.start()
        defer { server.stop() }

        // Test mutation A: --enable flag
        let rA = try IPCSocketClient.send(command: "set_animations --enable", socketPath: socketPath)
        XCTAssertTrue(rA.contains("\"status\":\"ok\""))
        XCTAssertEqual(capture.snapshot().0, true)

        // Test mutation B: --disable flag
        let rB = try IPCSocketClient.send(command: "set_animations --disable", socketPath: socketPath)
        XCTAssertTrue(rB.contains("\"status\":\"ok\""))
        XCTAssertEqual(capture.snapshot().0, false)

        // Test mutation C: --window-move and --overview flags
        let rC = try IPCSocketClient.send(
            command: "set_animations --window-move hyprlandEasy --overview missionControl",
            socketPath: socketPath
        )
        XCTAssertTrue(rC.contains("\"status\":\"ok\""))
        let snapC = capture.snapshot()
        XCTAssertEqual(snapC.1, "hyprlandEasy")
        XCTAssertEqual(snapC.2, "missionControl")

        // Test mutation D: All parameters combined (including window-open, window-close, workspaces)
        let rD = try IPCSocketClient.send(
            command: "set_animations --enable --window-move snappy --overview easeInOut --window-open hyprlandBezier --window-close easeOut --workspaces criticallyDamped",
            socketPath: socketPath
        )
        XCTAssertTrue(rD.contains("\"status\":\"ok\""))
        let snapD = capture.snapshot()
        XCTAssertEqual(snapD.0, true)
        XCTAssertEqual(snapD.1, "snappy")
        XCTAssertEqual(snapD.2, "easeInOut")
        XCTAssertEqual(snapD.3, "hyprlandBezier")
        XCTAssertEqual(snapD.4, "easeOut")
        XCTAssertEqual(snapD.5, "criticallyDamped")

        // Test mutation E: JSON-RPC format with ID and method
        let jsonCmd = """
        {
          "jsonrpc": "2.0",
          "id": 789,
          "method": "set_animations",
          "params": {
            "enabled": false,
            "window_move": "hyprlandSnappy",
            "overview": "myBezier"
          }
        }
        """
        let rE = try IPCSocketClient.send(command: jsonCmd, socketPath: socketPath)
        guard let dataE = rE.data(using: .utf8),
              let jsonE = try JSONSerialization.jsonObject(with: dataE) as? [String: Any] else {
            XCTFail("Invalid JSON response from JSON-RPC set_animations: \(rE)")
            return
        }
        XCTAssertEqual(jsonE["id"] as? Int, 789)
        XCTAssertEqual(jsonE["status"] as? String, "ok")
        let snapE = capture.snapshot()
        XCTAssertEqual(snapE.0, false)
        XCTAssertEqual(snapE.1, "hyprlandSnappy")
        XCTAssertEqual(snapE.2, "myBezier")
    }

    func testSetAnimationsInvalidAndMissingParametersReturnsCode32602() throws {
        let socketPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: socketPath)

        try server.start()
        defer { server.stop() }

        // Test 1: Plain text "set_animations" with NO arguments
        let r1 = try IPCSocketClient.send(command: "set_animations", socketPath: socketPath)
        guard let data1 = r1.data(using: .utf8),
              let json1 = try JSONSerialization.jsonObject(with: data1) as? [String: Any] else {
            XCTFail("Non-JSON response: \(r1)")
            return
        }
        XCTAssertEqual(json1["status"] as? String, "error")
        XCTAssertEqual(json1["code"] as? Int, -32602)
        guard let err1 = json1["error"] as? [String: Any] else {
            XCTFail("Missing error object in JSON-RPC error response")
            return
        }
        XCTAssertEqual(err1["code"] as? Int, -32602)
        XCTAssertEqual(err1["message"] as? String, "Invalid params")

        // Test 2: Hyphenated alias "set-animations" with NO arguments
        let r2 = try IPCSocketClient.send(command: "set-animations", socketPath: socketPath)
        guard let data2 = r2.data(using: .utf8),
              let json2 = try JSONSerialization.jsonObject(with: data2) as? [String: Any] else {
            XCTFail("Non-JSON response: \(r2)")
            return
        }
        XCTAssertEqual(json2["code"] as? Int, -32602)

        // Test 3: JSON-RPC with empty params dictionary
        let jsonEmptyParams = """
        {
          "jsonrpc": "2.0",
          "id": 404,
          "method": "set_animations",
          "params": {}
        }
        """
        let r3 = try IPCSocketClient.send(command: jsonEmptyParams, socketPath: socketPath)
        guard let data3 = r3.data(using: .utf8),
              let json3 = try JSONSerialization.jsonObject(with: data3) as? [String: Any] else {
            XCTFail("Non-JSON response: \(r3)")
            return
        }
        XCTAssertEqual(json3["id"] as? Int, 404)
        XCTAssertEqual(json3["status"] as? String, "error")
        XCTAssertEqual(json3["code"] as? Int, -32602)
        let err3 = json3["error"] as? [String: Any]
        XCTAssertEqual(err3?["code"] as? Int, -32602)
        XCTAssertEqual(err3?["message"] as? String, "Invalid params")

        // Test 4: JSON-RPC without params field at all
        let jsonNoParams = """
        {
          "jsonrpc": "2.0",
          "id": 405,
          "method": "set_animations"
        }
        """
        let r4 = try IPCSocketClient.send(command: jsonNoParams, socketPath: socketPath)
        guard let data4 = r4.data(using: .utf8),
              let json4 = try JSONSerialization.jsonObject(with: data4) as? [String: Any] else {
            XCTFail("Non-JSON response: \(r4)")
            return
        }
        XCTAssertEqual(json4["id"] as? Int, 405)
        XCTAssertEqual(json4["code"] as? Int, -32602)
    }

    // MARK: - 3. Concurrent Stress Harness: Multiple Clients Querying get_state while set_animations Mutates

    func testConcurrentGetStateAndSetAnimationsStress() async throws {
        let socketPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: socketPath, windowManager: wm)

        final class ThreadSafeDaemon: @unchecked Sendable {
            private let lock = NSLock()
            private var _animationsEnabled = true
            private var _windowMove = "snappy"
            private var _overview = "missionControl"
            private var _mutationCount = 0

            var animationsEnabled: Bool {
                lock.lock()
                defer { lock.unlock() }
                return _animationsEnabled
            }

            var mutationCount: Int {
                lock.lock()
                defer { lock.unlock() }
                return _mutationCount
            }

            func mutate(enabled: Bool?, windowMove: String?, overview: String?) {
                lock.lock()
                defer { lock.unlock() }
                if let e = enabled { _animationsEnabled = e }
                if let wm = windowMove { _windowMove = wm }
                if let ov = overview { _overview = ov }
                _mutationCount += 1
            }

            func motionSettings() -> MotionPolicy.Settings {
                lock.lock()
                defer { lock.unlock() }
                return MotionPolicy.Settings(
                    configEnabled: _animationsEnabled,
                    noAnimationsFlag: !_animationsEnabled,
                    isUniversalOwner: true,
                    reduceMotion: false
                )
            }
        }

        let daemon = ThreadSafeDaemon()
        server.animationsEnabledProvider = { daemon.animationsEnabled }
        server.motionPolicySettingsProvider = { daemon.motionSettings() }
        server.compositorStateProvider = {
            CompositorStatePayload(
                isRunning: true,
                isIdle: true,
                idleDurationMs: 120.0,
                activeSpringsCount: 0
            )
        }
        server.borderLiveStateProvider = {
            BorderLiveStatePayload(
                active: true,
                targetWID: 401,
                order: "below",
                rimColor: "#33D17A",
                width: 2.5,
                enabled: true,
                color: "#33D17A",
                radius: 10.0,
                followSystemAXBorders: false
            )
        }
        server.onAnimationsUpdate = { e, wm, ov, _, _, _ in
            daemon.mutate(enabled: e, windowMove: wm, overview: ov)
        }

        try server.start()
        defer { server.stop() }

        let readerClientCount = 20
        let writerClientCount = 10
        let iterationsPerClient = 10

        // Launch concurrent tasks: readers querying get_state, writers invoking set_animations
        let totalRequests = (readerClientCount + writerClientCount) * iterationsPerClient

        let (successCount, failureDetails) = try await withThrowingTaskGroup(
            of: (Bool, String).self,
            returning: (Int, [String]).self
        ) { group in
            // Spawn reader tasks
            for readerID in 0..<readerClientCount {
                group.addTask {
                    var ok = true
                    var err = ""
                    for iter in 0..<iterationsPerClient {
                        do {
                            let resp = try IPCSocketClient.send(
                                command: "get_state",
                                socketPath: socketPath,
                                timeoutSeconds: 3.0
                            )
                            guard let data = resp.data(using: .utf8),
                                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                                ok = false
                                err = "Reader \(readerID) iter \(iter) non-JSON: \(resp)"
                                break
                            }
                            if json["status"] as? String != "ok" ||
                               json["animations_enabled"] == nil ||
                               json["motion_policy_state"] == nil ||
                               json["compositor"] == nil ||
                               json["border"] == nil {
                                ok = false
                                err = "Reader \(readerID) iter \(iter) missing schema fields: \(json)"
                                break
                            }
                        } catch {
                            ok = false
                            err = "Reader \(readerID) iter \(iter) error: \(error)"
                            break
                        }
                    }
                    return (ok, err)
                }
            }

            // Spawn writer tasks
            for writerID in 0..<writerClientCount {
                group.addTask {
                    var ok = true
                    var err = ""
                    for iter in 0..<iterationsPerClient {
                        do {
                            let shouldEnable = ((writerID + iter) % 2 == 0)
                            let preset = shouldEnable ? "hyprlandSnappy" : "hyprlandEasy"
                            let cmd: String
                            if iter % 2 == 0 {
                                cmd = "set_animations --enabled \(shouldEnable) --window-move \(preset)"
                            } else {
                                cmd = """
                                {
                                  "jsonrpc": "2.0",
                                  "id": \(writerID * 100 + iter),
                                  "method": "set_animations",
                                  "params": {
                                    "enabled": \(shouldEnable),
                                    "window_move": "\(preset)"
                                  }
                                }
                                """
                            }
                            let resp = try IPCSocketClient.send(
                                command: cmd,
                                socketPath: socketPath,
                                timeoutSeconds: 3.0
                            )
                            guard let data = resp.data(using: .utf8),
                                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                                ok = false
                                err = "Writer \(writerID) iter \(iter) non-JSON: \(resp)"
                                break
                            }
                            if json["status"] as? String != "ok" {
                                ok = false
                                err = "Writer \(writerID) iter \(iter) unexpected status: \(json)"
                                break
                            }
                        } catch {
                            ok = false
                            err = "Writer \(writerID) iter \(iter) error: \(error)"
                            break
                        }
                    }
                    return (ok, err)
                }
            }

            var successes = 0
            var failures: [String] = []
            for try await (ok, err) in group {
                if ok {
                    successes += iterationsPerClient
                } else {
                    failures.append(err)
                }
            }
            return (successes, failures)
        }

        XCTAssertTrue(
            failureDetails.isEmpty,
            "Concurrent stress had failures: \(failureDetails.joined(separator: "; "))"
        )
        XCTAssertEqual(
            successCount,
            totalRequests,
            "Expected \(totalRequests) successful requests, got \(successCount)"
        )
        XCTAssertGreaterThan(
            daemon.mutationCount,
            0,
            "Expected active daemon mutations under concurrency"
        )

        // Ensure server is still healthy and responsive after concurrent load
        let finalPing = try IPCSocketClient.send(command: "ping", socketPath: socketPath)
        XCTAssertTrue(finalPing.contains("\"pong\""))

        let finalState = try IPCSocketClient.send(command: "get_state", socketPath: socketPath)
        XCTAssertTrue(finalState.contains("\"animations_enabled\":"))
    }
}
