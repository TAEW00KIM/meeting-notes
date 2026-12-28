import FluidAudio
import Foundation

/// 정한 인원수가 실제로 들리는 목소리보다 많으면 한 사람이 둘로 갈린다. 목소리가 거의 같은 둘은 도로 합친다.
///
/// 거의 말하지 않은 사람까지 세어 인원을 정하면 가장 많이 말한 사람이 갈린다.
/// 갈린 둘의 거리는 0.1 안팎이고, 서로 다른 사람 사이의 거리는 0.3을 넘었다.
enum VoiceMerger {
    static let limit = 0.2

    /// - Returns: 합쳐질 사람 -> 남을 사람
    static func merges(_ voices: [String: [Float]]) -> [String: String] {
        let names = voices.keys.sorted()
        var target: [String: String] = [:]
        for (index, name) in names.enumerated() {
            guard let same = names[..<index].first(where: { target[$0] == nil && distance(voices[$0] ?? [], voices[name] ?? []) < limit }) else { continue }
            target[name] = same
        }
        return target
    }

    /// 한 사람으로 나온 녹음을 둘로 나눠 본 것을 받아들일지. 목소리가 충분히 다르고 둘 다 웬만큼 말했을 때만이다.
    ///
    /// 자동으로 세면 짧은 대화에서 두 사람이 한 사람으로 묶인다. 근거가 되는 목소리 조각이 적으면 묶는 쪽을 고르는 방식이라 그렇다
    /// (낭독을 이어 만든 짧은 두 사람 대화 40건 가운데 14건이 한 사람으로 나왔다).
    /// 혼자 말한 녹음을 억지로 둘로 나누면 거리가 0.4에 못 미치거나, 잡음뿐인 3초 아래 조각이 떨어져 나왔다.
    static func areDistinct(_ result: DiarizationResult) -> Bool {
        let voices = result.speakerDatabase ?? [:], names = Array(voices.keys)
        guard names.count == 2 else { return false }
        let time = result.segments.reduce(into: [String: Double]()) { $0[$1.speakerId, default: 0] += Double($1.endTimeSeconds - $1.startTimeSeconds) }
        return time.count == 2 && time.values.allSatisfy { $0 >= 4 } && distance(voices[names[0]] ?? [], voices[names[1]] ?? []) > 0.4
    }

    /// 코사인 거리. 0이면 같은 목소리
    static func distance(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        var product = 0.0, first = 0.0, second = 0.0
        for (x, y) in zip(a, b) {
            product += Double(x) * Double(y)
            first += Double(x) * Double(x)
            second += Double(y) * Double(y)
        }
        return first == 0 || second == 0 ? 1 : 1 - product / (first * second).squareRoot()
    }
}
