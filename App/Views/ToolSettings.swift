import NotetakerKit
import SwiftUI

/// 내 AI 도구가 저장된 회의를 읽게 한다.
struct ToolSettings: View {
    @State private var status: ClaudeLink.Status?
    @State private var problem: String?
    @State private var isWorking = false
    @State private var isAsking = false
    private let link = ClaudeLink(app: Bundle.main.executableURL ?? Bundle.main.bundleURL)

    var body: some View {
        Form {
            Section {
                switch status {
                case .missing: LabeledContent("Claude Code에서 회의 찾기", value: "이 맥에 Claude Code가 없음")
                case .other: LabeledContent("Claude Code에서 회의 찾기", value: "직접 등록한 서버를 쓰는 중")
                case .moved: LabeledContent("앱을 옮겨서 다시 연결해야 합니다") { Button("다시 연결") { change(true) }.disabled(isWorking) }
                case .on, .off, nil:
                    Toggle(isOn: Binding(get: { status == .on }, set: { if $0 { isAsking = true } else { change(false) } })) {
                        Text("Claude Code에서 회의 찾기")
                        Text("새로 여는 대화부터 됩니다.")
                    }
                    .disabled(isWorking || status == nil)
                }
                if let problem { Text(problem) }
            } footer: {
                Text("켜면 Claude Code에 \"지난주 회의에서 내가 하기로 한 일\"처럼 물을 수 있습니다. 읽기만 하고 고치거나 지우지 못합니다. \"이 맥에서만\"으로 둔 회의는 내주지 않습니다.").foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("다른 도구에 등록할 명령") {
                    Button("복사") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("\"\(link.command)\" --mcp", forType: .string)
                    }
                }
            } footer: {
                Text("MCP를 쓰는 다른 도구에는 이 명령을 표준 입출력(stdio) 서버로 넣습니다. 읽은 회의 글은 그 도구를 만든 회사로 갑니다.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task { status = link.status() }
        .confirmationDialog("Claude Code가 회의를 읽게 할까요?", isPresented: $isAsking) {
            Button("켜기") { change(true) }
        } message: {
            Text("회의를 물으면 찾은 회의의 정리, 할 일, 메모, 받아쓴 글이 Anthropic으로 전송됩니다. Claude Code의 설정에 이 앱 하나만 더하고, 바꾸기 전 설정은 사본을 남깁니다.")
        }
    }

    private func change(_ isOn: Bool) {
        isWorking = true
        problem = nil
        Task {
            do { if isOn { try await link.turnOn() } else { try await link.turnOff() } } catch { problem = error.localizedDescription }
            status = link.status()
            isWorking = false
        }
    }
}
