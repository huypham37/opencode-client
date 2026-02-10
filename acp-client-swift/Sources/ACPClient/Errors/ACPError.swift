import Foundation

public enum ACPError: LocalizedError {
    case processNotRunning
    case initializationFailed(String)
    case authenticationRequired
    case sessionNotFound
    case invalidParams(String)
    case methodNotFound(String)
    case cancelled
    case rpcError(code: Int, message: String)
    case invalidResponse(String)
    case transportError(String)

    public var errorDescription: String? {
        switch self {
        case .processNotRunning:
            return "Agent process is not running"
        case .initializationFailed(let detail):
            return "Initialization failed: \(detail)"
        case .authenticationRequired:
            return "Authentication is required"
        case .sessionNotFound:
            return "Session not found"
        case .invalidParams(let detail):
            return "Invalid parameters: \(detail)"
        case .methodNotFound(let method):
            return "Method not found: \(method)"
        case .cancelled:
            return "Operation was cancelled"
        case .rpcError(let code, let message):
            return "RPC error \(code): \(message)"
        case .invalidResponse(let detail):
            return "Invalid response: \(detail)"
        case .transportError(let detail):
            return "Transport error: \(detail)"
        }
    }
}
