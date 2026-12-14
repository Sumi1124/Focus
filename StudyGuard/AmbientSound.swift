import AVFoundation
import Combine
import Foundation

enum AmbientSound: String, CaseIterable, Identifiable {
    case off, rain, brown, white
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Off"
        case .rain: return "Rain"
        case .brown: return "Brown noise"
        case .white: return "White noise"
        }
    }
}

/// Plays generated background sound while a focus round runs. Nothing is bundled or downloaded:
/// every sample is synthesized on the audio thread.
@MainActor
final class AmbientPlayer: ObservableObject {
    @Published var sound: AmbientSound {
        didSet {
            defaults.set(sound.rawValue, forKey: "ambient.sound")
            refresh()
        }
    }
    @Published var volume: Double {
        didSet {
            defaults.set(volume, forKey: "ambient.volume")
            if isPlaying { generator.update(sound: sound, level: Float(volume)) }
        }
    }
    @Published var playDuringBreaks: Bool {
        didSet {
            defaults.set(playDuringBreaks, forKey: "ambient.duringBreaks")
            refresh()
        }
    }
    @Published private(set) var isPlaying = false
    @Published private(set) var failed = false

    private let defaults: UserDefaults
    private let generator = NoiseGenerator()
    private var engine: AVAudioEngine?
    private var stopTask: Task<Void, Never>?
    private var observation: AnyCancellable?
    private weak var model: FocusModel?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sound = AmbientSound(rawValue: defaults.string(forKey: "ambient.sound") ?? "") ?? .off
        volume = min(1, max(0, defaults.object(forKey: "ambient.volume") as? Double ?? 0.5))
        playDuringBreaks = defaults.bool(forKey: "ambient.duringBreaks")
    }

    var statusText: String {
        if failed { return "Sound could not start on this Mac's audio output." }
        if sound == .off { return "Plays generated sound while a focus round runs." }
        if isPlaying { return "\(sound.title) is playing." }
        return playDuringBreaks ? "\(sound.title) starts with the next round or break." : "\(sound.title) starts with the next focus round."
    }

    func attach(to model: FocusModel) {
        guard self.model !== model else { return }
        self.model = model
        observation = model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    private func refresh() {
        guard let model else { return }
        if sound == .off { failed = false }
        let active = model.isRunning && !model.isPaused && (!model.isBreak || playDuringBreaks)
        if sound != .off && active { start() } else { stop() }
    }

    private func start() {
        stopTask?.cancel()
        stopTask = nil
        generator.update(sound: sound, level: Float(volume))
        if engine == nil { engine = makeEngine() }
        guard let engine else {
            failed = true
            return
        }
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                failed = true
                isPlaying = false
                return
            }
        }
        failed = false
        if !isPlaying { isPlaying = true }
    }

    private func stop() {
        guard isPlaying else { return }
        isPlaying = false
        generator.update(sound: sound, level: 0)
        stopTask?.cancel()
        // Let the generator fade out before stopping the engine, so there is no click.
        stopTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self, !self.isPlaying else { return }
            self.engine?.stop()
        }
    }

    private func makeEngine() -> AVAudioEngine? {
        let engine = AVAudioEngine()
        let outputRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let sampleRate = outputRate > 0 ? outputRate : 44_100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return nil }
        generator.sampleRate = Float(sampleRate)
        let source = Self.makeSource(format: format, generator: generator)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.prepare()
        return engine
    }

    nonisolated private static func makeSource(format: AVAudioFormat, generator: NoiseGenerator) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            generator.render(frameCount: Int(frameCount), buffers: UnsafeMutableAudioBufferListPointer(bufferList))
            return noErr
        }
    }
}

/// Generates stereo noise. Settings are read once per buffer under a lock; samples are produced
/// on the audio thread without allocation.
final class NoiseGenerator {
    var sampleRate: Float = 44_100
    private let lock = NSLock()
    private var requestedSound: AmbientSound = .off
    private var requestedLevel: Float = 0
    private var level: Float = 0
    private var seed: UInt32 = 0x9E37_79B9
    private var left = NoiseChannel()
    private var right = NoiseChannel()

    func update(sound: AmbientSound, level: Float) {
        lock.lock()
        requestedSound = sound
        requestedLevel = min(1, max(0, level))
        lock.unlock()
    }

    func render(frameCount: Int, buffers: UnsafeMutableAudioBufferListPointer) {
        lock.lock()
        let sound = requestedSound
        let target = requestedLevel
        lock.unlock()
        let smoothing = 1 / max(1, 0.08 * sampleRate)
        let dropChance = 9 / max(1, sampleRate)
        for frame in 0..<frameCount {
            level += (target - level) * smoothing
            let gain = level * level * 0.6
            let l = sample(sound, channel: &left, dropChance: dropChance) * gain
            let r = sample(sound, channel: &right, dropChance: dropChance) * gain
            for (index, buffer) in buffers.enumerated() {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                data[frame] = max(-1, min(1, index == 0 ? l : r))
            }
        }
    }

    private func nextRandom() -> Float {
        seed ^= seed << 13
        seed ^= seed >> 17
        seed ^= seed << 5
        return Float(seed) / Float(UInt32.max)
    }

    private func sample(_ sound: AmbientSound, channel: inout NoiseChannel, dropChance: Float) -> Float {
        let white = nextRandom() * 2 - 1
        switch sound {
        case .off: return 0
        case .white: return white * 0.3
        case .brown: return channel.brown(white)
        case .rain: return channel.rain(white, chance: nextRandom(), dropChance: dropChance, size: nextRandom())
        }
    }
}

private struct NoiseChannel {
    private var brownState: Float = 0
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
    private var wash: Float = 0
    private var drop: Float = 0
    private var previous: Float = 0

    mutating func brown(_ white: Float) -> Float {
        brownState = (brownState + 0.02 * white) / 1.02
        return brownState * 3
    }

    /// Paul Kellet's pink-noise filter.
    mutating func pink(_ white: Float) -> Float {
        b0 = 0.99886 * b0 + white * 0.0555179
        b1 = 0.99332 * b1 + white * 0.0750759
        b2 = 0.96900 * b2 + white * 0.1538520
        b3 = 0.86650 * b3 + white * 0.3104856
        b4 = 0.55000 * b4 + white * 0.5329522
        b5 = -0.7616 * b5 - white * 0.0168980
        let value = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
        b6 = white * 0.115926
        return value * 0.11
    }

    /// A soft wash of filtered pink noise with short, bright droplets.
    mutating func rain(_ white: Float, chance: Float, dropChance: Float, size: Float) -> Float {
        wash += (pink(white) - wash) * 0.4
        if chance < dropChance { drop = max(drop, 0.2 + size * 0.8) }
        drop *= 0.993
        let bright = white - previous
        previous = white
        return wash * 0.85 + bright * drop * 0.25
    }
}
