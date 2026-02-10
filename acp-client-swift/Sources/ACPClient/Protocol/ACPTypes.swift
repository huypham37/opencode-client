import Foundation

// MARK: - Client Info

public struct ClientInfo: Sendable {
    public let name: String
    public let title: String?
    public let version: String

    public init(name: String, title: String? = nil, version: String) {
        self.name = name
        self.title = title
        self.version = version
    }

    func toJSON() -> JSONValue {
        var dict: [String: JSONValue] = [
            "name": .string(name),
            "version": .string(version)
        ]
        if let title { dict["title"] = .string(title) }
        return .object(dict)
    }
}

// MARK: - Agent Info

public struct AgentInfo: Sendable {
    public let name: String
    public let title: String?
    public let version: String?

    init(from json: JSONValue) {
        self.name = json["name"]?.stringValue ?? "unknown"
        self.title = json["title"]?.stringValue
        self.version = json["version"]?.stringValue
    }
}

// MARK: - Capabilities

public struct ClientCapabilities: Sendable {
    public let fsReadTextFile: Bool
    public let fsWriteTextFile: Bool
    public let terminal: Bool
    public let meta: [String: Bool]

    public init(fsReadTextFile: Bool = false, fsWriteTextFile: Bool = false, terminal: Bool = false, meta: [String: Bool] = [:]) {
        self.fsReadTextFile = fsReadTextFile
        self.fsWriteTextFile = fsWriteTextFile
        self.terminal = terminal
        self.meta = meta
    }

    public static let none = ClientCapabilities()
    public static let readOnly = ClientCapabilities(fsReadTextFile: true)
    public static let readWrite = ClientCapabilities(fsReadTextFile: true, fsWriteTextFile: true)
    public static let full = ClientCapabilities(fsReadTextFile: true, fsWriteTextFile: true, terminal: true, meta: ["terminal_output": true, "terminal-auth": true])

    func toJSON() -> JSONValue {
        var dict: [String: JSONValue] = [
            "fs": .object([
                "readTextFile": .bool(fsReadTextFile),
                "writeTextFile": .bool(fsWriteTextFile)
            ]),
            "terminal": .bool(terminal)
        ]
        if !meta.isEmpty {
            dict["meta"] = .object(meta.mapValues { .bool($0) })
        }
        return .object(dict)
    }
}

public struct AgentCapabilities: Sendable {
    public let loadSession: Bool
    public let promptImage: Bool
    public let promptAudio: Bool
    public let promptEmbeddedContext: Bool
    public let mcpHttp: Bool
    public let mcpSse: Bool

    init(from json: JSONValue) {
        self.loadSession = json["loadSession"]?.boolValue ?? false
        let prompt = json["promptCapabilities"]
        self.promptImage = prompt?["image"]?.boolValue ?? false
        self.promptAudio = prompt?["audio"]?.boolValue ?? false
        self.promptEmbeddedContext = prompt?["embeddedContext"]?.boolValue ?? false
        let mcp = json["mcpCapabilities"]
        self.mcpHttp = mcp?["http"]?.boolValue ?? false
        self.mcpSse = mcp?["sse"]?.boolValue ?? false
    }
}

// MARK: - Config Options

public struct ConfigOption: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?
    public let category: ConfigOptionCategory?
    public let type: String
    public var currentValue: String
    public let options: [ConfigOptionValue]

    init(from json: JSONValue) {
        self.id = json["id"]?.stringValue ?? ""
        self.name = json["name"]?.stringValue ?? ""
        self.description = json["description"]?.stringValue
        self.category = ConfigOptionCategory(rawValue: json["category"]?.stringValue ?? "")
        self.type = json["type"]?.stringValue ?? "select"
        self.currentValue = json["currentValue"]?.stringValue ?? ""
        self.options = json["options"]?.arrayValue?.map { ConfigOptionValue(from: $0) } ?? []
    }
}

