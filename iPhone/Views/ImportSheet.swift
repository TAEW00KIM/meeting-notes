import NotetakerKit
import SwiftUI

/// 받은 파일을 어떻게 받아쓸지 정한다. 무엇이 밖으로 나가는지 가져오기 전에 보인다.
struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var request: ImportRequest
    @State private var route = SendingText.Route(audio: true)

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(request.url.lastPathComponent) }
                Section {
                    if !route.isEmpty { Toggle("이 아이폰에서만", isOn: $request.staysLocal) }
                    PeoplePicker(title: "말하는 사람", people: $request.people)
                } footer: {
                    Text(SendingText.afterRedo(staysLocal: request.staysLocal, summarizes: Setting.store.bool(forKey: Setting.summarizes), route: route))
                }
            }
            .navigationTitle("녹음 파일 가져오기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("가져오기") {
                        dismiss()
                        model.importFile(request)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { route = model.route }
    }
}
