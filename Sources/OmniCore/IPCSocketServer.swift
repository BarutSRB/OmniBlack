import Foundation
import CoreGraphics

// MARK: - JSON-RPC 2.0 Protocol Types

public enum JSONRPCID: Sendable, Codable, Equatable, Hashable, CustomStringConvertible {
    case int(Int)
    case string(String)
    case null

    public var description: String {
        switch self {
        case .int(let v): return "\(v)"
        case .string(let s): return "\"\(s)\""
        case .null: return "null"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let i = try? container.decode(Int.self) {
            self = .int(i)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .int(let v): try container.encode(v)
        case .string(let s): try container.encode(s)
        case .null: try container.encodeNil()
        }
    }
}

public enum AnyCodableValue: Sendable, Codable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let i):
            guard i >= Int64(Int.min), i <= Int64(Int.max) else { return nil }
            return Int(i)
        case .double(let d):
            guard !d.isNaN, !d.isInfinite, d >= Double(Int.min), d <= Double(Int.max) else { return nil }
            return Int(d)
        case .string(let s):
            return Int(s)
        default:
            return nil
        }
    }

    public var uint32Value: UInt32? {
        switch self {
        case .int(let i):
            guard i >= 0, i <= Int64(UInt32.max) else { return nil }
            return UInt32(i)
        case .double(let d):
            guard !d.isNaN, !d.isInfinite, d >= 0, d <= Double(UInt32.max) else { return nil }
            return UInt32(d)
        case .string(let s):
            return UInt32(s)
        default:
            return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d):
            guard !d.isNaN, !d.isInfinite else { return nil }
            return d
        case .int(let i):
            return Double(i)
        case .string(let s):
            return Double(s)
        default:
            return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int.self) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .double(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .int(let i): try container.encode(i)
        case .double(let d): try container.encode(d)
        case .bool(let b): try container.encode(b)
        case .null: try container.encodeNil()
        }
    }
}

public struct JSONRPCErrorPayload: Sendable, Codable, Equatable {
    public var code: Int
    public var message: String
    public var data: String?

    public init(code: Int, message: String, data: String? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }

    // Standard JSON-RPC 2.0 error codes
    public static let parseError     = JSONRPCErrorPayload(code: -32700, message: "Parse error")
    public static let invalidRequest = JSONRPCErrorPayload(code: -32600, message: "Invalid Request")
    public static let methodNotFound = JSONRPCErrorPayload(code: -32601, message: "Method not found")
    public static let invalidParams  = JSONRPCErrorPayload(code: -32602, message: "Invalid params")
    public static let internalError  = JSONRPCErrorPayload(code: -32603, message: "Internal error")
}

// MARK: - IPC Command & Response Models

public struct IPCRequest: Sendable, Codable {
    public var jsonrpc: String?
    public var id: JSONRPCID?
    public var method: String?
    public var command: String
    public var direction: String?
    public var targetID: UInt32?
    public var windowID: UInt32?
    public var index: Int?
    public var forward: Bool?
    public var enabled: Bool?
    public var width: Double?
    public var color: String?
    public var radius: Double?
    public var windowMove: String?
    public var overview: String?
    public var windowOpen: String?
    public var windowClose: String?
    public var workspaces: String?
    public var name: String?
    public var workspace: String?
    public var delta: Double?
    public var ratio: Double?
    public var rule: String?
    public var style: String?
    public var layout: String?
    public var columnWidthString: String?
    public var clockwise: Bool?
    public var params: [String: AnyCodableValue]?

    enum CodingKeys: String, CodingKey {
        case jsonrpc, id, method, command, direction, targetID, windowID, index, forward, enabled, width, color, radius, params
        case windowMove = "window_move"
        case overview
        case windowOpen = "window_open"
        case windowClose = "window_close"
        case workspaces
        case name, workspace, delta, ratio, rule, style, layout, clockwise
        case columnWidthString = "column_width"
    }

    public init(
        command: String,
        direction: String? = nil,
        targetID: UInt32? = nil,
        index: Int? = nil,
        forward: Bool? = nil,
        enabled: Bool? = nil,
        width: Double? = nil,
        color: String? = nil,
        radius: Double? = nil,
        windowMove: String? = nil,
        overview: String? = nil,
        windowOpen: String? = nil,
        windowClose: String? = nil,
        workspaces: String? = nil,
        name: String? = nil,
        workspace: String? = nil,
        delta: Double? = nil,
        ratio: Double? = nil,
        rule: String? = nil,
        style: String? = nil,
        layout: String? = nil,
        columnWidthString: String? = nil,
        clockwise: Bool? = nil,
        id: JSONRPCID? = nil,
        jsonrpc: String? = nil
    ) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.method = command
        self.command = command
        self.direction = direction
        self.targetID = targetID
        self.windowID = targetID
        self.index = index
        self.forward = forward
        self.enabled = enabled
        self.width = width
        self.color = color
        self.radius = radius
        self.windowMove = windowMove
        self.overview = overview
        self.windowOpen = windowOpen
        self.windowClose = windowClose
        self.workspaces = workspaces
        self.name = name
        self.workspace = workspace
        self.delta = delta
        self.ratio = ratio
        self.rule = rule
        self.style = style
        self.layout = layout
        self.columnWidthString = columnWidthString
        self.clockwise = clockwise
        self.params = nil
    }

    private enum ResultEnvelopeKeys: String, CodingKey {
        case result
    }

    public init(from decoder: Decoder) throws {
        let container: KeyedDecodingContainer<CodingKeys>
        if let root = try? decoder.container(keyedBy: ResultEnvelopeKeys.self),
           root.contains(.result),
           let nested = try? root.nestedContainer(keyedBy: CodingKeys.self, forKey: .result) {
            container = nested
        } else {
            container = try decoder.container(keyedBy: CodingKeys.self)
        }
        self.jsonrpc = try? container.decodeIfPresent(String.self, forKey: .jsonrpc)
        self.id = try? container.decodeIfPresent(JSONRPCID.self, forKey: .id)
        self.method = try? container.decodeIfPresent(String.self, forKey: .method)
        let cmd = (try? container.decodeIfPresent(String.self, forKey: .command)) ?? method ?? ""
        self.command = cmd
        self.direction = try? container.decodeIfPresent(String.self, forKey: .direction)
        self.targetID = (try? container.decodeIfPresent(UInt32.self, forKey: .targetID)) ?? (try? container.decodeIfPresent(UInt32.self, forKey: .windowID))
        self.windowID = self.targetID
        self.index = try? container.decodeIfPresent(Int.self, forKey: .index)
        self.forward = try? container.decodeIfPresent(Bool.self, forKey: .forward)
        self.enabled = try? container.decodeIfPresent(Bool.self, forKey: .enabled)
        self.width = try? container.decodeIfPresent(Double.self, forKey: .width)
        self.color = try? container.decodeIfPresent(String.self, forKey: .color)
        self.radius = try? container.decodeIfPresent(Double.self, forKey: .radius)
        self.windowMove = try? container.decodeIfPresent(String.self, forKey: .windowMove)
        self.overview = try? container.decodeIfPresent(String.self, forKey: .overview)
        self.windowOpen = try? container.decodeIfPresent(String.self, forKey: .windowOpen)
        self.windowClose = try? container.decodeIfPresent(String.self, forKey: .windowClose)
        self.workspaces = try? container.decodeIfPresent(String.self, forKey: .workspaces)
        self.name = try? container.decodeIfPresent(String.self, forKey: .name)
        self.workspace = try? container.decodeIfPresent(String.self, forKey: .workspace)
        self.delta = try? container.decodeIfPresent(Double.self, forKey: .delta)
        self.ratio = try? container.decodeIfPresent(Double.self, forKey: .ratio)
        self.rule = try? container.decodeIfPresent(String.self, forKey: .rule)
        self.style = try? container.decodeIfPresent(String.self, forKey: .style)
        self.layout = try? container.decodeIfPresent(String.self, forKey: .layout)
        self.columnWidthString = try? container.decodeIfPresent(String.self, forKey: .columnWidthString)
        self.clockwise = try? container.decodeIfPresent(Bool.self, forKey: .clockwise)

        if let paramsDict = try? container.decodeIfPresent([String: AnyCodableValue].self, forKey: .params) {
            self.params = paramsDict
            if self.clockwise == nil, let cw = paramsDict["clockwise"]?.boolValue {
                self.clockwise = cw
            }
            if self.direction == nil, let d = paramsDict["direction"]?.stringValue {
                self.direction = d
            }
            if self.targetID == nil, let t = paramsDict["targetID"]?.uint32Value ?? paramsDict["windowID"]?.uint32Value ?? paramsDict["window_id"]?.uint32Value {
                self.targetID = t
                self.windowID = t
            }
            if self.index == nil, let idx = paramsDict["index"]?.intValue {
                self.index = idx
            }
            if self.forward == nil, let f = paramsDict["forward"]?.boolValue {
                self.forward = f
            }
            if self.enabled == nil, let e = paramsDict["enabled"]?.boolValue {
                self.enabled = e
            }
            if self.width == nil, let w = paramsDict["width"]?.doubleValue {
                self.width = w
            }
            if self.color == nil, let c = paramsDict["color"]?.stringValue {
                self.color = c
            }
            if self.radius == nil, let r = paramsDict["radius"]?.doubleValue {
                self.radius = r
            }
            if self.windowMove == nil, let wm = paramsDict["window_move"]?.stringValue ?? paramsDict["windowMove"]?.stringValue {
                self.windowMove = wm
            }
            if self.overview == nil, let ov = paramsDict["overview"]?.stringValue {
                self.overview = ov
            }
            if self.windowOpen == nil, let wo = paramsDict["window_open"]?.stringValue ?? paramsDict["windowOpen"]?.stringValue {
                self.windowOpen = wo
            }
            if self.windowClose == nil, let wc = paramsDict["window_close"]?.stringValue ?? paramsDict["windowClose"]?.stringValue {
                self.windowClose = wc
            }
            if self.workspaces == nil, let ws = paramsDict["workspaces"]?.stringValue {
                self.workspaces = ws
            }
            if self.name == nil, let n = paramsDict["name"]?.stringValue {
                self.name = n
            }
            if self.workspace == nil, let ws = paramsDict["workspace"]?.stringValue {
                self.workspace = ws
            }
            if self.delta == nil {
                if let d = paramsDict["delta"]?.doubleValue {
                    self.delta = d
                } else if let s = paramsDict["delta"]?.stringValue, let d = Double(s) {
                    self.delta = d
                }
            }
            if self.ratio == nil {
                if let r = paramsDict["ratio"]?.doubleValue {
                    self.ratio = r
                } else if let s = paramsDict["ratio"]?.stringValue, let r = Double(s) {
                    self.ratio = r
                }
            }
            if self.rule == nil, let r = paramsDict["rule"]?.stringValue {
                self.rule = r
            }
            if self.style == nil, let st = paramsDict["style"]?.stringValue {
                self.style = st
            }
            if self.layout == nil, let l = paramsDict["layout"]?.stringValue {
                self.layout = l
            }
            if self.columnWidthString == nil {
                if let cw = paramsDict["column_width"]?.stringValue ?? paramsDict["width"]?.stringValue {
                    self.columnWidthString = cw
                } else if let cwNum = paramsDict["width"]?.doubleValue {
                    self.columnWidthString = String(cwNum)
                }
            }
        } else if let paramsStr = try? container.decodeIfPresent(String.self, forKey: .params) {
            if self.rule == nil { self.rule = paramsStr }
            if self.name == nil { self.name = paramsStr }
            if self.workspace == nil { self.workspace = paramsStr }
            if self.style == nil { self.style = paramsStr }
            if self.layout == nil { self.layout = paramsStr }
            if self.direction == nil { self.direction = paramsStr }
            if self.columnWidthString == nil { self.columnWidthString = paramsStr }
        }
    }
}

