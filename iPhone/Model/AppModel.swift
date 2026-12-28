import NotetakerKit
import Observation
import Speech
import UIKit
import UniformTypeIdentifiers

@Observable @MainActor
final class AppModel {
    private(set) var items: [MeetingItem] = []
    /// 최근 삭제에 있는 회의
    private(set) var deleted: [DeletedMeeting] = []
    private(set) var recorder: Recorder?
    /// 열어 둔 화면
    var path: [Route] = []
    var query = ""
    var showsRecorder = false
    /// 가져올지 묻는 중인 파일
    var importing: ImportRequest?
    /// 사용자가 방금 한 일이 실패했을 때 알림으로 보인다.
    var alert: String?

    let store: MeetingStore
    let player = Player()
    let owner = OwnerVoice()
    @ObservationIgnored private let keys: any KeyStore = KeychainKeyStore()
    @ObservationIgnored private lazy var processor = MeetingProcessor(store: store, separator: PhoneSeparator(), owner: OwnerFinder(usesGPU: false))
    @ObservationIgnored private let work = ContinuedWork()
    /// 맥으로 보내고 맥의 정리를 받는 일
    @ObservationIgnored private(set) lazy var mac = MacOutbox(model: self)
    @ObservationIgnored private var queue: Task<Void, Never>?
    /// 치는 중이라 아직 저장하지 않은 메모
    @ObservationIgnored private var typedMemos: [UUID: String] = [:]
    /// 화면에는 있지만 디스크에 적지 못한 것. 저장할 기회가 올 때마다 다시 적는다
    @ObservationIgnored private var unsaved: [UUID: Parts] = [:]

    /// 읽어 오기만 한다. 하다 만 일은 `launch`가 잇는다.
    init(store: MeetingStore = .standard) {
        self.store = store
        Consent.settle()
        consents = Set(Consent.allCases.filter(\.isGiven))
        isNew = Setting.store.bool(forKey: Setting.isNew)
        GeminiProvider.forgetOldDefault(in: Setting.store, key: Setting.model)
        Setting.store.register(defaults: [Setting.summarizes: true, Setting.usesGemini: true, Setting.showsOnMac: Consent.icloud.isGiven, Setting.summarizesOnMac: true, Setting.model: GeminiProvider.defaultModel])
        reload()
        deleted = store.deleted()
    }

