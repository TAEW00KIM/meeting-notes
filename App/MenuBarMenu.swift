import NotetakerKit
import SwiftUI

struct MenuBarMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("\(model.recorder == nil ? "녹음 시작" : "녹음 마치기") \(HotKey.name)", action: model.toggleRecording)
        if let recorder = model.recorder {
            Button(recorder.isPaused ? "이어서 녹음" : "녹음 멈춤") { Task { await recorder.togglePause() } }.disabled(recorder.isChangingPause)
            if recorder.hidesMini { Button("작은 녹음 창 다시 보이기") { recorder.hidesMini = false } }
        }
        if model.hasStrayCapture { Button("마이크 끄기", action: model.stopStrayCapture) }
        Button("회의노트 열기", action: model.openMain)
        Divider()
        SettingsLink { Text("설정…") }
        Button("회의노트 종료") { NSApp.terminate(nil) }
    }
}
