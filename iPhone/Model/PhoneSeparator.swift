import AVFoundation
import NotetakerKit
import os

/// 아이폰에서 사람 나누기. 메모리가 모자라 앱이 꺼지는 일을 막고, 꺼졌더라도 켤 때마다 되풀이하지 않는다.
struct PhoneSeparator: SpeakerSeparator {
    var inner: any SpeakerSeparator = LocalSpeakerSeparator(usesGPU: false)
    var attempts = URL.applicationSupportDirectory.appending(path: "\(AppID.value)/separating", directoryHint: .isDirectory)
    /// 0이면 알 수 없는 것이다(시뮬레이터)
    var available: @Sendable () -> Int = { os_proc_available_memory() }

    /// 새 방식은 맥에서 GPU를 끄고 55분에 223MB를 썼다. 그것이 안 되면 쓰는 예전 방식(5분에 186MB, 62분에 335MB)에 맞춘다.
    /// 아이폰에서는 측정하지 못해 두 배 넘게 잡는다.
    static func needed(minutes: Double) -> Int { Int(500 + 5 * minutes) * 1_048_576 }

    func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn] {
        let minutes = ((try? await AVURLAsset(url: url).load(.duration).seconds) ?? 0) / 60
        let free = available()
        if free > 0, free < Self.needed(minutes: minutes) {
            throw SeparationSkipped("메모리가 모자라 사람을 나누지 않았습니다. 다른 앱을 닫고 \"다시 받아쓰고 사람 나누기\"를 눌러 주세요.")
        }
        // 회의 폴더 이름. 소리 파일은 "<회의>/audio/mic.m4a"에 있다
        let mark = attempts.appending(path: url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent)
        let tried = (try? String(contentsOf: mark, encoding: .utf8)).flatMap(Int.init) ?? 0
        defer { try? FileManager.default.removeItem(at: mark) }
        guard tried < 2 else { throw SeparationSkipped("사람을 나누는 동안 앱이 꺼져서 나누지 않고 마쳤습니다.") }
        try? FileManager.default.createDirectory(at: attempts, withIntermediateDirectories: true)
        try? Data("\(tried + 1)".utf8).write(to: mark, options: .atomic)
        return try await inner.turns(in: url, people: people, words: words)
    }
}
