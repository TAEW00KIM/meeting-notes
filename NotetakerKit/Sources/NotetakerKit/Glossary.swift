import Foundation

/// 용어 사전. 한 줄에 하나씩 "정하린" 또는 "Redis = 레디스, 래디스"처럼 적는다. "=" 오른쪽은 소리 나는 대로 읽은 말이다.
public struct Glossary: Sendable, Equatable {
    public struct Term: Sendable, Equatable {
        public var written: String
        public var spoken: [String]
    }

    public var terms: [Term]

    public init(terms: [Term] = []) { self.terms = terms }

    public init(text: String) {
        terms = text.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let written = parts.first, !written.isEmpty, !written.hasPrefix("#") else { return nil }
            let spoken = parts.count > 1
                ? parts[1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                : []
            return Term(written: written, spoken: spoken)
        }
    }

    /// 받아쓰기 엔진에 힌트로 넘길 말. 공식 문서가 권하는 상한이 100개다.
    public var hints: [String] { Array(terms.flatMap { [$0.written] + $0.spoken }.prefix(100)) }
}

/// 받아쓴 글에서 사전에 있는 말과 소리가 거의 같은 자리를 찾아 바른 표기로 바꾼다.
public struct GlossaryCorrector: Sendable {
    public struct Change: Sendable, Equatable {
        public let from: String
        public let to: String
        /// 0이면 소리가 같고 표기만 다르다.
        public let distance: Double
    }

    private struct Reading: Sendable {
        let written: String
        let syllables: Int
        let sound: [Jamo]
        let spelled: String
    }

    private struct Match {
        var range: Range<String.Index>
        var words: Int
        var written: String
        var distance: Double
    }

    private let readings: [Reading]
    private let looseness: Double

    /// - Parameter looseness: 소리가 이 비율까지 달라도 같은 말로 본다. 짧은 말에는 더 엄하게 적용한다.
    public init(_ glossary: Glossary, looseness: Double = 0.25) {
        self.looseness = looseness
        readings = glossary.terms.flatMap { term in
            ([term.written] + term.spoken).compactMap { spoken in
                let spelled = spoken.filter { !$0.isWhitespace }
                guard spelled.count >= 2 else { return nil }
                return Reading(written: term.written, syllables: spelled.count, sound: Jamo.split(spelled), spelled: spelled.lowercased())
            }
        }
    }

    public func correct(_ text: String) -> (text: String, changes: [Change]) {
        guard !readings.isEmpty else { return (text, []) }
        let words = Self.words(in: text)
        var result = ""
        var changes: [Change] = []
        var cursor = text.startIndex
        var index = 0
        while index < words.count {
            guard let match = bestMatch(in: text, words: words, at: index) else { index += 1; continue }
            let original = String(text[match.range])
            result += text[cursor..<match.range.lowerBound]
            result += match.written
            cursor = match.range.upperBound
            if original != match.written { changes.append(Change(from: original, to: match.written, distance: match.distance)) }
            index += match.words
        }
        result += text[cursor...]
        return (result, changes)
    }

    /// 이 낱말에서 시작하는 글자들. 용어마다 다시 나누지 않도록 한 번만 만든다.
    private struct Letters {
        var positions: [String.Index] = []
        var characters: [Character] = []
        var sounds: [[Jamo]] = []
        /// 낱말마다 몇 번째 글자에서 시작하고 끝나는지
        var words: [Range<Int>] = []
    }

    private static func letters(in text: String, words: [Range<String.Index>], from start: Int) -> Letters {
        var letters = Letters()
        for index in start..<min(start + 4, words.count) {
            // 쉼표나 마침표를 건너 낱말을 묶지 않는다
            if index > start, text[words[index - 1].upperBound..<words[index].lowerBound].contains(where: { !$0.isWhitespace }) { break }
            let first = letters.characters.count
            for position in text[words[index]].indices {
                letters.positions.append(position)
                letters.characters.append(text[position])
                letters.sounds.append(Jamo.split(String(text[position])))
            }
            letters.words.append(first..<letters.characters.count)
        }
        return letters
    }

    private func bestMatch(in text: String, words: [Range<String.Index>], at start: Int) -> Match? {
        let letters = Self.letters(in: text, words: words, from: start)
        // 소리만 비슷한 다른 낱말로 바꾸지 않게, 흔한 말은 정확히 같은 용어가 있을 때만 바꾼다
        let isCommon = Self.commonWords.contains { String(letters.characters[letters.words[0]]).hasPrefix($0) }
        var best: Match?
        for reading in readings {
            for length in max(2, reading.syllables - 1)...(reading.syllables + 1) where length <= letters.characters.count {
                guard let word = letters.words.firstIndex(where: { $0.contains(length - 1) }) else { continue }
                let tail = String(letters.characters[length..<letters.words[word].upperBound])
                guard Particle.canFollow(tail) else { continue }
                let isSame = length == reading.syllables && String(letters.characters[..<length]).lowercased() == reading.spelled
                var limit = limit(for: reading)
                // 짧은 말을 두 낱말에 걸쳐 찾으면 우연히 비슷한 경우가 많다("한도 안"과 "한도윤")
                if word > 0, reading.syllables <= 3 { limit /= 2 }
                if isCommon, !isSame { continue }
                let distance = isSame ? 0 : Jamo.distance(Array(letters.sounds[..<length].joined()), reading.sound, limit: limit)
                guard distance <= limit else { continue }
                if best.map({ (distance, -word) < ($0.distance, 1 - $0.words) }) ?? true {
                    let end = text.index(after: letters.positions[length - 1])
                    best = Match(range: words[start].lowerBound..<end, words: word + 1, written: reading.written, distance: distance)
                }
            }
        }
        return best
    }

