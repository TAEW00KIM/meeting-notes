import SwiftUI

/// 설정의 업데이트 탭
struct UpdateSettings: View {
    @Bindable var updates: Updates

    var body: some View {
        Form {
            Section {
                LabeledContent("지금 버전", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                Toggle("하루에 한 번 새 버전 확인하기", isOn: $updates.checksDaily)
                Button("지금 확인", action: updates.check)
                if updates.gate.isWaiting { Text("녹음이나 정리가 끝나면 새 버전으로 바꾸고 다시 켭니다.") }
            } footer: {
                Text("새 버전이 있으면 알리고, 누르기 전에는 받거나 바꾸지 않습니다. 확인할 때 GitHub에 IP 주소와 앱 버전이 보이고, 회의 내용은 보내지 않습니다. 회의와 설정은 그대로 남습니다.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// 앱 메뉴의 "새 버전 확인…"
struct UpdateCommands: Commands {
    let updates: Updates?

    var body: some Commands {
        CommandGroup(after: .appInfo) { if let updates { Button("새 버전 확인…", action: updates.check) } }
    }
}
