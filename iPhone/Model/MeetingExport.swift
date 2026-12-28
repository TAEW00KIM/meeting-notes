import CoreTransferable
import NotetakerKit
import UniformTypeIdentifiers

/// 공유 메뉴로 내보내는 회의록. 받는 쪽에서 회의 제목으로 보이게 이름을 바꿔 건넨다.
nonisolated struct MeetingNote: Transferable {
    let meeting: Meeting
    let summary: MeetingSummary?
    let memo: String
    let transcript: [Segment]

    @MainActor init(item: MeetingItem) {
        meeting = item.meeting
        summary = item.summary
        memo = item.memo
        transcript = item.transcript
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(filenameExtension: "md") ?? .plainText) { note in
            let text = Markdown.document(note.meeting, summary: note.summary, memo: note.memo, transcript: note.transcript)
            let file = try ExportFile.place(note.meeting, extension: "md")
            try Data(text.utf8).write(to: file)
            return SentTransferredFile(file)
        }
    }
}

nonisolated struct MeetingAudio: Transferable {
    let meeting: Meeting
    let folder: MeetingStore.Folder

    @MainActor init(item: MeetingItem) {
        meeting = item.meeting
        folder = item.folder
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .audio) { audio in
            guard let source = audio.folder.recordings.first?.url else { throw AudioError.noAudio }
            let file = try ExportFile.place(audio.meeting, extension: source.pathExtension)
            try FileManager.default.copyItem(at: source, to: file)
            return SentTransferredFile(file)
        }
    }
}

nonisolated enum ExportFile {
    /// 임시 폴더의 빈 자리. 앞서 내보낸 것은 지운다.
    static func place(_ meeting: Meeting, extension name: String) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "export-\(meeting.id.uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let title = String(meeting.title.map { "/:\\".contains($0) || $0.isNewline ? " " : $0 }.prefix(60))
        let file = folder.appending(path: "\(title).\(name)")
        try? FileManager.default.removeItem(at: file)
        return file
    }
}
