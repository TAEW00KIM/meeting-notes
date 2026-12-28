import SwiftUI

struct RecorderMark: View {
    let state: RecordingActivity.ContentState

    var body: some View {
        switch state.phase {
        case .recording: Image(systemName: "record.circle").foregroundStyle(Color(.accent)).accessibilityLabel("녹음 중")
        case .paused: Image(systemName: "pause.fill").foregroundStyle(.secondary).accessibilityLabel("녹음 멈춤")
        case .silent: Image(systemName: "exclamationmark.triangle").foregroundStyle(Color(.accent)).accessibilityLabel("소리가 들어오지 않음")
        case .finished: Image(systemName: "checkmark").foregroundStyle(Color(.accent)).accessibilityLabel("녹음 저장함")
        }
    }
}
