import AVFoundation

/// m4a, mp3, wav, mov 같은 파일을 조금씩 풀어 VoiceFormat 버퍼로 내준다.
/// 받는 쪽이 달라고 할 때만 읽으므로 긴 파일도 메모리에 쌓이지 않는다.
final class AudioDecoder: @unchecked Sendable {
    let duration: Double
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput

    init(url: URL) async throws {
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack]
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
            duration = try await asset.load(.duration).seconds
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw AudioError.unreadable
        }
        guard let track = tracks.first else { throw AudioError.noAudio }
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: VoiceFormat.sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw AudioError.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw AudioError.unreadable }
    }

    /// 다음 토막. 끝나면 nil
    func next() throws -> AVAudioPCMBuffer? {
        while let sample = output.copyNextSampleBuffer() {
            let frames = CMSampleBufferGetNumSamples(sample)
            guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: VoiceFormat.pcm, frameCapacity: AVAudioFrameCount(frames)) else { continue }
            buffer.frameLength = AVAudioFrameCount(frames)
            guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList) == noErr else {
                throw AudioError.unreadable
            }
            return buffer
        }
        if reader.status == .failed { throw AudioError.unreadable }
        return nil
    }

    /// 들리는 소리가 하나라도 있는지. 있으면 찾는 즉시 돌아온다.
    /// 완전한 무음을 받아쓰면 없는 말을 한두 글자 지어낼 때가 있어 먼저 거른다.
    static func hasSound(_ url: URL) async throws -> Bool {
        let decoder = try await AudioDecoder(url: url)
        while let buffer = try decoder.next(), let channel = buffer.int16ChannelData?[0] {
            // 32는 약 -60dB
            if UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)).contains(where: { $0 > 32 || $0 < -32 }) { return true }
        }
        return false
    }
}
