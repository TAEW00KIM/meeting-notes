import NotetakerKit
import Observation
import UIKit
import AVFoundation

/// 지금 녹음 중인 회의. 마이크 하나로 녹음하고, 전화나 다른 앱이 마이크를 가져가면 멈췄다가 잇는다.
@Observable @MainActor
final class Recorder {
    private(set) var meeting: Meeting
    let folder: MeetingStore.Folder
    private(set) var segments: [Segment] = []
    private(set) var drafts: [Speaker: String] = [:]
    private(set) var level = 0.0
    /// 녹음하지 못하는 까닭
    private(set) var problem: String?
    private(set) var isDenied = false
    private(set) var warning: String?
    /// 주변이 시끄럽다는 안내. 1분 뒤에 스스로 사라진다
    private(set) var noise: String?
    /// 녹음하면서 글을 보일 수 없다. 저장하는 글은 끝난 뒤 만들므로 녹음에는 지장이 없다
    private(set) var lacksLiveText = false
    private(set) var isStopping = false
    private(set) var isPaused = false
    /// 전화나 다른 앱 때문에 멈춘 것
    private(set) var isInterrupted = false
    private(set) var isWaiting = false
    var memo = "" { didSet { scheduleMemoSave() } }
    /// 녹음한 시간(초)
    private(set) var elapsed = 0

    @ObservationIgnored private let store: MeetingStore
    @ObservationIgnored private let source: any AudioSource
    @ObservationIgnored private var session: RecordingSession?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var memoSave: Task<Void, Never>?
    @ObservationIgnored private var lastSound = ContinuousClock.now
    /// 소리가 끊겨 다시 켜 본 횟수. 소리가 돌아오면 0
    @ObservationIgnored private var retries = 0
    @ObservationIgnored private var lastRetry = ContinuousClock.now
    @ObservationIgnored private var change: Task<Void, Never>?
    @ObservationIgnored private let status = LiveStatus()

    init(meeting: Meeting, folder: MeetingStore.Folder, store: MeetingStore, source: any AudioSource) {
        self.meeting = meeting
        self.folder = folder
        self.store = store
        self.source = source
        draft = AttendeeDraft(attendees: meeting.attendees)
    }

    var wantsSummary: Bool {
        get { meeting.wantsSummary }
        set { meeting.wantsSummary = newValue; saveMeeting() }
    }

    var staysLocal: Bool {
        get { meeting.staysLocal ?? true }
        set { meeting.staysLocal = newValue; saveMeeting() }
    }

    var people: Int? {
        get { meeting.people }
        set { meeting.people = newValue; saveMeeting() }
    }

    /// 참석자. 치던 글은 넣거나 녹음을 마칠 때 회의에 적는다
    var draft: AttendeeDraft {
        didSet {
            guard draft.attendees != oldValue.attendees else { return }
            meeting.attendees = draft.attendees
            saveMeeting()
        }
    }

    private func saveMeeting() {
        do { try store.save(meeting, in: folder) } catch { warning = "설정을 저장하지 못했습니다. \(error.localizedDescription)" }
    }

    /// 지금 시각을 메모에 적어 둔다.
    func markMoment() {
        if !memo.isEmpty, !memo.hasSuffix("\n") { memo += "\n" }
        memo += "[\(Timecode.string(Double(elapsed)))] "
    }

