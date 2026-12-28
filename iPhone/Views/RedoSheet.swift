import NotetakerKit
import SwiftUI

/// 소리에서 다시 받아쓰고 사람을 나누기 전에 정하는 것
struct RedoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MeetingItem
    @State private var people: Int?
    @State private var staysLocal: Bool
    @State private var route = SendingText.Route(audio: true)

    init(item: MeetingItem) {
        self.item = item
        _staysLocal = State(initialValue: item.meeting.staysLocal ?? !Setting.store.bool(forKey: Setting.usesGemini))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("소리에서 새로 만들어 바꿉니다. 손으로 고친 글\(item.meeting.names.custom.isEmpty ? "은" : "과 붙인 이름은") 사라지고, 메모\(item.meeting.wantsSummary ? "와 끝낸 할 일은" : "는") 남습니다.")
                }
                Section {
                    Toggle("이 아이폰에서만", isOn: $staysLocal)
                } footer: {
                    Text(SendingText.afterRedo(staysLocal: staysLocal, summarizes: item.meeting.wantsSummary, route: route))
                }
                Section {
                    PeoplePicker(title: "말하는 사람", people: $people)
                } footer: {
                    Text("보통은 자동이 낫습니다. 자동으로 나눈 수가 틀렸을 때만 정하세요.")
                }
            }
            .navigationTitle("다시 받아쓰기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("시작") {
                        model.retranscribe(item.id, people: people, staysLocal: staysLocal)
                        dismiss()
                    }
                }
            }
        }
        .onAppear { route = model.route }
    }
}
