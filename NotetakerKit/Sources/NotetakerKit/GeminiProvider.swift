import Foundation

public enum SummaryError: LocalizedError, Equatable {
    case missingKey
    case badKey(String)
    case busy(String)
    case noModel(String)
    case rejected(Int, String)
    case blocked(String)
    case truncated
    case unreadable
    case offline(String)

    public var errorDescription: String? {
        switch self {
        case .missingKey: "Gemini API 키가 없어 정리하지 않았습니다. 설정에서 키를 넣으면 정리할 수 있습니다."
        case .badKey(let message): "Gemini API 키를 확인해 주세요. \(message)"
        case .busy(let message): "Gemini 사용 한도에 걸렸거나 서버가 바쁩니다. 잠시 뒤에 다시 정리해 주세요. \(message)"
        case .noModel(let name): "Gemini에 \"\(name)\"이라는 모델이 없습니다. 이름이 바뀌었거나 없어졌을 수 있습니다. 설정에서 모델 이름을 고치거나 비워 주세요. 비우면 기본 모델(\(GeminiProvider.defaultModel))로 정리합니다."
        case .rejected(let code, let message): "Gemini가 요청을 받지 않았습니다(\(code)). \(message)"
        case .blocked(let reason): "Gemini가 이 내용의 정리를 거절했습니다(\(reason))."
        case .truncated: "회의가 길어 정리가 중간에 끊겼습니다. 다시 정리해 주세요."
        case .unreadable: "Gemini의 답을 읽지 못했습니다. 다시 정리해 주세요."
        case .offline(let message): "Gemini에 연결하지 못했습니다. \(message)"
        }
    }
}

/// Gemini API `generateContent`. 요청 모양은 이 파일에만 있다.
/// 문서: https://aistudio.google.com/api-reference/generate-content/generate-content (2026-12-22 확인)
public struct GeminiProvider: SummaryProvider {
    public static let defaultModel = "gemini-4-hydrogen"
    /// 2026-12-23까지의 기본 모델
    static let oldDefaultModel = "gemini-3.8-flash"

    /// 저장된 모델이 예전 기본값일 뿐이면 지워 새 기본값을 따르게 한다. 한 번만 하므로 그 뒤에 직접 적은 것은 그대로 둔다.
    public static func forgetOldDefault(in store: UserDefaults, key: String) {
        let done = key + "DefaultIsHydrogen"
        guard !store.bool(forKey: done) else { return }
        store.set(true, forKey: done)
        if store.string(forKey: key) == oldDefaultModel { store.removeObject(forKey: key) }
    }
    public static let defaultEndpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/")!

    let key: String
    let model: String
    let endpoint: URL
    let retryDelays: [Double]
    let session: URLSession
    let dispatch: Dispatch?

    /// - Parameter dispatch: 있으면 앱이 뒤로 가도 끝나는 길로 보낸다.
    public init(
        key: String, model: String = GeminiProvider.defaultModel, endpoint: URL = GeminiProvider.defaultEndpoint,
        retryDelays: [Double] = [2, 6, 15], dispatch: Dispatch? = nil
    ) {
        self.dispatch = dispatch
        self.key = key
        self.model = model
        self.endpoint = endpoint
        self.retryDelays = retryDelays
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 300
        session = URLSession(configuration: configuration)
    }

    public func summarize(_ request: SummaryRequest) async throws -> MeetingSummary {
        let answer = try await send(try Self.body(for: request))
        var summary = try Self.parse(answer, for: request)
        summary.model = model
        return SummaryChecker.check(summary, against: request)
    }

    // MARK: 요청

