import Foundation

/// 영수증 한 줄
struct ReceiptLine: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case row(String, String, String), center(String), big(String, isTrailing: Bool), rule(Character), gap(Double), bars
    }

    let kind: Kind
    var isBold = false
    /// 이 줄을 찍기 전에 뜸을 들이는 시간(초)
    var wait = 0.0

    var height: Double {
        switch kind {
        case .row: 23
        case .center: 22
        case .rule: 15
        case .big: 42
        case .bars: 58
        case .gap(let height): height
        }
    }

    /// 소리 내어 읽을 글. 선과 빈 줄은 읽지 않는다
    var text: String {
        switch kind {
        case .row(let name, let count, let value): [name, count, value].filter { !$0.isEmpty }.joined(separator: " ")
        case .center(let text), .big(let text, _): text
        case .rule, .gap, .bars: ""
        }
    }

    static func row(_ name: String, _ count: String = "", _ value: String = "", isBold: Bool = false, wait: Double = 0) -> Self { Self(kind: .row(name, count, value), isBold: isBold, wait: wait) }
    static func center(_ text: String, wait: Double = 0) -> Self { Self(kind: .center(text), wait: wait) }
    static func big(_ text: String, isTrailing: Bool = false, wait: Double = 0) -> Self { Self(kind: .big(text, isTrailing: isTrailing), isBold: true, wait: wait) }
    static func rule(_ mark: Character = "-") -> Self { Self(kind: .rule(mark)) }
    static func gap(_ height: Double = 8) -> Self { Self(kind: .gap(height)) }
    static let bars = Self(kind: .bars)
}

extension ReceiptFacts {
    /// 말버릇을 찍을 가장 적은 인원. 이보다 적으면 누가 한 말인지 바로 알 수 있다
    static let crowd = 4

    /// 회의방에 올리는 영수증. 이름, 회의 제목, 회의에서 나온 말은 넣지 않는다.
    func room() -> [ReceiptLine] {
        let habits = people >= Self.crowd ? habits ?? [:] : [:]
        var lines = head("회의방용", people: "\(people)명")
        var items: [ReceiptLine] = []
        if let talk, talk >= 1 { items.append(.row("말", "", Timecode.string(talk))) }
        if let silence, silence.count > 0 { items.append(.row("침묵", "\(silence.count)회", Timecode.string(silence.seconds))) }
        for habit in ReceiptHabit.quoted { if let count = habits[habit] { items.append(.row("\"\(habit.rawValue)\"", "\(count)회", wait: 0.26)) } }
        if !items.isEmpty { lines += [.row("품목", "수량", "시간"), .rule()] + items }
        let free = ReceiptHabit.free.compactMap { habit in habits[habit].map { (habit, $0) } }.sorted { $0.1 > $1.1 }
        if !free.isEmpty { lines += [.gap(), .center("[ 서비스로 드림 ]")] + free.map { .row($0.rawValue, "\($1)회", "무료") } }
        if !items.isEmpty || !free.isEmpty { lines.append(.rule()) }
        if let actions { lines.append(.row("할 일", "\(actions)건", actions > 0 ? "포장" : "없음")) }
        if let decisions { lines.append(.row("결론", "\(decisions)건", decisions > 0 ? "정상 판매" : "품절", isBold: true, wait: decisions > 0 ? 0.7 : 1)) }
        if actions != nil || decisions != nil { lines.append(.rule("=")) }
        if duration >= 1 { lines += [.row("쓰신 시간", "", Self.clock(duration)), .gap(), .row("합계", "", "\(people)명 x \(Self.length(Self.whole(duration)))", wait: 0.2), .big(Self.length(Self.whole(duration) * Double(people)), isTrailing: true, wait: 0.65), .rule("=")] }
        if duration >= 60 { lines += [.row("적립 포인트", "", "\(Int(duration / 60))점"), .center("(쓸 곳 없음)", wait: 0.35), .gap()] }
        // 짧게 끝내고 결론도 낸 회의
        let isRare = duration >= 1 && duration <= 900 && (decisions ?? 0) > 0
        lines += isRare ? [.center("이런 손님은 처음입니다.", wait: 0.9)] : [.center("지나간 시간은"), .center("교환, 환불되지 않습니다.")]
        if decisions == 0 { lines += [.center("결론은 이 영수증을 가져오시면"), .center("7일 안에 다시 찾아 드립니다.")] }
        return lines + [.gap(10), .bars, .center(isRare ? "자주 오지 마세요" : "다음 주에 또 오세요", wait: 0.3), .gap(20)]
    }

