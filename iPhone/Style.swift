import SwiftUI

// 색과 글꼴은 이 파일과 Assets의 AccentColor에서만 정한다.

enum Space {
    static let xs = 4.0, s = 8.0, m = 16.0, l = 24.0, xl = 32.0
}

/// 글의 쓰임마다 정해 둔 글꼴. 모두 iOS의 글자 크기 설정을 따른다.
enum Typo {
    static let title = Font.title2.bold()
    static let section = Font.headline
    static let body = Font.body
    static let speaker = Font.subheadline.weight(.semibold)
    static let meta = Font.subheadline
    static let time = Font.subheadline.monospacedDigit()
    static let clock = Font.largeTitle.bold().monospacedDigit()
}

extension Color {
    /// 앱 강조색. "나", 녹음, 끝낸 일에만 쓴다.
    static let brand = Color(.accent)
    /// 강조색을 옅게 깐 단추의 글씨. 강조색 그대로는 대비가 4.5에 못 미친다(밝은 모드 4.1, 어두운 모드 4.3). 이 색은 두 모드 모두 5를 넘는다
    static let brandOnTint = Color(light: 0xA03F1E, dark: 0xF2A184)

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
        })
    }
}

extension Date {
    var dayText: String { formatted(.dateTime.month().day().weekday()) }
    var timeText: String { formatted(.dateTime.hour().minute()) }
}
