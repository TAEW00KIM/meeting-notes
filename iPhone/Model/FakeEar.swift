#if DEBUG
import NotetakerKit
import AVFoundation

/// 시뮬레이터에서 화면의 길을 볼 때 쓰는 가짜 기기 안 받아쓰기. 소리 길이만큼 정해진 말을 돌려준다.
nonisolated struct FakeEar: SpeechRecognizer {
    let engine = SpeechEngine.apple

    func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        try await Task.sleep(for: .seconds(1))
        let said = ["가짜로", "받아쓴", "첫", "문장입니다.", "행사", "날짜를", "정합니다."], step = duration / Double(said.count)
        return (said.enumerated().map { TimedWord(($0 == 0 ? "" : " ") + $1, start: Double($0) * step, end: Double($0 + 1) * step, speaker: speaker) }, duration)
    }
}
#endif
