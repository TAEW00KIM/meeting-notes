#if os(macOS)
import Foundation
import Testing
@testable import NotetakerKit

/// 진짜 Claude Code의 등록 명령을 빈 설정 폴더에만 쓴다. 사용자의 설정은 건드리지 않는다.
@Suite(.serialized, .enabled(if: ClaudeProvider.installed != nil))
final class ClaudeLinkTests {
    private let home = FileManager.default.temporaryDirectory.appending(path: "link-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var config: URL { home.appending(path: ".claude.json") }

    init() throws { try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: home) }

    private func link(_ app: String = "/Applications/회의노트.app/Contents/MacOS/Notetaker") -> ClaudeLink {
        var environment = ClaudeProvider.environment
        environment["CLAUDE_CONFIG_DIR"] = home.path
        return ClaudeLink(tool: ClaudeProvider.installed, app: URL(filePath: app), config: config, backups: home.appending(path: "backup"), environment: environment)
    }

    private func write(_ value: [String: Any]) throws { try JSONSerialization.data(withJSONObject: value).write(to: config) }
    private func read() throws -> [String: Any] { try #require(JSONSerialization.jsonObject(with: Data(contentsOf: config)) as? [String: Any]) }

    @Test func 켜고_끄면_그_항목만_생겼다_사라지고_사본이_남는다() async throws {
        let mine: [String: Any] = ["type": "stdio", "command": "/bin/echo", "args": ["hi"]]
        try write(["mine": ["a": 1], "mcpServers": ["mine": mine]])
        let before = try Data(contentsOf: config), link = link()
        #expect(link.status() == .off)
        try await link.turnOn()
        #expect(link.status() == .on)
        #expect(try Data(contentsOf: home.appending(path: "backup/claude.json")) == before)
        var servers = try #require(try read()["mcpServers"] as? [String: Any])
        #expect(servers.count == 2 && NSDictionary(dictionary: servers["mine"] as? [String: Any] ?? [:]).isEqual(to: mine))
        #expect(try read()["mine"] as? [String: Int] == ["a": 1])
        try await link.turnOff()
        servers = try #require(try read()["mcpServers"] as? [String: Any])
        #expect(link.status() == .off && Array(servers.keys) == ["mine"])
    }

    @Test func 직접_등록한_것은_바꾸지도_빼지도_않는다() async throws {
        try write(["mcpServers": ["meetingnotes": ["type": "stdio", "command": "/usr/bin/python3", "args": ["-I", "/tmp/server.py"]]]])
        let before = try Data(contentsOf: config), link = link()
        #expect(link.status() == .other)
        await #expect(throws: ClaudeLink.Failure.self) { try await link.turnOn() }
        try await link.turnOff()
        #expect(try Data(contentsOf: config) == before)
    }

    @Test func 앱을_옮겼으면_새_자리로_다시_잇는다() async throws {
        try write([:])
        try await link("/opt/Downloads/회의노트.app/Contents/MacOS/Notetaker").turnOn()
        #expect(link().status() == .moved)
        try await link().turnOn()
        #expect(link().status() == .on)
        await #expect(throws: ClaudeLink.Failure.self) { try await link("/private/var/folders/x/AppTranslocation/1/d/회의노트.app/Contents/MacOS/Notetaker").turnOn() }
    }
}
#endif