    func start() async {
        guard !isStopping else { return }
        let session = RecordingSession(chunkDirectory: folder.chunks, glossary: store.glossary) { [weak self] event in await self?.receive(event) }
        self.session = session
        warning = RoomLeft.warning(at: folder.url, tracks: 1)
        status.start(title: meeting.title)
        tasks.append(Task { [weak self] in
            var count = 0
            while !Task.isCancelled {
                await self?.tick(count)
                count += 1
                try? await Task.sleep(for: .seconds(1))
            }
        })
        tasks.append(Task { [weak self] in
            for await (type, options) in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification).map(Self.interruption) {
                switch AVAudioSession.InterruptionType(rawValue: type) {
                case .began: await self?.interrupted()
                case .ended: if AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) { await self?.interruptionEnded() }
                default: break
                }
            }
        })
        tasks.append(Task { [weak self] in
            // 소리를 다루는 시스템 프로세스가 죽었다 살아났다. 마이크를 새로 연다
            for await _ in NotificationCenter.default.notifications(named: AVAudioSession.mediaServicesWereResetNotification).map({ _ in () }) { await self?.session?.restartSources() }
        })
        tasks.append(Task { [weak self] in
            // 통화가 끝났다는 알림은 오지 않을 수 있다. 앱을 다시 열면 이어 본다
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification).map({ _ in () }) { await self?.interruptionEnded() }
        })
        Task.detached(priority: .background) { await LocalSpeakerSeparator.prefetch() }
        isWaiting = true
        defer { isWaiting = false }
        // 켜지 못했으면 멈춘 것으로 둔다. 시간만 흐르면 녹음되는 것처럼 보인다
        if await !open(session) { await hold(session) }
    }

    /// 마이크를 처음 켠다. 앞서 켜지 못했거나 저장에 실패해 빠졌을 때도 쓴다.
    /// - Returns: 켰으면 true. 켜는 사이 녹음을 마쳤어도 true다
    private func open(_ session: RecordingSession) async -> Bool {
        do {
            try await session.add(source)
            lastSound = .now
            return true
        } catch is RecordingSession.Stopped {
            return true
        } catch {
            problem = error.localizedDescription
            if case CaptureError.microphoneDenied = error { isDenied = true }
            return false
        }
    }

    private func hold(_ session: RecordingSession) async {
        await session.pause(briefly: true)
        isPaused = true
        level = 0
        await status.show(.paused, elapsed: session.elapsed)
    }

    private nonisolated static func interruption(_ notification: Notification) -> (UInt, UInt) {
        (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? .max, notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
    }

    private func tick(_ count: Int) async {
        guard let session else { return }
        elapsed = await Int(session.elapsed)
        guard !isPaused, !isStopping, !isWaiting else { return }
        // 저장할 수 없으면(공간 부족) 다시 켜도 소용없다. 멈춘 것으로 보이고 알린다
        guard await session.hasSource else {
            await hold(session)
            return await status.show(.paused, elapsed: session.elapsed, alert: "녹음이 멈췄습니다. 회의노트를 열어 확인해 주세요.")
        }
        // 조용해도 소리 토막은 계속 온다. 끊겼으면 마이크가 멈춘 것이다. 돌아올 때까지 간격을 늘려 가며 다시 켠다
        let now = ContinuousClock.now
        guard now - lastSound > .seconds(6) else {
            if retries > 0 {
                retries = 0
                problem = nil
                warning = "마이크가 잠깐 끊겼다가 돌아왔습니다. 끊긴 동안은 녹음되지 않았습니다."
                await status.show(.recording, elapsed: session.elapsed)
            } else if count > 0, count.isMultiple(of: 60) {
                await status.show(.recording, elapsed: session.elapsed)
            }
            return
        }
        guard retries == 0 || now - lastRetry > .seconds(min(60, 6 << min(retries, 4))) else { return }
        retries += 1
        lastRetry = now
        warning = "마이크에서 소리가 들어오지 않아 다시 켜고 있습니다."
        await session.restartSources()
        // 한 번에 돌아오지 않으면 잠금 화면에도 알린다
        if retries == 2 { await status.show(.silent, elapsed: session.elapsed, alert: "마이크에서 소리가 들어오지 않습니다. 회의노트를 열어 확인해 주세요.") }
    }

    // MARK: 멈춤과 이어 하기

    func togglePause() async { await setPaused(!isPaused, byInterruption: false) }

    private func interrupted() async {
        guard !isPaused, !isStopping else { return }
        await setPaused(true, byInterruption: true)
    }

    /// 사용자가 스스로 멈춘 것은 통화가 끝나도 이어 하지 않는다.
    private func interruptionEnded() async {
        guard isInterrupted, !isStopping else { return }
        await setPaused(false, byInterruption: true)
    }

    /// 단추, 잠금 화면, 전화가 거의 함께 올 수 있어 하나씩 처리한다.
    private func setPaused(_ paused: Bool, byInterruption: Bool) async {
        let previous = change
        let task = Task {
            await previous?.value
            await apply(paused, byInterruption: byInterruption)
        }
        change = task
        await task.value
    }

    private func apply(_ paused: Bool, byInterruption: Bool) async {
        guard let session, !isStopping, paused != isPaused else { return }
        if paused {
            isPaused = true
            isInterrupted = byInterruption
            level = 0
            await session.pause(briefly: byInterruption)
        } else {
            problem = nil
            warning = nil
            isDenied = false
            retries = 0
            await session.resume()
            // 켤 마이크가 없으면 resume은 아무 일도 하지 않는다
            if await !session.hasSource { _ = await open(session) }
            lastSound = .now
            // 통화 중이면 마이크가 켜지지 않는다. 시간만 흐르지 않게 도로 멈춘다
            if problem != nil {
                await session.pause(briefly: true)
                if !isDenied { problem = nil }
                warning = isDenied ? nil : "마이크를 켜지 못했습니다. 통화나 다른 앱의 녹음이 끝난 뒤 이어서 녹음을 눌러 주세요."
                if byInterruption { return await status.show(.paused, elapsed: session.elapsed, alert: "녹음이 멈춰 있습니다. 통화가 끝났으면 이어서 녹음을 눌러 주세요.") }
            } else {
                isPaused = false
                isInterrupted = false
            }
        }
        await status.show(isPaused ? .paused : .recording, elapsed: session.elapsed)
    }

    /// - Returns: 남은 녹음이 있으면 true
    func stop() async -> Bool {
        isStopping = true
        for task in tasks { task.cancel() }
        await session?.stop()
        session = nil
        memoSave?.cancel()
        try? store.saveMemo(memo, in: folder)
        let chunks = AudioChunk.list(in: folder.chunks)
        meeting.status = .waiting
        meeting.attendees = draft.settled
        meeting.duration = chunks.map { $0.offset + $0.duration }.max() ?? 0
        try? store.save(meeting, in: folder)
        await status.end(elapsed: meeting.duration, isSaved: !chunks.isEmpty)
        return !chunks.isEmpty
    }

    private func receive(_ event: RecordingSession.Event) {
        switch event {
        case .level(_, let value):
            lastSound = .now
            if !isPaused { level = value }
        case .transcript(.draft(let speaker, let text)):
            drafts[speaker] = text
        case .transcript(.final(let segment)):
            var segment = segment
            segment.id = segments.count + 1
            segments.append(segment)
        case .warning:
            // 이 세션이 알리는 문제는 실시간 받아쓰기를 켜지 못한 것 하나다
            lacksLiveText = true
        case .noisy(let message):
            noise = message
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                self?.noise = nil
            }
        case .failed(_, let message):
            problem = message
        }
    }

    private func scheduleMemoSave() {
        memoSave?.cancel()
        memoSave = Task {
            try? await Task.sleep(for: Typing.pause)
            if !Task.isCancelled { saveMemo() }
        }
    }

    /// 치던 메모를 지금 저장한다. 바뀐 것이 없으면 아무 일도 하지 않는다.
    func saveMemo() {
        guard memoSave != nil else { return }
        do {
            try store.saveMemo(memo, in: folder)
            memoSave?.cancel()
            memoSave = nil
        } catch {
            warning = "메모를 저장하지 못했습니다. \(error.localizedDescription)"
        }
    }
}
