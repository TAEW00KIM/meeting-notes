import NotetakerKit
import SwiftUI

/// 녹음 중 화면: 왼쪽은 실시간 글, 오른쪽은 메모
struct RecordingView: View {
    @Environment(AppModel.self) private var model
    @Bindable var recorder: Recorder
    /// 처음에는 글을 넓게 두고, 자리를 잡은 뒤에는 끌어서 넓힐 수 있게 푼다
    @State private var sideLimit = 440.0
    @FocusState private var isWriting: Bool
    /// 키체인을 매초 읽지 않게 화면을 열 때 한 번만 본다
    @State private var route = SendingText.Route(audio: true)
    @AppStorage(Setting.remindsToTell, store: Setting.store) private var remindsToTell = false
    private var method: SummaryMethod { model.method }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            columns
        }
        .task { try? await Task.sleep(for: .milliseconds(300)); sideLimit = 1200 }
        .background { WindowVisibility { recorder.isWindowVisible = $0 } }
        .onAppear { route = model.route }
        .onChange(of: model.claudeStatus) { route = model.route }
        .onChange(of: model.consents) { route = model.route }
        .navigationTitle(recorder.isPaused ? "녹음 멈춤" : "녹음 중")
    }

    private var columns: some View {
        HSplitView {
            LiveTranscript(recorder: recorder)
                .frame(minWidth: 420, idealWidth: 860, maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: Space.s) {
                HStack {
                    SectionTitle(text: "메모")
                    Spacer()
                    Button("지금 시각 적기", systemImage: "bookmark") {
                        recorder.markMoment()
                        isWriting = true
                    }
                    .keyboardShortcut("d")
                    .help("중요한 순간의 시각을 메모에 적습니다 (⌘D)")
                }
                TextEditor(text: $recorder.memo)
                    .focused($isWriting)
                    .scaledText(15)
                    .padding(.horizontal, -5)
                    .scrollContentBackground(.hidden)
                    .overlay(alignment: .topLeading) {
                        if recorder.memo.isEmpty {
                            Text(route.summary == nil ? "중요한 말을 적어 두세요" : "중요한 말을 적어 두면 정리할 때 함께 봅니다").scaledText(15).foregroundStyle(.tertiary).allowsHitTesting(false)
                        }
                    }
            }
            .padding(Space.l)
            .frame(minWidth: 280, idealWidth: 400, maxWidth: sideLimit, maxHeight: .infinity)
            .background(.background.secondary)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.l) {
                HStack(spacing: 10) {
                    Circle().fill(recorder.isPaused ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.brand)).frame(width: 12, height: 12)
                    Text(Timecode.string(Double(recorder.elapsed)))
                        .font(.system(size: 28, weight: .semibold)).monospacedDigit()
                        .accessibilityLabel("녹음한 시간")
                }
                .fixedSize()
                LiveWave(recorder: recorder, track: .mic, name: TrackName.microphone, color: TrackName.color(.me))
                LiveWave(recorder: recorder, track: .system, name: TrackName.mac, color: TrackName.color(.other))
                Button(recorder.isPaused ? "이어서 녹음" : "멈춤") { Task { await recorder.togglePause() } }
                    .controlSize(.large)
                    .disabled(recorder.isStopping || recorder.isChangingPause)
                Button(recorder.isStopping ? "저장하는 중" : "녹음 마치기", action: model.toggleRecording)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(recorder.isStopping)
            }
            HStack(spacing: Space.l) {
                AttendeeButton(draft: $recorder.draft, mine: $recorder.people, remote: $recorder.remotePeople) {}.fixedSize()
                if !route.isEmpty {
                    Toggle("이 맥에서만", isOn: $recorder.staysLocal)
                        .help("켜면 녹음도 글도 밖으로 보내지 않습니다. 정리는 하지 않고, 받아쓰기 정확도는 조금 떨어집니다")
                }
                if route.summary != nil {
                    Toggle("끝나면 \(method.name)로 정리", isOn: $recorder.wantsSummary)
                        .help("받아쓴 글을 \(method.company)\(method == .claude ? "으로" : "로") 보내 요약과 할 일을 만듭니다")
                }
            }
            Text(SendingText.afterRecording(staysLocal: recorder.staysLocal, summarizes: recorder.wantsSummary, route: route)).font(.callout).foregroundStyle(.secondary)
            if remindsToTell, recorder.elapsed < 60 { Text("함께 있는 사람에게 녹음한다고 알렸는지 확인하세요.").font(.callout) }
            ForEach(notices, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
            MacSoundHint(recorder: recorder)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
    }

    /// 권한 창에 답하기 전에는 녹음이 시작되지 않는다.
    private var waiting: String? {
        switch recorder.waiting {
        case .mic: "마이크를 켜는 중입니다. 권한을 묻는 창이 떠 있으면 허용해 주세요."
        case .system: "맥에서 나는 소리를 켜는 중입니다. 권한을 묻는 창이 떠 있으면 허용해 주세요."
        case nil: nil
        }
    }

    private var notices: [String] { [waiting].compactMap(\.self) + recorder.problems.values.sorted() + [recorder.warning, recorder.noise].compactMap(\.self) }
}
