import AVFoundation

public enum CaptureError: LocalizedError {
    case noMicrophone
    case microphoneDenied
    case systemAudio(String, OSStatus)

    #if os(iOS)
    private static let settings = "설정 앱의 회의노트"
    #else
    private static let settings = "시스템 설정의 개인정보 보호"
    #endif

    public var errorDescription: String? {
        switch self {
        case .noMicrophone: "연결된 마이크가 없습니다."
        case .microphoneDenied: "마이크 권한이 꺼져 있습니다. \(Self.settings)에서 켜 주세요."
        case .systemAudio(let step, let status): "상대 소리를 녹음하지 못합니다(\(step) \(status))."
        }
    }
}

/// 기본 마이크. 이어폰을 꽂거나 빼서 장치가 바뀌면 새 장치로 이어서 녹음한다.
public actor MicrophoneSource: AudioSource {
    public nonisolated let track = Track.mic
    private var engine: AVAudioEngine?
    private var watcher: Task<Void, Never>?
    /// start와 stop을 부를 때마다 는다. 기다리는 사이 값이 바뀌었으면 그 사이 멈췄거나 다시 켠 것이라 장치를 열지 않는다.
    private var turn = 0
    private let id = UUID()

    public init() {}

    public func start(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) async throws {
        turn += 1
        let mine = turn
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw CaptureError.microphoneDenied }
        guard mine == turn else { throw RecordingSession.Stopped() }
        try run(sink)
        await CaptureStatus.shared.opened(id, self)
        if engine == nil { await CaptureStatus.shared.closed(id) }
    }

    public func stop() async {
        await suspend()
        #if os(iOS)
        // 끄는 사이 다시 켰으면 새로 연 세션을 닫지 않는다
        if engine == nil { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        #endif
    }

    public func suspend() async {
        turn += 1
        watcher?.cancel()
        watcher = nil
        halt()
        await CaptureStatus.shared.closed(id)
    }

    private func halt() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func run(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) throws {
        halt()
        #if os(iOS)
        try Self.openSession()
        #endif
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, let converter = VoiceConverter(from: format) else { throw CaptureError.noMicrophone }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format, block: Self.tap(converter, sink))
        engine.prepare()
        try engine.start()
        self.engine = engine
        watcher?.cancel()
        watcher = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .AVAudioEngineConfigurationChange, object: engine).map({ _ in () }) {
                await self?.deviceChanged(sink)
                return
            }
        }
    }

    #if os(iOS)
    /// 다른 앱이 소리를 틀어도 녹음이 끊기지 않게 섞는다. 뒤에 있을 때는 섞이는 녹음이 거절될 수 있어(AudioSessionTypes.h) 섞지 않는 것으로 한 번 더 켠다.
    /// 블루투스는 허용하지 않는다. 이어폰 마이크로 바뀌면 함께 앉은 사람의 말이 들어오지 않는다.
    private static func openSession() throws {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
        // 전화가 울리기만 할 때는 멈추지 않는다. 받으면 멈춘다(전화를 배너로 보이게 둔 경우)
        try? session.setPrefersNoInterruptionsFromSystemAlerts(true)
        do {
            try session.setActive(true)
        } catch {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
        }
    }
    #endif

    private func deviceChanged(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) async {
        let mine = turn
        halt()
        // 장치가 바뀌는 동안에는 잠깐 열리지 않을 수 있다. 그 사이 녹음을 마쳤으면 다시 열지 않는다
        for _ in 0..<20 where engine == nil && mine == turn {
            if (try? run(sink)) != nil { return }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// 오디오 스레드에서 불리므로 액터에 묶이지 않은 곳에서 만든다.
    private nonisolated static func tap(_ converter: VoiceConverter, _ sink: @escaping @Sendable (VoiceBuffer) -> Void) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let converter = converter
        return { @Sendable buffer, time in
            let samples = converter.convert(buffer)
            if !samples.isEmpty { sink(VoiceBuffer(samples: samples, hostTime: AVAudioTime.seconds(forHostTime: time.hostTime))) }
        }
    }
}
