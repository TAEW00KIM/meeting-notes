import Foundation

/// 녹음이 끝난 회의를 끝까지 처리한다: 합치기, 받아쓰기, 정리, 회의록.md.
/// 녹음 종료, 파일 가져오기, 죽은 뒤 복구가 모두 이 길을 탄다. 한 번에 하나만 돈다.
public actor MeetingProcessor {
    public typealias Update = @Sendable (Meeting, _ progress: Double?) async -> Void

    /// 처리는 끝났지만 적지 못했을 때의 `problem`은 이 말로 시작한다
    public static let notSaved = "회의를 저장하지 못했습니다."
    /// 이만큼 시작하고도 끝내지 못했으면 그만둔다. 앱을 멈추게 하는 회의가 켤 때마다 되풀이되지 않게 한다.
    static let maxAttempts = 3

    private let store: MeetingStore
    private let separator: (any SpeakerSeparator)?
    private let owner: (any OwnerFinding)?
    private var engines: SpeechEngines
    private var expectsCloud = true

    /// - Parameters:
    ///   - separator: nil이면 사람을 나누지 않는다.
    ///   - owner: 나뉜 사람 가운데 나를 찾는다. 사용자가 목소리를 등록하고 켜 두었을 때만 일한다.
    public init(store: MeetingStore, separator: (any SpeakerSeparator)?, owner: (any OwnerFinding)? = nil, engines: SpeechEngines = SpeechEngines()) {
        self.store = store
        self.separator = separator
        self.owner = owner
        self.engines = engines
    }

    /// - Parameters:
    ///   - provider: nil이면 정리하지 않는다.
    ///   - redo: 받아쓴 글이 이미 있어도 소리에서 다시 만든다. 실패하면 전의 글을 남긴다.
    ///   - expectsCloud: false면 보내는 엔진이 없는 것이 정상이라 알리지 않는다. 키 없이 기기에서만 쓰는 사람이다.
    public func process(_ original: Meeting, in folder: MeetingStore.Folder, provider: (any SummaryProvider)?, engines: SpeechEngines? = nil, redo: Bool = false, expectsCloud: Bool = true, onUpdate: @escaping Update = { _, _ in }) async -> Meeting {
        self.expectsCloud = expectsCloud
        return await Outbound.sending(original) { await run(original, in: folder, provider: provider, engines: engines, redo: redo, onUpdate: onUpdate) }
    }

    private func run(_ original: Meeting, in folder: MeetingStore.Folder, provider: (any SummaryProvider)?, engines: SpeechEngines?, redo: Bool, onUpdate: @escaping Update) async -> Meeting {
        var meeting = original
        meeting.problem = nil
        if let engines { self.engines = engines }
        guard begin(&meeting, in: folder) else { return await finish(meeting, in: folder, onUpdate) }
        do {
            let old = store.transcript(in: folder)
            if redo || old.isEmpty {
                meeting.status = .transcribing
                try save(&meeting, in: folder)
                await onUpdate(meeting, 0)
                if FileManager.default.fileExists(atPath: folder.chunks.path) {
                    meeting.duration = try ChunkMerger.merge(chunksIn: folder.chunks, into: folder.audio)
                }
                let snapshot = meeting
                let (transcript, duration, engine, notices, me) = try await transcribe(folder, meeting) { await onUpdate(snapshot, $0) }
                // 들은 것이 없다고 전에 받아쓴 글까지 지우지 않는다
                guard !transcript.isEmpty || old.isEmpty else { throw HeardNothing() }
                let oldNames = store.meeting(in: folder)?.names ?? meeting.names
                meeting.duration = max(meeting.duration, duration)
                meeting.engine = engine
                meeting.notice = notices.isEmpty ? nil : notices.joined(separator: "\n")
                // 번호가 같아도 같은 사람이라는 뜻이 아니다. 같은 자리에서 말한 것이 뚜렷한 이름만 옮기고, 나머지는 다시 묻는다
                (meeting.names, meeting.guesses) = NameCarrier.carry(oldNames, from: old, to: transcript)
                // 합친 뒤 한 사람만 남았으면 글이 이미 "나"로 적혀 있다
                if let me, me != .me { meeting.names.findMe(me) }
                do {
                    if redo, let summary = store.summary(in: folder) {
                        // 마디 번호가 달라지므로 전에 한 정리의 근거를 같은 시각의 새 마디로 옮긴다
                        let moved = SourceMover.move(summary, from: old, to: transcript)
                        try store.save(SourceMover.rename(moved, from: old, oldNames, to: transcript, meeting.names), in: folder)
                    }
                    try store.save(transcript, in: folder)
                } catch {
                    // 새 글을 적지 못했으면 이름도 전의 글에 맞는 것으로 둔다
                    (meeting.names, meeting.guesses) = (oldNames, original.guesses)
                    throw error
                }
                // 새 글을 저장했으니 이제 꺼져도 녹음을 다시 보내지 않고 정리부터 이어 한다
                meeting.unfinished = nil
                meeting.attempts = 1
                try save(&meeting, in: folder)
                try store.writeMarkdown(meeting, in: folder)
                if transcript.isEmpty { meeting.problem = "말소리를 찾지 못했습니다." }
            }
        } catch {
            meeting.problem = error.localizedDescription
            return await finish(meeting, in: folder, onUpdate)
        }
        if meeting.wantsSummary, meeting.problem == nil { meeting = await summarize(meeting, in: folder, provider: provider, onUpdate: onUpdate) }
        return await finish(meeting, in: folder, onUpdate)
    }

    /// 받아쓴 글은 그대로 두고 정리만 새로 한다. 실패하면 전에 정리한 것을 남긴다.
    public func resummarize(_ original: Meeting, in folder: MeetingStore.Folder, provider: any SummaryProvider, onUpdate: @escaping Update = { _, _ in }) async -> Meeting {
        var meeting = original
        meeting.problem = nil
        guard begin(&meeting, in: folder) else { return await finish(meeting, in: folder, onUpdate) }
        let started = meeting
        meeting = await Outbound.sending(original) { await summarize(started, in: folder, provider: provider, onUpdate: onUpdate) }
        return await finish(meeting, in: folder, onUpdate)
    }

    /// 시작한 횟수를 적는다. 너무 여러 번 끝내지 못했으면 까닭을 적고 false를 돌려준다.
    private func begin(_ meeting: inout Meeting, in folder: MeetingStore.Folder) -> Bool {
        let tried = meeting.attempts ?? 0
        guard tried < Self.maxAttempts else {
            let (work, button) = store.transcript(in: folder).isEmpty ? ("받아쓰기를", "다시 받아쓰기") : meeting.unfinished == .redo ? ("다시 받아쓰기를", "다시 받아쓰고 사람 나누기") : ("정리를", "다시 정리")
            meeting.problem = "\(tried)번 시작했지만 끝나기 전에 앱이 꺼져 \(work) 멈췄습니다. 녹음은 그대로 있습니다. 다시 하려면 \"\(button)\"를 눌러 주세요."
            return false
        }
        meeting.attempts = tried + 1
        try? save(&meeting, in: folder)
        return true
    }

    private func summarize(_ original: Meeting, in folder: MeetingStore.Folder, provider: (any SummaryProvider)?, onUpdate: Update) async -> Meeting {
        var meeting = original
        guard Outbound.allows(meeting) else {
            meeting.problem = LocalOnly().localizedDescription
            return meeting
        }
        // 정리할 방법이 없는 것은 실패가 아니다. 무엇을 하면 되는지는 화면이 지금 상태를 보고 알린다
        guard let provider else { return meeting }
        meeting.status = .summarizing
        try? save(&meeting, in: folder)
        await onUpdate(meeting, nil)
        do {
            let request = SummaryRequest(
                transcript: store.transcript(in: folder), memo: store.memo(in: folder), glossary: store.glossary, date: meeting.startedAt,
                names: meeting.names, attendees: meeting.attendees
            )
            var summary = try await provider.summarize(request)
            // 기다리는 동안 사람이 바꾼 제목과 이름은 파일에 있다. 이름을 맞춘 뒤에야 끝낸 할 일을 견줄 수 있다
            if let now = store.meeting(in: folder) {
                summary = summary.renamed(Set(request.transcript.map(\.speaker)), from: meeting.names, to: now.names)
                meeting.names = now.names
                if now.titleIsCustom { (meeting.title, meeting.titleIsCustom) = (now.title, true) }
            }
            // 사용자가 전에 확인한 이름이 모델의 추측보다 먼저다
            let asked = meeting.guesses.filter(\.wasConfirmed)
            meeting.guesses = asked + summary.guesses.filter { guess in !asked.contains { $0.speaker == guess.speaker || $0.name == guess.name } }
            summary.actions = FinishedActions.carry(from: store.summary(in: folder)?.actions ?? [], to: summary.actions)
            try store.save(summary, in: folder)
            if !meeting.titleIsCustom, !summary.title.isEmpty { meeting.title = summary.title }
        } catch {
            meeting.problem = error.localizedDescription
        }
        return meeting
    }

    private func finish(_ original: Meeting, in folder: MeetingStore.Folder, _ onUpdate: Update) async -> Meeting {
        var meeting = original
        meeting.status = .ready
        meeting.unfinished = nil
        meeting.attempts = nil
        do {
            try save(&meeting, in: folder)
            store.forgetReceived(in: folder)
            try store.writeMarkdown(meeting, in: folder)
        } catch {
            meeting.problem = "\(Self.notSaved) \(error.localizedDescription)"
        }
        await onUpdate(meeting, nil)
        return meeting
    }

    /// 보내서도 받아쓰지 못하고 기기에서도 못 했다. 기기 쪽 까닭만 알리면 왜 Gemini가 안 됐는지 알 수 없다.
    private struct NothingWorked: LocalizedError {
        let cloud: String
        let local: any Error
        var errorDescription: String? { "Gemini로 받아쓰지 못했습니다. \(cloud) \(local.localizedDescription)" }
    }

    private func save(_ meeting: inout Meeting, in folder: MeetingStore.Folder) throws {
        try Outbound.save(&meeting) { try store.save($0, in: folder) }
    }

    private struct HeardNothing: LocalizedError {
        let errorDescription: String? = "말소리를 찾지 못해 전에 받아쓴 글을 그대로 두었습니다."
    }

    private typealias Heard = [(recording: (url: URL, speaker: Speaker), words: [TimedWord])]

    private func transcribe(_ folder: MeetingStore.Folder, _ meeting: Meeting, onProgress: @escaping @Sendable (Double) async -> Void) async throws -> ([Segment], Double, SpeechEngine, [String], Speaker?) {
        let glossary = store.glossary
        let recordings = folder.recordings
        guard !recordings.isEmpty else { throw AudioError.noAudio }
        let (heard, longest, engine, warning) = try await listen(recordings, meeting, folder, glossary, onProgress)
        // 여기부터는 사람을 나눈다. 화면은 1을 보고 하는 일을 바꿔 적는다
        await onProgress(1)
        var notices = [warning].compactMap(\.self)
        var tracks: [[Segment]] = []
        var me: Speaker?
        var isSplit = separator != nil
        let leaks = await Self.leaks(recordings)
        for (recording, original) in heard where !original.isEmpty {
            let isRemote = recording.speaker.isRemote
            let filter = isRemote ? nil : leaks
            var words = filter?.removeLeaks(from: original) ?? original
            let people = isRemote ? meeting.remotePeople : meeting.people, named = meeting.namedPeople(isRemote: isRemote)
            if let separator, people != 1, !words.isEmpty {
                do {
                    var turns = try await separator.turns(in: recording.url, people: people, words: words)
                    // 적은 이름의 수는 줄이는 데 쓰지 않는다. 이름을 적지 않은 사람이 말했으면 그 말이 남의 말로 섞인다.
                    // 이름보다 적게 나뉘었을 때만, 잠깐 말해 빠진 사람이 있는지 그 수로 다시 본다
                    if let named, Set(turns.map(\.speaker)).count < named { turns = try await separator.turns(in: recording.url, people: named, words: words) }
                    let found = Set(turns.map(\.speaker)).count
                    if let people, found < people, found > 0 {
                        notices.append("\(isRemote ? "화상 상대를" : "내 쪽을") \(people)명으로 정했지만 목소리가 또렷이 다른 사람은 \(found)명이었습니다. 거의 말하지 않은 사람은 따로 나뉘지 않습니다.")
                    }
                    words = SpeakerAssigner.assign(words, turns: filter?.removeLeaks(from: turns) ?? turns, as: isRemote ? Speaker.remote : Speaker.person)
                    // 한 사람뿐이면 화면이 이미 "나"로 적는다
                    if !isRemote, words.contains(where: { $0.speaker != words[0].speaker }), let found = await owner?.owner(of: words, in: recording.url), let first = found.first {
                        me = first
                        // 내 말이 둘로 갈렸으면 한 사람으로 되돌린다
                        for index in words.indices where found.contains(words[index].speaker) { words[index].speaker = first }
                    }
                } catch let skipped as SeparationSkipped {
                    isSplit = false
                    notices.append(skipped.notice)
                } catch {
                    isSplit = false
                    notices.append("사람을 구분하지 못해 한 사람으로 적었습니다. 처음 한 번은 인터넷이 필요합니다. 연결한 뒤 \"다시 받아쓰고 사람 나누기\"를 눌러 주세요.")
                }
            }
            tracks.append(SegmentBuilder.segments(words))
        }
        let (transcript, owner) = TranscriptAssembler.assemble(tracks, glossary: glossary, owner: me)
        // 나누지 못한 까닭을 이미 알렸으면 수가 다르다는 말은 덧붙이지 않는다
        if isSplit { notices += Self.countNotices(meeting, transcript) }
        return (transcript, longest, engine, notices, owner)
    }

    /// 적은 이름의 수와 나뉜 사람의 수가 다르면 그대로 알린다.
    static func countNotices(_ meeting: Meeting, _ transcript: [Segment]) -> [String] {
        [false, true].compactMap { isRemote in
            let found = Set(transcript.map(\.speaker).filter { $0.isRemote == isRemote && $0 != .unknown }).count
            guard let named = meeting.namedPeople(isRemote: isRemote), found > 0, found != named else { return nil }
            let wrote = "\(isRemote ? "화상 상대로" : "내 쪽에") 적은 사람은 \(isRemote ? "" : "나까지 ")\(named)명인데 목소리는 \(found)명으로 나뉘었습니다."
            return wrote + (found < named ? " 거의 말하지 않은 사람은 따로 나뉘지 않습니다." : " 적지 않은 사람이 말했거나, 한 사람의 말이 둘로 나뉘었을 수 있습니다.")
        }
    }

    /// 앞 엔진이 안 되면 다음 엔진으로 모든 트랙을 다시 받아쓴다. 한 회의에 두 엔진의 글이 섞이지 않는다.
    private func listen(
        _ recordings: [(url: URL, speaker: Speaker)], _ meeting: Meeting, _ folder: MeetingStore.Folder, _ glossary: Glossary, _ onProgress: @escaping @Sendable (Double) async -> Void
    ) async throws -> (Heard, Double, SpeechEngine, String?) {
        var candidates = engines.local.isEmpty ? [AppleRecognizer()] : engines.local
        var warning: String?, cloudProblem: String?
        if Outbound.allows(meeting) {
            if let cloud = engines.cloud { candidates.insert(cloud, at: 0) } else if expectsCloud { warning = "Gemini API 키가 없어 이 기기에서 받아썼습니다." }
        }
        for (index, recognizer) in candidates.enumerated() {
            do {
                var heard: Heard = []
                var longest = 0.0
                // 소리는 났지만 말이 없던 트랙. 회의 중에 울린 알림음이 그렇다
                var silent: [(speaker: Speaker, failure: GeminiRecognizer.Failure, seconds: Double)] = []
                for (place, recording) in recordings.enumerated() {
                    // 앱이 꺼지기 전에 받아 둔 답이 있으면 같은 녹음을 또 보내지 않는다
                    if recognizer.engine == .gemini, let kept = store.received(in: folder).first(where: { $0.isFor(recording.url, glossary) }) {
                        heard.append((recording, kept.words))
                        longest = max(longest, kept.duration)
                        continue
                    }
                    let result: (words: [TimedWord], duration: Double)
                    do {
                        result = try await recognizer.transcribe(recording.url, speaker: recording.speaker, glossary: glossary) { value in
                            Task { await onProgress((Double(place) + value) / Double(recordings.count)) }
                        }
                    } catch let failure as GeminiRecognizer.Failure {
                        guard case .noWords(let seconds) = failure else { throw failure }
                        silent.append((recording.speaker, failure, seconds))
                        continue
                    }
                    if recognizer.engine == .gemini { store.keep(result.words, result.duration, of: recording.url, glossary, in: folder) }
                    heard.append((recording, result.words))
                    longest = max(longest, result.duration)
                }
                // 한 트랙에라도 글이 있으면 그 글을 쓴다. 어디에도 없을 때만 답이 잘못된 것으로 보고 다음 엔진으로 넘어간다
                if let first = silent.first, heard.allSatisfy(\.words.isEmpty) { throw first.failure }
                let empty = silent.map { "\($0.speaker.isRemote ? "맥에서 난 소리" : "마이크 소리") \(Int($0.seconds.rounded()))초에서는 말을 찾지 못했습니다." }
                let notes = [warning].compactMap(\.self) + empty
                return (heard, longest, recognizer.engine, notes.isEmpty ? nil : notes.joined(separator: " "))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard index + 1 < candidates.count else { throw cloudProblem.map { NothingWorked(cloud: $0, local: error) } ?? error }
                if recognizer.engine == .gemini, !(error is LocalOnly) { cloudProblem = error.localizedDescription; warning = "Gemini로 받아쓰지 못해 이 기기에서 받아썼습니다. \(error.localizedDescription)" }
            }
        }
        throw AudioError.unreadable
    }

    private static func leaks(_ recordings: [(url: URL, speaker: Speaker)]) async -> LeakFilter? {
        guard let mic = recordings.first(where: { $0.speaker == .me }), let system = recordings.first(where: \.speaker.isRemote) else { return nil }
        return try? await LeakFilter(mic: mic.url, system: system.url)
    }
}
