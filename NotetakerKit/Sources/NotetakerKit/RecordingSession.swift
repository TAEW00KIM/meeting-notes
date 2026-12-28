import Foundation

/// 회의 하나의 녹음. 소리를 조각 파일로 쓰는 일이 먼저다.
///
/// 한 번 끝낸 세션은 다시 켜지지 않는다. 권한 창이 떠 있는 동안 멈췄다면, 나중에 허용해도 소스는 켜지자마자 꺼진다.
///
/// 파일에 쓰는 일은 화면도, 실시간 받아쓰기도 기다리지 않는다. 화면이 멈춘 채 앱이 죽어도 그때까지의 소리가 파일에 있어야 한다.
public actor RecordingSession {
    public enum Event: Sendable {
        case level(Track, Double)
        case transcript(LiveTranscriber.Event)
        /// 녹음은 계속되지만 알려야 할 문제
        case warning(String)
        /// 주변이 시끄러워 받아쓰기가 나빠질 수 있다. 한 녹음에 한 번만 온다
        case noisy(String)
        /// 디스크에 쓰지 못해 이 트랙의 녹음이 멈췄다.
        case failed(Track, String)
    }

    /// 멈춘 세션에 소스를 켜려 했다. 알릴 문제가 아니다.
    public struct Stopped: Error {}

    private struct Lane {
        let id: UUID
        /// source.start가 끝났는지. 권한 창에 답하기 전에는 false
        var isRunning = false
        let source: any AudioSource
        let input: AsyncStream<VoiceBuffer>.Continuation
        let work: Task<Void, Never>
        let live: Task<LiveTranscriber?, Never>
        let notices: Task<Void, Never>
    }

    private let directory: URL
    private let glossary: Glossary
    private let chunkSeconds: Double
    private let onEvent: @Sendable (Event) async -> Void
    private let clock = RecordingClock()
    private var lanes: [Lane] = []
    private var isStopped = false

    public init(
        chunkDirectory: URL, glossary: Glossary, chunkSeconds: Double = 300, onEvent: @escaping @Sendable (Event) async -> Void
    ) {
        directory = chunkDirectory
        self.glossary = glossary
        self.chunkSeconds = chunkSeconds
        self.onEvent = onEvent
    }

    /// 녹음한 시간(초). 멈춘 동안은 세지 않는다.
    public var elapsed: Double { clock.elapsed() }

    /// 소스를 하나 켠다. 한쪽이 켜지지 않아도 다른 쪽은 녹음할 수 있게 따로 부른다.
    public func add(_ source: any AudioSource) async throws {
        guard !isStopped else { throw Stopped() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let (stream, input) = AsyncStream<VoiceBuffer>.makeStream()
        let track = source.track
        let id = UUID()
        let writer = ChunkWriter(directory: directory, track: track, chunkSeconds: chunkSeconds)
        nonisolated(unsafe) let output = writer
        let box = LiveBox()
        let live = Task { [glossary, onEvent] () -> LiveTranscriber? in
            do {
                let live = try await LiveTranscriber(track: track, glossary: glossary) { await onEvent(.transcript($0)) }
                await box.set(live)
                return live
            } catch {
                await onEvent(.warning("실시간 받아쓰기를 켜지 못했습니다. 녹음은 계속되고, 끝난 뒤 받아씁니다."))
                return nil
            }
        }
        // 소리 크기는 가장 새 값만 초당 열 번까지 알린다(시스템 소리는 초당 백 번 가까이 들어온다)
        let (levels, level) = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let notices = Task { [onEvent] in
            for await value in levels {
                await onEvent(.level(track, value))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        // 화면 쪽 일이 밀려도 늦어지지 않게 액터 밖에서 쓴다
        let work = Task.detached(priority: .userInitiated) { [clock, onEvent, weak self] in
            var hint = NoiseHint()
            for await buffer in stream {
                guard let offset = clock.position(of: buffer.hostTime) else { continue }
                do {
                    let position = try output.append(buffer.samples, at: offset)
                    await box.current?.feed(buffer.samples, at: position)
                    level.yield(Self.level(buffer.samples))
                    if track == .mic, hint.feed(buffer.samples) { Task { await onEvent(.noisy(NoiseHint.text)) } }
                } catch {
                    Task {
                        await self?.drop(id)
                        await onEvent(.failed(track, error.localizedDescription))
                    }
                    break
                }
            }
            output.close()
            level.finish()
        }
        // 켜지기를 기다리는 동안에도 stop()이 이 소스를 알 수 있게 먼저 넣는다
        let lane = Lane(id: id, source: source, input: input, work: work, live: live, notices: notices)
        lanes.append(lane)
        do {
            try await source.start { input.yield($0) }
        } catch {
            lanes.removeAll { $0.id == lane.id }
            input.finish()
            close(lane)
            throw isStopped ? Stopped() : error
        }
        guard !isStopped else {
            await source.stop()
            throw Stopped()
        }
        // 켜지는 사이 쓰기에 실패해 빠졌으면 끈다
        guard let index = lanes.firstIndex(where: { $0.id == lane.id }) else { return await source.stop() }
        lanes[index].isRunning = true
        // 권한 창에 답하는 사이에 멈춤을 눌렀으면 꺼 두고, 이어서 녹음할 때 켠다
        if clock.isPaused { await source.stop() }
    }

    /// 쓰지 못하게 된 트랙을 뺀다. 남겨 두면 다시 켰을 때 녹음되는 것처럼 보인다.
    private func drop(_ id: UUID) async {
        guard let index = lanes.firstIndex(where: { $0.id == id }) else { return }
        let lane = lanes.remove(at: index)
        await lane.source.stop()
        lane.input.finish()
        close(lane)
    }

    /// 켜고 끌 입력이 있는지. 없으면 `resume()`을 불러도 녹음되지 않으므로 `add`부터 다시 한다.
    public var hasSource: Bool { lanes.contains(where: \.isRunning) }

    /// 녹음을 잠깐 멈춘다. 멈춘 동안은 마이크와 시스템 소리를 실제로 끈다.
    /// - Parameter briefly: 전화처럼 시스템이 끊은 것이라 곧 이어 할 때
    public func pause(briefly: Bool = false) async {
        guard !isStopped, !clock.isPaused else { return }
        clock.pause()
        for lane in lanes where lane.isRunning { if briefly { await lane.source.suspend() } else { await lane.source.stop() } }
    }

    /// 멈춘 녹음을 같은 회의에 이어서 한다.
    public func resume() async {
        guard !isStopped, clock.isPaused else { return }
        clock.resume()
        await startAgain()
    }

    /// 맥이 잠에서 깨면 장치가 멈춰 있을 수 있어 다시 켠다. 녹음 파일은 이어진다.
    public func restartSources() async {
        guard !clock.isPaused else { return }
        await startAgain()
    }

    private func startAgain() async {
        for lane in lanes where lane.isRunning {
            guard isActive else { return }
            await lane.source.suspend()
            guard isActive else { return }
            do {
                try await lane.source.start { lane.input.yield($0) }
            } catch {
                if isActive { await onEvent(.failed(lane.source.track, error.localizedDescription)) }
            }
            // 다시 켜는 사이에 녹음을 마쳤거나 멈췄으면 도로 끈다
            if !isActive { await lane.source.stop() }
        }
    }

    private var isActive: Bool { !isStopped && !clock.isPaused }

    /// 녹음을 멈추고 남은 소리까지 파일에 쓴 뒤 돌아온다.
    public func stop() async {
        isStopped = true
        let lanes = lanes
        self.lanes = []
        for lane in lanes {
            if lane.isRunning {
                await lane.source.stop()
            } else {
                // 권한 창에 답할 때까지 소스가 붙잡혀 있을 수 있어 기다리지 않는다
                Task { await lane.source.stop() }
            }
            lane.input.finish()
        }
        for lane in lanes {
            await lane.work.value
            close(lane)
        }
    }

    /// 저장할 글은 파일에서 다시 만들므로, 화면용 받아쓰기는 기다리지 않고 버린다.
    private func close(_ lane: Lane) {
        lane.notices.cancel()
        Task { await lane.live.value?.cancel() }
    }

    /// 0(조용함)에서 1(큼) 사이. -60dB를 0으로 본다.
    static func level(_ samples: [Int16]) -> Double {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(0.0) { $0 + Double($1) * Double($1) }
        let rms = (sum / Double(samples.count)).squareRoot() / 32768
        return rms <= 0 ? 0 : max(0, min(1, 1 + 20 * log10(rms) / 60))
    }
}

private actor LiveBox {
    private(set) var current: LiveTranscriber?
    func set(_ value: LiveTranscriber?) { current = value }
}
