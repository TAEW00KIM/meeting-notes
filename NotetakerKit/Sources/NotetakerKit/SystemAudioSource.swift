#if os(macOS)
import AVFoundation
import CoreAudio

/// 맥에서 나는 소리 전체(화상회의 상대 목소리). 우리 앱이 내는 소리는 뺀다.
///
/// Core Audio tap을 비공개 통합 장치에 넣고 마이크처럼 읽는다.
/// 문서: https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps
/// 권한이 없으면 오류 없이 무음만 들어온다. 그래서 화면에서 소리가 없다고 따로 알려 준다.
public actor SystemAudioSource: AudioSource {
    public nonisolated let track = Track.system
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?
    private let id = UUID()
    private let queue = DispatchQueue(label: "\(AppID.value).system-audio", qos: .userInitiated)

    public init() {}

    public func start(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) async throws {
        close()
        do {
            try open(sink)
        } catch {
            close()
            throw error
        }
        await CaptureStatus.shared.opened(id, self)
        if procedure == nil { await CaptureStatus.shared.closed(id) }
    }

    public func stop() async {
        close()
        await CaptureStatus.shared.closed(id)
    }

    private func close() {
        if let procedure {
            AudioDeviceStop(device, procedure)
            AudioDeviceDestroyIOProcID(device, procedure)
        }
        procedure = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        device = AudioObjectID(kAudioObjectUnknown)
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func open(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: Self.ownProcess().map { [$0] } ?? [])
        description.name = "회의노트"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check("소리 연결", AudioHardwareCreateProcessTap(description, &tap))

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "회의노트",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        try check("장치 만들기", AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device))

        var stream = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        try check("형식 읽기", AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &stream))
        guard let format = AVAudioFormat(streamDescription: &stream), let converter = VoiceConverter(from: format) else {
            throw CaptureError.systemAudio("형식 읽기", kAudioFormatUnsupportedDataFormatError)
        }
        try check("읽기 준비", AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue, Self.reader(format, converter, sink)))
        try check("시작", AudioDeviceStart(device, procedure))
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        guard status == noErr else { throw CaptureError.systemAudio(step, status) }
    }

    private static func ownProcess() -> AudioObjectID? {
        var pid = getpid()
        var process = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &process)
        return status == noErr && process != kAudioObjectUnknown ? process : nil
    }

    private nonisolated static func reader(_ format: AVAudioFormat, _ converter: VoiceConverter, _ sink: @escaping @Sendable (VoiceBuffer) -> Void) -> AudioDeviceIOBlock {
        nonisolated(unsafe) let converter = converter
        return { @Sendable _, input, time, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input) else { return }
            let samples = converter.convert(buffer)
            if !samples.isEmpty { sink(VoiceBuffer(samples: samples, hostTime: AVAudioTime.seconds(forHostTime: time.pointee.mHostTime))) }
        }
    }
}
#endif
