import Foundation
import NotetakerKit
import Testing
@testable import NotetakerPhone

/// 진짜 백그라운드 세션으로 보낸다. 앱이 멈춘 동안의 전송은 실제 아이폰에서만 볼 수 있다.
@Suite(.serialized) @MainActor
struct CourierTests {
    private let courier = BackgroundCourier.shared
    private let server = TinyServer()
    private let name = "시험-\(UUID().uuidString)"

    private func send(_ url: URL, _ name: String? = nil) async throws -> (Data, Int) {
        let name = name ?? self.name
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        return try await courier.send(request, name: name) {
            let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
            try Data(repeating: 7, count: 200_000).write(to: file)
            return file
        }
    }

    @Test func 답을_받아_두고_같은_요청은_다시_보내지_않는다() async throws {
        let url = try await server.start()
        let (data, code) = try await send(url)
        #expect(code == 200 && String(decoding: data, as: UTF8.self) == "answer")
        #expect(try await send(url).0 == data)
        #expect(await server.hits == 1)
        courier.forget(name)
        _ = try await send(url)
        #expect(await server.hits == 2)
        courier.forget(name)
        await server.stop()
    }

    @Test func 가고_있는_요청은_함께_기다린다() async throws {
        await server.set(delay: 1)
        let url = try await server.start()
        async let first = send(url)
        try await Task.sleep(for: .milliseconds(300))
        async let second = send(url)
        let codes = try await [first.1, second.1]
        #expect(codes == [200, 200])
        #expect(await server.hits == 1)
        courier.forget(name)
        await server.stop()
    }

    @Test func 서버에_닿지_않으면_기다리지_않고_알린다() async throws {
        let url = try await server.start()
        await server.stop()
        try await Task.sleep(for: .milliseconds(200))
        let start = ContinuousClock.now
        await #expect(throws: URLError.self) { try await send(url) }
        #expect(ContinuousClock.now - start < .seconds(20))
    }

    @Test func 답이_없으면_정한_시간_뒤에_그만둔다() async throws {
        await server.set(delay: 60)
        let url = try await server.start()
        BackgroundCourier.patience = 5
        defer { BackgroundCourier.patience = 300 }
        // 단위 시험의 앱은 앞에 떠 있어 active다
        await #expect(throws: URLError(.timedOut)) { try await send(url) }
        courier.forget(name)
        await server.stop()
    }

    @Test func 회의를_지우면_가던_전송을_거두고_늦은_답도_버린다() async throws {
        await server.set(delay: 2)
        let url = try await server.start()
        let answer = Task { try await send(url).1 }
        try await Task.sleep(for: .seconds(1))
        courier.forget(name)
        await #expect(throws: CancellationError.self) { try await answer.value }
        try await Task.sleep(for: .seconds(2))
        await server.set()
        #expect(try await send(url).1 == 200)
        #expect(await server.hits == 2)
        courier.forget(name)
        await server.stop()
    }

    @Test func 보내는_중에_이_아이폰에서만을_켜면_그_회의의_전송만_거둔다() async throws {
        await server.set(delay: 3)
        let url = try await server.start(), store = MeetingStore(root: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let held = Meeting(title: "가짜", status: .ready, staysLocal: false), other = UUID()
        _ = try store.create(held)
        let model = AppModel(store: store)
        let first = Task { try await send(url, held.id.uuidString + "-정리").1 }, second = Task { try await send(url, other.uuidString + "-정리").1 }
        for _ in 0..<100 where await server.hits < 2 { try await Task.sleep(for: .milliseconds(50)) }
        model.setStaysLocal(held.id, true)
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(try await second.value == 200)
        // 거둔 회의의 답은 늦게 와도 남기지 않는다. 남았으면 다시 보내지 않고 그 답을 쓴다
        try await Task.sleep(for: .seconds(1))
        await server.set()
        let before = await server.hits
        _ = try await send(url, held.id.uuidString + "-정리")
        #expect(await server.hits == before + 1)
        for id in [held.id, other] { courier.forget(id.uuidString) }
        Outbound.mark(held.id, staysLocal: false) {}
        try? FileManager.default.removeItem(at: store.root)
        await server.stop()
    }

    @Test func 실패한_답은_남기지_않는다() async throws {
        await server.set(code: 429)
        let url = try await server.start()
        #expect(try await send(url).1 == 429)
        await server.set(code: 200)
        #expect(try await send(url).1 == 200)
        #expect(await server.hits == 2)
        courier.forget(name)
        await server.stop()
    }
}
