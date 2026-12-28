import CoreML
import FluidAudio
import Foundation

/// 목소리 특징을 뽑아 비슷한 것끼리 묶는 예전 방식(pyannote Community-1을 CoreML로 바꾼 것). `VoiceTracker`가 안 될 때만 쓴다. 목소리 특징 모델은 `VoiceSplitter`도 쓴다.
/// 1초가 안 되는 말은 버리고, 시끄러우면 비슷한 두 목소리를 섞는다.
struct ClusteringSeparator: SpeakerSeparator {
    private let config: OfflineDiarizerConfig
    private let usesGPU: Bool

    init(usesGPU: Bool = true) {
        self.usesGPU = usesGPU
        var config = OfflineDiarizerConfig()
        // 낱말마다 한 사람을 골라야 하므로 겹친 구간도 한 사람에게 준다
        config.postProcessing.exclusiveSegments = true
        // 한 번에 돌리는 창 수. 16GB 맥에서 메모리를 덜 쓰게 줄인다(결과는 같다)
        config.segmentation.batchSize = 8
        self.config = config
    }

    static func prefetch() async {
        let folder = OfflineDiarizerModels.defaultModelsDirectory().appending(path: "speaker-diarization")
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try? await OfflineDiarizerManager().prepareModels()
    }

    func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn] {
        var models: MLModelConfiguration?
        if !usesGPU {
            models = MLModelConfiguration()
            models?.computeUnits = .cpuAndNeuralEngine
        }
        // 회의마다 새로 불러와, 끝나면 모델이 메모리에서 내려가게 한다
        let loaded = try await OfflineDiarizerModels.load(from: OfflineDiarizerModels.defaultModelsDirectory(), configuration: models)
        /// 목소리 특징은 한 번만 뽑고, 사람 수만 바꿔 가며 묶는다
        func manager(_ people: Int?) -> OfflineDiarizerManager {
            var config = config
            config.clustering.numSpeakers = people
            let manager = OfflineDiarizerManager(config: config)
            manager.initialize(models: loaded)
            return manager
        }
        let (source, seconds) = try AudioSourceFactory().makeDiskBackedSource(from: url, targetSampleRate: config.segmentation.sampleRate)
        defer { source.cleanup() }
        nonisolated(unsafe) let first = manager(people)
        var result: DiarizationResult
        do {
            let voices = try await first.prepare(audioSource: source, audioLoadingSeconds: seconds)
            result = try first.cluster(voices)
            // 한 사람이라고 나왔으면 둘로도 나눠 본다. 둘로 나온 것을 셋으로 더 나누면 두 사람이 갈리는 일이 많아 하지 않는다
            if people == nil, Set(result.segments.map(\.speakerId)).count == 1,
               let two = try? manager(2).cluster(voices), VoiceMerger.areDistinct(two) { result = two }
        } catch OfflineDiarizationError.noSpeechDetected {
            return []
        }
        let merges = people == nil ? [:] : VoiceMerger.merges(result.speakerDatabase ?? [:])
        // 먼저 말한 사람부터 1번
        var numbers: [String: Int] = [:]
        return result.segments.sorted { $0.startTimeSeconds < $1.startTimeSeconds }.map { segment in
            let voice = merges[segment.speakerId] ?? segment.speakerId
            let number = numbers[voice] ?? numbers.count + 1
            numbers[voice] = number
            return SpeakerTurn(speaker: number, start: Double(segment.startTimeSeconds), end: Double(segment.endTimeSeconds))
        }
    }
}
