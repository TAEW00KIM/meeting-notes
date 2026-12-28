import NotetakerKit
import SwiftUI

struct SpeakerNameSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MeetingItem
    let speaker: Speaker
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    private var name: String { item.meeting.names.label(speaker) ?? "처음 사람" }

    private var guess: NameGuess? { item.meeting.openGuesses.first { $0.speaker == speaker } }
    private var attendees: [String] { item.meeting.freeNames(for: speaker) }
    private var used: [String] { model.usedNames.filter { !attendees.contains($0) } }

    var body: some View {
        NavigationStack {
            Form {
                if let guess {
                    Section {
                        Button("맞아요, \(guess.name) 님입니다") { save(guess.name) }
                    } footer: {
                        if let source = item.transcript.first(where: { guess.sources.contains($0.id) }) { Text("근거 \(Timecode.string(source.start)) \"\(source.text)\"") } else { Text("다시 받아쓰기 전에 붙인 이름입니다. 나뉜 말이 달라져 다시 묻습니다.") }
                    }
                }
                Section {
                    TextField(name, text: $draft).focused($isFocused).onSubmit { save(draft) }.accessibilityLabel("이름")
                    if name != SpeakerNames.me { Button("나로 지정") { save(SpeakerNames.me) } }
                } footer: {
                    Text("이 회의에서 같은 사람으로 나뉜 말과 할 일의 담당이 모두 바뀝니다. 비워 두면 처음 이름으로 돌아갑니다.")
                }
                if !attendees.isEmpty { Section("참석자") { ForEach(attendees, id: \.self) { attendee in Button(attendee) { save(attendee) } } } }
                if !used.isEmpty {
                    Section("쓰던 이름") { ForEach(used, id: \.self) { used in Button(used) { save(used) } } }
                }
            }
            .navigationTitle("\(name)의 이름")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("저장") { save(draft) } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            draft = SpeakerNames.isPlaceholder(name) ? "" : name
            // 고를 이름이 있으면 자판이 가리지 않게 한다
            isFocused = guess == nil && attendees.isEmpty
        }
    }

    private func save(_ name: String) {
        model.renameSpeaker(speaker, in: item.id, to: name)
        dismiss()
    }
}
