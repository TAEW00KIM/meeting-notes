import AppIntents

/// 잠금 화면 단추가 앱에 시키는 일. 단추는 위젯에서 그리지만 일은 앱 프로세스에서 돌아서, 앱이 켜질 때 채워 둔다.
@MainActor
enum RecordingControls {
    static var togglePause: @MainActor @Sendable () async -> Void = {}
    static var finish: @MainActor @Sendable () async -> Void = {}
}

/// 앱이 뒤에 있을 때 마이크를 다시 켜려면 AudioRecordingIntent여야 한다.
struct TogglePauseIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "녹음 멈춤과 이어서 녹음"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        await RecordingControls.togglePause()
        return .result()
    }
}

struct FinishRecordingIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "녹음 마치기"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        await RecordingControls.finish()
        return .result()
    }
}
