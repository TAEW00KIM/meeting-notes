import AVFoundation
import NotetakerKit
import Testing
import UIKit
@testable import NotetakerPhone

/// 켜고 끄는 것만 흉내 내는 마이크. 실제 통화는 시뮬레이터에서 만들 수 없어 시스템이 보내는 알림을 대신 보낸다.
private actor FakeMicrophone: AudioSource {
    nonisolated let track = Track.mic
    private(set) var starts = 0
    private(set) var isOn = false
    private var isBusy = false
    private var task: Task<Void, Never>?

    func setBusy(_ value: Bool) { isBusy = value }

    func start(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) async throws {
        starts += 1
        if isBusy { throw CaptureError.noMicrophone }
        isOn = true
        task = Task {
            while !Task.isCancelled {
                sink(VoiceBuffer(samples: Array(repeating: 6000, count: 1600), hostTime: HostClock.now))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func stop() async {
        task?.cancel()
        isOn = false
    }
}

@Suite(.serialized) @MainActor
struct RecorderTests {
    private let microphone = FakeMicrophone()
    private let recorder: Recorder
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)

    init() throws {
        let store = MeetingStore(root: root), meeting = Meeting(title: "시험", status: .recording)
        recorder = Recorder(meeting: meeting, folder: try store.create(meeting), store: store, source: microphone)
    }

    private func post(_ type: AVAudioSession.InterruptionType, _ options: AVAudioSession.InterruptionOptions = []) async {
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                        userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue, AVAudioSessionInterruptionOptionKey: options.rawValue])
        try? await Task.sleep(for: .milliseconds(400))
    }

    private func start() async {
        await recorder.start()
        try? await Task.sleep(for: .milliseconds(600))
    }

    @Test func 전화가_오면_멈췄다가_끝나면_잇는다() async {
        await start()
        await post(.began)
        #expect(recorder.isPaused && recorder.isInterrupted)
        #expect(await microphone.isOn == false)
        await post(.ended, .shouldResume)
        #expect(!recorder.isPaused && !recorder.isInterrupted)
        #expect(await microphone.isOn)
        #expect(await recorder.stop())
        #expect(AudioChunk.list(in: recorder.folder.chunks).reduce(0) { $0 + $1.duration } > 0.8)
    }

    @Test func 이어도_된다는_신호가_없으면_멈춘_채로_두고_손으로_잇는다() async {
        await start()
        await post(.began)
        await post(.ended)
        #expect(recorder.isPaused)
        await recorder.togglePause()
        #expect(!recorder.isPaused)
        #expect(await microphone.isOn)
        _ = await recorder.stop()
    }

    @Test func 스스로_멈춘_녹음은_통화가_끝나도_이어지지_않는다() async {
        await start()
        await recorder.togglePause()
        await post(.began)
        await post(.ended, .shouldResume)
        #expect(recorder.isPaused && !recorder.isInterrupted)
        #expect(await microphone.isOn == false)
        _ = await recorder.stop()
    }

    @Test func 통화_중에_이으려_하면_다시_멈추고_시간이_흐르지_않는다() async {
        await start()
        await post(.began)
        await microphone.setBusy(true)
        await recorder.togglePause()
        #expect(recorder.isPaused && recorder.warning != nil && recorder.problem == nil)
        let before = recorder.elapsed
        try? await Task.sleep(for: .seconds(2.2))
        #expect(recorder.elapsed <= before + 1)
        await microphone.setBusy(false)
        await recorder.togglePause()
        #expect(!recorder.isPaused && recorder.warning == nil)
        _ = await recorder.stop()
    }

    @Test func 처음에_켜지_못하면_멈춘_것으로_보이고_이으면_정말_녹음된다() async {
        await microphone.setBusy(true)
        await start()
        #expect(recorder.isPaused && recorder.problem != nil)
        await microphone.setBusy(false)
        await recorder.togglePause()
        #expect(!recorder.isPaused && recorder.problem == nil)
        try? await Task.sleep(for: .seconds(1))
        #expect(await recorder.stop())
        #expect(AudioChunk.list(in: recorder.folder.chunks).reduce(0) { $0 + $1.duration } > 0.5)
    }

    @Test func 소리가_끊기면_돌아올_때까지_다시_켠다() async {
        await start()
        await microphone.setBusy(true)
        await microphone.stop()
        // 6초 뒤 처음, 그 12초 뒤 두 번째로 켜 본다. 처음 것은 실패한다
        try? await Task.sleep(for: .seconds(10))
        let tried = await microphone.starts
        #expect(tried == 2 && recorder.warning != nil && !recorder.isPaused)
        await microphone.setBusy(false)
        try? await Task.sleep(for: .seconds(13))
        #expect(await microphone.isOn)
        #expect(recorder.problem == nil && recorder.warning?.contains("돌아왔습니다") == true)
        _ = await recorder.stop()
    }

    @Test func 앱을_다시_열면_통화로_멈춘_녹음을_잇는다() async {
        await start()
        await post(.began)
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        try? await Task.sleep(for: .milliseconds(400))
        #expect(!recorder.isPaused)
        _ = await recorder.stop()
    }

    @Test func 단추를_빠르게_두_번_눌러도_상태와_마이크가_맞는다() async {
        await start()
        async let first: Void = recorder.togglePause()
        async let second: Void = recorder.togglePause()
        _ = await (first, second)
        #expect(await microphone.isOn == !recorder.isPaused)
        _ = await recorder.stop()
        #expect(await microphone.isOn == false)
    }
}
