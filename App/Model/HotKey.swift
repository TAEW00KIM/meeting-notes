import Carbon.HIToolbox

/// 어느 앱을 쓰고 있든 듣는 단축키. RegisterEventHotKey는 손쉬운 사용 권한이 필요 없다.
@MainActor
final class HotKey {
    static let name = "⌃⌥R"
    private static var action: (() -> Void)?
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// - Returns: 다른 앱이 이미 쓰고 있으면 nil
    init?(_ action: @escaping () -> Void) {
        Self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.action?() }
            return noErr
        }, 1, &event, nil, &handler)
        let registered = RegisterEventHotKey(
            UInt32(kVK_ANSI_R), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4E4F_5445, id: 1), GetApplicationEventTarget(), 0, &key
        )
        guard installed == noErr, registered == noErr else { return nil }
    }
}
