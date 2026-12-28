import SwiftUI

struct SummarySection<Accessory: View, Content: View>: View {
    let title: String
    /// 제목 옆의 단추
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(Typo.section).accessibilityAddTraits(.isHeader)
                Spacer()
                accessory
            }
            content
        }
    }
}

extension SummarySection where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) { self.init(title: title, accessory: { EmptyView() }, content: content) }
}
