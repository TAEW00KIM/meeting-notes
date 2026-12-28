import SwiftUI

/// 사람 수 하나. 정해 두면 끝난 뒤 그 수에 맞춰 나눈다.
struct PeoplePicker: View {
    let title: String
    @Binding var people: Int?
    static let choices = 1...10

    var body: some View {
        Picker(title, selection: $people) {
            Text("자동").tag(Int?.none)
            Divider()
            ForEach(Self.choices, id: \.self) { Text("\($0)명").tag(Int?.some($0)) }
        }
    }
}

/// 내 쪽과 화상 상대 쪽을 따로 정한다. 녹음이 두 갈래라 한 수로 합치면 어느 쪽인지 알 수 없다.
struct SidePeoplePickers: View {
    @Binding var mine: Int?
    @Binding var remote: Int?

    var body: some View {
        PeoplePicker(title: "내 쪽", people: $mine).help("나를 넣어, 마이크로 함께 말하는 사람 수입니다")
        PeoplePicker(title: "화상 상대", people: $remote).help("화상회의 건너편에서 말하는 사람 수입니다")
    }
}

enum PeopleText {
    /// "인원 자동", "내 쪽 1명, 상대 3명"
    static func label(mine: Int?, remote: Int?) -> String {
        let parts = [mine.map { "내 쪽 \($0)명" }, remote.map { "상대 \($0)명" }].compactMap(\.self)
        return parts.isEmpty ? "인원 자동" : parts.joined(separator: ", ")
    }
}
