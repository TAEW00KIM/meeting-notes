import Foundation
import NotetakerKit

/// 기기 안 받아쓰기의 모델을 쓸 수 없을 때, 시스템의 영어 문구 대신 무엇을 하면 되는지 알린다. 처음 켠 사람이 인터넷 없이 쓰면 여기에 걸린다.
nonisolated struct DeviceRecognizer: SpeechRecognizer {
    let inner: any SpeechRecognizer
    var engine: SpeechEngine { inner.engine }

    struct NoModel: LocalizedError {
        let reason: String
        var errorDescription: String? { "한국어 받아쓰기 모델을 아직 쓸 수 없습니다. 녹음은 그대로 있습니다. 인터넷에 연결한 뒤 \"다시 받아쓰기\"를 눌러 주세요. (\(reason))" }
    }

    func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
        do {
            return try await inner.transcribe(url, speaker: speaker, glossary: glossary, progress: progress)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TranscriptionError {
            throw error
        } catch let error as AudioError {
            throw error
        } catch {
            throw NoModel(reason: error.localizedDescription)
        }
    }
}
