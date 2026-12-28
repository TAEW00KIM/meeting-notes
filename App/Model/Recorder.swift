import AppKit
import NotetakerKit
import Observation

/// 지금 녹음 중인 회의. 화면에 보일 글과 소리 크기를 들고 있다.
@Observable @MainActor
final class Recorder {
    private(set) var meeting: Meeting
    let folder: MeetingStore.Folder
    /// 큰 창에 보이는 글. 창이 가려진 동안에는 그대로 두었다가, 다시 보이면 한 번에 맞춘다
    private(set) var segments: [Segment] = []
    private(set) var drafts: [Speaker: String] = [:]
    /// 지금까지 받은 글. 보이는지와 상관없이 쌓는다
    @ObservationIgnored private var heardText: (segments: [Segment], drafts: [Speaker: String]) = ([], [:])
    /// 큰 창이 조금이라도 보이는지. 녹음과 받아쓰기는 이 값을 보지 않는다
    var isWindowVisible = true { didSet { if isWindowVisible { showText() } } }
    private(set) var levels: [Track: Double] = [:]
    /// 트랙별로 녹음하지 못하는 까닭
    private(set) var problems: [Track: String] = [:]
    private(set) var warning: String?
    /// 주변이 시끄럽다는 안내. 1분 뒤에 스스로 사라진다
    private(set) var noise: String?
    /// 소리가 한 번이라도 들어온 트랙
    private(set) var heard: Set<Track> = []
    private(set) var isStopping = false
    /// 잠깐 멈춤. 마이크와 시스템 소리를 실제로 끈다.
    private(set) var isPaused = false
    private(set) var isChangingPause = false
    /// 이번 녹음 동안 작은 창을 띄우지 않는다
    var hidesMini = false
    /// 권한 창에 답하기를 기다리는 트랙
    private(set) var waiting: Track?
    var memo = "" { didSet { scheduleMemoSave() } }
    /// 녹음한 시간(초). 메뉴 막대에서 Text(style: .timer)를 쓰면 화면이 끝없이 다시 그려져서 직접 센다.
    private(set) var elapsed = 0
    /// 맥 소리가 들어오지 않는 동안, 소리 출력을 열어 둔 다른 앱
    private(set) var soundApps: [String] = []

    /// 권한이 꺼져 있어도 오류 없이 무음만 들어온다. 그래서 한동안 무음이면 알려 준다.
    var isMissingMacSound: Bool { elapsed >= 10 && !isPaused && problems[.system] == nil && waiting == nil && !heard.contains(.system) }

    @ObservationIgnored private let store: MeetingStore
    @ObservationIgnored private var session: RecordingSession?
    @ObservationIgnored private var memoSave: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var wakeWatcher: Task<Void, Never>?
    @ObservationIgnored private var activity: (any NSObjectProtocol)?

    init(meeting: Meeting, folder: MeetingStore.Folder, store: MeetingStore) {
        self.meeting = meeting
        self.folder = folder
        self.store = store
        draft = AttendeeDraft(attendees: meeting.attendees)
    }

    var wantsSummary: Bool {
        get { meeting.wantsSummary }
        set {
            meeting.wantsSummary = newValue
            try? store.save(meeting, in: folder)
        }
    }

    /// 이 맥에서만 받아쓰면 녹음이 밖으로 나가지 않는다.
    var staysLocal: Bool {
        get { meeting.staysLocal ?? true }
        set {
            meeting.staysLocal = newValue
            try? store.save(meeting, in: folder)
        }
    }

    /// 화상 상대 쪽에서 말하는 사람 수. nil이면 끝난 뒤 알아서 센다.
    var remotePeople: Int? {
        get { meeting.remotePeople }
        set {
            meeting.remotePeople = newValue
            try? store.save(meeting, in: folder)
        }
    }

    /// 마이크로 말하는 사람 수. nil이면 끝난 뒤 알아서 센다.
    var people: Int? {
        get { meeting.people }
        set {
            meeting.people = newValue
            try? store.save(meeting, in: folder)
        }
    }

