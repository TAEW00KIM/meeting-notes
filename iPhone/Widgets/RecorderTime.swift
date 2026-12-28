import SwiftUI

struct RecorderTime: View {
    let state: RecordingActivity.ContentState

    var body: some View {
        Group {
            if state.phase == .recording {
                // 라이브 액티비티는 8시간이 한도다
                Text(timerInterval: state.origin...state.origin.addingTimeInterval(8 * 3600), countsDown: false)
            } else {
                Text(Duration.seconds(state.elapsed.rounded(.down)).formatted(.time(pattern: state.elapsed >= 3600 ? .hourMinuteSecond : .minuteSecond)))
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityLabel("녹음한 시간")
    }
}
