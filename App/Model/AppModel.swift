import AppKit
import NotetakerKit
import Observation
import UniformTypeIdentifiers

/// 설정 창의 탭
enum SettingsPage { case speech, summary, sending, tools, glossary, phone, layout, updates }

@Observable @MainActor
final class AppModel {
    private(set) var items: [MeetingItem] = []
    private(set) var recorder: Recorder?
    var selection: UUID?
    var query = ""
    /// 설정 창에서 보이는 탭. 키를 넣으라고 안내한 곳에서 그 칸이 있는 탭을 연다
    var settingsPage = SettingsPage.speech
    /// 다음 녹음이나 가져오기에서 말하는 사람 수. 회의마다 다르므로 한 번 쓰면 자동으로 돌아간다.
    var people: Int?
    /// 화상회의 건너편에서 말하는 사람 수
    var remotePeople: Int?
    /// 다음 녹음이나 가져오기의 참석자. 한 번 쓰면 비운다
    var draft = AttendeeDraft()
    /// 다음 녹음이나 가져오기를 이 맥에서만 받아쓸지. nil이면 설정을 따르고, 한 번 쓰면 설정으로 돌아간다.
    var staysLocalNext: Bool?
    var staysLocal: Bool {
        get { staysLocalNext ?? !Setting.store.bool(forKey: Setting.usesGemini) }
        set { staysLocalNext = newValue }
    }
    /// 받아쓰기 모델을 내려받는 중이면 0에서 1 사이
    private(set) var nanoProgress: Double?
    private(set) var hasNano = NanoModel.isReady
    /// 사용자가 방금 한 일이 실패했을 때 알림으로 보인다.
    var alert: String?
    var showsAlert: Bool {
        get { alert != nil }
        set { if !newValue { alert = nil } }
    }

    let store: MeetingStore
    let player = Player()
    let owner = OwnerVoice()
    @ObservationIgnored private let keys: any KeyStore = KeychainKeyStore()
    @ObservationIgnored private let processor: MeetingProcessor
    /// 시험에서 진짜 서버와 모델 대신 쓴다
    @ObservationIgnored private let fakes: (provider: any SummaryProvider, engines: SpeechEngines)?
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var typedMemos: [UUID: String] = [:]
    /// 아이폰에서 온 회의를 받는 일
    @ObservationIgnored private(set) lazy var phoneMail = PhoneInbox(model: self)
    /// 고쳤지만 아직 파일에 적지 못한 것
    @ObservationIgnored private var unsaved: [UUID: Parts] = [:]

    init(store: MeetingStore = .standard, separator: (any SpeakerSeparator)? = LocalSpeakerSeparator(), fakes: (provider: any SummaryProvider, engines: SpeechEngines)? = nil) {
        self.store = store
        self.fakes = fakes
        store.closeToOthers()
        processor = MeetingProcessor(store: store, separator: separator, owner: separator == nil ? nil : OwnerFinder())
        Consent.settle()
        consents = Set(Consent.allCases.filter(\.isGiven))
        isNew = Setting.store.bool(forKey: Setting.isNew)
        GeminiProvider.forgetOldDefault(in: Setting.store, key: Setting.model)
        Setting.store.register(defaults: [Setting.summarizes: true, Setting.showsMini: true, Setting.usesGemini: true, Setting.model: GeminiProvider.defaultModel])
        reload()
        // 녹음하다가 앱이 죽었거나 처리하다 멈춘 회의를 이어서 한다
        for item in items where item.meeting.status != .ready {
            if item.meeting.unfinished == .summary { enqueueSummary(item.id) } else { enqueue(item.id, redo: item.meeting.unfinished == .redo) }
        }
    }

    func item(_ id: UUID?) -> MeetingItem? { items.first { $0.id == id } }

    /// 회의노트 창을 앞으로 가져온다. 창을 여는 일은 화면 쪽에서만 할 수 있어 메뉴 막대가 넣어 준다.
    @ObservationIgnored var openMain: () -> Void = {}

    // MARK: 녹음

    func toggleRecording() {
        if recorder == nil { startRecording() } else { Task { await stopRecording() } }
    }

