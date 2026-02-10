import Foundation

public final class ACPClient: @unchecked Sendable {
    private let transport: Transport
    private let clientInfo: ClientInfo
    private let clientCapabilities: ClientCapabilities
    private let workingDirectory: URL?

    public private(set) var agentInfo: AgentInfo?
    public private(set) var agentCapabilities: AgentCapabilities?

    private var requestId: Int = 0
    private var pendingRequests: [Int: CheckedContinuation<JSONValue, Error>] = [:]
    private var notificationHandler: ((String, JSONValue?) -> Void)?
    private var pendingPermissionRequests: [Int: CheckedContinuation<JSONValue, Error>] = [:]
    private let lock = NSLock()

    public init(
        executable: String,
        arguments: [String] = ["acp"],
        environment: [String: String]? = nil,
        workingDirectory: URL? = nil,
        clientInfo: ClientInfo,
        capabilities: ClientCapabilities = .none
    ) {
        self.transport = StdioTransport(
            executable: executable,
            arguments: arguments,
            environment: environment,
            workingDirectory: workingDirectory
        )
        self.clientInfo = clientInfo
        self.clientCapabilities = capabilities
        self.workingDirectory = workingDirectory
    }

    public func start() async throws {
        var mutableTransport = transport
        mutableTransport.onData = { [weak self] data in
            self?.handleIncomingData(data)
        }
        try await transport.start()
        try await initialize()
    }

    public func stop() {
        transport.stop()
        lock.lock()
        let pending = pendingRequests
        pendingRequests.removeAll()
        lock.unlock()
        for (_, continuation) in pending {
            continuation.resume(throwing: ACPError.processNotRunning)
        }
    }

    public func newSession(mcpServers: [MCPServer] = []) async throws -> ACPSession {
        var params: [String: JSONValue] = [
            "mcpServers": .array(mcpServers.map { $0.toJSON() })
        ]
        if let cwd = workingDirectory {
            params["cwd"] = .string(cwd.path)
        }

        let result = try await sendRequest(method: "session/new", params: .object(params))
        guard let sessionId = result["sessionId"]?.stringValue else {
            throw ACPError.invalidResponse("Missing sessionId in session/new response")
        }

        let configOptions = result["configOptions"]?.arrayValue?.map { ConfigOption(from: $0) } ?? []

        var models: [AIModel] = []
        var currentModelId: String?
        if let modelsData = result["models"] {
            let available = modelsData["availableModels"]?.arrayValue ?? modelsData["available_models"]?.arrayValue ?? []
            models = available.map { AIModel(from: $0) }
            currentModelId = modelsData["currentModelId"]?.stringValue ?? modelsData["current_model_id"]?.stringValue
        }

        var modes: [AIMode] = []
        var currentModeId: String?
        if let modesData = result["modes"] {
            let available = modesData["availableModes"]?.arrayValue ?? modesData["available_modes"]?.arrayValue ?? []
            modes = available.map { AIMode(from: $0) }
            currentModeId = modesData["currentModeId"]?.stringValue ?? modesData["current_mode_id"]?.stringValue
        }

        return ACPSession(
            id: sessionId,
            client: self,
            configOptions: configOptions,
            models: models,
            modes: modes,
            currentModelId: currentModelId,
            currentModeId: currentModeId
        )
    }

    public func loadSession(id: String, mcpServers: [MCPServer] = []) async throws -> ACPSession {
        guard agentCapabilities?.loadSession == true else {
            throw ACPError.methodNotFound("session/load not supported by agent")
        }

        var params: [String: JSONValue] = ["sessionId": .string(id)]
        if let cwd = workingDirectory {
            params["cwd"] = .string(cwd.path)
        }
        if !mcpServers.isEmpty {
            params["mcpServers"] = .array(mcpServers.map { $0.toJSON() })
        }

        _ = try await sendRequest(method: "session/load", params: .object(params))

        return ACPSession(
            id: id,
            client: self,
            configOptions: []
        )
    }

    // MARK: - Internal

