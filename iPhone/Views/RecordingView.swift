import NotetakerKit
import SwiftUI

/// 녹음 중 화면. 내려서 닫아도 녹음은 이어진다.
struct RecordingView: View {
    private enum Pane: String, CaseIterable { case transcript = "받아쓴 글", memo = "메모" }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Bindable var recorder: Recorder
    @AppStorage(Setting.remindsToTell, store: Setting.store) private var remindsToTell = false
    @State private var pane = Pane.transcript
    @State private var isNaming = false
    @State private var route = SendingText.Route(audio: true)
    @FocusState private var isWriting: Bool
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    clock
                    options
                    Picker("보기", selection: $pane) { ForEach(Pane.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
                    if pane == .transcript { LiveTranscript(recorder: recorder) } else { memo }
                }
                .padding(Space.m)
            }
            .scrollPosition($position)
            .scrollDismissesKeyboard(.interactively)
            .modifier(FollowTyping(text: recorder.memo, isWriting: isWriting, position: $position))
            .safeAreaBar(edge: .bottom) { if isWriting { writingButtons } else { buttons } }
            .navigationTitle(recorder.isPaused ? "녹음 멈춤" : "녹음 중")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("목록 보기", systemImage: "chevron.down") { dismiss() } }
            }
        }
        .onAppear { route = model.route }
        .sheet(isPresented: $isNaming) { AttendeeSheet(draft: $recorder.draft, people: $recorder.people) }
    }

    private var clock: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(Timecode.string(Double(recorder.elapsed))).font(Typo.clock).foregroundStyle(recorder.isPaused ? .secondary : .primary)
                .accessibilityLabel("녹음한 시간").accessibilityValue(Timecode.string(Double(recorder.elapsed)))
            LiveWave(level: recorder.level, isOff: recorder.isPaused || recorder.problem != nil)
            ForEach(notices, id: \.self) { Text($0).font(Typo.meta).foregroundStyle(.secondary) }
            if recorder.isDenied, let settings = URL(string: UIApplication.openSettingsURLString) { Button("설정 열기") { openURL(settings) } }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if !route.isEmpty { Toggle("이 아이폰에서만", isOn: $recorder.staysLocal) }
            if route.summary != nil { Toggle("끝나면 Gemini로 정리", isOn: $recorder.wantsSummary) }
            Button { isNaming = true } label: {
                LabeledContent("참석자") {
                    Text(recorder.people.map { "\($0)명" } ?? recorder.draft.attendees.people(isRemote: false).map { "나까지 \($0)명" } ?? "적기").foregroundStyle(.tint)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Text(SendingText.afterRecording(staysLocal: recorder.staysLocal, summarizes: recorder.wantsSummary, route: route)).font(Typo.meta).foregroundStyle(.secondary)
        }
    }

    private var memo: some View {
        TextField(route.summary == nil ? "중요한 말을 적어 두세요" : "중요한 말을 적어 두면 정리할 때 함께 봅니다", text: $recorder.memo, axis: .vertical)
            .focused($isWriting)
            // 쓰지 않을 때는 누르기 쉽게 자리를 넉넉히 둔다
            .lineLimit((isWriting ? 1 : 6)...)
            .accessibilityLabel("메모")
    }

    /// 자판 도구 막대에 두면 글 위에 떠서 치는 줄을 덮는다
    private var writingButtons: some View {
        HStack {
            Button("지금 시각 적기", systemImage: "bookmark", action: recorder.markMoment).labelStyle(.iconOnly)
            Spacer()
            Button("완료") { isWriting = false }
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
    }

    private var buttons: some View {
        HStack(spacing: Space.m) {
            Button { Task { await recorder.togglePause() } } label: { Label(recorder.isPaused ? "이어서 녹음" : "멈춤", systemImage: recorder.isPaused ? "record.circle" : "pause.fill").foregroundStyle(Color.brandOnTint).frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
            Button { Task { await model.stopRecording() } } label: { Label(recorder.isStopping ? "저장하는 중" : "마치기", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).tint(.brandFill)
        }
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .controlSize(.large)
        .font(Typo.section)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        // 단추가 화면을 다 가리지 않게 여기까지만 키운다
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .disabled(recorder.isStopping)
        .padding(.horizontal, Space.m)
        .padding(.top, Space.m)
        .padding(.bottom, Space.s)
        .background(.background)
    }

    private var notices: [String] {
        [remindsToTell && recorder.elapsed < 60 ? "함께 있는 사람에게 녹음한다고 알렸는지 확인하세요." : nil,
recorder.isWaiting ? "마이크를 켜는 중입니다. 권한을 묻는 창이 뜨면 허용해 주세요." : nil,
         recorder.isInterrupted ? "통화나 다른 앱이 마이크를 써서 멈췄습니다." : nil, recorder.problem, recorder.warning, recorder.noise].compactMap(\.self)
    }
}