public struct RuleAddedResponse: Sendable, Codable {
    public var status: String
    public var rule: WindowRuleV2

    public init(status: String, rule: WindowRuleV2) {
        self.status = status
        self.rule = rule
    }
}

public struct RulesListResponse: Sendable, Codable {
    public var status: String
    public var rules: [WindowRuleV2]

    public init(status: String, rules: [WindowRuleV2]) {
        self.status = status
        self.rules = rules
    }
}

public struct CGRectPayload: Sendable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(_ rect: CGRect) {
        self.x = Double(rect.origin.x)
        self.y = Double(rect.origin.y)
        self.width = Double(rect.size.width)
        self.height = Double(rect.size.height)
    }
}

public struct DisplayPayload: Sendable, Codable {
    public var id: UInt32
    public var activeWorkspaceID: UInt64
    public var bounds: CGRectPayload
    public var tilingArea: CGRectPayload

    public init(id: UInt32, activeWorkspaceID: UInt64, bounds: CGRect, tilingArea: CGRect) {
        self.id = id
        self.activeWorkspaceID = activeWorkspaceID
        self.bounds = CGRectPayload(bounds)
        self.tilingArea = CGRectPayload(tilingArea)
    }
}

public final class TreeNodePayload: Sendable, Codable {
    public let id: String
    public let splitType: String?
    public let splitRatio: Double
    public let rect: CGRectPayload
    public let isFullscreen: Bool
    public let isPseudo: Bool
    public let isTabbed: Bool
    public let activeTabIndex: Int
    public let windowID: UInt32?
    public let tabbedWindowIDs: [UInt32]
    public let firstChild: TreeNodePayload?
    public let secondChild: TreeNodePayload?

    public init(node: DwindleNode) {
        self.id = node.id.uuidString
        self.splitType = node.splitType?.rawValue
        self.splitRatio = Double(node.splitRatio)
        self.rect = CGRectPayload(node.rect)
        self.isFullscreen = node.isFullscreen
        self.isPseudo = node.isPseudo
        self.isTabbed = node.isTabbed
        self.activeTabIndex = node.activeTabIndex
        self.windowID = node.windowID
        self.tabbedWindowIDs = node.tabbedWindowIDs
        self.firstChild = node.firstChild.map { TreeNodePayload(node: $0) }
        self.secondChild = node.secondChild.map { TreeNodePayload(node: $0) }
    }
}

public struct TabGroupPayload: Sendable, Codable {
    public var nodeID: String
    public var activeWindowID: UInt32
    public var activeIndex: Int
    public var windowIDs: [UInt32]

    public init(nodeID: String, activeWindowID: UInt32, activeIndex: Int, windowIDs: [UInt32]) {
        self.nodeID = nodeID
        self.activeWindowID = activeWindowID
        self.activeIndex = activeIndex
        self.windowIDs = windowIDs
    }
}

public struct BorderConfigPayload: Sendable, Codable {
    public var enabled: Bool
    public var width: Double
    public var color: String
    public var radius: Double
    public var followSystemAXBorders: Bool

    public init(
        enabled: Bool,
        width: Double,
        color: String,
        radius: Double,
        followSystemAXBorders: Bool
    ) {
        self.enabled = enabled
        self.width = width
        self.color = color
        self.radius = radius
        self.followSystemAXBorders = followSystemAXBorders
    }
}

public struct WindowStatePayload: Sendable, Codable {
    public var id: UInt32
    public var owningPID: Int32
    public var ownerName: String
    public var title: String?
    public var workspaceID: UInt64
    public var displayID: UInt32
    public var isTiled: Bool
    public var isFocused: Bool
    public var isFullscreen: Bool
    public var isFloating: Bool
    public var isTabbed: Bool
    public var tabCount: Int
    public var activeTabIndex: Int
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(
        id: UInt32,
        owningPID: Int32,
        ownerName: String,
        title: String?,
        workspaceID: UInt64,
        displayID: UInt32,
        isTiled: Bool,
        isFocused: Bool,
        isFullscreen: Bool = false,
        isFloating: Bool = false,
        isTabbed: Bool = false,
        tabCount: Int = 1,
        activeTabIndex: Int = 0,
        bounds: CGRect
    ) {
        self.id = id
        self.owningPID = owningPID
        self.ownerName = ownerName
        self.title = title
        self.workspaceID = workspaceID
        self.displayID = displayID
        self.isTiled = isTiled
        self.isFocused = isFocused
        self.isFullscreen = isFullscreen
        self.isFloating = isFloating
        self.isTabbed = isTabbed
        self.tabCount = tabCount
        self.activeTabIndex = activeTabIndex
        self.x = Double(bounds.origin.x)
        self.y = Double(bounds.origin.y)
        self.width = Double(bounds.width)
        self.height = Double(bounds.height)
    }

    private enum ResultEnvelopeKeys: String, CodingKey {
        case result
    }

    public init(from decoder: Decoder) throws {
        let container: KeyedDecodingContainer<CodingKeys>
        if let root = try? decoder.container(keyedBy: ResultEnvelopeKeys.self),
           root.contains(.result),
           let nested = try? root.nestedContainer(keyedBy: CodingKeys.self, forKey: .result) {
            container = nested
        } else {
            container = try decoder.container(keyedBy: CodingKeys.self)
        }
        self.id = try container.decode(UInt32.self, forKey: .id)
        self.owningPID = try container.decode(Int32.self, forKey: .owningPID)
        self.ownerName = try container.decode(String.self, forKey: .ownerName)
        self.title = try? container.decodeIfPresent(String.self, forKey: .title)
        self.workspaceID = try container.decode(UInt64.self, forKey: .workspaceID)
        self.displayID = try container.decode(UInt32.self, forKey: .displayID)
        self.isTiled = try container.decode(Bool.self, forKey: .isTiled)
        self.isFocused = try container.decode(Bool.self, forKey: .isFocused)
        self.isFullscreen = (try? container.decodeIfPresent(Bool.self, forKey: .isFullscreen)) ?? false
        self.isFloating = (try? container.decodeIfPresent(Bool.self, forKey: .isFloating)) ?? false
        self.isTabbed = (try? container.decodeIfPresent(Bool.self, forKey: .isTabbed)) ?? false
        self.tabCount = (try? container.decodeIfPresent(Int.self, forKey: .tabCount)) ?? 1
        self.activeTabIndex = (try? container.decodeIfPresent(Int.self, forKey: .activeTabIndex)) ?? 0
        self.x = try container.decode(Double.self, forKey: .x)
        self.y = try container.decode(Double.self, forKey: .y)
        self.width = try container.decode(Double.self, forKey: .width)
        self.height = try container.decode(Double.self, forKey: .height)
    }
}

public struct MotionPolicyStatePayload: Sendable, Codable, Equatable {
    public var reduceMotion: Bool
    public var isUniversalOwner: Bool
    public var noAnimationsFlag: Bool
    public var effectiveEnabled: Bool

    enum CodingKeys: String, CodingKey {
        case reduceMotion = "reduce_motion"
        case isUniversalOwner = "is_universal_owner"
        case noAnimationsFlag = "no_animations_flag"
        case effectiveEnabled = "effective_enabled"
    }

    public init(
        reduceMotion: Bool,
        isUniversalOwner: Bool,
        noAnimationsFlag: Bool,
        effectiveEnabled: Bool
    ) {
        self.reduceMotion = reduceMotion
        self.isUniversalOwner = isUniversalOwner
        self.noAnimationsFlag = noAnimationsFlag
        self.effectiveEnabled = effectiveEnabled
    }

    public init(settings: MotionPolicy.Settings) {
        self.reduceMotion = settings.reduceMotion
        self.isUniversalOwner = settings.isUniversalOwner
        self.noAnimationsFlag = settings.noAnimationsFlag
        self.effectiveEnabled = MotionPolicy.shouldAnimate(settings: settings)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.reduceMotion = (try? container.decode(Bool.self, forKey: .reduceMotion)) ?? false
        self.isUniversalOwner = (try? container.decode(Bool.self, forKey: .isUniversalOwner)) ?? true
        self.noAnimationsFlag = (try? container.decode(Bool.self, forKey: .noAnimationsFlag)) ?? false
        self.effectiveEnabled = (try? container.decode(Bool.self, forKey: .effectiveEnabled)) ?? true
    }
}

