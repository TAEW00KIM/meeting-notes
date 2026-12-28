import Foundation

/// 받아쓰기가 "이번 주"를 "일본 주"로 적는 일이 잦다. 기한에서 주, 달 앞의 말이 "이번"이나 "다음"과 소리가 비슷하면 바로잡는다.
public enum DueDate {
    private static let known = ["이번", "다음", "다다음"]
    /// 주나 달 앞에 원래 올 수 있는 말
    private static let fine: Set<String> = ["이번", "다음", "다다음", "그다음", "지난", "저번", "요번", "첫", "첫째", "둘째", "셋째", "넷째", "마지막", "매", "한", "두", "세", "이", "그", "저", "몇"]

    public static func corrected(_ phrase: String) -> String {
        // 낱말 전체를 본다. 가운데부터 보면 "그다음 주"가 "다다음 주"로 바뀐다
        phrase.replacing(/(^|[ ,.])([가-힣]{2,3})( ?)(주|달)(?=$|[ ,.]|까지|에|안|내|중|초|말)/) { match in
            let word = String(match.output.2)
            guard !fine.contains(word) else { return String(match.output.0) }
            let sound = Jamo.split(word)
            let best = known.map { ($0, Jamo.distance(sound, Jamo.split($0))) }.min { $0.1 < $1.1 }
            guard let best, best.1 <= 0.4 else { return String(match.output.0) }
            return "\(match.output.1)\(best.0)\(match.output.3)\(match.output.4)"
        }
    }
}
