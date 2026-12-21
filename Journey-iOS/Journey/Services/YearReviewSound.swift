// Year in Review sound, synthesized on device; the ambient category respects the silent switch.

import AVFoundation

@MainActor
final class YearReviewSound {
    enum Effect: String, CaseIterable {
        case tick, land, chime, whoosh, shutter, sparkle
    }

    private(set) var isOn = false
    private let engine = AVAudioEngine()
    private let music = AVAudioPlayerNode()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [Effect: AVAudioPCMBuffer] = [:]
    private var musicBuffer: AVAudioPCMBuffer?
    private var isBuilt = false
    private var fadeTask: Task<Void, Never>?
    private let format = AVAudioFormat(standardFormatWithSampleRate: SoundSynth.sampleRate, channels: 1)

    func start() async {
        guard !isOn, let format else { return }
        isOn = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)

        if !isBuilt {
            isBuilt = true
            engine.attach(music)
            engine.connect(music, to: engine.mainMixerNode, format: format)
            for _ in 0..<6 {
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                players.append(player)
            }
            let rendered = await Task.detached(priority: .userInitiated) { SoundSynth.renderAll() }.value
            musicBuffer = makeBuffer(rendered["music"] ?? [], format: format)
            for effect in Effect.allCases {
                buffers[effect] = makeBuffer(rendered[effect.rawValue] ?? [], format: format)
            }
        }
        guard isOn else { return }

        do {
            try engine.start()
        } catch {
            isOn = false
            return
        }
        if let musicBuffer {
            music.volume = 0
            music.scheduleBuffer(musicBuffer, at: nil, options: .loops, completionHandler: nil)
            music.play()
            fadeMusic(to: 0.4, seconds: 1.2)
        }
        for player in players { player.play() }
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        fadeTask?.cancel()
        music.stop()
        for player in players { player.stop() }
        engine.stop()
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.soloAmbient)
    }

    func play(_ effect: Effect, volume: Float = 1, after delay: Double = 0) {
        guard isOn, engine.isRunning, !players.isEmpty, let buffer = buffers[effect] else { return }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.volume = volume
        var when: AVAudioTime?
        if delay > 0, let last = player.lastRenderTime, let now = player.playerTime(forNodeTime: last) {
            when = AVAudioTime(sampleTime: now.sampleTime + AVAudioFramePosition(delay * SoundSynth.sampleRate), atRate: SoundSynth.sampleRate)
        }
        player.scheduleBuffer(buffer, at: when, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    private func fadeMusic(to target: Float, seconds: Double) {
        fadeTask?.cancel()
        let start = music.volume
        fadeTask = Task { @MainActor [music] in
            let steps = 24
            for i in 1...steps {
                try? await Task.sleep(for: .milliseconds(Int(seconds * 1000) / steps))
                if Task.isCancelled { return }
                music.volume = start + (target - start) * Float(i) / Float(steps)
            }
        }
    }

    private func makeBuffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress { channel.update(from: base, count: samples.count) }
        }
        return buffer
    }
}

