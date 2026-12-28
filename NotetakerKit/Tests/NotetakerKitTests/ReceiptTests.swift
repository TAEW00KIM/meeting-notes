import Foundation
import Testing
@testable import NotetakerKit

/// 회의영수증: 실제로 센 값만 찍고, 모르는 줄은 뺀다.
struct ReceiptTests {
    private func levels(_ parts: [(seconds: Double, level: Double)]) -> [Double] {
        parts.flatMap { Array(repeating: $0.level, count: Int(($0.seconds / SpeechRegions.step).rounded())) }
    }

    private func said(_ speaker: Speaker, _ start: Double, _ end: Double, _ text: String) -> Segment { Segment(speaker: speaker, start: start, end: end, text: text) }

    private func facts(_ change: (inout ReceiptFacts) -> Void = { _ in }) -> ReceiptFacts {
        var facts = ReceiptFacts(duration: 4320, people: 6)
        facts.startsAt = Date(timeIntervalSince1970: 1_766_365_200)
        facts.order = 3
        facts.talk = 4120
        facts.silence = .init(count: 9, seconds: 200)
        facts.habits = [.ildan: 14, .geureonikka: 11, .yakgan: 9, .lastly: 3, .oneMore: 2]
        facts.actions = 4
        facts.decisions = 0
        change(&facts)
        return facts
    }

