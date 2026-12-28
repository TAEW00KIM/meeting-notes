import SwiftUI

/// 두 구성이 함께 쓰는 도구 막대 단추
struct NewMeetingButtons: ToolbarContent {
    @Environment(AppModel.self) private var model
    let importFile: () -> Void

    var body: some ToolbarContent {
        ToolbarSpacer(.flexible)
        ToolbarItem {
            Button("파일 가져오기", systemImage: "square.and.arrow.down", action: importFile).help("녹음 파일을 받아쓰고 정리합니다")
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            @Bindable var model = model
            Menu {
                SidePeoplePickers(mine: $model.people, remote: $model.remotePeople)
                Divider()
                Toggle("이 맥에서만", isOn: $model.staysLocal)
            } label: {
                Label(PeopleText.label(mine: model.people, remote: model.remotePeople), systemImage: "person.2").labelStyle(.titleAndIcon)
            }
            .help("다음 녹음에만 쓰는 설정: 말하는 사람 수, 녹음과 글을 밖으로 보낼지")
        }
        ToolbarItem {
            Button("녹음 시작", systemImage: "record.circle", action: model.startRecording)
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderedProminent)
                .help("녹음 시작 (\(HotKey.name))")
        }
    }
}
