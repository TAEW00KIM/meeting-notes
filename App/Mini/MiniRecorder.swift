import AppKit
import NotetakerKit
import SwiftUI

/// 녹음 중에 다른 앱을 쓰면 뜨는 작은 창. 회의노트로 돌아오면 사라진다.
///
/// 키 입력을 받지 않는 패널이라 쓰던 앱의 글쓰기가 끊기지 않는다.
@MainActor
final class MiniRecorder {
    private let model: AppModel
    private var panel: Panel?
    private var observers: [Task<Void, Never>] = []

    init(model: AppModel) {
        self.model = model
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification, NSWindow.didMiniaturizeNotification,
                     NSWindow.didDeminiaturizeNotification, NSApplication.didChangeScreenParametersNotification, UserDefaults.didChangeNotification] {
            observers.append(Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name).map({ _ in () }) { self?.update() }
            })
        }
        watch()
    }

    /// 녹음이 시작되거나 끝나면 다시 정한다.
    private func watch() {
        withObservationTracking { _ = model.recorder?.isStopping; _ = model.recorder?.hidesMini } onChange: { [weak self] in
            Task { @MainActor in
                self?.watch()
                self?.update()
            }
        }
    }

    private func update() {
        if let recorder = model.recorder, !recorder.isStopping, !recorder.hidesMini, Setting.store.bool(forKey: Setting.showsMini), !isMainVisible {
            show(recorder)
        } else {
            panel?.orderOut(nil)
            panel = nil
        }
    }

    private var isMainVisible: Bool {
        NSApp.isActive && NSApp.windows.contains { !($0 is Panel) && $0.isVisible && !$0.isMiniaturized && $0.canBecomeMain }
    }

    private func show(_ recorder: Recorder) {
        if let panel {
            panel.keepOnScreen()
            return
        }
        let panel = Panel(content: MiniRecorderView(recorder: recorder).environment(model))
        self.panel = panel
        panel.place()
        panel.orderFrontRegardless()
    }

    // MARK: 창

    final class Panel: NSPanel {
        private static let key = "miniRecorderPlace"
        private static let inset = 16.0
        /// 누른 자리(화면 좌표)와 그때의 창 자리
        private var press: (point: NSPoint, origin: NSPoint)?
        private var isDragging = false

        init(content: some View) {
            super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            title = "녹음 중"
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
            hidesOnDeactivate = false
            isReleasedWhenClosed = false
            isOpaque = false
            backgroundColor = .clear
            hasShadow = true
            // 화면을 공유할 때 상대에게 보이지 않게 한다(macOS 27.3의 ScreenCaptureKit 화면과 스트림 캡처에서 확인)
            sharingType = .none
            let host = HostingView(rootView: AnyView(content))
            host.sizingOptions = [.intrinsicContentSize]
            contentView = host
        }

        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }

        /// 전에 옮겨 둔 자리, 없으면 지금 화면의 오른쪽 위
        func place() {
            layoutIfNeeded()
            if let size = contentView?.fittingSize { setContentSize(size) }
            if let saved = Setting.store.string(forKey: Self.key) {
                setFrameOrigin(NSPointFromString(saved))
            } else if let area = NSScreen.main?.visibleFrame {
                setFrameTopLeftPoint(NSPoint(x: area.maxX - frame.width - Self.inset, y: area.maxY - Self.inset))
            }
            keepOnScreen()
        }

        /// 어디를 잡아도 끌린다. 단추 위에서 끌기 시작했으면 그 단추는 눌리지 않는다.
        override func sendEvent(_ event: NSEvent) {
            switch event.type {
            case .leftMouseDown:
                press = (convertPoint(toScreen: event.locationInWindow), frame.origin)
                isDragging = false
            case .leftMouseDragged:
                guard let press else { break }
                let point = convertPoint(toScreen: event.locationInWindow)
                let move = NSSize(width: point.x - press.point.x, height: point.y - press.point.y)
                if isDragging || hypot(move.width, move.height) > 4 {
                    isDragging = true
                    setFrameOrigin(NSPoint(x: press.origin.x + move.width, y: press.origin.y + move.height))
                    return
                }
            case .leftMouseUp where isDragging:
                isDragging = false
                press = nil
                keepOnScreen()
                Setting.store.set(NSStringFromPoint(frame.origin), forKey: Self.key)
                // 창 밖에서 뗀 것으로 알려 단추가 눌린 채 남지 않게 한다
                if let release = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -1000, y: -1000), modifierFlags: [], timestamp: event.timestamp, windowNumber: windowNumber, context: nil, eventNumber: event.eventNumber, clickCount: 1, pressure: 0) {
                    super.sendEvent(release)
                }
                return
            default: break
            }
            super.sendEvent(event)
        }

        /// 모니터를 뺐을 때처럼 화면 밖에 있으면 안으로 들인다.
        func keepOnScreen() {
            guard let area = (NSScreen.screens.first { $0.visibleFrame.intersects(frame) } ?? NSScreen.main)?.visibleFrame, !area.contains(frame) else { return }
            setFrameOrigin(NSPoint(x: min(max(frame.minX, area.minX + Self.inset), area.maxX - frame.width - Self.inset), y: min(max(frame.minY, area.minY + Self.inset), area.maxY - frame.height - Self.inset)))
        }
    }

    /// 뒤에 있는 창이라도 첫 클릭이 바로 단추를 누르게 한다.
    private final class HostingView: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
