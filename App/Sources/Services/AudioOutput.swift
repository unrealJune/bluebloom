// The system default output device and the Blue Bloom virtual device: find, switch, and remember the previous output so it can be restored.
import BlueBloomEngine
import CoreAudio
import Foundation

// An output in the menu, by its CoreAudio UID
struct SoundOutput: Identifiable, Equatable {
    let id: String
    let name: String
    let symbol: String
}

enum AudioOutput {
    private static let previousOutputKey = "PreviousOutputUID"

    static func property<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T,
                            scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
        return status == noErr ? value : nil
    }

    static func device(uid: String) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var cfUID = uid as CFString
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafeMutablePointer(to: &cfUID) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    static var virtualDevice: AudioObjectID? { device(uid: VirtualDeviceUID) }

    static var defaultOutput: AudioObjectID? {
        property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(kAudioObjectUnknown))
    }

    static func uid(of device: AudioObjectID) -> String? {
        property(device, kAudioDevicePropertyDeviceUID, "" as CFString).map { $0 as String }
    }

    static func name(of device: AudioObjectID) -> String? {
        property(device, kAudioObjectPropertyName, "" as CFString).map { $0 as String }
    }

    static var isBlueBloomDefault: Bool {
        guard let virtual = virtualDevice, let current = defaultOutput else { return false }
        return virtual == current
    }

    static var defaultOutputName: String? { defaultOutput.flatMap(name(of:)) }

    static var defaultInput: AudioObjectID? {
        property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(kAudioObjectUnknown))
    }

    // The device's current sample rate (Hz)
    static func nominalSampleRate(of device: AudioObjectID) -> Double? {
        property(device, kAudioDevicePropertyNominalSampleRate, Float64(0))
    }

    // Format of the device's first output stream: bit depth, and whether it is float (the Blue Bloom virtual device is fixed at 32-bit float, see Driver/BlueBloomDevice.c)
    static func outputSampleFormat(of device: AudioObjectID) -> (bits: Int, isFloat: Bool)? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size >= UInt32(MemoryLayout<AudioStreamID>.size) else { return nil }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &streams) == noErr, let stream = streams.first,
              let format = property(stream, kAudioStreamPropertyPhysicalFormat, AudioStreamBasicDescription()), format.mBitsPerChannel > 0 else {
            return nil
        }
        return (Int(format.mBitsPerChannel), format.mFormatFlags & kAudioFormatFlagIsFloat != 0)
    }

    @discardableResult
    static func setDefaultInput(_ device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value = device
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                          UInt32(MemoryLayout<AudioObjectID>.size), &value) == noErr
    }

    // The headphones' devices as macOS publishes them while it holds their audio: UIDs "<address>:output" / "<address>:input"
    // (address with "-", upper case)
    static func headphonesDevice(address: String, input: Bool) -> AudioObjectID? {
        device(uid: "\(headphonesKey(address)):\(input ? "input" : "output")")
    }

    private static func headphonesKey(_ address: String) -> String {
        address.replacingOccurrences(of: ":", with: "-").uppercased()
    }

    // After a call: whether the default device is still where the call left it, so the one from before may be put back: on the
    // headphones, on the Blue Bloom device (output), or on the output Blue Bloom fell back to itself. Anything else was
    // chosen by the user, or by macOS, meanwhile
    static func isLeftFromCall(defaultUID: String?, address: String, input: Bool, fallbackUID: String?) -> Bool {
        guard let defaultUID else { return true }
        if defaultUID.uppercased().hasPrefix(headphonesKey(address)) { return true }
        return !input && (defaultUID == VirtualDeviceUID || defaultUID == fallbackUID)
    }

    @discardableResult
    static func setDefaultOutput(_ device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value = device
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                                UInt32(MemoryLayout<AudioObjectID>.size), &value)
        return status == noErr
    }

    // Remember the previous output before switching to Blue Bloom; restore it when streaming stops
    static func switchToBlueBloom() {
        guard let virtual = virtualDevice, let current = defaultOutput, current != virtual else { return }
        if let previous = uid(of: current) { UserDefaults.standard.set(previous, forKey: previousOutputKey) }
        if setDefaultOutput(virtual) { BBLogMessage("Sound output switched to Blue Bloom (was \(name(of: current) ?? "?"))") }
    }

    @discardableResult
    static func restorePrevious() -> AudioObjectID? {
        guard isBlueBloomDefault else { return nil }
        let previous = UserDefaults.standard.string(forKey: previousOutputKey).flatMap(device(uid:)).flatMap { outputStreamCount($0) > 0 ? $0 : nil }
        // The previous output is gone (e.g. unplugged headphones): fall back to the system's default built-in speakers
        let target = previous ?? builtInOutput
        guard let target, setDefaultOutput(target) else { return nil }
        BBLogMessage("Sound output restored to \(name(of: target) ?? "?")")
        return target
    }

    // Blue Bloom is still the default output but nothing reads its device (a call has the headphones, and macOS did not publish
    // them): go to the output with this UID (the default before the call), or, since that is mostly the Blue Bloom device
    // itself, to the one from before Blue Bloom. Returns the UID of the new default, nil when nothing was changed
    static func leaveBlueBloom(preferring uid: String?) -> String? {
        guard isBlueBloomDefault else { return nil }
        if let uid, uid != VirtualDeviceUID, let device = device(uid: uid), outputStreamCount(device) > 0, setDefaultOutput(device) {
            BBLogMessage("Sound output moved to \(name(of: device) ?? uid)")
            return uid
        }
        return restorePrevious().flatMap(Self.uid(of:))
    }

    private static var builtInOutput: AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return nil }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return nil }
        return devices.first { device in
            property(device, kAudioDevicePropertyTransportType, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn && outputStreamCount(device) > 0
        }
    }

    // MARK: The menu's volume slider and output list

    // The outputs macOS's Sound menu lists, without the Blue Bloom device and those of the given headphones
    static func outputs(besides headphones: [String]) -> [SoundOutput] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.compactMap { device -> SoundOutput? in
            guard outputStreamCount(device) > 0, let uid = uid(of: device), uid != VirtualDeviceUID,
                  !headphones.contains(where: { isDevice(uid: uid, of: $0) }),
                  property(device, kAudioDevicePropertyIsHidden, UInt32(0)) != 1,
                  property(device, kAudioDevicePropertyDeviceCanBeDefaultDevice, UInt32(1), scope: kAudioObjectPropertyScopeOutput) != 0
            else { return nil }
            let name = name(of: device) ?? uid
            return SoundOutput(id: uid, name: name, symbol: symbol(transport: property(device, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0, name: name))
        }
        .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    static func isDevice(uid: String, of address: String) -> Bool { uid.uppercased().hasPrefix(headphonesKey(address)) }

    private static func symbol(transport: UInt32, name: String) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return name.contains("MacBook") ? "laptopcomputer" : name.contains("Headphone") ? "headphones" : "desktopcomputer"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplay.audio"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeVirtual: return "waveform"
        default: return "hifispeaker"
        }
    }

    // The main volume, or the first channels' when the device has none
    private static func volumeElements(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectPropertyElement] {
        func settable(_ element: AudioObjectPropertyElement) -> Bool {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: element)
            var result: DarwinBoolean = false
            return AudioObjectHasProperty(device, &address) && AudioObjectIsPropertySettable(device, &address, &result) == noErr && result.boolValue
        }
        return settable(kAudioObjectPropertyElementMain) ? [kAudioObjectPropertyElementMain] : [1, 2].filter(settable)
    }

    private static func get<T>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ element: AudioObjectPropertyElement, _ initial: T) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: element)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0) } == noErr ? value : nil
    }

    private static func set<T>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ element: AudioObjectPropertyElement, _ value: T) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: element)
        var value = value
        _ = withUnsafePointer(to: &value) { AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), $0) }
    }

    static func volume(of device: AudioObjectID) -> Double? {
        volumeElements(device, kAudioDevicePropertyVolumeScalar)
            .compactMap { get(device, kAudioDevicePropertyVolumeScalar, $0, Float32(0)) }.max().map(Double.init)
    }

    static func setVolume(_ volume: Double, of device: AudioObjectID) {
        for element in volumeElements(device, kAudioDevicePropertyVolumeScalar) {
            set(device, kAudioDevicePropertyVolumeScalar, element, Float32(min(max(volume, 0), 1)))
        }
        if volume > 0, isMuted(device) { setMuted(false, of: device) }
    }

    static func isMuted(_ device: AudioObjectID) -> Bool {
        volumeElements(device, kAudioDevicePropertyMute).contains { get(device, kAudioDevicePropertyMute, $0, UInt32(0)) == 1 }
    }

    static func setMuted(_ muted: Bool, of device: AudioObjectID) {
        for element in volumeElements(device, kAudioDevicePropertyMute) { set(device, kAudioDevicePropertyMute, element, UInt32(muted ? 1 : 0)) }
    }

    // Input-only devices (microphones) cannot be outputs: decide by the number of output streams
    static func outputStreamCount(_ device: AudioObjectID) -> Int {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr else { return 0 }
        return Int(size) / MemoryLayout<AudioObjectID>.size
    }
}

// Waiting for macOS to publish the headphones' output and input for a call: each becomes the default as soon as it is there,
// without waiting for the other (headphones whose microphone never shows up still get the call's sound)
struct HeadphonesAudioWait {
    enum Step { case again, done, timedOut }

    static let interval = 0.25
    private(set) var outputSet = false
    private(set) var inputSet = false
    private(set) var tries = 0
    // 20 s
    private static let maxTries = 80

    var seconds: Double { Double(tries) * Self.interval }

    // device: the headphones' output or input, if published; setDefault: makes it the default, false when that failed (tried
    // again at the next step)
    mutating func step(device: (_ input: Bool) -> AudioObjectID?, setDefault: (AudioObjectID, _ input: Bool) -> Bool) -> Step {
        if !outputSet, let output = device(false) { outputSet = setDefault(output, false) }
        if !inputSet, let input = device(true) { inputSet = setDefault(input, true) }
        if outputSet, inputSet { return .done }
        guard tries < Self.maxTries else { return .timedOut }
        tries += 1
        return .again
    }
}

// The variadic BBLog cannot be used from Swift
func BBLogMessage(_ message: String) {
    BBLogLine(message)
}
