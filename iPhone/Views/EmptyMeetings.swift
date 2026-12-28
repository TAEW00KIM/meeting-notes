import SwiftUI

struct EmptyMeetings: View {
    @Environment(AppModel.self) private var model
    let hasDeleted: Bool
    let importFile: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("아직 회의가 없습니다", systemImage: "waveform")
        } description: {
            Text("함께 앉아 하는 회의를 녹음하면 누가 무슨 말을 했는지 받아씁니다\(model.route.summary == nil ? "" : ". 요약, 할 일, 결정한 것으로도 정리합니다"). 통화나 화상회의의 상대 소리는 녹음되지 않습니다.")
        } actions: {
            Button("녹음 파일 가져오기", action: importFile)
            Button("예시 회의 보기", action: model.openSample)
            if hasDeleted { NavigationLink("최근 삭제", value: Route.deleted) }
        }
    }
}
