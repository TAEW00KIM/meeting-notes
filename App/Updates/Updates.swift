import Foundation
import Observation
import Sparkle

/// 새 버전을 하루에 한 번 GitHub에 묻고, 사용자가 누르면 받아서 바꾼다. 받고 서명을 확인하고 바꾸는 일은 Sparkle이 한다.
/// 서명이 맞지 않는 목록과 파일은 받지 않게 하는 설정은 project.yml의 SU로 시작하는 값에 있다.
@Observable @MainActor
final class Updates: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    let gate: UpdateGate
    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    /// 회의 중이라 건너뛴 확인이 있는지
    @ObservationIgnored private var skipped = false
    /// 처음에 묻는 창에서 고른 것도 설정 화면에 바로 보이게 한다
    @ObservationIgnored private var dailyWatch: NSKeyValueObservation?

    /// 새 버전을 물을 주소가 없는 빌드(직접 빌드한 앱)와 시험에서는 nil
    init?(model: AppModel) {
        guard let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String, !feed.isEmpty, Setting.testHome == nil else { return nil }
        self.model = model
        gate = UpdateGate { model.isWorking }
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        dailyWatch = controller.updater.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.withMutation(keyPath: \.checksDaily) {} }
        }
        controller.startUpdater()
    }

    /// 하루에 한 번 스스로 확인할지. 처음에 묻고, 설정에서 바꾼다
    var checksDaily: Bool {
        get { access(keyPath: \.checksDaily); return controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func check() { controller.checkForUpdates(nil) }

    // MARK: SPUUpdaterDelegate

    /// 회의하는 동안에는 스스로 묻지 않는다. 화면을 함께 보는 중에 창이 뜨지 않게 하고, 끝나면 이어서 묻는다. 직접 누른 확인은 막지 않는다.
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard updateCheck == .updatesInBackground, model.isWorking else { return }
        if !skipped {
            skipped = true
            Task {
                while model.isWorking { try? await Task.sleep(for: .seconds(30)) }
                skipped = false
                if updater.automaticallyChecksForUpdates { updater.checkForUpdatesInBackground() }
            }
        }
        throw Busy()
    }

    private struct Busy: LocalizedError { let errorDescription: String? = "회의를 녹음하거나 정리하는 중이라 새 버전을 나중에 확인합니다." }

    /// "설치 및 재실행"을 눌렀을 때. 하던 일이 있으면 끝난 뒤에 바꾼다.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        let isPostponed = gate.postpone(installHandler)
        if isPostponed { model.alert = "녹음이나 정리가 끝나면 새 버전으로 바꾸고 다시 켭니다." }
        return isPostponed
    }
}
