import Foundation
import os

/// 한 사람이 이어서 말한 구간
public struct SpeakerTurn: Sendable, Equatable {
    public var speaker: Int
    public var start: Double
    public var end: Double

    public init(speaker: Int, start: Double, end: Double) {
        self.speaker = speaker
        self.start = start
        self.end = end
    }
}

/// 소리 파일에서 누가 언제 말했는지 나눈다. 이름은 모르고 번호만 붙인다.
public protocol SpeakerSeparator: Sendable {
    /// - Parameter people: 말하는 사람 수. nil이면 알아서 센다. 들리는 목소리가 이보다 적으면 적은 대로 돌려준다.
    /// - Parameter words: 이 소리에서 받아쓴 낱말. 받아쓰지 않은 옆자리 목소리를 회의하는 사람으로 세지 않는 데 쓴다. 비어 있으면 모두 센다.
    func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn]
}

/// 사람을 나누지 않은 까닭을 사용자에게 그대로 알려야 할 때 던진다.
public struct SeparationSkipped: Error {
    public let notice: String
    public init(_ notice: String) { self.notice = notice }
}

/// 기기 안에서 사람을 나눈다. 소리는 기기 밖으로 나가지 않는다.
/// 모델은 처음 한 번 huggingface.co의 고정된 커밋에서 내려받는다. 출처와 라이선스는 NOTICE.md
public struct LocalSpeakerSeparator: SpeakerSeparator {
    private let voices: VoiceTracker
    private let splitter: VoiceSplitter
    private let fallback: ClusteringSeparator

    /// - Parameter usesGPU: 아이폰에서는 앱이 뒤에 있으면 GPU를 쓸 수 없어 끈다.
    public init(usesGPU: Bool = true) {
        voices = VoiceTracker()
        splitter = VoiceSplitter(usesGPU: usesGPU)
        fallback = ClusteringSeparator(usesGPU: usesGPU)
    }

    /// 모델이 아직 없으면 미리 받아 둔다. 처음 쓰는 기기에서 첫 회의가 끝난 뒤 기다리지 않게 한다.
    public static func prefetch() async {
        try? await VoiceTracker.prefetch()
        await ClusteringSeparator.prefetch()
    }

    public func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn] {
        do {
            let turns = try await voices.turns(in: url, people: people, words: words)
            // 한 번 더 확인하는 것이라, 안 되면 나눈 그대로 쓴다
            let checked = try? await splitter.split(turns, in: url, limit: people)
            try Task.checkCancellation()
            return checked ?? turns
        } catch {
            try Task.checkCancellation()
            // 모델을 받지 못했거나 이 기기에서 돌지 않으면 예전 방식으로 나눈다
            Logger(subsystem: AppID.value, category: "사람 나누기").error("예전 방식으로 나눕니다: \(error)")
            return try await fallback.turns(in: url, people: people, words: words)
        }
    }
}
