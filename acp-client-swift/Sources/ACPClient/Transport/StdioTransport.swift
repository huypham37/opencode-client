import Foundation

final class StdioTransport: Transport, @unchecked Sendable {
    private let executablePath: String
    private let arguments: [String]
    private let environment: [String: String]?
    private let workingDirectory: URL?
    private var process: Process?
    private var inputPipe: Pipe?
    private var outputPipe: Pipe?
    private var readThread: Thread?

    var onData: @Sendable (Data) -> Void = { _ in }

    init(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        workingDirectory: URL? = nil
    ) {
        self.executablePath = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
    }

    func start() async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        if let env = environment {
            var processEnv = ProcessInfo.processInfo.environment
            for (key, value) in env {
                processEnv[key] = value
            }
            process.environment = processEnv
        }

        if let cwd = workingDirectory {
            process.currentDirectoryURL = cwd
        }

        let inputPipe = Pipe()
        let outputPipe = Pipe()
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        let errorPipe = Pipe()
        process.standardError = errorPipe
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty, let text = String(data: data, encoding: .utf8) {
                print("[ACP STDERR] \(text)")
            }
        }

        self.process = process
        self.inputPipe = inputPipe
        self.outputPipe = outputPipe

        do {
            try process.run()
        } catch {
            throw ACPError.transportError("Failed to start process: \(error.localizedDescription)")
        }

        let handle = outputPipe.fileHandleForReading
        let thread = Thread { [weak self] in
            self?.readLoop(from: handle)
        }
        thread.name = "ACPClient.StdioTransport.readLoop"
        thread.qualityOfService = .userInitiated
        self.readThread = thread
        thread.start()
    }

    func stop() {
        readThread?.cancel()
        readThread = nil
        process?.terminate()
        process = nil
        inputPipe = nil
        outputPipe = nil
    }

    func send(_ data: Data) async throws {
        guard let inputPipe, process?.isRunning == true else {
            throw ACPError.processNotRunning
        }
        var payload = data
        payload.append(contentsOf: [UInt8(ascii: "\n")])
        inputPipe.fileHandleForWriting.write(payload)
    }

    private func readLoop(from handle: FileHandle) {
        var buffer = Data()
        let newline = UInt8(ascii: "\n")

        while !Thread.current.isCancelled {
            let chunk = handle.availableData
            if chunk.isEmpty { break }

            buffer.append(chunk)

            while let newlineIndex = buffer.firstIndex(of: newline) {
                let lineData = Data(buffer[buffer.startIndex..<newlineIndex])
                buffer = Data(buffer[buffer.index(after: newlineIndex)...])

                if !lineData.isEmpty {
                    onData(lineData)
                }
            }
        }
    }
}
