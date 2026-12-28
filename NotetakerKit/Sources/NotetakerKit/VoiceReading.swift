import Synchronization

/// 목소리를 등록하려고 읽는 소리를 받는다. 메모리에만 두고 파일로 적지 않는다.
public final class VoiceReading: Sendable {
    /// 이만큼 차면 더 받지 않는다(초)
    public static let longest = 40.0

    private let source: any AudioSource
    private let samples = Mutex<[Int16]>([])

    public init(source: any AudioSource) { self.source = source }

    /// - Parameter onSound: 받은 길이(초)와 방금 들어온 소리의 크기(0에서 1). 오디오 스레드에서 불린다
    public func start(_ onSound: @escaping @Sendable (_ seconds: Double, _ level: Double) -> Void) async throws {
        try await source.start { [self] buffer in
            let count = samples.withLock { all in
                if Double(all.count) < Self.longest * VoiceFormat.sampleRate { all += buffer.samples }
                return all.count
            }
            onSound(Double(count) / VoiceFormat.sampleRate, RecordingSession.level(buffer.samples))
        }
    }

    /// 마이크를 끄고 받은 소리를 넘긴다. 여기에는 남기지 않는다.
    public func stop() async -> [Int16] {
        await source.stop()
        return samples.withLock { all in
            defer { all = [] }
            return all
        }
    }
}
