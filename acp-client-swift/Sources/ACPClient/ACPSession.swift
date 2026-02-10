import Foundation

public final class ACPSession: @unchecked Sendable {
    public let id: String
    public private(set) var configOptions: [ConfigOption]
    public private(set) var models: [AIModel]
    public private(set) var modes: [AIMode]
    public private(set) var currentModelId: String?
    public private(set) var currentModeId: String?
    public private(set) var toolCalls: [ToolCall] = []
    public private(set) var lastStopReason: StopReason?

    private let client: ACPClient
    private var updateContinuation: AsyncStream<SessionUpdate>.Continuation?
    private var promptContinuation: CheckedContinuation<StopReason, Error>?

    init(
        id: String,
        client: ACPClient,
        configOptions: [ConfigOption],
        models: [AIModel] = [],
        modes: [AIMode] = [],
        currentModelId: String? = nil,
        currentModeId: String? = nil
    ) {
        self.id = id
        self.client = client
        self.configOptions = configOptions
        self.models = models
        self.modes = modes
        self.currentModelId = currentModelId
        self.currentModeId = currentModeId
    }

    // MARK: - Model & Mode (OpenCode)

    public func setModel(_ modelId: String) async throws {
        let params: JSONValue = .object([
            "sessionId": .string(id),
            "modelId": .string(modelId)
        ])
        _ = try await client.sendRequest(method: "session/set_model", params: params)
        self.currentModelId = modelId
    }

    public func setMode(_ modeId: String) async throws {
        let params: JSONValue = .object([
            "sessionId": .string(id),
            "modeId": .string(modeId)
        ])
        _ = try await client.sendRequest(method: "session/set_mode", params: params)
        self.currentModeId = modeId
    }

    // MARK: - Config Options (standard ACP)

    public func setConfig(_ configId: String, value: String) async throws {
        let params: JSONValue = .object([
            "sessionId": .string(id),
            "configId": .string(configId),
            "value": .string(value)
        ])
        let result = try await client.sendRequest(method: "session/set_config_option", params: params)
        if let options = result["configOptions"]?.arrayValue {
            self.configOptions = options.map { ConfigOption(from: $0) }
        }
    }

    // MARK: - Prompt (streaming)

    public func prompt(_ text: String) -> AsyncStream<SessionUpdate> {
        prompt([.text(text)])
    }

    public func prompt(_ content: [ContentBlock]) -> AsyncStream<SessionUpdate> {
        toolCalls = []
        lastStopReason = nil

        let (stream, continuation) = AsyncStream<SessionUpdate>.makeStream()
        self.updateContinuation = continuation

        client.setNotificationHandler { [weak self] method, params in
            self?.handleNotification(method: method, params: params)
        }

        client.setPermissionRequestHandler { [weak self] requestId, params in
            self?.handlePermissionRequest(requestId: requestId, params: params)
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                print("[ACP DEBUG] Sending session/prompt request...")
                let params: JSONValue = .object([
                    "sessionId": .string(id),
                    "prompt": .array(content.map { $0.toJSON() })
                ])
                let result = try await client.sendRequest(method: "session/prompt", params: params)
                let reason = StopReason(rawValue: result["stopReason"]?.stringValue ?? "end_turn") ?? .endTurn
                self.lastStopReason = reason
                print("[ACP DEBUG] session/prompt completed, stopReason=\(reason.rawValue)")
            } catch {
                print("[ACP DEBUG] session/prompt error: \(error)")
                if let acpError = error as? ACPError, case .cancelled = acpError {
                    self.lastStopReason = .cancelled
                }
            }
            guard self.updateContinuation != nil else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            self.updateContinuation?.finish()
            self.updateContinuation = nil
            self.client.setNotificationHandler { _, _ in }
            self.client.setPermissionRequestHandler { _, _ in }
        }

