/// 녹음하는 곳이 받아쓰기 어려울 만큼 시끄러운지 본다. 한 녹음에 한 번만 알린다.
///
/// 최근 30초에서 큰 소리와 바닥 소음의 차이를 본다. 만든 자료에서는 13dB 아래가 소음이 말소리보다 5dB밖에 작지 않은 곳이었고,
/// 조용한 방은 26dB가 넘었다. 아무도 말하지 않는 조용한 방도 차이가 작으므로 바닥 소음이 실제로 클 때만 알린다.
struct NoiseHint {
    static let text = "주변 소리가 큽니다. 기기를 말하는 사람들 가까이에 두면 더 잘 받아씁니다."
    private static let frame = Int(VoiceFormat.sampleRate * SpeechRegions.step)
    private static let window = Int(30 / SpeechRegions.step), stride = Int(5 / SpeechRegions.step)

    private var filter = LowCut(), sum = 0.0, count = 0, levels: [Double] = [], fresh = 0, streak = 0, isDone = false

    /// - Returns: 지금 알려야 하면 true
    mutating func feed(_ samples: [Int16]) -> Bool {
        guard !isDone else { return false }
        for sample in samples {
            let value = filter.next(Double(sample))
            sum += value * value
            count += 1
            guard count == Self.frame else { continue }
            levels.append(LeakFilter.decibels(sum / Double(count)))
            (sum, count, fresh) = (0, 0, fresh + 1)
            guard fresh >= Self.stride, levels.count >= Self.window else { continue }
            fresh = 0
            levels.removeFirst(levels.count - Self.window)
            let sorted = levels.sorted(), floor = sorted[Self.window / 10], loud = sorted[Self.window * 19 / 20]
            streak = loud - floor < 13 && floor > -50 ? streak + 1 : 0
            if streak == 3 { isDone = true; return true }
        }
        return false
    }
}
