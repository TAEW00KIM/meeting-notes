import FluidAudio
import Foundation

/// 내려받은 모델로 파일을 받아쓴다.
public enum NanoTranscriber {
    public struct NotReady: LocalizedError {
        public var errorDescription: String? { "받아쓰기 모델을 아직 내려받지 않았습니다." }
    }

    public static func transcribe(_ url: URL, speaker: Speaker, folder: URL? = nil, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> (words: [TimedWord], duration: Double) {
        let folder = folder ?? NanoModel.folder
        guard FileManager.default.fileExists(atPath: folder.path) else { throw NotReady() }
        let levels = try await LeakFilter.levels(url)
        let chunks = SpeechRegions.chunks(levels), threshold = SpeechRegions.threshold(levels)
        let reader = SampleReader(try await AudioDecoder(url: url))
        // 회의마다 새로 불러와, 끝나면 메모리에서 내려가게 한다
        let models = try await CoherePipeline.loadModels(encoderDir: folder, decoderDir: folder, vocabDir: folder, model: .transcribe2Nano)
        let pipeline = CoherePipeline()
        var words: [TimedWord] = []
        for (index, chunk) in chunks.enumerated() {
            try Task.checkCancellation()
            let samples = try reader.samples(chunk)
            let result = try await pipeline.transcribe(audio: samples, models: models, language: .korean, transcriptMode: .verbatim)
            let heard = Self.words(result.text, timings: (result.wordTimings ?? []).map { ($0.startTime, $0.endTime) }, chunk: chunk, speaker: speaker)
            words += Self.withoutLoops(heard.filter { SpeechRegions.isAudible($0, levels, threshold) })
            progress(Double(index + 1) / Double(chunks.count))
        }
        return (words, reader.duration)
    }

    /// 글을 낱말로 나누고 시각을 붙인다. 시각은 글자가 있는 낱말마다 차례로 하나씩 온다.
    static func words(_ text: String, timings: [(start: Double, end: Double)], chunk: Range<Double>, speaker: Speaker) -> [TimedWord] {
        var rest = timings[...]
        var last = chunk.lowerBound
        return text.split(whereSeparator: \.isWhitespace).map { token in
            let hasLetters = token.contains { $0.isLetter || $0.isNumber }
            let time = hasLetters ? rest.popFirst().map { (chunk.lowerBound + $0.start, chunk.lowerBound + $0.end) } : nil
            let start = min(max(time?.0 ?? last, last), chunk.upperBound), end = min(max(time?.1 ?? start, start), chunk.upperBound)
            last = start
            return TimedWord(" " + token, start: start, end: end, speaker: speaker)
        }
    }

    /// 같은 말이 네 번 넘게 이어지면 모델이 맴도는 것이다. 두 번만 남긴다.
    static func withoutLoops(_ words: [TimedWord]) -> [TimedWord] {
        func key(_ word: TimedWord) -> String { word.text.filter { $0.isLetter || $0.isNumber } }
        var result: [TimedWord] = []
        var index = words.startIndex
        while index < words.endIndex {
            var next = index
            // 한 낱말에서 네 낱말까지의 되풀이를 본다
            for length in 1...4 where next == index && index + length <= words.count {
                let unit = words[index..<index + length].map(key)
                var end = index + length
                while end + length <= words.count, words[end..<end + length].map(key) == unit { end += length }
                if (end - index) / length > 4, !unit.joined().isEmpty {
                    result += words[index..<index + 2 * length]
                    next = end
                }
            }
            if next == index {
                result.append(words[index])
                next = index + 1
            }
            index = next
        }
        return result
    }
}

/// 파일을 앞에서부터 풀며 필요한 토막만 내준다. 긴 녹음이 메모리에 쌓이지 않게 한다.
final class SampleReader {
    let duration: Double
    private let decoder: AudioDecoder
    private var buffer: [Float] = []
    /// buffer의 첫 샘플이 파일의 몇 번째인지
    private var offset = 0

    init(_ decoder: AudioDecoder) {
        self.decoder = decoder
        duration = decoder.duration
    }

    /// 토막은 시간순으로 달라고 해야 한다.
    func samples(_ range: Range<Double>) throws -> [Float] {
        let first = Int(range.lowerBound * VoiceFormat.sampleRate), last = Int(range.upperBound * VoiceFormat.sampleRate)
        while offset + buffer.count < last, let next = try decoder.next(), let channel = next.int16ChannelData?[0] {
            if offset + buffer.count + Int(next.frameLength) <= first {
                offset += buffer.count + Int(next.frameLength)
                buffer.removeAll(keepingCapacity: true)
            } else {
                buffer += UnsafeBufferPointer(start: channel, count: Int(next.frameLength)).map { Float($0) / 32768 }
            }
        }
        let start = min(max(0, first - offset), buffer.count), end = min(max(start, last - offset), buffer.count)
        let samples = Array(buffer[start..<end])
        buffer.removeFirst(end)
        offset += end
        return samples
    }
}
