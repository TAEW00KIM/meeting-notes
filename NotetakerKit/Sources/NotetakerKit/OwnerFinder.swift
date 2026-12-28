import Foundation

/// 나뉜 사람 가운데 이 기기의 주인을 찾는다.
public protocol OwnerFinding: Sendable {
    /// - Parameter words: 사람을 나눈 낱말
    /// - Returns: 나. 한 사람의 말이 둘로 갈렸으면 둘 다. 확실하지 않으면 비어 있다
    func owner(of words: [TimedWord], in url: URL) async -> [Speaker]
}

/// 등록한 내 목소리와 가장 가까운 사람을 찾는다. 확실하지 않으면 화자 번호로 남긴다.
/// 견주려고 뽑은 다른 사람의 특징은 견준 뒤 버린다.
public struct OwnerFinder: OwnerFinding {
    /// 이보다 가까워야 나로 본다(코사인 거리). 여러 번 등록하면 가운데 값이 누구와도 가까워져서 더 좁게 본다.
    /// 시험 자료에서 나까지의 거리는 조용하면 0.14, 다른 마이크로 녹음한 회의에서는 0.36까지였고, 남까지의 거리는 0.29보다 가까운 적이 없었다.
    static func near(samples: Int) -> Double { samples > 1 ? 0.25 : 0.3 }
    /// 이보다 가까우면 나뉜 번호가 여럿이어도 모두 나다
    static let sure = 0.2
    /// 다음으로 가까운 사람과 이만큼은 벌어져야 한다
    static let margin = 0.1
    /// 이만큼도 말하지 않은 사람은 견주지 않는다(초)
    static let least = 5.0
    /// 사람마다 듣는 말의 길이
    static let most = 60.0

    private let store: MyVoiceStore
    private let usesGPU: Bool

    public init(store: MyVoiceStore = .standard, usesGPU: Bool = true) {
        self.store = store
        self.usesGPU = usesGPU
    }

    public func owner(of words: [TimedWord], in url: URL) async -> [Speaker] {
        let voice = store.load()
        // 꺼 두었거나 등록하지 않았으면 소리를 열지도 않는다
        guard voice.isOn, let mine = voice.center else { return [] }
        let voices = Self.voices(words)
        guard !voices.isEmpty, let features = try? await VoiceFeatures.open(url, usesGPU: usesGPU) else { return [] }
        var distances: [Speaker: Double] = [:]
        for (speaker, pieces) in voices {
            guard let vectors = try? await features.vectors(pieces.map { $0.start..<$0.end }) else { return [] }
            distances[speaker] = VoiceMerger.distance(mine, VoiceFeatures.center(vectors))
        }
        return Self.pick(distances, near: Self.near(samples: voice.samples.count))
    }

    static func pick(_ distances: [Speaker: Double], near: Double = 0.3) -> [Speaker] {
        let sorted = distances.sorted { $0.value < $1.value }
        guard let first = sorted.first, first.value < near else { return [] }
        let rest = { (from: Double, others: ArraySlice<(key: Speaker, value: Double)>) in others.first.map { $0.value - from > margin } ?? true }
        let same = max(1, sorted.prefix { $0.value < sure }.count)
        if rest(sorted[same - 1].value, sorted[same...]) { return sorted[..<same].map(\.key) }
        return rest(first.value, sorted[same...]) ? [first.key] : []
    }

    /// 견줄 만큼 말한 사람과 그 말
    static func voices(_ words: [TimedWord]) -> [Speaker: [SpeakerTurn]] {
        var turns: [Speaker: [SpeakerTurn]] = [:]
        var last: Speaker?
        for word in words where !word.speaker.isRemote {
            if last == word.speaker, let end = turns[word.speaker]?.last?.end, word.start - end < 0.6 {
                turns[word.speaker]![turns[word.speaker]!.count - 1].end = max(end, word.end)
            } else {
                turns[word.speaker, default: []].append(SpeakerTurn(speaker: 1, start: word.start, end: word.end))
            }
            last = word.speaker
        }
        return turns.mapValues { pieces($0, most: most) }.filter { $0.value.reduce(0) { $0 + $1.end - $1.start } >= least }
    }

    /// 긴 말부터 4초쯤으로 잘라 모은다.
    static func pieces(_ turns: [SpeakerTurn], most: Double) -> [SpeakerTurn] {
        var left = most
        return turns.filter { $0.end - $0.start >= VoiceFeatures.clear }.sorted { $0.end - $0.start > $1.end - $1.start }.flatMap(VoiceSplitter.pieces).filter {
            guard left > 0 else { return false }
            left -= $0.end - $0.start
            return true
        }
    }
}
