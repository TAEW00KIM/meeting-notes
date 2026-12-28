import NotetakerKit
import SwiftUI

/// 시각과 길이. 처리 중이면 지금 하는 일을 보인다.
struct MeetingStatusText: View {
    let item: MeetingItem

    var body: some View {
        switch item.meeting.status {
        case .recording, .waiting: Text("받아쓰기를 기다리는 중")
        case .transcribing where item.isSplitting: Text("말한 사람을 나누는 중")
        case .transcribing: Text("받아쓰는 중 \((item.progress ?? 0).formatted(.percent.precision(.fractionLength(0))))").monospacedDigit()
        case .summarizing: Text("정리하는 중")
        case .ready: Text(item.meeting.timeAndLength + (item.phone == nil ? "" : ", 아이폰에서"))
        }
    }
}

extension MeetingItem {
    /// 글은 다 받아썼고 누가 말했는지 나누는 중
    var isSplitting: Bool { meeting.status == .transcribing && progress == 1 }
}

/// 사람을 나누는 일이 길어지면 까닭을 적는다. 새 기기에서는 모델을 내려받고, 앱을 새로 깔거나 바꾼 뒤 처음 한 번은 모델을 준비하느라 1분쯤 걸린다.
struct SplittingHint: View {
    @State private var text: String?

    var body: some View {
        // 빈 글에서는 task가 돌지 않아 자리를 둔다
        Group { if let text { Text(text) } else { Color.clear.frame(height: 0) } }
            .task {
                if !LocalSpeakerSeparator.hasModels {
                    text = "사람을 나누는 모델(약 120MB)을 내려받고 있습니다. 처음 한 번만 받고, 인터넷이 느리면 몇 분 걸립니다."
                    while !LocalSpeakerSeparator.hasModels { do { try await Task.sleep(for: .seconds(1)) } catch { return } }
                } else {
                    do { try await Task.sleep(for: .seconds(6)) } catch { return }
                }
                text = "앱을 새로 깔거나 업데이트한 뒤 처음 한 번은 1분쯤 더 걸립니다."
            }
    }
}
