import AudioToolbox
import CoreAudio
import Observation

/// Observes real physical microphone usage (Zoom, Meet, Slack, WeChat calls, etc.) and provides
/// one-click global hardware mute via CoreAudio. Explicitly ignores aggregate/virtual audio taps
/// (including Ledge's own spectrum tap) so the mic indicator never false-triggers.
@Observable
final class MicrophoneMonitor {
    private(set) var isActive = false
    private(set) var isMuted = false
    private(set) var deviceName = ""

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onMuteToggled: ((Bool) -> Void)?

    @ObservationIgnored private var defaultInput = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var watchedInputs: [AudioObjectID] = []
    @ObservationIgnored private var systemListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var inputListeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var gainBeforeMute: Float32 = 0.8

    func start() {
        guard systemListeners.isEmpty else { return }
        addSystemListener(kAudioHardwarePropertyDefaultInputDevice) { [weak self] in
            self?.rebuildInputListeners()
        }
        addSystemListener(kAudioHardwarePropertyDevices) { [weak self] in
            self?.rebuildInputListeners()
        }
        rebuildInputListeners()
    }

    func stop() {
        clearInputListeners()
        for (var address, block) in systemListeners {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        }
        systemListeners = []
    }

    func toggleMute() {
        setMuted(!isMuted)
    }

    func setMuted(_ muted: Bool) {
        guard defaultInput != kAudioObjectUnknown else { return }
        var muteAddr = Self.address(kAudioDevicePropertyMute)
        if Self.isSettable(defaultInput, &muteAddr) {
            var value: UInt32 = muted ? 1 : 0
            AudioObjectSetPropertyData(defaultInput, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        } else {
            var volAddr = Self.address(kAudioDevicePropertyVolumeScalar)
            if Self.isSettable(defaultInput, &volAddr) {
                if muted {
                    var current: Float32 = 0.8
                    var size = UInt32(MemoryLayout<Float32>.size)
                    if AudioObjectGetPropertyData(defaultInput, &volAddr, 0, nil, &size, &current) == noErr, current > 0.02 {
                        gainBeforeMute = current
                    }
                    var zero: Float32 = 0
                    AudioObjectSetPropertyData(defaultInput, &volAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &zero)
                } else {
                    var restore = max(gainBeforeMute, 0.5)
                    AudioObjectSetPropertyData(defaultInput, &volAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &restore)
                }
            }
        }
        let prevMuted = isMuted
        readState()
        if isMuted != prevMuted {
            onMuteToggled?(isMuted)
            onChange?()
        }
    }

    // MARK: - Listeners

    private func addSystemListener(_ selector: AudioObjectPropertySelector, action: @escaping () -> Void) {
        var address = Self.address(selector, scope: kAudioObjectPropertyScopeGlobal)
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            MainActor.assumeIsolated { action() }
        }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        systemListeners.append((address, block))
    }

    private func rebuildInputListeners() {
        clearInputListeners()
        defaultInput = Self.defaultInputDevice()
        deviceName = defaultInput != kAudioObjectUnknown ? Self.string(kAudioObjectPropertyName, of: defaultInput) : ""
        watchedInputs = Self.realMicrophoneDevices()

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }

        for id in watchedInputs {
            var running = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
            if AudioObjectHasProperty(id, &running) {
                AudioObjectAddPropertyListenerBlock(id, &running, .main, block)
                inputListeners.append((id, running, block))
            }
        }

        if defaultInput != kAudioObjectUnknown {
            var mute = Self.address(kAudioDevicePropertyMute)
            if AudioObjectHasProperty(defaultInput, &mute) {
                AudioObjectAddPropertyListenerBlock(defaultInput, &mute, .main, block)
                inputListeners.append((defaultInput, mute, block))
            }
            var volume = Self.address(kAudioDevicePropertyVolumeScalar)
            if AudioObjectHasProperty(defaultInput, &volume) {
                AudioObjectAddPropertyListenerBlock(defaultInput, &volume, .main, block)
                inputListeners.append((defaultInput, volume, block))
            }
        }

