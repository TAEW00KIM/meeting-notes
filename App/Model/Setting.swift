import Foundation
import NotetakerKit

/// 정리를 맡길 곳. 받아쓰기와는 따로 정한다.
nonisolated enum SummaryMethod: String {
    case gemini
    /// 이 맥에 로그인된 Claude Code. API 비용 대신 구독 사용량을 쓴다
    case claude

    var name: String { self == .claude ? "Claude" : "Gemini" }
    /// 글을 받는 회사
    var company: String { self == .claude ? "Anthropic" : "Google" }
}

nonisolated enum Setting {
    static let summarizes = "summarizes"
    static let model = "model"
    /// 정리를 맡길 곳(`SummaryMethod`)
    static let summaryMethod = "summaryMethod"
    static let layout = "layout"
    static let showsMini = "showsMiniRecorder"
    static let textScale = "textScale"
    /// 켜면 녹음을 Google로 보내 받아쓴다. 회의마다 끌 수 있다.
    static let usesGemini = "transcribesWithGemini"

    /// 아이폰: 회의를 내 iCloud로 맥에 보낸다
    static let showsOnMac = "showsOnMac"
    /// 아이폰: 맥이 받은 회의를 Claude로 다시 정리해 돌려받는다
    static let summarizesOnMac = "summarizesOnMac"

    /// 처음 안내를 아직 닫지 않았다
    static let isNew = "isNew"
    /// 녹음을 시작할 때 함께 있는 사람에게 알리라고 적는다. 전부터 쓰던 사람에게는 적지 않는다
    static let remindsToTell = "remindsToTell"

    /// 사용자가 바꿀 수 있는 설정. 하나라도 저장되어 있으면 새로 쓰는 사람이 아니다
    static let chosen = [summarizes, model, summaryMethod, layout, showsMini, textScale, usesGemini, showsOnMac, summarizesOnMac]
    /// 뒤의 둘은 `Consent.settle`이 적는다. 적는 도중에 앱이 꺼져 이것만 남을 수 있어, 쓰던 사람인지 가르는 데 쓰지 않는다
    static let all = chosen + [isNew, remindsToTell]

    /// 시험용 자료를 쓰는 폴더. 진짜 앱이면 nil
    #if os(iOS) && !DEBUG
    static let testHome: String? = nil
    static let testNew: String? = nil
    #else
    /// 새로 쓰는 사람으로 시험한다: reset(처음부터), keep(앞의 시험에 이어서)
    static var testNew: String? { ProcessInfo.processInfo.environment["NOTETAKER_NEW"] }
    static let testHome = ProcessInfo.processInfo.environment["NOTETAKER_HOME"]
    #endif

    /// 시험할 때(NOTETAKER_HOME) 바꾼 설정이 실제로 쓰는 앱에 섞이지 않게 따로 둔다.
    nonisolated(unsafe) static let store = testHome == nil ? UserDefaults.standard : UserDefaults(suiteName: "\(AppID.value).test") ?? .standard
}
