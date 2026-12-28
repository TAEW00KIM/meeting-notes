import SwiftUI

/// 밖으로 보내기 전에 무엇이 어디로 가는지 보이고 허락을 받는다. 맥과 아이폰이 함께 쓴다.
struct ConsentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let consent: Consent
    let answer: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("\(consent.company)\(consent == .anthropic ? "으로" : "로") 보낼까요?").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    part("보내는 것", consent.what)
                    part("받는 곳", consent.destination)
                    part("보낸 뒤", consent.after)
                    if consent == .anthropic { Link("Claude 개인정보 설정 열기", destination: URL(string: "https://claude.ai/settings/data-privacy-controls")!) }
                    Text("회의노트를 만든 사람은 이 내용을 받거나 볼 수 없습니다. \(consent.otherwise) 설정의 \"보내는 곳\"에서 언제든 바꿀 수 있습니다.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Space.l)
            }
            #if os(iOS)
            VStack(spacing: Space.s) { allow.frame(maxWidth: .infinity); deny }
                .padding(Space.l)
            #else
            HStack {
                Spacer()
                deny.keyboardShortcut(.cancelAction)
                allow
            }
            .padding(Space.l)
            #endif
        }
        #if os(macOS)
        .frame(width: 480, height: 460)
        #endif
        .interactiveDismissDisabled()
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.headline)
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }

    private var allow: some View {
        Button { reply(true) } label: {
            #if os(iOS)
            Text("보내기 허용").frame(maxWidth: .infinity)
            #else
            Text("보내기 허용")
            #endif
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        #if os(iOS)
        .tint(.brandFill)
        #endif
    }

    private var deny: some View { Button("허용하지 않음") { reply(false) }.controlSize(.large) }

    private func reply(_ isAllowed: Bool) {
        dismiss()
        answer(isAllowed)
    }
}
