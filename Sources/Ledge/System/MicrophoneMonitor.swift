import AudioToolbox
import CoreAudio
import Observation

/// Observes real physical microphone usage (Zoom, Meet, Slack, WeChat calls, etc.) and provides
/// one-click global hardware mute via CoreAudio. Explicitly ignores aggregate/virtual audio taps
/// (including Ledge's own spectrum tap) so the mic indicator never false-triggers.
///
/// Mute covers every microphone that is in use, not just the default input: a call app set to a
/// USB headset must go quiet too, or the island would show "muted" while the other side still hears.
@Observable
final class MicrophoneMonitor {
    private(set) var isActive = false
    /// Every microphone in use is muted (or, with none in use, the default input is).
    private(set) var isMuted = false
    /// The microphones a mute applies to right now, by name.
    private(set) var deviceNames: [String] = []
    /// The one non-built-in microphone a mute applies to (a headset, say), worth naming on the island.
    private(set) var externalDeviceName: String?

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onMuteToggled: ((Bool) -> Void)?

    @ObservationIgnored private var defaultInput = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var watchedInputs: [AudioObjectID] = []
    @ObservationIgnored private var activeInputs: [AudioObjectID] = []
    @ObservationIgnored private var systemListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    @ObservationIgnored private var inputListeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    /// Devices Ledge itself muted (by UID), kept across launches so a mute never outlives Ledge unnoticed.
    @ObservationIgnored private var mutedByLedge: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Pref.micMutedByLedge) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Pref.micMutedByLedge) }
    }

    /// Input gain to restore on devices without a mute switch, which Ledge silences by turning them down.
    @ObservationIgnored private var gainsBeforeMute: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: Pref.micGainsBeforeMute) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Pref.micGainsBeforeMute) }
    }

    func start() {
        guard systemListeners.isEmpty else { return }
        addSystemListener(kAudioHardwarePropertyDefaultInputDevice) { [weak self] in
            self?.rebuildInputListeners()
        }
        addSystemListener(kAudioHardwarePropertyDevices) { [weak self] in
            self?.rebuildInputListeners()
        }
        rebuildInputListeners()
        // Ledge quit (or crashed) while it had a microphone muted and nothing is using one now.
        releaseIdleMute()
    }

    func stop() {
        releaseIdleMute()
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
        var targets = activeInputs
        if defaultInput != kAudioObjectUnknown, !targets.contains(defaultInput) { targets.append(defaultInput) }
        guard !targets.isEmpty else { return }
        for device in targets { apply(muted, to: device) }
        let prevMuted = isMuted
        readState()
        if isMuted != prevMuted {
            onMuteToggled?(isMuted)
            onChange?()
        }
    }

    /// Undoes Ledge's own mute while no app is using a microphone. During a call the mute stays:
    /// suddenly going live would be worse than staying quiet.
    private func releaseIdleMute() {
        let owned = mutedByLedge
        guard !owned.isEmpty else { return }
        readState()
        guard !isActive else { return }
        var devices = Self.realMicrophoneDevices()
        let current = Self.defaultInputDevice()
        if current != kAudioObjectUnknown, !devices.contains(current) { devices.append(current) }
        for device in devices where owned.contains(Self.string(kAudioDevicePropertyDeviceUID, of: device)) {
            apply(false, to: device)
        }
        mutedByLedge = []
        refresh()
    }

    private func apply(_ muted: Bool, to device: AudioObjectID) {
        let uid = Self.string(kAudioDevicePropertyDeviceUID, of: device)
        // Muted before Ledge touched it: that mute is the user's, and Ledge must never lift it.
        let alreadyMuted = muted && Self.isMuted(device)
        var muteAddr = Self.address(kAudioDevicePropertyMute)
        var volAddr = Self.address(kAudioDevicePropertyVolumeScalar)
        if Self.isSettable(device, &muteAddr) {
            var value: UInt32 = muted ? 1 : 0
            AudioObjectSetPropertyData(device, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        } else if Self.isSettable(device, &volAddr) {
            var gains = gainsBeforeMute
            var gain: Float32
            if muted {
                if let current = Self.gain(of: device), current > 0.02 { gains[uid] = Double(current) }
                gain = 0
            } else {
                gain = Float32(gains.removeValue(forKey: uid) ?? 0.8)
            }
            gainsBeforeMute = gains
            AudioObjectSetPropertyData(device, &volAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &gain)
        } else {
            return
        }
        guard !uid.isEmpty else { return }
        if !muted {
            mutedByLedge.remove(uid)
        } else if !alreadyMuted {
            mutedByLedge.insert(uid)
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
        watchedInputs = Self.realMicrophoneDevices()

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }

        var devices = watchedInputs
        if defaultInput != kAudioObjectUnknown, !devices.contains(defaultInput) { devices.append(defaultInput) }
        for id in devices {
            for address in [
                Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal),
                Self.address(kAudioDevicePropertyMute),
                Self.address(kAudioDevicePropertyVolumeScalar),
            ] {
                var address = address
                guard AudioObjectHasProperty(id, &address) else { continue }
                AudioObjectAddPropertyListenerBlock(id, &address, .main, block)
                inputListeners.append((id, address, block))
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
        activeInputs = watchedInputs.filter(Self.isRunning)
        isActive = !activeInputs.isEmpty
        let targets = isActive ? activeInputs : (defaultInput != kAudioObjectUnknown ? [defaultInput] : [])
        isMuted = !targets.isEmpty && targets.allSatisfy(Self.isMuted)
        let names = targets.map { Self.string(kAudioObjectPropertyName, of: $0) }.filter { !$0.isEmpty }
        if names != deviceNames { deviceNames = names }
        let external = targets.count == 1 && !Self.isBuiltIn(targets[0]) ? names.first : nil
        if external != externalDeviceName { externalDeviceName = external }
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

    private static func isBuiltIn(_ device: AudioObjectID) -> Bool {
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = address(kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal)
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &transport) == noErr
            && transport == kAudioDeviceTransportTypeBuiltIn
    }

    private static func isRunning(_ device: AudioObjectID) -> Bool {
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = address(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
        return AudioObjectHasProperty(device, &addr)
            && AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &running) == noErr
            && running != 0
    }

    /// Muted by its switch, or turned all the way down when it has none.
    private static func isMuted(_ device: AudioObjectID) -> Bool {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var muteAddr = address(kAudioDevicePropertyMute)
        if AudioObjectHasProperty(device, &muteAddr),
           AudioObjectGetPropertyData(device, &muteAddr, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        return gain(of: device).map { $0 < 0.005 } ?? false
    }

    private static func gain(of device: AudioObjectID) -> Float32? {
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = address(kAudioDevicePropertyVolumeScalar)
        guard AudioObjectHasProperty(device, &addr),
              AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value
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
