import NotetakerKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    /// 새 버전 확인. 확인할 주소가 없는 빌드에서는 nil
    private(set) lazy var updates = Updates(model: model)
    private var hotKey: HotKey?
    private var mini: MiniRecorder?
    #if DEBUG
    private var wantedItem = ""
    private var openedMenu: NSMenu?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 시험 앱이 단축키를 잡으면 진짜 회의가 시험 폴더에 녹음된다
        if Setting.testHome == nil { hotKey = HotKey { [model] in model.toggleRecording() } }
        mini = MiniRecorder(model: model)
        model.phoneMail.start()
        MenuClick.watch()
        #if DEBUG
        // 시험용: 켜자마자 가짜 소리로 녹음하거나, 창에 파일을 놓은 것처럼 가져온다
        let environment = ProcessInfo.processInfo.environment
        if environment["NOTETAKER_FAKE_AUDIO"] != nil { model.startRecording() }
        if let path = environment["NOTETAKER_FAKE_STRAY"] {
            Task { try? await FileAudioSource(track: .mic, url: URL(filePath: path)).start { _ in } }
        }
        if let paths = environment["NOTETAKER_IMPORT"] { model.importFiles(paths.split(separator: ":").map { URL(filePath: String($0)) }) }
        // 오른쪽 클릭으로 메뉴를 열어 항목을 적고 하나를 고른다: "x,y,항목 이름"
        if let pick = environment["NOTETAKER_MENU"]?.split(separator: ",").map(String.init), pick.count == 3, let x = Double(pick[0]), let y = Double(pick[1]) {
            Task {
                try? await Task.sleep(for: .seconds(3))
                pickFromMenu(x, y, pick[2])
            }
        }
        // 창 왼쪽 위에서 잰 자리를 누른다: "x,y x,y". 뒤에 있는 창에는 밖에서 마우스를 보낼 수 없다
        if let move = environment["NOTETAKER_DRAG"] {
            Task {
                try? await Task.sleep(for: .seconds(2))
                await Self.drag(move.split(separator: ",").compactMap { Double($0) })
            }
        }
        if let taps = environment["NOTETAKER_TAP"] {
            Task {
                try? await Task.sleep(for: .seconds(3))
                for tap in taps.split(separator: " ") { await Self.click(tap.split(separator: ",").compactMap { Double($0) }) }
            }
        }
        #endif
    }

    #if DEBUG
    /// 작은 창을 잡아 옮긴다: "dx,dy"
    private static func drag(_ move: [Double]) async {
        guard move.count == 2, let panel = NSApp.windows.first(where: { $0 is MiniRecorder.Panel }) else { return }
        let grab = NSPoint(x: 60, y: 24)
        for (type, step) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, 0.5), (.leftMouseDragged, 1), (.leftMouseUp, 1)] {
            // 창이 따라 움직이므로 화면 좌표를 그때의 창 좌표로 바꾼다
            let start = dragStart ?? panel.convertPoint(toScreen: grab)
            dragStart = start
            let point = panel.convertPoint(fromScreen: NSPoint(x: start.x + move[0] * step, y: start.y + move[1] * step))
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(event, atStart: false) }
            try? await Task.sleep(for: .milliseconds(120))
        }
    }
    private static var dragStart: NSPoint?

    private func pickFromMenu(_ x: Double, _ y: Double, _ name: String) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.level == .normal }) else { return }
        wantedItem = name
        NotificationCenter.default.addObserver(self, selector: #selector(menuOpened), name: NSMenu.didBeginTrackingNotification, object: nil)
        let point = NSPoint(x: x, y: window.frame.height - y)
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(event, atStart: false) }
        }
    }

    @objc private func menuOpened(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu, menu.supermenu == nil else { return }
        openedMenu = menu
        perform(#selector(pickItem), with: nil, afterDelay: 0.3, inModes: [.eventTracking, .default])
    }

    @objc private func pickItem() {
        guard let menu = openedMenu else { return }
        openedMenu = nil
        _ = pick(in: menu, depth: 0)
        menu.cancelTracking()
    }

    private func pick(in menu: NSMenu, depth: Int) -> Bool {
        menu.delegate?.menuNeedsUpdate?(menu)
        for (index, item) in menu.items.enumerated() where !item.isSeparatorItem {
            NSLog("MENU %@%@%@", String(repeating: "  ", count: depth), item.title, item.isEnabled ? "" : " (꺼짐)")
            if item.title.contains(wantedItem), item.isEnabled, item.submenu == nil {
                menu.performActionForItem(at: index)
                return true
            }
            if let submenu = item.submenu, pick(in: submenu, depth: depth + 1) { return true }
        }
        return false
    }

    private static func click(_ place: [Double]) async {
        guard place.count == 2, let window = NSApp.windows.first(where: { $0.isVisible && $0.level == .normal }) else { return }
        let point = NSPoint(x: place[0], y: window.frame.height - place[1])
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                NSApp.postEvent(event, atStart: false)
            }
            try? await Task.sleep(for: .milliseconds(80))
        }
        try? await Task.sleep(for: .seconds(1))
    }
    #endif

    /// 터미널에서 Claude Code에 로그인하거나 로그아웃하고 돌아왔을 수 있다
    func applicationDidBecomeActive(_ notification: Notification) {
        Task {
            await model.checkClaude()
            model.phoneMail.soon()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// 녹음 중에 앱을 끄면 남은 소리까지 저장하고 끈다. 받아쓰기는 다음에 켤 때 이어서 한다.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.saveTyped()
        guard let recorder = model.recorder else { return .terminateNow }
        Task {
            _ = await recorder.stop()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