    static func body(for request: SummaryRequest) throws -> Data {
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": Prompt.instruction(for: request)]]],
            "contents": [["role": "user", "parts": [["text": Prompt.meeting(request)]]]],
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseJsonSchema": Prompt.schema(asksNames: request.asksNames),
                "thinkingConfig": ["thinkingLevel": "LOW"],
                "maxOutputTokens": 32_768,
            ],
        ]
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    private func send(_ body: Data) async throws -> Data {
        var request = URLRequest(url: endpoint.appending(path: "models/\(model):generateContent"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        if let dispatch { return try await send(body, request, dispatch) }
        request.httpBody = body

        var attempt = 0
        while true {
            do {
                try Outbound.check()
                let (data, response) = try await session.data(for: request, delegate: StayHere())
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200 { return data }
                throw code == 404 ? SummaryError.noModel(model) : Self.error(code: code, body: data)
            } catch let error as SummaryError {
                guard case .busy = error, attempt < retryDelays.count else { throw error }
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                throw SummaryError.offline(error.localizedDescription)
            }
            try await Task.sleep(for: .seconds(retryDelays[attempt] * Double.random(in: 0.8...1.2)))
            attempt += 1
        }
    }

    /// 답을 나눠 받는다(streamGenerateContent). 백그라운드 세션은 65초쯤 아무것도 오지 않으면 같은 요청을 다시 보낸다(시뮬레이터에서 확인).
    /// 긴 회의의 정리는 그보다 오래 걸릴 수 있다.
    private func send(_ body: Data, _ request: URLRequest, _ dispatch: Dispatch) async throws -> Data {
        var request = request
        request.url = endpoint.appending(path: "models/\(model):streamGenerateContent").appending(queryItems: [URLQueryItem(name: "alt", value: "sse")])
        do {
            let isBusy = { (code: Int, data: Data) in if case .busy = Self.error(code: code, body: data) { true } else { false } }
            let (data, code) = try await dispatch.send(request, name: dispatch.name("summary", [model, String(decoding: body, as: UTF8.self)]), retryDelays: retryDelays, isBusy: isBusy) {
                let file = URL.temporaryDirectory.appending(path: "notetaker-\(UUID().uuidString).json")
                try body.write(to: file)
                return file
            }
            guard code == 200 else { throw code == 404 ? SummaryError.noModel(model) : Self.error(code: code, body: data) }
            return data
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw SummaryError.offline(error.localizedDescription)
        }
    }

    static func error(code: Int, body: Data) -> SummaryError {
        struct Envelope: Decodable {
            struct Failure: Decodable {
                struct Detail: Decodable { let reason: String? }
                let message: String
                let details: [Detail]?
            }
            let error: Failure
        }
        let failure = try? JSONDecoder().decode(Envelope.self, from: body).error
        let message = failure?.message ?? ""
        let isKeyProblem = failure?.details?.contains { $0.reason?.hasPrefix("API_KEY") == true } == true
        return switch code {
        case _ where isKeyProblem, 401, 403: .badKey(message)
        case 408, 429, 500...: .busy(message)
        default: .rejected(code, message)
        }
    }

    // MARK: 답

    /// 한 번에 온 답과 "data: {…}" 줄로 나눠 온 답을 모두 읽는다.
    static func parse(_ data: Data, for request: SummaryRequest? = nil) throws -> MeetingSummary {
        struct Response: Decodable {
            struct Candidate: Decodable {
                struct Content: Decodable {
                    struct Part: Decodable { let text: String?; let thought: Bool? }
                    let parts: [Part]?
                }
                let content: Content?
                let finishReason: String?
            }
            struct Feedback: Decodable { let blockReason: String? }
            let candidates: [Candidate]?
            let promptFeedback: Feedback?
        }
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).filter { $0.hasPrefix("data:") }.map { Data($0.dropFirst(5).utf8) }
        let isStream = !lines.isEmpty
        guard let responses = try? (isStream ? lines : [data]).map({ try JSONDecoder().decode(Response.self, from: $0) }) else { throw SummaryError.unreadable }
        if let reason = responses.lazy.compactMap({ $0.promptFeedback?.blockReason }).first { throw SummaryError.blocked(reason) }
        let candidates = responses.compactMap { $0.candidates?.first }
        guard !candidates.isEmpty else { throw SummaryError.unreadable }
        switch candidates.compactMap(\.finishReason).last {
        case "STOP": break
        // 나눠 온 답은 마지막에 끝났다는 표시가 있어야 다 온 것이다
        case nil: if isStream { throw SummaryError.unreadable }
        case "MAX_TOKENS": throw SummaryError.truncated
        case let reason?: throw SummaryError.blocked(reason)
        }
        let text = candidates.flatMap { $0.content?.parts ?? [] }.filter { $0.thought != true }.compactMap(\.text).joined()
        return try summary(fromJSON: Data(text.utf8), for: request)
    }

    /// - Parameter request: 참석자를 적은 회의면 이름 추측도 읽는다. 근거를 확인한 것만 남는다
    public static func summary(fromJSON data: Data, for request: SummaryRequest? = nil) throws -> MeetingSummary {
        guard let draft = try? JSONDecoder().decode(Draft.self, from: data) else { throw SummaryError.unreadable }
        var summary = draft.summary
        if let request, request.asksNames { summary.guesses = GuessChecker.check((draft.names ?? []).map { .init(speaker: $0.speaker, name: $0.name, sources: $0.sources) }, against: request) }
        return summary
    }

    private struct Draft: Decodable {
        struct Point: Decodable { let text: String; let sources: [Int] }
        struct Action: Decodable { let text: String; let owner: String?; let due: String?; let sources: [Int] }
        struct Topic: Decodable { let title: String; let points: [Point] }
        struct Name: Decodable { let speaker: String; let name: String; let sources: [Int] }
        let title: String
        let overview: [Point]
        let decisions: [Point]
        let actions: [Action]
        let topics: [Topic]
        let names: [Name]?

        var summary: MeetingSummary {
            func points(_ items: [Point]) -> [MeetingSummary.Point] { items.map { .init(text: $0.text, sources: $0.sources) } }
            return MeetingSummary(
                title: title, overview: points(overview), decisions: points(decisions),
                actions: actions.map { .init(text: $0.text, owner: $0.owner, due: $0.due, sources: $0.sources) },
                topics: topics.map { .init(title: $0.title, points: points($0.points)) }, model: ""
            )
        }
    }
}
