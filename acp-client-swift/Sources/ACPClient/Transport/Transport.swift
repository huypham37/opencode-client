import Foundation

protocol Transport: Sendable {
    func start() async throws
    func stop()
    func send(_ data: Data) async throws
    var onData: @Sendable (Data) -> Void { get set }
}