public enum ConfigOptionCategory: String, Sendable {
    case mode
    case model
    case thoughtLevel = "thought_level"
}

public struct ConfigOptionValue: Sendable, Identifiable {
    public var id: String { value }
    public let value: String
    public let name: String
    public let description: String?

    init(from json: JSONValue) {
        self.value = json["value"]?.stringValue ?? ""
        self.name = json["name"]?.stringValue ?? ""
        self.description = json["description"]?.stringValue
    }
}

// MARK: - AI Model (OpenCode-specific)

public struct AIModel: Sendable, Identifiable {
    public var id: String { modelId }
    public let modelId: String
    public let name: String

    init(from json: JSONValue) {
        self.modelId = json["modelId"]?.stringValue ?? json["model_id"]?.stringValue ?? ""
        self.name = json["name"]?.stringValue ?? self.modelId
    }
}

// MARK: - AI Mode (OpenCode-specific)

public struct AIMode: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?

    init(from json: JSONValue) {
        self.id = json["id"]?.stringValue ?? ""
        self.name = json["name"]?.stringValue ?? ""
        self.description = json["description"]?.stringValue
    }
}

// MARK: - Content Blocks

public enum ContentBlock: Sendable {
    case text(String)
    case image(data: String, mimeType: String)
    case resource(uri: String, mimeType: String?, text: String)
    case resourceLink(uri: String)

    func toJSON() -> JSONValue {
        switch self {
        case .text(let text):
            return .object(["type": .string("text"), "text": .string(text)])
        case .image(let data, let mimeType):
            return .object(["type": .string("image"), "data": .string(data), "mimeType": .string(mimeType)])
        case .resource(let uri, let mimeType, let text):
            var resource: [String: JSONValue] = [
                "uri": .string(uri),
                "text": .string(text)
            ]
            if let mimeType { resource["mimeType"] = .string(mimeType) }
            return .object(["type": .string("resource"), "resource": .object(resource)])
        case .resourceLink(let uri):
            return .object(["type": .string("resource_link"), "uri": .string(uri)])
        }
    }
}

// MARK: - Tool Call

public enum ToolKind: String, Sendable {
    case read
    case write
    case other
}

public enum ToolCallStatus: String, Sendable {
    case pending
    case inProgress = "in_progress"
    case completed
    case failed
    case cancelled
}

public struct FileDiff: Sendable {
    public let path: String
    public let oldText: String?
    public let newText: String
}

public struct FileLocation: Sendable {
    public let path: String
    public let line: Int?
}

public final class ToolCall: @unchecked Sendable, Identifiable {
    public let id: String
    public private(set) var title: String
    public private(set) var kind: ToolKind
    public private(set) var status: ToolCallStatus
    public private(set) var rawInput: JSONValue?
    public private(set) var rawOutput: JSONValue?
    public private(set) var diffs: [FileDiff]
    public private(set) var locations: [FileLocation]
    public private(set) var textContent: String

    init(from json: JSONValue) {
        self.id = json["toolCallId"]?.stringValue ?? UUID().uuidString
        self.title = json["title"]?.stringValue ?? ""
        self.kind = ToolKind(rawValue: json["kind"]?.stringValue ?? "other") ?? .other
        self.status = ToolCallStatus(rawValue: json["status"]?.stringValue ?? "pending") ?? .pending
        self.rawInput = json["rawInput"]
        self.rawOutput = json["rawOutput"]
        self.diffs = Self.parseDiffs(from: json["content"])
        self.locations = Self.parseLocations(from: json["locations"])
        self.textContent = Self.parseText(from: json["content"])
    }

