import AppKit
import SwiftUI

enum Space {
    static let xs = 4.0, s = 8.0, m = 16.0, l = 24.0, xl = 32.0
}

extension Color {
    /// 앱 강조색. 시스템 강조색 설정이나 창이 뒤에 있는지에 따라 바뀌지 않는다. "나", 녹음, 끝낸 일에만 쓴다.
    static let brand = Color(.accent)

    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
        })
    }
}

extension Date {
    var dayText: String { formatted(.dateTime.month().day().weekday()) }
    var timeText: String { formatted(.dateTime.hour().minute()) }
}

/// "요약", "결정한 것" 같은 구역 제목
struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text).scaledText(17, weight: .semibold).accessibilityAddTraits(.isHeader)
    }
}
