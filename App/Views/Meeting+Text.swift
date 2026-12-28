import NotetakerKit
import SwiftUI

extension Meeting {
    /// "오전 10:00, 5분". 길이를 모르면 시각만
    var timeAndLength: String {
        guard duration >= 1 else { return startedAt.timeText }
        let length = Duration.seconds(duration).formatted(
            duration < 60 ? .units(allowed: [.seconds], width: .wide, fractionalPart: .hide(rounded: .down))
                : .units(allowed: [.hours, .minutes], width: .wide, fractionalPart: .hide(rounded: .down))
        )
        return "\(startedAt.timeText), \(length)"
    }
}