    func startRecording() {
        guard recorder == nil else { return }
        let title = "\(Date.now.formatted(.dateTime.month().day())) 회의"
        let meeting = Meeting(title: title, status: .recording, wantsSummary: Setting.store.bool(forKey: Setting.summarizes), people: people, remotePeople: remotePeople, attendees: draft.settled, staysLocal: staysLocal)
        do {
            let folder = try store.create(meeting)
            player.close()
            let recorder = Recorder(meeting: meeting, folder: folder, store: store)
            self.recorder = recorder
            people = nil
            remotePeople = nil
            draft = AttendeeDraft()
            staysLocalNext = nil
            Task { await recorder.start() }
            Task { await checkClaude() }
        } catch {
            alert = "녹음을 시작하지 못했습니다. \(error.localizedDescription)"
        }
    }

    func stopRecording() async {
        guard let recorder, !recorder.isStopping else { return }
        let hasSound = await recorder.stop()
        self.recorder = nil
        await CaptureStatus.shared.stopAll()
        if hasSound {
            reload()
            let id = recorder.meeting.id
            if let index = items.firstIndex(where: { $0.id == id }), items[index].memo != recorder.memo { saveMemo(id, recorder.memo) }
            selection = recorder.meeting.id
            enqueue(recorder.meeting.id)
        } else {
            // 소리가 하나도 없는 녹음은 휴지통으로 보낸다(메모를 적었을 수 있어 바로 지우지 않는다)
            try? store.moveToTrash(recorder.folder)
            alert = recorder.problems.values.sorted().first.map { "녹음된 소리가 없어 회의를 만들지 않았습니다. \($0)" } ?? "녹음된 소리가 없어 회의를 만들지 않았습니다."
        }
    }

    /// 녹음 중이 아닌데 마이크나 시스템 소리가 켜져 있다. 있어서는 안 되는 일이라 화면과 메뉴 막대에 바로 보인다.
    var hasStrayCapture: Bool { recorder == nil && owner.step != .listening && !CaptureStatus.shared.tracks.isEmpty }

    func stopStrayCapture() { Task { await CaptureStatus.shared.stopAll() } }

    // MARK: 가져오기와 처리

    static let importTypes: [UTType] = [.audio, .movie]

    func importFiles(_ urls: [URL]) {
        defer { people = nil; remotePeople = nil; draft = AttendeeDraft(); staysLocalNext = nil }
        for url in urls {
            let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            guard let type, Self.importTypes.contains(where: type.conforms) else {
                alert = "\(url.lastPathComponent)은 녹음 파일이 아니어서 가져오지 않았습니다."
                continue
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let (meeting, folder) = try store.importFile(url, wantsSummary: Setting.store.bool(forKey: Setting.summarizes), people: people, attendees: draft.settled, staysLocal: staysLocal)
                items.insert(MeetingItem(meeting: meeting, folder: folder), at: 0)
                items.sort { $0.meeting.startedAt > $1.meeting.startedAt }
                selection = meeting.id
                enqueue(meeting.id)
            } catch {
                alert = "\(url.lastPathComponent) 파일을 가져오지 못했습니다. \(error.localizedDescription)"
            }
        }
    }

    private func enqueue(_ id: UUID, redo: Bool = false) {
        let previous = queue
        queue = Task {
            await previous?.value
            await knowClaude()
            if item(id)?.phone != nil { await phoneMail.waitForHolds() }
            guard let item = item(id) else { return }
            _ = await processor.process(item.meeting, in: item.folder, provider: provider, engines: engines, redo: redo, expectsCloud: allows(.google)) { meeting, progress in
                await self.apply(meeting, progress)
            }
        }
    }

