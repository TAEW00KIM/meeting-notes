import SwiftUI

/// 방금 들어온 소리의 크기를 오른쪽 끝부터 흘려 보인다. 들어오고 있는지, 언제 끊겼는지가 함께 보인다.
struct LiveWave: View {
    let name: String
    let color: Color
    let level: Double
    let isOff: Bool
    @State private var history: [Double] = []

    var body: some View {
        HStack(spacing: Space.s) {
            Text(name).font(.system(size: 13)).foregroundStyle(isOff ? .tertiary : .secondary)
            Canvas { context, size in
                let step = 5.0
                let count = Int(size.width / step)
                for index in 0..<count {
                    let position = history.count - 1 - index
                    let value = history.indices.contains(position) ? history[position] : 0
                    // 크기 값은 말하는 동안 위쪽에 몰려 있어, 말의 오르내림이 보이게 편다
                    let height = max(3, size.height * pow(value, 3))
                    let bar = CGRect(x: size.width - Double(index + 1) * step, y: (size.height - height) / 2, width: 3, height: height)
                    context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: value > 0.05 ? .color(color) : .style(.quaternary))
                }
            }
            .frame(minWidth: 60, maxWidth: .infinity)
            .frame(height: 30)
        }
        .task {
            while !Task.isCancelled {
                history.append(isOff ? 0 : latest.value)
                if history.count > 400 { history.removeFirst(100) }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        .onChange(of: level, initial: true) { latest.value = level }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) 크기")
        .accessibilityValue(isOff ? "꺼짐" : level > 0.05 ? "들어옴" : "조용함")
    }

    /// .task가 처음 값만 잡지 않도록 최신 크기를 참조로 넘긴다.
    @State private var latest = Latest()
    private final class Latest { var value = 0.0 }
}
