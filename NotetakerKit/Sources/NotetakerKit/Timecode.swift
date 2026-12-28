import Foundation

public enum Timecode {
    /// 75초 -> "1:15", 3675초 -> "1:01:15"
    public static func string(_ seconds: Double) -> String {
        let duration = Duration.seconds(max(0, seconds.rounded(.down)))
        return seconds >= 3600
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond))
    }
}
