import NotetakerKit
import SwiftUI

/// 사람 수 하나. 정해 두면 끝난 뒤 그 수에 맞춰 나눈다.
struct PeoplePicker: View {
    let title: String
    @Binding var people: Int?
    /// 고르지 않았을 때 보이는 말
    var automatic = "자동"
    static let choices = 1...10

    var body: some View {
        Picker(title, selection: $people) {
            Text(automatic).tag(Int?.none)
            Divider()
            ForEach(Self.choices, id: \.self) { Text("\($0)명").tag(Int?.some($0)) }
        }
    }
}

enum PeopleText {
    /// "참석자", "내 쪽 3명, 상대 1명". 직접 고른 수가 없으면 적은 이름의 수를 보인다
    static func label(_ attendees: Attendees, mine: Int?, remote: Int?) -> String {
        let counts = [("내 쪽", mine ?? attendees.people(isRemote: false)), ("상대", remote ?? attendees.people(isRemote: true))]
        let parts = counts.compactMap { side, count in count.map { "\(side) \($0)명" } }
        return parts.isEmpty ? "참석자" : parts.joined(separator: ", ")
    }
}
