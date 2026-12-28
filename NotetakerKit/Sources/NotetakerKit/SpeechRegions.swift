import Foundation

/// 말소리가 있는 구간. 조용한 곳까지 모델에 넣으면 없는 말을 지어낸다.
enum SpeechRegions {
    static let step = 0.05
    /// 모델이 한 번에 받는 길이는 35초다. 말이 빽빽해도 답이 잘리지 않게 더 짧게 자른다.
    static let longest = 28.0

    /// 모델에 한 번에 넣을 토막들(초). 되도록 쉬는 곳에서 자른다.
    static func chunks(_ levels: [Double]) -> [Range<Double>] {
        var chunks: [Range<Int>] = []
        let limit = Int(longest / step)
        for region in regions(levels) {
            if let last = chunks.last, region.upperBound - last.lowerBound <= limit, region.lowerBound - last.upperBound <= Int(2 / step) {
                chunks[chunks.count - 1] = last.lowerBound..<region.upperBound
                continue
            }
            var rest = region
            while rest.count > limit {
                // 뒤쪽 8초 가운데 가장 조용한 데서 자른다
                let window = (rest.lowerBound + limit - Int(8 / step))..<(rest.lowerBound + limit)
                let cut = window.min { levels[$0] < levels[$1] } ?? window.upperBound
                chunks.append(rest.lowerBound..<cut)
                rest = cut..<rest.upperBound
            }
            chunks.append(rest)
        }
        return chunks.map { Double($0.lowerBound) * step..<Double($0.upperBound) * step }
    }

    /// 말소리가 있는 자리들(초). 짧게 쉰 곳은 말의 흐름이 남게 그대로 둔다.
    static func stretches(_ levels: [Double]) -> [Range<Double>] {
        regions(levels).reduce(into: [Range<Int>]()) { result, region in
            if let last = result.last, region.lowerBound - last.upperBound <= Int(1.5 / step) { result[result.count - 1] = last.lowerBound..<max(last.upperBound, region.upperBound) } else { result.append(region) }
        }
        .map { Double($0.lowerBound) * step..<Double($0.upperBound) * step }
    }

    /// 이보다 커야 말소리로 본다. 방이 시끄러우면 바닥 소음에 맞춰 올린다.
    static func threshold(_ levels: [Double]) -> Double {
        guard !levels.isEmpty else { return 0 }
        let floor = levels.sorted()[levels.count / 5]
        return min(-35, max(-55, floor + 10))
    }

    /// 소리가 없는 자리에 적힌 낱말은 지어낸 것이다.
    static func isAudible(_ word: TimedWord, _ levels: [Double], _ threshold: Double) -> Bool {
        let first = max(0, Int(word.start / step) - 1), last = min(levels.count, Int(word.end / step) + 2)
        return first < last && levels[first..<last].contains { $0 > threshold }
    }

    private static func regions(_ levels: [Double]) -> [Range<Int>] {
        let threshold = threshold(levels)
        var loud: [Range<Int>] = []
        for (index, level) in levels.enumerated() where level > threshold {
            // 낱말 사이의 짧은 틈은 한 구간으로 본다
            if let last = loud.last, index - last.upperBound < Int(0.6 / step) { loud[loud.count - 1] = last.lowerBound..<index + 1 } else { loud.append(index..<index + 1) }
        }
        // 0.1초도 안 되는 소리는 딸깍거림이다. 말의 앞뒤가 잘리지 않게 조금 넓힌다
        return loud.filter { $0.count >= 3 }.map { max(0, $0.lowerBound - 6)..<min(levels.count, $0.upperBound + 8) }
    }
}
