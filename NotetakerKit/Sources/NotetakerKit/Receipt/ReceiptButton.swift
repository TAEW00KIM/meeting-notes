import SwiftUI

/// 끝난 회의에 다는 "영수증" 단추. 누르기 전에는 아무것도 세거나 만들지 않는다.
public struct ReceiptButton: View {
    private let meeting: Meeting
    private let folder: MeetingStore.Folder
    private let transcript: [Segment]
    private let summary: MeetingSummary?
    private let all: [Meeting]
    @State private var isOpen = false

    public init(_ meeting: Meeting, in folder: MeetingStore.Folder, transcript: [Segment], summary: MeetingSummary?, all: [Meeting]) {
        self.meeting = meeting
        self.folder = folder
        self.transcript = transcript
        self.summary = summary
        self.all = all
    }

    public var body: some View {
        Button("영수증", systemImage: "receipt") { isOpen = true }
            .help("회의영수증 뽑기")
            .disabled(meeting.status != .ready || transcript.isEmpty)
            .sheet(isPresented: $isOpen) {
                ReceiptSheet(id: meeting.id) { await ReceiptFacts.read(meeting, in: folder, transcript: transcript, summary: summary, all: all) }
            }
    }
}