    private func text(_ lines: [ReceiptLine]) -> String { lines.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n") }

    // MARK: 말버릇

    @Test func 말버릇은_낱말로만_센다() {
        let count = ReceiptHabit.count(in: ["일단, 일단은 가시죠. 제일 단단한 것부터요. 일단락됐습니다.", "사실 그 사실을 몰랐고 사실상 끝났어요. 사실은요.", "그러니까요. 그니까 약간씩 약간", "마지막으로 하나만 더요. 하나만 주세요. 더 없나요?"])
        #expect(count == [.ildan: 2, .sasil: 1, .geureonikka: 2, .yakgan: 2, .lastly: 1, .oneMore: 1])
        #expect(ReceiptHabit.count(in: ["네, 좋습니다."]).isEmpty)
        // 문장이 끝난 뒤의 말과 잇지 않는다
        #expect(ReceiptHabit.count(in: ["그건 하나만. 더 없나요?"]).isEmpty)
    }

    // MARK: 소리

    @Test func 침묵은_삼초를_넘은_것만_앞뒤를_빼고_센다() {
        // 처음 10초와 마지막 20초는 회의가 아니다
        let track = levels([(10, -80), (20, -25), (4, -80), (10, -25), (2, -80), (10, -25), (6, -80), (5, -25), (20, -80)])
        let sound = ReceiptSound([track])
        #expect(sound.isClear)
        #expect(sound.silence?.count == 2)
        #expect(abs((sound.silence?.seconds ?? 0) - 10) < 0.3)
        #expect(abs((sound.talk ?? 0) - 47) < 1.2)
    }

    @Test func 상대가_말하는_동안은_침묵이_아니다() {
        let mic = levels([(10, -25), (10, -80), (10, -25)]), system = levels([(10, -100), (10, -25), (10, -100)])
        #expect(ReceiptSound([mic]).silence?.count == 1)
        #expect(ReceiptSound([mic, system]).silence?.count == 0)
    }

    @Test func 시끄러운_녹음에서는_침묵을_세지_않는다() {
        let sound = ReceiptSound([levels([(20, -22), (5, -40), (20, -22)])])
        #expect(!sound.isClear && sound.silence == nil && sound.talk == nil)
        // 한 갈래만 시끄러워도 믿지 않는다
        #expect(!ReceiptSound([levels([(20, -22), (5, -80)]), levels([(20, -22), (5, -40)])]).isClear)
        #expect(!ReceiptSound([]).isClear)
        // 바닥이 조용해도 말소리가 작으면 믿지 않는다. 아무 소리도 없는 갈래는 상관없다
        #expect(!ReceiptSound([levels([(20, -38), (5, -51)])]).isClear)
        #expect(ReceiptSound([levels([(20, -22), (5, -80)]), levels([(25, -100)])]).isClear)
        #expect(!ReceiptSound([levels([(25, -100)])]).isClear)
    }

    // MARK: 회의에서 모으기

    private func collect(_ meeting: Meeting, _ transcript: [Segment], summary: MeetingSummary? = nil, clear: Bool = true, tracks: Set<Speaker> = [.me], all: [Meeting] = [], now: Date = .now) -> ReceiptFacts {
        let sound = ReceiptSound([levels(clear ? [(20, -22), (5, -80), (20, -22)] : [(20, -22), (5, -40)])])
        return ReceiptFacts(meeting: meeting, transcript: transcript, summary: summary, sound: sound, tracks: tracks, all: all, now: now)
    }

    private func meeting(_ start: Date = .now, engine: SpeechEngine? = .gemini, importedFrom: String? = nil) -> Meeting {
        var meeting = Meeting(title: "비밀 회의", startedAt: start, duration: 60, status: .ready, importedFrom: importedFrom)
        meeting.engine = engine
        return meeting
    }

    @Test func 정리가_없으면_결론과_할_일을_모른다() {
        let talk = [said(.person(1), 0, 10, "일단 네"), said(.person(2), 11, 20, "네")]
        let none = collect(meeting(), talk)
        #expect(none.decisions == nil && none.actions == nil && none.people == 2)
        let empty = MeetingSummary(title: "", overview: [], decisions: [], actions: [], topics: [], model: "m")
        #expect(collect(meeting(), talk, summary: empty).decisions == 0)
    }

    @Test func 잘_들리지_않았거나_확인하지_않은_엔진이면_말버릇을_세지_않는다() {
        let talk = [said(.me, 0, 10, "일단 네")]
        #expect(collect(meeting(), talk).habits == [.ildan: 1])
        #expect(collect(meeting(engine: .apple), talk).habits == [.ildan: 1])
        #expect(collect(meeting(), talk, clear: false).habits == nil)
        #expect(collect(meeting(engine: .nano), talk).habits == nil)
        #expect(collect(meeting(engine: nil), talk).habits == nil)
    }

    @Test func 내_몫은_화상회의에서_나_혼자_마이크를_썼을_때만_있다() {
        let call = [said(.me, 0, 30, "짧게 말씀드리면 일단 그렇습니다"), said(.other, 31, 32, "네"), said(.me, 32, 60, "일단 제가 할게요"), said(.other, 61, 90, "일단 좋습니다")]
        let both: Set<Speaker> = [.me, .other]
        let mine = collect(meeting(), call, tracks: both).mine
        #expect(mine?.seconds == 58 && mine?.habits == [.ildan: 2] && mine?.briefly == 1 && mine?.promises == 1)
        // "네" 한마디로는 말이 끊기지 않는다
        #expect(mine?.afterBriefly == 60)
        #expect(collect(meeting(), call, tracks: [.me]).mine == nil)
        #expect(collect(meeting(importedFrom: "a.m4a"), call, tracks: both).mine == nil)
        #expect(collect(meeting(), [said(.me, 0, 9, "네")], tracks: both).mine == nil)
        #expect(collect(meeting(), call + [said(.person(2), 91, 95, "네")], tracks: both).mine == nil)
        var renamed = meeting()
        renamed.names = SpeakerNames([.me: "하린"])
        #expect(collect(renamed, call, tracks: both).mine == nil)
        // 내 마이크에 여럿이 말한 회의를 나누지 못했으면 내 말인지 알 수 없다
        var shared = meeting()
        shared.people = 2
        #expect(collect(shared, call, tracks: both).mine == nil)
        #expect(collect(meeting(), [said(.me, 0, 0.6, "네"), said(.other, 1, 30, "네")], tracks: both).mine == nil)
        // 한참 쉬었거나 같은 말을 또 하면 거기서 끊는다
        let paused = [said(.me, 0, 10, "짧게 말씀드리면 끝입니다"), said(.other, 11, 12, "네"), said(.me, 135, 140, "다음입니다"), said(.other, 141, 150, "네")]
        #expect(collect(meeting(), paused, tracks: both).mine?.afterBriefly == 10)
        let twice = [said(.me, 0, 10, "짧게 말씀드리면"), said(.me, 10, 30, "짧게 말씀드리면"), said(.other, 31, 40, "네")]
        #expect(collect(meeting(), twice, tracks: both).mine?.afterBriefly == 15)
        // 잘 들리지 않으면 말한 시간만 남긴다
        let noisy = collect(meeting(), call, clear: false, tracks: both).mine
        #expect(noisy?.seconds == 58 && noisy?.habits == nil && noisy?.briefly == nil)
    }

    @Test func 이번_주_몇_번째인지는_이번_주_녹음만_센다() throws {
        let now = try Date("2026-12-23T03:00:00Z", strategy: .iso8601)
        let monday = try Date("2026-12-21T12:00:00Z", strategy: .iso8601), sunday = monday.addingTimeInterval(-86_400)
        let all = [meeting(sunday), meeting(monday), meeting(monday.addingTimeInterval(3600), importedFrom: "a.m4a"), meeting(now)]
        #expect(collect(all[3], [said(.me, 0, 1, "네")], all: all, now: now).order == 2)
        #expect(collect(all[0], [said(.me, 0, 1, "네")], all: all, now: now).order == nil)
        let imported = collect(all[2], [said(.unknown, 0, 1, "네")], all: all, now: now)
        #expect(imported.order == nil && imported.startsAt == nil)
    }

    // MARK: 줄

    @Test func 회의방용은_정한_모양대로_찍힌다() {
        let text = text(facts().room())
        for line in ["번호 이번 주 세 번째", "인원 6명", "말 1:08:40", "침묵 9회 3:20", "\"마지막으로\" 3회", "일단 14회 무료", "할 일 4건 포장", "결론 0건 품절", "쓰신 시간 1:12:00", "합계 6명 x 1시간 12분", "7시간 12분", "적립 포인트 72점"] {
            #expect(text.contains(line), "\(line)")
        }
        #expect(!text.contains("예약") && !text.contains("거스름") && !text.contains("다음 회의"))
    }

    @Test func 모르는_줄은_빼고_영으로_채우지_않는다() {
        let text = text(facts { $0.talk = nil; $0.silence = nil; $0.habits = nil; $0.decisions = nil; $0.actions = nil; $0.order = nil; $0.startsAt = nil }.room())
        for word in ["품목", "침묵", "서비스", "결론", "할 일", "품절", "번호", "시각", " 0"] { #expect(!text.contains(word), "\(word)") }
        #expect(text.contains("7시간 12분"))
    }

    @Test func 세_명_이하면_말버릇을_빼고_고친_인원을_따른다() {
        #expect(!text(facts { $0.people = 3 }.room()).contains("일단"))
        #expect(!text(facts { $0.people = 3 }.room()).contains("마지막으로"))
        #expect(text(facts { $0.people = 4 }.room()).contains("일단"))
    }

    @Test func 결론이_있으면_품절이_아니다() {
        let text = text(facts { $0.decisions = 2 }.room())
        #expect(text.contains("결론 2건 정상 판매") && !text.contains("품절") && !text.contains("다시 찾아"))
    }

    @Test func 회의방용에는_이름과_제목과_내_몫이_없다() {
        var renamed = meeting()
        renamed.names = SpeakerNames([.other: "민석"])
        let made = collect(renamed, [said(.me, 0, 30, "일단 비밀 계획은"), said(.other, 31, 60, "네")], tracks: [.me, .other])
        let text = text(made.room())
        for word in ["비밀", "민석", "계획", "내 것", "내가"] { #expect(!text.contains(word), "\(word)") }
    }

    @Test func 본인_보관용은_내_말만_찍는다() {
        let mine = ReceiptFacts.Mine(seconds: 1880, habits: [.ildan: 9, .lastly: 2], briefly: 2, afterBriefly: 220, promises: 3)
        let text = text(facts { $0.mine = mine }.own() ?? [])
        for line in ["내가 말한 시간 31:20", "전체에서 44%", "\"짧게 말씀드리면\" 2회", "평균 3:40", "\"마지막으로\" 3회 중 내 것 2회", "\"일단\" 14회 중 내 것 9회", "\"제가 할게요\" 3회", "들어 준 시간 5명 x 31:20", "2시간 36분", "외상 커피 5잔"] {
            #expect(text.contains(line), "\(line)")
        }
        #expect(!text.contains("11회") && facts().own() == nil)
        #expect(!self.text(facts { $0.mine = mine; $0.people = 1 }.own() ?? []).contains("외상"))
    }

    @Test func 일분이_안_되는_회의도_영이_찍히지_않는다() {
        let text = text(ReceiptFacts(duration: 40, people: 2).room())
        #expect(text.contains("2명 x 40초") && text.contains("1분 20초") && !text.contains("포인트"))
        let unknown = self.text(ReceiptFacts(duration: 0, people: 2).room())
        #expect(!unknown.contains("0초") && !unknown.contains("쓰신") && !unknown.contains("합계"))
    }

    @MainActor @Test func 그림은_줄_높이만큼_길고_PNG로_나온다() throws {
        let paper = try #require(ReceiptPaper(facts().room(), seed: 1))
        #expect(paper.image.width == 960 && abs(Double(paper.image.height) / 3 - paper.height) < 1)
        #expect(paper.stops.count == facts().room().count && paper.stops.last == paper.height)
        let png = try #require(paper.picture())
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }
}
