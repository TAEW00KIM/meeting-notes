import SwiftUI

struct LockScreenRecorder: View {
    let title: String
    let state: RecordingActivity.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    RecorderStatus(state: state, isStale: isStale).font(.headline)
                    Text(isStale || state.phase == .silent ? "회의노트를 열어 확인해 주세요" : title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                RecorderTime(state: state).font(.title).bold()
            }
            if state.phase != .finished { RecorderButtons(state: state) }
        }
        .padding(16)
    }
}
