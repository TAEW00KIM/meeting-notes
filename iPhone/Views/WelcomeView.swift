import NotetakerKit
import Speech
import SwiftUI

/// 처음 켰을 때 한 번 보이는 안내
struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Text("회의를 녹음하고 받아씁니다").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    part("이 아이폰에서 받아씁니다", "녹음과 받아쓴 글은 이 아이폰에 저장됩니다. 가입이나 API 키는 필요 없습니다. 첫 녹음 때 사람을 나누는 모델(약 120MB)과 받아쓰기 모델을 내려받으니 Wi-Fi가 좋습니다.")
                    part("녹음하기 전에 알리세요", "함께 있는 사람에게 녹음한다고 알리고 동의를 받으세요. 동의 없는 녹음이 법에 어긋나는 곳이 있습니다.")
                    part("요약은 따로 연결합니다", "이 아이폰만으로는 받아쓰기까지 합니다. 요약과 할 일은 \(AppID.hasCloud ? "맥의 회의노트나 " : "")내 Gemini API 키를 연결하면 만듭니다. 밖으로 보내기 전에는 먼저 묻습니다.")
                    part("조용한 곳에서 잘 됩니다", "시끄러운 곳, 마이크에서 먼 자리, 여럿이 겹쳐 말한 자리는 말이 빠지거나 말한 사람이 틀릴 수 있습니다. 통화 소리는 녹음되지 않습니다.\(SpeechTranscriber.isAvailable ? "" : " 이 아이폰은 새 받아쓰기 모델을 쓸 수 없는 기종이라 빠지는 말이 더 많습니다.")")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.l)
            }
            VStack(spacing: Space.s) {
                Button { model.closeWelcome() } label: { Text("시작하기").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(.brandFill)
                Button("예시 회의 보기") {
                    model.closeWelcome()
                    model.openSample()
                }
            }
            .controlSize(.large)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .padding(Space.l)
        }
        .interactiveDismissDisabled()
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(Typo.section)
            Text(text).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
