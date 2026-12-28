import NotetakerKit
import SwiftUI

/// 회의 하나에서 사람마다 정해 둔 색. 글에 나온 차례대로 주고, "나"는 늘 강조색이다. 이름이 항상 함께 보이므로 색만으로 구분하지 않는다.
struct SpeakerPalette {
    private static let colors = [
        Color(light: 0x2F6DB5, dark: 0x76ACE8), Color(light: 0x3C8052, dark: 0x7CC492), Color(light: 0xA97A12, dark: 0xDDB450),
        Color(light: 0x5B6B7A, dark: 0xA3B4C4), Color(light: 0x1F8288, dark: 0x67C1C6), Color(light: 0xB0487A, dark: 0xE58FB4),
    ]
    private var byName: [String: Color] = [SpeakerNames.me: .brand]

    init(_ item: MeetingItem) { self.init(names: item.transcript.compactMap { item.meeting.names.label($0.speaker) }) }

    init(names: [String]) {
        for name in names where byName[name] == nil { byName[name] = Self.colors[(byName.count - 1) % Self.colors.count] }
    }

    func color(_ name: String) -> Color? { byName[name] }
}
