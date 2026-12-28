import NotetakerKit
import SwiftUI

struct SummarySettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Setting.summarizes, store: Setting.store) private var summarizes = true
    @AppStorage(Setting.model, store: Setting.store) private var modelName = GeminiProvider.defaultModel
    @State private var key = ""
    @State private var hasKey = false
    @State private var asking: Consent?

    var body: some View {
        Form {
            Section {
                // Claude Code는 이 맥에 설치되고 로그인되어 있을 때만 고를 수 있다. 이미 골랐으면 로그인이 풀려도 까닭과 함께 남긴다
                if method == .claude || model.claudeStatus == .ready {
                    Picker("정리 방법", selection: Binding(get: { method }, set: { model.choose($0) })) {
                        Text("Claude Code (내 구독)").tag(SummaryMethod.claude)
                        Text("Gemini API").tag(SummaryMethod.gemini)
                    }
                    .pickerStyle(.radioGroup)
                    if method == .claude, let problem { Text(problem) }
                } else {
                    LabeledContent("정리 방법", value: model.usesGoogle ? "Gemini API" : "없음")
                    if let fallback { Text(fallback) }
                    if model.claudeStatus == .missing { Link("Claude Code 설치 안내", destination: URL(string: "https://code.claude.com/docs/en/setup")!) }
                }
                if let missing { permission(missing) }
            } footer: {
                if method == .claude {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("받아쓴 글, 메모, 용어 사전, 회의 날짜와 붙인 이름을 Anthropic으로 보내 정리합니다. API 비용 대신 구독 사용량을 씁니다. \"이 맥에서만\"으로 둔 회의는 보내지 않습니다. 보낸 글이 모델 학습에 쓰이는지는 Claude 계정 설정을 따릅니다.").foregroundStyle(.secondary)
                        Link("Claude 개인정보 설정", destination: URL(string: "https://claude.ai/settings/data-privacy-controls")!)
                    }
                }
            }
            Section {
                if hasKey {
                    LabeledContent("Gemini API 키") {
                        Text("키체인에 저장됨").foregroundStyle(.secondary)
                        Button("지우기") { save(nil) }
                    }
                    if !model.allows(.google) { permission(.google) }
                } else {
                    HStack {
                        SecureField("Gemini API 키", text: $key).onSubmit { save(key) }
                        Button("저장") { save(key) }.disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Link("AI Studio에서 키 만들기", destination: URL(string: "https://aistudio.google.com/api-keys")!)
                }
                if method == .gemini, hasKey { TextField("모델", text: $modelName, prompt: Text(GeminiProvider.defaultModel)) }
            } footer: {
                Text(method == .gemini ? "받아쓴 글, 메모, 용어 사전, 회의 날짜와 붙인 이름을 Google로 보내 정리합니다. \"이 맥에서만\"으로 둔 회의는 보내지 않습니다." : "없어도 됩니다. 넣으면 녹음을 Google로 보내 더 정확하게 받아씁니다. 요금은 내 Google 계정에 나옵니다.").foregroundStyle(.secondary)
            }
            Toggle("녹음이 끝나면 바로 정리", isOn: $summarizes)
        }
        .formStyle(.grouped)
        .onAppear { hasKey = model.hasKey }
        .task { await model.checkClaude() }
        .sheet(item: $asking) { consent in ConsentSheet(consent: consent) { model.set(consent, $0) } }
    }

    private var method: SummaryMethod { model.method }

    /// 고른 방법으로 보내는 것을 아직 허락하지 않았다
    private var missing: Consent? { method == .claude && model.claudeStatus == .ready && !model.allows(.anthropic) ? .anthropic : nil }

    private func permission(_ consent: Consent) -> some View {
        LabeledContent {
            Button("허용…") { asking = consent }
        } label: {
            Text("\(consent.company)\(consent == .anthropic ? "으로" : "로") 보내는 것을 아직 허용하지 않았습니다")
        }
    }

    /// Claude Code를 쓸 수 없는 까닭과 할 일
    private var fallback: String? {
        let now = model.usesGoogle ? "지금은 Gemini API로 정리합니다." : "지금은 받아쓰기만 합니다."
        return switch model.claudeStatus {
        case .missing: "이 맥에 Claude Code가 없습니다. \(now) 설치하고 구독 계정으로 로그인하면 Claude Code로 정리할 수 있습니다."
        case .signedOut: "Claude Code에 로그인되어 있지 않습니다. \(now) 터미널에서 claude auth login으로 로그인하면 Claude Code로 정리할 수 있습니다."
        case .notSubscription: "Claude Code가 구독 계정으로 로그인되어 있지 않습니다. \(now) 터미널에서 claude auth login으로 구독 계정에 로그인하면 Claude Code로 정리할 수 있습니다."
        case .ready, nil: nil
        }
    }

    private var problem: String? {
        switch model.claudeStatus {
        case .missing: SubscriptionError.missing.localizedDescription
        case .signedOut: SubscriptionError.signedOut.localizedDescription
        case .notSubscription: SubscriptionError.notSubscription.localizedDescription
        case .ready, nil: nil
        }
    }

    private func save(_ value: String?) {
        model.saveKey(value)
        key = ""
        hasKey = model.hasKey
        if hasKey, !model.allows(.google) { asking = .google }
    }
}
