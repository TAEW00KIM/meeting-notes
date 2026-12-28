import Foundation
import NotetakerKit
import Observation

/// 하던 일이 끝날 때까지 새 버전으로 바꾸는 것을 미룬다. 바꾸려면 앱을 껐다 켜야 해서, 녹음이나 정리가 끊긴다.
@Observable @MainActor
final class UpdateGate {
    /// 새 버전으로 바꾸려고 일이 끝나기를 기다리는 중인지
    private(set) var isWaiting = false
    @ObservationIgnored private let isBusy: () -> Bool
    @ObservationIgnored private let rest: Duration
    @ObservationIgnored private var waiting: Task<Void, Never>?

    /// - Parameter rest: 일이 끝난 것처럼 보여도 이만큼 이어져야 정말 끝난 것으로 본다. 녹음을 마친 뒤 받아쓰기가 시작되기 전에 잠깐 비는 때가 있다
    init(rest: Duration = .seconds(3), isBusy: @escaping () -> Bool) { (self.rest, self.isBusy) = (rest, isBusy) }

    /// 지금 바꿔도 되면 false. 하던 일이 있으면 true를 돌려주고, 끝난 뒤에 `install`을 한 번 부른다.
    func postpone(_ install: @escaping () -> Void) -> Bool {
        waiting?.cancel()
        guard isBusy() else { return false }
        isWaiting = true
        waiting = Task { [weak self] in
            let clock = ContinuousClock()
            var quietSince: ContinuousClock.Instant?
            while let self, !Task.isCancelled {
                let start = self.isBusy() ? nil : quietSince ?? clock.now
                if let start, clock.now - start >= self.rest {
                    self.isWaiting = false
                    return install()
                }
                quietSince = start
                try? await Task.sleep(for: min(self.rest / 4, .milliseconds(500)))
            }
        }
        return true
    }
}

extension AppModel {
    /// 지금 앱을 끄면 끊기는 일이 있는지: 녹음, 받아쓰기, 정리, 내 목소리 등록, 모델 내려받기
    var isWorking: Bool {
        // 녹음을 끝내는 동안에는 회의가 아직 목록에 없다. 소리가 다 꺼질 때까지 본다
        recorder != nil || !CaptureStatus.shared.tracks.isEmpty || [.listening, .working].contains(owner.step) || nanoProgress != nil || items.contains { $0.meeting.status != .ready }
    }
}
