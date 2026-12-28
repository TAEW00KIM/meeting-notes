import Foundation

/// 녹음의 크기에서 침묵과 말을 잰다. 주변이 시끄러우면 재지 않는다.
struct ReceiptSound: Sendable {
    /// 큰 소리와 바닥 소음의 차이(dB). 24 위에서는 말버릇이 97% 남았고 21에서는 77%, 16에서는 59%였다(합성 목소리로 만든 회의)
    static let clear = 24.0
    /// 이보다 길게(초) 아무도 말하지 않아야 침묵으로 친다
    static let shortest = 3.0
    /// `SpeechRegions`는 말의 앞뒤를 이만큼(초) 넓혀 잡는다
    private static let padding = 0.7

    let isClear: Bool
    /// 읽을 녹음이 있었는지. 없으면 시끄러운 것이 아니라 모르는 것이다
    let isKnown: Bool
    private(set) var silence: ReceiptFacts.Silence?
    /// 첫 말부터 마지막 말까지에서 침묵을 뺀 것
    private(set) var talk: Double?

    /// - Parameter tracks: 트랙마다 0.05초 간격의 크기(저음을 자르고 잰 것)
    init(_ tracks: [[Double]]) {
        isKnown = !tracks.isEmpty
        var voiced: [Range<Double>] = []
        for range in tracks.flatMap(SpeechRegions.stretches).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = voiced.last, range.lowerBound <= last.upperBound { voiced[voiced.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound) } else { voiced.append(range) }
        }
        isClear = !voiced.isEmpty && tracks.allSatisfy(Self.isClear)
        guard isClear, let first = voiced.first, let last = voiced.last else { return }
        let gaps = zip(voiced, voiced.dropFirst()).map { $1.lowerBound - $0.upperBound + Self.padding }.filter { $0 >= Self.shortest }
        let total = gaps.reduce(0, +)
        silence = .init(count: gaps.count, seconds: total)
        talk = max(0, last.upperBound - first.lowerBound - total)
    }

    static func read(_ recordings: [URL]) async -> ReceiptSound {
        var tracks: [[Double]] = []
        for url in recordings {
            guard let levels = try? await LeakFilter.levels(url, lowCut: true) else { return ReceiptSound([]) }
            tracks.append(levels)
        }
        return ReceiptSound(tracks)
    }

    /// 아무도 말하지 않은 트랙은 차이가 작아도 된다
    private static func isClear(_ levels: [Double]) -> Bool {
        guard !levels.isEmpty else { return false }
        let sorted = levels.sorted(), floor = sorted[sorted.count / 10], loud = sorted[sorted.count * 19 / 20]
        return loud < -50 || loud - floor >= clear
    }
}
