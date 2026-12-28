import NotetakerKit
import SwiftUI

/// 한 사람이 이어 말한 문단. 글은 붙여 보이고, 듣기와 고치기는 문장마다 한다.
struct ParagraphRow: View {
    /// 녹음한 뒤에만 할 수 있는 일
    struct Actions {
        var play: (Segment) -> Void
        /// 처리하는 중이면 nil
        var edit: Edit?
    }

    struct Edit {
        var rename: (Speaker, String) -> Void
        var choices: (Speaker) -> [(speaker: Speaker, name: String)]
        var setSpeaker: ([Segment], Speaker) -> Void
        var setText: (Segment, String) -> Void
        /// 이 화자에게 바로 붙일 수 있는 참석자 이름
        var names: (Speaker) -> [String]
        var dismissGuess: (NameGuess) -> Void
    }

    let paragraph: Paragraph
    /// 말한 쪽. 앞 문단과 같은 사람이면 nil
    let name: String?
    var color = Color.secondary
    var marked: Set<Int> = []
    var playing: Int?
    var query = ""
    var nameOf: (Speaker) -> String? = { _ in nil }
    /// 이 화자가 누구인 것 같은지와 그 근거. 화자의 첫 문단에만 준다
    var guess: (guess: NameGuess, source: Segment?)?
    var actions: Actions?
    @Environment(\.textScale) private var scale
    @State private var hovered: Int?
    @State private var editing: Segment?
    @State private var isInside = false
    @State private var isNaming = false
    @State private var places = SentencePlaces()

    var body: some View {
        VStack(alignment: .leading, spacing: 6 * scale) {
            if let name {
                HStack(alignment: .firstTextBaseline) {
                    SpeakerLabel(name: name, color: color, names: actions?.edit?.names(paragraph.speaker) ?? [], rename: rename)
                    Spacer()
                    time
                }
                .padding(.top, Space.m * scale)
                if let guess, let actions, let edit = actions.edit {
                    GuessRow(guess: guess.guess, source: guess.source, isBelow: guess.source.map(paragraph.segments.contains) ?? false, accept: { edit.rename(paragraph.speaker, guess.guess.name) }, edit: { isNaming = true }, dismiss: { edit.dismissGuess(guess.guess) }, play: actions.play)
                        .padding(.leading, 14 * scale)
                        .popover(isPresented: $isNaming, arrowEdge: .leading) { SpeakerNameEditor(name: name, names: edit.names(paragraph.speaker).filter { $0 != guess.guess.name }) { edit.rename(paragraph.speaker, $0) } }
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                VStack(alignment: .leading, spacing: 6 * scale) {
                    sentences
                    if !paragraph.asides.isEmpty { asides }
                }
                if name == nil { time.opacity(isInside ? 1 : 0) }
            }
            .padding(.leading, 14 * scale)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, 6 * scale)
        .contentShape(.rect)
        .onHover { isInside = $0 }
    }

    private var sentences: some View {
        SentenceText(segments: paragraph.segments, hovered: actions == nil ? nil : hovered, marked: marked, playing: playing, query: query, hover: { hovered = $0 }, tap: play, places: places)
            .contextMenu { menu(target ?? paragraph.segments[0]) { clicked } }
            .popover(item: $editing, arrowEdge: .leading) { segment in SegmentTextEditor(text: segment.text) { actions?.edit?.setText(segment, $0) } }
            .help(target?.raw.map { "처음 받아쓴 글: \($0)" } ?? "")
            .accessibilityElement()
            .accessibilityLabel(paragraph.text)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityActions { if let actions { Button("여기부터 듣기") { actions.play(paragraph.segments[0]) } } }
    }

    private func play(_ id: Int) { if let segment = paragraph.segments.first(where: { $0.id == id }) { actions?.play(segment) } }

    private var target: Segment? { paragraph.segments.first { $0.id == hovered } }

    private var asides: some View {
        HStack(spacing: Space.m) {
            ForEach(paragraph.asides) { aside in
                Text("\(nameOf(aside.speaker) ?? ""): \(aside.text)").contextMenu { menu(aside) { aside } }
            }
        }
        .scaledText(12)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var clicked: Segment { paragraph.segments.first { $0.id == places.clicked } ?? target ?? paragraph.segments[0] }

    /// - Parameters:
    ///   - shown: 메뉴의 모양을 정하는 문장
    ///   - chosen: 항목을 골랐을 때 바꿀 문장. 메뉴를 연 자리에 있던 것
    @ViewBuilder private func menu(_ shown: Segment, _ chosen: @escaping () -> Segment) -> some View {
        if let actions {
            Button("여기부터 듣기") { actions.play(chosen()) }
            if let edit = actions.edit {
                Menu("이 문장만 다른 사람으로") { people(edit, shown) { [chosen()] } }
                if paragraph.segments.count > 1, paragraph.segments.contains(shown) { Menu("이 문단을 다른 사람으로") { people(edit, shown) { paragraph.segments } } }
                Button("문장 고치기…") { editing = chosen() }
                if paragraph.segments.contains(where: { $0.raw != nil && $0.raw != $0.text }) || shown.raw != nil {
                    Button("처음 받아쓴 글로 되돌리기") {
                        let segment = chosen()
                        if let raw = segment.raw { edit.setText(segment, raw) }
                    }
                }
            }
            Divider()
            Button("문장 복사") { copy(chosen().text) }
            Button("문단 복사") { copy(paragraph.text) }
        }
    }

    private func people(_ edit: Edit, _ shown: Segment, _ chosen: @escaping () -> [Segment]) -> some View {
        ForEach(edit.choices(shown.speaker), id: \.speaker) { choice in
            Button(choice.name) { edit.setSpeaker(chosen(), choice.speaker) }.disabled(choice.speaker == shown.speaker)
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private var rename: ((String) -> Void)? {
        guard let edit = actions?.edit else { return nil }
        return { edit.rename(paragraph.speaker, $0) }
    }

    @ViewBuilder private var time: some View {
        if let actions {
            Button(Timecode.string(paragraph.start)) { actions.play(paragraph.segments[0]) }
                .buttonStyle(.plain)
                .monospacedDigit().scaledText(12).foregroundStyle(isInside ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .help("여기부터 듣기")
                .accessibilityLabel("\(Timecode.string(paragraph.start))부터 듣기")
        }
    }
}
