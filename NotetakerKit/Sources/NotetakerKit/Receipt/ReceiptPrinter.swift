import SwiftUI

/// 종이가 줄마다 밀려 나오고, 다 나오면 옆으로 밀어 뜯는다. 소리는 내지 않는다.
struct ReceiptPrinter: View {
    private enum Phase { case printing, hanging, torn }

    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.dynamicTypeSize) private var typeSize
    let paper: ReceiptPaper
    let lines: [ReceiptLine]
    let kind: ReceiptKind
    /// 다른 판 뽑기. 뽑을 수 없으면 nil
    let other: (() -> Void)?
    let edit: () -> Void
    @State private var phase = Phase.printing
    @State private var printed = 0.0
    @State private var pull = 0.0
    @State private var direction = 1.0
    @State private var isLifted = false
    @State private var position = ScrollPosition(edge: .bottom)

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { area in
                let zoom = zoom(in: area.size.width)
                if phase == .torn { free(zoom) } else { feed(zoom, area.size) }
            }
            .background(.background.secondary)
            if phase != .torn { Rectangle().fill(.black).frame(height: 7).accessibilityHidden(true) }
            if !scrollsControls { controls }
        }
        .task { await print() }
        .interactiveDismissDisabled(phase != .torn)
        .sensoryFeedback(.impact(weight: .light), trigger: Int(pull * 20)) { $1 > $0 }
        .sensoryFeedback(.impact(weight: .heavy), trigger: phase) { $1 == .torn }
    }

    /// 큰 글씨에서는 단추가 종이를 가리지 않게, 뜯은 뒤에는 종이 아래에 둔다
    private var scrollsControls: Bool { phase == .torn && typeSize.isAccessibilitySize }

    /// 종이 폭. 큰 글씨를 쓰면 화면이 허락하는 만큼 키운다.
    private func zoom(in width: Double) -> Double {
        let wanted = typeSize.isAccessibilitySize ? 1.6 : typeSize > .large ? 1.2 : 1
        return max(0.5, min(wanted, (width - 24) / ReceiptPaper.width))
    }

    // MARK: 나오는 종이

    private func feed(_ zoom: Double, _ area: CGSize) -> some View {
        paper.view.resizable()
            .frame(width: ReceiptPaper.width * zoom, height: paper.height * zoom)
            .frame(height: printed * zoom, alignment: .top)
            .clipped()
            .rotationEffect(.degrees(isStill ? 0 : direction * pull * 3.6), anchor: direction > 0 ? .bottomTrailing : .bottomLeading)
            .offset(y: isStill ? 0 : isLifted ? -46 : -pull * 9)
            .frame(width: area.width, height: area.height, alignment: .bottom)
            .clipped()
            .contentShape(.rect)
            .gesture(drag)
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(phase == .printing ? "인쇄 중" : words)
            .accessibilityActions { if phase == .hanging { Button("뜯기") { Task { await tear() } } } }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard phase == .hanging, !isLifted else { return }
                // 한 번 벌어진 자리는 도로 붙지 않는다
                if pull == 0 { direction = value.translation.width < 0 ? -1 : 1 }
                pull = max(pull, min(1, abs(value.translation.width) / 190))
                if pull >= 1 { Task { await tear() } }
            }
            .onEnded { _ in if pull > 0.6 { Task { await tear() } } }
    }

    private func print() async {
        guard phase == .printing, printed == 0 else { return }
        if isStill { printed = paper.height } else {
            try? await Task.sleep(for: .milliseconds(260))
            for (line, stop) in zip(lines, paper.stops) {
                if line.wait > 0 { try? await Task.sleep(for: .seconds(line.wait)) }
                let time = max(0.034, line.height * 0.0031)
                withAnimation(.linear(duration: time)) { printed = stop }
                try? await Task.sleep(for: .seconds(time + 0.026))
                if Task.isCancelled { return }
            }
        }
        phase = .hanging
        AccessibilityNotification.Announcement("다 나왔습니다. 뜯기를 누르세요.").post()
    }

    private func tear() async {
        guard phase == .hanging, !isLifted else { return }
        isLifted = true
        if !isStill {
            withAnimation(.easeIn(duration: 0.22)) { pull = 1 }
            try? await Task.sleep(for: .milliseconds(220))
        }
        phase = .torn
        guard !isStill else { position.scrollTo(edge: .top); return }
        try? await Task.sleep(for: .milliseconds(60))
        withAnimation(.easeOut(duration: 0.9)) { position.scrollTo(edge: .top) }
    }

    // MARK: 뜯은 종이

    private func free(_ zoom: Double) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                paper.view.resizable()
                    .frame(width: ReceiptPaper.width * zoom, height: paper.height * zoom)
                    .shadow(color: .black.opacity(0.28), radius: 9, y: 6)
                    .rotationEffect(.degrees(isStill ? 0 : -0.7))
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel(words)
                // 종이의 글씨는 설정만큼 커지지 않아, 큰 글씨를 쓰는 사람에게는 글로도 보인다
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) { ForEach(lines.map(\.text).filter { !$0.isEmpty }.enumerated(), id: \.offset) { Text($1) } }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                }
                if scrollsControls { controls }
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(isStill ? .top : .bottom, for: .initialOffset)
    }

    private var words: String { lines.map(\.text).filter { !$0.isEmpty }.joined(separator: ", ") }

    // MARK: 단추

    private var controls: some View {
        VStack(spacing: 12) {
            switch phase {
            case .printing, .hanging:
                // 글이 나타날 때 종이가 밀려 올라가지 않게 자리를 미리 비워 둔다
                Text("종이를 옆으로 밀어 뜯으세요").font(.subheadline).foregroundStyle(.secondary)
                    .opacity(phase == .hanging ? 1 : 0).accessibilityHidden(phase == .printing)
                tearButton(phase == .printing ? "인쇄 중" : "뜯기").disabled(phase == .printing).keyboardShortcut(.defaultAction)
            case .torn:
                ReceiptExport(paper: paper, kind: kind)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) { again }
                    VStack(spacing: 12) { again }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func tearButton(_ title: String) -> some View {
        Button { Task { await tear() } } label: { Text(title).frame(maxWidth: .infinity) }.modifier(FilledButton()).controlSize(.large)
    }

    @ViewBuilder private var again: some View {
        Group {
            if let other { Button(kind == .room ? "본인 보관용 뽑기" : "회의방용 뽑기", action: other) }
            Button("숫자 고치기", action: edit)
        }
        .foregroundStyle(.primary)
    }
}