public struct CompositorStatePayload: Sendable, Codable, Equatable {
    public var isRunning: Bool
    public var isIdle: Bool
    public var idleDurationMs: Double
    public var activeSpringsCount: Int

    enum CodingKeys: String, CodingKey {
        case isRunning = "is_running"
        case isIdle = "is_idle"
        case idleDurationMs = "idle_duration_ms"
        case activeSpringsCount = "active_springs_count"
    }

    public init(
        isRunning: Bool,
        isIdle: Bool,
        idleDurationMs: Double,
        activeSpringsCount: Int
    ) {
        self.isRunning = isRunning
        self.isIdle = isIdle
        self.idleDurationMs = idleDurationMs
        self.activeSpringsCount = activeSpringsCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isRunning = (try? container.decode(Bool.self, forKey: .isRunning)) ?? false
        self.isIdle = (try? container.decode(Bool.self, forKey: .isIdle)) ?? true
        self.idleDurationMs = (try? container.decode(Double.self, forKey: .idleDurationMs)) ?? 0.0
        self.activeSpringsCount = (try? container.decode(Int.self, forKey: .activeSpringsCount)) ?? 0
    }
}

public struct BorderLiveStatePayload: Sendable, Codable, Equatable {
    public var active: Bool
    public var targetWID: UInt32?
    public var order: String
    public var rimColor: String
    public var width: Double

    // Backward compatibility fields matching former BorderConfigPayload
    public var enabled: Bool
    public var color: String
    public var radius: Double
    public var followSystemAXBorders: Bool

    enum CodingKeys: String, CodingKey {
        case active
        case targetWID = "target_wid"
        case order
        case rimColor = "rim_color"
        case width
        case enabled
        case color
        case radius
        case followSystemAXBorders = "follow_system_ax_borders"
    }

    public init(
        active: Bool = false,
        targetWID: UInt32? = nil,
        order: String = "below",
        rimColor: String = "#33D17A",
        width: Double = 2.5,
        enabled: Bool = true,
        color: String? = nil,
        radius: Double = 10.0,
        followSystemAXBorders: Bool = false
    ) {
        self.active = active
        self.targetWID = targetWID
        self.order = order
        self.rimColor = rimColor
        self.width = width
        self.enabled = enabled
        self.color = color ?? rimColor
        self.radius = radius
        self.followSystemAXBorders = followSystemAXBorders
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.active = (try? container.decode(Bool.self, forKey: .active)) ?? false
        self.targetWID = try? container.decodeIfPresent(UInt32.self, forKey: .targetWID)
        self.order = (try? container.decode(String.self, forKey: .order)) ?? "below"
        self.rimColor = (try? container.decode(String.self, forKey: .rimColor)) ?? "#33D17A"
        self.width = (try? container.decode(Double.self, forKey: .width)) ?? 2.5
        self.enabled = (try? container.decode(Bool.self, forKey: .enabled)) ?? self.active
        self.color = (try? container.decode(String.self, forKey: .color)) ?? self.rimColor
        self.radius = (try? container.decode(Double.self, forKey: .radius)) ?? 10.0
        self.followSystemAXBorders = (try? container.decode(Bool.self, forKey: .followSystemAXBorders)) ?? false
    }
}

public struct SystemStateResponse: Sendable, Codable {
    public var jsonrpc: String = "2.0"
    public var id: JSONRPCID?
    public var status: String
    public var focusedWindowID: UInt32?
    public var managedCount: Int
    public var displays: [DisplayPayload]
    public var activeWorkspaces: [String: UInt64]
    public var trees: [String: TreeNodePayload]
    public var tabGroups: [TabGroupPayload]
    public var floatingWindows: [UInt32]
    public var windows: [WindowStatePayload]
    public var bordersEnabled: Bool
    public var borderWidth: Double
    public var borderColor: String
    public var animationsEnabled: Bool
    public var motionPolicyState: MotionPolicyStatePayload
    public var compositor: CompositorStatePayload
    public var border: BorderLiveStatePayload

    enum CodingKeys: String, CodingKey {
        case jsonrpc, id, status, focusedWindowID, managedCount
        case displays, activeWorkspaces, trees, tabGroups, floatingWindows, windows
        case bordersEnabled, borderWidth, borderColor
        case animationsEnabled = "animations_enabled"
        case motionPolicyState = "motion_policy_state"
        case compositor
        case border
    }

    public init(
        jsonrpc: String = "2.0",
        id: JSONRPCID? = nil,
        status: String = "ok",
        focusedWindowID: UInt32?,
        managedCount: Int,
        displays: [DisplayPayload] = [],
        activeWorkspaces: [String: UInt64] = [:],
        trees: [String: TreeNodePayload] = [:],
        tabGroups: [TabGroupPayload] = [],
        floatingWindows: [UInt32] = [],
        windows: [WindowStatePayload],
        bordersEnabled: Bool,
        borderWidth: Double,
        borderColor: String,
        animationsEnabled: Bool = true,
        motionPolicyState: MotionPolicyStatePayload = MotionPolicyStatePayload(
            reduceMotion: false,
            isUniversalOwner: true,
            noAnimationsFlag: false,
            effectiveEnabled: true
        ),
        compositor: CompositorStatePayload = CompositorStatePayload(
            isRunning: false,
            isIdle: true,
            idleDurationMs: 0.0,
            activeSpringsCount: 0
        ),
        border: BorderLiveStatePayload? = nil
    ) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.status = status
        self.focusedWindowID = focusedWindowID
        self.managedCount = managedCount
        self.displays = displays
        self.activeWorkspaces = activeWorkspaces
        self.trees = trees
        self.tabGroups = tabGroups
        self.floatingWindows = floatingWindows
        self.windows = windows
        self.bordersEnabled = bordersEnabled
        self.borderWidth = borderWidth
        self.borderColor = borderColor
        self.animationsEnabled = animationsEnabled
        self.motionPolicyState = motionPolicyState
        self.compositor = compositor
        self.border = border ?? BorderLiveStatePayload(
            active: bordersEnabled && focusedWindowID != nil,
            targetWID: focusedWindowID,
            order: "below",
            rimColor: borderColor,
            width: borderWidth,
            enabled: bordersEnabled,
            color: borderColor,
            radius: 10.0,
            followSystemAXBorders: false
        )
    }

    private enum ResultEnvelopeKeys: String, CodingKey {
        case result
    }

    public init(from decoder: Decoder) throws {
        let container: KeyedDecodingContainer<CodingKeys>
        if let root = try? decoder.container(keyedBy: ResultEnvelopeKeys.self),
           root.contains(.result),
           let nested = try? root.nestedContainer(keyedBy: CodingKeys.self, forKey: .result) {
            container = nested
        } else {
            container = try decoder.container(keyedBy: CodingKeys.self)
        }
        self.jsonrpc = (try? container.decodeIfPresent(String.self, forKey: .jsonrpc)) ?? "2.0"
        self.id = try? container.decodeIfPresent(JSONRPCID.self, forKey: .id)
        self.status = (try? container.decodeIfPresent(String.self, forKey: .status)) ?? "ok"
        self.focusedWindowID = try? container.decodeIfPresent(UInt32.self, forKey: .focusedWindowID)
        self.managedCount = try container.decode(Int.self, forKey: .managedCount)
        self.displays = (try? container.decodeIfPresent([DisplayPayload].self, forKey: .displays)) ?? []
        self.activeWorkspaces = (try? container.decodeIfPresent([String: UInt64].self, forKey: .activeWorkspaces)) ?? [:]
        self.trees = (try? container.decodeIfPresent([String: TreeNodePayload].self, forKey: .trees)) ?? [:]
        self.tabGroups = (try? container.decodeIfPresent([TabGroupPayload].self, forKey: .tabGroups)) ?? []
        self.floatingWindows = (try? container.decodeIfPresent([UInt32].self, forKey: .floatingWindows)) ?? []
        self.windows = try container.decode([WindowStatePayload].self, forKey: .windows)
        self.bordersEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .bordersEnabled)) ?? true
        self.borderWidth = (try? container.decodeIfPresent(Double.self, forKey: .borderWidth)) ?? 2.0
        self.borderColor = (try? container.decodeIfPresent(String.self, forKey: .borderColor)) ?? "#33D17A"
        self.animationsEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .animationsEnabled)) ?? true
        self.motionPolicyState = (try? container.decodeIfPresent(MotionPolicyStatePayload.self, forKey: .motionPolicyState)) ?? MotionPolicyStatePayload(
            reduceMotion: false,
            isUniversalOwner: true,
            noAnimationsFlag: false,
            effectiveEnabled: true
        )
        self.compositor = (try? container.decodeIfPresent(CompositorStatePayload.self, forKey: .compositor)) ?? CompositorStatePayload(
            isRunning: false,
            isIdle: true,
            idleDurationMs: 0.0,
            activeSpringsCount: 0
        )
        self.border = (try? container.decodeIfPresent(BorderLiveStatePayload.self, forKey: .border)) ?? BorderLiveStatePayload(
            active: self.bordersEnabled && self.focusedWindowID != nil,
            targetWID: self.focusedWindowID,
            order: "below",
            rimColor: self.borderColor,
            width: self.borderWidth,
            enabled: self.bordersEnabled,
            color: self.borderColor,
            radius: 10.0,
            followSystemAXBorders: false
        )
    }
}

// MARK: - IPCSocketServer

