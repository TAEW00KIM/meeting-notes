import AVFoundation
import Foundation
import Testing
@testable import NotetakerKit

final class TemporaryFolder {
    let url = URL.temporaryDirectory.appending(path: "notetaker-test-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

struct RecordingTests {
    let folder: TemporaryFolder
    let tone = (0..<16_000).map { Int16(8000 * sin(Double($0) * 0.17)) }

    init() throws { folder = try TemporaryFolder() }

    @Test func 닫지_않은_조각도_그대로_열린다() throws {
        let writer = ChunkWriter(directory: folder.url, track: .mic)
        try writer.append(tone, at: 0)
        // close()를 부르지 않는다: 앱이 죽은 것과 같은 파일
        let chunk = try #require(AudioChunk.list(in: folder.url).first)
        let file = try AVAudioFile(forReading: chunk.url)
        #expect(file.length == 16_000)
        #expect(file.fileFormat.sampleRate == 16_000)
        writer.close()
    }

    @Test func 길이가_차거나_소리가_비면_새_조각으로_넘어간다() throws {
        let writer = ChunkWriter(directory: folder.url, track: .system, chunkSeconds: 2)
        for second in 0..<3 { try writer.append(tone, at: Double(second) + 0.01) }
        try writer.append(tone, at: 10)
        writer.close()
        let chunks = AudioChunk.list(in: folder.url)
        #expect(chunks.map(\.duration) == [2, 1, 1])
        #expect(chunks.map { ($0.offset * 10).rounded() / 10 } == [0, 2, 10])
    }

    @Test func 조각을_합치면_빈_시간이_유지되고_조각은_지워진다() throws {
        let chunks = folder.url.appending(path: "chunks"), audio = folder.url.appending(path: "audio")
        for url in [chunks, audio] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        let writer = ChunkWriter(directory: chunks, track: .mic)
        try writer.append(tone, at: 0)
        try writer.append(tone, at: 4)
        writer.close()
        let duration = try ChunkMerger.merge(chunksIn: chunks, into: audio)
        #expect(abs(duration - 5) < 0.01)
        let file = try AVAudioFile(forReading: audio.appending(path: "mic.m4a"))
        #expect(abs(Double(file.length) / 16_000 - 5) < 0.2)
        #expect(!FileManager.default.fileExists(atPath: chunks.path))
    }

    @Test func 완전한_무음과_작은_소리를_가른다() async throws {
        for (name, samples, expected) in [("silent", [Int16](repeating: 0, count: 48_000), false), ("quiet", [Int16](repeating: 0, count: 40_000) + tone.map { $0 / 80 }, true)] {
            let chunks = folder.url.appending(path: name)
            try FileManager.default.createDirectory(at: chunks, withIntermediateDirectories: true)
            let writer = ChunkWriter(directory: chunks, track: .system)
            try writer.append(samples, at: 0)
            writer.close()
            let file = try #require(AudioChunk.list(in: chunks).first).url
            #expect(try await AudioDecoder.hasSound(file) == expected)
        }
    }

    @Test func 머리만_있는_조각은_건너뛴다() throws {
        try ChunkWriter.header.write(to: folder.url.appending(path: "mic-000000000.caf"))
        #expect(ChunkWriter.header.count == ChunkWriter.headerSize)
        #expect(AudioChunk.list(in: folder.url).isEmpty)
    }

    @Test func 소리_크기를_0과_1_사이로_바꾼다() {
        #expect(RecordingSession.level([]) == 0)
        #expect(RecordingSession.level([0, 0]) == 0)
        #expect(RecordingSession.level([32767, -32767]) > 0.99)
    }

    @Test func 장치_형식을_16kHz_모노로_바꾼다() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let converter = try #require(VoiceConverter(from: format))
        var total = 0
        for _ in 0..<200 {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
            buffer.frameLength = 4800
            total += converter.convert(buffer).count
        }
        // 변환기가 끝에 물고 있는 몇백 샘플 말고는 20초 동안 어긋남이 쌓이지 않아야 한다
        #expect(abs(total - 320_000) < 400, "\(total)")
    }

    /// 켤 때마다 1초짜리 소리를 하나 보내는 가짜 입력
    private actor OneShotSource: AudioSource {
        nonisolated let track = Track.mic
        let samples: [Int16]
        init(_ samples: [Int16]) { self.samples = samples }
        func start(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) { sink(VoiceBuffer(samples: samples, hostTime: HostClock.now)) }
        func stop() {}
    }

    @Test func 장치를_다시_켜도_같은_녹음에_이어_쓴다() async throws {
        let session = RecordingSession(chunkDirectory: folder.url, glossary: Glossary()) { _ in }
        try await session.add(OneShotSource(tone))
        await session.restartSources()
        await session.stop()
        #expect(AudioChunk.list(in: folder.url).map(\.duration).reduce(0, +) == 2)
    }

    private actor ThreeBufferSource: AudioSource {
        nonisolated let track = Track.mic
        let samples: [Int16]
        init(_ samples: [Int16]) { self.samples = samples }
        func start(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) {
            let now = HostClock.now
            for index in 0..<3 { sink(VoiceBuffer(samples: samples, hostTime: now + Double(index))) }
        }
        func stop() {}
    }

    /// 화면이 멈춰 알림을 받지 못해도 소리는 바로 파일에 있어야 한다. 그 상태로 앱이 죽어도 녹음이 남는다.
    @Test func 화면이_멈춰도_소리는_파일에_쓰인다() async throws {
        let stuck = AsyncStream<Void>.makeStream()
        let session = RecordingSession(chunkDirectory: folder.url, glossary: Glossary()) { _ in for await _ in stuck.stream {} }
        try await session.add(ThreeBufferSource(tone))
        try await Task.sleep(for: .seconds(1))
        #expect(AudioChunk.list(in: folder.url).map(\.duration).reduce(0, +) == 3)
        let start = ContinuousClock.now
        await session.stop()
        #expect(ContinuousClock.now - start < .seconds(2))
        stuck.continuation.finish()
    }
}