nonisolated enum SoundSynth {
    static let sampleRate = 44_100.0
    private static let eighth = 60.0 / 78.0 / 2
    private static let stepsPerChord = 16

    // Cmaj9 – Am9 – Fmaj9 – Gsus, in MIDI notes.
    private static let progression: [(bass: Int, pad: [Int], arp: [Int])] = [
        (36, [60, 64, 67, 71, 74], [72, 76, 79, 83, 86, 79]),
        (33, [57, 60, 64, 67, 71], [69, 72, 76, 79, 83, 76]),
        (29, [53, 57, 60, 64, 67], [65, 69, 72, 76, 79, 72]),
        (31, [55, 60, 62, 67, 69], [67, 72, 74, 79, 81, 74]),
    ]
    // nil rests.
    private static let arpPattern: [Int?] = [0, nil, 2, 1, 3, nil, 4, 2, 5, nil, 3, 1, 2, nil, 4, nil]

    static func renderAll() -> [String: [Float]] {
        var sounds: [String: [Float]] = ["music": music()]
        sounds["tick"] = tick()
        sounds["land"] = bells([(79, 0), (86, 0.06)], gain: 0.32, length: 1.8)
        sounds["chime"] = bells([(76, 0)], gain: 0.26, length: 1.6)
        sounds["whoosh"] = whoosh()
        sounds["shutter"] = shutter()
        sounds["sparkle"] = bells([84, 86, 88, 91, 93, 96, 98].enumerated().map { ($0.element, Double($0.offset) * 0.075) }, gain: 0.16, length: 2.4)
        return sounds
    }

    private static func hz(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }

    private static func frames(_ seconds: Double) -> Int { Int(seconds * sampleRate) }

    // Notes ringing past the end wrap to the start, so it loops cleanly.
    private static func music() -> [Float] {
        let chordLength = eighth * Double(stepsPerChord)
        let total = frames(chordLength * Double(progression.count))
        var out = [Float](repeating: 0, count: total)
        var arp = [Float](repeating: 0, count: total)

        // Rotating phasor instead of a sin call per sample.
        func add(into buffer: inout [Float], at start: Double, freq: Double, gain: Double,
                 attack: Double, hold: Double, release: Double, warm: Bool) {
            let w = 2 * Double.pi * freq / sampleRate
            let cw = cos(w)
            let sw = sin(w)
            var sine = 0.0
            var cosine = 1.0
            let first = frames(start)
            let attackFrames = max(1, frames(attack))
            let holdEnd = attackFrames + frames(hold)
            let count = holdEnd + frames(release)
            let decay = exp(-5 / (release * sampleRate))
            var env = 0.0
            for n in 0..<count {
                if n < attackFrames { env = Double(n) / Double(attackFrames) } else if n >= holdEnd { env *= decay }
                let wave = warm ? sine + (3 * sine - 4 * sine * sine * sine) / 9 : sine
                buffer[(first + n) % total] += Float(wave * env * gain)
                let next = sine * cw + cosine * sw
                cosine = cosine * cw - sine * sw
                sine = next
            }
        }

        for (index, chord) in progression.enumerated() {
            let chordStart = Double(index) * chordLength
            for note in chord.pad {
                add(into: &out, at: chordStart, freq: hz(note), gain: 0.04, attack: 1.6, hold: chordLength - 2.2, release: 2.4, warm: true)
            }
            add(into: &out, at: chordStart, freq: hz(chord.bass), gain: 0.1, attack: 0.4, hold: chordLength * 0.45, release: 1.8, warm: true)
            for step in 0..<stepsPerChord {
                guard let pick = arpPattern[step] else { continue }
                let accent = step % 4 == 0 ? 0.015 : 0
                add(into: &arp, at: chordStart + Double(step) * eighth, freq: hz(chord.arp[pick]), gain: 0.05 + accent, attack: 0.006, hold: 0, release: 0.9, warm: false)
            }
        }

        let delay = frames(eighth * 3)
        for _ in 0..<2 {
            for n in 0..<total {
                arp[n] += arp[(n - delay + total) % total] * 0.32
            }
        }
        for n in 0..<total { out[n] += arp[n] }
        return normalized(out, peak: 0.8)
    }

    private static func bells(_ notes: [(Int, Double)], gain: Double, length: Double) -> [Float] {
        var out = [Float](repeating: 0, count: frames(length))
        for (midi, offset) in notes {
            let f = hz(midi)
            let first = frames(offset)
            for n in 0..<(out.count - first) {
                let t = Double(n) / sampleRate
                let body = sin(2 * Double.pi * f * t) * exp(-t * 3)
                let shimmer = 0.25 * sin(2 * Double.pi * f * 2.76 * t) * exp(-t * 9)
                out[first + n] += Float((body + shimmer) * gain * min(1, t / 0.005))
            }
        }
        return out
    }

    private static func tick() -> [Float] {
        let count = frames(0.03)
        return (0..<count).map { n in
            let t = Double(n) / sampleRate
            let square: Double = sin(2 * Double.pi * 2400 * t) >= 0 ? 1 : -1
            return Float(square * 0.08 * exp(-t * 160))
        }
    }

    private static func whoosh() -> [Float] {
        let count = frames(0.9)
        var out = [Float](repeating: 0, count: count)
        var low = 0.0
        var generator = SeededNoise(seed: 7)
        for n in 0..<count {
            let t = Double(n) / Double(count)
            let cutoff = 300 * pow(6, t)
            let alpha = 1 - exp(-2 * Double.pi * cutoff / sampleRate)
            low += alpha * (generator.next() - low)
            let env = t < 0.35 ? t / 0.35 : exp(-(t - 0.35) * 6)
            out[n] = Float(low * env * 0.9)
        }
        return out
    }

    private static func shutter() -> [Float] {
        let count = frames(0.16)
        var out = [Float](repeating: 0, count: count)
        var generator = SeededNoise(seed: 11)
        var previous = 0.0
        for n in 0..<count {
            let t = Double(n) / sampleRate
            let noise = generator.next()
            let high = noise - previous
            previous = noise
            let click = exp(-t * 90) + (t > 0.07 ? 0.6 * exp(-(t - 0.07) * 110) : 0)
            out[n] = Float(high * click * 0.25)
        }
        return out
    }

    private static func normalized(_ samples: [Float], peak: Float) -> [Float] {
        let maximum = samples.map(abs).max() ?? 0
        guard maximum > peak else { return samples }
        let scale = peak / maximum
        return samples.map { $0 * scale }
    }
}

nonisolated struct SeededNoise {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53) * 2 - 1
    }
}
