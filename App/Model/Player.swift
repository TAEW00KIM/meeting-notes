import AVFoundation
import NotetakerKit
import Observation

/// 회의 녹음 듣기. 마이크와 시스템 소리를 한꺼번에 튼다.
@Observable @MainActor
final class Player {
    private(set) var meeting: UUID?
    private(set) var isPlaying = false
    private(set) var time = 0.0
    static let rates = [1.0, 1.25, 1.5, 2.0]
    var rate = 1.0 {
        didSet {
            player?.defaultRate = Float(rate)
            if isPlaying { player?.rate = Float(rate) }
        }
    }
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var observer: Any?

    func play(_ item: MeetingItem, from start: Double) async {
        if meeting != item.id {
            close()
            let composition = AVMutableComposition()
            for recording in item.folder.recordings {
                let asset = AVURLAsset(url: recording.url)
                guard let source = try? await asset.loadTracks(withMediaType: .audio).first, let duration = try? await asset.load(.duration),
                      let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                try? track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: source, at: .zero)
            }
            let player = AVPlayer(playerItem: AVPlayerItem(asset: composition))
            observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
                MainActor.assumeIsolated { self?.tick(time.seconds) }
            }
            #if DEBUG
            player.isMuted = ProcessInfo.processInfo.environment["NOTETAKER_MUTED"] != nil
            #endif
            player.defaultRate = Float(rate)
            self.player = player
            meeting = item.id
        }
        #if os(iOS)
        // 무음 스위치를 켜 두어도 들린다. 녹음하는 동안에는 부르지 않는다(마이크가 끊긴다)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        await player?.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        time = start
        player?.play()
        isPlaying = true
    }

    func toggle(_ item: MeetingItem) async {
        if meeting != item.id {
            await play(item, from: 0)
        } else if isPlaying {
            player?.pause()
            isPlaying = false
        } else {
            await play(item, from: time >= item.meeting.duration - 0.5 ? 0 : time)
        }
    }

    /// 듣던 자리에서 앞뒤로 옮긴다. 멈춰 있으면 옮긴 자리부터 튼다.
    func skip(_ item: MeetingItem, by seconds: Double) async {
        let now = meeting == item.id ? time : 0
        await play(item, from: min(max(0, now + seconds), max(0, item.meeting.duration - 0.5)))
    }

    func close() {
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        player?.pause()
        player = nil
        meeting = nil
        isPlaying = false
        time = 0
    }

    private func tick(_ seconds: Double) {
        time = seconds
        if player?.timeControlStatus == .paused { isPlaying = false }
    }
}
