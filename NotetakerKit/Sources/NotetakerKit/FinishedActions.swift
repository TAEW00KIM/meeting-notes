import Foundation

/// 다시 정리해도 끝냈다는 표시가 맞는 일에 남게 한다. 모델은 같은 일도 매번 다르게 적는다.
///
/// 같은 일인지는 근거로 단 줄이 겹치는지와 글이 비슷한지를 함께 본다. 애매하면 새 일에는 표시하지 않고 끝낸 일을 그대로 남긴다.
/// 같은 일이 두 줄로 보이는 것은 바로 알아보고 고칠 수 있지만, 안 한 일에 붙은 표시나 사라진 기록은 알아채기 어렵기 때문이다.
enum FinishedActions {
    typealias Action = MeetingSummary.Action

    /// 같은 가짜 회의를 세 번씩 정리한 실제 답에서, 근거가 겹치는 같은 일은 글이 0.48 이상 비슷했다
    static let similar = 0.45
    /// 근거가 늘었으면 다른 일이 합쳐졌을 수 있다. 그런 답은 0.55까지 나왔다
    private static let similarWithMoreSources = 0.6
    /// 이어 붙인 말이 늘었으면 거의 같아야 한다
    private static let nearlyEqual = 0.8
    /// 짝의 후보 둘이 이만큼도 차이 나지 않으면 가리지 않는다
    private static let margin = 0.1
    /// 한 일이 다른 일에 들어 있다고 보는 비율
    private static let contained = 0.7

    static func carry(from old: [Action], to new: [Action]) -> [Action] {
        guard old.contains(where: \.isDone) else { return new }
        var result = new
        var before = Set(old.indices), after = Set(new.indices), kept: [Int] = []

        // 가장 비슷한 것부터 하나씩 짝짓는다. 안 끝낸 일도 함께 짝지어야 비슷한 다른 일의 표시를 가져오지 않는다
        var pairs = old.indices.flatMap { o in new.indices.compactMap { n in score(old[o], new[n]).map { (old: o, new: n, score: $0) } } }
        while let best = pairs.max(by: { $0.score < $1.score }) {
            let rivals = pairs.filter { ($0.old == best.old) != ($0.new == best.new) && $0.score > best.score - margin }
            // 어느 쪽으로 짝지어도 결과가 같으면 애매하지 않다
            let isUnclear = rivals.contains { $0.new == best.new ? old[$0.old].isDone != old[best.old].isDone : old[best.old].isDone }
            if isUnclear {
                if old[best.old].isDone { kept.append(best.old) }
                for rival in rivals where rival.new == best.new && old[rival.old].isDone { kept.append(rival.old) }
                let unclear = Set(kept)
                before.subtract(unclear)
                pairs.removeAll { unclear.contains($0.old) }
                // 끝낸 일을 뺐으면 남은 것끼리 다시 짝짓는다
                continue
            }
            result[best.new].isDone = old[best.old].isDone
            before.remove(best.old)
            after.remove(best.new)
            pairs.removeAll { $0.old == best.old || $0.new == best.new }
        }

        // 나뉜 일: 끝낸 일의 한 부분이면 끝난 것이다
        var used: Set<Int> = []
        for n in after.sorted() {
            let wholes = old.indices.filter { isPart(new[n], of: old[$0]) }
            guard !wholes.isEmpty, wholes.allSatisfy({ old[$0].isDone }) else { continue }
            result[n].isDone = true
            after.remove(n)
            used.formUnion(wholes)
        }
        // 합쳐진 일: 부분을 모두 끝냈을 때만 끝난 것이다
        for n in after.sorted() {
            let parts = before.filter { isPart(old[$0], of: new[n]) }
            guard parts.count >= 2, parts.allSatisfy({ old[$0].isDone }), Set(new[n].sources).isSubset(of: parts.flatMap { old[$0].sources }),
                  share(of: pieces(new[n].text), in: parts.flatMap { pieces(old[$0].text) }) >= contained else { continue }
            result[n].isDone = true
            used.formUnion(parts)
        }
        let left = before.subtracting(used).union(kept).filter { old[$0].isDone }
        return result + left.sorted().map { old[$0] }
    }

