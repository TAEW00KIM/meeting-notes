import NotetakerKit
import SwiftUI

/// 밖으로 보내는 곳마다 허락을 보고 바꾼다.
struct SendingSettings: View {
    @Environment(AppModel.self) private var model
    @State private var asking: Consent?
    @State private var document: PolicyView.Document?

    var body: some View {
        Form {
            row(.anthropic, "정리할 때 글을 보냅니다.")
            row(.google, "Gemini API 키를 넣었을 때 받아쓰고 정리하려고 보냅니다.")
            Section {
                Button("개인정보 처리방침 보기") { document = .privacy }
                Button("쓰인 코드와 모델 보기") { document = .notice }
            } footer: {
                Text("녹음, 글, 정리는 이 맥에 저장됩니다. 회의노트를 만든 사람에게 가는 것은 없습니다. 사람을 나누는 모델은 처음 한 번 huggingface.co에서 내려받고, 이때 회의 내용은 보내지 않습니다. 새 버전 확인을 켜 두면 하루에 한 번 GitHub에 묻습니다.\(AppID.hasCloud ? " 아이폰에서 온 회의는 내 iCloud를 거쳐 받습니다." : "") Claude Code가 회의를 찾아 읽는 것은 \"다른 도구\"에서 따로 켜고 끕니다.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $asking) { consent in ConsentSheet(consent: consent) { model.set(consent, $0) } }
        .sheet(item: $document) { PolicyView(document: $0) }
    }

    private func row(_ consent: Consent, _ when: String) -> some View {
        Section {
            Toggle(isOn: Binding(get: { model.allows(consent) }, set: { if $0 { asking = consent } else { model.set(consent, false) } })) {
                Text("\(consent.company)\(consent == .anthropic ? "으로" : "로") 보내기")
                Text(when)
            }
        } footer: {
            Text("보내는 것: \(consent.what)").foregroundStyle(.secondary)
        }
    }
}
