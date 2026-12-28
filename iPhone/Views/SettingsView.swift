import NotetakerKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Setting.usesGemini, store: Setting.store) private var usesGemini = true
    @AppStorage(Setting.summarizes, store: Setting.store) private var summarizes = true
    @AppStorage(Setting.model, store: Setting.store) private var modelName = GeminiProvider.defaultModel
    @AppStorage(Setting.showsOnMac, store: Setting.store) private var showsOnMac = false
    @AppStorage(Setting.summarizesOnMac, store: Setting.store) private var summarizesOnMac = true
    @State private var key = ""
    @State private var hasKey = false
    @State private var asking: Consent?

    var body: some View {
        NavigationStack {
            Form {
                if AppID.hasCloud { Section {
                    Toggle("맥에서 보기", isOn: Binding(get: { showsOnMac && model.allows(.icloud) }, set: turnMac))
                    if showsOnMac, model.allows(.icloud) {
                        Toggle("맥에서 Claude Code로 정리", isOn: $summarizesOnMac)
                        Text(model.mac.status).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("맥과 함께 쓰기")
                } footer: {
                    Text("회의의 녹음과 글이 내 iCloud를 거쳐 맥의 회의노트로 가고, 맥이 받으면 iCloud에서 지웁니다. \"이 아이폰에서만\"으로 둔 회의는 보내지 않습니다. 맥에서 Claude Code로 정리하면 그 정리가 이 아이폰으로 돌아옵니다.")
                } }
                Section {
                    if hasKey {
                        LabeledContent("Gemini API 키", value: "키체인에 저장됨")
                        if !model.allows(.google) { Button("Google로 보내기 허용…") { asking = .google } }
                        Button("키 지우기", role: .destructive) { save(nil) }
                    } else {
                        SecureField("Gemini API 키", text: $key).textContentType(.password).onSubmit { save(key) }
                        Button("저장") { save(key) }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Link("AI Studio에서 키 만들기", destination: URL(string: "https://aistudio.google.com/api-keys")!)
                    }
                } header: {
                    Text("Gemini로 받아쓰고 정리하기")
                } footer: {
                    Text("없어도 이 아이폰에서 받아씁니다. 넣으면 녹음과 글을 Google로 보내 더 정확하게 받아쓰고 정리합니다. 요금은 내 Google 계정에 나옵니다. 키는 이 아이폰의 키체인에만 둡니다.")
                }
                if hasKey, model.allows(.google) {
                    Section {
                        Picker("받아쓰기", selection: $usesGemini) {
                            Text("Gemini").tag(true)
                            Text("이 아이폰에서만").tag(false)
                        }
                    } footer: {
                        Text(usesGemini ? "녹음이 Google로 전송됩니다. 말소리가 있는 부분과 용어 사전을 보내고, Google에 저장하지 않게 요청합니다. 회의마다 끌 수 있고, 연결이 안 되면 이 아이폰에서 받아씁니다."
                            : "녹음도 글도 이 아이폰 밖으로 나가지 않습니다. 그래서 정리는 하지 않고, Gemini보다 틀리는 말이 많습니다. 회의마다 바꿀 수 있습니다.")
                    }
                    if usesGemini { Section {
                        Toggle("녹음이 끝나면 바로 정리", isOn: $summarizes)
                        LabeledContent("모델") { TextField(GeminiProvider.defaultModel, text: $modelName).multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    } footer: {
                        Text("받아쓴 글, 메모, 용어 사전, 회의 날짜와 붙인 이름을 Google로 보내 정리합니다. \"이 아이폰에서만\"으로 둔 회의는 보내지 않습니다.")
                    } }
                }
                OwnerVoiceSection(owner: model.owner, isRecording: model.recorder != nil)
                Section {
                    NavigationLink("용어 사전") { GlossaryView() }
                    NavigationLink("보내는 곳") { SendingView() }
                    NavigationLink("개인정보 처리방침") { PolicyView(document: .privacy) }
                    NavigationLink("쓰인 코드와 모델") { PolicyView(document: .notice) }
                } footer: {
                    Text("녹음과 글은 이 아이폰에 저장됩니다. iCloud 백업을 켜 두었으면 백업에도 들어갑니다.")
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
        }
        .onAppear { hasKey = model.hasKey }
        .sheet(item: $asking) { consent in ConsentSheet(consent: consent) { model.set(consent, $0) } }
    }

    /// 전에 허락한 적이 있으면 다시 켤 때 묻지 않는다.
    private func turnMac(_ isOn: Bool) {
        if isOn, !model.allows(.icloud) { return asking = .icloud }
        showsOnMac = isOn
        model.mac.now()
    }

    private func save(_ value: String?) {
        model.saveKey(value)
        key = ""
        hasKey = model.hasKey
        if hasKey, !model.allows(.google) { asking = .google }
    }
}

/// 밖으로 보내는 곳마다 허락을 보고 바꾼다.
struct SendingView: View {
    @Environment(AppModel.self) private var model
    @State private var asking: Consent?

    var body: some View {
        Form {
            if AppID.hasCloud { row(.icloud, "맥의 회의노트에서 보려고 보냅니다.") }
            row(.google, "Gemini API 키를 넣었을 때 받아쓰고 정리하려고 보냅니다.")
            Section {} footer: {
                Text("회의노트를 만든 사람에게 가는 것은 없습니다. 사람을 나누는 모델은 처음 한 번 huggingface.co에서 내려받고, 이때 회의 내용은 보내지 않습니다.")
            }
        }
        .navigationTitle("보내는 곳")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $asking) { consent in ConsentSheet(consent: consent) { model.set(consent, $0) } }
    }

    private func row(_ consent: Consent, _ when: String) -> some View {
        Section {
            Toggle("\(consent.company)로 보내기", isOn: Binding(get: { model.allows(consent) }, set: { if $0 { asking = consent } else { model.set(consent, false) } }))
        } footer: {
            Text("\(when) 보내는 것: \(consent.what)")
        }
    }
}
