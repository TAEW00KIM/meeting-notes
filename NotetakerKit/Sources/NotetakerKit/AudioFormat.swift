import AVFoundation

/// 앱 안에서 다루는 소리는 모두 16kHz 모노 Int16이다. SpeechTranscriber가 원하는 형식과 같다.
public enum VoiceFormat {
    public static let sampleRate: Double = 16_000

    public static var pcm: AVAudioFormat {
        AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: true)!
    }

    public static func buffer(_ samples: some Collection<Int16>) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.int16ChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        return buffer
    }
}

/// 소리 한 토막과 그 첫 샘플의 시각. 시각은 mach 시계(초)라서 맥이 잠든 동안에는 흐르지 않는다.
public struct VoiceBuffer: Sendable {
    public var samples: [Int16]
    public var hostTime: Double

    public init(samples: [Int16], hostTime: Double) {
        self.samples = samples
        self.hostTime = hostTime
    }
}

/// 장치가 주는 형식을 VoiceFormat으로 바꾼다. 한 스레드에서만 쓴다.
public final class VoiceConverter {
    private let converter: AVAudioConverter
    private let ratio: Double

    public init?(from input: AVAudioFormat) {
        guard input.sampleRate > 0, let converter = AVAudioConverter(from: input, to: VoiceFormat.pcm) else { return nil }
        self.converter = converter
        ratio = VoiceFormat.sampleRate / input.sampleRate
    }

    public func convert(_ input: AVAudioPCMBuffer) -> [Int16] {
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 64
        guard input.frameLength > 0, let output = AVAudioPCMBuffer(pcmFormat: VoiceFormat.pcm, frameCapacity: capacity) else { return [] }
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = input
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        guard error == nil, let channel = output.int16ChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    }
}
