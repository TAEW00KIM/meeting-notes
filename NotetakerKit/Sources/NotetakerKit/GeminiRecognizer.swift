import Foundation

/// 녹음을 Google로 보내 받아쓴다(Gemini Transcribe 1). 사용자가 켠 회의에만 쓴다.
/// 문서: https://aistudio.google.com/docs/transcribe (2026-12-22 확인)
///
/// 사람 구분은 맡기지 않는다. 한 요청에 15분까지만 되고, 낱말 시각은 8시간까지 되기 때문이다.
public struct GeminiRecognizer: SpeechRecognizer {
    public enum Failure: LocalizedError, Equatable {
        case badKey, noCredit, busy, offline, rejected(Int), incomplete
        /// 답은 제대로 왔는데 글이 없다. 소리가 난 길이(초)를 함께 알린다
        case noWords(seconds: Double)

        public var errorDescription: String? {
            switch self {
            case .badKey: "Gemini API 키를 확인해 주세요."
            case .noCredit: "Gemini 잔액이 부족합니다."
            case .busy: "Gemini 사용 한도에 걸렸거나 서버가 바쁩니다."
            case .offline: "인터넷에 연결되지 않았거나 답이 늦습니다."
            case .rejected(let code): "Gemini가 녹음을 받지 않았습니다(\(code))."
            case .incomplete: "Gemini가 끝까지 받아쓰지 못했습니다."
            case .noWords: "Gemini가 녹음에서 말을 찾지 못했습니다."
            }
        }
    }

    public static let model = "gemini-transcribe-1"
    /// 요청 하나의 한도가 20MB이고 base64로 바꾸면 3분의 1이 는다. 더 크면 파일로 올린다.
    static let inlineLimit = 12_000_000
    private static let type = "audio/m4a"

    public let engine = SpeechEngine.gemini
    let key: String
    let endpoint: URL
    let retryDelays: [Double]
    let session: URLSession
    let dispatch: Dispatch?

    /// - Parameter dispatch: 있으면 앱이 뒤로 가도 끝나는 길로 보낸다. 없으면 보통 세션으로 보낸다.
    public init(key: String, endpoint: URL = GeminiProvider.defaultEndpoint, retryDelays: [Double] = [2, 6, 15], dispatch: Dispatch? = nil) {
        self.dispatch = dispatch
        self.key = key
        self.endpoint = endpoint
        self.retryDelays = retryDelays
        let configuration = URLSessionConfiguration.ephemeral
        // 1시간 녹음에 22초가 걸렸다. 서버가 붙잡고 있으면 기다리지 않고 기기에서 받아쓴다
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 900
        session = URLSession(configuration: configuration)
    }

