import NotetakerKit
import SwiftUI

/// 방금 들어온 소리의 크기를 오른쪽 끝부터 흘려 보인다. 들어오고 있는지, 언제 끊겼는지가 함께 보인다.
/// 창이 가려진 동안에는 크기만 모으고 그리지 않는다.
struct LiveWave: View {
    let recorder: Recorder
    let track: Track
    let name: String
    let color: Color
    @State private var history = History()
    /// 새로 그릴 때마다 하나씩 는다
    @State private var frame = 0

    var body: some View {
        let isOff = recorder.problems[track] != nil
        HStack(spacing: Space.s) {
            Text(name).font(.system(size: 13)).foregroundStyle(isOff ? .tertiary : .secondary)
            Wave(history: history, frame: frame, color: color)
                .frame(minWidth: 60, maxWidth: .infinity)
                .frame(height: 30)
        }
        .task {
            while !Task.isCancelled {
                history.add(recorder.problems[track] == nil ? recorder.levels[track] ?? 0 : 0)
                if recorder.isWindowVisible { frame += 1 }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) 크기")
        .accessibilityValue(isOff ? "꺼짐" : (history.values.last ?? 0) > 0.05 ? "들어옴" : "조용함")
    }

    final class History {
        private(set) var values: [Double] = []
        func add(_ value: Double) {
            values.append(value)
            if values.count > 400 { values.removeFirst(100) }
        }
    }

    private struct Wave: View {
        let history: History
        let frame: Int
        let color: Color

        var body: some View {
            Canvas { [values = history.values] context, size in
                let step = 5.0
                let count = Int(size.width / step)
                for index in 0..<count {
                    let position = values.count - 1 - index
                    let value = values.indices.contains(position) ? values[position] : 0
                    // 크기 값은 말하는 동안 위쪽에 몰려 있어, 말의 오르내림이 보이게 편다
                    let height = max(3, size.height * pow(value, 3))
                    let bar = CGRect(x: size.width - Double(index + 1) * step, y: (size.height - height) / 2, width: 3, height: height)
                    context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: value > 0.05 ? .color(color) : .style(.quaternary))
                }
            }
        }
    }
}
