import Foundation

/// 녹음을 시작할 때 저장 공간이 얼마나 가는지 본다. 가득 차면 그때까지의 녹음은 남지만 뒤는 녹음되지 않는다.
nonisolated enum RoomLeft {
    /// 녹음 조각(초당 32KB)과 마친 뒤 합친 파일
    private static let bytesPerSecond = 45_000.0

    static func warning(at folder: URL, tracks: Int) -> String? {
        #if os(iOS)
        let key = URLResourceKey.volumeAvailableCapacityForImportantUsageKey
        #else
        let key = URLResourceKey.volumeAvailableCapacityKey
        #endif
        guard let values = try? folder.resourceValues(forKeys: [key]) else { return nil }
        #if os(iOS)
        let free = values.volumeAvailableCapacityForImportantUsage.map(Double.init)
        #else
        let free = values.volumeAvailableCapacity.map(Double.init)
        #endif
        return free.flatMap { warning(free: $0, tracks: tracks) }
    }

    static func warning(free: Double, tracks: Int) -> String? {
        let minutes = Int(free / (bytesPerSecond * Double(tracks)) / 60)
        return minutes < 90 ? "저장 공간이 모자랍니다. 지금은 \(max(minutes, 0))분쯤 녹음할 수 있습니다." : nil
    }
}
