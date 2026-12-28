import SwiftUI

/// 받아쓴 글, 정리, 메모의 글씨 크기. 보기 메뉴와 설정에서 함께 바꾼다.
enum TextScale {
    static let steps = [0.8, 0.9, 1.0, 1.15, 1.3, 1.5, 1.75]

    static func larger(than scale: Double) -> Double { steps.first { $0 > scale + 0.01 } ?? steps[steps.count - 1] }
    static func smaller(than scale: Double) -> Double { steps.last { $0 < scale - 0.01 } ?? steps[0] }
    static func name(_ scale: Double) -> String { scale.formatted(.percent.precision(.fractionLength(0))) }
}

extension EnvironmentValues {
    @Entry var textScale = 1.0
}

extension View {
    /// 글씨 크기 설정을 따르는 글. 줄 간격도 같은 비율로 바뀐다.
    func scaledText(_ size: Double, weight: Font.Weight = .regular, spacing: Double = 0) -> some View {
        modifier(ScaledText(size: size, weight: weight, spacing: spacing))
    }

    /// 점이나 왼쪽 칸처럼 글씨와 함께 커져야 하는 것
    func scaledFrame(width: Double, height: Double? = nil, alignment: Alignment = .center) -> some View {
        modifier(ScaledFrame(width: width, height: height, alignment: alignment))
    }
}

private struct ScaledText: ViewModifier {
    @Environment(\.textScale) private var scale
    let size: Double
    let weight: Font.Weight
    let spacing: Double

    func body(content: Content) -> some View {
        content.font(.system(size: (size * scale).rounded(), weight: weight)).lineSpacing(spacing * scale)
    }
}

private struct ScaledFrame: ViewModifier {
    @Environment(\.textScale) private var scale
    let width: Double
    let height: Double?
    let alignment: Alignment

    func body(content: Content) -> some View {
        content.frame(width: width * scale, height: height.map { $0 * scale }, alignment: alignment)
    }
}

/// 보기 메뉴의 글씨 크기
struct TextScaleCommands: Commands {
    @AppStorage(Setting.textScale, store: Setting.store) private var scale = 1.0

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button("글씨 크게") { scale = TextScale.larger(than: scale) }.keyboardShortcut("+").disabled(scale >= TextScale.steps[TextScale.steps.count - 1])
            Button("글씨 작게") { scale = TextScale.smaller(than: scale) }.keyboardShortcut("-").disabled(scale <= TextScale.steps[0])
            Button("원래 글씨 크기") { scale = 1 }.keyboardShortcut("0").disabled(scale == 1)
            Divider()
        }
    }
}

/// 설정의 글씨 크기. 고른 크기를 바로 보여 준다.
struct TextScalePicker: View {
    @AppStorage(Setting.textScale, store: Setting.store) private var scale = 1.0

    var body: some View {
        LabeledContent("글씨 크기") {
            HStack(spacing: Space.s) {
                Button("작게") { scale = TextScale.smaller(than: scale) }.disabled(scale <= TextScale.steps[0])
                Text(TextScale.name(scale)).monospacedDigit().frame(width: 44)
                Button("크게") { scale = TextScale.larger(than: scale) }.disabled(scale >= TextScale.steps[TextScale.steps.count - 1])
                Button("원래대로") { scale = 1 }.disabled(scale == 1)
            }
        }
        Text("받아쓴 글과 정리가 이 크기로 보입니다.").scaledText(15).environment(\.textScale, scale)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
    }
}
