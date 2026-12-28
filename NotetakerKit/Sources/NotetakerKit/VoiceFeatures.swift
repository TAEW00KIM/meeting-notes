import CoreML
import FluidAudio
import Foundation

/// 소리 하나에서 목소리 특징을 뽑는다. 기기 안에서만 돌고, 뽑은 값은 부른 쪽이 버리거나 `MyVoiceStore`에만 적는다.
final class VoiceFeatures: @unchecked Sendable {
    /// 모델이 바뀌면 전에 뽑은 특징과 견줄 수 없다
    static let model = "speaker-diarization-coreml@df2625ac"
    /// 이보다 짧은 말의 특징은 흔들린다
    static let clear = 1.5

    private let source: any AudioSampleSource
    private let cleanup: @Sendable () -> Void
    private let manager: OfflineDiarizerManager

    static func open(_ url: URL, usesGPU: Bool) async throws -> VoiceFeatures {
        let (source, _) = try AudioSourceFactory().makeDiskBackedSource(from: url, targetSampleRate: Int(VoiceFormat.sampleRate))
        do {
            return try await VoiceFeatures(source, usesGPU: usesGPU) { source.cleanup() }
        } catch {
            source.cleanup()
            throw error
        }
    }

    static func open(_ samples: [Float], usesGPU: Bool) async throws -> VoiceFeatures {
        try await VoiceFeatures(ArrayAudioSampleSource(samples: samples), usesGPU: usesGPU) {}
    }

    private init(_ source: any AudioSampleSource, usesGPU: Bool, cleanup: @escaping @Sendable () -> Void) async throws {
        var models: MLModelConfiguration?
        if !usesGPU {
            models = MLModelConfiguration()
            models?.computeUnits = .cpuAndNeuralEngine
        }
        let manager = OfflineDiarizerManager(config: OfflineDiarizerConfig())
        manager.initialize(models: try await OfflineDiarizerModels.load(from: OfflineDiarizerModels.defaultModelsDirectory(), configuration: models))
        (self.source, self.manager, self.cleanup) = (source, manager, cleanup)
    }

    deinit { cleanup() }

    /// 구간마다 하나. 길이를 1로 맞춘 값이다
    func vectors(_ spans: [Range<Double>]) async throws -> [[Float]] {
        guard !spans.isEmpty else { return [] }
        return try await manager.embedSpans(audioSource: source, spans: spans).map(Self.unit)
    }

    /// 여러 특징의 가운데
    static func center(_ all: [[Float]]) -> [Float] {
        unit(all.dropFirst().reduce(all.first ?? []) { zip($0, $1).map(+) })
    }

    static func unit(_ v: [Float]) -> [Float] {
        let length = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return length > 0 ? v.map { $0 / length } : v
    }
}
