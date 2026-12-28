import BackgroundTasks
import UIKit

/// 받아쓰고 정리하는 동안 앱이 뒤로 가도 이어 하게 한다.
///
/// 앞에서 시작한 일은 시스템의 이어 하기(BGContinuedProcessingTask)에 맡긴다. 진행 상황을 시스템이 잠금 화면에 보인다.
/// 잠금 화면에서 마친 녹음은 앞에서 시작한 일이 아니라 맡길 수 없어, 뒤에서 잠깐 주어지는 시간만 쓴다.
/// 그 안에 못 끝낸 일은 앱을 다시 열 때 이어진다.
@MainActor
final class ContinuedWork {
    private var task: BGContinuedProcessingTask?
    private var isRequested = false
    private var assertion = UIBackgroundTaskIdentifier.invalid
    private var pending = 0
    private var ticker: Task<Void, Never>?
    /// 단계마다 이 값까지만 차오른다
    private var limit: Int64 = 0

    init() {
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification).map({ _ in () }) { self?.hold() }
        }
    }

    func begin(_ title: String) {
        pending += 1
        hold()
        request(title)
    }

    /// - Parameter progress: 0에서 1 사이
    func update(_ progress: Double) { limit = max(limit, Int64(progress * 100)) }

    func finish() {
        pending -= 1
        guard pending == 0 else { return }
        task?.progress.completedUnitCount = 100
        end(success: true)
        release()
    }

    /// 뒤에 있는 동안 할 일이 남았으면 시스템에 시간을 청한다. 전송이 끝나 깨어났을 때도 부른다.
    func hold() {
        guard pending > 0, assertion == .invalid else { return }
        assertion = UIApplication.shared.beginBackgroundTask(withName: "회의 정리") { [weak self] in
            MainActor.assumeIsolated { self?.release() }
        }
    }

    private func release() {
        guard assertion != .invalid else { return }
        UIApplication.shared.endBackgroundTask(assertion)
        assertion = .invalid
    }

    private func request(_ title: String) {
        guard !isRequested, UIApplication.shared.applicationState == .active, let bundle = Bundle.main.bundleIdentifier else { return }
        // 같은 이름을 두 번 등록하면 앱이 죽으므로 매번 새 이름을 쓴다
        let identifier = "\(bundle).process.\(UUID().uuidString)"
        let isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            nonisolated(unsafe) let task = task
            MainActor.assumeIsolated { self?.run(task) }
        }
        guard isRegistered else { return }
        limit = 0
        // 시뮬레이터에서는 늘 실패한다
        isRequested = (try? BGTaskScheduler.shared.submit(BGContinuedProcessingTaskRequest(identifier: identifier, title: "회의 정리", subtitle: title))) != nil
    }

    private func run(_ task: BGTask) {
        guard pending > 0, let task = task as? BGContinuedProcessingTask else {
            task.setTaskCompleted(success: true)
            isRequested = false
            return
        }
        self.task = task
        task.progress.totalUnitCount = 100
        task.expirationHandler = { [weak self] in Task { @MainActor in self?.end(success: false) } }
        // 진행이 멈춘 듯 보이는 일은 시스템이 먼저 끊는다. 단계 안에서 조금씩 올린다
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                if let self, let progress = self.task?.progress, progress.completedUnitCount < max(limit, 5) { progress.completedUnitCount += 1 }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func end(success: Bool) {
        ticker?.cancel()
        task?.setTaskCompleted(success: success)
        task = nil
        isRequested = false
    }
}
