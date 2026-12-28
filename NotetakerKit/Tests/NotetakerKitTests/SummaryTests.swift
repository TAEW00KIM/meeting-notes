import Foundation
import Testing
@testable import NotetakerKit

struct SummaryTests {
    let request = SummaryRequest(
        transcript: [
            Segment(id: 1, speaker: .me, start: 0, end: 2, text: "배포는 수요일로 정하겠습니다."),
            Segment(id: 2, speaker: .other, start: 3, end: 5, text: "쿼리는 제가 이번 주 금요일까지 고치겠습니다."),
            Segment(id: 3, speaker: .other, start: 6, end: 8, text: "문서는 정하린 님이 써 주세요.", raw: "문서는 정아린 님이 써 주세요."),
        ],
        memo: "", glossary: Glossary(text: "정하린"), date: .now
    )

    func checked(owner: String? = nil, due: String? = nil, sources: [Int] = [2]) -> MeetingSummary.Action? {
        let summary = MeetingSummary(title: "", overview: [], decisions: [], actions: [.init(text: "할 일", owner: owner, due: due, sources: sources)], topics: [], model: "")
        return SummaryChecker.check(summary, against: request).actions.first
    }

    @Test func 원문에_없는_담당과_기한은_비운다() {
        #expect(checked(owner: "홍길동")?.owner == nil)
        #expect(checked(due: "1월 5일까지")?.due == nil)
        // 다른 줄에 있는 말도 근거로 달지 않았으면 비운다
        #expect(checked(due: "이번 주 금요일까지", sources: [1])?.due == nil)
    }

    @Test func 원문에_있는_담당과_기한은_남긴다() {
        #expect(checked(owner: "화상 상대", due: "이번주 금요일까지")?.due == "이번주 금요일까지")
        #expect(checked(owner: "화상 상대")?.owner == "화상 상대")
        #expect(checked(owner: "정하린", sources: [3])?.owner == "정하린")
    }

    @Test(arguments: [
        ("이번 주 금요일까지", "제가 일본 주 금요일까지 끝내겠습니다", true),
        ("다음 주 금요일까지", "제가 이번 주 금요일까지 끝내겠습니다", false),
        ("이번 주 목요일까지", "제가 이번 주 금요일까지 끝내겠습니다", false),
        ("1월 15일까지", "1월 13일까지 하겠습니다", false),
        ("내일까지", "오늘까지 하겠습니다", false),
    ])
    func 기한은_잘못_받아쓴_것만_봐준다(phrase: String, text: String, expected: Bool) {
        #expect(SummaryChecker.isSaid(phrase, in: text) == expected)
    }

    @Test func 말한_쪽을_모르면_나와_상대를_담당으로_쓰지_않는다() {
        var unknown = request
        unknown.transcript = request.transcript.map { var s = $0; s.speaker = .unknown; return s }
        let summary = MeetingSummary(title: "", overview: [], decisions: [], actions: [.init(text: "할 일", owner: "나", sources: [2])], topics: [], model: "")
        #expect(SummaryChecker.check(summary, against: unknown).actions.first?.owner == nil)
    }

    @Test func 근거_번호가_없는_항목은_싣지_않는다() {
        #expect(checked(sources: [99]) == nil)
        #expect(checked(sources: [99, 2, 2])?.sources == [2])
        let summary = MeetingSummary(title: "", overview: [], decisions: [.init(text: "지어낸 결정", sources: [])], actions: [], topics: [.init(title: "빈 주제", points: [.init(text: "x", sources: [77])])], model: "")
        let result = SummaryChecker.check(summary, against: request)
        #expect(result.decisions.isEmpty && result.topics.isEmpty)
    }

    @Test func 저장된_모델이_예전_기본값이면_한_번만_지우고_직접_적은_것은_남긴다() throws {
        let name = UUID().uuidString, store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        store.set("my-own-model", forKey: "mine")
        GeminiProvider.forgetOldDefault(in: store, key: "mine")
        #expect(store.string(forKey: "mine") == "my-own-model")
        store.set("gemini-3.8-flash", forKey: "model")
        GeminiProvider.forgetOldDefault(in: store, key: "model")
        #expect(store.string(forKey: "model") == nil)
        store.set("gemini-3.8-flash", forKey: "model")
        GeminiProvider.forgetOldDefault(in: store, key: "model")
        #expect(store.string(forKey: "model") == "gemini-3.8-flash")
    }

    @Test func 요청에_글과_번호와_답의_모양이_들어간다() throws {
        let body = try GeminiProvider.body(for: request)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let config = try #require(json["generationConfig"] as? [String: Any])
        #expect(config["responseMimeType"] as? String == "application/json")
        #expect((config["responseJsonSchema"] as? [String: Any])?["required"] as? [String] == ["actions", "decisions", "overview", "title", "topics"])
        #expect(Prompt.meeting(request).contains("[2] 0:03 화상 상대: 쿼리는"))
        #expect(Prompt.meeting(request).contains("용어 목록(괄호는 읽는 소리): 정하린"))
    }

    @Test func 답을_읽고_생각_조각은_뺀다() throws {
        let inner = #"{"title":"제목","overview":[],"decisions":[],"actions":[{"text":"일","owner":null,"due":null,"sources":[1]}],"topics":[]}"#
        #expect(try GeminiProvider.parse(response(inner, thought: "고민")).actions.count == 1)
    }

    @Test func 끊기거나_막힌_답은_오류로_알린다() throws {
        #expect(throws: SummaryError.truncated) { try GeminiProvider.parse(response("{", reason: "MAX_TOKENS")) }
        #expect(throws: SummaryError.blocked("SAFETY")) { try GeminiProvider.parse(Data(#"{"promptFeedback":{"blockReason":"SAFETY"}}"#.utf8)) }
        #expect(throws: SummaryError.unreadable) { try GeminiProvider.parse(response("글")) }
        #expect(throws: SummaryError.unreadable) { try GeminiProvider.parse(Data("<html>".utf8)) }
    }

    @Test func 오류_코드를_나눈다() {
        // 잘못된 키로 실제 서버에서 받은 모양
        let badKey = Data(#"{"error":{"code":400,"message":"API key not valid.","status":"INVALID_ARGUMENT","details":[{"@type":"x","reason":"API_KEY_INVALID"},{"@type":"y","message":"m"}]}}"#.utf8)
        #expect(GeminiProvider.error(code: 400, body: badKey) == .badKey("API key not valid."))
        #expect(GeminiProvider.error(code: 429, body: Data()) == .busy(""))
        #expect(GeminiProvider.error(code: 503, body: Data()) == .busy(""))
        #expect(GeminiProvider.error(code: 404, body: Data(#"{"error":{"message":"no model"}}"#.utf8)) == .rejected(404, "no model"))
    }

    private func response(_ text: String, thought: String? = nil, reason: String = "STOP") throws -> Data {
        var parts: [[String: Any]] = [["text": text]]
        if let thought { parts.insert(["text": thought, "thought": true], at: 0) }
        return try JSONSerialization.data(withJSONObject: ["candidates": [["content": ["parts": parts], "finishReason": reason]]])
    }
}
