#if os(macOS)
import Foundation
import Synchronization

/// 구독 도구로 정리하지 못한 까닭. API로 대신 보내지 않으므로 무엇을 하면 되는지까지 적는다.
public enum SubscriptionError: LocalizedError, Equatable {
    case missing
    case signedOut
    case notSubscription
    case limit(Date?)
    case late(Int)
    case unsafe
    case truncated
    case unreadable
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .missing: "이 맥에서 Claude Code를 찾지 못해 정리하지 않았습니다. 설치하거나 설정에서 정리 방법을 바꿔 주세요."
        case .signedOut: "Claude Code의 로그인이 풀려 정리하지 않았습니다. 터미널에서 claude auth login으로 로그인한 뒤 다시 정리해 주세요."
        case .notSubscription: "Claude Code가 구독이 아닌 방법으로 로그인되어 있어, 비용이 들지 않게 정리하지 않았습니다. 터미널에서 claude auth login으로 구독 계정에 로그인해 주세요."
        case .limit(let date): "Claude 구독의 사용 한도에 닿아 정리하지 못했습니다. \(date.map { "\(Self.text($0)) 뒤에" } ?? "한도가 풀린 뒤") 다시 정리해 주세요."
        case .late(let minutes): "Claude가 \(minutes)분 안에 답하지 않아 멈췄습니다. 잠시 뒤에 다시 정리해 주세요."
        case .unsafe: "Claude Code의 도구를 끄지 못해 정리를 멈췄습니다. Claude Code가 바뀐 것일 수 있습니다. 설정에서 정리 방법을 Gemini API로 바꾸면 정리할 수 있습니다."
        case .truncated: "회의가 길어 정리가 중간에 끊겼습니다. 다시 정리해 주세요."
        case .unreadable: "Claude의 답을 읽지 못했습니다. 다시 정리해 주세요."
        case .failed(let message): "Claude가 정리하지 못했습니다. \(message)"
        }
    }

    private static func text(_ date: Date) -> String {
        date.formatted(.dateTime.locale(Locale(identifier: "ko_KR")).month().day().hour().minute())
    }
}

/// Claude 구독으로 정리한다. 이 맥에 로그인된 Claude Code를 도구, MCP, 훅, 지침, 메모리, 대화 저장을 모두 끈 채로 부른다.
/// 문서: https://code.claude.com/docs/en/cli-reference (2026-12-23 확인, 2.1.356에서 시험)
public struct ClaudeProvider: SummaryProvider {
    /// 이름을 가린 비교에서 지어낸 것이 가장 적었다
    public static let defaultModel = "claude-opus-5-6"

    public enum Status: Equatable, Sendable { case ready, missing, signedOut, notSubscription }

    let tool: URL?
    let model: String
    let timeout: Double

    /// - Parameter tool: nil이면 알려진 설치 위치에서 찾는다. 앱은 셸의 PATH를 받지 않으므로 PATH에서 찾지 않는다.
    public init(tool: URL? = nil, model: String = ClaudeProvider.defaultModel, timeout: Double = 600) {
        self.tool = tool ?? Self.installed
        self.model = model
        self.timeout = timeout
    }

