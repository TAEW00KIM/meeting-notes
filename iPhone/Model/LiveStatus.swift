import ActivityKit
import Foundation

/// 잠금 화면의 녹음 표시. 끌 수 있는 기능이라, 켜지지 않아도 녹음은 그대로 한다.
@MainActor
final class LiveStatus {
    /// ActivityKit이 스스로 지키는 참조라 다른 스레드에서 불러도 된다
    private nonisolated(unsafe) var activity: Activity<RecordingActivity>?

    func start(title: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: RecordingActivity(title: title), content: Self.content(.recording, 0))
    }

    /// - Parameter alert: 사용자가 손대야 이어지는 일이면 소리와 함께 알릴 말
    func show(_ phase: RecordingActivity.ContentState.Phase, elapsed: Double, alert: LocalizedStringResource? = nil) async {
        await activity?.update(Self.content(phase, elapsed), alertConfiguration: alert.map { AlertConfiguration(title: "회의노트", body: $0, sound: .default) })
    }

    func end(elapsed: Double, isSaved: Bool) async {
        await activity?.end(Self.content(.finished, elapsed), dismissalPolicy: isSaved ? .after(.now + 60) : .immediate)
        activity = nil
    }

    /// 앱이 꺼지면서 남은 표시를 지운다.
    static func clear() async {
        for activity in Activity<RecordingActivity>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    /// 녹음하는 동안은 1분마다 새로 알린다. 끊기면 잠금 화면이 "녹음이 끊겼을 수 있음"으로 바뀐다.
    private static func content(_ phase: RecordingActivity.ContentState.Phase, _ elapsed: Double) -> ActivityContent<RecordingActivity.ContentState> {
        ActivityContent(state: .init(phase: phase, elapsed: elapsed), staleDate: phase == .recording ? .now + 150 : nil)
    }
}
