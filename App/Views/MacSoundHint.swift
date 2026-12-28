import SwiftUI

/// 맥 소리 막대가 움직이지 않을 때, 원래 나는 소리가 없는 것인지 권한 문제인지 가를 수 있게 한다.
struct MacSoundHint: View {
    let recorder: Recorder

    var body: some View {
        if recorder.isMissingMacSound {
            HStack {
                if recorder.soundApps.isEmpty {
                    Text("지금 맥에서 소리를 내는 앱이 없습니다. 같은 방에서 하는 말은 마이크로 녹음됩니다.")
                } else {
                    Text("맥에서 나는 소리가 아직 들어오지 않습니다. 지금 \(recorder.soundApps.formatted(.list(type: .or))) 소리가 들린다면 시스템 오디오 녹음 권한을 켜 주세요.")
                    Link("권한 설정 열기", destination: PrivacySettings.systemAudio).foregroundStyle(Color.brand)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }
}
