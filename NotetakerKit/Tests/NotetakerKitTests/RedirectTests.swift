import Foundation
import Network
import Testing
@testable import NotetakerKit

/// 서버가 다른 주소로 넘기라고 답해도 열쇠와 회의가 그쪽으로 가지 않는다.
struct RedirectTests {
    /// 받은 요청을 세고, 넘길 주소가 있으면 307로 넘기는 서버
    private final class Server: Sendable {
        actor Count { private(set) var value = 0; func add() { value += 1 } }
        let hits = Count()
        private let listener: NWListener

        init(sendTo place: URL? = nil) throws {
            listener = try NWListener(using: .tcp, on: .any)
            let hits = hits, head = place.map { "HTTP/1.1 307 Moved\r\nLocation: \($0.absoluteString)" } ?? "HTTP/1.1 200 OK"
            listener.newConnectionHandler = { connection in
                connection.start(queue: .global())
                connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { _, _, _, _ in
                    Task {
                        await hits.add()
                        connection.send(content: Data("\(head)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in connection.cancel() })
                    }
                }
            }
            listener.start(queue: .global())
        }

        func address() async throws -> URL {
            while listener.state != .ready { try await Task.sleep(for: .milliseconds(10)) }
            return URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/v1beta/")!
        }

        deinit { listener.cancel() }
    }

    private static let free = Meeting(title: "회의", staysLocal: false)

    @Test func 정리와_받아쓰기는_넘긴_주소로_가지_않는다() async throws {
        let far = try Server(), near = try Server(sendTo: try await far.address()), endpoint = try await near.address()
        let request = SummaryRequest(transcript: [Segment(id: 1, speaker: .me, start: 0, end: 1, text: "안녕하세요")], memo: "", glossary: Glossary(), date: .now)
        await #expect(throws: SummaryError.self) {
            try await Outbound.sending(Self.free) { try await GeminiProvider(key: "k", endpoint: endpoint, retryDelays: []).summarize(request) }
        }
        let folder = try TemporaryFolder(), writer = ChunkWriter(directory: folder.url, track: .mic)
        try writer.append((0..<16_000).map { Int16(8000 * sin(Double($0) * 0.1)) }, at: 0)
        writer.close()
        let sound = try #require(AudioChunk.list(in: folder.url).first?.url)
        await #expect(throws: GeminiRecognizer.Failure.self) {
            try await Outbound.sending(Self.free) { try await GeminiRecognizer(key: "k", endpoint: endpoint, retryDelays: []).transcribe(sound, speaker: .me, glossary: Glossary()) { _ in } }
        }
        #expect(await near.hits.value == 2)
        #expect(await far.hits.value == 0)
    }

    @Test func 정해_둔_서버가_아니면_키를_붙이지_않는다() {
        let engine = GeminiRecognizer(key: "k")
        #expect(engine.takesKey(URL(string: "https://generativelanguage.googleapis.com/upload/v1beta/files?upload_id=1")))
        for place in ["https://example.com/upload", "http://generativelanguage.googleapis.com/upload", "https://generativelanguage.googleapis.com:8443/upload"] {
            #expect(!engine.takesKey(URL(string: place)))
        }
    }
}
