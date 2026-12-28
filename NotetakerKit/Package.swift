// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NotetakerKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "NotetakerKit", targets: ["NotetakerKit"])],
    dependencies: [
        // 기기 안 화자 구분. 코드 Apache-2.0, 모델 CC-BY-4.0(NOTICE.md). 버전을 올리면 모델 커밋도 함께 바뀌므로 고정한다
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: ["Diarizer"]),
    ],
    targets: [
        .target(name: "NotetakerKit", dependencies: ["FluidAudio"]),
        .testTarget(name: "NotetakerKitTests", dependencies: ["NotetakerKit"]),
    ]
)