    func applyUpdate(from json: JSONValue) {
        if let title = json["title"]?.stringValue { self.title = title }
        if let kind = json["kind"]?.stringValue { self.kind = ToolKind(rawValue: kind) ?? self.kind }
        if let status = json["status"]?.stringValue { self.status = ToolCallStatus(rawValue: status) ?? self.status }
        if let input = json["rawInput"] { self.rawInput = input }
        if let output = json["rawOutput"] { self.rawOutput = output }
        if let content = json["content"] {
            self.diffs.append(contentsOf: Self.parseDiffs(from: content))
            let newText = Self.parseText(from: content)
            if !newText.isEmpty { self.textContent += newText }
        }
        if let locations = json["locations"] {
            self.locations.append(contentsOf: Self.parseLocations(from: locations))
        }
    }

    private static func parseDiffs(from content: JSONValue?) -> [FileDiff] {
        guard let items = content?.arrayValue else { return [] }
        return items.compactMap { item in
            guard item["type"]?.stringValue == "diff",
                  let path = item["path"]?.stringValue,
                  let newText = item["newText"]?.stringValue else { return nil }
            return FileDiff(path: path, oldText: item["oldText"]?.stringValue, newText: newText)
        }
    }

    private static func parseLocations(from locations: JSONValue?) -> [FileLocation] {
        guard let items = locations?.arrayValue else { return [] }
        return items.compactMap { item in
            guard let path = item["path"]?.stringValue else { return nil }
            return FileLocation(path: path, line: item["line"]?.intValue)
        }
    }

    private static func parseText(from content: JSONValue?) -> String {
        guard let items = content?.arrayValue else { return "" }
        return items.compactMap { item -> String? in
            guard item["type"]?.stringValue == "content" else { return nil }
            return item["content"]?["text"]?.stringValue
        }.joined()
    }
}

// MARK: - Plan

public struct PlanEntry: Sendable {
    public let content: String
    public let priority: String?
    public let status: String

    init(from json: JSONValue) {
        self.content = json["content"]?.stringValue ?? ""
        self.priority = json["priority"]?.stringValue
        self.status = json["status"]?.stringValue ?? "pending"
    }
}

// MARK: - Permission

public enum PermissionOptionKind: String, Sendable {
    case allowOnce = "allow_once"
    case allowAlways = "allow_always"
    case rejectOnce = "reject_once"
    case rejectAlways = "reject_always"
}

public struct PermissionOption: Sendable, Identifiable {
    public var id: String { optionId }
    public let optionId: String
    public let name: String
    public let kind: PermissionOptionKind

    init(from json: JSONValue) {
        self.optionId = json["optionId"]?.stringValue ?? ""
        self.name = json["name"]?.stringValue ?? ""
        self.kind = PermissionOptionKind(rawValue: json["kind"]?.stringValue ?? "") ?? .allowOnce
    }
}

// MARK: - Stop Reason

public enum StopReason: String, Sendable {
    case endTurn = "end_turn"
    case maxTokens = "max_tokens"
    case maxTurnRequests = "max_turn_requests"
    case refusal
    case cancelled
}

// MARK: - Session Update

public enum SessionUpdate: Sendable {
    case text(String)
    case thinking(String)
    case toolCall(ToolCall)
    case plan([PlanEntry])
    case permissionRequest(PermissionRequest)
    case configUpdate([ConfigOption])
}

// MARK: - Prompt Result

public struct PromptResult: Sendable {
    public let text: String
    public let toolCalls: [ToolCall]
    public let stopReason: StopReason
}

// MARK: - MCP Server

public struct MCPServer: Sendable {
    public let name: String
    public let command: String
    public let args: [String]
    public let env: [String: String]

    public init(name: String, command: String, args: [String] = [], env: [String: String] = [:]) {
        self.name = name
        self.command = command
        self.args = args
        self.env = env
    }

    func toJSON() -> JSONValue {
        let envArray: [JSONValue] = env.map { key, value in
            .object(["name": .string(key), "value": .string(value)])
        }
        return .object([
            "name": .string(name),
            "command": .string(command),
            "args": .array(args.map { .string($0) }),
            "env": .array(envArray)
        ])
    }
}
