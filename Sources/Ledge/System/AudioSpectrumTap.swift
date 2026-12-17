import Accelerate
import CoreAudio
import Foundation
import Observation
import os

/// Optional real-time system audio FFT spectrum powered by macOS 14.2+ CoreAudio Process Taps
/// (`CATapDescription(stereoGlobalTapButExcludeProcesses: [])`) and Accelerate `vDSP`.
///
/// Uses a 1024-point Hann-windowed FFT with DC offset removal, pink-noise (`1/f`) tilt compensation,
/// and adaptive loudness tracking (AGC) so upbeat mastered tracks breathe expressively without
/// pegging bars at 100%, while quiet intros and silence settle cleanly down to resting dots.
@Observable
final class AudioSpectrumTap {
    nonisolated static let barCount = 6

    /// Six normalized perceptual bands in 0...1, arranged symmetrically around the center
    /// just like Apple's Live Activity waveform.
    private(set) var bands: [CGFloat] = Array(repeating: 0, count: barCount)
    /// True once real audio has flowed from the tap at least once in this session.
    private(set) var isReceivingRealAudio = false
    private(set) var isRunning = false
    private(set) var isConnected = false

    @ObservationIgnored private var tapID = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var ioProcID: AudioDeviceIOProcID?
    @ObservationIgnored private var processor: FFTProcessor?
    @ObservationIgnored private var displayTask: Task<Void, Never>?

    func start() {
        guard !isRunning else { return }

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.name = "Ledge Spectrum Tap"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var newTapID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &newTapID)
        guard tapStatus == noErr, newTapID != kAudioObjectUnknown else { return }

        let tapUID = description.uuid.uuidString
        let aggregateUID = "app.ledge.audiotap.\(UUID().uuidString)"
        let aggregateDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ledge Audio Tap",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: true,
                ]
            ],
        ]

        var newAggregateID = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggregateDesc as CFDictionary, &newAggregateID)
        guard aggStatus == noErr, newAggregateID != kAudioObjectUnknown else {
            AudioHardwareDestroyProcessTap(newTapID)
            return
        }

        let sampleRate = Self.sampleRate(of: newAggregateID)
        let proc = FFTProcessor(sampleRate: sampleRate)
        guard let newIOProcID = proc.attachIOProc(to: newAggregateID) else {
            AudioHardwareDestroyAggregateDevice(newAggregateID)
            AudioHardwareDestroyProcessTap(newTapID)
            return
        }

        guard AudioDeviceStart(newAggregateID, newIOProcID) == noErr else {
            AudioDeviceDestroyIOProcID(newAggregateID, newIOProcID)
            AudioHardwareDestroyAggregateDevice(newAggregateID)
            AudioHardwareDestroyProcessTap(newTapID)
            return
        }

        tapID = newTapID
        aggregateID = newAggregateID
        ioProcID = newIOProcID
        processor = proc
        isRunning = true

        // ~60Hz UI sync for responsive beat tracking.
        displayTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard let self, !Task.isCancelled, let proc = self.processor else { return }
                let snap = proc.snapshot()
                if snap.callbacks > 0, !self.isConnected {
                    self.isConnected = true
                }
                if snap.peak > 0.0008, !self.isReceivingRealAudio {
                    self.isReceivingRealAudio = true
                }
                if self.isReceivingRealAudio {
                    let age = ProcessInfo.processInfo.systemUptime - snap.lastCallbackAt
                    let next = age > 0.14 ? self.bands.map { $0 < 0.02 ? 0 : $0 * 0.72 } : snap.bands
                    // Every assignment redraws every waveform; silence would otherwise do so 60 times a second.
                    if next != self.bands { self.bands = next }
                }
            }
        }
    }

    func stop() {
        displayTask?.cancel()
        displayTask = nil
        if let ioProcID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
        }
        ioProcID = nil
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        processor = nil
        isRunning = false
        isConnected = false
        bands = Array(repeating: 0, count: Self.barCount)
    }

    private static func sampleRate(of device: AudioObjectID) -> Double {
        var rate: Float64 = 48_000
        var size = UInt32(MemoryLayout<Float64>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &rate) == noErr, rate > 8_000 {
            return rate
        }
        return 48_000
    }
}

