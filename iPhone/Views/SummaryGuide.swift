import NotetakerKit
import SwiftUI

/// 아직 정리하지 않은 회의에 보인다. 정리할 수 있으면 단추를, 아니면 무엇을 하면 되는지를 보인다.
struct SummaryGuide: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    /// 까닭을 위에 이미 적었으면 false
    var showsReason = true
    @State private var showsSettings = false

    var body: some View {
        if model.route.summary != nil {
            if Outbound.allows(item.meeting) {
                Button("정리하기") { model.resummarize(item.id) }
            } else {
                if showsReason { Text(LocalOnly().localizedDescription).foregroundStyle(.secondary) }
                Button("표시 풀고 Gemini로 정리하기") {
                    model.setStaysLocal(item.id, false)
                    model.resummarize(item.id)
                }
                .accessibilityHint("받아쓴 글이 Google로 전송됩니다")
            }
        } else if model.route.icloud, Outbound.allows(item.meeting), Setting.store.bool(forKey: Setting.summarizesOnMac) {
            Text("맥에서 회의노트를 켜면 Claude Code로 정리해 이 아이폰으로 돌려보냅니다. 그동안 받아쓴 글은 위의 \"받아쓴 글\"에서 볼 수 있습니다.").foregroundStyle(.secondary)
        } else {
            Text("받아쓴 글은 위의 \"받아쓴 글\"에서 보고, 듣고, 고칠 수 있습니다. 요약과 할 일까지 만들려면 설정에서 \(AppID.hasCloud ? "맥의 회의노트나 " : "")Gemini API 키를 연결하세요.").foregroundStyle(.secondary)
            Button("설정 열기") { showsSettings = true }
                .sheet(isPresented: $showsSettings) { SettingsView() }
        }
    }
}
