import CoreML
import FluidAudio
import Foundation

/// 여러 목소리를 한꺼번에 따라가며 순간마다 누가 말하는지 가린다(NVIDIA Nemotron 3 Diarization을 CoreML로 바꾼 것). 여덟 명까지 나눈다.
struct VoiceTracker: SpeakerSeparator {
    /// 95MB. Neural Engine에서만 돌아, 아이폰에서 앱이 뒤에 있어도 된다. 190MB짜리는 공개된 회의 녹음(AMI)에서 더 낫지 않았다.
    static let config = Nemotron3Config.preset(named: "c128-split-w8a8")!
    /// 같은 소리를 이어서 몇 번 들려줄지. 처음에는 목소리를 익히느라 앞부분을 틀리므로 한 번 더 듣고 그 결과만 쓴다.
    private static let passes = 2

    /// 받아 둘 뿐 아니라 한 번 불러 본다. 새 판을 깐 뒤 처음 부를 때 기기가 Neural Engine에 맞게 바꾸느라 1분 가까이 걸린다(맥에서 48초, 다음부터 1초).
    static func prefetch() async throws { try await VoiceModels.shared.prepare(config) }

    func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn] {
        try await activity(in: url).turns(people: people, words: words)
    }

    private func activity(in url: URL) async throws -> VoiceActivity {
        // 회의마다 새로 불러와, 끝나면 모델이 메모리에서 내려가게 한다
        let diarizer = Nemotron3Diarizer(config: Self.config, models: try await VoiceModels.shared.load(Self.config))
        var result = VoiceActivity(), before = 0
        for pass in 1...Self.passes {
            let isLast = pass == Self.passes
            // 앞서 들은 만큼은 버린다. 한 칸은 160개다
            var skip = before / 160 - diarizer.streamedFrameCount
            func keep(_ chunks: [Nemotron3ChunkResult]) {
                guard isLast else { return }
                for chunk in chunks {
                    for frame in 0..<chunk.frameCount {
                        if skip > 0 { skip -= 1; continue }
                        result.add(chunk.probabilities[frame * chunk.numSpeakers..<(frame + 1) * chunk.numSpeakers])
                    }
                }
            }
            let decoder = try await AudioDecoder(url: url)
            var count = 0
            while let buffer = try decoder.next(), let channel = buffer.int16ChannelData?[0] {
                try Task.checkCancellation()
                count += Int(buffer.frameLength)
                diarizer.appendAudio(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)).map { Float($0) / 32768 })
                keep(try diarizer.processBufferedAudio())
            }
            if isLast {
                keep(try diarizer.finishStream())
            } else {
                // 다음 번의 첫 소리가 칸의 처음에 오게 채운다
                let rest = (160 - count % 160) % 160
                diarizer.appendAudio([Float](repeating: 0, count: rest))
                before += count + rest
            }
        }
        return result
    }
}

/// 0.02초마다 목소리마다 말하고 있을 확률
struct VoiceActivity {
    static let voices = 8
    static let step = 0.02
    /// 이보다 짧은 조각은 흔들림으로 보고 버린다
    static let shortest = 0.2

    private(set) var values: [Float] = []
    private var isOdd = false

    /// 0.01초 한 칸. 한 칸씩 걸러 담는다
    mutating func add(_ frame: ArraySlice<Float>) {
        if !isOdd { values += frame }
        isOdd.toggle()
    }

