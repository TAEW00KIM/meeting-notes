import NotetakerKit
import SwiftUI

/// 아직 정리하지 않은 회의에 보인다. 바로 정리할 수 있으면 단추를, 아니면 무엇을 하면 되는지를 보인다.
struct SummaryGuide: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    let item: MeetingItem
    /// 까닭을 위에 이미 적었으면 false
    var showsReason = true
    @State private var isAsking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if showsReason, model.route.summary != nil, !Outbound.allows(item.meeting) { Text(LocalOnly().localizedDescription).foregroundStyle(.secondary) }
            if model.route.summary != nil {
                Button("\(Outbound.allows(item.meeting) ? "" : "표시 풀고 ")\(model.method.name)로 정리하기", action: summarize)
                    .help("받아쓴 글이 \(model.method.company)\(model.method == .claude ? "으로" : "로") 전송됩니다")
            } else if model.method == .claude {
                Text("받아쓴 글을 Claude Code로 요약, 할 일, 결정한 것으로 정리할 수 있습니다.").foregroundStyle(.secondary)
                Button("Claude Code로 정리하기…") { isAsking = true }
            } else {
                Text(missing).foregroundStyle(.secondary)
                HStack {
                    if model.claudeStatus == .missing {
                        Link("Claude Code 설치 안내", destination: URL(string: "https://code.claude.com/docs/en/setup")!)
                    } else {
                        Button("로그인 명령 복사") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("claude auth login", forType: .string)
                        }
                    }
                    Button("Gemini API 키 넣기") {
                        model.settingsPage = .summary
                        openSettings()
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $isAsking) {
            ConsentSheet(consent: .anthropic) { isAllowed in
                model.set(.anthropic, isAllowed)
                if isAllowed { summarize() }
            }
        }
    }

    private func summarize() {
        if !Outbound.allows(item.meeting) { model.setStaysLocal(item.id, false) }
        model.resummarize(item.id)
    }

    private var missing: String {
        let after = "그 뒤 회의노트로 돌아오면 여기에 정리 단추가 생깁니다."
        return switch model.claudeStatus {
        case .signedOut: "정리하려면 터미널에서 claude auth login으로 로그인하세요. \(after)"
        case .notSubscription: "정리하려면 터미널에서 claude auth login으로 구독 계정에 로그인하세요. \(after)"
        default: "정리하려면 이 맥에 Claude Code를 설치하고 구독 계정으로 로그인하세요. \(after)"
        }
    }
}