    /// 앱을 켤 때 한 번 부른다.
    func launch() {
        RecordingControls.togglePause = { [weak self] in
            guard let recorder = self?.recorder else { return await LiveStatus.clear() }
            await recorder.togglePause()
        }
        RecordingControls.finish = { [weak self] in
            guard self?.recorder != nil else { return await LiveStatus.clear() }
            await self?.stopRecording()
        }
        Task { await LiveStatus.clear() }
        Task { [ids = items.map(\.id.uuidString)] in await BackgroundCourier.shared.keepOnly(Set(ids)) }
        // 녹음하다가 앱이 죽었거나 처리하다 멈춘 회의를 이어서 한다
        for item in items { finishWork(on: item) }
        clearExpired()
        mac.start()
        Task { [weak self] in
            // 앱을 끄지 않고 오래 쓰기도 하므로 다시 열 때마다 본다
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification).map({ _ in () }) {
                self?.saveTyped()
                self?.clearExpired()
                self?.mac.now()
            }
        }
        // 앱을 내리고 바로 밀어서 끌 수 있다. 알림을 받은 그 자리에서 저장한다
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.saveTyped()
                self?.mac.now()
            }
        }
        #if DEBUG
        // 파일 고르는 창은 시험에서 누를 수 없어, 고른 뒤부터 시험한다
        if let path = ProcessInfo.processInfo.environment["NOTETAKER_IMPORT"] { askToImport(URL(filePath: path)) }
        if let path = ProcessInfo.processInfo.environment["NOTETAKER_IMPORT_NOW"] { importFile(ImportRequest(url: URL(filePath: path), staysLocal: false)) }
        #endif
    }

    func item(_ id: UUID?) -> MeetingItem? { items.first { $0.id == id } }

    // MARK: 녹음

    func startRecording() {
        guard recorder == nil else { return showsRecorder = true }
        let title = "\(Date.now.formatted(.dateTime.month().day())) 회의"
        let meeting = Meeting(title: title, status: .recording, wantsSummary: Setting.store.bool(forKey: Setting.summarizes), staysLocal: !Setting.store.bool(forKey: Setting.usesGemini))
        do {
            // 폴더보다 먼저 정한다. 뒤에서 실패하면 빈 회의가 목록에 남는다
            let source = try Self.source()
            let folder = try store.create(meeting)
            player.close()
            let recorder = Recorder(meeting: meeting, folder: folder, store: store, source: source)
            self.recorder = recorder
            showsRecorder = true
            Task { await recorder.start() }
        } catch {
            alert = "녹음을 시작하지 못했습니다. \(error.localizedDescription)"
        }
    }

    func stopRecording() async {
        guard let recorder, !recorder.isStopping else { return }
        let hasSound = await recorder.stop()
        self.recorder = nil
        showsRecorder = false
        await CaptureStatus.shared.stopAll()
        guard hasSound else { return discard(recorder) }
        let item = MeetingItem(meeting: recorder.meeting, folder: recorder.folder, memo: recorder.memo)
        items.insert(item, at: 0)
        if store.memo(in: item.folder) != item.memo { unsaved[item.id] = .memo }
        path = [.meeting(item.id)]
        enqueue(item.id)
    }

    /// 소리가 하나도 없는 녹음은 지운다. 메모를 적었으면 남긴다.
    private func discard(_ recorder: Recorder) {
        let reason = recorder.problem.map { " \($0)" } ?? ""
        if recorder.memo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try? store.moveToTrash(recorder.folder)
            alert = "녹음된 소리가 없어 회의를 만들지 않았습니다.\(reason)"
        } else {
            var meeting = recorder.meeting
            meeting.status = .ready
            meeting.problem = "녹음된 소리가 없어 메모만 남겼습니다.\(reason)"
            items.insert(MeetingItem(meeting: meeting, folder: recorder.folder, memo: recorder.memo), at: 0)
            save(meeting.id, [.meeting, .memo])
            path = [.meeting(meeting.id)]
        }
    }

    private struct NoFakeAudio: LocalizedError { let errorDescription: String? = "시뮬레이터에서는 가짜 소리로만 녹음합니다." }

    /// 시험할 때는 NOTETAKER_FAKE_AUDIO 파일을 마이크 대신 쓴다. 시뮬레이터의 마이크는 맥의 마이크라 절대 켜지 않는다.
    private static func source() throws -> any AudioSource {
        #if DEBUG || targetEnvironment(simulator)
        if let path = ProcessInfo.processInfo.environment["NOTETAKER_FAKE_AUDIO"] { return FileAudioSource(track: .mic, url: URL(filePath: path)) }
        #endif
        #if targetEnvironment(simulator)
        throw NoFakeAudio()
        #else
        return MicrophoneSource()
        #endif
    }

    // MARK: 가져오기와 처리

    static let importTypes: [UTType] = [.audio, .movie]

    /// 보낼지 말지를 정한 뒤에 가져온다.
    func askToImport(_ url: URL) { importing = ImportRequest(url: url, staysLocal: !Setting.store.bool(forKey: Setting.usesGemini)) }

    func importFile(_ request: ImportRequest) {
        let url = request.url
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
        guard let type, Self.importTypes.contains(where: type.conforms) else {
            return alert = "\(url.lastPathComponent)은 녹음 파일이 아니어서 가져오지 않았습니다."
        }
        do {
            let (meeting, folder) = try store.importFile(url, wantsSummary: Setting.store.bool(forKey: Setting.summarizes), people: request.people, staysLocal: request.staysLocal)
            // 공유 메뉴로 받은 파일은 시스템이 앱의 Inbox에 복사해 둔 것이다. 회의 폴더로 옮겼으니 지운다
            if url.deletingLastPathComponent().lastPathComponent == "Inbox", url.path.hasPrefix(URL.documentsDirectory.path) || url.path.hasPrefix(URL.temporaryDirectory.path) {
                try? FileManager.default.removeItem(at: url)
            }
            items.insert(MeetingItem(meeting: meeting, folder: folder), at: 0)
            items.sort { $0.meeting.startedAt > $1.meeting.startedAt }
            path = [.meeting(meeting.id)]
            enqueue(meeting.id)
        } catch {
            alert = "\(url.lastPathComponent) 파일을 가져오지 못했습니다. \(error.localizedDescription)"
        }
    }

    /// 하다 만 일이 있으면 이어서 한다.
    private func finishWork(on item: MeetingItem) {
        guard item.meeting.status != .ready else { return }
        if item.meeting.unfinished == .summary { enqueueSummary(item.id) } else { enqueue(item.id, redo: item.meeting.unfinished == .redo) }
    }

    private func enqueue(_ id: UUID, redo: Bool = false) {
        run(id) { [processor] item, provider, engines, update in
            _ = await processor.process(item.meeting, in: item.folder, provider: provider, engines: engines, redo: redo, expectsCloud: Consent.google.isGiven, onUpdate: update)
        }
    }

    private func run(_ id: UUID, _ job: @escaping (MeetingItem, (any SummaryProvider)?, SpeechEngines, @escaping MeetingProcessor.Update) async -> Void) {
        let previous = queue
        work.begin(item(id)?.meeting.title ?? "")
        queue = Task {
            await previous?.value
            defer { work.finish() }
            guard let item = item(id) else { return }
            await job(item, provider(for: id), engines(for: id)) { meeting, progress in await self.apply(meeting, progress) }
            // Gemini로 받아쓰지 못했으면 받아 둔 조각의 답을 남긴다. 다시 할 때 그만큼 덜 보낸다
            let meeting = self.item(id)?.meeting
            BackgroundCourier.shared.forget(id.uuidString, keepsAnswers: meeting?.staysLocal == false && meeting?.engine != .gemini)
        }
    }

    /// 전송이 끝나 시스템이 깨웠다. 남은 일을 할 시간을 청한다.
    func keepWorking() { work.hold() }

    /// 소리에서 다시 받아쓰고 사람을 나누고 정리한다.
    /// - Parameter attendees: nil이면 적어 둔 참석자를 그대로 쓴다.
    func retranscribe(_ id: UUID, people: Int?, attendees: Attendees? = nil, staysLocal: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].meeting.status == .ready, savedAll(id) else { return }
        // 이 아이폰에서만으로 바꿨으면 남아 있는 전송과 답부터 치운다
        if staysLocal {
            BackgroundCourier.shared.forget(id.uuidString)
            mac.withdraw(id)
        }
        items[index].meeting.status = .waiting
        items[index].meeting.unfinished = .redo
        items[index].meeting.people = people
        if let attendees { items[index].meeting.attendees = attendees }
        items[index].meeting.staysLocal = staysLocal
        items[index].meeting.problem = nil
        // 앱이 꺼져도 다시 켰을 때 이어 하도록 적어 둔다
        attempt { try Outbound.mark(id, staysLocal: staysLocal) { try store.save(items[index].meeting, in: items[index].folder) } }
        enqueue(id, redo: true)
    }

    func resummarize(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].meeting.status == .ready else { return }
        guard Outbound.allows(items[index].meeting) else { return alert = LocalOnly().localizedDescription }
        guard route.audio else { return alert = hasKey ? NotAllowed(consent: .google).localizedDescription : SummaryError.missingKey.localizedDescription }
        guard savedAll(id) else { return }
        items[index].meeting.status = .summarizing
        items[index].meeting.unfinished = .summary
        attempt { try store.save(items[index].meeting, in: items[index].folder) }
        enqueueSummary(id)
    }

    /// 이 회의의 녹음과 글을 밖으로 보낼지 바꾼다. 처리하는 중에 켜면 가고 있던 전송도 거둔다. 이미 한 정리는 그대로 둔다.
    func setStaysLocal(_ id: UUID, _ staysLocal: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].meeting.staysLocal = staysLocal
        if !staysLocal, items[index].meeting.problem == LocalOnly().localizedDescription { items[index].meeting.problem = nil }
        Outbound.mark(id, staysLocal: staysLocal) { save(id, .meeting) }
        if staysLocal {
            BackgroundCourier.shared.forget(id.uuidString)
            mac.withdraw(id)
        } else { mac.soon() }
    }

    private func enqueueSummary(_ id: UUID) {
        run(id) { [processor] item, provider, _, update in
            _ = await processor.resummarize(item.meeting, in: item.folder, provider: provider ?? NoKey(), onUpdate: update)
        }
    }

    /// 기다리는 사이 키를 지웠을 때. 정리하지 못한 까닭을 남기고 끝낸다.
    private nonisolated struct NoKey: SummaryProvider {
        func summarize(_ request: SummaryRequest) async throws -> MeetingSummary { throw SummaryError.missingKey }
    }

    private func apply(_ meeting: Meeting, _ progress: Double?) {
        guard let index = items.firstIndex(where: { $0.id == meeting.id }) else { return }
        var meeting = meeting
        // 처리하는 동안 사용자가 바꾼 제목은 지킨다
        let isRenamed = items[index].meeting.titleIsCustom && meeting.title != items[index].meeting.title
        if isRenamed {
            meeting.title = items[index].meeting.title
            meeting.titleIsCustom = true
        }
        // 진행률 알림은 순서가 뒤바뀔 수 있어, 이미 다음 단계로 넘어갔으면 버린다
        if meeting.status == .transcribing, [.summarizing, .ready].contains(items[index].meeting.status) { return }
        let changed = items[index].meeting.status != meeting.status
        // 보낼지는 사람만 바꾼다
        meeting.staysLocal = items[index].meeting.staysLocal
        items[index].meeting = meeting
        items[index].progress = meeting.status == .transcribing ? progress : nil
        work.update(meeting.status == .transcribing ? 0.1 + (progress ?? 0) * 0.6 : meeting.status == .summarizing ? 0.95 : 0)
        if changed { load(&items[index]) }
        guard meeting.status == .ready else { return }
        // 저장 공간이 모자라 끝났다는 것을 적지 못했다. 디스크에는 하다 만 회의로 남아 있다
        if store.meeting(in: items[index].folder)?.status != .ready { unsaved[meeting.id, default: []].insert(.ending) }
        if isRenamed { save(meeting.id, .meeting) }
        mac.now()
    }

    // MARK: 맥

    /// 맥이 다시 한 정리로 바꾼다.
    /// - Returns: 다 쓴 것이면 true. 처리하는 중이거나 적지 못한 글이 있어 다음에 다시 볼 것이면 false
    func take(_ returned: PhoneMail.Returned) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == returned.meeting }) else { return true }
        guard items[index].meeting.status == .ready, unsaved[returned.meeting] == nil else { return false }
        do {
            guard try store.apply(returned, in: items[index].folder) else { return true }
        } catch { return false }
        if let meeting = store.meeting(in: items[index].folder) { items[index].meeting = meeting }
        load(&items[index])
        return true
    }

    // MARK: Gemini

    private var fakeServer: URL? {
        #if DEBUG
        // 전송이 끝나 시스템이 앱을 뒤에서 깨우면 환경 변수가 없다. 그 경우까지 시험할 때는 설정값으로 준다
        return (ProcessInfo.processInfo.environment["NOTETAKER_ENDPOINT"] ?? UserDefaults.standard.string(forKey: "NOTETAKER_ENDPOINT")).flatMap(URL.init(string:))
        #else
        return nil
        #endif
    }

    /// 시험할 때(NOTETAKER_HOME)는 키체인의 진짜 키를 쓰지 않는다.
    private var key: String? {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if fakeServer != nil { return "fake-key" }
        if let key = environment["NOTETAKER_KEY"], !key.isEmpty { return key.trimmingCharacters(in: .whitespacesAndNewlines) }
        if environment["NOTETAKER_HOME"] != nil { return nil }
        #endif
        return keys.read()
    }

    private func engines(for id: UUID) -> SpeechEngines {
        guard allows(.google) else { return SpeechEngines(local: Self.onDevice) }
        let dispatch = Dispatch(BackgroundCourier.shared, prefix: id.uuidString)
        return SpeechEngines(
            cloud: key.map { AllowedRecognizer(inner: GeminiRecognizer(key: $0, endpoint: fakeServer ?? GeminiProvider.defaultEndpoint, retryDelays: fakeServer == nil ? [2, 6, 15] : [0.3], dispatch: dispatch), consent: .google) },
            local: Self.onDevice
        )
    }

    /// 새 받아쓰기 모델을 쓸 수 없는 아이폰에서는 키보드 받아쓰기에 쓰는 모델로 한다
    private static var onDevice: [any SpeechRecognizer] {
        #if DEBUG
        // 시뮬레이터에는 받아쓰기 모델이 없다. 화면의 길만 볼 때 쓴다
        if ProcessInfo.processInfo.environment["NOTETAKER_FAKE_EAR"] != nil { return [FakeEar()] }
        #endif
        return [DeviceRecognizer(inner: SpeechTranscriber.isAvailable ? AppleRecognizer() : DictationRecognizer())]
    }

    private func provider(for id: UUID) -> (any SummaryProvider)? {
        guard allows(.google) else { return nil }
        let chosen = Setting.store.string(forKey: Setting.model) ?? ""
        let dispatch = Dispatch(BackgroundCourier.shared, prefix: id.uuidString)
        return key.map {
            AllowedProvider(inner: GeminiProvider(key: $0, model: chosen.isEmpty ? GeminiProvider.defaultModel : chosen, endpoint: fakeServer ?? GeminiProvider.defaultEndpoint, dispatch: dispatch), consent: .google)
        }
    }

    // MARK: 허락

    private(set) var consents: Set<Consent> = []
    /// 처음 안내를 보일지
    private(set) var isNew = false

    func allows(_ consent: Consent) -> Bool { consents.contains(consent) }

    /// 거두면 맡겨 둔 전송도 거둔다.
    func set(_ consent: Consent, _ isGiven: Bool) {
        consent.set(isGiven)
        if isGiven { consents.insert(consent) } else { consents.remove(consent) }
        if consent == .google, !isGiven { for item in items { BackgroundCourier.shared.forget(item.id.uuidString) } }
        if consent == .icloud {
            Setting.store.set(isGiven, forKey: Setting.showsOnMac)
            mac.now()
        }
    }

    /// 지금 키와 허락으로 기기 밖에 나가게 되는 것. 보내는 쪽과 안내가 함께 본다
    var route: SendingText.Route {
        let usesGoogle = hasKey && allows(.google)
        return SendingText.Route(audio: usesGoogle, summary: usesGoogle ? .gemini : nil, icloud: MacOutbox.isOn)
    }

    func closeWelcome() {
        isNew = false
        Setting.store.set(false, forKey: Setting.isNew)
    }

    /// 예시 회의를 목록에 넣고 연다. 이미 있으면 그것을 연다.
    func openSample() {
        if let old = items.first(where: { $0.summary?.model == SampleMeeting.maker }) { return path = [.meeting(old.id)] }
        attempt("예시를 넣지 못했습니다.") {
            let id = try SampleMeeting.install(in: store)
            guard let (meeting, folder) = store.loadAll().first(where: { $0.0.id == id }) else { return }
            var item = MeetingItem(meeting: meeting, folder: folder)
            load(&item)
            items.insert(item, at: 0)
            path = [.meeting(id)]
        }
    }

    var hasKey: Bool { key != nil }
    func saveKey(_ key: String?) { attempt { try keys.save(key?.trimmingCharacters(in: .whitespacesAndNewlines)) } }
    func saveGlossary(_ text: String) -> Bool { attempt { try store.saveGlossary(text) } }

    // MARK: 듣기

    func play(_ item: MeetingItem, from start: Double) {
        guard canPlay() else { return }
        Task { await player.play(item, from: start) }
    }

    func togglePlay(_ item: MeetingItem) {
        guard canPlay() else { return }
        Task { await player.toggle(item) }
    }

    func skip(_ item: MeetingItem, by seconds: Double) {
        guard canPlay() else { return }
        Task { await player.skip(item, by: seconds) }
    }

    /// 녹음하는 동안 소리를 틀면 마이크가 끊긴다.
    private func canPlay() -> Bool {
        if recorder != nil { alert = "녹음하는 동안에는 들을 수 없습니다." }
        return recorder == nil
    }

    // MARK: 고치기

    func rename(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = items.firstIndex(where: { $0.id == id }), !title.isEmpty, title != items[index].meeting.title else { return }
        items[index].meeting.title = title
        items[index].meeting.titleIsCustom = true
        save(id, .meeting)
    }

    func renameSpeaker(_ speaker: Speaker, in id: UUID, to name: String) {
        // 정리하는 동안에는 처리하는 쪽이 옛 이름을 들고 있어 덮어쓴다
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].meeting.status == .ready, let old = items[index].meeting.names.label(speaker) else { return }
        items[index].meeting.names.set(name, for: speaker)
        let new = items[index].meeting.names.label(speaker) ?? old
        if let summary = items[index].summary { items[index].summary = SpeakerRenamer.rename(summary, from: old, to: new) }
        save(id, [.meeting, .summary])
        if new == SpeakerNames.me { owner.ask(speaker, in: items[index]) }
    }

    /// 문단에서 고친 문장들을 한 번에 저장한다.
    func edit(_ id: UUID, _ drafts: [SentenceDraft]) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].meeting.status == .ready else { return }
        var transcript = items[index].transcript
        for draft in drafts {
            transcript = TranscriptEditor.setText(draft.text, of: draft.id, in: transcript)
            transcript = TranscriptEditor.setSpeaker(draft.speaker, of: [draft.id], in: transcript)
        }
        guard transcript != items[index].transcript else { return }
        items[index].transcript = transcript
        save(id, .transcript)
    }

    /// 회의에서 붙였거나 적었던 이름. 최근 회의부터. 따로 저장하지 않고 이 아이폰의 회의에서 모은다
    var usedNames: [String] {
        var seen: Set<String> = []
        return Array(items.flatMap { $0.meeting.names.custom + $0.meeting.attendees.all }.filter { seen.insert($0).inserted }.prefix(20))
    }

    func setDone(_ id: UUID, action: Int, _ isDone: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }), var summary = items[index].summary, summary.actions.indices.contains(action) else { return }
        summary.actions[action].isDone = isDone
        items[index].summary = summary
        save(id, .summary)
    }

    /// 메모를 치는 동안 부른다. 화면이 멈춘 때를 골라 `saveMemo`를 부르지만, 그 전에 삭제하거나 앱을 내릴 수 있어 여기에도 둔다.
    func typeMemo(_ id: UUID, _ memo: String) { typedMemos[id] = memo }

    func saveMemo(_ id: UUID, _ memo: String) {
        typedMemos[id] = memo
        if takeMemo(id) { save(id, .memo) }
    }

    /// 치던 메모를 회의에 옮긴다.
    /// - Returns: 달라졌으면 true
    @discardableResult private func takeMemo(_ id: UUID) -> Bool {
        guard let memo = typedMemos.removeValue(forKey: id), let index = items.firstIndex(where: { $0.id == id }), items[index].memo != memo else { return false }
        items[index].memo = memo
        unsaved[id, default: []].insert(.memo)
        return true
    }

    /// 치던 글과 앞서 저장하지 못한 것을 지금 저장한다.
    func saveTyped() {
        recorder?.saveMemo()
        for id in Array(typedMemos.keys) { takeMemo(id) }
        for id in Array(unsaved.keys) { try? write(id) }
    }

    /// 다시 하면 디스크의 글을 읽어 온다. 저장하지 못한 것이 있으면 사라지므로 먼저 저장한다.
    private func savedAll(_ id: UUID) -> Bool {
        takeMemo(id)
        return attempt { try write(id) }
    }

    func delete(_ id: UUID) {
        guard let item = item(id), item.meeting.status == .ready else { return }
        takeMemo(id)
        do { try write(id) } catch {
            // 처리한 결과만 적지 못한 것이면 되살릴 때 바로잡는다. 저장 공간을 비우려고 삭제하는 것일 수 있어 막지 않는다
            if unsaved[id] != .ending { return alert = "마지막에 고친 글을 저장하지 못해 삭제하지 않았습니다. 저장 공간을 비운 뒤 다시 삭제해 주세요. \(error.localizedDescription)" }
        }
        if player.meeting == id { player.close() }
        BackgroundCourier.shared.forget(id.uuidString)
        attempt("삭제하지 못했습니다.") {
            try store.moveToDeleted(item.folder)
            path.removeAll { $0 == .meeting(id) }
            items.removeAll { $0.id == id }
            unsaved[id] = nil
            deleted = store.deleted()
        }
    }

    // MARK: 최근 삭제

    func restore(_ meeting: DeletedMeeting) {
        // 줄이 사라지는 사이 한 번 더 눌렀다
        guard deleted.contains(meeting) else { return }
        attempt("되살리지 못했습니다.") {
            var item = MeetingItem(meeting: meeting.meeting, folder: try store.restore(meeting))
            load(&item)
            // 삭제는 끝난 회의만 할 수 있다. 하다 만 것으로 적혀 있으면 끝났다고 적지 못한 것이다.
            // 글이 있으면 사람이 고쳤을 수 있어 다시 받아쓰지 않는다
            let isStale = item.meeting.status != .ready && !item.transcript.isEmpty
            if isStale {
                item.meeting.status = .ready
                item.meeting.unfinished = nil
                item.meeting.attempts = nil
            }
            items.append(item)
            items.sort { $0.meeting.startedAt > $1.meeting.startedAt }
            if isStale { save(item.id, .meeting) } else { finishWork(on: item) }
            mac.soon()
        }
        deleted = store.deleted()
    }

    func erase(_ meetings: [DeletedMeeting]) {
        for meeting in meetings { attempt("지우지 못했습니다.") { try store.erase(meeting) } }
        deleted = store.deleted()
    }

    private func clearExpired() {
        store.eraseExpired()
        deleted = store.deleted()
    }

    // MARK: 불러오기

    private func reload() {
        items = store.loadAll().map { meeting, folder in
            var item = MeetingItem(meeting: meeting, folder: folder)
            load(&item)
            return item
        }
    }

    private func load(_ item: inout MeetingItem) {
        item.transcript = store.transcript(in: item.folder)
        item.summary = store.summary(in: item.folder)
        // 처리하는 동안에도 메모는 쓸 수 있다. 저장하지 못한 메모를 디스크의 옛것으로 덮지 않는다
        if unsaved[item.id]?.contains(.memo) != true { item.memo = store.memo(in: item.folder) }
    }

    // MARK: 저장

    private struct Parts: OptionSet {
        let rawValue: Int
        static let meeting = Parts(rawValue: 1), transcript = Parts(rawValue: 2), summary = Parts(rawValue: 4), memo = Parts(rawValue: 8)
        /// 처리가 끝났다는 것. 사람이 고친 것이 아니다
        static let ending = Parts(rawValue: 16)
    }

    private func save(_ id: UUID, _ parts: Parts) {
        unsaved[id, default: []].formUnion(parts)
        attempt { try write(id) }
        mac.soon()
    }

    /// 아직 적지 못한 것을 적는다. 하나라도 실패하면 모두 남겨 두었다가 다시 적는다.
    private func write(_ id: UUID) throws {
        guard let parts = unsaved[id] else { return }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return unsaved[id] = nil }
        var item = items[index]
        if item.meeting.status == .ready, item.meeting.problem?.hasPrefix(MeetingProcessor.notSaved) == true { item.meeting.problem = nil }
        // 끝난 회의가 디스크에는 하다 만 것으로 남아 있으면, 다시 켤 때 새로 받아쓰면서 고친 글을 덮는다. 끝났다는 것부터 적는다
        if item.meeting.status == .ready || parts.contains(.meeting) { try store.save(item.meeting, in: item.folder) }
        if parts.contains(.transcript) { try store.save(item.transcript, in: item.folder) }
        if parts.contains(.summary), let summary = item.summary { try store.save(summary, in: item.folder) }
        if parts.contains(.memo) { try store.saveMemo(item.memo, in: item.folder) }
        try store.writeMarkdown(item.meeting, in: item.folder)
        items[index].meeting = item.meeting
        unsaved[id] = nil
    }

    @discardableResult private func attempt(_ failure: String = "저장하지 못했습니다.", _ work: () throws -> Void) -> Bool {
        do { try work() } catch {
            alert = "\(failure) \(error.localizedDescription)"
            return false
        }
        return true
    }
}
