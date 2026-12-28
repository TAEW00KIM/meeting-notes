import AVFoundation
import Speech

public enum TranscriptionError: LocalizedError {
    case unsupported

    public var errorDescription: String? {
        #if os(iOS)
        "이 아이폰에서는 기기 안 한국어 받아쓰기를 쓸 수 없습니다."
        #else
        "이 맥에서는 한국어 받아쓰기를 쓸 수 없습니다. macOS 26 이상과 Apple 칩이 필요합니다."
        #endif
    }
}

public enum SpeechModel {
    static let locale = Locale(identifier: "ko-KR")

    static func fileTranscriber() -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
    }

    static func liveTranscriber() -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
    }

    static func context(_ glossary: Glossary) -> AnalysisContext {
        let context = AnalysisContext()
        context.contextualStrings[.general] = glossary.hints
        return context
    }

    /// 한국어 모델이 없으면 내려받는다. 처음 쓰는 맥에서 한 번만 걸린다.
    public static func prepare() async throws {
        guard SpeechTranscriber.isAvailable, await SpeechTranscriber.supportedLocale(equivalentTo: locale) != nil else {
            throw TranscriptionError.unsupported
        }
        try await AssetInventory.assetInstallationRequest(supporting: [fileTranscriber()])?.downloadAndInstall()
    }
}

/// 받아쓴 낱말 하나와 그 시각
public struct TimedWord: Codable, Sendable, Equatable {
    /// 앞에 붙은 띄어쓰기까지 그대로
    public var text: String
    public var start: Double
    public var end: Double
    public var speaker: Speaker

    public init(_ text: String, start: Double, end: Double, speaker: Speaker) {
        self.text = text
        self.start = start
        self.end = end
        self.speaker = speaker
    }

    var endsSentence: Bool { text.trimmingCharacters(in: .whitespaces).last.map { ".?!".contains($0) } ?? false }

    static func list(_ attributed: AttributedString, range: CMTimeRange, speaker: Speaker) -> [TimedWord] {
        attributed.runs.map { run in
            let time = run.audioTimeRange ?? range
            return TimedWord(String(attributed[run.range].characters), start: time.start.seconds, end: time.end.seconds, speaker: speaker)
        }
    }
}

public enum FileTranscriber {
    /// 파일 하나를 받아쓴다.
    /// - Parameter progress: 0에서 1 사이
    public static func transcribe(
        _ url: URL, speaker: Speaker, glossary: Glossary = Glossary(), progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> (words: [TimedWord], duration: Double) {
        try await SpeechModel.prepare()
        let decoder = try await AudioDecoder(url: url)
        let transcriber = SpeechModel.fileTranscriber()
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.setContext(SpeechModel.context(glossary))
        let feed = AsyncThrowingStream<AnalyzerInput, any Error> { try decoder.next().map { AnalyzerInput(buffer: $0) } }

        async let analysis: Void = {
            if let end = try await analyzer.analyzeSequence(feed) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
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
