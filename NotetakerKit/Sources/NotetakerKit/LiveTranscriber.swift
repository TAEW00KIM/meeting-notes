import AVFoundation
import Speech

/// 녹음하는 동안 한 트랙을 받아써 화면에 보여 준다. 저장하는 글은 녹음이 끝난 뒤 파일에서 다시 만든다.
public final class LiveTranscriber: Sendable {
    public enum Event: Sendable {
        /// 아직 바뀔 수 있는 글
        case draft(Speaker, String)
        case final(Segment)
    }

    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let analyzer: SpeechAnalyzer
    private let task: Task<Void, any Error>

    public init(track: Track, glossary: Glossary, onEvent: @escaping @Sendable (Event) async -> Void) async throws {
        try await SpeechModel.prepare()
        let transcriber = SpeechModel.liveTranscriber()
        // 받아쓰기가 밀려도 녹음은 계속돼야 하므로, 밀린 소리는 오래된 것부터 버린다(파일에는 남아 있다)
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(600))
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.setContext(SpeechModel.context(glossary))
        try await analyzer.start(inputSequence: stream)
        self.input = input
        self.analyzer = analyzer
        let speaker = track.speaker
        let corrector = GlossaryCorrector(glossary)
        task = Task {
            for try await result in transcriber.results {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                guard result.isFinal else {
                    await onEvent(.draft(speaker, text))
                    continue
                }
                await onEvent(.draft(speaker, ""))
                for var segment in SegmentBuilder.segments(TimedWord.list(result.text, range: result.range, speaker: speaker)) {
                    segment.text = corrector.correct(segment.text).text
                    await onEvent(.final(segment))
                }
            }
        }
    }

    /// - Parameter offset: 회의 시작부터 몇 초 뒤의 소리인지
    public func feed(_ samples: [Int16], at offset: Double) {
        guard let buffer = VoiceFormat.buffer(samples) else { return }
        input.yield(AnalyzerInput(buffer: buffer, bufferStartTime: CMTime(seconds: offset, preferredTimescale: 16_000)))
    }

    /// 바로 그만둔다. 소리가 한 번도 들어가지 않으면 결과 스트림이 스스로 끝나지 않으므로 결과를 기다리지 않는다.
    public func cancel() async {
        input.finish()
        task.cancel()
        await analyzer.cancelAndFinishNow()
    }
}