/// Real-time thread-safe 1024-point FFT analyzer with:
/// - DC offset subtraction (prevents low-end bin 1 from sticking high)
/// - Per-band pink-noise weighting + Apple-style symmetrical band layout
/// - Adaptive loudness ceiling (AGC) so upbeat mastered tracks remain lively & dynamic instead of
///   clipping all bars to 100%, while quiet passages and silence decay cleanly to resting dots.
nonisolated private final class FFTProcessor: @unchecked Sendable {
    struct Snapshot: Sendable {
        var bands: [CGFloat]
        var peak: Float
        var callbacks: UInt64
        var lastCallbackAt: TimeInterval
    }

    private static let size = 1024
    private static let half = 512
    private static let log2n = vDSP_Length(10)
    private static let hopSize = 512
    private static let silenceThreshold: Float = 0.0014

    private let fftSetup: FFTSetup?
    private let binHz: Float
    private let window: [Float]
    private var ring: [Float]
    private var ordered: [Float]
    private var windowed: [Float]
    private var realp: [Float]
    private var imagp: [Float]
    private var mags: [Float]
    private var ringIndex = 0
    private var samplesSinceHop = 0
    private var runningPeak: Float = 0

    // Adaptive Gain Control (AGC) + spectral flux state (all mutated exclusively on the audio thread).
    private var adaptiveCeiling: [Float]
    private var prevRaw: [Float]

    private let state = OSAllocatedUnfairLock(initialState: Snapshot(
        bands: Array(repeating: 0, count: AudioSpectrumTap.barCount),
        peak: 0,
        callbacks: 0,
        lastCallbackAt: 0
    ))

    init(sampleRate: Double) {
        fftSetup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))
        binHz = Float(sampleRate) / Float(Self.size)
        var win = [Float](repeating: 0, count: Self.size)
        vDSP_hann_window(&win, vDSP_Length(Self.size), Int32(vDSP_HANN_NORM))
        window = win
        ring = [Float](repeating: 0, count: Self.size)
        ordered = [Float](repeating: 0, count: Self.size)
        windowed = [Float](repeating: 0, count: Self.size)
        realp = [Float](repeating: 0, count: Self.half)
        imagp = [Float](repeating: 0, count: Self.half)
        mags = [Float](repeating: 0, count: Self.half)
        adaptiveCeiling = [Float](repeating: 0.08, count: AudioSpectrumTap.barCount)
        prevRaw = [Float](repeating: 0, count: AudioSpectrumTap.barCount)
    }

    deinit {
        if let fftSetup { vDSP_destroy_fftsetup(fftSetup) }
    }

    /// Creates the CoreAudio IOProc inside a `nonisolated` context so Swift 6's default MainActor
    /// isolation never inserts a main-queue assertion on CoreAudio's real-time IO thread.
    func attachIOProc(to device: AudioObjectID) -> AudioDeviceIOProcID? {
        var procID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, device, nil) { _, inInputData, _, _, _ in
            self.consume(bufferList: inInputData)
        }
        return status == noErr ? procID : nil
    }

    func consume(bufferList: UnsafePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferList))
        guard let first = abl.first, let raw0 = first.mData, first.mDataByteSize > 0 else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let isNonInterleavedStereo = abl.count >= 2 && first.mNumberChannels == 1 && abl[1].mData != nil
        let channels = max(Int(first.mNumberChannels), 1)
        let floats0 = raw0.assumingMemoryBound(to: Float.self)
        let frameCount = (Int(first.mDataByteSize) / MemoryLayout<Float>.size) / channels

        var localPeak: Float = 0
        if isNonInterleavedStereo, let raw1 = abl[1].mData {
            let floats1 = raw1.assumingMemoryBound(to: Float.self)
            for frame in 0..<frameCount {
                let s = 0.5 * (floats0[frame] + floats1[frame])
                let a = abs(s)
                if a > localPeak { localPeak = a }
                push(sample: s, now: now)
            }
        } else if channels >= 2 {
            for frame in 0..<frameCount {
                let base = frame * channels
                let s = 0.5 * (floats0[base] + floats0[base + 1])
                let a = abs(s)
                if a > localPeak { localPeak = a }
                push(sample: s, now: now)
            }
        } else {
            for frame in 0..<frameCount {
                let s = floats0[frame]
                let a = abs(s)
                if a > localPeak { localPeak = a }
                push(sample: s, now: now)
            }
        }

        let peakCapture = localPeak
        state.withLock { snap in
            snap.callbacks &+= 1
            snap.lastCallbackAt = now
            if peakCapture > snap.peak { snap.peak = peakCapture }
        }
    }

    private func push(sample: Float, now: TimeInterval) {
        let a = abs(sample)
        if a > runningPeak { runningPeak = a }
        ring[ringIndex] = sample
        ringIndex = (ringIndex + 1) % Self.size
        samplesSinceHop += 1
        if samplesSinceHop >= Self.hopSize {
            samplesSinceHop = 0
            computeBands(peak: runningPeak, now: now)
            runningPeak = 0
        }
    }

    private func computeBands(peak: Float, now: TimeInterval) {
        guard peak >= Self.silenceThreshold, let fftSetup else {
            for i in 0..<AudioSpectrumTap.barCount { prevRaw[i] = 0 }
            state.withLock { snap in
                for i in 0..<AudioSpectrumTap.barCount {
                    let decayed = snap.bands[i] * 0.68
                    snap.bands[i] = decayed < 0.02 ? 0 : decayed
                }
                snap.peak = peak
                snap.lastCallbackAt = now
            }
            return
        }

        // Linearize ring buffer oldest -> newest and remove DC offset so low bins never stick high.
        let tail = Self.size - ringIndex
        ordered.withUnsafeMutableBufferPointer { dst in
            ring.withUnsafeBufferPointer { src in
                dst.baseAddress!.update(from: src.baseAddress! + ringIndex, count: tail)
                if ringIndex > 0 {
                    (dst.baseAddress! + tail).update(from: src.baseAddress!, count: ringIndex)
                }
            }
        }
        var mean: Float = 0
        vDSP_meanv(ordered, 1, &mean, vDSP_Length(Self.size))
        var negMean = -mean
        vDSP_vsadd(ordered, 1, &negMean, &ordered, 1, vDSP_Length(Self.size))
        vDSP_vmul(ordered, 1, window, 1, &windowed, 1, vDSP_Length(Self.size))

        realp.withUnsafeMutableBufferPointer { rBuf in
            imagp.withUnsafeMutableBufferPointer { iBuf in
                var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                windowed.withUnsafeBytes { raw in
                    let complexPtr = raw.bindMemory(to: DSPComplex.self).baseAddress!
                    vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(Self.half))
                }
                vDSP_fft_zrip(fftSetup, &split, 1, Self.log2n, FFTDirection(kFFTDirection_Forward))
                vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(Self.half))
            }
        }

        // 6 balanced musical frequency bands (Hz), arranged symmetrically like Apple's waveform:
        // Outer bars get natural silhouette tapering (`heightCap`) so the waveform keeps a clean
        // organic diamond profile and never turns into a flat wall of full bars.
        let specs: [(loHz: Float, hiHz: Float, heightCap: Float)] = [
            (90, 260, 0.76),      // bar 0 (outer left): tight bass punch (skip sub-90Hz rumble)
            (1200, 2600, 0.94),   // bar 1 (mid left): upper vocal clarity
            (320, 820, 1.00),     // bar 2 (center left): core melody & snare body
            (820, 1600, 1.00),    // bar 3 (center right): lead vocal & guitar
            (2600, 5200, 0.94),   // bar 4 (mid right): presence & percussion attack
            (5200, 11000, 0.72),  // bar 5 (outer right): hi-hat & sparkle
        ]

        var next = [CGFloat](repeating: 0, count: AudioSpectrumTap.barCount)
        for (i, spec) in specs.enumerated() {
            let lo = max(2, Int(spec.loHz / binHz))
            let hi = min(Self.half - 1, max(lo + 1, Int(spec.hiHz / binHz)))
            var rmsSum: Float = 0
            for bin in lo..<hi {
                rmsSum += mags[bin]
            }
            let energy = sqrtf(rmsSum / Float(hi - lo)) / Float(Self.size)

            let floorCeil: Float = 0.012
            if energy > adaptiveCeiling[i] {
                adaptiveCeiling[i] = adaptiveCeiling[i] * 0.72 + energy * 0.28
            } else {
                adaptiveCeiling[i] = max(floorCeil, adaptiveCeiling[i] * 0.992 + energy * 0.008)
            }

            let normalized = min(max(energy / (adaptiveCeiling[i] * 1.12), 0), 1)
            let flux = max(0, energy - prevRaw[i]) / max(adaptiveCeiling[i], floorCeil)
            prevRaw[i] = energy

            let combined = min(1, normalized * 0.85 + min(flux * 0.55, 0.30))
            let shaped = combined < 0.07 ? 0 : powf(combined, 1.32) * spec.heightCap
            next[i] = CGFloat(min(max(shaped, 0), 1))
        }

        let computed = next
        state.withLock { snap in
            for i in 0..<AudioSpectrumTap.barCount {
                let target = computed[i]
                let prev = snap.bands[i]
                // Fast rise on beat hits, smooth elastic fall so bars bounce organically like macOS's pill.
                let alpha: CGFloat = target > prev ? 0.62 : 0.28
                let blended = prev + (target - prev) * alpha
                snap.bands[i] = blended < 0.025 ? 0 : blended
            }
            snap.peak = peak
            snap.lastCallbackAt = now
        }
    }

    func snapshot() -> Snapshot {
        state.withLock { $0 }
    }
}
