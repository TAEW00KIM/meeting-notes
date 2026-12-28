import SwiftUI

struct PhoneSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                LabeledContent("아이폰 회의", value: status)
                LabeledContent("받은 회의", value: "\(model.items.count { $0.phone != nil })개")
                if model.method == .claude, !model.allows(.anthropic) { Text("Anthropic으로 보내는 것을 허용하지 않아, 받은 회의를 정리해 돌려보내지 않습니다. \"보내는 곳\"에서 바꿀 수 있습니다.") }
            } footer: {
                Text("아이폰에서 녹음한 회의를 내 iCloud로 받아 이 맥에 저장하고, 받은 뒤 iCloud에서는 지웁니다. 맥에서 고친 회의는 아이폰에서 다시 고쳐도 바꾸지 않습니다. 정리 방법이 Claude Code이면 받은 회의를 다시 정리해 아이폰으로 돌려보냅니다. 아이폰의 회의노트 설정에서 끌 수 있습니다.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var status: String {
        switch model.phoneMail.state {
        case .connecting: "연결하는 중"
        case .ready: "내 iCloud에서 받음"
        case .failed(let reason): reason
        }
    }
}
