#if os(macOS)
import Foundation

/// 회의를 읽어 주는 MCP 서버(앱의 실행 파일에 `--mcp`)를 이 맥의 Claude Code에 등록하고 뺀다.
///
/// 설정 파일(`~/.claude.json`)은 Claude Code가 쓰는 중일 수 있어 직접 고치지 않고 `claude mcp`에 맡긴다. 그 앞에 사본을 하나 남긴다.
/// 같은 이름을 사용자가 다른 서버로 등록해 두었으면 바꾸지도 빼지도 않는다.
public struct ClaudeLink: Sendable {
    public static let name = "meetingnotes"

    public enum Status: Equatable, Sendable {
        /// Claude Code가 없다
        case missing
        case off
        case on
        /// 앱을 옮겨 옛 자리를 가리킨다
        case moved
        /// 사용자가 같은 이름으로 직접 등록한 것이 있다
        case other
    }

    public struct Failure: LocalizedError { public let errorDescription: String? }

    let tool: URL?
    let app: URL
    let config: URL
    let backups: URL
    let environment: [String: String]

    public init(app: URL) {
        self.init(
            tool: ClaudeProvider.installed, app: app, config: URL.homeDirectory.appending(path: ".claude.json"),
            backups: URL.applicationSupportDirectory.appending(path: "\(AppID.value)/claude-config", directoryHint: .isDirectory), environment: ClaudeProvider.environment
        )
    }

    /// 시험에서는 `CLAUDE_CONFIG_DIR`로 진짜 설정을 건드리지 않게 한다.
    init(tool: URL?, app: URL, config: URL, backups: URL, environment: [String: String]) {
        (self.tool, self.app, self.config, self.backups, self.environment) = (tool, app, config, backups, environment)
    }

    /// 다른 도구에 직접 등록할 실행 파일
    public var command: String { app.path }

    /// 내려받은 자리에서 바로 열면 macOS가 앱을 임시 자리에서 돌려, 등록해도 다음에는 없다.
    public var isTemporary: Bool { app.path.contains("/AppTranslocation/") || app.path.hasPrefix("/Volumes/") }

    public func status() -> Status {
        guard tool != nil else { return .missing }
        guard let entry = entry() else { return .off }
        guard entry["args"] as? [String] == ["--mcp"], let command = entry["command"] as? String, command.hasSuffix(".app/Contents/MacOS/\(app.lastPathComponent)") else { return .other }
        return command == app.path ? .on : .moved
    }

    private func entry() -> [String: Any]? {
        let file = (try? Data(contentsOf: config)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        return (file?["mcpServers"] as? [String: Any])?[Self.name] as? [String: Any]
    }

    public func turnOn() async throws {
        guard !isTemporary else { throw Failure(errorDescription: "회의노트를 응용 프로그램 폴더로 옮긴 뒤 다시 켜 주세요.") }
        switch status() {
        case .on: return
        case .missing: throw SubscriptionError.missing
        case .other: throw Failure(errorDescription: "같은 이름으로 직접 등록한 서버가 있어 바꾸지 않았습니다.")
        case .moved: try await turnOff()
        case .off: break
        }
        try backUp()
        try await run(["mcp", "add", "--scope", "user", Self.name, "--", app.path, "--mcp"])
        guard status() == .on else { throw Failure(errorDescription: "Claude Code에 등록되었는지 확인하지 못했습니다.") }
    }

    public func turnOff() async throws {
        guard [.on, .moved].contains(status()) else { return }
        try backUp()
        try await run(["mcp", "remove", "--scope", "user", Self.name])
        guard status() == .off else { throw Failure(errorDescription: "Claude Code의 등록이 빠졌는지 확인하지 못했습니다.") }
    }

    /// 바꾸기 바로 전의 설정 하나만 남긴다. 로그인 정보가 들어 있을 수 있어 나만 읽게 한다.
    private func backUp() throws {
        guard FileManager.default.fileExists(atPath: config.path) else { return }
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let copy = backups.appending(path: "claude.json")
        try Data(contentsOf: config).write(to: copy, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
    }

    private func run(_ arguments: [String]) async throws {
        guard let tool else { throw SubscriptionError.missing }
        let output = try await ToolRunner.run(tool, arguments, environment: environment, folder: FileManager.default.temporaryDirectory, timeout: 30)
        guard output.code == 0 else { throw Failure(errorDescription: "Claude Code가 설정을 바꾸지 못했습니다. \(output.errors.prefix(200))") }
    }
}
#endif
