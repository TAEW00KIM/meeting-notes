import SwiftUI
#if os(iOS)
import Photos
#endif

/// 뜯은 영수증을 저장하거나 공유한다. 누르기 전에는 어디에도 남기지 않는다.
struct ReceiptExport: View {
    let paper: ReceiptPaper
    let kind: ReceiptKind
    @State private var picture: ReceiptPicture?
    @State private var isSaving = false
    @State private var isSaved = false
    @State private var problem: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { buttons }
            VStack(spacing: 12) { buttons }
        }
        .controlSize(.large)
        .onAppear {
            guard picture == nil else { return }
            picture = paper.picture().map(ReceiptPicture.init)
            if picture == nil { problem = "그림을 만들지 못했습니다. 숫자 고치기를 눌러 다시 뽑아 주세요." }
        }
        #if os(macOS)
        .fileExporter(isPresented: $isSaving, item: picture, contentTypes: [.png], defaultFilename: ReceiptPicture.name) { result in
            switch result {
            case .success: isSaved = true
            case .failure(let error): problem = error.localizedDescription
            }
        }
        // 앱의 바깥 화면이 정한 가져오기 안내("고른 녹음을 Google로 보내")가 이 창에 나오지 않게 한다
        .fileDialogMessage("영수증 그림을 이 맥에 저장합니다")
        #endif
        .alert("그림을 저장하지 못했습니다", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(problem ?? "") }
    }

    @ViewBuilder private var buttons: some View {
        Button(action: save) { Text(isSaved ? "저장했습니다" : "그림으로 저장").frame(maxWidth: .infinity) }.modifier(FilledButton()).disabled(isSaved || isSaving || picture == nil)
        if let picture {
            ShareLink(item: picture, preview: SharePreview(ReceiptPicture.name, image: paper.view)) { Text("공유").foregroundStyle(Color.primary).frame(maxWidth: .infinity) }.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14))
        }
    }

    private func save() {
        #if os(macOS)
        isSaving = true
        #else
        guard let png = picture?.png, !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                // 사진을 읽지 않고 더하기만 하는 권한. 거절하면 아래에서 까닭을 알린다
                guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
                    problem = "설정에서 회의노트의 사진 추가를 허용하거나, 공유를 눌러 다른 곳에 저장해 주세요."
                    return
                }
                try await PHPhotoLibrary.shared().performChanges { @Sendable in PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil) }
                isSaved = true
            } catch { problem = error.localizedDescription }
        }
        #endif
    }
}
