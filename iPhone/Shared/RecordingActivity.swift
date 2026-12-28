import ActivityKit
import Foundation

/// 녹음하는 동안 잠금 화면과 다이내믹 아일랜드에 보이는 것
nonisolated struct RecordingActivity: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable {
        nonisolated enum Phase: String, Codable { case recording, paused, silent, finished }

        var phase: Phase
        /// 이 상태를 보낸 때까지 녹음한 시간(초)
        var elapsed: Double
        /// 녹음한 시간이 0이었을 시각. 여기서부터 세면 앱이 깨어나지 않아도 시간이 흐른다
        var origin: Date

        init(phase: Phase, elapsed: Double, now: Date = .now) {
            self.phase = phase
            self.elapsed = elapsed
            origin = now.addingTimeInterval(-elapsed)
        }
    }

    let title: String
}
