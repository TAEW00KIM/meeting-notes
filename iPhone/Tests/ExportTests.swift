import AVFoundation
import CoreTransferable
import NotetakerKit
import Testing
import UniformTypeIdentifiers
@testable import NotetakerPhone

@MainActor
struct ExportTests {
    private func item() throws -> MeetingItem {
        let store = MeetingStore(root: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let meeting = Meeting(title: "1/2월 계획: 검토", status: .ready), folder = try store.create(meeting)
        return MeetingItem(meeting: meeting, folder: folder, transcript: [Segment(id: 1, speaker: .person(1), start: 3, end: 5, text: "시작하겠습니다.")], memo: "메모 한 줄")
    }

    @Test func 회의록에_글과_메모가_들어간다() async throws {
        let data = try await MeetingNote(item: item()).exported(as: #require(UTType(filenameExtension: "md")))
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.hasPrefix("# 1/2월 계획: 검토") && text.contains("0:03 **화자 1** 시작하겠습니다.") && text.contains("메모 한 줄"))
    }

    @Test func 녹음은_원본_그대로_나간다() async throws {
        let item = try item(), sound = Data((0..<5000).map { UInt8($0 % 251) })
        try sound.write(to: item.folder.audio.appending(path: "mic.m4a"))
        #expect(try await MeetingAudio(item: item).exported(as: .audio) == sound)
    }

    @Test func 파일_이름에_쓸_수_없는_글자를_바꾸고_앞의_것을_지운다() throws {
        let meeting = try item().meeting
        let first = try ExportFile.place(meeting, extension: "md")
        #expect(first.lastPathComponent == "1 2월 계획  검토.md")
        try Data("옛것".utf8).write(to: first)
        #expect(try FileManager.default.fileExists(atPath: ExportFile.place(meeting, extension: "md").path) == false)
    }
}
