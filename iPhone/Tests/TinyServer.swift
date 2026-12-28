import Foundation
import Network

/// 받은 요청을 세고 정해진 답을 주는 작은 서버
actor TinyServer {
    private var listener: NWListener?
    private(set) var hits = 0
    private var code = 200
    private var delay = 0.0

    func set(code: Int = 200, delay: Double = 0) { self.code = code; self.delay = delay }

    func start() async throws -> URL {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            Self.read(connection, Data()) { isProbe in Task { await self.answer(connection, isProbe) } }
        }
        return try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    continuation.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .global())
        }
    }

    func stop() { listener?.cancel() }

    /// 본문까지 다 받으면 부른다.
    private nonisolated static func read(_ connection: NWConnection, _ old: Data, _ done: @escaping @Sendable (_ isProbe: Bool) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
            let all = old + (data ?? Data())
            if let end = all.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: all[..<end.lowerBound], as: UTF8.self).lowercased()
                let length = head.split(separator: "\r\n").first { $0.hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
                if all.count - end.upperBound >= length { return done(head.hasPrefix("head ")) }
            }
            if !isComplete, error == nil { read(connection, all, done) }
        }
    }

    private func answer(_ connection: NWConnection, _ isProbe: Bool) async {
        if isProbe { return connection.send(content: Data("HTTP/1.1 404 No\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in connection.cancel() }) }
        hits += 1
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        connection.send(content: Data("HTTP/1.1 \(code) OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\nanswer".utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}
