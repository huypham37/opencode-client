import XCTest
@testable import ACPClient

final class ACPClientLiveTests: XCTestCase {
    let executablePath = "/Users/mac/.opencode/bin/opencode"
    let projectDir = URL(fileURLWithPath: "/Users/mac/01-CodeSpace/Personal Lab/02-Experiment/01-Working-Experiment/mactex")

    func testInitializeAndNewSession() async throws {
        let client = ACPClient(
            executable: executablePath,
            arguments: ["acp"],
            workingDirectory: projectDir,
            clientInfo: ClientInfo(name: "ACPClientTest", version: "0.1.0"),
            capabilities: .readOnly
        )

        try await client.start()
        print("✓ Connected to agent: \(client.agentInfo?.name ?? "unknown") \(client.agentInfo?.version ?? "")")
        print("  Capabilities - loadSession: \(client.agentCapabilities?.loadSession ?? false)")

        let session = try await client.newSession()
        print("✓ Session created: \(session.id)")

        print("  Models (\(session.models.count)):")
        for m in session.models {
            let current = m.modelId == session.currentModelId ? " ← current" : ""
            print("    - \(m.name) (\(m.modelId))\(current)")
        }
        print("  Modes (\(session.modes.count)):")
        for m in session.modes {
            let current = m.id == session.currentModeId ? " ← current" : ""
            print("    - \(m.name) (\(m.id))\(current)")
        }

        if !session.configOptions.isEmpty {
            print("  Config options:")
            for option in session.configOptions {
                print("    [\(option.category?.rawValue ?? "?")] \(option.name)=\(option.currentValue)")
            }
        }

        client.stop()
        print("✓ Client stopped")
    }

    func testPromptStreaming() async throws {
        let client = ACPClient(
            executable: executablePath,
            arguments: ["acp"],
            workingDirectory: projectDir,
            clientInfo: ClientInfo(name: "ACPClientTest", version: "0.1.0"),
            capabilities: .readOnly
        )

        try await client.start()
        let session = try await client.newSession()
        print("Session: \(session.id)")

        print("\n--- Prompting: 'Say hello in 5 words or fewer' ---")
        var fullText = ""
        for await update in session.prompt("Say hello in 5 words or fewer. Do not use any tools.") {
            switch update {
            case .text(let chunk):
                print("TEXT: \(chunk)")
                fullText += chunk
            case .thinking(let chunk):
                print("THINK: \(chunk)")
            case .toolCall(let tool):
                print("TOOL: [\(tool.status)] \(tool.title)")
            case .plan(let entries):
                print("PLAN: \(entries.map { $0.content })")
            case .permissionRequest(let req):
                print("PERM: \(req.options.map { $0.name })")
                if let allow = req.options.first(where: { $0.kind == .allowOnce }) {
                    try await req.respond(optionId: allow.optionId)
                }
            case .configUpdate(let options):
                print("CONFIG: \(options.map { "\($0.id)=\($0.currentValue)" })")
            }
        }

        print("\n--- Result ---")
        print("Full text: \(fullText)")
        print("Stop reason: \(session.lastStopReason?.rawValue ?? "nil")")
        print("Tool calls: \(session.toolCalls.count)")

        client.stop()
    }
}
