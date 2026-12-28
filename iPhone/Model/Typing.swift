import Foundation

enum Typing {
    /// 치는 동안에는 저장하지 않고, 이만큼 멈추면 저장한다. 화면을 떠나거나 앱을 내리거나 삭제할 때는 기다리지 않고 저장한다.
    static let pause: Duration = {
        #if DEBUG
        // 기다리다가 저장된 것인지 바로 저장된 것인지 시험이 가를 수 있게 늘린다
        if let seconds = ProcessInfo.processInfo.environment["NOTETAKER_TYPING_PAUSE"].flatMap(Int.init) { return .seconds(seconds) }
        #endif
        return .seconds(1)
    }()
}