    /// 참석자. 치던 글은 넣거나 녹음을 마칠 때 회의에 적는다.
    var draft: AttendeeDraft {
        didSet {
            guard draft.attendees != oldValue.attendees else { return }
            meeting.attendees = draft.attendees
            try? store.save(meeting, in: folder)
        }
    }

    /// 지금 시각을 메모에 적어 둔다.
    func markMoment() {
        if !memo.isEmpty, !memo.hasSuffix("\n") { memo += "\n" }
        memo += "[\(Timecode.string(Double(elapsed)))] "
    }

    func start() async {
        guard !isStopping else { return }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "회의를 녹음하는 중")
        let session = RecordingSession(chunkDirectory: folder.chunks, glossary: store.glossary) { [weak self] event in
            await self?.receive(event)
        }
        self.session = session
        warning = RoomLeft.warning(at: folder.url, tracks: 2)
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.elapsed = await Int(session.elapsed)
                if self?.isMissingMacSound == true { self?.soundApps = MacAudioOutput.apps }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        Task.detached(priority: .background) { await LocalSpeakerSeparator.prefetch() }
        for source in Self.sources() {
            guard !isStopping else { return }
            waiting = source.track
            defer { waiting = nil }
            do {
                try await session.add(source)
            } catch is RecordingSession.Stopped {
                return
            } catch {
                problems[source.track] = error.localizedDescription
            }
        }
        guard !isStopping else { return }
        wakeWatcher = Task {
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification).map({ _ in () }) {
                await session.restartSources()
            }
        }
    }

    func togglePause() async {
        guard let session, !isStopping, !isChangingPause else { return }
        isChangingPause = true
        defer { isChangingPause = false }
        if isPaused {
            isPaused = false
            await session.resume()
        } else {
            isPaused = true
            await session.pause()
            levels = [:]
        }
    }

    /// - Returns: 남은 녹음이 있으면 true
    func stop() async -> Bool {
        isStopping = true
        wakeWatcher?.cancel()
        ticker?.cancel()
        await session?.stop()
        session = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        memoSave?.cancel()
        try? store.saveMemo(memo, in: folder)
        let chunks = AudioChunk.list(in: folder.chunks)
        meeting.status = .waiting
        meeting.attendees = draft.settled
        meeting.duration = chunks.map { $0.offset + $0.duration }.max() ?? 0
        try? store.save(meeting, in: folder)
        return !chunks.isEmpty
    }

    func receive(_ event: RecordingSession.Event) {
        switch event {
        case .level(let track, let level):
            guard !isPaused else { return }
            levels[track] = level
            if level > 0.05, !heard.contains(track) { heard.insert(track) }
        case .transcript(.draft(let speaker, let text)):
            heardText.drafts[speaker] = text
            if isWindowVisible { drafts = heardText.drafts }
        case .transcript(.final(let segment)):
            var segment = segment
            segment.id = heardText.segments.count + 1
            heardText.segments.append(segment)
            if isWindowVisible { segments = heardText.segments }
        case .warning(let message):
            warning = message
        case .noisy(let message):
            noise = message
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                self?.noise = nil
            }
        case .failed(let track, let message):
            problems[track] = message
        }
    }

    private func showText() {
        if segments != heardText.segments { segments = heardText.segments }
        if drafts != heardText.drafts { drafts = heardText.drafts }
    }

    private func scheduleMemoSave() {
        memoSave?.cancel()
        memoSave = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            do { try store.saveMemo(memo, in: folder) } catch { warning = "메모를 저장하지 못했습니다. \(error.localizedDescription)" }
        }
    }

    /// 시험할 때는 NOTETAKER_FAKE_AUDIO 폴더의 mic.wav와 system.wav를 마이크 대신 쓴다.
    private static func sources() -> [any AudioSource] {
        if let path = ProcessInfo.processInfo.environment["NOTETAKER_FAKE_AUDIO"] {
            let folder = URL(filePath: path)
            let delay = ProcessInfo.processInfo.environment["NOTETAKER_FAKE_DELAY"].flatMap(Double.init) ?? 0
            return Track.allCases.map { FileAudioSource(track: $0, url: folder.appending(path: "\($0.rawValue).wav"), delay: delay) }
        }
        return [MicrophoneSource(), SystemAudioSource()]
    }
}