        return stream
    }

    // MARK: - Prompt (convenience, non-streaming)

    public func promptAndWait(_ text: String) async throws -> PromptResult {
        var fullText = ""
        var allToolCalls: [ToolCall] = []

        for await update in prompt(text) {
            switch update {
            case .text(let chunk):
                fullText += chunk
            case .toolCall(let tool):
                if !allToolCalls.contains(where: { $0.id == tool.id }) {
                    allToolCalls.append(tool)
                }
            default:
                break
            }
        }

        return PromptResult(
            text: fullText,
            toolCalls: allToolCalls,
            stopReason: lastStopReason ?? .endTurn
        )
    }

    // MARK: - Cancel

    public func cancel() {
        lastStopReason = .cancelled
        updateContinuation?.finish()
        updateContinuation = nil
        client.setNotificationHandler { _, _ in }
        client.setPermissionRequestHandler { _, _ in }

        Task {
            try? await client.sendNotification(
                method: "session/cancel",
                params: .object(["sessionId": .string(id)])
            )
        }
    }

    // MARK: - Tool Call Access

    public func toolCall(id toolCallId: String) -> ToolCall? {
        toolCalls.first { $0.id == toolCallId }
    }

    // MARK: - Notification Handling

    private func handleNotification(method: String, params: JSONValue?) {
        guard method == "session/update" else {
            print("[ACP DEBUG] Ignoring non-update notification: \(method)")
            return
        }
        guard let sessionId = params?["sessionId"]?.stringValue else {
            print("[ACP DEBUG] session/update missing sessionId")
            return
        }
        guard sessionId == self.id else {
            return
        }
        guard let update = params?["update"] else {
            print("[ACP DEBUG] session/update missing 'update' field")
            return
        }
        guard let updateType = update["sessionUpdate"]?.stringValue else {
            print("[ACP DEBUG] session/update missing 'sessionUpdate' type")
            return
        }

        print("[ACP DEBUG] Received update: \(updateType)")

        switch updateType {
        case "agent_message_chunk":
            if let text = update["content"]?["text"]?.stringValue {
                updateContinuation?.yield(.text(text))
            }

        case "thought_chunk":
            if let text = update["content"]?["text"]?.stringValue {
                updateContinuation?.yield(.thinking(text))
            }

        case "user_message_chunk":
            break

        case "tool_call":
            let tool = ToolCall(from: update)
            print("[ACP DEBUG] 🔧 Tool call received: id=\(tool.id) title=\"\(tool.title)\" kind=\(tool.kind.rawValue) status=\(tool.status.rawValue)")
            toolCalls.append(tool)
            updateContinuation?.yield(.toolCall(tool))

        case "tool_call_update":
            if let toolId = update["toolCallId"]?.stringValue,
               let existing = toolCalls.first(where: { $0.id == toolId }) {
                print("[ACP DEBUG] 🔧 Tool call update: id=\(toolId) title=\"\(existing.title)\" status=\(update["status"]?.stringValue ?? "unchanged")")
                existing.applyUpdate(from: update)
                updateContinuation?.yield(.toolCall(existing))
            } else {
                print("[ACP DEBUG] ⚠️ Tool call update for unknown id: \(update["toolCallId"]?.stringValue ?? "nil")")
            }

        case "plan":
            if let entries = update["entries"]?.arrayValue {
                print("[ACP DEBUG] 📋 Plan received with \(entries.count) entries")
                let plan = entries.map { PlanEntry(from: $0) }
                updateContinuation?.yield(.plan(plan))
            }

        case "config_options_update":
            if let options = update["configOptions"]?.arrayValue {
                print("[ACP DEBUG] ⚙️ Config update with \(options.count) options")
                self.configOptions = options.map { ConfigOption(from: $0) }
                updateContinuation?.yield(.configUpdate(self.configOptions))
            }

        default:
            print("[ACP DEBUG] Unknown update type: \(updateType)")
            break
        }
    }

    // MARK: - Permission Handling

    private func handlePermissionRequest(requestId: Int, params: JSONValue) {
        guard let sessionId = params["sessionId"]?.stringValue,
              sessionId == self.id else { return }

        let options = params["options"]?.arrayValue?.map { PermissionOption(from: $0) } ?? []
        let toolCallInfo = params["toolCall"]

        print("[ACP DEBUG] 🔐 Permission request: requestId=\(requestId) toolCallId=\(toolCallInfo?["toolCallId"]?.stringValue ?? "nil") options=\(options.map { $0.name })")

        let request = PermissionRequest(
            requestId: requestId,
            toolCallId: toolCallInfo?["toolCallId"]?.stringValue,
            options: options,
            client: client
        )

        updateContinuation?.yield(.permissionRequest(request))
    }
}

// MARK: - Permission Request

public final class PermissionRequest: @unchecked Sendable {
    public let toolCallId: String?
    public let options: [PermissionOption]

    private let requestId: Int
    private let client: ACPClient
    private var responded = false

    init(requestId: Int, toolCallId: String?, options: [PermissionOption], client: ACPClient) {
        self.requestId = requestId
        self.toolCallId = toolCallId
        self.options = options
        self.client = client
    }

    public func respond(optionId: String) async throws {
        guard !responded else { return }
        responded = true
        try await client.respondToRequest(
            id: requestId,
            result: .object([
                "outcome": .object([
                    "outcome": .string("selected"),
                    "optionId": .string(optionId)
                ])
            ])
        )
    }

    public func cancel() async throws {
        guard !responded else { return }
        responded = true
        try await client.respondToRequest(
            id: requestId,
            result: .object([
                "outcome": .object([
                    "outcome": .string("cancelled")
                ])
            ])
        )
    }
}
