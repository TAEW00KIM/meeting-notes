import Foundation
import NotetakerKit
import Observation

/// 회의에서 나를 먼저 찾는 기능의 설정과 등록. 사용자가 켜고 직접 등록한 목소리만 다룬다.
@Observable @MainActor
final class OwnerVoice {
    enum Step: Equatable {
        case ready, listening, working, done
        case failed(String)
    }

    /// 회의에서 "나"로 고른 사람의 목소리를 기억할지 묻는 중
    struct Question: Identifiable {
        var id: UUID { meeting }
        let meeting: UUID
        let speaker: Speaker
        let transcript: [Segment]
        let folder: MeetingStore.Folder
    }

    private(set) var voice: MyVoice
    private(set) var step = Step.ready
    private(set) var seconds = 0.0
    private(set) var level = 0.0
    var question: Question?
    /// 회의에서 등록한 결과를 알린다
    var notice: String?

    @ObservationIgnored private let store: MyVoiceStore
    @ObservationIgnored private let enroller: VoiceEnroller
    @ObservationIgnored private var reading: VoiceReading?

    init(store: MyVoiceStore = .standard) {
        self.store = store
        #if os(iOS)
        enroller = VoiceEnroller(store: store, usesGPU: false)
        #else
        enroller = VoiceEnroller(store: store)
        #endif
        voice = store.load()
    }

    /// 등록한 목소리의 수를 한 줄로
    var summary: String {
        let read = voice.samples.count { $0.source == .reading }, met = voice.samples.count { $0.source == .meeting }
        return [read > 0 ? "읽어서 \(read)번" : nil, met > 0 ? "회의에서 \(met)번" : nil].compactMap(\.self).joined(separator: ", ") + " 등록함"
    }

    func setOn(_ isOn: Bool) { attempt { try store.setOn(isOn) } }
    func remove() { attempt { try store.remove() } }

    // MARK: 읽어서 등록

    func startReading() async {
        guard step != .listening, step != .working else { return }
        (seconds, level) = (0, 0)
        let reading = VoiceReading(source: Self.source())
        self.reading = reading
        step = .listening
        do {
            try await reading.start { [weak self] seconds, level in
                Task { @MainActor in
                    guard let self, self.reading === reading else { return }
                    (self.seconds, self.level) = (seconds, level)
                    if seconds >= VoiceReading.longest { await self.finishReading() }
                }
            }
            // 권한을 묻는 사이 창을 닫았으면 바로 끈다
            if self.reading !== reading { _ = await reading.stop() }
        } catch {
            guard self.reading === reading else { return }
            self.reading = nil
            step = .failed(error.localizedDescription)
        }
    }

    func finishReading() async {
        guard let reading else { return }
        self.reading = nil
        step = .working
        let samples = await reading.stop()
        do {
            try await enroller.enroll(reading: samples)
            voice = store.load()
            step = .done
        } catch {
            step = .failed(Self.text(error))
        }
    }

    /// 창을 닫을 때. 듣던 소리는 버린다
    func cancelReading() async {
        let reading = reading
        self.reading = nil
        if step != .working { step = .ready }
        _ = await reading?.stop()
    }

    // MARK: 회의에서 등록

    /// 켜 두었을 때만 묻는다. 화상으로 들린 목소리, 이미 충분히 등록한 목소리, 예시 회의의 만든 목소리는 묻지 않는다.
    func ask(_ speaker: Speaker, in item: MeetingItem) {
        guard voice.isOn, !speaker.isRemote, item.summary?.model != SampleMeeting.maker, voice.samples.count < MyVoice.most, VoiceEnroller.canEnroll(speaker, of: item.transcript) else { return }
        let asked = Question(meeting: item.id, speaker: speaker, transcript: item.transcript, folder: item.folder)
        Task {
            // 이름을 고르던 창이 닫히는 중에는 알림이 뜨지 않는다
            try? await Task.sleep(for: .milliseconds(500))
            question = asked
        }
    }

    func remember(_ question: Question) async {
        do {
            try await enroller.enroll(question.speaker, of: question.transcript, in: question.folder)
            voice = store.load()
        } catch {
            notice = Self.text(error)
        }
    }

    private static func text(_ error: any Error) -> String {
        error is VoiceEnroller.Problem ? error.localizedDescription : "목소리를 등록하지 못했습니다. 처음 한 번은 인터넷이 필요합니다. \(error.localizedDescription)"
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { notice = "저장하지 못했습니다. \(error.localizedDescription)" }
        voice = store.load()
    }

    /// 시험할 때는 NOTETAKER_FAKE_VOICE 파일을 마이크 대신 쓴다. 시뮬레이터의 마이크는 맥의 마이크라 켜지 않는다.
    private static func source() -> any AudioSource {
        #if DEBUG || targetEnvironment(simulator)
        if let path = ProcessInfo.processInfo.environment["NOTETAKER_FAKE_VOICE"] { return FileAudioSource(track: .mic, url: URL(filePath: path)) }
        #endif
        #if targetEnvironment(simulator)
        return FileAudioSource(track: .mic, url: URL(filePath: "/dev/null"))
        #else
        return MicrophoneSource()
        #endif
    }
}
