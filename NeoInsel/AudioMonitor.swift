import Foundation
import CoreAudio
import AudioToolbox

/// Beobachtet eine CoreAudio-Eigenschaft, solange das Objekt lebt.
private final class AudioListener {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock

    init(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ handler: @escaping () -> Void) {
        self.object = object
        self.address = address
        self.block = { _, _ in handler() }
        AudioObjectAddPropertyListenerBlock(object, &self.address, DispatchQueue.main, block)
    }

    deinit {
        AudioObjectRemovePropertyListenerBlock(object, &address, DispatchQueue.main, block)
    }
}

/// Meldet Bluetooth-Kopfhörer, Stummschaltung und ein aktives Mikrofon.
final class AudioMonitor {
    private let model: IslandModel
    private let system = AudioObjectID(kAudioObjectSystemObject)
    private var deviceListeners: [AudioListener] = []
    private var muteListener: AudioListener?
    private var micListener: AudioListener?
    private var volumeListener: AudioListener?
    private var lastVolume: Float32?
    private var quietUntil = Date.distantPast
    private var output = AudioObjectID(kAudioObjectUnknown)
    private var input = AudioObjectID(kAudioObjectUnknown)
    private var isMuted = false

    init(model: IslandModel) {
        self.model = model
        deviceListeners = [
            AudioListener(system, Self.address(kAudioHardwarePropertyDefaultOutputDevice)) { [weak self] in
                self?.outputChanged(announce: true)
            },
            AudioListener(system, Self.address(kAudioHardwarePropertyDefaultInputDevice)) { [weak self] in
                self?.inputChanged()
            },
            AudioListener(system, Self.address(kAudioHardwarePropertyDevices)) { [weak self] in
                self?.updateOutputs()
            }
        ]
        outputChanged(announce: false)
        inputChanged()
        updateOutputs()
    }

    // MARK: Ausgabegeräte

    func selectOutput(_ id: UInt32) {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioObjectID(id)
        let size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectSetPropertyData(system, &address, 0, nil, size, &device)
    }

    private func updateOutputs() {
        let devices = Self.objectList(system, Self.address(kAudioHardwarePropertyDevices))
        let outputs = devices.filter { device in
            var streams = Self.address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &size) == noErr, size > 0 else { return false }
            return number(device, Self.address(kAudioDevicePropertyIsHidden)) != 1
        }.map { AudioOutput(id: $0, name: deviceName($0)) }
        if model.outputs != outputs { model.outputs = outputs }
        if model.currentOutput != output { model.currentOutput = output }
    }

    static func objectList(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var address = address
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &list) == noErr else { return [] }
        return Array(list.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private func outputChanged(announce: Bool) {
        let device = AudioObjectID(number(system, Self.address(kAudioHardwarePropertyDefaultOutputDevice)) ?? 0)
        guard device != output else { return }
        output = device
        updateOutputs()

        let muteAddress = Self.address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)
        isMuted = number(device, muteAddress) == 1
        muteListener = AudioListener(device, muteAddress) { [weak self] in self?.muteChanged() }

        // Beim Gerätewechsel ändert sich die Lautstärke von selbst: kurz nichts melden.
        quietUntil = Date().addingTimeInterval(3)
        lastVolume = volume(device)
        volumeListener = AudioListener(device, Self.volumeAddress) { [weak self] in self?.volumeChanged() }

        let transport = number(device, Self.address(kAudioDevicePropertyTransportType))
        let bluetooth = transport == kAudioDeviceTransportTypeBluetooth
            || transport == kAudioDeviceTransportTypeBluetoothLE
        if announce && bluetooth {
            let name = deviceName(device)
            let icon = name.localizedCaseInsensitiveContains("airpods") ? "airpods" : "headphones"
            model.show(IslandAlert(icon: icon, title: name, detail: "Verbunden", tint: .green))
        }
    }

    private static let volumeAddress = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                               scope: kAudioObjectPropertyScopeOutput)

    private func volumeChanged() {
        guard let value = volume(output) else { return }
        let old = lastVolume ?? value
        lastVolume = value
        guard abs(value - old) > 0.001, Date() > quietUntil else { return }
        let icon = value < 0.01 ? "speaker.slash.fill" : (value < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.3.fill")
        model.show(IslandAlert(icon: icon, title: "Lautstärke", detail: "", tint: .white, level: Double(value)),
                   seconds: 1.5)
    }

    private func volume(_ device: AudioObjectID) -> Float32? {
        var address = Self.volumeAddress
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private func muteChanged() {
        let muted = number(output, Self.address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)) == 1
        guard muted != isMuted else { return }
        isMuted = muted
        model.show(IslandAlert(icon: muted ? "bell.slash.fill" : "bell.fill",
                               title: "Ton", detail: muted ? "Stumm" : "An",
                               tint: muted ? .red : .white), seconds: 2)
    }

    private func inputChanged() {
        let device = AudioObjectID(number(system, Self.address(kAudioHardwarePropertyDefaultInputDevice)) ?? 0)
        guard device != input else { return }
        input = device
        micListener = AudioListener(device, Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)) { [weak self] in
            self?.micChanged()
        }
        micChanged()
    }

    private func micChanged() {
        let active = number(input, Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)) == 1
        if active != model.micInUse { model.micInUse = active }
    }

    // MARK: CoreAudio

    static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func number(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> UInt32? {
        var address = address
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private func deviceName(_ object: AudioObjectID) -> String {
        var address = Self.address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &name)
        guard status == noErr, let text = name?.takeRetainedValue() else { return "Kopfhörer" }
        return text as String
    }
}
