/// 마친 뒤 무엇이 기기 밖으로 나가는지 한 줄로 알린다. 실제로 보내는 곳(`AppModel.route`)과 같은 값을 본다.
/// "이 기기에서만"이면 아무것도 나가지 않는다(`Outbound`).
nonisolated enum SendingText {
    /// 지금 설정, 키, 허락으로 나가게 되는 것
    struct Route: Equatable {
        /// 녹음을 Google로 보내 받아쓴다
        var audio = false
        /// 글을 보내 정리할 곳. 정리할 수 없으면 nil
        var summary: SummaryMethod?
        /// 회의를 내 iCloud로 맥에 보낸다
        var icloud = false
        /// 나가는 것이 하나도 없으면 "이 기기에서만"을 고를 까닭이 없다
        var isEmpty: Bool { !audio && summary == nil && !icloud }
    }

    #if os(iOS)
    static let device = "이 아이폰"
    #else
    static let device = "이 맥"
    #endif

    static func afterRecording(staysLocal: Bool, summarizes: Bool, route: Route) -> String {
        if staysLocal { return local(summarizes, route) }
        guard let text = sent(summarizes, route) else { return nothing(route) }
        return (text.hasPrefix(device) ? text : "마치면 \(text)") + icloud(route)
    }

    static func afterRedo(staysLocal: Bool, summarizes: Bool, route: Route) -> String {
        if staysLocal { return "\(local(false, route)).\(summarizes && route.summary != nil ? " 정리는 하지 않고, 전에 한 정리가 있으면 남깁니다." : "")" }
        guard let text = sent(summarizes, route) else { return nothing(route) + "." }
        return (text.hasPrefix("녹음") ? "이 회의의 \(text)" : text) + icloud(route) + "."
    }

    static func drop(staysLocal: Bool, summarizes: Bool, route: Route) -> String {
        guard !staysLocal, route.audio || (summarizes && route.summary != nil) else { return "놓으면 \(device)에서만 받아씁니다" }
        let place = route.audio ? "Google로 보내" : "\(device)에서"
        guard summarizes, let method = route.summary else { return "놓으면 \(place) 받아씁니다" }
        return method == .claude ? "놓으면 \(place) 받아쓰고 Claude로 정리합니다" : "놓으면 \(place) 받아쓰고 정리합니다"
    }

    private static func local(_ summarizes: Bool, _ route: Route) -> String {
        "녹음도 글도 \(device) 밖으로 나가지 않습니다\(summarizes && route.summary != nil ? ". 그래서 정리는 하지 않습니다" : "")"
    }

    private static func sent(_ summarizes: Bool, _ route: Route) -> String? {
        switch (route.audio, summarizes ? route.summary : nil) {
        case (true, .claude): "녹음은 Google로, 받아쓴 글은 Anthropic으로 전송됩니다"
        case (true, .gemini): "녹음과 받아쓴 글이 Google로 전송됩니다"
        case (true, nil): "녹음이 Google로 전송됩니다"
        case (false, .claude): "\(device)에서 받아쓰고, 받아쓴 글이 Anthropic으로 전송됩니다"
        case (false, .gemini): "\(device)에서 받아쓰고, 받아쓴 글이 Google로 전송됩니다"
        case (false, nil): nil
        }
    }

    private static func nothing(_ route: Route) -> String {
        route.icloud ? "\(device)에서 받아쓰고, 회의는 내 iCloud로 맥에도 갑니다" : "녹음도 글도 \(device) 밖으로 나가지 않습니다"
    }

    private static func icloud(_ route: Route) -> String { route.icloud ? ". 회의는 내 iCloud로 맥에도 갑니다" : "" }
}
