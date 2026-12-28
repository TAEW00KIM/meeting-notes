import AppKit
import SwiftUI

/// 이 화면이 있는 창이 조금이라도 보이는지. 다른 창에 다 가려지거나, 최소화하거나, 앱을 숨기면 거짓이다.
struct WindowVisibility: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> Watcher {
        let view = Watcher()
        view.changed = changed
        return view
    }

    func updateNSView(_ view: Watcher, context: Context) { view.changed = changed }

    final class Watcher: NSView {
        var changed: (Bool) -> Void = { _ in }
        private var last: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window { NotificationCenter.default.addObserver(self, selector: #selector(tell), name: NSWindow.didChangeOcclusionStateNotification, object: window) }
            last = nil
            // 창이 화면에 놓이기 전에는 가려진 것으로 나온다. 놓인 뒤에 본다
            Task { [weak self] in self?.tell() }
        }

        @objc private func tell() {
            // 창에서 떨어진 뒤에 알리면, 새로 만든 화면이 "보인다"고 한 것을 덮는다
            guard let window else { return }
            let isVisible = window.occlusionState.contains(.visible)
            guard isVisible != last else { return }
            last = isVisible
            changed(isVisible)
        }
    }
}
