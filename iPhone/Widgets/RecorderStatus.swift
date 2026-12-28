import SwiftUI

struct RecorderStatus: View {
    let state: RecordingActivity.ContentState
    let isStale: Bool

    var body: some View {
        HStack(spacing: 6) {
            RecorderMark(state: state)
            Text(name)
        }
        .accessibilityElement(children: .combine)
    }

    private var name: String {
        switch state.phase {
        case .finished: "녹음 저장함"
        case .paused: "멈춤"
        case .silent: "소리가 들어오지 않음"
        // 앱이 1분마다 새로 알리는데 끊겼다면 앱이 꺼졌을 수 있다
        case .recording: isStale ? "녹음이 끊겼을 수 있음" : "녹음 중"
        }
    }
}