    /// 회의에 자주 나오면서 다른 기술 용어와 소리가 비슷한 말. 여기 없는 말이 잘못 바뀌면 그 말도 용어 사전에 넣으면 된다.
    private static let commonWords = [
        "마이그레이션", "애니메이션", "애플리케이션", "커뮤니케이션", "콜백", "폴백", "플레이백", "피드백", "백업", "레이스", "서비스", "디바이스",
        "인터페이스", "데이터베이스", "프로세스", "릴리스", "인덱스", "클래스", "소스", "코스", "테스트", "리스트", "토스트", "호스트",
        "이미지", "메시지", "페이지", "패키지", "스토리지", "배지", "컨테이너", "디자이너", "컴포넌트", "이벤트", "클라이언트", "에이전트",
    ]

    private func limit(for reading: Reading) -> Double {
        // 로마자 표기는 글자가 정확히 같을 때만 바꾼다
        guard reading.spelled.contains(where: Jamo.isHangul) else { return 0 }
        return switch reading.syllables {
        case 2: looseness * 0.68
        case 3: looseness * 0.8
        default: looseness
        }
    }

    /// 띄어쓰기로 나눈 낱말. 앞뒤 문장부호와 기호는 뺀다.
    private static func words(in text: String) -> [Range<String.Index>] {
        text.split(whereSeparator: \.isWhitespace).compactMap { word in
            guard let first = word.firstIndex(where: { $0.isLetter || $0.isNumber }),
                  let last = word.lastIndex(where: { $0.isLetter || $0.isNumber }) else { return nil }
            return first..<text.index(after: last)
        }
    }
}

/// 용어 바로 뒤에 붙을 수 있는 말(조사, 이다). 그 밖의 글자가 남으면 다른 낱말로 본다.
enum Particle {
    private static let endings: Set<String> = [
        "은", "는", "이", "가", "을", "를", "과", "와", "랑", "이랑", "하고", "도", "만", "의", "에", "에서", "에게", "한테", "께", "께서",
        "로", "으로", "로서", "으로서", "로는", "으로는", "로도", "으로도", "로만", "부터", "까지", "에는", "에도", "에만", "에서는", "에서도",
        "에서만", "처럼", "보다", "마다", "나", "이나", "라고", "이라고", "라는", "이라는", "라서", "이라서", "님", "님이", "님은", "님께", "님께서",
        "씨", "씨가", "씨는", "입니다", "이에요", "예요", "이고", "이며", "인데", "이죠", "죠", "인가요", "이요", "요", "용", "쪽", "쪽은", "쪽도",
    ]

    static func canFollow(_ tail: String) -> Bool { tail.isEmpty || endings.contains(tail) }
}

/// 한글을 초성, 중성, 종성으로 나눈 소리 단위
struct Jamo: Equatable {
    /// 초성 0..., 중성 100..., 종성 200..., 한글이 아닌 글자는 1000 + 유니코드
    let code: Int

    static func isHangul(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { (0xAC00...0xD7A3).contains($0.value) } ?? false
    }

    static func split(_ text: String) -> [Jamo] {
        text.lowercased().unicodeScalars.flatMap { scalar -> [Jamo] in
            guard (0xAC00...0xD7A3).contains(scalar.value) else { return [Jamo(code: 1000 + Int(scalar.value))] }
            let value = Int(scalar.value) - 0xAC00
            let jamo = [Jamo(code: value / 588), Jamo(code: 100 + value % 588 / 28)]
            return value % 28 == 0 ? jamo : jamo + [Jamo(code: 200 + value % 28)]
        }
    }

    /// 0(같은 소리) ~ 1(전혀 다름)
    /// - Parameter limit: 이보다 멀면 끝까지 세지 않고 1을 돌려준다.
    static func distance(_ a: [Jamo], _ b: [Jamo], limit: Double = 1) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 1 }
        let longest = Double(max(a.count, b.count))
        let budget = limit * longest
        guard Double(abs(a.count - b.count)) <= budget else { return 1 }
        var row = (0...b.count).map(Double.init)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = Double(i)
            for j in 1...b.count {
                let substitution = diagonal + a[i - 1].cost(to: b[j - 1])
                diagonal = row[j]
                row[j] = min(substitution, row[j] + 1, row[j - 1] + 1)
            }
            if row.allSatisfy({ $0 > budget }) { return 1 }
        }
        return row[b.count] / longest
    }

    /// 귀로 거의 구분되지 않는 소리끼리는 덜 다르게 본다(ㅐ와 ㅔ, 예사소리와 된소리와 거센소리).
    private func cost(to other: Jamo) -> Double {
        if code == other.code { return 0 }
        for (group, cost) in Self.similar where group.contains(code) && group.contains(other.code) { return cost }
        return 1
    }

    private static let similar: [(Set<Int>, Double)] = [
        ([101, 105], 0), ([103, 107], 0), ([110, 111, 115], 0),
        ([0, 1, 15], 0.5), ([3, 4, 16], 0.5), ([7, 8, 17], 0.5), ([12, 13, 14], 0.5), ([9, 10], 0.5),
    ]
}