    /// - Parameter people: 정해 준 사람 수. 더 많이 들렸으면 많이 말한 사람부터 이만큼만 남긴다.
    /// - Parameter words: 받아쓴 낱말. 비어 있지 않으면 받아쓴 말이 거의 없는 목소리를 옆자리 사람으로 보고 뺀다.
    func turns(people: Int?, words: [TimedWord] = []) -> [SpeakerTurn] {
        let heard = (0..<values.count / Self.voices).map { loudest(at: $0, among: Array(0..<Self.voices)) }
        var written = [Bool](repeating: words.isEmpty, count: heard.count)
        for word in words {
            let first = max(0, Int(word.start / Self.step)), last = min(heard.count, Int(word.end / Self.step) + 1)
            if first < last { for frame in first..<last { written[frame] = true } }
        }
        var time = [Int](repeating: 0, count: Self.voices), alone = time, spoken = time
        for (frame, voice) in heard.enumerated() {
            guard let voice else { continue }
            time[voice] += 1
            // 겹친 자리의 낱말은 다른 사람의 말일 수 있어 혼자 말한 자리만 본다
            guard !(0..<Self.voices).contains(where: { $0 != voice && values[frame * Self.voices + $0] >= 0.25 }) else { continue }
            alone[voice] += 1
            if written[frame] { spoken[voice] += 1 }
        }
        let kept = Self.kept(time, share: zip(alone, spoken).map { $0 > 0 ? Double($1) / Double($0) : 1 }, people: people).sorted()
        guard !kept.isEmpty else { return [] }
        var turns: [SpeakerTurn] = []
        var current: (voice: Int, start: Int)?
        for frame in 0...heard.count {
            var voice = frame == heard.count ? nil : heard[frame]
            if let found = voice, !kept.contains(found) {
                // 뺀 목소리의 자리라도 받아쓴 말이 있으면 남은 사람 가운데 가장 그럴듯한 사람에게 준다
                voice = written[frame] ? loudest(at: frame, among: kept, least: 0) : nil
            }
            guard voice != current?.voice else { continue }
            if let current, Double(frame - current.start) * Self.step >= Self.shortest {
                turns.append(SpeakerTurn(speaker: current.voice, start: Double(current.start) * Self.step, end: Double(frame) * Self.step))
            }
            current = voice.map { ($0, frame) }
        }
        // 먼저 말한 사람부터 1번
        var numbers: [Int: Int] = [:]
        return turns.map { turn in
            var turn = turn
            let number = numbers[turn.speaker] ?? numbers.count + 1
            numbers[turn.speaker] = number
            turn.speaker = number
            return turn
        }
    }

    /// 겹쳐 말하면 더 또렷한 사람 하나를 고른다
    private func loudest(at frame: Int, among voices: [Int], least: Float = 0.5) -> Int? {
        let best = voices.max { values[frame * Self.voices + $0] < values[frame * Self.voices + $1] }
        return best.flatMap { values[frame * Self.voices + $0] >= least ? $0 : nil }
    }

    /// 회의하는 사람으로 볼 목소리.
    ///
    /// 받아쓰지 않은 옆자리 말은 뺀다. 혼자 말한 시간 가운데 받아쓴 낱말이 덮은 비율(`share`)이 옆자리는 대부분 0.15 안팎이고,
    /// 멀리 앉아 말의 80%가 빠진 참석자도 0.22였다(만든 대화를 Gemini로 받아쓴 것). 참석자를 지우는 것이 하나 더 세는 것보다 나빠 낮게 잡는다.
    /// 긴 회의에서 몇 초만 들린 목소리는 웃음소리나 지나가는 말일 때가 많아 뺀다.
    static func kept(_ time: [Int], share: [Double], people: Int?) -> [Int] {
        let all = time.reduce(0, +), isLong = { (voice: Int) in Double(time[voice]) * step >= 10 || time[voice] * 50 >= all }
        let best = time.indices.filter { time[$0] > 0 && isLong($0) }.map { share[$0] }.max() ?? 0
        let voices = time.indices.filter { time[$0] > 0 && share[$0] >= best * 0.2 }.sorted { time[$0] > time[$1] }
        if let people { return Array(voices.prefix(max(1, people))) }
        return voices.filter(isLong)
    }
}

/// 모델 파일. 받는 도중에 또 받기 시작하면 앞의 것이 지워지므로 한 번에 하나씩만 한다.
private actor VoiceModels {
    static let shared = VoiceModels()
    /// 받을 파일이 나중에 바뀌지 않게 커밋을 못 박는다
    private static let pinned: Void = { ModelRegistry.revisionOverrides["FluidInference/nemotron-3-diarization-coreml"] = "25a90f97f254428d4b30374b76af9c74fdee8327" }()
    private var last: Task<Void, Never>?
    private var isReady = false

    /// 앱을 켠 동안 한 번이면 된다
    func prepare(_ config: Nemotron3Config) async throws {
        guard !isReady else { return }
        _ = try await load(config)
    }

    func load(_ config: Nemotron3Config) async throws -> sending Nemotron3Models {
        _ = Self.pinned
        let previous = last
        let task = Task { () throws -> Box in
            await previous?.value
            return Box(models: try await Nemotron3Models.loadFromHuggingFace(config: config, computeUnits: .cpuAndNeuralEngine))
        }
        last = Task { _ = try? await task.value }
        let models = try await task.value.models
        isReady = true
        return models
    }

    private struct Box: @unchecked Sendable { let models: Nemotron3Models }
}