    public func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
        let levels = try await LeakFilter.levels(url, lowCut: true)
        let duration = Double(levels.count) * SpeechRegions.step
        // 말소리가 없는 트랙은 보내지 않고, 있으면 그 구간만 이어 보낸다
        let audio = VoicedAudio(levels: levels)
        guard !audio.pieces.isEmpty else { return ([], duration) }
        // 보낸 것은 말소리가 있는 자리뿐이라 아주 조용한 데 적힌 낱말만 지어낸 것으로 본다. 높이면 멀리 앉은 사람의 말이 지워진다
        let threshold = SpeechRegions.threshold(levels) - 8
        func clean(_ heard: [TimedWord]) -> [TimedWord] { NanoTranscriber.withoutLoops(heard.filter { SpeechRegions.isAudible($0, levels, threshold) }) }
        var words = clean(try await listen(audio, levels, of: url, speaker, glossary, progress))
        for _ in 0..<Self.extraRounds where !words.isEmpty {
            let skipped = SkippedSpeech.find(in: audio, words, levels)
            guard skipped.voiced >= Self.worthAsking else { break }
            // 덤으로 하는 일이라 실패해도 받은 글로 마친다
            do {
                let more = SkippedSpeech.merge(words, clean(try await listen(skipped, levels, of: url, speaker, glossary) { _ in }), asked: skipped)
                guard more != words else { break }
                words = more
            } catch let error as CancellationError { throw error } catch { break }
        }
        // 소리는 났는데 글이 비었다. 알림음뿐이었는지 답이 잘못됐는지는 다른 트랙까지 본 쪽이 정한다
        guard !words.isEmpty || audio.voiced < 5 else { throw Failure.noWords(seconds: audio.voiced) }
        progress(1)
        return (words, duration)
    }

    /// 건너뛴 말소리가 이만큼(초)은 되어야 다시 보낸다
    static let worthAsking = 3.0
    /// 다시 묻는 횟수의 한도. 묻는 양이 그때마다 줄어 비용은 크게 늘지 않는다
    static let extraRounds = 2

    private func listen(
        _ audio: VoicedAudio, _ levels: [Double], of url: URL, _ speaker: Speaker, _ glossary: Glossary, _ progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [TimedWord] {
        if let dispatch { return try await ask(dispatch, audio.parts(every: Self.partSeconds, levels), of: url, speaker, glossary, progress) }
        let file = URL.temporaryDirectory.appending(path: "notetaker-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: file) }
        try await audio.write(from: url, to: file)
        progress(0.1)
        return try Self.parse(try await ask(file, glossary) { progress(0.5) }, speaker: speaker).map(audio.restore)
    }

    /// 맡겨 보낼 때 요청 하나에 담는 말소리(초). 요청 하나로 끝나야 앱이 멈춰 있어도 답이 온다.
    /// 48kbps로 20분이면 7.2MB, 글자로 바꾸면 9.6MB라 한도 20MB 안이다.
    static let partSeconds = 1200.0

    /// 조각을 한꺼번에 맡긴다. 하나씩 이어 보내면 앱이 멈춘 동안 다음 것이 나가지 않는다.
    private func ask(
        _ dispatch: Dispatch, _ parts: [VoicedAudio], of url: URL, _ speaker: Speaker, _ glossary: Glossary, _ progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [TimedWord] {
        var request = interaction
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        let terms = glossary.terms.map(\.written)
        return try await withThrowingTaskGroup(of: (Int, [TimedWord]).self) { group in
            for (index, part) in parts.enumerated() {
                let name = dispatch.name("\(url.deletingPathExtension().lastPathComponent)\(index)", [Self.model] + terms + part.pieces.map { "\($0.original)" })
                group.addTask { [request, retryDelays] in
                    let (data, code) = try await Self.offline {
                        try await dispatch.send(request, name: name, retryDelays: retryDelays, isBusy: { Self.failure(code: $0, body: $1) == .busy }) {
                            try await Self.bodyFile(part, of: url, glossary)
                        }
                    }
                    guard (200..<300).contains(code) else { throw Self.failure(code: code, body: data) }
                    return (index, try Self.parse(data, speaker: speaker).map(part.restore))
                }
            }
            var words = [[TimedWord]](repeating: [], count: parts.count), done = 0
            for try await (index, heard) in group {
                words[index] = heard
                done += 1
                progress(Double(done) / Double(parts.count))
            }
            return Array(words.joined())
        }
    }

    private static func offline<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch let error as URLError {
            throw error.code == .cancelled ? CancellationError() : Failure.offline
        }
    }

    private static func bodyFile(_ part: VoicedAudio, of url: URL, _ glossary: Glossary) async throws -> URL {
        let base = URL.temporaryDirectory.appending(path: "notetaker-\(UUID().uuidString)")
        let audio = base.appendingPathExtension("m4a"), target = base.appendingPathExtension("json")
        defer { try? FileManager.default.removeItem(at: audio) }
        try await part.write(from: url, to: audio)
        let content: [String: Any] = ["type": "audio", "data": try Data(contentsOf: audio).base64EncodedString(), "mime_type": type]
        try JSONSerialization.data(withJSONObject: body(content, glossary), options: .sortedKeys).write(to: target)
        return target
    }

    private func ask(_ url: URL, _ glossary: Glossary, uploaded: () -> Void) async throws -> Data {
        let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size > Self.inlineLimit else {
            return try await interact(["type": "audio", "data": try Data(contentsOf: url).base64EncodedString(), "mime_type": Self.type], glossary)
        }
        let file = try await upload(url, size: size)
        uploaded()
        // 되든 안 되든 올린 파일은 바로 지운다
        do {
            let answer = try await interact(["type": "audio", "uri": file.uri, "mime_type": Self.type], glossary)
            await remove(file.name)
            return answer
        } catch {
            await remove(file.name)
            throw error
        }
    }

    // MARK: 요청

    private func interact(_ audio: [String: Any], _ glossary: Glossary) async throws -> Data {
        var request = interaction
        request.httpBody = try JSONSerialization.data(withJSONObject: Self.body(audio, glossary), options: .sortedKeys)
        return try await send(request).0
    }

    private var interaction: URLRequest {
        var request = URLRequest(url: endpoint.appending(path: "interactions"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    static func body(_ audio: [String: Any], _ glossary: Glossary) -> [String: Any] {
        var transcription: [String: Any] = ["language_codes": ["ko-KR"], "mode": ["type": "verbatim", "timestamp_granularities": ["word"]]]
        let terms = glossary.terms.map(\.written).prefix(1000)
        if !terms.isEmpty { transcription["custom_vocabulary"] = Array(terms) }
        // store를 끄지 않으면 Google이 녹음과 답을 55일 보관한다
        return ["model": model, "store": false, "input": [audio], "generation_config": ["transcription_config": transcription]]
    }

    private func upload(_ url: URL, size: Int) async throws -> (name: String, uri: String) {
        // ".../v1beta/" -> ".../upload/v1beta/files"
        let version = endpoint.lastPathComponent
        var start = URLRequest(url: endpoint.deletingLastPathComponent().appending(path: "upload/\(version)/files"))
        start.httpMethod = "POST"
        start.httpBody = Data(#"{"file":{"display_name":"audio"}}"#.utf8)
        for (field, value) in ["X-Goog-Upload-Protocol": "resumable", "X-Goog-Upload-Command": "start", "X-Goog-Upload-Header-Content-Length": "\(size)",
                               "X-Goog-Upload-Header-Content-Type": Self.type, "Content-Type": "application/json"] { start.setValue(value, forHTTPHeaderField: field) }
        guard let address = try await send(start).1.value(forHTTPHeaderField: "x-goog-upload-url").flatMap(URL.init(string:)), address.scheme == endpoint.scheme else { throw Failure.incomplete }
        var put = URLRequest(url: address)
        put.httpMethod = "POST"
        put.setValue("0", forHTTPHeaderField: "X-Goog-Upload-Offset")
        put.setValue("upload, finalize", forHTTPHeaderField: "X-Goog-Upload-Command")
        struct Envelope: Decodable {
            struct File: Decodable { let name: String; let uri: String; let state: String? }
            let file: File
        }
        guard var file = try? JSONDecoder().decode(Envelope.self, from: try await send(put, file: url).0).file else { throw Failure.incomplete }
        var tries = 0
        while file.state == "PROCESSING", tries < 60 {
            try await Task.sleep(for: .seconds(2))
            tries += 1
            guard let next = try? JSONDecoder().decode(Envelope.File.self, from: try await send(URLRequest(url: endpoint.appending(path: file.name))).0) else { break }
            file = next
        }
        return (file.name, file.uri)
    }

    private func remove(_ name: String) async {
        var request = URLRequest(url: endpoint.appending(path: name))
        request.httpMethod = "DELETE"
        // 앱을 끄거나 취소해도 지우는 요청은 끝까지 보낸다. 실패해도 48시간 뒤 Google이 지운다
        await Task.detached { [self, request] in _ = try? await send(request) }.value
    }

    private func send(_ original: URLRequest, file: URL? = nil) async throws -> (Data, HTTPURLResponse) {
        var request = original
        if takesKey(request.url) { request.setValue(key, forHTTPHeaderField: "x-goog-api-key") }
        var attempt = 0
        while true {
            do {
                // 올린 파일을 지우는 요청은 막지 않는다
                if request.httpMethod != "DELETE" { try Outbound.check() }
                let (data, response) = if let file { try await session.upload(for: request, fromFile: file, delegate: StayHere()) } else { try await session.data(for: request, delegate: StayHere()) }
                guard let http = response as? HTTPURLResponse else { throw Failure.incomplete }
                if (200..<300).contains(http.statusCode) { return (data, http) }
                let failure = Self.failure(code: http.statusCode, body: data)
                guard failure == .busy, attempt < retryDelays.count else { throw failure }
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                throw Failure.offline
            }
            try await Task.sleep(for: .seconds(retryDelays[attempt] * Double.random(in: 0.8...1.2)))
            attempt += 1
        }
    }

    /// 파일을 올릴 주소는 서버가 정해 준다. 정해 둔 서버가 아니면 키를 붙이지 않는다.
    func takesKey(_ url: URL?) -> Bool { url?.scheme == endpoint.scheme && url?.host() == endpoint.host() && url?.port == endpoint.port }

    static func failure(code: Int, body: Data) -> Failure {
        if code == 402 { return .noCredit }
        return switch GeminiProvider.error(code: code, body: body) {
        case .badKey: .badKey
        case .busy: .busy
        default: .rejected(code)
        }
    }

    // MARK: 답

    /// 글과 낱말마다의 자리(UTF-8 바이트)와 시각이 따로 온다.
    static func parse(_ data: Data, speaker: Speaker) throws -> [TimedWord] {
        struct Response: Decodable {
            struct Step: Decodable {
                struct Content: Decodable {
                    /// 0은 빠져서 올 수 있다
                    struct Mark: Decodable { let type: String?; let start_index: Int?; let end_index: Int?; let start_offset: String?; let end_offset: String? }
                    let text: String?
                    let annotations: [Mark]?
                }
                let content: [Content]?
            }
            let status: String?
            let steps: [Step]?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data), response.status == nil || response.status == "completed" else { throw Failure.incomplete }
        func seconds(_ text: String?) -> Double { Double(text?.dropLast(text?.hasSuffix("s") == true ? 1 : 0) ?? "") ?? 0 }
        var words: [TimedWord] = []
        for content in (response.steps ?? []).flatMap({ $0.content ?? [] }) {
            let bytes = Array((content.text ?? "").utf8)
            let marks = (content.annotations ?? []).filter { $0.type == nil || $0.type == "word_info" }.sorted { ($0.start_index ?? 0) < ($1.start_index ?? 0) }
            for (index, mark) in marks.enumerated() {
                // 문장 부호는 표시가 없을 수 있어, 다음 낱말 앞까지를 이 낱말로 본다
                let first = index == 0 ? 0 : min(mark.start_index ?? 0, bytes.count)
                let last = index + 1 < marks.count ? min(marks[index + 1].start_index ?? 0, bytes.count) : bytes.count
                guard first < last else { continue }
                let text = String(decoding: bytes[first..<last], as: UTF8.self).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard !text.isEmpty else { continue }
                let start = seconds(mark.start_offset)
                words.append(TimedWord(" " + text, start: start, end: max(start, seconds(mark.end_offset)), speaker: speaker))
            }
        }
        return words
    }
}
