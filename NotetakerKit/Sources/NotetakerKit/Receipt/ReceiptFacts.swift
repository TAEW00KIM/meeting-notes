import Foundation

/// 영수증에 찍을 수 있는 값. 회의에서 알 수 없는 것은 nil이고, 그 줄은 찍지 않는다.
public struct ReceiptFacts: Sendable, Equatable {
    public struct Silence: Sendable, Equatable {
        var count: Int
        var seconds: Double
    }

    /// 내 마이크가 따로 녹음된 화상회의에서만 안다
    public struct Mine: Sendable, Equatable {
        var seconds: Double
        var habits: [ReceiptHabit: Int]?
        /// "짧게 말씀드리면"이라고 한 횟수와, 그 뒤로 이어진 말의 평균(초)
        var briefly: Int?
        var afterBriefly: Double?
        /// "제가 할게요"라고 한 횟수
        var promises: Int?
    }

    var startsAt: Date?
    var order: Int?
    var duration: Double
    /// 아래 셋은 뽑기 전에 사용자가 고친다. 고친 값은 영수증에만 쓰고 회의에는 적지 않는다
    public var people: Int
    public var decisions: Int?
    public var actions: Int?
    var silence: Silence?
    var talk: Double?
    var habits: [ReceiptHabit: Int]?
    public internal(set) var mine: Mine?
    /// 주변 소리가 커서 침묵과 말버릇을 세지 않았는지
    public internal(set) var isNoisy = false

    init(duration: Double, people: Int) {
        self.duration = duration
        self.people = people
    }

    /// - Parameters:
    ///   - tracks: 소리가 남아 있는 쪽
    ///   - all: 이번 주 몇 번째인지 셀 회의들
    init(meeting: Meeting, transcript: [Segment], summary: MeetingSummary?, sound: ReceiptSound, tracks: Set<Speaker>, all: [Meeting], now: Date = .now) {
        self.init(duration: meeting.duration, people: max(1, Set(transcript.map { meeting.names.label($0.speaker) ?? "" }).count))
        decisions = summary?.decisions.count
        actions = summary?.actions.count
        silence = sound.silence
        talk = sound.talk
        isNoisy = sound.isKnown && !sound.isClear
        // 내려받은 모델이 말버릇을 남기는지는 확인하지 않았다
        let counts = sound.isClear && [.gemini, .apple].contains(meeting.engine)
        if counts { habits = ReceiptHabit.count(in: transcript.map(\.text)) }
        // 가져온 파일의 시각은 파일을 만든 때라 회의한 때와 다를 수 있다
        guard meeting.importedFrom == nil else { return }
        startsAt = meeting.startedAt
        order = Self.order(of: meeting, in: all, now)
        let near = Set(transcript.map(\.speaker).filter { !$0.isRemote })
        guard duration >= 1, (meeting.people ?? meeting.attendees.people(isRemote: false) ?? 1) == 1, tracks.contains(.me), tracks.contains(where: \.isRemote), near == [.me], transcript.contains(where: \.speaker.isRemote), meeting.names.label(.me) == SpeakerNames.me else { return }
        let mine = Self.mine(transcript, counts: counts)
        if mine.seconds >= 1 { self.mine = mine }
    }

    public static func read(_ meeting: Meeting, in folder: MeetingStore.Folder, transcript: [Segment], summary: MeetingSummary?, all: [Meeting]) async -> ReceiptFacts {
        let recordings = folder.recordings
        return ReceiptFacts(meeting: meeting, transcript: transcript, summary: summary, sound: await .read(recordings.map(\.url)), tracks: Set(recordings.map(\.speaker)), all: all)
    }

    private static func order(of meeting: Meeting, in all: [Meeting], _ now: Date) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now), week.contains(meeting.startedAt) else { return nil }
        return 1 + all.count { $0.id != meeting.id && $0.importedFrom == nil && $0.startedAt >= week.start && $0.startedAt < meeting.startedAt }
    }

    private static func mine(_ transcript: [Segment], counts: Bool) -> Mine {
        let said = transcript.filter { $0.speaker == .me }
        var mine = Mine(seconds: said.reduce(0) { $0 + $1.end - $1.start })
        guard counts else { return mine }
        mine.habits = ReceiptHabit.count(in: said.map(\.text))
        mine.promises = ReceiptHabit.count(["제가", "할게요"], in: said.map(\.text))
        let phrase = ["짧게", "말씀드리면"]
        mine.briefly = ReceiptHabit.count(phrase, in: said.map(\.text))
        let starts = transcript.indices.filter { transcript[$0].speaker == .me && ReceiptHabit.count(phrase, in: [transcript[$0].text]) > 0 }
        let lengths = starts.map { start in
            var end = transcript[start].end
            for segment in transcript[(start + 1)...] {
                // 2초가 안 되는 "네"로는 말이 끊긴 것으로 보지 않는다. 한참 쉬었거나 같은 말을 또 꺼냈으면 끊는다
                if segment.speaker != .me { if segment.end - segment.start < 2 { continue } else { break } }
                guard segment.start - end < 5, ReceiptHabit.count(phrase, in: [segment.text]) == 0 else { break }
                end = max(end, segment.end)
            }
            return end - transcript[start].start
        }
        if !lengths.isEmpty { mine.afterBriefly = lengths.reduce(0, +) / Double(lengths.count) }
        return mine
    }
}
