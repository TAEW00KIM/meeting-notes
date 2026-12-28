import SwiftUI

/// 사람 이름과 그 사람의 색 점
struct SpeakerName: View {
    let name: String
    let color: Color?
    @ScaledMetric(relativeTo: .subheadline) private var dot = 8.0

    var body: some View {
        HStack(spacing: 6) {
            if let color { Circle().fill(color).frame(width: dot, height: dot).accessibilityHidden(true) }
            Text(name)
        }
    }
}
