import AVFoundation

/// 소리가 들어오는 곳. 실제 마이크와 시스템 소리, 시험용 파일이 모두 이 모양을 따른다.
public protocol AudioSource: Sendable {
    var track: Track { get }
    /// - Parameter sink: 소리 토막을 받는다. 어느 스레드에서 불릴지 정해져 있지 않다.
    func start(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) async throws
    func stop() async
    /// 곧 다시 켤 입력을 끈다. 아이폰에서는 오디오 세션을 놓지 않아야 뒤에서도 다시 켤 수 있다.
    func suspend() async
}

extension AudioSource {
    public func suspend() async { await stop() }
}

public enum HostClock {
    public static var now: Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }
}

/// 소리 파일을 실제 속도로 흘려보내는 가짜 입력. 마이크 없이 녹음, 실시간 받아쓰기, 강제 종료를 시험할 때 쓴다.
public actor FileAudioSource: AudioSource {
    public nonisolated let track: Track
    private let url: URL
    private let speed: Double
    private let delay: Double
    private let id = UUID()
    private var task: Task<Void, Never>?

    /// - Parameter delay: 권한 창에 답하는 시간을 흉내 내는 초
    public init(track: Track, url: URL, speed: Double = 1, delay: Double = 0) {
        self.track = track
        self.url = url
        self.speed = speed
        self.delay = delay
    }

    public func start(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) async throws {
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        let decoder = try await AudioDecoder(url: url)
        let begin = HostClock.now
        let speed = speed
        task = Task {
            var sent = 0.0
            while !Task.isCancelled, let buffer = try? decoder.next(), let channel = buffer.int16ChannelData?[0] {
                let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
                sink(VoiceBuffer(samples: samples, hostTime: begin + sent))
                sent += Double(samples.count) / VoiceFormat.sampleRate
                let wait = begin + sent / speed - HostClock.now
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            }
        }
        await CaptureStatus.shared.opened(id, self)
        if task == nil { await CaptureStatus.shared.closed(id) }
    }

    public func stop() async {
        task?.cancel()
        task = nil
        await CaptureStatus.shared.closed(id)
    }

    /// 파일을 끝까지 흘려보낼 때까지 기다린다.
    public func waitUntilEnd() async { await task?.value }
}
