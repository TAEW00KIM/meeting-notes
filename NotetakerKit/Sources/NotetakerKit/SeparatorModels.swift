import FluidAudio
import Foundation

public extension LocalSpeakerSeparator {
    /// 처음 한 번 받는 모델 파일이 모두 기기에 있는지. 받는 도중의 파일은 이름 끝에 .partial이 붙는다
    static var hasModels: Bool {
        let models = OfflineDiarizerModels.defaultModelsDirectory()
        return ["nemotron-3-diarization/split/\(VoiceTracker.config.modelFileName)/weights/weight.bin", "speaker-diarization/Embedding.mlmodelc/weights/weight.bin"]
            .allSatisfy { FileManager.default.fileExists(atPath: models.appending(path: $0).path) }
    }
}
