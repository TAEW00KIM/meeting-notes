#if os(macOS)
import CoreAudio
import Foundation

/// 지금 소리 출력을 열어 둔 다른 앱. 권한 없이 알 수 있다.
///
/// 녹음에 맥 소리가 안 들어올 때, 원래 나는 소리가 없는지 권한이 꺼져 있는지 가르는 데 쓴다.
/// 회의 앱은 조용할 때도 출력을 열어 두므로 목록에 있다고 소리가 난다는 뜻은 아니다.
public enum MacAudioOutput {
    public static var apps: [String] {
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return [] }
        let names = processes.filter { value($0, kAudioProcessPropertyIsRunningOutput) == 1 }
            .map { pid_t(bitPattern: value($0, kAudioProcessPropertyPID)) }
            .filter { $0 != getpid() }
            .compactMap(appName)
        return Set(names).sorted()
    }

    /// 도우미 프로세스도 본체 앱 이름으로 보인다.
    private static func appName(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        return path.split(separator: "/").first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
    }

    private static func value(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var address = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : 0
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
#endif
