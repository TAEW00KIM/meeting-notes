import NotetakerKit
import SwiftUI

struct EmptyMeetings: View {
    @Environment(AppModel.self) private var model
    let importFile: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("아직 회의가 없습니다", systemImage: "waveform")
        } description: {
            Text("녹음을 마치면 받아쓴 글이 여기에 생기고, 요약, 결정한 것, 할 일로 정리할 수 있습니다.\n가지고 있는 녹음 파일은 이 창에 끌어다 놓으세요.")
        } actions: {
            Button("녹음 시작", action: model.startRecording).buttonStyle(.borderedProminent)
            Button("파일 가져오기", action: importFile)
            Button("예시 회의 보기", action: model.openSample)
        }
    }
}