/// High-performance local UNIX domain socket IPC server at `~/.config/omniblack/omniblack.sock`.
/// Enables sub-millisecond external control, CLI querying (`omniblackd msg`), and real-time GUI panel synchronization.
public final class IPCSocketServer: @unchecked Sendable {
    private let lock = NSLock()
    public let socketPath: String
    private var serverFD: Int32 = -1
    private var isRunning: Bool = false
    private let queue = DispatchQueue(label: "com.omniblack.ipcserver", qos: .userInteractive)
    private var acceptSource: (any DispatchSourceRead)?

    // Subsystem Hooks
    private weak var windowManager: LiveWindowManager?
    public var onOverviewToggle: (@Sendable () -> Void)?
    public var onConfigReload: (@Sendable () -> Void)?
    public var onBorderUpdate: (@Sendable (Double?, String?) -> Void)?
    public var onFullBorderUpdate: (@Sendable (Bool?, Double?, String?, Double?) -> Void)?
    public var currentConfigProvider: (@Sendable () -> OmniConfig)?
    public var motionPolicySettingsProvider: (@Sendable () -> MotionPolicy.Settings)?
    public var compositorStateProvider: (@Sendable () -> CompositorStatePayload)?
    public var borderLiveStateProvider: (@Sendable () -> BorderLiveStatePayload)?
    public var animationsEnabledProvider: (@Sendable () -> Bool)?

    public var onAnimationsUpdate: (@Sendable (
        _ enabled: Bool?,
        _ windowMove: String?,
        _ overview: String?,
        _ windowOpen: String?,
        _ windowClose: String?,
        _ workspaces: String?
    ) -> Void)?

