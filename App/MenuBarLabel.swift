import NotetakerKit
import SwiftUI

struct MenuBarLabel: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        content.onAppear {
            model.openMain = {
                openWindow(id: "main")
                NSApp.activate()
                // 다른 앱을 쓰는 중이면 스스로 앞으로 나오는 것을 macOS가 막을 때가 있다. 그때는 Dock에서 누른 것처럼 연다
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !NSApp.isActive else { return }
                    let configuration = NSWorkspace.OpenConfiguration()
                    configuration.activates = true
                    _ = try? await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let recorder = model.recorder {
            Label {
                Text(Timecode.string(Double(recorder.elapsed)))
            } icon: {
                if recorder.isPaused { Image(.menuBarPaused).accessibilityLabel("녹음 멈춤") } else { Image(.menuBarRecording) }
            }
            .labelStyle(.titleAndIcon)
        } else if model.hasStrayCapture {
            Label("마이크 켜짐", systemImage: "mic.fill").labelStyle(.titleAndIcon)
        } else if Setting.testHome != nil {
            Label("시험", image: .menuBarIdle).labelStyle(.titleAndIcon)
        } else {
            Image(.menuBarIdle).accessibilityLabel("회의노트")
        }
    }
}
