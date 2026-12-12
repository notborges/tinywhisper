import CoreAudio

/// A microphone that can be picked, by the unique ID Core Audio keeps for it across restarts.
struct InputDevice: Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let bluetooth: Bool
    let builtIn: Bool

    /// An SF Symbol for the kind of device: the Mac, AirPods or other headphones, an iPhone, or a microphone.
    var symbol: String {
        if builtIn { return name.contains("MacBook") ? "laptopcomputer" : "desktopcomputer" }
        if name.contains("AirPods Max") { return "airpodsmax" }
        if name.contains("AirPods Pro") { return "airpodspro" }
        if name.contains("AirPods") { return "airpods" }
        if bluetooth { return "headphones" }
        if name.contains("iPhone") { return "iphone" }
        return "mic"
    }

    /// Every device with an input, built-in first.
    static func all() -> [InputDevice] {
        let list: [InputDevice] = deviceIDs().compactMap { id in
            guard hasInput(id), let uid = string(id, kAudioDevicePropertyDeviceUID) else { return nil }
            let t = uint32(id, kAudioDevicePropertyTransportType)
            return InputDevice(id: id, uid: uid, name: string(id, kAudioObjectPropertyName) ?? "Microphone",
                               bluetooth: t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE,
                               builtIn: t == kAudioDeviceTransportTypeBuiltIn)
        }
        return list.filter(\.builtIn) + list.filter { !$0.builtIn }
    }

    /// The device to record from: the picked one while it is connected, else the system's input, except that a
    /// Bluetooth headset gives way to the Mac's own microphone. Opening a headset's microphone switches it to its call
    /// profile, where everything it plays drops to mono call quality and the voice arrives narrow and compressed.
    static func resolve(_ uid: String?, among all: [InputDevice] = InputDevice.all()) -> InputDevice? {
        if let uid, let picked = all.first(where: { $0.uid == uid }) { return picked }
        let system = uint32(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice)
        let current = all.first { $0.id == system }
        if let current, !current.bluetooth { return current }
        return all.first(where: \.builtIn) ?? current
    }

    private static func hasInput(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func deviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : 0
    }
}
