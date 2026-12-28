import AVFoundation

public enum AudioError: LocalizedError {
    case unreadable
    case noAudio
    case writeFailed(String)
    case incompleteMerge(expected: Double, actual: Double)

    public var errorDescription: String? {
        switch self {
        case .unreadable: "소리 파일을 열 수 없습니다. 파일이 깨졌거나 지원하지 않는 형식입니다."
        case .noAudio: "파일에 소리가 들어 있지 않습니다."
        case .writeFailed(let reason): "녹음을 저장하지 못했습니다. \(reason)"
        case .incompleteMerge(let expected, let actual):
            "녹음 조각을 합치지 못했습니다(\(Timecode.string(expected)) 중 \(Timecode.string(actual))). 조각은 그대로 있습니다."
        }
    }
}

/// 녹음 한 트랙을 여러 CAF 파일로 나눠 쓴다. 파일 이름은 "mic-000012345.caf"이고 숫자는 회의 시작부터의 밀리초다.
///
/// data 조각의 길이를 -1(파일 끝까지)로 적어 두기 때문에, 쓰는 도중에 앱이 죽어도 그때까지의 소리가 그대로 열린다.
public final class ChunkWriter {
    static let headerSize = 68
    private let directory: URL
    private let track: Track
    private let chunkSeconds: Double
    private var handle: FileHandle?
    private var chunkOffset = 0.0
    private var chunkFrames = 0
    private var framesSinceSync = 0

    public init(directory: URL, track: Track, chunkSeconds: Double = 300) {
        self.directory = directory
        self.track = track
        self.chunkSeconds = chunkSeconds
    }

    private var endOffset: Double { chunkOffset + Double(chunkFrames) / VoiceFormat.sampleRate }

    /// - Parameter offset: 첫 샘플이 회의 시작부터 몇 초 뒤인지
    /// - Returns: 앞 소리에 이어 붙여 맞춘 실제 위치(초)
    @discardableResult
    public func append(_ samples: [Int16], at offset: Double) throws -> Double {
        guard !samples.isEmpty else { return endOffset }
        // 장치가 바뀌거나 잠에서 깨어 소리가 비었으면 새 파일로 시작해 시각을 맞춘다
        if handle == nil || offset - endOffset > 0.5 {
            try open(at: max(offset, handle == nil ? 0 : endOffset))
        } else if Double(chunkFrames) / VoiceFormat.sampleRate >= chunkSeconds {
            try open(at: endOffset)
        }
        let position = endOffset
        do {
            try handle?.write(contentsOf: samples.withUnsafeBytes { Data($0) })
            chunkFrames += samples.count
            framesSinceSync += samples.count
            if Double(framesSinceSync) >= VoiceFormat.sampleRate * 5 {
                try handle?.synchronize()
                framesSinceSync = 0
            }
        } catch {
            throw AudioError.writeFailed(error.localizedDescription)
        }
        return position
    }

    public func close() {
        try? handle?.synchronize()
        try? handle?.close()
        handle = nil
    }

    private func open(at offset: Double) throws {
        close()
        let name = "\(track.rawValue)-" + String(Int(offset * 1000)).leftPadded(to: 9) + ".caf"
        let url = directory.appending(path: name)
        do {
            try Self.header.write(to: url, options: .withoutOverwriting)
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            self.handle = handle
        } catch {
            throw AudioError.writeFailed(error.localizedDescription)
        }
        chunkOffset = offset
        chunkFrames = 0
    }

    /// CAF 파일 머리: 'caff' + 'desc'(모노 16비트 리틀엔디언 PCM) + 'data'(길이 -1)
    static let header: Data = {
        var data = Data()
        func put(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) } }
        func put(_ code: String) { data.append(contentsOf: code.utf8) }
        put("caff"); put(UInt16(1)); put(UInt16(0))
        put("desc"); put(Int64(32))
        put(VoiceFormat.sampleRate.bitPattern); put("lpcm"); put(UInt32(2))
        put(UInt32(2)); put(UInt32(1)); put(UInt32(1)); put(UInt32(16))
        put("data"); put(Int64(-1)); put(UInt32(0))
        return data
    }()
}

public struct AudioChunk: Sendable, Equatable {
    public let url: URL
    public let track: Track
    public let offset: Double
    public let duration: Double

    /// 폴더 안의 조각을 시각 순서로 읽는다. 머리만 있고 소리가 없는 파일은 뺀다.
    public static func list(in directory: URL) -> [AudioChunk] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-")
            guard url.pathExtension == "caf", parts.count == 2, let track = Track(rawValue: String(parts[0])),
                  let milliseconds = Double(parts[1]),
                  let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int else { return nil }
            let frames = (size - ChunkWriter.headerSize) / 2
            guard frames > 0 else { return nil }
            return AudioChunk(url: url, track: track, offset: milliseconds / 1000, duration: Double(frames) / VoiceFormat.sampleRate)
        }
        .sorted { ($0.track.rawValue, $0.offset) < ($1.track.rawValue, $1.offset) }
    }
}

public enum ChunkMerger {
    /// 조각을 트랙마다 m4a 하나로 합친다. 길이를 확인한 뒤에만 조각을 지운다.
    /// - Returns: 가장 긴 트랙의 길이(초)
    public static func merge(chunksIn chunkDirectory: URL, into audioDirectory: URL) throws -> Double {
        let chunks = AudioChunk.list(in: chunkDirectory)
        var longest = 0.0
        for track in Track.allCases {
            let mine = chunks.filter { $0.track == track }
            guard let last = mine.last else { continue }
            let expected = last.offset + last.duration
            let output = audioDirectory.appending(path: "\(track.rawValue).m4a")
            let partial = audioDirectory.appending(path: "\(track.rawValue).partial.m4a")
            try? FileManager.default.removeItem(at: partial)
            try write(mine, to: partial)
            let actual = Double(try AVAudioFile(forReading: partial).length) / VoiceFormat.sampleRate
            guard abs(actual - expected) < 1 else { throw AudioError.incompleteMerge(expected: expected, actual: actual) }
            _ = try FileManager.default.replaceItemAt(output, withItemAt: partial)
            longest = max(longest, expected)
        }
        try? FileManager.default.removeItem(at: chunkDirectory)
        return longest
    }

    private static func write(_ chunks: [AudioChunk], to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: VoiceFormat.sampleRate,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000,
        ]
        let output = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let secondOfSilence = [Int16](repeating: 0, count: Int(VoiceFormat.sampleRate))
        var written = 0
        for chunk in chunks {
            var gap = Int(chunk.offset * VoiceFormat.sampleRate) - written
            while gap > 0 {
                let count = min(gap, secondOfSilence.count)
                if let buffer = VoiceFormat.buffer(secondOfSilence.prefix(count)) { try output.write(from: buffer) }
                gap -= count
                written += count
            }
            let handle = try FileHandle(forReadingFrom: chunk.url)
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(ChunkWriter.headerSize))
            while let data = try handle.read(upToCount: 64_000), data.count >= 2 {
                let samples = data.withUnsafeBytes { raw in
                    (0..<raw.count / 2).map { raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self) }
                }
                if let buffer = VoiceFormat.buffer(samples) { try output.write(from: buffer) }
                written += samples.count
            }
        }
    }
}

extension String {
    func leftPadded(to length: Int) -> String {
        String(repeating: "0", count: max(0, length - count)) + self
    }
}
