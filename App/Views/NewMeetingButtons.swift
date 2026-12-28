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
            AttendeeButton(draft: $model.draft, mine: $model.people, remote: $model.remotePeople) {
                Divider()
                Toggle("이 맥에서만", isOn: $model.staysLocal)
                Text("켜면 녹음도 글도 이름도 밖으로 보내지 않고, 정리도 하지 않습니다.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .help("다음 녹음에만 쓰는 설정: 참석자, 녹음과 글을 밖으로 보낼지")
        }
        ToolbarItem {
            Button("녹음 시작", systemImage: "record.circle", action: model.startRecording)
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderedProminent)
                .help("녹음 시작 (\(HotKey.name))")
        }
    }
}