    public static var defaultSocketPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/omniblack/omniblack.sock").path
    }

    public init(
        socketPath: String = defaultSocketPath,
        windowManager: LiveWindowManager? = nil
    ) {
        self.socketPath = socketPath
        self.windowManager = windowManager
    }

    deinit {
        stop()
    }

    // MARK: - Server Lifecycle

    /// Starts the UNIX domain socket server listening for commands.
    @discardableResult
    public func start() throws -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard !isRunning else { return true }

        // 1. Ensure parent directory exists with secure 0700 permissions
        let dir = URL(fileURLWithPath: socketPath).deletingLastPathComponent().path
        if !FileManager.default.fileExists(atPath: dir) {
            try FileManager.default.createDirectory(
                atPath: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } else {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir)
        }

        // 2. Stale socket detection via probe connect
        if FileManager.default.fileExists(atPath: socketPath) {
            let probeFD = socket(AF_UNIX, SOCK_STREAM, 0)
            if probeFD >= 0 {
                var nosigpipe: Int32 = 1
                setsockopt(probeFD, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

                var addr = sockaddr_un()
                addr.sun_family = sa_family_t(AF_UNIX)
                let pathBytes = socketPath.utf8CString
                withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
                    let raw = UnsafeMutableRawPointer(ptr)
                    pathBytes.withUnsafeBytes { src in
                        raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
                    }
                }
                #if canImport(Darwin)
                addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
                #endif

                let probeResult = withUnsafePointer(to: &addr) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                        connect(probeFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
                    }
                }
                close(probeFD)

                if probeResult == 0 {
                    // An active daemon is already listening on this socket!
                    throw POSIXError(.EADDRINUSE)
                } else {
                    // Socket is stale / orphaned from a crash
                    unlink(socketPath)
                }
            } else {
                unlink(socketPath)
            }
        }

        // 3. Socket creation
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        // Set non-blocking
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        // Set SO_NOSIGPIPE to prevent SIGPIPE crash on broken pipe writes
        var nosigpipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        // 4. Bind socket & enforce 0600 file permissions
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)

        let pathBytes = socketPath.utf8CString
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd)
            throw POSIXError(.ENAMETOOLONG)
        }

        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard bindResult == 0 else {
            let err = errno
            close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: err) ?? .EADDRINUSE)
        }

        // Restrict socket file to 0600 (owner read/write only)
        chmod(socketPath, 0o600)

        guard listen(fd, 64) == 0 else {
            let err = errno
            close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: err) ?? .EIO)
        }

        self.serverFD = fd
        self.isRunning = true

        // 5. Create GCD read dispatch source to accept connections asynchronously
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptConnections()
        }
        source.setCancelHandler {
            close(fd)
        }
        self.acceptSource = source
        source.resume()

        return true
    }

    /// Stops the server and removes the socket file.
    public func stop() {
        lock.lock()
        defer { lock.unlock() }

        guard isRunning else { return }
        isRunning = false

        if let src = acceptSource {
            src.cancel()
            self.acceptSource = nil
        } else if serverFD >= 0 {
            close(serverFD)
        }
        serverFD = -1
        unlink(socketPath)
    }

    // MARK: - Connection Handling

    private func acceptConnections() {
        while true {
            var clientAddr = sockaddr_un()
            var clientLen = socklen_t(MemoryLayout<sockaddr_un>.size)

            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    accept(serverFD, sa, &clientLen)
                }
            }

            if clientFD < 0 {
                let err = errno
                if err == EWOULDBLOCK || err == EAGAIN {
                    break // All pending clients accepted
                }
                break
            }

            // Shield against SIGPIPE
            var nosigpipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

            // Configure socket timeouts (2.0s)
            var tv = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

            // Clear inherited O_NONBLOCK on Darwin so SO_RCVTIMEO (2.0s) takes effect
            let clientFlags = fcntl(clientFD, F_GETFL, 0)
            if clientFlags != -1 {
                _ = fcntl(clientFD, F_SETFL, clientFlags & ~O_NONBLOCK)
            }

            // Handle client concurrently on background queue
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                self?.handleClient(fd: clientFD)
            }
        }
    }

    private func handleClient(fd: Int32) {
        defer { close(fd) }

        var buffer = [UInt8](repeating: 0, count: 16384)
        let bytesRead = read(fd, &buffer, buffer.count - 1)

        guard bytesRead > 0 else { return }
        let requestString = String(decoding: buffer.prefix(bytesRead), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let response: String
        if requestString.isEmpty {
            response = formatError(code: -32600, message: "Invalid Request", data: "Empty request", id: nil)
        } else {
            response = processRequestString(requestString)
        }

        let responseData = response.hasSuffix("\n") ? response : response + "\n"
        responseData.utf8CString.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            var totalWritten = 0
            let count = ptr.count - 1
            while totalWritten < count {
                let written = write(fd, base + totalWritten, count - totalWritten)
                if written <= 0 {
                    let err = errno
                    if err == EINTR { continue }
                    break
                }
                totalWritten += written
            }
        }
    }

    // MARK: - Command Processing

    /// Parses and processes an incoming request string (either JSON or space-delimited CLI tokens).
    public func processRequestString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return formatError(code: -32600, message: "Invalid Request", data: "Empty request", id: nil)
        }

        // Case 1: JSON payload
        if trimmed.starts(with: "{") {
            guard let data = trimmed.data(using: .utf8) else {
                return formatError(code: -32700, message: "Parse error", data: "Invalid UTF-8 payload", id: nil)
            }
            do {
                let request = try JSONDecoder().decode(IPCRequest.self, from: data)
                return execute(request: request)
            } catch {
                return formatError(code: -32700, message: "Parse error", data: "Invalid JSON format: \(error.localizedDescription)", id: nil)
            }
        }

        // Case 2: Plain text CLI tokens (e.g. "focus left", "swap right", "get-state")
        let tokens = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard let first = tokens.first?.lowercased() else {
            return formatError(code: -32600, message: "Invalid Request", data: "Missing command", id: nil)
        }

        var cmd = first.replacingOccurrences(of: "-", with: "_")
        var dir: String? = nil
        var targetID: UInt32? = nil
        var index: Int? = nil
        var width: Double? = nil
        var color: String? = nil
        var radius: Double? = nil
        var enabled: Bool? = nil
        var forward: Bool? = nil
        var windowMove: String? = nil
        var overview: String? = nil
        var windowOpen: String? = nil
        var windowClose: String? = nil
        var workspaces: String? = nil
        var name: String? = nil
        var workspace: String? = nil
        var delta: Double? = nil
        var ratio: Double? = nil
        var rule: String? = nil
        var style: String? = nil
        var layout: String? = nil
        var columnWidthString: String? = nil
        var clockwise: Bool? = nil

        // Support command aliases
        if cmd == "windowrulev2" || cmd == "windowrule_v2" || cmd == "add_rule" {
            cmd = "add_rule"
            let prefixLen = first.count
            let remainder = trimmed.dropFirst(prefixLen).trimmingCharacters(in: .whitespaces)
            var ruleContent = remainder
            if (ruleContent.hasPrefix("\"") && ruleContent.hasSuffix("\"")) ||
               (ruleContent.hasPrefix("'") && ruleContent.hasSuffix("'")) {
                ruleContent = String(ruleContent.dropFirst().dropLast())
            }
            rule = ruleContent
        } else if cmd == "togglespecialworkspace" || cmd == "toggle_special_workspace" {
            cmd = "toggle_special_workspace"
            name = tokens.count > 1 ? tokens[1] : "special"
        } else if cmd == "movetoworkspace" || cmd == "move_to_workspace" {
            cmd = "move_to_workspace"
            if tokens.count > 1 {
                workspace = tokens[1]
            }
            if tokens.count > 2, let num = UInt32(tokens[2]) {
                targetID = num
            }
        } else if cmd == "splitratio" || cmd == "split_ratio" {
            cmd = "split_ratio"
            if tokens.count > 1 {
                if tokens[1].lowercased() == "exact" && tokens.count > 2 {
                    ratio = Double(tokens[2])
                    if tokens.count > 3, let num = UInt32(tokens[3]) {
                        targetID = num
                    }
                } else {
                    if let d = Double(tokens[1]) {
                        delta = d
                    }
                    if tokens.count > 2, let num = UInt32(tokens[2]) {
                        targetID = num
                    }
                }
            }
        } else if cmd == "focus_col" || cmd == "focus_column" {
            cmd = "focus_column"
            dir = tokens.count > 1 ? tokens[1].lowercased() : nil
        } else if cmd == "move_col" || cmd == "move_column" {
            cmd = "move_column"
            dir = tokens.count > 1 ? tokens[1].lowercased() : nil
        } else if cmd == "consume_col" || cmd == "consume_window" {
            cmd = "consume_window"
            dir = tokens.count > 1 ? tokens[1].lowercased() : "right"
        } else if cmd == "expel_col" || cmd == "expel_window" {
            cmd = "expel_window"
            dir = tokens.count > 1 ? tokens[1].lowercased() : "right"
        } else if cmd == "set_column_width" {
            cmd = "set_column_width"
            columnWidthString = tokens.count > 1 ? tokens[1] : nil
        } else if cmd == "set_layout" {
            cmd = "set_layout"
            layout = tokens.count > 1 ? tokens[1].lowercased() : nil
        } else if cmd == "swapsplit" || cmd == "swap_split" {
            cmd = "swapsplit"
            if tokens.count > 1, let num = UInt32(tokens[1]) {
                targetID = num
            }
        } else if cmd == "rotatesplit" || cmd == "rotate_split" {
            cmd = "rotatesplit"
            clockwise = true
            for tok in tokens.dropFirst() {
                let lower = tok.lowercased()
                if lower == "ccw" || lower == "counter-clockwise" || lower == "counterclockwise" || lower == "--ccw" {
                    clockwise = false
                } else if lower == "cw" || lower == "clockwise" || lower == "--cw" {
                    clockwise = true
                } else if let num = UInt32(tok) {
                    targetID = num
                }
            }
        } else if cmd == "movetoroot" || cmd == "move_to_root" {
            cmd = "movetoroot"
            if tokens.count > 1, let num = UInt32(tokens[1]) {
                targetID = num
            }
        } else if cmd == "preselect" {
            cmd = "preselect"
            if tokens.count > 1 {
                dir = tokens[1].lowercased()
            }
            if tokens.count > 2, let num = UInt32(tokens[2]) {
                targetID = num
            }
        } else if cmd == "clear_preselect" || cmd == "clear_preselection" || cmd == "clearpreselect" || cmd == "clearpreselection" {
            cmd = "clear_preselect"
            if tokens.count > 1, let num = UInt32(tokens[1]) {
                targetID = num
            }
        } else if cmd == "swap_window_in_place" || cmd == "swap-window-in-place" || cmd == "swap_in_place" || cmd == "swap-in-place" {
            cmd = "swap_window_in_place"
            if tokens.count > 1 {
                dir = tokens[1].lowercased()
            }
            if tokens.count > 2, let num = UInt32(tokens[2]) {
                targetID = num
            }
        } else if cmd == "maximize_column" || cmd == "maximize_col" || cmd == "maximize-col" {
            cmd = "maximize_column"
        } else if cmd == "expand_column" || cmd == "expand_col" || cmd == "expand-col" || cmd == "expand_column_to_available_width" {
            cmd = "expand_column"
        } else if cmd == "center_column" || cmd == "center_col" || cmd == "center-col" {
            cmd = "center_column"
        } else if cmd == "center_visible_columns" || cmd == "center_visible_cols" || cmd == "center-visible-cols" {
            cmd = "center_visible_columns"
        } else if cmd == "set_window_height" || cmd == "set-window-height" {
            cmd = "set_window_height"
            if tokens.count > 1, let d = Double(tokens[1]) {
                delta = d
            }
            if tokens.count > 2, let num = UInt32(tokens[2]) {
                targetID = num
            }
        } else if cmd == "reset_window_height" || cmd == "reset-window-height" {
            cmd = "reset_window_height"
            if tokens.count > 1, let num = UInt32(tokens[1]) {
                targetID = num
            }
        } else if cmd == "get_rules" || cmd == "rules" {
            cmd = "get_rules"
        } else if cmd == "set_animation_style" || cmd == "set_animation" {
            cmd = "set_animation_style"
            let prefixLen = first.count
            let remainder = trimmed.dropFirst(prefixLen).trimmingCharacters(in: .whitespaces)
            var styleContent = remainder
            if (styleContent.hasPrefix("\"") && styleContent.hasSuffix("\"")) ||
               (styleContent.hasPrefix("'") && styleContent.hasSuffix("'")) {
                styleContent = String(styleContent.dropFirst().dropLast())
            }
            style = styleContent
        } else if cmd == "window" && tokens.count > 1 {
            cmd = tokens[1].lowercased().replacingOccurrences(of: "-", with: "_")
            if tokens.count > 2 {
                let third = tokens[2].lowercased()
                if let num = UInt32(third) {
                    targetID = num
                } else {
                    dir = third
                }
            }
        } else if cmd == "set_border" {
            var i = 1
            while i < tokens.count {
                let tok = tokens[i]
                if tok == "--width" || tok == "-w" {
                    if i + 1 < tokens.count, let w = Double(tokens[i+1]) { width = w; i += 1 }
                } else if tok == "--color" || tok == "-c" {
                    if i + 1 < tokens.count { color = tokens[i+1]; i += 1 }
                } else if tok == "--radius" || tok == "-r" {
                    if i + 1 < tokens.count, let r = Double(tokens[i+1]) { radius = r; i += 1 }
                } else if tok == "--enable" || tok == "--enabled" {
                    enabled = true
                } else if tok == "--disable" || tok == "--disabled" {
                    enabled = false
                } else if width == nil, let w = Double(tok) {
                    width = w
                } else if color == nil, tok.starts(with: "#") {
                    color = tok
                } else if radius == nil, let r = Double(tok) {
                    radius = r
                }
                i += 1
            }
        } else if cmd == "set_animations" || cmd == "animations" {
            var i = 1
            while i < tokens.count {
                let tok = tokens[i].lowercased()
                if tok == "--enable" || tok == "enable" {
                    enabled = true
                } else if tok == "--disable" || tok == "disable" {
                    enabled = false
                } else if tok == "--enabled" || tok == "enabled" {
                    if i + 1 < tokens.count {
                        let val = tokens[i + 1].lowercased()
                        if val == "true" || val == "1" || val == "yes" { enabled = true }
                        else if val == "false" || val == "0" || val == "no" { enabled = false }
                        i += 1
                    }
                } else if tok == "--window-move" || tok == "window_move" || tok == "window-move" {
                    if i + 1 < tokens.count { windowMove = tokens[i + 1]; i += 1 }
                } else if tok == "--overview" || tok == "overview" {
                    if i + 1 < tokens.count { overview = tokens[i + 1]; i += 1 }
                } else if tok == "--window-open" || tok == "window_open" || tok == "window-open" {
                    if i + 1 < tokens.count { windowOpen = tokens[i + 1]; i += 1 }
                } else if tok == "--window-close" || tok == "window_close" || tok == "window-close" {
                    if i + 1 < tokens.count { windowClose = tokens[i + 1]; i += 1 }
                } else if tok == "--workspaces" || tok == "workspaces" {
                    if i + 1 < tokens.count { workspaces = tokens[i + 1]; i += 1 }
                }
                i += 1
            }
        } else if tokens.count > 1 {
            let second = tokens[1].lowercased()
            if ["left", "right", "up", "down", "forward", "backward", "next", "prev", "h", "l", "k", "j"].contains(second) {
                dir = second
                if second == "forward" || second == "next" { forward = true }
                if second == "backward" || second == "prev" { forward = false }
            } else if let num = UInt32(second) {
                targetID = num
                index = Int(num)
            }
        }

        let req = IPCRequest(
            command: cmd,
            direction: dir,
            targetID: targetID,
            index: index,
            forward: forward,
            enabled: enabled,
            width: width,
            color: color,
            radius: radius,
            windowMove: windowMove,
            overview: overview,
            windowOpen: windowOpen,
            windowClose: windowClose,
            workspaces: workspaces,
            name: name,
            workspace: workspace,
            delta: delta,
            ratio: ratio,
            rule: rule,
            style: style,
            layout: layout,
            columnWidthString: columnWidthString,
            clockwise: clockwise
        )
        return execute(request: req)
    }

    private struct ActionResponse: Codable {
        var status: String
        var action: String?
        var message: String?
        var focusedWindowID: UInt32?
        var activeWindowID: UInt32?
        var isFullscreen: Bool?
        var isFloating: Bool?
    }

    /// Executes structured IPC request and returns JSON response string.
    public func execute(request: IPCRequest) -> String {
        let cmd = request.command.lowercased().replacingOccurrences(of: "-", with: "_")
        let dirStr = request.direction?.lowercased()
        let wm = self.windowManager

        // Validate against negative / unparseable numeric parameters passed in params dict
        if let p = request.params {
            if (p.keys.contains("targetID") || p.keys.contains("windowID")), request.targetID == nil {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid targetID or windowID parameter", id: request.id)
            }
            if p.keys.contains("index"), request.index == nil {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid tab index parameter", id: request.id)
            }
        }

        switch cmd {
        case "ping":
            return formatResult(ActionResponse(status: "ok", message: "pong"), id: request.id, extraFields: ["message": "pong"])

        case "focus":
            // 1. Target ID focus
            if let tid = request.targetID {
                if wm?.isTracked(windowID: tid) == true {
                    wm?.activateSelectedWindow(wid: tid)
                    return formatResult(ActionResponse(status: "ok", focusedWindowID: tid), id: request.id, extraFields: ["focusedWindowID": tid])
                } else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
            }
            // 2. Directional focus
            guard let dir = parseDirection(dirStr) else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid direction (expected: left, right, up, down)", id: request.id)
            }
            if let nextID = wm?.handleDirectionalMove(direction: dir) {
                return formatResult(ActionResponse(status: "ok", focusedWindowID: nextID), id: request.id, extraFields: ["focusedWindowID": nextID])
            }
            return formatResult(ActionResponse(status: "noop", message: "No window found in direction \(dir.rawValue)"), id: request.id, extraFields: ["message": "No window found in direction \(dir.rawValue)"])

        case "swap":
            if let tid = request.targetID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
                let success = wm?.handleSwap(targetID: tid, animated: true) ?? false
                return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "swap"), id: request.id, extraFields: ["action": "swap"])
            }
            guard let dir = parseDirection(dirStr) else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid direction (expected: left, right, up, down)", id: request.id)
            }
            let success = wm?.handleSwap(direction: dir, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "swap_\(dir.rawValue)"), id: request.id, extraFields: ["action": "swap_\(dir.rawValue)"])

        case "move":
            guard let dir = parseDirection(dirStr) else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid direction (expected: left, right, up, down)", id: request.id)
            }
            let success = wm?.handleMoveWindow(direction: dir, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "move_\(dir.rawValue)"), id: request.id, extraFields: ["action": "move_\(dir.rawValue)"])

        case "group_tab", "tab_group":
            if let tid = request.targetID, let focused = wm?.currentFocusedWindowID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
                let success = wm?.handleGroupIntoTab(windowID: focused, targetID: tid, animated: true) ?? false
                return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "group_tab"), id: request.id, extraFields: ["action": "group_tab"])
            }
            guard let dir = parseDirection(dirStr) else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid direction (expected: left, right, up, down)", id: request.id)
            }
            let success = wm?.handleGroupInDirection(direction: dir, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "group_tab"), id: request.id, extraFields: ["action": "group_tab"])

        case "ungroup_tab", "tab_ungroup":
            if let tid = request.targetID, wm?.isTracked(windowID: tid) == false {
                return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
            }
            let success = wm?.handleUngroup(windowID: request.targetID, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "ungroup_tab"), id: request.id, extraFields: ["action": "ungroup_tab"])

        case "cycle_tab", "tab_cycle":
            let forward = request.forward ?? !(dirStr == "backward" || dirStr == "prev")
            if let activeID = wm?.handleCycleTab(forward: forward, animated: true) {
                return formatResult(ActionResponse(status: "ok", activeWindowID: activeID), id: request.id, extraFields: ["activeWindowID": activeID])
            }
            return formatResult(ActionResponse(status: "noop", message: "No tab group on focused window"), id: request.id, extraFields: ["message": "No tab group on focused window"])

        case "select_tab", "tab_select":
            let idx = request.index ?? 0
            guard idx >= 0 else {
                return formatError(code: -32602, message: "Invalid params", data: "Tab index cannot be negative: \(idx)", id: request.id)
            }
            if let activeID = wm?.handleSelectTab(index: idx, animated: true) {
                return formatResult(ActionResponse(status: "ok", activeWindowID: activeID), id: request.id, extraFields: ["activeWindowID": activeID])
            }
            return formatError(code: -32602, message: "Invalid params", data: "Tab index \(idx) not found", id: request.id)

        case "toggle_fullscreen", "fullscreen":
            if let tid = request.targetID, wm?.isTracked(windowID: tid) == false {
                return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
            }
            let isFull = wm?.toggleFullscreen(windowID: request.targetID, animated: true) ?? false
            return formatResult(ActionResponse(status: "ok", isFullscreen: isFull), id: request.id, extraFields: ["isFullscreen": isFull])

        case "toggle_floating", "float":
            if let tid = request.targetID, wm?.isTracked(windowID: tid) == false {
                return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
            }
            let isFloating = wm?.toggleFloating(windowID: request.targetID, animated: true) ?? false
            return formatResult(ActionResponse(status: "ok", isFloating: isFloating), id: request.id, extraFields: ["isFloating": isFloating])

        case "toggle_overview", "overview":
            onOverviewToggle?()
            return formatResult(ActionResponse(status: "ok", action: "toggle_overview"), id: request.id, extraFields: ["action": "toggle_overview"])

        case "reload_config", "reload":
            onConfigReload?()
            return formatResult(ActionResponse(status: "ok", action: "reload_config"), id: request.id, extraFields: ["action": "reload_config"])

        case "set_border":
            onBorderUpdate?(request.width, request.color)
            onFullBorderUpdate?(request.enabled, request.width, request.color, request.radius)
            return formatResult(ActionResponse(status: "ok", action: "set_border"), id: request.id, extraFields: ["action": "set_border"])

        case "set_animations", "animations":
            let hasAnyParam = request.enabled != nil ||
                              request.windowMove != nil ||
                              request.overview != nil ||
                              request.windowOpen != nil ||
                              request.windowClose != nil ||
                              request.workspaces != nil
            guard hasAnyParam else {
                return formatError(
                    code: -32602,
                    message: "Invalid params",
                    data: "At least one animation parameter (enabled, window_move, overview, etc.) must be provided",
                    id: request.id
                )
            }

            onAnimationsUpdate?(
                request.enabled,
                request.windowMove,
                request.overview,
                request.windowOpen,
                request.windowClose,
                request.workspaces
            )

            let animsEnabled = animationsEnabledProvider?() ?? (request.enabled ?? true)
            let effectiveEnabled: Bool
            if let motionProvider = motionPolicySettingsProvider {
                effectiveEnabled = MotionPolicy.shouldAnimate(settings: motionProvider())
            } else {
                effectiveEnabled = animsEnabled
            }

            var extra: [String: Any] = [
                "action": "set_animations",
                "animations_enabled": animsEnabled,
                "effective_enabled": effectiveEnabled
            ]
            if let wm = request.windowMove {
                extra["window_move"] = wm
            }
            if let ov = request.overview {
                extra["overview"] = ov
            }
            if let wo = request.windowOpen {
                extra["window_open"] = wo
            }
            if let wc = request.windowClose {
                extra["window_close"] = wc
            }
            if let ws = request.workspaces {
                extra["workspaces"] = ws
            }

            return formatResult(ActionResponse(status: "ok", action: "set_animations"), id: request.id, extraFields: extra)

        case "get_state", "state", "status":
            return buildSystemStateJSON(id: request.id)

        case "toggle_special_workspace", "togglespecialworkspace":
            let name = request.name?.trimmingCharacters(in: .whitespaces) ?? "special"
            let targetName = name.isEmpty ? "special" : name
            wm?.toggleSpecialWorkspace(name: targetName)
            return formatResult(ActionResponse(status: "ok", action: "toggle_special_workspace", message: "Toggled special workspace '\(targetName)'"), id: request.id)

        case "move_to_workspace", "movetoworkspace":
            guard let ws = request.workspace?.trimmingCharacters(in: .whitespaces), !ws.isEmpty else {
                return formatError(code: -32602, message: "Invalid params", data: "Missing target workspace parameter", id: request.id)
            }
            let targetWID = request.targetID ?? request.windowID
            let success = wm?.moveToWorkspace(windowID: targetWID, workspace: ws) ?? false
            if success {
                return formatResult(ActionResponse(status: "ok", action: "move_to_workspace", message: "Moved window to workspace '\(ws)'"), id: request.id)
            } else {
                return formatError(code: -32602, message: "Invalid params", data: "Failed to move window to workspace '\(ws)'", id: request.id)
            }

        case "split_ratio", "splitratio":
            guard request.delta != nil || request.ratio != nil else {
                return formatError(code: -32602, message: "Invalid params", data: "split_ratio requires delta or ratio parameter", id: request.id)
            }
            let targetWID = request.targetID ?? request.windowID
            let deltaCGFloat = request.delta.map { CGFloat($0) }
            let ratioCGFloat = request.ratio.map { CGFloat($0) }
            let success = wm?.adjustSplitRatio(windowID: targetWID, delta: deltaCGFloat, ratio: ratioCGFloat, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "split_ratio", message: success ? "Split ratio adjusted" : "Could not adjust split ratio"), id: request.id)

        case "add_rule", "windowrulev2", "windowrule_v2":
            guard let ruleStr = request.rule?.trimmingCharacters(in: .whitespaces), !ruleStr.isEmpty else {
                return formatError(code: -32602, message: "Invalid params", data: "Missing rule parameter", id: request.id)
            }
            guard let wm = wm else {
                return formatError(code: -32603, message: "Internal error", data: "Window manager unavailable", id: request.id)
            }
            if let added = wm.ruleV2Engine.parseAndAddRule(string: ruleStr) {
                return formatResult(RuleAddedResponse(status: "ok", rule: added), id: request.id)
            } else {
                return formatError(code: -32602, message: "Invalid params", data: "Failed to parse window rule: '\(ruleStr)'", id: request.id)
            }

        case "get_rules", "rules":
            let rules = wm?.ruleV2Engine.allRules() ?? []
            return formatResult(RulesListResponse(status: "ok", rules: rules), id: request.id)

        case "set_animation_style", "set_animation":
            guard let styleStr = request.style?.trimmingCharacters(in: .whitespaces), !styleStr.isEmpty else {
                return formatError(code: -32602, message: "Invalid params", data: "Missing style parameter", id: request.id)
            }
            guard let parsed = AnimationStyle.parse(string: styleStr) else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid animation style: '\(styleStr)'", id: request.id)
            }
            wm?.setDefaultAnimationStyle(parsed)
            return formatResult(ActionResponse(status: "ok", action: "set_animation_style", message: "Animation style set to '\(styleStr)'"), id: request.id)

        case "focus_column", "focus_col":
            guard let dirStr = request.direction?.lowercased().trimmingCharacters(in: .whitespaces),
                  let dir = parseDirection(dirStr),
                  dir == .left || dir == .right else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid direction for focus_column (expected: left or right)", id: request.id)
            }
            let targetWID = wm?.focusColumn(direction: dir, animated: true)
            var extra: [String: Any] = [:]
            if let wid = targetWID { extra["focusedWindowID"] = wid }
            return formatResult(ActionResponse(status: "ok", action: "focus_column_\(dir.rawValue)", focusedWindowID: targetWID), id: request.id, extraFields: extra)

        case "move_column", "move_col":
            guard let dirStr = request.direction?.lowercased().trimmingCharacters(in: .whitespaces),
                  let dir = parseDirection(dirStr),
                  dir == .left || dir == .right else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid direction for move_column (expected: left or right)", id: request.id)
            }
            let success = wm?.moveColumn(direction: dir, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "move_column_\(dir.rawValue)"), id: request.id)

        case "consume_window", "consume_col":
            let dir: Direction
            if let dirStr = request.direction?.lowercased().trimmingCharacters(in: .whitespaces), !dirStr.isEmpty {
                guard let parsed = parseDirection(dirStr) else {
                    return formatError(code: -32602, message: "Invalid params", data: "Invalid direction for consume_window", id: request.id)
                }
                dir = parsed
            } else {
                dir = .right
            }
            let success = wm?.consumeWindow(direction: dir, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "consume_window_\(dir.rawValue)"), id: request.id)

        case "expel_window", "expel_col":
            let dir: Direction
            if let dirStr = request.direction?.lowercased().trimmingCharacters(in: .whitespaces), !dirStr.isEmpty {
                guard let parsed = parseDirection(dirStr) else {
                    return formatError(code: -32602, message: "Invalid params", data: "Invalid direction for expel_window", id: request.id)
                }
                dir = parsed
            } else {
                dir = .right
            }
            let success = wm?.expelWindow(direction: dir, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "expel_window_\(dir.rawValue)"), id: request.id)

        case "set_column_width":
            let widthStr = request.columnWidthString ?? request.width.map { String($0) }
            guard let colWidth = parseColumnWidth(widthStr) else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid column width (expected 1/3, 1/2, 2/3, 1/1, or proportion float)", id: request.id)
            }
            let success = wm?.setColumnWidth(colWidth, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "set_column_width"), id: request.id)

        case "set_layout":
            guard let layoutStr = request.layout?.lowercased().trimmingCharacters(in: .whitespaces), !layoutStr.isEmpty else {
                return formatError(code: -32602, message: "Invalid params", data: "Missing layout parameter", id: request.id)
            }
            let engineType: LayoutEngineType
            switch layoutStr {
            case "dwindle": engineType = .dwindle
            case "ribbon": engineType = .ribbon
            default:
                return formatError(code: -32602, message: "Invalid params", data: "Invalid layout engine '\(layoutStr)' (expected: dwindle or ribbon)", id: request.id)
            }
            wm?.setLayoutType(engineType)
            return formatResult(ActionResponse(status: "ok", action: "set_layout", message: "Layout switched to \(layoutStr)"), id: request.id)

        case "swapsplit", "swap_split":
            if let tid = request.targetID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
            }
            let success = wm?.handleSwapSplit(windowID: request.targetID, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "swapsplit"), id: request.id)

        case "rotatesplit", "rotate_split":
            if let tid = request.targetID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
            }
            let clockwise = request.clockwise ?? true
            let success = wm?.handleRotateSplit(windowID: request.targetID, clockwise: clockwise, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "rotatesplit"), id: request.id)

        case "movetoroot", "move_to_root":
            if let tid = request.targetID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
            }
            let success = wm?.handleMoveToRoot(windowID: request.targetID, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "movetoroot"), id: request.id)

        case "clear_preselect", "clear_preselection", "clearpreselect":
            if let tid = request.targetID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
            }
            wm?.clearPreselection(windowID: request.targetID)
            return formatResult(ActionResponse(status: "ok", action: "clear_preselect"), id: request.id)

        case "preselect":
            if let dirStr = request.direction?.lowercased().trimmingCharacters(in: .whitespaces),
               dirStr == "clear" || dirStr == "cancel" || dirStr == "none" || dirStr == "reset" {
                if let tid = request.targetID {
                    guard wm?.isTracked(windowID: tid) == true else {
                        return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                    }
                }
                wm?.clearPreselection(windowID: request.targetID)
                return formatResult(ActionResponse(status: "ok", action: "clear_preselect"), id: request.id)
            }
            if let tid = request.targetID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
            }
            guard let dirStr = request.direction?.lowercased().trimmingCharacters(in: .whitespaces),
                  let dir = parseDirection(dirStr) else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid direction for preselect (expected: left, right, up, down)", id: request.id)
            }
            let success = wm?.handlePreselect(direction: dir, windowID: request.targetID) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "preselect_\(dir.rawValue)"), id: request.id)

        case "swap_window_in_place", "swap_in_place":
            if let tid = request.targetID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
            }
            guard let dirStr = request.direction?.lowercased().trimmingCharacters(in: .whitespaces),
                  let dir = parseDirection(dirStr),
                  dir == .left || dir == .right else {
                return formatError(code: -32602, message: "Invalid params", data: "Invalid direction for swap_window_in_place (expected: left or right)", id: request.id)
            }
            let success = wm?.handleSwapWindowInPlace(direction: dir, windowID: request.targetID, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "swap_window_in_place_\(dir.rawValue)"), id: request.id)

        case "maximize_column", "maximize_col":
            let success = wm?.maximizeColumn(animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "maximize_column"), id: request.id)

        case "expand_column", "expand_col", "expand_column_to_available_width":
            let success = wm?.expandColumnToAvailableWidth(animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "expand_column"), id: request.id)

        case "center_column", "center_col":
            let success = wm?.centerColumn(animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "center_column"), id: request.id)

        case "center_visible_columns", "center_visible_cols":
            let success = wm?.centerVisibleColumns(animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "center_visible_columns"), id: request.id)

        case "set_window_height":
            if let tid = request.targetID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
            }
            guard let delta = request.delta else {
                return formatError(code: -32602, message: "Invalid params", data: "Missing delta parameter for set_window_height", id: request.id)
            }
            let success = wm?.setWindowHeight(windowID: request.targetID, delta: CGFloat(delta), animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "set_window_height"), id: request.id)

        case "reset_window_height":
            if let tid = request.targetID {
                guard wm?.isTracked(windowID: tid) == true else {
                    return formatError(code: -32602, message: "Invalid params", data: "Window \(tid) not found", id: request.id)
                }
            }
            let success = wm?.resetWindowHeight(windowID: request.targetID, animated: true) ?? false
            return formatResult(ActionResponse(status: success ? "ok" : "noop", action: "reset_window_height"), id: request.id)

        default:
            return formatError(code: -32601, message: "Method not found", data: "Unknown command: '\(request.command)'", id: request.id)
        }
    }

    private func parseDirection(_ dir: String?) -> Direction? {
        guard let d = dir?.lowercased().trimmingCharacters(in: .whitespaces) else { return nil }
        switch d {
        case "left", "h", "west": return .left
        case "right", "l", "east": return .right
        case "up", "k", "north": return .up
        case "down", "j", "south": return .down
        default: return nil
        }
    }

    private func parseColumnWidth(_ str: String?) -> ColumnWidth? {
        guard let s = str?.lowercased().trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        switch s {
        case "1/3", "one-third", "onethird":
            return .presetOneThird
        case "1/2", "half", "one-half", "onehalf":
            return .presetOneHalf
        case "2/3", "two-thirds", "twothirds":
            return .presetTwoThirds
        case "1/1", "1", "full":
            return .presetFull
        default:
            if let d = Double(s) {
                let clamped = max(0.05, min(1.0, CGFloat(d)))
                return .proportion(clamped)
            }
            return nil
        }
    }

    private func formatResult<T: Encodable>(_ resultObj: T, id: JSONRPCID?, extraFields: [String: Any] = [:]) -> String {
        if let id = id, id != .null {
            var responseDict: [String: Any] = [
                "jsonrpc": "2.0"
            ]
            switch id {
            case .int(let i): responseDict["id"] = i
            case .string(let s): responseDict["id"] = s
            case .null: responseDict["id"] = NSNull()
            }
            if let encData = try? JSONEncoder().encode(resultObj),
               let obj = try? JSONSerialization.jsonObject(with: encData) {
                responseDict["result"] = obj
                for (k, v) in extraFields {
                    responseDict[k] = v
                }
                if let dict = obj as? [String: Any], let status = dict["status"] {
                    responseDict["status"] = status
                }
            }
            if let outData = try? JSONSerialization.data(withJSONObject: responseDict, options: [.sortedKeys]),
               let str = String(data: outData, encoding: .utf8) {
                return str
            }
        }

        if let encData = try? JSONEncoder().encode(resultObj),
           var dict = (try? JSONSerialization.jsonObject(with: encData)) as? [String: Any] {
            dict["jsonrpc"] = "2.0"
            for (k, v) in extraFields {
                dict[k] = v
            }
            if let outData = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
               let str = String(data: outData, encoding: .utf8) {
                return str
            }
        }

        return "{\"jsonrpc\":\"2.0\",\"status\":\"ok\"}"
    }

    private func formatError(code: Int, message: String, data: String? = nil, id: JSONRPCID? = nil) -> String {
        var errorDict: [String: Any] = [
            "code": code,
            "message": message
        ]
        if let d = data {
            errorDict["data"] = d
        }
        var responseDict: [String: Any] = [
            "jsonrpc": "2.0",
            "status": "error",
            "code": code,
            "message": message,
            "error": errorDict
        ]
        if let d = data {
            responseDict["data"] = d
        }
        if let id = id {
            switch id {
            case .int(let i): responseDict["id"] = i
            case .string(let s): responseDict["id"] = s
            case .null: responseDict["id"] = NSNull()
            }
        } else {
            responseDict["id"] = NSNull()
        }

        if let jsonData = try? JSONSerialization.data(withJSONObject: responseDict, options: [.sortedKeys]),
           let jsonStr = String(data: jsonData, encoding: .utf8) {
            return jsonStr
        }
        let dataStr = data.map { ",\"data\":\"\($0)\"" } ?? ""
        return "{\"code\":\(code),\"error\":{\"code\":\(code)\(dataStr),\"message\":\"\(message)\"},\"id\":null,\"jsonrpc\":\"2.0\",\"message\":\"\(message)\",\"status\":\"error\"}"
    }

    private func collectTabGroups(from node: DwindleNode) -> [TabGroupPayload] {
        var groups: [TabGroupPayload] = []
        if node.isTabbed, let winID = node.windowID {
            groups.append(TabGroupPayload(
                nodeID: node.id.uuidString,
                activeWindowID: winID,
                activeIndex: node.activeTabIndex,
                windowIDs: node.tabbedWindowIDs
            ))
        }
        if let first = node.firstChild {
            groups.append(contentsOf: collectTabGroups(from: first))
        }
        if let second = node.secondChild {
            groups.append(contentsOf: collectTabGroups(from: second))
        }
        return groups
    }

    private func buildSystemStateJSON(id: JSONRPCID? = nil) -> String {
        let cfg = currentConfigProvider?() ?? OmniConfig.default
        let animsEnabled = animationsEnabledProvider?() ?? cfg.animations.enabled
        let motionSettings = motionPolicySettingsProvider?() ?? MotionPolicy.Settings(
            configEnabled: cfg.animations.enabled,
            noAnimationsFlag: !cfg.animations.enabled,
            isUniversalOwner: true,
            reduceMotion: false
        )
        let motionPayload = MotionPolicyStatePayload(settings: motionSettings)
        let compositorPayload = compositorStateProvider?() ?? CompositorStatePayload(
            isRunning: false,
            isIdle: true,
            idleDurationMs: 0.0,
            activeSpringsCount: 0
        )

        guard let wm = windowManager else {
            let borderPayload = borderLiveStateProvider?() ?? BorderLiveStatePayload(
                active: false,
                targetWID: nil,
                order: cfg.borders.order.rawValue,
                rimColor: cfg.borders.color,
                width: Double(cfg.borders.width),
                enabled: cfg.borders.enabled,
                color: cfg.borders.color,
                radius: Double(cfg.borders.radius),
                followSystemAXBorders: cfg.borders.followSystemAXBorders
            )
            let emptyState = SystemStateResponse(
                jsonrpc: "2.0",
                id: id,
                status: "ok",
                focusedWindowID: nil,
                managedCount: 0,
                displays: [],
                activeWorkspaces: [:],
                trees: [:],
                tabGroups: [],
                floatingWindows: [],
                windows: [],
                bordersEnabled: cfg.borders.enabled,
                borderWidth: Double(cfg.borders.width),
                borderColor: cfg.borders.color,
                animationsEnabled: animsEnabled,
                motionPolicyState: motionPayload,
                compositor: compositorPayload,
                border: borderPayload
            )
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys]
            if let data = try? enc.encode(emptyState),
               let emptyDict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                if let id = id, id != .null {
                    var responseDict: [String: Any] = [
                        "jsonrpc": "2.0",
                        "status": "ok",
                        "result": emptyDict
                    ]
                    switch id {
                    case .int(let i): responseDict["id"] = i
                    case .string(let s): responseDict["id"] = s
                    case .null: responseDict["id"] = NSNull()
                    }
                    for (k, v) in emptyDict {
                        if responseDict[k] == nil {
                            responseDict[k] = v
                        }
                    }
                    if let outData = try? JSONSerialization.data(withJSONObject: responseDict, options: [.sortedKeys]),
                       let str = String(data: outData, encoding: .utf8) {
                        return str
                    }
                }
                if let outData = try? JSONSerialization.data(withJSONObject: emptyDict, options: [.sortedKeys]),
                   let str = String(data: outData, encoding: .utf8) {
                    return str
                }
            }
            return "{\"jsonrpc\":\"2.0\",\"status\":\"ok\",\"focusedWindowID\":null,\"managedCount\":0,\"windows\":[]}"
        }

        let windows = wm.getAllManagedWindows()
        let focusedID = wm.currentFocusedWindowID
        let activeWorkspaces = wm.getAllActiveWorkspaces()
        let displayAreas = wm.getAllDisplayTilingAreas()
        let floatingWindowIDs = wm.getAllFloatingWindowIDs()

        var displayPayloads: [DisplayPayload] = []
        var activeWorkspacesDict: [String: UInt64] = [:]
        var treesDict: [String: TreeNodePayload] = [:]
        var tabGroupsList: [TabGroupPayload] = []

        let areas = displayAreas.isEmpty ? [0: CGRect(x: 0, y: 0, width: 1920, height: 1080)] : displayAreas
        for (did, area) in areas {
            let ws = activeWorkspaces[did] ?? 0
            activeWorkspacesDict[String(did)] = ws
            displayPayloads.append(DisplayPayload(
                id: did,
                activeWorkspaceID: ws,
                bounds: area,
                tilingArea: area
            ))

            let tree = wm.engine.tree(for: ws)
            if let root = tree.root {
                treesDict[String(ws)] = TreeNodePayload(node: root)
                tabGroupsList.append(contentsOf: collectTabGroups(from: root))
            }
        }

        let payloads = windows.map { w in
            let isTiled = w.decision.isTiled
            let isFloating = w.decision.isFloating || wm.engine.isFloating(windowID: w.id)
            let isFullscreen = wm.engine.tree(for: w.workspaceID).root?.findNode(for: w.id)?.isFullscreen ?? false
            let isTabbed = wm.engine.tree(for: w.workspaceID).isTabbed(windowID: w.id)
            let tabCount = wm.engine.tree(for: w.workspaceID).tabbedWindows(for: w.id)?.count ?? 1
            let activeIdx = wm.engine.tree(for: w.workspaceID).root?.findNode(for: w.id)?.activeTabIndex ?? 0

            return WindowStatePayload(
                id: w.id,
                owningPID: w.info.owningPID,
                ownerName: w.ownerName,
                title: w.info.title,
                workspaceID: w.workspaceID,
                displayID: w.displayID,
                isTiled: isTiled,
                isFocused: (w.id == focusedID),
                isFullscreen: isFullscreen,
                isFloating: isFloating,
                isTabbed: isTabbed,
                tabCount: tabCount,
                activeTabIndex: activeIdx,
                bounds: w.info.bounds
            )
        }

        let liveBorder = borderLiveStateProvider?() ?? BorderLiveStatePayload(
            active: cfg.borders.enabled && focusedID != nil,
            targetWID: focusedID,
            order: cfg.borders.order.rawValue,
            rimColor: cfg.borders.color,
            width: Double(cfg.borders.width),
            enabled: cfg.borders.enabled,
            color: cfg.borders.color,
            radius: Double(cfg.borders.radius),
            followSystemAXBorders: cfg.borders.followSystemAXBorders
        )

        let state = SystemStateResponse(
            jsonrpc: "2.0",
            id: id,
            status: "ok",
            focusedWindowID: focusedID,
            managedCount: payloads.count,
            displays: displayPayloads,
            activeWorkspaces: activeWorkspacesDict,
            trees: treesDict,
            tabGroups: tabGroupsList,
            floatingWindows: floatingWindowIDs,
            windows: payloads,
            bordersEnabled: cfg.borders.enabled,
            borderWidth: Double(cfg.borders.width),
            borderColor: cfg.borders.color,
            animationsEnabled: animsEnabled,
            motionPolicyState: motionPayload,
            compositor: compositorPayload,
            border: liveBorder
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let stateData = try? encoder.encode(state),
              let stateDict = (try? JSONSerialization.jsonObject(with: stateData)) as? [String: Any] else {
            return "{\"jsonrpc\":\"2.0\",\"status\":\"ok\",\"managedCount\":\(payloads.count)}"
        }

        if let id = id, id != .null {
            var responseDict: [String: Any] = [
                "jsonrpc": "2.0",
                "status": "ok",
                "result": stateDict
            ]
            switch id {
            case .int(let i): responseDict["id"] = i
            case .string(let s): responseDict["id"] = s
            case .null: responseDict["id"] = NSNull()
            }
            for (k, v) in stateDict {
                if responseDict[k] == nil {
                    responseDict[k] = v
                }
            }
            if let outData = try? JSONSerialization.data(withJSONObject: responseDict, options: [.sortedKeys]),
               let jsonStr = String(data: outData, encoding: .utf8) {
                return jsonStr
            }
        }

        if let outData = try? JSONSerialization.data(withJSONObject: stateDict, options: [.sortedKeys]),
           let jsonStr = String(data: outData, encoding: .utf8) {
            return jsonStr
        }

        return "{\"jsonrpc\":\"2.0\",\"status\":\"ok\",\"managedCount\":\(payloads.count)}"
    }
}

