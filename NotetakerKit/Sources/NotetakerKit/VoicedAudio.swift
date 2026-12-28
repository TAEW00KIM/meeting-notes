import AVFoundation

/// 말소리만 이어 붙인 소리와, 거기서의 시각을 원래 시각으로 되돌리는 표.
///
/// 긴 침묵이 섞인 트랙을 통째로 보내면 Gemini가 드문드문한 말을 빠뜨린다. 보내는 양과 비용도 준다.
struct VoicedAudio {
    struct Piece: Equatable {
        /// 원래 녹음에서의 자리(초)
        let original: Range<Double>
        /// 이어 붙인 소리에서 시작하는 자리(초)
        let start: Double
    }

    static let gap = 0.5
    let pieces: [Piece]

    init(levels: [Double]) {
        var pieces: [Piece] = []
        var place = 0.0
        for range in SpeechRegions.stretches(levels) {
            pieces.append(Piece(original: range, start: place))
            place += range.upperBound - range.lowerBound + Self.gap
        }
        self.pieces = pieces
    }

    private init(_ ranges: [Range<Double>]) {
        var place = 0.0
        pieces = ranges.map { range in
            defer { place += range.upperBound - range.lowerBound + Self.gap }
            return Piece(original: range, start: place)
        }
    }

    /// 요청 여러 개로 나눠 보낼 때 쓴다. 쉬는 곳에서 나누고, 쉬지 않고 이어진 소리는 마지막 20초 가운데 가장 조용한 데서 자른다.
    func parts(every limit: Double, _ levels: [Double]) -> [VoicedAudio] {
        var parts: [[Range<Double>]] = [], length = 0.0
        for piece in pieces {
            var rest = piece.original
            while rest.upperBound - rest.lowerBound > limit {
                let end = Int((rest.lowerBound + limit) / SpeechRegions.step)
                let quiet = (max(0, end - Int(20 / SpeechRegions.step))..<min(end, levels.count)).min { levels[$0] < levels[$1] }
                let cut = quiet.map { Double($0) * SpeechRegions.step } ?? rest.lowerBound + limit
                parts.append([rest.lowerBound..<cut])
                length = limit
                rest = cut..<rest.upperBound
            }
            let seconds = rest.upperBound - rest.lowerBound
            if parts.isEmpty || length + seconds > limit { parts.append([]); length = 0 }
            parts[parts.count - 1].append(rest)
            length += seconds
        }
        return parts.map(VoicedAudio.init)
    }

    /// 말소리가 있는데 받아쓴 낱말이 없는 자리. 시끄러우면 멀리 앉은 사람의 말을 통째로 건너뛸 때가 있어 이것만 모아 다시 보낸다.
    func missed(by words: [TimedWord], _ levels: [Double]) -> VoicedAudio {
        let step = SpeechRegions.step, threshold = SpeechRegions.threshold(levels)
        var covered = [Bool](repeating: false, count: levels.count)
        // 낱말의 시각은 앞뒤로 조금 흔들린다
        for word in words { for index in max(0, Int((word.start - 0.2) / step))..<max(0, min(levels.count, Int((word.end + 0.3) / step))) where index < covered.count { covered[index] = true } }
        var gaps: [Range<Double>] = []
        for piece in pieces {
            let end = min(levels.count, Int((piece.original.upperBound / step).rounded()))
            var index = Int((piece.original.lowerBound / step).rounded())
            while index < end {
                let first = index
                while index < end, !covered[index] { index += 1 }
                // 숨 고르는 틈이나 딸깍거리는 소리는 다시 보내지 않는다
                if Double(index - first) * step >= 1.5, Double(levels[first..<index].count { $0 > threshold }) * step >= 0.5 { gaps.append(Double(first) * step..<Double(index) * step) }
                while index < end, covered[index] { index += 1 }
            }
        }
        return VoicedAudio(gaps)
    }

    var voiced: Double { pieces.reduce(0) { $0 + $1.original.upperBound - $1.original.lowerBound } }

    func original(_ time: Double) -> Double {
        guard let piece = pieces.last(where: { $0.start <= time + 0.001 }) ?? pieces.first else { return time }
        return min(max(piece.original.lowerBound, piece.original.lowerBound + time - piece.start), piece.original.upperBound)
    }

    /// 낱말의 시각을 원래 녹음의 것으로 바꾼다. 이음매에 걸친 낱말은 시작한 토막 안에서 끝낸다.
    func restore(_ word: TimedWord) -> TimedWord {
        guard let piece = pieces.last(where: { $0.start <= word.start + 0.001 }) ?? pieces.first else { return word }
        var word = word
        func place(_ time: Double) -> Double { min(max(piece.original.lowerBound, piece.original.lowerBound + time - piece.start), piece.original.upperBound) }
        word.start = place(word.start)
        word.end = max(word.start, place(word.end))
        return word
    }

    /// 이어 붙인 소리를 저음을 잘라 m4a로 쓴다. 원본은 건드리지 않는다.
    func write(from source: URL, to target: URL) async throws {
        let reader = SampleReader(try await AudioDecoder(url: source))
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: VoiceFormat.sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000]
        let output = try AVAudioFile(forWriting: target, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let silence = [Int16](repeating: 0, count: Int(Self.gap * VoiceFormat.sampleRate))
        for piece in pieces {
            var filter = LowCut()
            // 긴 토막도 조금씩 써서 메모리에 쌓지 않는다
            for start in stride(from: piece.original.lowerBound, to: piece.original.upperBound, by: 10) {
                let samples = try reader.samples(start..<min(start + 10, piece.original.upperBound)).map { Int16(max(-32768, min(32767, filter.next(Double($0)) * 32768))) }
                if let buffer = VoiceFormat.buffer(samples) { try output.write(from: buffer) }
            }
            if let buffer = VoiceFormat.buffer(silence) { try output.write(from: buffer) }
        }
    }
}
