import SwiftUI

struct RecorderButtons: View {
    let state: RecordingActivity.ContentState

    var body: some View {
        HStack(spacing: 12) {
            Button(intent: TogglePauseIntent()) {
                Label(state.phase == .paused ? "이어서 녹음" : "멈춤", systemImage: state.phase == .paused ? "record.circle" : "pause.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.brandFill)
            Button(intent: FinishRecordingIntent()) {
                Label("마치기", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            // 묻지 않고 녹음을 끝내므로 눈에 덜 띄게 둔다
            .buttonStyle(.bordered)
            .tint(.primary)
        }
        .buttonBorderShape(.roundedRectangle(radius: 12))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}
