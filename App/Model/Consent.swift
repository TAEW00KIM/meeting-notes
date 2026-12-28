import Foundation
import NotetakerKit

/// 회의의 녹음이나 글이 나가는 곳. 곳마다 따로 허락을 받고, 받기 전에는 키가 있거나 로그인되어 있어도 보내지 않는다.
nonisolated enum Consent: String, CaseIterable, Identifiable {
    case google, anthropic, icloud

    var id: String { rawValue }
    private var key: String { "consent.\(rawValue)" }
    var isGiven: Bool { Setting.store.bool(forKey: key) }
    func set(_ isGiven: Bool) { Setting.store.set(isGiven, forKey: key) }

    /// 앱을 켤 때 한 번 부른다. 허락을 묻기 전부터 쓰던 사람은 보내는 것을 알고 켜 둔 것이라 그대로 두고, 새로 쓰는 사람은 모두 꺼진 채 시작한다.
    /// - Parameter hasMeetings: 이미 저장된 회의가 있는지
    static func settle(hasMeetings: Bool) {
        let store = Setting.store, mark = "consentSettled", wants = Setting.testNew
        if Setting.testHome != nil, wants == "reset" { for key in store.dictionaryRepresentation().keys where Setting.all.contains(key) || key.hasPrefix("consent") { store.removeObject(forKey: key) } }
        // 시험은 따로 정하지 않으면 전부터 쓰던 사람으로 돈다. 앞의 시험이 남긴 값은 보지 않는다
        let isPlainTest = Setting.testHome != nil && wants == nil
        guard isPlainTest || !store.bool(forKey: mark) else { return }
        let isOld = Setting.testHome != nil ? isPlainTest : hasMeetings || Setting.chosen.contains { store.object(forKey: $0) != nil }
        for consent in allCases { consent.set(isOld) }
        store.set(!isOld, forKey: Setting.isNew)
        store.set(!isOld, forKey: Setting.remindsToTell)
        store.set(true, forKey: mark)
    }

    var company: String {
        switch self {
        case .google: "Google"
        case .anthropic: "Anthropic"
        case .icloud: "iCloud"
        }
    }

    /// 무엇이
    var what: String {
        switch self {
        case .google: "녹음에서 말소리가 있는 부분, 받아쓴 글, 메모, 용어 사전, 회의 날짜와 붙인 이름"
        case .anthropic: "받아쓴 글, 메모, 용어 사전, 회의 날짜와 붙인 이름. 녹음은 보내지 않습니다."
        case .icloud: "녹음, 받아쓴 글, 메모, 정리, 제목과 날짜, 붙인 이름. 이미 저장된 회의도 보냅니다."
        }
    }

    /// 어디로
    var destination: String {
        switch self {
        case .google: "Google의 Gemini API. 내가 넣은 API 키로 바로 보냅니다. Google은 만 18세 이상만 이 API를 쓰게 합니다."
        case .anthropic: "이 맥에 로그인된 내 Claude Code를 거쳐 Anthropic으로 보냅니다."
        case .icloud: "내 iCloud. 같은 Apple 계정으로 로그인한 맥의 회의노트가 받으면 지웁니다."
        }
    }

    /// 보낸 뒤에 어떻게 되는지
    var after: String {
        switch self {
        case .google: "저장하지 않게 요청합니다. 남용을 막기 위한 기록은 Google에 얼마 동안 남을 수 있고, 무료로 쓰는 키로 보낸 내용은 Google이 제품을 개선하는 데 쓸 수 있습니다."
        case .anthropic: "모델 학습에 쓰이는지와 보관 기간은 내 Claude 계정 설정을 따릅니다. 정리할 때마다 내 구독 사용량을 씁니다."
        case .icloud: "맥에서 Claude Code로 정리하게 해 두었으면, 맥이 받아쓴 글을 Anthropic으로 보냅니다."
        }
    }

    /// 허락하지 않으면
    var otherwise: String {
        switch self {
        case .google: "허용하지 않으면 \(SendingText.device)에서만 받아씁니다."
        case .anthropic: "허용하지 않으면 정리하지 않고, 녹음과 받아쓴 글은 그대로 쓸 수 있습니다."
        case .icloud: "허용하지 않으면 회의는 이 아이폰에만 있습니다."
        }
    }
}

/// 허락을 거두었는데 보내려 했다. 처리하는 중에 거둔 것까지 막는다.
nonisolated struct NotAllowed: LocalizedError {
    let consent: Consent
    var errorDescription: String? { "\(consent.company)\(consent == .anthropic ? "으로" : "로") 보내는 것을 허용하지 않아 보내지 않았습니다." }
}

/// 보내기 직전에 허락을 다시 보는 받아쓰기
nonisolated struct AllowedRecognizer: SpeechRecognizer {
    let inner: any SpeechRecognizer
    let consent: Consent
    var engine: SpeechEngine { inner.engine }

    func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
        guard consent.isGiven else { throw NotAllowed(consent: consent) }
        return try await inner.transcribe(url, speaker: speaker, glossary: glossary, progress: progress)
    }
}

/// 보내기 직전에 허락을 다시 보는 정리
nonisolated struct AllowedProvider: SummaryProvider {
    let inner: any SummaryProvider
    let consent: Consent

    func summarize(_ request: SummaryRequest) async throws -> MeetingSummary {
        guard consent.isGiven else { throw NotAllowed(consent: consent) }
        return try await inner.summarize(request)
    }
}
