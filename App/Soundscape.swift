import AVFoundation
import CoreHaptics
import UIKit

/// All control work lives on the main actor. The audio thread reads immutable PCM
/// loops, with no Swift locks, allocation, or calls into ARKit in a render block.
@MainActor
final class Soundscape: NSObject {
    private let engine = AVAudioEngine()
    private let room = AVAudioEnvironmentNode()
    private let voices = [AVAudioPlayerNode(), AVAudioPlayerNode()]
    private let chimes = (0..<3).map { _ in AVAudioPlayerNode() }
    private var chimeIndex = 0
    private var accent: Task<Void, Never>?
    private var lastContact = -Double.infinity
    private var active = 0
    var volume: Float = 0.8 {
        didSet {
            if attached { engine.mainMixerNode.outputVolume = gain }
        }
    }
    private var gain: Float { volume.isFinite ? min(max(0, volume), 1) : 0 }
    var hapticsEnabled = true {
        didSet {
            if !hapticsEnabled, oldValue {
                haptics?.stop(completionHandler: nil)
                hapticPlayer = nil
                haptics = nil
                touchStatus = "off"
            }
        }
    }
    private var currentWorld: Int?
    private var selected = 0
    private var outside = false
    private var enabled = false
    private var attached = false
    private var changing: Task<Void, Never>?
    private var synthesis: Task<[Float], Never>?
    private var haptics: CHHapticEngine?
    private var hapticPlayer: CHHapticPatternPlayer?
    private var audioStatus = "idle"
    private var touchStatus = "idle"
    var diagnostics: String { "Audio \(audioStatus) · Haptics \(touchStatus)" }

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(interrupted(_:)),
                           name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(configurationChanged),
                           name: .AVAudioEngineConfigurationChange, object: engine)
    }

    @objc private nonisolated func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        Task { @MainActor [weak self] in
            guard let self, self.enabled else { return }
            if type == .began {
                self.silence()
                self.audioStatus = "interrupted"
            } else if AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) {
                self.update(enabled: true, world: self.selected, outward: self.outside)
            }
        }
    }

    @objc private nonisolated func configurationChanged() {
        Task { @MainActor [weak self] in
            guard let self, self.enabled, !self.engine.isRunning,
                  self.audioStatus == "running" else { return }
            self.silence()
            self.update(enabled: true, world: self.selected, outward: self.outside)
        }
    }

    func update(enabled: Bool, world: Int, outward: Bool) {
        self.enabled = enabled
        selected = (0..<5).contains(world) ? world : 0
        outside = outward
        guard enabled else { silence(); return }
        do {
            if !engine.isRunning {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.ambient, mode: .default)
                try session.setActive(true)
                let hardware = engine.outputNode.inputFormat(forBus: 0)
                guard hardware.channelCount > 0, hardware.sampleRate > 0,
                      let stereo = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2),
                      let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)
                else { audioStatus = "no output"; return }
                if !attached {
                    engine.attach(room)
                    engine.connect(room, to: engine.mainMixerNode, format: stereo)
                    room.reverbParameters.enable = true
                    room.reverbParameters.loadFactoryReverbPreset(.largeHall)
                    room.distanceAttenuationParameters.rolloffFactor = 0.55
                    for voice in voices + chimes {
                        engine.attach(voice)
                        engine.connect(voice, to: room, format: format)
                        voice.renderingAlgorithm = .HRTF
                        voice.position = AVAudio3DPoint(x: 0, y: 0, z: -1)
                    }
                    attached = true
                }
                engine.mainMixerNode.outputVolume = gain
                try engine.start()
                audioStatus = "running"
            }
            for voice in voices + chimes {
                voice.reverbBlend = outside ? 0.2 : 0.38
                if !outside { voice.position = AVAudio3DPoint(x: 0, y: 0, z: -1) }
            }
            transition(to: selected)
        } catch {
            silence()
            audioStatus = "error \((error as NSError).code)"
        }
    }

    /// Three overlapping, spatially anchored tails. A rapid stream of garden
    /// touches is articulated as notes, never one player per display frame.
    func interact(world: Int, secret: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard secret || now - lastContact >= 0.12 else { return }
        lastContact = now
        pulse(transfer: secret)
        guard enabled, attached, gain > 0, engine.isRunning else { return }
        let index = chimeIndex
        chimeIndex = (chimeIndex + 1) % chimes.count
        accent?.cancel()
        accent = Task { [weak self] in
            let data = await Task.detached(priority: .userInitiated) {
                Self.note(world, secret: secret, step: index)
            }.value
            guard !Task.isCancelled, let self, self.engine.isRunning,
                  self.enabled, !data.isEmpty else { return }
            let voice = self.chimes[index]
            let count = AVAudioFrameCount(data.count)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: voice.outputFormat(forBus: 0),
                                                frameCapacity: count),
                  let channel = buffer.floatChannelData?[0] else { return }
            buffer.frameLength = count
            data.withUnsafeBufferPointer { samples in
                if let base = samples.baseAddress { channel.update(from: base, count: samples.count) }
            }
            voice.stop()
            voice.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
            voice.play()
        }
    }

    private func transition(to world: Int) {
        changing?.cancel()
        synthesis?.cancel()
        let build = currentWorld != world
        if build {
            synthesis = Task.detached(priority: .utility) { Self.compose(world) }
        }
        changing = Task { [weak self, synthesis] in
            if build {
                guard let data = await synthesis?.value, !data.isEmpty, !Task.isCancelled,
                      let self, self.engine.isRunning else { return }
                let next = 1 - self.active
                let voice = self.voices[next]
                let count = AVAudioFrameCount(data.count)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: voice.outputFormat(forBus: 0),
                                                    frameCapacity: count),
                      let channel = buffer.floatChannelData?[0] else {
                    self.audioStatus = "PCM unavailable"
                    return
                }
                buffer.frameLength = count
                data.withUnsafeBufferPointer { samples in
                    if let base = samples.baseAddress { channel.update(from: base, count: samples.count) }
                }
                self.synthesis = nil
                voice.stop()
                voice.volume = 0
                voice.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
                voice.play()
                self.currentWorld = world
                self.active = next
            }
            guard let self else { return }
            let incoming = self.voices[self.active]
            let outgoing = self.voices[1 - self.active]
            let start = incoming.volume, tail = outgoing.volume
            for i in 1...48 {
                guard !Task.isCancelled else { return }
                let amount = Float(i) / 48
                incoming.volume = start + (0.84 - start) * sin(amount * .pi / 2)
                outgoing.volume = tail * max(0, cos(amount * .pi / 2))
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            if !Task.isCancelled { outgoing.stop() }
        }
    }

    /// The engine's listener faces -Z. Use metres in the camera basis.
    func locate(_ position: SIMD3<Float>) {
        guard enabled, attached, position.x.isFinite, position.y.isFinite, position.z.isFinite else { return }
        let point = AVAudio3DPoint(x: position.x, y: position.y, z: position.z)
        for voice in voices + chimes { voice.position = point }
    }

    func stop() {
        enabled = false
        silence()
        haptics?.stop(completionHandler: nil)
        hapticPlayer = nil
        haptics = nil
    }

    private func silence() {
        accent?.cancel()
        accent = nil
        changing?.cancel()
        synthesis?.cancel()
        synthesis = nil
        changing = nil
        if attached {
            voices.forEach { $0.stop(); $0.volume = 0 }
            chimes.forEach { $0.stop() }
            engine.stop()
        }
        currentWorld = nil
        audioStatus = "idle"
    }

    func pulse(transfer: Bool) {
        guard hapticsEnabled else { return }
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            touchStatus = "unsupported"
            return
        }
        do {
            if haptics == nil {
                let driver = try CHHapticEngine()
                driver.playsHapticsOnly = true
                driver.isAutoShutdownEnabled = true
                haptics = driver
            }
            guard let driver = haptics else { return }
            try driver.start()
            let contact = CHHapticEvent(eventType: .hapticTransient, parameters: [
                .init(parameterID: .hapticIntensity, value: transfer ? 0.64 : 0.36),
                .init(parameterID: .hapticSharpness, value: transfer ? 0.22 : 0.68)
            ], relativeTime: transfer ? 0.17 : 0)
            let swell = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                .init(parameterID: .hapticIntensity, value: 0.4),
                .init(parameterID: .hapticSharpness, value: 0.1),
                .init(parameterID: .attackTime, value: 0.11),
                .init(parameterID: .releaseTime, value: 0.08)
            ], relativeTime: 0, duration: 0.18)
            let pattern = try CHHapticPattern(events: transfer ? [swell, contact] : [contact], parameters: [])
            hapticPlayer = try driver.makePlayer(with: pattern)
            try hapticPlayer?.start(atTime: CHHapticTimeImmediate)
            touchStatus = "ready"
        } catch {
            haptics = nil
            touchStatus = "fallback \((error as NSError).code)"
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }

    /// Quantize every carrier and modulator to whole cycles over the loop.
    /// Long beating partials form the bed. Offset high partials bloom like bells.
    nonisolated static func compose(_ world: Int) -> [Float] {
        let chords: [[Double]] = [
            [73.42, 110, 146.83, 220.18, 293.66, 440, 659.25, 880, 1318.5],
            [65.41, 130.81, 196, 246.94, 293.66, 392, 493.88, 587.33, 987.77],
            [43.65, 65.41, 87.31, 87.54, 130.81, 174.61, 207.65, 261.63, 523.25],
            [92.5, 138.59, 185.00, 277.18, 369.99, 554.37, 932.33, 1479.98, 2217.46],
            [82.41, 123.47, 164.81, 246.94, 329.63, 415.30, 493.88, 739.99, 830.61]
        ]
        guard chords.indices.contains(world) else { return [] }
        let seconds = 24
        let count = 48_000 * seconds
        var output = [Float](repeating: 0, count: count)
        let weights = [0.086, 0.069, 0.061, 0.04, 0.035, 0.025, 0.016, 0.012, 0.007]
        for (i, pitch) in chords[world].enumerated() {
            let cycles = (pitch * Double(seconds)).rounded()
            let offset = Double(i) * 2.39996
            let rate = Double(1 + (i + world) % 4)
            for n in 0..<count {
                if n & 16383 == 0 && Task.isCancelled { return [] }
                let phase = 2 * Double.pi * Double(n) / Double(count)
                let breath = 0.5 + 0.5 * sin(rate * phase + offset)
                let peak = breath * breath * breath
                let volume = i < 4 ? 0.56 + 0.44 * breath : peak * peak
                let drift = 0.65 * sin(phase * Double(i + 2) - offset)
                output[n] += Float(weights[i] * volume * sin(cycles * phase + drift + offset))
            }
        }
        return output
    }

    /// A short, damped motif tuned to each ambient chord. Rare actions
    /// unfold a three-note arpeggio with a longer decay and a brighter attack.
    nonisolated static func note(_ world: Int, secret: Bool, step: Int) -> [Float] {
        let roots = [293.66, 196.0, 87.31, 554.37, 329.63]
        let harmonics = [2.02, 1.5, 2.0, 2.71, 3.0]
        let intervals = [1.0, 1.5, 2.0]
        guard roots.indices.contains(world), intervals.indices.contains(step) else { return [] }
        let count = secret ? 57_600 : 17_280
        var result = [Float](repeating: 0, count: count)
        let release = secret ? 6.0 : 16.0
        for i in 0..<(secret ? 3 : 1) {
            let start = i * 4_320
            let frequency = roots[world] * intervals[secret ? i : step]
            let omega = 2 * Double.pi * frequency
            let duration = Double(count - start) / 48_000
            for n in start..<count {
                let t = Double(n - start) / 48_000
                let gate = min(1, (duration - t) / 0.025)
                let envelope = (1 - exp(-t * 420)) * exp(-release * t) * gate
                let flutter = world == 4 ? 0.25 * sin(t * 36) : 0
                let carrier = sin(omega * t + flutter)
                let overtone = sin(harmonics[world] * omega * t) * exp(-12 * t)
                result[n] += Float(0.108 * envelope * (carrier + 0.31 * overtone))
            }
        }
        return result
    }
}
