import SwiftUI

/// 회의방에 올리는 것과 혼자 보는 것
enum ReceiptKind: String, CaseIterable {
    case room = "회의방용", own = "본인 보관용"
}

/// 뽑기 전에 숫자를 확인하고, 뽑고, 뜯는다.
struct ReceiptSheet: View {
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    let read: () async -> ReceiptFacts
    @State private var facts: ReceiptFacts?
    @State private var kind = ReceiptKind.room
    @State private var paper: ReceiptPaper?
    @State private var lines: [ReceiptLine] = []

    var body: some View {
        NavigationStack {
            Group {
                if let paper {
                    ReceiptPrinter(paper: paper, lines: lines, kind: kind, other: facts?.mine == nil ? nil : { print(kind == .room ? .own : .room) }, edit: { self.paper = nil })
                        // 다른 판을 뽑으면 처음부터 다시 인쇄한다
                        .id(kind)
                } else if facts != nil {
                    form
                } else {
                    ProgressView("녹음을 살펴보는 중").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("회의영수증")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 440, height: 640)
        #endif
        .task {
            guard facts == nil else { return }
            let found = await read()
            // 도중에 그만둔 것은 소리를 모르는 값이라 쓰지 않는다
            if !Task.isCancelled { facts = found }
        }
    }

    @ViewBuilder private var form: some View {
        if let values = Binding($facts) {
            Form {
                if values.wrappedValue.mine != nil {
                    Section {
                        Picker("종류", selection: $kind) { ForEach(ReceiptKind.allCases, id: \.self) { Text($0.rawValue) } }.modifier(KindStyle())
                    } footer: {
                        Text(kind == .room ? "이름과 회의 제목, 나온 말은 찍지 않습니다." : "내가 한 말만 셉니다. 혼자 보세요.")
                    }
                }
                Section {
                    Stepper(value: values.people, in: 1...99) { LabeledContent("인원", value: "\(values.wrappedValue.people)명") }
                    if kind == .room {
                        CountStepper(title: "결론", count: values.decisions)
                        CountStepper(title: "할 일", count: values.actions)
                    }
                } header: {
                    Text("뽑기 전에 확인하세요")
                } footer: {
                    Text(note(values.wrappedValue))
                }
            }
            .formStyle(.grouped)
            .safeAreaInset(edge: .bottom) {
                Button { print(kind) } label: { Text("영수증 뽑기").frame(maxWidth: .infinity) }
                    .modifier(FilledButton()).controlSize(.large).keyboardShortcut(.defaultAction)
                    .padding(16)
            }
        }
    }

    private func note(_ facts: ReceiptFacts) -> String {
        var notes = ["고친 숫자는 영수증에만 찍히고 회의록은 그대로입니다."]
        if facts.isNoisy { notes.append("주변 소리가 커서 침묵과 말버릇은 찍지 않습니다.") }
        else if kind == .room, facts.people < ReceiptFacts.crowd { notes.append("세 명 이하면 누구 말인지 알 수 있어 말버릇은 찍지 않습니다.") }
        return notes.joined(separator: " ")
    }

    private func print(_ kind: ReceiptKind) {
        guard let facts, let lines = kind == .room ? facts.room() : facts.own() else { return }
        self.kind = kind
        self.lines = lines
        paper = ReceiptPaper(lines, seed: UInt64(id.uuid.0) * 7919 + (kind == .room ? 13 : 29))
    }
}

/// 흰 글씨를 얹는 단추. 어두운 모드의 강조색은 밝아 흰 글씨가 잘 안 보이므로 아이폰 앱의 `brandFill`과 같은 색을 쓴다
struct FilledButton: ViewModifier {
    func body(content: Content) -> some View {
        content.buttonStyle(.borderedProminent).tint(Color(red: 0.71, green: 0.29, blue: 0.145)).buttonBorderShape(.roundedRectangle(radius: 14))
    }
}

/// 나란한 단추는 큰 글씨에서 잘리므로 그때는 메뉴로 고른다
private struct KindStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View {
        if size.isAccessibilitySize { content.pickerStyle(.menu) } else { content.pickerStyle(.segmented).labelsHidden() }
    }
}

/// 0 아래로 내리면 그 줄을 찍지 않는다. 정리하지 않은 회의는 거기서 시작한다.
private struct CountStepper: View {
    let title: String
    @Binding var count: Int?
    private var text: String { count.map { "\($0)건" } ?? "찍지 않음" }

    var body: some View {
        Stepper(value: Binding { count ?? -1 } set: { count = $0 < 0 ? nil : $0 }, in: -1...99) {
            LabeledContent(title, value: text)
        }
        .accessibilityValue(text)
    }
}
