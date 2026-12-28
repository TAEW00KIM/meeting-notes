import Foundation
import NotetakerKit
import Observation

/// 아이폰이 내 iCloud에 넣은 회의를 받아 목록에 넣고, Claude로 다시 한 정리를 돌려보낸다. 순서와 까닭은 `MacMail`에 있다.
@Observable @MainActor
final class PhoneInbox {
    enum State: Equatable { case connecting, ready, failed(String) }

    private(set) var state = State.connecting
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var mail: MacMail?
    @ObservationIgnored private var watch: MailWatch?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var runsAgain = false
    /// 켠 뒤로 아이폰에서 켠 표시를 한 번은 다 살폈다
    @ObservationIgnored private var hasCheckedHolds = false
    /// 정리에 실패하면 한 시간 뒤에 다시 한다. 앱을 다시 켜도 다시 한다
    @ObservationIgnored private var tried: [UUID: Date] = [:]

    init(model: AppModel) { self.model = model }

    /// 앱을 켤 때 한 번 부른다.
    func start() {
        Task {
            // 로그인하거나 iCloud Drive를 켜고 돌아왔을 수 있다
            for await _ in NotificationCenter.default.notifications(named: .NSUbiquityIdentityDidChange).map({ _ in () }) {
                watch?.stop()
                (mail, watch) = (nil, nil)
                await run()
            }
        }
        Task { await run() }
    }

    /// 꺼져 있던 사이 아이폰에서 켠 표시를 먼저 반영하고 나서 아이폰의 회의를 처리하게 한다.
    /// iCloud를 볼 수 없으면(로그아웃, 30초 넘게 답이 없음) 알 길이 없으므로 더 기다리지 않는다.
    func waitForHolds() async {
        for _ in 0..<150 {
            if hasCheckedHolds { return }
            if case .failed = state { return }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// 아이폰에서 "이 아이폰에서만"을 켠 회의는 이 맥의 사본에도 표시를 켠다. 파일에 적힌 것을 보고 나서 알림을 지운다.
    private func hold(_ mail: MacMail, _ model: AppModel) async {
        for hold in await mail.holds() {
            if let item = model.item(hold.meeting) {
                if Outbound.allows(item.meeting) { model.setStaysLocal(hold.meeting, true) }
                guard model.store.meeting(in: item.folder)?.staysLocal == true else { continue }
            }
            try? await mail.finish(hold)
        }
        if mail.isPlain || watch?.hasGathered == true { hasCheckedHolds = true }
    }

    func soon() {
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await run() }
        }
    }

    func connect(_ mailbox: Mailbox) {
        guard let model, mail == nil else { return }
        mail = MacMail(store: model.store, mailbox: mailbox)
        state = .ready
        if mailbox.isPlain {
            Task { [weak self] in
                while self?.mail != nil {
                    try? await Task.sleep(for: .seconds(1))
                    await self?.run()
                }
            }
        } else { watch = MailWatch(mailbox) { [weak self] in self?.soon() } }
    }

    func run() async {
        guard !isRunning else { return runsAgain = true }
        isRunning = true
        defer { isRunning = false }
        if mail == nil {
            do {
                guard let mailbox = try await Mailbox.standard() else { return hasCheckedHolds = true }
                connect(mailbox)
            } catch { return state = .failed(error.localizedDescription) }
        }
        repeat {
            runsAgain = false
            guard let mail, let model else { return }
            await hold(mail, model)
            for arrival in await mail.arrivals(skipping: model.busy) {
                do { if try model.take(arrival) { try await mail.finish(arrival) } } catch { state = .failed("받은 회의를 저장하지 못했습니다. \(error.localizedDescription)") }
            }
            for item in model.items where item.phone != nil { model.refreshPhone(item.id) }
            for item in model.items where item.phone?.wantsSummary == true && item.meeting.status == .ready {
                if let last = tried[item.id], last.timeIntervalSinceNow > -3600, item.summary?.isByClaude != true { continue }
                await model.summarizeForPhone(item.id)
            }
        } while runsAgain
    }

    /// 정리가 끝난 회의의 정리를 아이폰으로 돌려보낸다.
    func answer(_ id: UUID) {
        tried[id] = .now
        Task {
            guard let mail, let item = model?.item(id) else { return }
            try? await mail.answer(item.folder)
            model?.refreshPhone(id)
        }
    }
}
