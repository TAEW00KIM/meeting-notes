import Foundation

/// 영수증에 세는 말버릇. 미리 정한 말만 세고 회의에서 나온 말은 옮기지 않는다.
///
/// Gemini도 이 말들을 지우지 않는다(합성 목소리로 만든 회의 세 건을 네 번씩, 조용한 녹음에서 348번 가운데 344번).
public enum ReceiptHabit: String, CaseIterable, Sendable {
    case lastly = "마지막으로", oneMore = "하나만 더"
    case ildan = "일단", geureonikka = "그러니까", yakgan = "약간", sasil = "사실"

    /// 따옴표를 붙여 품목으로 찍는 말. 나머지는 "서비스로 드림"에 찍는다
    static let quoted: [ReceiptHabit] = [.lastly, .oneMore]
    static let free: [ReceiptHabit] = [.ildan, .geureonikka, .yakgan, .sasil]

    static func count(in texts: some Sequence<String>) -> [ReceiptHabit: Int] {
        texts.reduce(into: [:]) { count, text in
            for words in sentences(text) { for (index, word) in words.enumerated() {
                if let habit = habit(word, next: index + 1 < words.count ? words[index + 1] : nil) { count[habit, default: 0] += 1 }
            } }
        }
    }

    /// 이어진 낱말이 그대로 나온 횟수
    static func count(_ phrase: [String], in texts: some Sequence<String>) -> Int {
        texts.reduce(0) { total, text in
            total + sentences(text).reduce(0) { sum, words in sum + words.indices.count { words[$0...].starts(with: phrase) } }
        }
    }

    private static func sentences(_ text: String) -> [[String]] { text.split { ".?!\n".contains($0) }.map { $0.split { !$0.isLetter && !$0.isNumber }.map(String.init) } }

    /// "일단락", "사실을", "사실상"처럼 다른 뜻으로 쓴 말은 세지 않는다
    private static func habit(_ word: String, next: String?) -> ReceiptHabit? {
        switch word {
        case "일단", "일단은", "일단요": .ildan
        case "사실", "사실은": .sasil
        case "마지막으로", "마지막으로요": .lastly
        case "하나만" where next == "더" || next == "더요": .oneMore
        default:
            if word.hasPrefix("약간") { .yakgan }
            else if ["그러니까", "그니까", "그러니깐", "그니깐"].contains(where: word.hasPrefix) { .geureonikka }
            else { nil }
        }
    }
}
