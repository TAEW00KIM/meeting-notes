import NotetakerKit
import SwiftUI

/// 녹음하는 동안 보이는 이름. 누가 말했는지는 끝난 뒤에 나누므로, 지금은 소리가 들어온 곳만 적는다.
enum TrackName {
    static let microphone = "마이크"
    static let mac = "맥에서 나는 소리"

    static func color(_ speaker: Speaker) -> Color { speaker == .other ? Color(light: 0x2F6DB5, dark: 0x76ACE8) : .brand }
    static func of(_ speaker: Speaker) -> String { speaker == .other ? mac : microphone }
}
