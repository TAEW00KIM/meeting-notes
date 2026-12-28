import Foundation
import os

/// 회의 시각. 멈춘 동안은 흐르지 않아서, 받아쓴 글의 시각과 녹음 파일의 자리가 늘 같다.
/// 소리를 쓰는 쪽이 액터를 기다리지 않고 읽어야 해서 잠금으로 지킨다.
final class RecordingClock: Sendable {
    private struct Pause { let start: Double; var end: Double? }
    private let begin: Double
    private let pauses = OSAllocatedUnfairLock(initialState: [Pause]())

    init(begin: Double = HostClock.now) { self.begin = begin }

    var isPaused: Bool { pauses.withLock { $0.last.map { $0.end == nil } ?? false } }

    func pause(at time: Double = HostClock.now) {
        pauses.withLock { if $0.last.map({ $0.end != nil }) ?? true { $0.append(Pause(start: time)) } }
    }

    func resume(at time: Double = HostClock.now) {
        pauses.withLock { if let last = $0.indices.last, $0[last].end == nil { $0[last].end = time } }
    }

    /// 녹음한 시간(초)
    func elapsed(at time: Double = HostClock.now) -> Double {
        pauses.withLock { pauses in pauses.filter { $0.start < time }.reduce(time - begin) { $0 - (min($1.end ?? time, time) - $1.start) } }
    }

    /// 이 때 들어온 소리가 회의의 몇 초인지. 멈춘 동안의 소리면 nil
    func position(of time: Double) -> Double? {
        let isInside = pauses.withLock { $0.contains { $0.start <= time && time < ($0.end ?? .infinity) } }
        return isInside ? nil : max(0, elapsed(at: time))
    }
}
