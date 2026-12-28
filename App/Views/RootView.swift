import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Setting.layout, store: Setting.store) private var layout = HomeLayout.list
    @AppStorage(Setting.textScale, store: Setting.store) private var scale = 1.0
    @State private var isImporting = false
    @State private var isTargeted = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if let recorder = model.recorder {
                RecordingView(recorder: recorder)
            } else if layout == .list {
                ListLayout(importFile: { isImporting = true })
            } else {
                HomeLayoutView(importFile: { isImporting = true })
            }
            // 목록과 글이 창 위까지 깔리는 화면이라, 겹치지 않게 아래에 둔다
            if let home = Setting.testHome {
                Text("시험용 앱입니다. 여기서 녹음한 것은 \(home)에 저장되고 지워질 수 있습니다.")
                    .fontWeight(.semibold)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.l)
                    .padding(.vertical, Space.m)
                    .background(.yellow)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.hasStrayCapture {
                HStack {
                    Label("녹음 중이 아닌데 마이크가 켜져 있습니다", systemImage: "mic.fill")
                    Spacer()
                    Button("마이크 끄기", action: model.stopStrayCapture)
                }
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
                .background(Color.brand.opacity(0.16))
                .background(.bar)
            }
        }
        .frame(minWidth: 920, minHeight: 520)
        .tint(.brand)
        .environment(\.textScale, scale)
        // ⌘+는 Shift를 눌러야 나오는 글자라, Shift 없이 ⌘=만 눌러도 커지게 한다
        .background { Button("글씨 크게") { scale = TextScale.larger(than: scale) }.keyboardShortcut("=").opacity(0).accessibilityHidden(true) }
        #if DEBUG
        // 뒤에서 띄운 창을 찍어도 앞에 있을 때의 색으로 보이게 한다
        .transformEnvironment(\.controlActiveState) { if ProcessInfo.processInfo.environment["NOTETAKER_LOOKS_ACTIVE"] != nil { $0 = .key } }
        .preferredColorScheme(ProcessInfo.processInfo.environment["NOTETAKER_DARK"] != nil ? .dark : nil)
        #endif
        .dropDestination(for: URL.self) { urls, _ in
            guard model.recorder == nil else { return false }
            model.importFiles(urls)
            return true
        } isTargeted: { isTargeted = $0 && model.recorder == nil }
        .overlay {
            if isTargeted {
                Label(SendingText.drop(staysLocal: model.staysLocal, summarizes: Setting.store.bool(forKey: Setting.summarizes), route: model.route), systemImage: "square.and.arrow.down")
                    .font(.title2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.regularMaterial)
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: AppModel.importTypes, allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): model.importFiles(urls)
            case .failure(let error): model.alert = error.localizedDescription
            }
        }
        .sheet(isPresented: Binding(get: { model.isNew }, set: { if !$0 { model.closeWelcome() } })) { WelcomeView() }
        .fileDialogMessage(model.staysLocal || !model.route.audio ? "고른 녹음을 이 맥에서 받아씁니다" : "고른 녹음을 Google로 보내 받아씁니다")
        .alert(model.alert ?? "", isPresented: $model.showsAlert) {}
        .modifier(RememberVoice(owner: model.owner))
    }
}
