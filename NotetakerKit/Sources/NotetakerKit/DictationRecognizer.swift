import AVFoundation
import Speech

/// `SpeechTranscriber`를 쓸 수 없는 기기에서 대신 쓰는 기기 안 받아쓰기. 키보드 받아쓰기와 같은 모델이다.
public struct DictationRecognizer: SpeechRecognizer {
    public let engine = SpeechEngine.apple
    public init() {}

    public func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
        guard try await AudioDecoder.hasSound(url) else { return ([], 0) }
        guard await DictationTranscriber.supportedLocale(equivalentTo: SpeechModel.locale) != nil else { throw TranscriptionError.unsupported }
        let transcriber = DictationTranscriber(locale: SpeechModel.locale, preset: .timeIndexedLongDictation)
        try await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
        let decoder = try await AudioDecoder(url: url)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let feed = AsyncThrowingStream<AnalyzerInput, any Error> { try decoder.next().map { AnalyzerInput(buffer: $0) } }
        async let analysis: Void = {
            if let end = try await analyzer.analyzeSequence(feed) { try await analyzer.finalizeAndFinish(through: end) } else { await analyzer.cancelAndFinishNow() }
        }()
        var words: [TimedWord] = []
        for try await result in transcriber.results {
            words += TimedWord.list(result.text, range: result.range, speaker: speaker)
            if decoder.duration > 0 { progress(min(1, result.range.end.seconds / decoder.duration)) }
        }
        try await analysis
        return (words, decoder.duration)
    }
}