// MARK: - IPCSocketClient

/// Lightweight client for communicating with `IPCSocketServer` via UNIX domain socket.
public enum IPCSocketClient {
    /// Sends a raw command string to the OmniBlack daemon socket and returns the response string.
    public static func send(
        command: String,
        socketPath: String = IPCSocketServer.defaultSocketPath,
        timeoutSeconds: Double = 2.0
    ) throws -> String {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(fd) }

        var nosigpipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        var tv = timeval(tv_sec: Int(timeoutSeconds), tv_usec: Int32((timeoutSeconds.truncatingRemainder(dividingBy: 1.0)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)

        let pathBytes = socketPath.utf8CString
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            throw POSIXError(.ENAMETOOLONG)
        }

        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard connectResult == 0 else {
            let err = errno
            throw POSIXError(POSIXErrorCode(rawValue: err) ?? .ECONNREFUSED)
        }

        // Send command
        let payload = command.hasSuffix("\n") ? command : command + "\n"
        let count = payload.utf8.count
        try payload.utf8CString.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            var totalWritten = 0
            while totalWritten < count {
                let written = write(fd, base + totalWritten, count - totalWritten)
                if written <= 0 {
                    let err = errno
                    if err == EINTR { continue }
                    if err == EPIPE { break }
                    throw POSIXError(POSIXErrorCode(rawValue: err) ?? .EIO)
                }
                totalWritten += written
            }
        }

        // Read response
        var buffer = [UInt8](repeating: 0, count: 65536)
        let bytesRead = read(fd, &buffer, buffer.count - 1)
        guard bytesRead >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ETIMEDOUT)
        }
        return String(decoding: buffer.prefix(bytesRead), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
