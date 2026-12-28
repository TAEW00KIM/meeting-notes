import Foundation
import NotetakerKit

/// 부른 횟수를 세고, 풀어 줄 때까지 답하지 않는 정리
actor SlowSummary: SummaryProvider {
    private(set) var requests: [SummaryRequest] = []
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private let fails: Bool
    private let model: String

    init(fails: Bool = false, model: String = "가짜") { (self.fails, self.model) = (fails, model) }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func close() { isOpen = false }

    func summarize(_ request: SummaryRequest) async throws -> MeetingSummary {
        requests.append(request)
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
        if fails { throw SummaryError.truncated }
        // 진짜 모델처럼 요청에 적힌 이름으로 쓴다
        let names = request.transcript.map { request.names.label($0.speaker) ?? "" }
        return MeetingSummary(
            title: "새로 지은 제목", overview: [.init(text: names.joined(separator: "과 ") + "가 이야기함", sources: [1])], decisions: [],
            actions: zip(request.transcript, names).map { .init(text: "\($1)이 맡은 일", owner: $1, sources: [$0.id]) } + [.init(text: "늘 나오는 일", sources: [1])],
            topics: [], model: model
        )
    }
}

/// 어디로 보냈는지 적고, 풀어 줄 때까지 답하지 않는 받아쓰기
actor SlowEar {
    private(set) var used: [SpeechEngine] = []
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    /// 앞의 몇 번만 바로 답한다.
    func answer(_ count: Int) { free = count }
    private var free = 0

    func hear(_ engine: SpeechEngine) async {
        used.append(engine)
        if !isOpen, used.count > free { await withCheckedContinuation { waiting.append($0) } }
    }
}

nonisolated struct FakeRecognizer: SpeechRecognizer {
    let engine: SpeechEngine
    let ear: SlowEar

    func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
        await ear.hear(engine)
        return ([TimedWord(speaker.isRemote ? "건너편에서 한 말입니다." : "새로 받아쓴 글입니다.", start: 0, end: 2, speaker: speaker)], 2)
    }
}

/// 검색이 쓰는 날짜 글. 원래 것은 화면 코드(`Style.swift`)에 있어 여기서는 함께 만들지 않는다.
extension Date {
    var dayText: String { formatted(.dateTime.month().day().weekday()) }
}
