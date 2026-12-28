import NotetakerKit
import SwiftUI

struct SpeakerPicker: View {
    struct Choice: Identifiable {
        let speaker: Speaker
        let name: String
        var id: String { speaker.rawValue }
    }

    let title: String
    let choices: [Choice]
    @Binding var speaker: Speaker?

    var body: some View {
        Picker(title, selection: $speaker) {
            if speaker == nil { Text("여러 사람").tag(Speaker?.none) }
            ForEach(choices) { Text($0.name).tag(Speaker?.some($0.speaker)) }
        }
    }
}
