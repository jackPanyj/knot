import CoreAudio
import Foundation

/// 外放时麦克风会收进对方的声音：麦克风这一句和对方几秒内说过的话大部分重合，就当回声丢掉。
/// 按相邻两个词（中文按相邻两个字）比，重合六成以上算回声；一两个词的短句要完全一样才算。
enum EchoFilter {
    static let overlap = 0.6

    static func isEcho(_ mine: String, recent: [String]) -> Bool {
        let m = units(mine)
        guard !m.isEmpty, !recent.isEmpty else { return false }
        let others = recent.map(units)
        if m.count <= 2 { return others.contains { $0 == m } }
        let minePairs = Set(pairs(m))
        let theirPairs = Set(others.flatMap(pairs))
        return Double(minePairs.intersection(theirPairs).count) / Double(minePairs.count) >= overlap
    }

    /// 英文按词，中日韩按字；忽略大小写和标点
    static func units(_ text: String) -> [String] {
        var out: [String] = [], word = ""
        for ch in text.lowercased() {
            if ch.unicodeScalars.contains(where: isCJK) {
                if !word.isEmpty { out.append(word); word = "" }
                out.append(String(ch))
            } else if ch.isLetter || ch.isNumber {
                word.append(ch)
            } else if !word.isEmpty {
                out.append(word); word = ""
            }
        }
        if !word.isEmpty { out.append(word) }
        return out
    }

    private static func pairs(_ u: [String]) -> [String] {
        u.count < 2 ? u : (1..<u.count).map { u[$0 - 1] + " " + u[$0] }
    }

    private static func isCJK(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF: true
        default: false
        }
    }
}

/// 选哪个麦克风：默认输入是蓝牙耳机时改用机身麦克风——蓝牙耳机的麦克风一开，耳机就切到通话音质
enum MicPicker {
    struct Input: Equatable {
        let id: AudioDeviceID
        var builtIn = false
        var bluetooth = false
    }

    static func pick(defaultID: AudioDeviceID?, inputs: [Input]) -> AudioDeviceID? {
        if let d = inputs.first(where: { $0.id == defaultID }), !d.bluetooth { return d.id }
        return inputs.first(where: \.builtIn)?.id
            ?? inputs.first(where: { !$0.bluetooth })?.id
            ?? defaultID
    }

    /// 本机现在的输入设备
    static func systemInputs() -> (defaultID: AudioDeviceID?, inputs: [Input]) {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var def = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let hasDefault = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &def) == noErr && def != 0

        addr.mSelector = kAudioHardwarePropertyDevices
        size = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else {
            return (hasDefault ? def : nil, [])
        }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return (hasDefault ? def : nil, [])
        }
        let inputs = ids.filter(hasInput).map { id -> Input in
            let t = transport(id)
            return Input(id: id, builtIn: t == kAudioDeviceTransportTypeBuiltIn,
                         bluetooth: t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE)
        }
        return (hasDefault ? def : nil, inputs)
    }

    private static func hasInput(_ id: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr && size > 0
    }

    private static func transport(_ id: AudioDeviceID) -> UInt32 {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var t: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &t) == noErr ? t : 0
    }
}
