import Foundation

/// 녹음 트랙
public enum Track: String, Codable, Sendable, CaseIterable {
    case mic, system

    public var speaker: Speaker { self == .mic ? .me : .other }
}

public struct Segment: Codable, Sendable, Identifiable, Equatable {
    public var id: Int
    public var speaker: Speaker
    public var start: Double
    public var end: Double
    public var text: String
    /// 용어 교정으로 글이 바뀌었을 때만 남기는 교정 전 글
    public var raw: String?

    public init(id: Int = 0, speaker: Speaker, start: Double, end: Double, text: String, raw: String? = nil) {
        self.id = id
        self.speaker = speaker
        self.start = start
        self.end = end
        self.text = text
        self.raw = raw
    }
}

public struct Meeting: Codable, Sendable, Identifiable, Equatable {
    public enum Status: String, Codable, Sendable {
        case recording, waiting, transcribing, summarizing, ready
    }

    public var id: UUID
    public var title: String
    /// 사용자가 제목을 직접 고쳤으면 정리 결과의 제목으로 덮지 않는다.
    public var titleIsCustom: Bool
    public var startedAt: Date
    public var duration: Double
    public var status: Status
    /// 가져온 파일의 원래 이름. 녹음이면 nil
    public var importedFrom: String?
    public var wantsSummary: Bool
    /// 사람 수. nil이면 알아서 센다. `people`은 마이크(또는 가져온 파일), `remotePeople`은 맥에서 나온 소리에서 말하는 사람
    public var people: Int?
    public var remotePeople: Int?
    /// 이 맥에서만 받아쓰면 true. 녹음을 Google로 보내는 것은 false로 분명히 적힌 회의뿐이다.
    /// 이 칸이 없는 예전 회의는 사용자가 다시 받아쓰기에서 고르기 전까지 보내지 않는다.
    public var staysLocal: Bool?
    /// 지금 있는 글을 받아쓴 엔진. 이 칸이 생기기 전의 회의는 nil
    public var engine: SpeechEngine?
    /// 앱이 꺼지면 다시 켰을 때 이어 할 일. 처음 받아쓰는 중이거나 새 글을 이미 저장했으면 nil이고 `status`로 안다.
    public enum Unfinished: String, Codable, Sendable { case redo, summary }
    public var unfinished: Unfinished?
    /// 끝내지 못한 채 시작한 횟수. 끝나면 비운다.
    public var attempts: Int?
    /// 마지막으로 실패한 까닭. 화면에 그대로 보인다.
    public var problem: String?
    /// 회의록은 만들었지만 알려야 할 것
    public var notice: String?
    private var speakerNames: SpeakerNames?
    private var attendeeNames: Attendees?
    private var nameGuesses: [NameGuess]?

    /// Gemini로 받아쓰려 했지만 기기에서 받아쓴 회의
    public var missedCloud: Bool { staysLocal == false && status == .ready && engine != nil && engine != .gemini }

    public var names: SpeakerNames {
        get { speakerNames ?? SpeakerNames() }
        set { speakerNames = newValue }
    }

    /// 적어 둔 참석자. 적지 않은 회의와 예전 파일에는 이 칸이 없다
    public var attendees: Attendees {
        get { attendeeNames ?? Attendees() }
        set { attendeeNames = newValue.isEmpty ? nil : newValue }
    }

    /// 화자가 누구인지에 대한 추측. 정리(`MeetingSummary`)에 두지 않는다. 거기 두면 두 기기의 내용이 달라진 것으로 보여 아이폰에서 고친 것을 받지 않는다
    public var guesses: [NameGuess] {
        get { nameGuesses ?? [] }
        set { nameGuesses = newValue.isEmpty ? nil : newValue }
    }

    /// 적은 이름으로 본 사람 수. 사람 수를 직접 골랐으면 그것을 따른다. 가져온 파일에는 내가 있는지 알 수 없어 세지 않는다
    func namedPeople(isRemote: Bool) -> Int? { importedFrom != nil || (isRemote ? remotePeople : people) != nil ? nil : attendees.people(isRemote: isRemote) }

    public init(
        id: UUID = UUID(), title: String, titleIsCustom: Bool = false, startedAt: Date = .now, duration: Double = 0,
        status: Status = .waiting, importedFrom: String? = nil, wantsSummary: Bool = true, people: Int? = nil, remotePeople: Int? = nil, attendees: Attendees = Attendees(), staysLocal: Bool? = nil, problem: String? = nil
    ) {
        self.id = id
        self.title = title
        self.titleIsCustom = titleIsCustom
        self.startedAt = startedAt
        self.duration = duration
        self.status = status
        self.importedFrom = importedFrom
        self.wantsSummary = wantsSummary
        self.people = people
        self.remotePeople = remotePeople
        self.attendeeNames = attendees.isEmpty ? nil : attendees
        self.staysLocal = staysLocal
        self.problem = problem
    }
}

public struct MeetingSummary: Codable, Sendable, Equatable {
    public struct Point: Codable, Sendable, Equatable {
        public var text: String
        public var sources: [Int]

        public init(text: String, sources: [Int]) {
            self.text = text
            self.sources = sources
        }
    }

    public struct Action: Codable, Sendable, Equatable {
        public var text: String
        public var owner: String?
        public var due: String?
        public var sources: [Int]
        public var isDone: Bool

        public init(text: String, owner: String? = nil, due: String? = nil, sources: [Int], isDone: Bool = false) {
            self.text = text
            self.owner = owner
            self.due = due
            self.sources = sources
            self.isDone = isDone
        }
    }

    public struct Topic: Codable, Sendable, Equatable {
        public var title: String
        public var points: [Point]

        public init(title: String, points: [Point]) {
            self.title = title
            self.points = points
        }
    }

    public var title: String
    public var overview: [Point]
    public var decisions: [Point]
    public var actions: [Action]
    public var topics: [Topic]
    public var model: String
    public var createdAt: Date
    /// 모델이 함께 낸 이름 추측. 파일에는 적지 않고, 처리하는 쪽이 회의(`Meeting.guesses`)로 옮긴다
    var guesses: [NameGuess] = []

    private enum CodingKeys: String, CodingKey { case title, overview, decisions, actions, topics, model, createdAt }

    public init(
        title: String, overview: [Point], decisions: [Point], actions: [Action], topics: [Topic],
        model: String, createdAt: Date = .now
    ) {
        self.title = title
        self.overview = overview
        self.decisions = decisions
        self.actions = actions
        self.topics = topics
        self.model = model
        self.createdAt = createdAt
    }
}
