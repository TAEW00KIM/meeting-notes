import NotetakerKit
import SwiftUI

/// 목록 아래의 녹음 단추. 녹음 중이면 녹음 화면으로 돌아가는 길이 된다.
struct RecordBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(action: model.startRecording) {
            Group {
                if let recorder = model.recorder {
                    Label("\(recorder.isPaused ? "멈춤" : "녹음 중") \(Timecode.string(Double(recorder.elapsed)))", systemImage: recorder.isPaused ? "pause.fill" : "record.circle").monospacedDigit()
                } else {
                    Label("녹음 시작", systemImage: "record.circle")
                }
            }
            .font(Typo.section)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.brandFill)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .controlSize(.large)
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .accessibilityHint(model.recorder == nil ? "" : "녹음 화면을 엽니다")
    }
}