        refresh()
    }

    private func clearInputListeners() {
        for (id, var address, block) in inputListeners {
            AudioObjectRemovePropertyListenerBlock(id, &address, .main, block)
        }
        inputListeners = []
    }

    private func refresh() {
        let before = (isActive, isMuted)
        readState()
        if before != (isActive, isMuted) {
            onChange?()
        }
    }

    private func readState() {
        var active = false
        for id in watchedInputs {
            var running: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var addr = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
            if AudioObjectHasProperty(id, &addr),
               AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &running) == noErr,
               running != 0 {
                active = true
                break
            }
        }
        isActive = active

        guard defaultInput != kAudioObjectUnknown else {
            isMuted = false
            return
        }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var muteAddr = Self.address(kAudioDevicePropertyMute)
        if AudioObjectHasProperty(defaultInput, &muteAddr),
           AudioObjectGetPropertyData(defaultInput, &muteAddr, 0, nil, &size, &muted) == noErr {
            isMuted = muted != 0
            return
        }
        var vol: Float32 = 1
        var volSize = UInt32(MemoryLayout<Float32>.size)
        var volAddr = Self.address(kAudioDevicePropertyVolumeScalar)
        if AudioObjectHasProperty(defaultInput, &volAddr),
           AudioObjectGetPropertyData(defaultInput, &volAddr, 0, nil, &volSize, &vol) == noErr {
            isMuted = vol < 0.005
        } else {
            isMuted = false
        }
    }

    // MARK: - CoreAudio helpers

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeInput
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func isSettable(_ device: AudioObjectID, _ address: inout AudioObjectPropertyAddress) -> Bool {
        guard AudioObjectHasProperty(device, &address) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private static func defaultInputDevice() -> AudioObjectID {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = address(kAudioHardwarePropertyDefaultInputDevice, scope: kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device)
        return device
    }

    /// Only real hardware/Bluetooth/USB microphones — explicitly excludes aggregate devices
    /// (such as Ledge's own CoreAudio Process Tap) and virtual loopback drivers.
    private static func realMicrophoneDevices() -> [AudioObjectID] {
        var addr = address(kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { id in
            // Must have at least one input stream.
            var streams = Self.address(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeInput)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { return false }

            // Exclude hidden devices.
            var hidden: UInt32 = 0
            var hiddenSize = UInt32(MemoryLayout<UInt32>.size)
            var isHidden = Self.address(kAudioDevicePropertyIsHidden, scope: kAudioObjectPropertyScopeGlobal)
            if AudioObjectGetPropertyData(id, &isHidden, 0, nil, &hiddenSize, &hidden) == noErr, hidden != 0 { return false }

            // Exclude aggregate taps (Ledge Audio Tap, macOS ScreenCapture taps) & virtual drivers.
            var transport: UInt32 = 0
            var transportSize = UInt32(MemoryLayout<UInt32>.size)
            var transportAddr = Self.address(kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal)
            if AudioObjectGetPropertyData(id, &transportAddr, 0, nil, &transportSize, &transport) == noErr {
                if transport == kAudioDeviceTransportTypeAggregate || transport == kAudioDeviceTransportTypeVirtual {
                    return false
                }
            }

            // Extra safeguard by UID/name.
            let uid = string(kAudioDevicePropertyDeviceUID, of: id)
            if uid.hasPrefix("app.ledge.") { return false }

            return true
        }
    }

    private static func string(_ selector: AudioObjectPropertySelector, of device: AudioObjectID) -> String {
        var addr = Self.address(selector, scope: kAudioObjectPropertyScopeGlobal)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(device, &addr, 0, nil, &size, $0) }
        return status == noErr ? (value?.takeRetainedValue() as String?) ?? "" : ""
    }
}
