import NotetakerKit
import SwiftUI

struct TranscriptColumn: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    let target: TranscriptTarget?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playing: Int?

    var body: some View {
        let palette = SpeakerPalette(item)
        let paragraphs = Paragraph.list(item.transcript, name: item.meeting.names.label)
        let actions = actions, guesses = guesses(paragraphs)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(paragraphs.enumerated(), id: \.element.id) { index, paragraph in
                        let name = item.meeting.names.label(paragraph.speaker)
                        let isSame = index > 0 && item.meeting.names.label(paragraphs[index - 1].speaker) == name
                        ParagraphRow(
                            paragraph: paragraph, name: isSame ? nil : name, color: name.flatMap(palette.color) ?? .secondary,
                            marked: Set(target?.segments ?? []).intersection(paragraph.segments.map(\.id)),
                            playing: paragraph.segments.contains { $0.id == playing } ? playing : nil,
                            query: model.query, nameOf: item.meeting.names.label, guess: isSame ? nil : guesses[paragraph.id], actions: actions
                        )
                    }
                }
                .padding(.top, Space.s).padding(.bottom, Space.l)
            }
            .onChange(of: target) { scroll(proxy, to: target?.segments.first, paragraphs) }
            .onAppear { if !model.query.isEmpty { scroll(proxy, to: item.transcript.first { $0.text.localizedStandardContains(model.query) }?.id, paragraphs) } }
        }
        .overlay { if item.transcript.isEmpty, item.meeting.status == .ready { ContentUnavailableView("받아쓴 글이 없습니다", systemImage: "text.page") } }
        .background { PlaybackFollower(item: item, playing: $playing) }
        .background(.background.secondary)
        .safeAreaInset(edge: .bottom, spacing: 0) { PlayerBar(item: item) }
    }

    private var actions: ParagraphRow.Actions {
        .init(
            play: { segment in Task { await model.player.play(item, from: segment.start) } },
            edit: !item.canEdit ? nil : .init(
                rename: { model.renameSpeaker($0, in: item.id, to: $1) },
                choices: choices,
                setSpeaker: { model.setSpeaker($1, of: $0.map(\.id), in: item.id) },
                setText: { model.setText($1, of: $0.id, in: item.id) },
                names: item.meeting.freeNames,
                dismissGuess: { model.dismiss($0, in: item.id) }
            )
        )
    }

    /// 화자마다 이름이 보이는 첫 문단에 추측을 붙인다. 정리하는 동안에는 곧 새 추측이 나오므로 묻지 않는다.
    private func guesses(_ paragraphs: [Paragraph]) -> [Paragraph.ID: (guess: NameGuess, source: Segment?)] {
        guard item.meeting.status == .ready else { return [:] }
        return item.meeting.openGuesses.reduce(into: [:]) { result, guess in
            guard let first = paragraphs.first(where: { $0.speaker == guess.speaker }) else { return }
            result[first.id] = (guess, item.transcript.first { guess.sources.contains($0.id) })
        }
    }

    private func choices(for speaker: Speaker) -> [(speaker: Speaker, name: String)] {
        TranscriptEditor.speakers(in: item.transcript).map { ($0, item.meeting.names.label($0) ?? "처음 사람") }
            + [(TranscriptEditor.newPerson(in: item.transcript, isRemote: speaker.isRemote), "새로운 사람")]
    }

    private func scroll(_ proxy: ScrollViewProxy, to id: Int?, _ paragraphs: [Paragraph]) {
        guard let id, let paragraph = paragraphs.first(where: { ($0.segments + $0.asides).contains { $0.id == id } }) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(paragraph.id, anchor: .center) }
    }
}
