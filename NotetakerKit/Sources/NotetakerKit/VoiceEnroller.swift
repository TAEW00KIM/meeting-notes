import Foundation

/// 내 목소리를 등록한다. 사용자가 등록하기를 눌렀을 때만 부른다. 들은 소리는 어디에도 적지 않는다.
public struct VoiceEnroller: Sendable {
    public enum Problem: LocalizedError, Equatable {
        case tooShort, mixed, different

        public var errorDescription: String? {
            switch self {
            case .tooShort: "말소리가 짧아 등록하지 못했습니다. 조금 더 길게 말해 주세요."
            case .mixed: "두 사람의 목소리가 섞인 것 같아 등록하지 않았습니다."
            case .different: "먼저 등록한 목소리와 많이 달라 등록하지 않았습니다. 다시 하려면 등록한 목소리를 지우고 새로 등록해 주세요."
            }
        }
    }

    /// 읽을 글. 15초쯤 걸린다
    public static let script = "안녕하세요. 지금부터 제 목소리를 등록하겠습니다. 이번 주에는 화요일과 목요일에 회의가 있고, 자료는 하루 전까지 정리해서 보내 드리겠습니다. 궁금한 점이 있으면 언제든지 편하게 말씀해 주세요."
    /// 이만큼은 말해야 한다(초)
    static let least = 6.0
    /// 한 번에 듣는 말의 길이. 더 들어도 나아지지 않는다
    static let most = 60.0
    /// 전에 등록한 목소리와 이보다 멀면 다른 사람으로 본다
    static let far = 0.5

    private let store: MyVoiceStore
    private let usesGPU: Bool

    public init(store: MyVoiceStore = .standard, usesGPU: Bool = true) {
        self.store = store
        self.usesGPU = usesGPU
    }

    /// 방금 읽은 소리로 등록한다(16kHz).
    public func enroll(reading samples: [Int16]) async throws {
        let levels = stride(from: 0, to: samples.count - Self.window, by: Self.window).map { start in
            LeakFilter.decibels(samples[start..<start + Self.window].reduce(0) { $0 + Double($1) * Double($1) } / Double(Self.window))
        }
        let turns = SpeechRegions.stretches(levels).map { SpeakerTurn(speaker: 1, start: $0.lowerBound, end: min($0.upperBound, Double(samples.count) / VoiceFormat.sampleRate)) }
        try Self.check(turns)
        try await add(turns, from: .reading, try await VoiceFeatures.open(samples.map { Float($0) / 32768 }, usesGPU: usesGPU))
    }

    /// 회의에서 "나"라고 고른 사람의 말로 등록한다.
    public func enroll(_ speaker: Speaker, of transcript: [Segment], in folder: MeetingStore.Folder) async throws {
        guard !speaker.isRemote, let recording = folder.recordings.first(where: { !$0.speaker.isRemote }) else { throw Problem.tooShort }
        let turns = Self.turns(speaker, transcript)
        try Self.check(turns)
        try await add(turns, from: .meeting, try await VoiceFeatures.open(recording.url, usesGPU: usesGPU))
    }

    /// 회의에서 이 사람이 등록할 만큼 말했는지
    public static func canEnroll(_ speaker: Speaker, of transcript: [Segment]) -> Bool { (try? check(turns(speaker, transcript))) != nil }

    private static func turns(_ speaker: Speaker, _ transcript: [Segment]) -> [SpeakerTurn] {
        transcript.filter { $0.speaker == speaker }.map { SpeakerTurn(speaker: 1, start: $0.start, end: $0.end) }
    }

    private static let window = Int(VoiceFormat.sampleRate * SpeechRegions.step)

    private static func check(_ turns: [SpeakerTurn]) throws {
        guard OwnerFinder.pieces(turns, most: most).reduce(0, { $0 + $1.end - $1.start }) >= least else { throw Problem.tooShort }
    }

    private func add(_ turns: [SpeakerTurn], from source: MyVoice.Source, _ features: VoiceFeatures) async throws {
        let pieces = OwnerFinder.pieces(turns, most: Self.most)
        let vectors = try await features.vectors(pieces.map { $0.start..<$0.end })
        guard VoiceSplitter.groups(pieces, Dictionary(uniqueKeysWithValues: vectors.enumerated().map { ($0.offset, $0.element) }), limit: nil).count == 1 else { throw Problem.mixed }
        let center = VoiceFeatures.center(vectors)
        if let known = store.load().center, VoiceMerger.distance(known, center) > Self.far { throw Problem.different }
        try store.add(MyVoice.Sample(source: source, date: .now, vector: center))
    }
}
