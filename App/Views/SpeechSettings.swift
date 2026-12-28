import NotetakerKit
import SwiftUI

struct SpeechSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Setting.usesGemini, store: Setting.store) private var usesGemini = true

    var body: some View {
        Form {
            Section {
                Picker(model.usesGoogle ? "받아쓰기" : "새 회의", selection: $usesGemini) {
                    Text(model.usesGoogle ? "Gemini" : "이 맥에서 받아쓰고, 정리할 때 글을 보냄").tag(true)
                    Text("이 맥에서만").tag(false)
                }
                .pickerStyle(.radioGroup)
            } footer: {
                Text(about).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent {
                    if let progress = model.nanoProgress {
                        ProgressView(value: progress).frame(width: 140)
                        Text(progress.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().foregroundStyle(.secondary)
                    } else if model.hasNano {
                        Text("받음").foregroundStyle(.secondary)
                        Button("지우기", action: model.removeNano)
                    } else {
                        Button("내려받기 (\(NanoModel.megabytes)MB)", action: model.downloadNano)
                    }
                } label: {
                    Text("더 정확한 모델")
                    Text("이 맥에서 받아쓸 때 씁니다. macOS 받아쓰기보다 덜 틀리는 대신 저장 공간을 씁니다. 없어도 됩니다.")
                }
            } footer: {
                Text("시끄러운 곳이나 마이크에서 먼 말은 빠지거나 틀릴 수 있습니다. 중요한 숫자와 이름은 녹음을 다시 들어 확인하세요.").foregroundStyle(.secondary)
            }
            OwnerVoiceSection(owner: model.owner, isRecording: model.recorder != nil)
        }
        .formStyle(.grouped)
    }

    private var about: String {
        if !usesGemini { return "녹음도 글도 이 맥 밖으로 나가지 않습니다. 그래서 정리는 하지 않습니다. 회의마다 바꿀 수 있습니다." }
        return model.usesGoogle ? "녹음이 Google로 전송됩니다. 말소리가 있는 부분과 용어 사전을 보내고, Google에 저장하지 않게 요청합니다. 회의마다 끌 수 있고, 연결이 안 되면 이 맥에서 받아씁니다."
            : "녹음은 이 맥 밖으로 나가지 않습니다. 받아쓴 글은 정리를 허용했을 때만 보냅니다. 회의마다 끌 수 있습니다."
    }
}