    static var installed: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appending(path: ".local/bin/claude"), URL(filePath: "/opt/homebrew/bin/claude"), URL(filePath: "/usr/local/bin/claude")]
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// 설치되고 구독으로 로그인되어 있는지. 회의 글은 보내지 않는다.
    public func status() async -> Status {
        guard let tool, FileManager.default.isExecutableFile(atPath: tool.path) else { return .missing }
        struct Answer: Decodable { let loggedIn: Bool; let authMethod: String?; let subscriptionType: String? }
        guard let folder = try? Self.emptyFolder() else { return .signedOut }
        defer { try? FileManager.default.removeItem(at: folder) }
        guard let output = try? await ToolRunner.run(tool, ["auth", "status", "--json"], environment: Self.environment, folder: folder, timeout: 20),
              let answer = try? JSONDecoder().decode(Answer.self, from: Data(output.lines.joined(separator: "\n").utf8)), answer.loggedIn
        else { return .signedOut }
        return answer.authMethod == "claude.ai" && answer.subscriptionType != nil ? .ready : .notSubscription
    }

    public func summarize(_ request: SummaryRequest) async throws -> MeetingSummary {
        switch await status() {
        case .ready: break
        case .missing: throw SubscriptionError.missing
        case .signedOut: throw SubscriptionError.signedOut
        case .notSubscription: throw SubscriptionError.notSubscription
        }
        guard let tool else { throw SubscriptionError.missing }
        let folder = try Self.emptyFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let isUnsafe = Mutex(false)
        let output: ToolRunner.Output
        try Outbound.check()
        do {
            output = try await ToolRunner.run(
                tool, Self.arguments(model: model, for: request), environment: Self.environment, folder: folder, input: Self.input(for: request), timeout: timeout
            ) { line in
                guard Self.isSafe(line) else {
                    isUnsafe.withLock { $0 = true }
                    return false
                }
                return true
            }
        } catch is ToolRunner.TimedOut {
            throw SubscriptionError.late(Int(timeout / 60))
        }
        if isUnsafe.withLock({ $0 }) { throw SubscriptionError.unsafe }
        var summary = try Self.parse(output, for: request)
        summary.model = model
        return SummaryChecker.check(summary, against: request)
    }

    // MARK: 부르기

    static func arguments(model: String, for request: SummaryRequest) -> [String] {
        [
            "-p", "--model", model, "--effort", "low", "--system-prompt", instruction(for: request),
            // 도구, MCP, 훅, 지침, 스킬, 설정 파일, 대화 저장을 끈다
            "--tools", "", "--strict-mcp-config", "--safe-mode", "--restricted", "--setting-sources", "", "--disable-slash-commands", "--no-chrome",
            "--no-session-persistence", "--permission-mode", "dontAsk", "--permission-prompts", "none",
            "--output-format", "stream-json", "--verbose",
        ]
    }

    static func instruction(for request: SummaryRequest) -> String {
        Prompt.instruction(for: request) + "\n\n답은 아래 JSON 스키마에 맞는 JSON 하나만 씁니다. 앞뒤에 다른 말이나 코드 표시를 붙이지 않습니다.\n" + Prompt.schemaText(for: request)
    }

    /// Claude Code는 글 속의 "@파일"을 도구 없이도 그 파일의 내용으로 바꿔 보낸다(2.1.356에서 확인). 전각 기호로 바꿔 막고, 답에서 되돌린다.
    static func input(for request: SummaryRequest) -> String { Prompt.meeting(request).replacing("@", with: "＠") }

    /// 앱이 받은 환경을 넘기지 않는다. API 키가 섞이면 구독이 아니라 키로 비용이 나간다.
    static var environment: [String: String] {
        let mine = ProcessInfo.processInfo.environment
        var result = ["TMPDIR": FileManager.default.temporaryDirectory.path]
        // 사용자 이름이 없으면 키체인의 로그인을 찾지 못해 로그인이 풀린 것으로 나온다
        result["USER"] = NSUserName()
        result["LOGNAME"] = NSUserName()
        result["HOME"] = FileManager.default.homeDirectoryForCurrentUser.path
        result["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        result["LANG"] = "ko_KR.UTF-8"
        result["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] = "1"
        result["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        result["DISABLE_AUTOUPDATER"] = "1"
        // 시험용 가짜 도구가 상황과 기록할 곳을 받는다
        if let mode = mine["NOTETAKER_CLAUDE_MODE"] { result["NOTETAKER_CLAUDE_MODE"] = mode }
        return result
    }

    /// 회의 폴더에서 부르면 그 안의 글이 "@파일"로 딸려 갈 수 있어, 부를 때마다 빈 폴더를 새로 만든다.
    private static func emptyFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "notetaker-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: 답

    private struct Line: Decodable {
        struct Message: Decodable {
            struct Part: Decodable { let type: String }
            let content: [Part]?
        }
        struct Limit: Decodable { let status: String?; let resetsAt: Double? }
        struct Server: Decodable {}
        let type: String
        let subtype: String?
        let tools: [String]?
        let mcp_servers: [Server]?
        let apiKeySource: String?
        let message: Message?
        let error: String?
        let rate_limit_info: Limit?
        let is_error: Bool?
        let api_error_status: Int?
        let stop_reason: String?
        let result: String?
    }

    private static func read(_ line: String) -> Line? { try? JSONDecoder().decode(Line.self, from: Data(line.utf8)) }

    /// 시작할 때 알리는 도구와 MCP가 비어 있고 API 키를 쓰지 않는지, 그 뒤로도 도구를 부르지 않는지 본다. 하나라도 어긋나면 바로 끈다.
    static func isSafe(_ text: String) -> Bool {
        guard let line = read(text) else { return true }
        if line.type == "system", line.subtype == "init" {
            return line.tools?.isEmpty == true && line.mcp_servers?.isEmpty == true && line.apiKeySource == "none"
        }
        return line.message?.content?.contains { $0.type.hasSuffix("tool_use") } != true
    }

    static func parse(_ output: ToolRunner.Output, for request: SummaryRequest? = nil) throws -> MeetingSummary {
        let lines = output.lines.compactMap(read)
        let limit = lines.last { $0.rate_limit_info != nil }?.rate_limit_info
        guard let result = lines.last(where: { $0.type == "result" }) else {
            throw SubscriptionError.failed(String(output.errors.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)))
        }
        guard result.is_error == false else {
            let kind = lines.compactMap(\.error).last
            if kind == "authentication_failed" || result.api_error_status == 401 { throw SubscriptionError.signedOut }
            if kind == "rate_limit" || result.api_error_status == 429 || limit?.status == "rejected" {
                throw SubscriptionError.limit(limit?.resetsAt.map { Date(timeIntervalSince1970: $0) })
            }
            throw SubscriptionError.failed(String((result.result ?? "").prefix(300)))
        }
        // 무엇이 켜져 있었는지 모르는 답은 쓰지 않는다
        guard lines.contains(where: { $0.type == "system" && $0.subtype == "init" }) else { throw SubscriptionError.unsafe }
        if result.stop_reason == "max_tokens" { throw SubscriptionError.truncated }
        let text = (result.result ?? "").replacing("＠", with: "@")
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let summary = try? GeminiProvider.summary(fromJSON: Data(text[start...end].utf8), for: request) else { throw SubscriptionError.unreadable }
        return summary
    }
}
#endif
