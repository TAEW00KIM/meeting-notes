import NotetakerKit
import SwiftUI

/// 처음 켰을 때 한 번 보이는 안내
struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("회의노트").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            part("이 맥에서 받아씁니다", "녹음과 받아쓴 글은 내 홈 폴더의 \"회의노트 자료\"에 저장됩니다. API 키나 가입은 필요 없습니다. 첫 녹음 때 사람을 나누는 모델(약 120MB)과 받아쓰기 모델을 내려받습니다. 틀린 말은 그 문장을 오른쪽 클릭해 고칠 수 있습니다.")
            part("정리는 내 Claude Code로 합니다", claude)
            part("녹음하기 전에 알리세요", "함께 있는 사람에게 녹음한다고 알리고 동의를 받으세요. 동의 없는 녹음이 법에 어긋나는 곳이 있습니다.")
            HStack {
                Button("예시 회의 보기") {
                    model.closeWelcome()
                    model.openSample()
                }
                Spacer()
                Button("시작하기", action: model.closeWelcome).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(Space.xl)
        .frame(width: 540)
        .fixedSize(horizontal: false, vertical: true)
        .task { await model.checkClaude() }
    }

    private var claude: String {
        let ready = "회의를 마치면 요약, 할 일, 결정한 것을 만들 수 있습니다. 글을 보내기 전에 먼저 묻습니다."
        return switch model.claudeStatus {
        case .ready: "이 맥에 로그인된 Claude Code를 찾았습니다. \(ready)"
        case .missing: "이 맥에서 Claude Code를 찾지 못했습니다. 없어도 녹음하고 받아쓸 수 있고, 나중에 설치하면 그때부터 정리할 수 있습니다."
        case .signedOut: "Claude Code에 로그인되어 있지 않습니다. 없어도 녹음하고 받아쓸 수 있고, 로그인하면 그때부터 정리할 수 있습니다."
        case .notSubscription: "Claude Code가 구독 계정으로 로그인되어 있지 않습니다. 없어도 녹음하고 받아쓸 수 있고, 구독 계정으로 로그인하면 그때부터 정리할 수 있습니다."
        case nil: ready
        }
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
