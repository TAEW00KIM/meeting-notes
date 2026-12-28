import Foundation
import NotetakerKit
import Testing
@testable import NotetakerPhone

struct SeparatorTests {
    private struct Inner: SpeakerSeparator {
        func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn] { [SpeakerTurn(speaker: 1, start: 0, end: 1)] }
    }

    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private let audio = URL(filePath: "/없는 곳/회의 하나/audio/mic.m4a")

    @Test func 메모리가_모자라면_나누지_않고_알린다() async {
        await #expect(throws: SeparationSkipped.self) { try await PhoneSeparator(inner: Inner(), attempts: folder) { 100_000_000 }.turns(in: audio, people: nil, words: []) }
    }

    @Test func 넉넉하거나_알_수_없으면_나누고_흔적을_지운다() async throws {
        for free in [0, 2_000_000_000] { #expect(try await PhoneSeparator(inner: Inner(), attempts: folder) { free }.turns(in: audio, people: nil, words: []).count == 1) }
        #expect((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) == [])
    }

    @Test func 두_번_꺼졌으면_건너뛰고_그다음에는_다시_해_본다() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("2".utf8).write(to: folder.appending(path: "회의 하나"))
        let separator = PhoneSeparator(inner: Inner(), attempts: folder) { 0 }
        await #expect(throws: SeparationSkipped.self) { try await separator.turns(in: audio, people: nil, words: []) }
        #expect(try await separator.turns(in: audio, people: nil, words: []).count == 1)
    }
}