    func sendRequest(method: String, params: JSONValue?) async throws -> JSONValue {
        let id = nextRequestId()

        let request = JSONRPCRequest(id: id, method: method, params: params)
        let encoder = JSONEncoder()
        let data = try encoder.encode(request)

        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            pendingRequests[id] = continuation
            lock.unlock()

            Task { [weak self] in
                guard let self else {
                    continuation.resume(throwing: ACPError.processNotRunning)
                    return
                }
                do {
                    try await self.transport.send(data)
                } catch {
                    self.removePendingRequest(id: id)?.resume(throwing: error)
                }
            }
        }
    }

    func sendNotification(method: String, params: JSONValue?) async throws {
        let request = JSONRPCRequest(id: nil, method: method, params: params)
        let data = try JSONEncoder().encode(request)
        try await transport.send(data)
    }

    func respondToRequest(id: Int, result: JSONValue) async throws {
        let response: [String: JSONValue] = [
            "jsonrpc": .string("2.0"),
            "id": .int(id),
            "result": result
        ]
        let data = try JSONEncoder().encode(JSONValue.object(response))
        try await transport.send(data)
    }

    func setNotificationHandler(_ handler: @escaping (String, JSONValue?) -> Void) {
        self.notificationHandler = handler
    }

    func setPermissionRequestHandler(_ handler: @escaping (Int, JSONValue) -> Void) {
        self.incomingRequestHandler = handler
    }

    private var incomingRequestHandler: ((Int, JSONValue) -> Void)?

    // MARK: - Private

    private func initialize() async throws {
        let params: JSONValue = .object([
            "protocolVersion": .int(1),
            "clientInfo": clientInfo.toJSON(),
            "capabilities": clientCapabilities.toJSON()
        ])

        let result = try await sendRequest(method: "initialize", params: params)

        guard result["protocolVersion"] != nil else {
            throw ACPError.initializationFailed("Missing protocolVersion in response")
        }

        if let agentInfoJSON = result["agentInfo"] {
            self.agentInfo = AgentInfo(from: agentInfoJSON)
        }
        if let capsJSON = result["agentCapabilities"] {
            self.agentCapabilities = AgentCapabilities(from: capsJSON)
        }
    }

    private func nextRequestId() -> Int {
        lock.lock()
        defer { lock.unlock() }
        requestId += 1
        return requestId
    }

    private func removePendingRequest(id: Int) -> CheckedContinuation<JSONValue, Error>? {
        lock.lock()
        defer { lock.unlock() }
        return pendingRequests.removeValue(forKey: id)
    }

    private func handleIncomingData(_ data: Data) {
        // Try as incoming request from agent first (has id + method, e.g. request_permission).
        // Must be checked before response, because JSONRPCResponse will also decode
        // a request (all its non-id fields are optional) and silently drop it.
        if let raw = try? JSONDecoder().decode(IncomingRequest.self, from: data),
           raw.method != nil, raw.id != nil {
            print("[ACP DEBUG] Incoming request: method=\(raw.method!) id=\(raw.id!)")
            incomingRequestHandler?(raw.id!, raw.params ?? .null)
            return
        }

        // Try as response (has id + result/error, no method)
        if let response = try? JSONDecoder().decode(JSONRPCResponse.self, from: data) {
            if let id = response.id {
                lock.lock()
                let continuation = pendingRequests.removeValue(forKey: id)
                lock.unlock()

                if let error = response.error {
                    let acpError = mapRPCError(error)
                    continuation?.resume(throwing: acpError)
                } else {
                    continuation?.resume(returning: response.result ?? .null)
                }
                return
            }
        }

        // Try as notification (has method, no id)
        if let notification = try? JSONDecoder().decode(JSONRPCNotification.self, from: data) {
            notificationHandler?(notification.method, notification.params)
        }
    }

    private func mapRPCError(_ error: JSONRPCError) -> ACPError {
        switch error.code {
        case JSONRPCErrorCode.methodNotFound:
            return .methodNotFound(error.message)
        case JSONRPCErrorCode.invalidParams:
            return .invalidParams(error.message)
        case JSONRPCErrorCode.authenticationRequired:
            return .authenticationRequired
        case JSONRPCErrorCode.resourceNotFound:
            return .sessionNotFound
        default:
            return .rpcError(code: error.code, message: error.message)
        }
    }
}

private struct IncomingRequest: Decodable {
    let jsonrpc: String?
    let id: Int?
    let method: String?
    let params: JSONValue?
}
