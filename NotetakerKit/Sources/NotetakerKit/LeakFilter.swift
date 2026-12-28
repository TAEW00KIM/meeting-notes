import AVFoundation

/// 스피커로 회의를 들으면 상대 말이 마이크에도 작게 잡힌다. 글이 아니라 소리 크기로 그런 낱말을 찾는다.
///
/// 상대가 말하는 동안 마이크가 보통 얼마나 작게 따라 울리는지 먼저 재고, 그만큼밖에 안 들린 낱말을 뺀다.
/// 내가 상대와 동시에 말하면 새어 든 소리보다 훨씬 크므로 남는다. 이어폰이면 새어 든 소리가 없어 빠지는 말도 없다.
public struct LeakFilter: Sendable {
    private static let step = 0.05
    /// 새어 든 소리의 울림이 늦게 오는 만큼 앞을 함께 본다(0.25초)
    private static let reach = 5
    private static let margin = 6.0
    private static let speech = -45.0

    private let mic: [Double]
    private let system: [Double]
    /// 상대 소리에 비해 마이크에 들리는 크기(dB)
    private let gain: Double

    init?(mic: [Double], system: [Double]) {
        let count = min(mic.count, system.count)
        let differences = (0..<count).filter { system[$0] > Self.speech }.map { mic[$0] - system[$0] }.sorted()
        // 상대가 5초도 말하지 않았으면 재지 않는다
        guard differences.count >= Int(5 / Self.step) else { return nil }
        self.mic = mic
        self.system = system
        gain = differences[differences.count / 2]
    }

    /// 새어 든 것인지 잴 만큼 상대가 말하지 않았으면 nil
    public init?(mic: URL, system: URL) async throws {
        self.init(mic: try await Self.levels(mic), system: try await Self.levels(system))
    }

    public func removeLeaks(from words: [TimedWord]) -> [TimedWord] { words.filter { !isLeak($0) } }

    /// 새어 든 목소리로 갈린 사람을 뺀다. 그대로 두면 상대가 내 쪽 사람으로 한 번 더 세어진다.
    public func removeLeaks(from turns: [SpeakerTurn]) -> [SpeakerTurn] {
        let kept = turns.filter { share(of: $0) < 0.5 }
        // 거의 다 새어 든 사람이면 남은 조각도 그 사람의 말이 아니다
        let time = { (turns: [SpeakerTurn]) in turns.reduce(0) { $0 + $1.end - $1.start } }
        let all = Dictionary(grouping: turns, by: \.speaker).mapValues(time), left = Dictionary(grouping: kept, by: \.speaker).mapValues(time)
        return kept.filter { (left[$0.speaker] ?? 0) >= 0.3 * (all[$0.speaker] ?? 0) }
    }

    func isLeak(_ word: TimedWord) -> Bool {
        // 받아쓴 낱말의 시각에는 앞의 침묵이 들어 있어, 마이크에서 가장 큰 데를 본다
        guard let peak = frames(word.start, word.end).max(by: { mic[$0] < mic[$1] }) else { return false }
        return isLeak(at: peak)
    }

    private func frames(_ start: Double, _ end: Double) -> Range<Int> {
        let first = max(0, Int(start / Self.step)), last = min(mic.count, system.count, Int((end / Self.step).rounded(.up)))
        return first..<max(first, last)
    }

    private func isLeak(at frame: Int) -> Bool {
        guard let near = system[max(0, frame - Self.reach)...frame].max(), near > Self.speech else { return false }
        return mic[frame] < near + gain + Self.margin
    }

    /// 구간에서 새어 든 소리의 비율
    private func share(of turn: SpeakerTurn) -> Double {
        let frames = frames(turn.start, turn.end)
        return frames.isEmpty ? 0 : Double(frames.count(where: isLeak(at:))) / Double(frames.count)
    }

    /// Int16 샘플 제곱의 평균을 dB로
    static func decibels(_ power: Double) -> Double { 10 * log10(power / (32768 * 32768) + 1e-10) }

    /// 0.05초마다의 크기(dB)
    /// - Parameter lowCut: 저음을 자르고 잰다. 웅웅거리는 곳에서 말소리와 바닥 소음이 더 벌어진다.
    static func levels(_ url: URL, lowCut: Bool = false) async throws -> [Double] {
        try levels(lowCut: lowCut, from: try await AudioDecoder(url: url).next)
    }

    static func levels(lowCut: Bool, from next: () throws -> AVAudioPCMBuffer?) throws -> [Double] {
        let size = Int(VoiceFormat.sampleRate * step)
        var levels: [Double] = [], sum = 0.0, count = 0, filter = LowCut()
        while let buffer = try next(), let channel = buffer.int16ChannelData?[0] {
            // 영수증 창을 닫으면 긴 녹음을 끝까지 읽지 않는다
            try Task.checkCancellation()
            for sample in UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)) {
                let value = lowCut ? filter.next(Double(sample)) : Double(sample)
                sum += value * value
                count += 1
                if count == size {
                    levels.append(decibels(sum / Double(size)))
                    sum = 0
                    count = 0
                }
            }
        }
        return levels
    }
}
