import Foundation

/// 90Hz 아래를 자른다. 에어컨, 지하철, 도로의 웅웅거림은 여기에 몰려 있고 말소리는 거의 없다.
///
/// 이것을 남긴 채 보내면 Gemini가 멀리 앉은 사람의 작은 말을 배경으로 보고 건너뛴다.
/// 녹음 파일은 바꾸지 않고, 보내는 사본과 크기를 재는 데만 쓴다.
struct LowCut {
    /// 4차 버터워스를 2차 둘로 나눈 것
    private struct Stage {
        let b0: Double, b1: Double, b2: Double, a1: Double, a2: Double
        var z1 = 0.0, z2 = 0.0

        init(q: Double) {
            let w = 2 * Double.pi * 90 / VoiceFormat.sampleRate, alpha = sin(w) / (2 * q), a0 = 1 + alpha
            b0 = (1 + cos(w)) / 2 / a0
            b1 = -(1 + cos(w)) / a0
            b2 = b0
            a1 = -2 * cos(w) / a0
            a2 = (1 - alpha) / a0
        }

        mutating func next(_ x: Double) -> Double {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    private var first = Stage(q: 0.5412), second = Stage(q: 1.3066)

    mutating func next(_ sample: Double) -> Double { second.next(first.next(sample)) }
}