    /// 같은 일일 수 없으면 nil
    private static func score(_ old: Action, _ new: Action) -> Double? {
        guard !disagrees(old, new), !hasLongerEnd(old.text, new.text), !hasLongerEnd(new.text, old.text) else { return nil }
        let before = Set(old.sources), after = Set(new.sources), shared = before.intersection(after).count
        let likeness = likeness(old.text, new.text)
        if shared == 0 {
            // 다시 받아써 근거를 잃었거나 모델이 다른 줄을 댔다. 글과 기한까지 같을 때만 같은 일이다
            guard likeness == 1, before.isEmpty || old.due == new.due else { return nil }
        } else {
            let needed = joints(new.text) > joints(old.text) ? nearlyEqual : after.isSubset(of: before) ? similar : similarWithMoreSources
            guard likeness >= needed else { return nil }
        }
        let overlap = Double(shared) / Double(max(1, before.union(after).count))
        return likeness + overlap * 0.3 + (old.owner == new.owner ? 0.2 : 0) + (old.due == new.due ? 0.1 : 0)
    }

    /// 담당이 다르거나 "1차"와 "2차"처럼 숫자가 다르면 다른 일이다. 한쪽에만 있으면 모델이 빠뜨린 것일 수 있다.
    private static func disagrees(_ a: Action, _ b: Action) -> Bool {
        if let mine = a.owner, let other = b.owner, mine != other { return true }
        let first = numbers(a.text), second = numbers(b.text)
        return !first.isEmpty && !second.isEmpty && first.isDisjoint(with: second)
    }

    /// "서버 종료"와 "서버 종료 안내문 작성"은 다른 일이다. "하기"나 "요청"처럼 짧은 끝말은 봐준다.
    private static func hasLongerEnd(_ long: String, _ short: String) -> Bool {
        let whole = String(letters(long)), part = String(letters(short))
        guard !part.isEmpty, let range = whole.range(of: part, options: .backwards) else { return false }
        return whole.distance(from: range.upperBound, to: whole.endIndex) > 2
    }

    private static func numbers(_ text: String) -> Set<String> { Set(text.matches(of: /[0-9]+/).map { String($0.output) }) }

    /// 여러 일을 이어 붙인 일의 한 부분인지. "안내문 작성"의 "안내문"처럼 낱말만 들어 있는 것은 아니다.
    private static func isPart(_ part: Action, of whole: Action) -> Bool {
        joints(whole.text) > joints(part.text) && !disagrees(part, whole) && !part.sources.isEmpty && Set(part.sources).isSubset(of: whole.sources)
            && share(of: pieces(part.text), in: pieces(whole.text)) >= contained
    }

    /// 일을 이어 붙이는 말의 수
    private static func joints(_ text: String) -> Int { text.matches(of: /(및|그리고|[^결효성초통경학 ]과|[가-힣]와|하고|하며|하여|해서|후|뒤|[,+·\/])(?= |$)/).count }

    // MARK: 글 견주기

    /// 두 글자씩 끊은 조각이 겹치는 정도. 0에서 1
    static func likeness(_ a: String, _ b: String) -> Double {
        if letters(a) == letters(b) { return 1 }
        let first = pieces(a), second = pieces(b)
        guard !first.isEmpty, !second.isEmpty else { return 0 }
        return Double(2 * common(first, second)) / Double(first.count + second.count)
    }

    private static func share(of part: [String], in whole: [String]) -> Double { part.isEmpty ? 0 : Double(common(part, whole)) / Double(part.count) }

    private static func common(_ a: [String], _ b: [String]) -> Int {
        var rest = Dictionary(b.map { ($0, 1) }, uniquingKeysWith: +)
        return a.count { piece in
            guard let left = rest[piece], left > 0 else { return false }
            rest[piece] = left - 1
            return true
        }
    }

    private static func letters(_ text: String) -> [Character] { text.lowercased().filter { $0.isLetter || $0.isNumber } }

    private static func pieces(_ text: String) -> [String] {
        let letters = letters(text)
        return zip(letters, letters.dropFirst()).map { String([$0, $1]) }
    }
}
