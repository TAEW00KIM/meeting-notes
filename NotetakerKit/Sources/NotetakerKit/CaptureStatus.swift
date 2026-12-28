import Foundation
import Observation

/// 지금 실제로 켜져 있는 입력. 녹음 화면의 상태가 아니라 장치를 켜고 끄는 곳에서 바로 알린다.
/// 녹음이 끝났는데도 여기에 남아 있으면 화면과 메뉴 막대가 그 사실을 보이고 끈다.
@Observable @MainActor
public final class CaptureStatus {
    public static let shared = CaptureStatus()

    private var open: [UUID: any AudioSource] = [:]

    init() {}

    public var tracks: Set<Track> { Set(open.values.map(\.track)) }

    public func opened(_ id: UUID, _ source: any AudioSource) { open[id] = source }
    public func closed(_ id: UUID) { open[id] = nil }

    /// 켜져 있는 입력을 모두 끈다.
    public func stopAll() async {
        for source in open.values { await source.stop() }
    }
}
