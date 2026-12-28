import NotetakerKit
import Observation
import UIKit

/// 회의를 내 iCloud로 맥에 보내고, 맥이 Claude로 다시 한 정리를 받는다. 순서와 까닭은 `PhoneMail`에 있다.
@Observable @MainActor
final class MacOutbox {
    /// 보내지 못하는 까닭
    private(set) var problem: String?
    private(set) var states: [UUID: PhoneMail.State] = [:]
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var mail: PhoneMail?
    @ObservationIgnored private var watch: MailWatch?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var runsAgain = false

    init(model: AppModel) { self.model = model }

    static var isOn: Bool { Setting.store.bool(forKey: Setting.showsOnMac) && Consent.icloud.isGiven }

    func start() {
        Task {
            for await _ in NotificationCenter.default.notifications(named: .NSUbiquityIdentityDidChange).map({ _ in () }) {
                watch?.stop()
                (mail, watch) = (nil, nil)
                now()
            }
        }
        now()
    }

    /// 고치는 동안에는 멈춘 뒤에 한 번만 보낸다.
    func soon() {
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { now() }
        }
    }

    /// 앱을 내리는 중에도 끝까지 넣는다. 넣은 뒤 올리는 것은 시스템이 한다.
    func now() {
        let assertion = UIApplication.shared.beginBackgroundTask(withName: "맥으로 보내기")
        Task {
            await run()
            UIApplication.shared.endBackgroundTask(assertion)
        }
    }

    /// 표시를 켠 회의를 우편함에서 거두고, 맥이 이미 받은 사본에도 표시가 켜지게 알린다.
    func withdraw(_ id: UUID) {
        states[id] = nil
        Task {
            guard let mail else { return }
            await mail.withdraw(id)
            states = await mail.states()
        }
    }

    func connect(_ mailbox: Mailbox) {
        guard let model, mail == nil else { return }
        mail = PhoneMail(store: model.store, mailbox: mailbox)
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
                guard let mailbox = try await Mailbox.standard() else { return }
                connect(mailbox)
            } catch { states = [:]; return problem = Self.isOn ? error.localizedDescription : nil }
        }
        repeat {
            runsAgain = false
            guard let mail, let model else { return }
            if Self.isOn {
                for returned in await mail.replies() where model.take(returned) { await mail.discard(returned) }
                await mail.send(wantsClaude: Setting.store.bool(forKey: Setting.summarizesOnMac))
            } else {
                await mail.holdMarked()
                await mail.withdrawAll()
            }
            let now = await mail.states()
            if now != states { states = now }
            problem = now.values.compactMap { if case .failed(let problem) = $0 { problem.localizedDescription } else { nil } }.first
        } while runsAgain
    }

    /// 회의 화면에 한 줄로 보이는 것. 맥에서 보기를 껐으면 nil
    func line(_ meeting: Meeting) -> String? {
        guard Self.isOn else { return nil }
        guard Outbound.allows(meeting) else { return "\"이 아이폰에서만\"이라 맥으로 보내지 않습니다" }
        switch states[meeting.id] {
        case .uploading, .notSent: return "맥으로 보내는 중"
        case .waitingForMac: return "맥에서 회의노트를 켜면 나타납니다"
        case .received: return "맥에서도 볼 수 있음"
        case .failed(let problem): return failed(problem.localizedDescription)
        // 우편함을 열지 못하면 어느 회의도 상태가 없다
        case nil: return problem.map(failed)
        }
    }

    private func failed(_ reason: String) -> String { "맥으로 보내지 못했습니다. \(reason) 녹음은 이 아이폰에 그대로 있습니다." }

    /// 설정에 보이는 것
    var status: String {
        if let problem { return problem }
        let counts = Dictionary(grouping: states.values, by: { $0 == .received }).mapValues(\.count)
        let received = counts[true] ?? 0, left = counts[false] ?? 0
        if received + left == 0 { return "맥으로 보낸 회의 없음" }
        return left == 0 ? "\(received)개가 맥에 있음" : "\(received)개가 맥에 있음, \(left)개 보내는 중"
    }
}