    /// 소리에서 다시 받아쓰고 사람을 나누고 정리한다. 받아쓰기에 실패했거나 용어 사전을 고친 뒤에 쓴다.
    /// - Parameter attendees: nil이면 적어 둔 참석자를 그대로 쓴다.
    func retranscribe(_ id: UUID, people: Int?, remotePeople: Int?, attendees: Attendees? = nil, staysLocal: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].meeting.status == .ready, savedAll(id) else { return }
        items[index].meeting.status = .waiting
        items[index].meeting.unfinished = .redo
        items[index].meeting.people = people
        items[index].meeting.remotePeople = remotePeople
        if let attendees { items[index].meeting.attendees = attendees }
        items[index].meeting.staysLocal = staysLocal
        items[index].meeting.problem = nil
        // 앱이 꺼져도 다시 켰을 때 고른 설정 그대로 이어 하도록 적어 둔다
        attempt { try Outbound.mark(id, staysLocal: staysLocal) { try store.save(items[index].meeting, in: items[index].folder) } }
        enqueue(id, redo: true)
    }

    func resummarize(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].meeting.status == .ready else { return }
        guard Outbound.allows(items[index].meeting) else {
            alert = LocalOnly().localizedDescription
            return
        }
        guard provider != nil else {
            alert = method == .claude && !allows(.anthropic) ? NotAllowed(consent: .anthropic).localizedDescription : hasKey ? NotAllowed(consent: .google).localizedDescription : SummaryError.missingKey.localizedDescription
            return
        }
        guard savedAll(id) else { return }
        // 차례를 기다리는 동안 또 눌러도 요청이 하나만 나가게 바로 표시한다
        items[index].meeting.status = .summarizing
        items[index].meeting.unfinished = .summary
        attempt { try store.save(items[index].meeting, in: items[index].folder) }
        enqueueSummary(id)
    }

    /// 이 회의의 녹음과 글을 밖으로 보낼지 바꾼다. 처리하는 중에 켜면 다음 전송부터 막힌다. 이미 한 정리는 그대로 둔다.
    func setStaysLocal(_ id: UUID, _ staysLocal: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].meeting.staysLocal = staysLocal
        if !staysLocal, items[index].meeting.problem == LocalOnly().localizedDescription { items[index].meeting.problem = nil }
        Outbound.mark(id, staysLocal: staysLocal) { save(id, .meeting, isEdit: false) }
        phoneMail.soon()
    }

    private func enqueueSummary(_ id: UUID) {
        let previous = queue
        queue = Task {
            await previous?.value
            await knowClaude()
            if item(id)?.phone != nil { await phoneMail.waitForHolds() }
            guard let item = item(id) else { return }
            _ = await processor.resummarize(item.meeting, in: item.folder, provider: provider ?? NoKey()) { meeting, progress in
                await self.apply(meeting, progress)
            }
        }
    }

    /// 기다리는 사이 키를 지웠을 때. 정리하지 못한 까닭을 남기고 끝낸다.
    private nonisolated struct NoKey: SummaryProvider {
        func summarize(_ request: SummaryRequest) async throws -> MeetingSummary { throw SummaryError.missingKey }
    }

    /// 처리하는 쪽은 시작할 때의 회의를 들고 있다. 그동안 사람이 바꾼 제목과 이름을 그 위에 다시 얹는다.
    private func apply(_ meeting: Meeting, _ progress: Double?) {
        guard let index = items.firstIndex(where: { $0.id == meeting.id }) else { return }
        let current = items[index]
        // 진행률 알림은 순서가 뒤바뀔 수 있어, 이미 다음 단계로 넘어갔으면 버린다
        if meeting.status == .transcribing, [.summarizing, .ready].contains(current.meeting.status) { return }
        let changed = current.meeting.status != meeting.status
        let isTick = meeting.status == .transcribing && !changed
        var merged = meeting
        if current.meeting.titleIsCustom {
            merged.title = current.meeting.title
            merged.titleIsCustom = true
        }
        // 받아쓰기를 막 마쳤으면 처리한 쪽이 새 화자에 맞춰 옮긴 이름을 받는다. 번호가 같아도 다른 사람일 수 있다.
        // 그 뒤로는(정리하는 동안) 사람이 고친 이름을 따른다
        let speakers = isTick ? [] : Set(store.transcript(in: current.folder).map(\.speaker))
        if isTick || ![.waiting, .transcribing].contains(current.meeting.status) { merged.names = current.meeting.names }
        // 보낼지는 사람만 바꾼다
        merged.staysLocal = current.meeting.staysLocal
        if !isTick, merged != meeting {
            // 정리에 실패했으면 이미 새 이름으로 바꿔 둔 옛 정리가 남아 있다. 새로 만든 정리만 바꾼다
            if current.meeting.status == .summarizing, meeting.status == .ready, let summary = store.summary(in: current.folder), summary != current.summary {
                attempt { try store.save(summary.renamed(speakers, from: meeting.names, to: merged.names), in: current.folder) }
            }
        }
        items[index].meeting = merged
        items[index].progress = meeting.status == .transcribing ? progress : nil
        if changed { load(&items[index]) }
        if meeting.status == .ready, items[index].phone?.wantsSummary == true { phoneMail.answer(meeting.id) }
        // 끝났다고 적지 못했으면 다음에 켤 때 다시 받아써 그 뒤에 고친 글을 덮는다. 다음 저장 때 함께 적는다
        if meeting.status == .ready, store.meeting(in: current.folder)?.status != .ready { unsaved[meeting.id, default: []].insert(.ending) }
        if !isTick, merged != meeting { save(meeting.id, .meeting, isEdit: false) }
    }

    /// 시험할 때(NOTETAKER_HOME) 가짜 서버를 정하지 않았으면 진짜 키를 쓰지 않는다.
    private var key: String? {
        let environment = ProcessInfo.processInfo.environment
        return environment["NOTETAKER_HOME"] != nil && environment["NOTETAKER_ENDPOINT"] == nil ? nil : keys.read()
    }

    private var engines: SpeechEngines {
        if let fakes { return fakes.engines }
        guard route.audio else { return SpeechEngines(local: Self.onDevice) }
        let cloud: GeminiRecognizer? = if let endpoint = ProcessInfo.processInfo.environment["NOTETAKER_ENDPOINT"].flatMap(URL.init(string:)) {
            GeminiRecognizer(key: "fake-key", endpoint: endpoint, retryDelays: [0.3])
        } else { key.map { GeminiRecognizer(key: $0) } }
        return SpeechEngines(cloud: cloud.map { AllowedRecognizer(inner: $0, consent: .google) }, local: Self.onDevice)
    }

    private static var onDevice: [any SpeechRecognizer] { SpeechEngines.onDevice().map { DeviceRecognizer(inner: $0) } }

    private var provider: (any SummaryProvider)? {
        if let fakes { return fakes.provider }
        switch route.summary {
        // 구독을 골랐으면 도구가 없거나 로그인이 풀려도 API로 대신 보내지 않는다
        case .claude: return AllowedProvider(inner: claude, consent: .anthropic)
        case .gemini: return gemini.map { AllowedProvider(inner: $0, consent: .google) }
        case nil: return nil
        }
    }

    private var gemini: GeminiProvider? {
        let environment = ProcessInfo.processInfo.environment
        if let endpoint = environment["NOTETAKER_ENDPOINT"].flatMap(URL.init(string:)) { return GeminiProvider(key: "fake-key", endpoint: endpoint) }
        let model = Setting.store.string(forKey: Setting.model) ?? GeminiProvider.defaultModel
        return key.map { GeminiProvider(key: $0, model: model.isEmpty ? GeminiProvider.defaultModel : model) }
    }

    /// 시험할 때(NOTETAKER_HOME)는 정해 준 도구만 쓴다. 정하지 않았으면 없는 것으로 본다.
    private var claude: ClaudeProvider {
        let environment = ProcessInfo.processInfo.environment
        guard environment["NOTETAKER_HOME"] != nil else { return ClaudeProvider() }
        return ClaudeProvider(tool: URL(filePath: environment["NOTETAKER_CLAUDE"] ?? "/nonexistent"))
    }

    // MARK: 아이폰에서 온 회의

    /// 지금 바꾸면 안 되는 회의: 처리하는 중, 적지 못한 글이 있음, 듣는 중
    var busy: Set<UUID> {
        Set(items.filter { $0.meeting.status != .ready }.map(\.id)).union(unsaved.keys).union(typedMemos.keys).union([player.meeting, recorder?.meeting.id].compactMap(\.self))
    }

    /// 준비된 회의를 목록에 넣는다.
    /// - Returns: 넣지 못했으면 false. 다음에 다시 살핀다
    func take(_ arrival: MacMail.Arrival) throws -> Bool {
        guard !busy.contains(arrival.meeting), let folder = try store.place(arrival), let meeting = store.meeting(in: folder) else { return false }
        var item = MeetingItem(meeting: meeting, folder: folder)
        load(&item)
        items.removeAll { $0.id == item.id }
        items.append(item)
        items.sort { $0.meeting.startedAt > $1.meeting.startedAt }
        return true
    }

    /// Claude로 다시 정리해 아이폰에 돌려보내기로 한 회의를 정리한다. Gemini를 골라 두었으면 같은 일을 두 번 하는 것이라 하지 않는다.
    /// Claude를 지금 쓸 수 없을 뿐이면(로그인이 풀림, 확인이 늦음) 남겨 두고 쓸 수 있을 때 한다.
    func summarizeForPhone(_ id: UUID) async {
        await knowClaude()
        guard let item = item(id), item.phone?.wantsSummary == true, !busy.contains(id) else { return }
        if chosenMethod == .gemini || !Outbound.allows(item.meeting) { store.clearPending(in: item.folder) } else if item.summary?.isByClaude == true {
            // 정리는 했지만 돌려보내기 전에 앱이 꺼졌다
            return phoneMail.answer(id)
        } else if fakes != nil || (claudeStatus == .ready && allows(.anthropic)), store.beginPending(in: item.folder) { return resummarize(id) }
        refreshPhone(id)
    }

    func refreshPhone(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let mark = store.phoneMark(in: items[index].folder)
        if mark != items[index].phone { items[index].phone = mark }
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
        guard let index = items.firstIndex(where: { $0.id == id }), let old = items[index].meeting.names.label(speaker) else { return }
        items[index].meeting.names.set(name, for: speaker)
        let new = items[index].meeting.names.label(speaker) ?? old
        if let summary = items[index].summary {
            items[index].summary = SpeakerRenamer.rename(summary, from: old, to: new)
            save(id, [.meeting, .summary])
        } else {
            save(id, .meeting)
        }
        if new == SpeakerNames.me { owner.ask(speaker, in: items[index]) }
    }

    /// 추측을 지운다. 이름은 그대로 둔다.
    func dismiss(_ guess: NameGuess, in id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].meeting.guesses.removeAll { $0 == guess }
        save(id, .meeting, isEdit: false)
    }

    /// 고른 문장만 다른 사람이 한 말로 바꾼다.
    func setSpeaker(_ speaker: Speaker, of segments: [Int], in id: UUID) {
        edit(id) { TranscriptEditor.setSpeaker(speaker, of: Set(segments), in: $0) }
    }

    func setText(_ text: String, of segment: Int, in id: UUID) {
        edit(id) { TranscriptEditor.setText(text, of: segment, in: $0) }
    }

    private func edit(_ id: UUID, _ change: ([Segment]) -> [Segment]) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].canEdit else { return }
        items[index].transcript = change(items[index].transcript)
        save(id, .transcript)
    }

    /// 회의에서 붙였거나 적었던 이름. 최근 회의부터. 따로 저장하지 않고 이 맥의 회의에서 모은다
    var usedNames: [String] {
        var seen: Set<String> = []
        return Array(items.flatMap { $0.meeting.names.custom + $0.meeting.attendees.all }.filter { seen.insert($0).inserted }.prefix(20))
    }

    func setDone(_ id: OpenAction.ID, _ isDone: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id.meeting }), var summary = items[index].summary,
              summary.actions.indices.contains(id.index) else { return }
        summary.actions[id.index].isDone = isDone
        items[index].summary = summary
        save(id.meeting, .summary)
    }

    func saveMemo(_ id: UUID, _ memo: String) {
        typeMemo(id, memo)
        if takeMemo(id) { save(id, .memo) }
    }

    /// 치는 중인 메모. 저장은 잠깐 멈추거나 앱을 끄거나 회의를 지울 때 한다.
    func typeMemo(_ id: UUID, _ memo: String) {
        if item(id) != nil { typedMemos[id] = memo }
    }

    /// 치던 메모를 회의에 옮긴다.
    /// - Returns: 달라졌으면 true
    @discardableResult private func takeMemo(_ id: UUID) -> Bool {
        guard let memo = typedMemos.removeValue(forKey: id), let index = items.firstIndex(where: { $0.id == id }), items[index].memo != memo else { return false }
        items[index].memo = memo
        unsaved[id, default: []].insert(.memo)
        return true
    }

    /// 앱을 끄기 전에 치던 글과 앞서 저장하지 못한 것을 저장한다.
    func saveTyped() {
        for id in Array(typedMemos.keys) { takeMemo(id) }
        for id in Array(unsaved.keys) { try? write(id) }
    }

    /// 다시 하면 파일의 글을 읽어 온다. 저장하지 못한 것이 있으면 사라지므로 먼저 저장하고, 안 되면 시작하지 않는다.
    private func savedAll(_ id: UUID) -> Bool {
        takeMemo(id)
        attempt { try write(id) }
        return unsaved[id] == nil
    }

    func moveToTrash(_ id: UUID) {
        guard let item = item(id), item.meeting.status == .ready else { return }
        takeMemo(id)
        // 처리한 결과만 적지 못한 것이면 막지 않는다. 저장 공간을 비우려고 지우는 것일 수 있다
        do { try write(id) } catch {
            if unsaved[id] != .ending { return alert = "마지막에 고친 글을 저장하지 못해 삭제하지 않았습니다. \(error.localizedDescription)" }
        }
        if player.meeting == id { player.close() }
        attempt {
            try store.moveToTrash(item.folder)
            unsaved[id] = nil
            items.removeAll { $0.id == id }
            if selection == id { selection = nil }
        }
    }

    func copyMarkdown(_ id: UUID) {
        guard let item = item(id) else { return }
        copy(item.summary.map { Markdown.summary(item.meeting, $0) } ?? Markdown.document(item.meeting, summary: nil, memo: item.memo, transcript: item.transcript))
    }

    func copyTranscript(_ id: UUID) {
        guard let item = item(id) else { return }
        copy(Markdown.transcript(item.transcript, names: item.meeting.names))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func showInFinder(_ id: UUID) {
        guard let item = item(id) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.folder.url])
    }

    // MARK: 설정

    var hasKey: Bool { ProcessInfo.processInfo.environment["NOTETAKER_ENDPOINT"] != nil || key != nil }

    /// Claude 구독으로 정리할 수 있는지. 아직 보지 않았으면 nil
    private(set) var claudeStatus: ClaudeProvider.Status?
    /// 설정에서 고른 정리 방법. 고른 적이 없으면 nil
    private(set) var chosenMethod = Setting.store.string(forKey: Setting.summaryMethod).flatMap(SummaryMethod.init)
    /// 지금 쓰는 정리 방법. 고른 적이 없으면 Claude 구독이고, 쓸 수 없거나 Google만 허락했으면 Gemini API다. 화면의 안내와 실제로 보내는 곳이 모두 이 값을 본다
    var method: SummaryMethod {
        if let chosenMethod { return chosenMethod }
        guard claudeStatus == nil || claudeStatus == .ready else { return .gemini }
        return allows(.anthropic) || !usesGoogle ? .claude : .gemini
    }

    /// 키와 허락이 모두 있어 Google로 보낼 수 있다
    var usesGoogle: Bool { hasKey && allows(.google) }

    /// 지금 설정, 키, 허락으로 기기 밖에 나가게 되는 것. 보내는 쪽과 안내가 함께 본다
    var route: SendingText.Route {
        SendingText.Route(audio: usesGoogle, summary: method == .claude ? (allows(.anthropic) ? .claude : nil) : (usesGoogle ? .gemini : nil))
    }

    // MARK: 허락

    private(set) var consents: Set<Consent> = []
    /// 처음 안내를 보일지
    private(set) var isNew = false

    func allows(_ consent: Consent) -> Bool { consents.contains(consent) }

    func set(_ consent: Consent, _ isGiven: Bool) {
        consent.set(isGiven)
        if isGiven { consents.insert(consent) } else { consents.remove(consent) }
        if consent == .anthropic, isGiven { phoneMail.soon() }
    }

    func closeWelcome() {
        isNew = false
        Setting.store.set(false, forKey: Setting.isNew)
    }

    /// 예시 회의를 목록에 넣고 연다. 이미 있으면 그것을 연다.
    func openSample() {
        if let old = items.first(where: { $0.summary?.model == SampleMeeting.maker }) { return selection = old.id }
        attempt {
            let id = try SampleMeeting.install(in: store)
            reload()
            selection = id
        }
    }

    func choose(_ method: SummaryMethod) {
        chosenMethod = method
        Setting.store.set(method.rawValue, forKey: Setting.summaryMethod)
    }

    func checkClaude() async { claudeStatus = await claude.status() }
    /// 처음 정리하기 전에 한 번은 확인한다. 그 뒤에는 앱이 앞으로 나올 때와 녹음을 시작할 때 다시 본다
    private func knowClaude() async { if fakes == nil, claudeStatus == nil { await checkClaude() } }

    /// 이 맥에서 받아쓸 때 쓸 모델을 내려받는다.
    func downloadNano() {
        guard nanoProgress == nil, !hasNano else { return }
        nanoProgress = 0
        Task {
            do {
                try await NanoModel.download { value in Task { @MainActor in if self.nanoProgress != nil { self.nanoProgress = value } } }
            } catch {
                alert = error.localizedDescription
            }
            nanoProgress = nil
            hasNano = NanoModel.isReady
        }
    }

    func removeNano() {
        attempt { try NanoModel.remove() }
        hasNano = NanoModel.isReady
    }

    func saveKey(_ key: String?) { attempt { try keys.save(key?.trimmingCharacters(in: .whitespacesAndNewlines)) } }
    func saveGlossary(_ text: String) { attempt { try store.saveGlossary(text) } }

    // MARK: 불러오기

    func reload() {
        let active = recorder?.meeting.id
        // 처리하거나 기다리는 회의는 파일보다 여기 있는 값이 새것이다(이 맥에서만 받아쓰기로 한 것도 여기에만 있다)
        let busy = Dictionary(items.filter { $0.meeting.status != .ready }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        items = store.loadAll().filter { $0.0.id != active }.map { meeting, folder in
            if let item = busy[meeting.id] { return item }
            if unsaved[meeting.id] != nil, let item = self.item(meeting.id) { return item }
            var item = MeetingItem(meeting: meeting, folder: folder)
            load(&item)
            return item
        }
    }

    private func load(_ item: inout MeetingItem) {
        item.phone = store.phoneMark(in: item.folder)
        // 저장하지 못한 것은 파일보다 여기 있는 것이 새것이다
        let kept = unsaved[item.id] ?? []
        if !kept.contains(.transcript) { item.transcript = store.transcript(in: item.folder) }
        let summary = store.summary(in: item.folder)
        if !kept.contains(.summary) || summary?.createdAt != item.summary?.createdAt {
            // 그사이 정리가 새로 나왔으면 옛 정리로 덮지 않는다
            item.summary = summary
            unsaved[item.id]?.remove(.summary)
        }
        if !kept.contains(.memo) { item.memo = store.memo(in: item.folder) }
    }

    // MARK: 저장

    private struct Parts: OptionSet {
        let rawValue: Int
        static let meeting = Parts(rawValue: 1), transcript = Parts(rawValue: 2), summary = Parts(rawValue: 4), memo = Parts(rawValue: 8)
        /// 처리가 끝났다는 것. 사람이 고친 것이 아니다
        static let ending = Parts(rawValue: 16)
    }

    /// - Parameter isEdit: 사람이 내용을 고친 것인지. 아이폰에서 온 회의는 사람이 고치면 아이폰의 것으로 더는 바꾸지 않는다
    private func save(_ id: UUID, _ parts: Parts, isEdit: Bool = true) {
        unsaved[id, default: []].formUnion(parts)
        attempt { try write(id) }
        if isEdit, let item = item(id), item.phone?.wantsSummary == true { store.noteEdit(in: item.folder) }
    }

    /// 아직 저장하지 못한 것만 적는다. 하나라도 실패하면 모두 남겨 두었다가 다시 적는다.
    private func write(_ id: UUID) throws {
        guard let parts = unsaved[id] else { return }
        guard let item = item(id) else { return unsaved[id] = nil }
        if parts.contains(.transcript) { try store.save(item.transcript, in: item.folder) }
        if parts.contains(.summary), let summary = item.summary { try store.save(summary, in: item.folder) }
        if parts.contains(.memo) { try store.saveMemo(item.memo, in: item.folder) }
        if !parts.isDisjoint(with: [.meeting, .ending]) { try store.save(item.meeting, in: item.folder) }
        try store.writeMarkdown(item.meeting, in: item.folder)
        unsaved[id] = nil
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { alert = "저장하지 못했습니다. \(error.localizedDescription)" }
    }
}