    /// 혼자 보는 영수증. 내 몫을 모르면 nil
    func own() -> [ReceiptLine]? {
        guard let mine else { return nil }
        var lines = head("본인 보관용", people: "나")
        lines += [.row("내가 말한 시간", "", Timecode.string(mine.seconds)), .row("전체에서", "", "\(min(100, Int((mine.seconds / duration * 100).rounded())))%")]
        var items: [ReceiptLine] = []
        if let count = mine.briefly, count > 0 {
            items.append(.row("\"짧게 말씀드리면\"", "\(count)회"))
            if let after = mine.afterBriefly { items.append(.row("  그 뒤로 이어진 말", "", "평균 \(Timecode.string(after))", wait: 0.8)) }
        }
        let often = ReceiptHabit.allCases.compactMap { habit in mine.habits?[habit].map { (habit, $0) } }.sorted { $0.1 > $1.1 }.prefix(4)
        items += often.map { .row("\"\($0.rawValue)\"", "\(max(habits?[$0] ?? 0, $1))회 중", "내 것 \($1)회") }
        if let count = mine.promises, count > 0 { items.append(.row("\"제가 할게요\"", "\(count)회")) }
        if !items.isEmpty { lines += [.rule()] + items }
        lines.append(.rule("="))
        if people > 1 {
            lines += [.row("들어 준 시간", "", "\(people - 1)명 x \(Timecode.string(mine.seconds))"), .big(Self.length(Self.whole(mine.seconds.rounded(.down) * Double(people - 1))), isTrailing: true, wait: 0.55),
                      .row("외상", "", "커피 \(people - 1)잔", isBold: true, wait: 0.75), .rule("=")]
        }
        return lines + [.gap(4), .center("다른 사람에게 보여 주지 마세요."), .gap(8), .bars, .center("영수증은 씹어서 버려 주세요", wait: 0.3), .gap(20)]
    }

    private func head(_ copy: String, people: String) -> [ReceiptLine] {
        var lines: [ReceiptLine] = [.gap(18), .big("회의영수증"), .center(copy), .gap()]
        if let order { lines.append(.row("번호", "", "이번 주 \(Self.nth(order)) 번째")) }
        // 멈췄다 이은 녹음은 길이로 끝난 시각을 알 수 없어 시작만 찍는다
        if let startsAt { lines.append(.row("시각", "", startsAt.formatted(.verbatim("\(month: .defaultDigits)/\(day: .defaultDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: .current, calendar: .current)) + " 시작")) }
        return lines + [.row("인원", "", people), .rule()]
    }

    private static func nth(_ number: Int) -> String {
        let names = ["첫", "두", "세", "네", "다섯", "여섯", "일곱", "여덟", "아홉", "열"]
        return number <= names.count ? names[number - 1] : "\(number)"
    }

    /// 5분이 넘으면 초를 버린다. 버린 값으로 곱해야 찍힌 곱셈이 맞는다
    private static func whole(_ seconds: Double) -> Double { seconds >= 300 ? (seconds / 60).rounded(.down) * 60 : seconds.rounded(.down) }

    /// "1시간 12분", "48분", "1분 20초"
    private static func length(_ seconds: Double) -> String {
        let total = Int(seconds), parts = [(total / 3600, "시간"), (total % 3600 / 60, "분"), (total % 60, "초")].filter { $0.0 > 0 }
        return parts.isEmpty ? "0초" : parts.map { "\($0.0)\($0.1)" }.joined(separator: " ")
    }

    private static func clock(_ seconds: Double) -> String { Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .hourMinuteSecond)) }
}
