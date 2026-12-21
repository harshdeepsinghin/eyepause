#!/usr/bin/env swift
import Foundation

// Generates the bundled original alert tones in Support/Sounds as 44.1 kHz, 16-bit mono WAV.
// Deterministic and dependency-free: re-run with `swift scripts/make-sounds.swift Support/Sounds`.

let sampleRate = 44_100.0

struct Partial {
    let ratio: Double
    let gain: Double
    let decayScale: Double
}

func midi(_ note: Double) -> Double {
    440.0 * pow(2.0, (note - 69.0) / 12.0)
}

func makeBuffer(_ seconds: Double) -> [Double] {
    [Double](repeating: 0, count: Int(seconds * sampleRate))
}

func addTone(
    _ buffer: inout [Double],
    start: Double = 0,
    frequency: Double,
    amplitude: Double,
    decay: Double,
    attack: Double = 0.004,
    partials: [Partial]
) {
    let startIndex = Int((start * sampleRate).rounded())
    guard startIndex < buffer.count else { return }
    let slowest = partials.map(\.decayScale).max() ?? 1
    let tail = min(buffer.count - startIndex, Int((attack + decay * 7.0 * slowest) * sampleRate))
    guard tail > 0 else { return }

    for i in 0..<tail {
        let t = Double(i) / sampleRate
        let attackEnv: Double
        if attack > 0 {
            let x = min(1.0, t / attack)
            attackEnv = x * x * (3 - 2 * x)
        } else {
            attackEnv = 1
        }
        var value = 0.0
        for partial in partials {
            let component = frequency * partial.ratio
            guard component < sampleRate * 0.47 else { continue }
            let env = exp(-t / max(0.005, decay * partial.decayScale))
            value += sin(2 * .pi * component * t) * partial.gain * env
        }
        buffer[startIndex + i] += amplitude * attackEnv * value
    }
}

func addTone(
    _ buffer: inout [Double],
    start: Double = 0,
    midi note: Double,
    amplitude: Double,
    decay: Double,
    attack: Double = 0.004,
    partials: [Partial]
) {
    addTone(&buffer, start: start, frequency: midi(note), amplitude: amplitude, decay: decay, attack: attack, partials: partials)
}

func addChirp(
    _ buffer: inout [Double],
    start: Double,
    from: Double,
    to: Double,
    amplitude: Double,
    duration: Double,
    attack: Double = 0.0015
) {
    let startIndex = Int((start * sampleRate).rounded())
    guard startIndex < buffer.count else { return }
    let length = min(buffer.count - startIndex, Int(duration * sampleRate))
    guard length > 0 else { return }
    var phase = 0.0
    for i in 0..<length {
        let t = Double(i) / sampleRate
        let progress = Double(i) / Double(length)
        let frequency = from * pow(to / from, progress)
        phase += 2 * .pi * frequency / sampleRate
        let attackEnv = min(1.0, t / attack)
        let decayEnv = exp(-t / (duration * 0.34))
        let fadeOut = min(1.0, Double(length - i) / (0.012 * sampleRate))
        buffer[startIndex + i] += amplitude * attackEnv * decayEnv * fadeOut * sin(phase)
    }
}

func addNoiseClick(_ buffer: inout [Double], start: Double, amplitude: Double, duration: Double, seed: UInt64) {
    let startIndex = Int((start * sampleRate).rounded())
    guard startIndex < buffer.count else { return }
    let length = min(buffer.count - startIndex, Int(duration * sampleRate))
    var state = seed
    var previous = 0.0
    for i in 0..<length {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let white = (Double((state >> 33) & 0x7fff_ffff) / Double(0x7fff_ffff)) * 2 - 1
        // One-pole low-pass to keep the click woody rather than hissy.
        previous = previous * 0.55 + white * 0.45
        let env = exp(-Double(i) / (duration * 0.28 * sampleRate))
        buffer[startIndex + i] += amplitude * env * previous
    }
}

func master(_ input: [Double], peak: Double = 0.82) -> [Double] {
    var samples = input
    let fadeCount = min(samples.count, Int(0.02 * sampleRate))
    for i in 0..<fadeCount {
        let idx = samples.count - 1 - i
        let factor = Double(i) / Double(fadeCount)
        samples[idx] *= factor * factor
    }
    let maxAbs = samples.map(abs).max() ?? 0
    guard maxAbs > 0 else { return samples }
    let gain = peak / maxAbs
    return samples.map { tanh($0 * gain * 1.15) / tanh(1.15) }
}

func writeWAV(_ samples: [Double], to url: URL) throws {
    let dataSize = samples.count * 2
    var data = Data(capacity: 44 + dataSize)

    func appendASCII(_ string: String) {
        data.append(string.data(using: .ascii)!)
    }
    func appendUInt32(_ value: UInt32) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
    func appendUInt16(_ value: UInt16) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    appendASCII("RIFF")
    appendUInt32(UInt32(36 + dataSize))
    appendASCII("WAVE")
    appendASCII("fmt ")
    appendUInt32(16)
    appendUInt16(1) // PCM
    appendUInt16(1) // mono
    appendUInt32(UInt32(sampleRate))
    appendUInt32(UInt32(sampleRate) * 2)
    appendUInt16(2)
    appendUInt16(16)
    appendASCII("data")
    appendUInt32(UInt32(dataSize))

    for sample in samples {
        let clamped = max(-1.0, min(1.0, sample))
        let value = Int16(max(-32767, min(32767, Int((clamped * 32767.0).rounded()))))
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
    try data.write(to: url, options: .atomic)
}

// MARK: - Original tones

let glassish: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.0, gain: 0.28, decayScale: 0.55),
    Partial(ratio: 3.01, gain: 0.12, decayScale: 0.35),
    Partial(ratio: 4.2, gain: 0.05, decayScale: 0.22),
]
let warmBell: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.0, gain: 0.38, decayScale: 0.55),
    Partial(ratio: 2.76, gain: 0.22, decayScale: 0.42),
    Partial(ratio: 4.07, gain: 0.12, decayScale: 0.3),
    Partial(ratio: 5.4, gain: 0.07, decayScale: 0.22),
]
let plucked: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.0, gain: 0.32, decayScale: 0.6),
    Partial(ratio: 3.0, gain: 0.15, decayScale: 0.4),
    Partial(ratio: 4.0, gain: 0.08, decayScale: 0.3),
    Partial(ratio: 5.0, gain: 0.04, decayScale: 0.25),
]
let kalimbaTine: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.02, gain: 0.22, decayScale: 0.5),
    Partial(ratio: 3.05, gain: 0.12, decayScale: 0.35),
    Partial(ratio: 5.4, gain: 0.16, decayScale: 0.22),
]
let marimbaBar: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.0, gain: 0.08, decayScale: 0.6),
    Partial(ratio: 3.95, gain: 0.25, decayScale: 0.4),
]
let musicBoxTine: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.01, gain: 0.2, decayScale: 0.55),
    Partial(ratio: 3.02, gain: 0.07, decayScale: 0.35),
]
let softMallet: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.0, gain: 0.25, decayScale: 0.6),
    Partial(ratio: 3.0, gain: 0.09, decayScale: 0.4),
]
let bowlPartials: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 1.003, gain: 0.55, decayScale: 1.0),
    Partial(ratio: 2.71, gain: 0.32, decayScale: 0.62),
    Partial(ratio: 5.18, gain: 0.14, decayScale: 0.4),
    Partial(ratio: 8.2, gain: 0.06, decayScale: 0.25),
]
let chimePartials: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.0, gain: 0.18, decayScale: 0.5),
    Partial(ratio: 3.01, gain: 0.07, decayScale: 0.3),
]
let trianglePartials: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.51, gain: 0.42, decayScale: 0.7),
    Partial(ratio: 4.16, gain: 0.2, decayScale: 0.45),
    Partial(ratio: 6.3, gain: 0.1, decayScale: 0.3),
]
let softKeys: [Partial] = [
    Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
    Partial(ratio: 2.0, gain: 0.16, decayScale: 0.6),
    Partial(ratio: 3.0, gain: 0.05, decayScale: 0.4),
]

func aurora() -> [Double] {
    var b = makeBuffer(1.65)
    for (index, note) in [74.0, 78.0, 81.0, 86.0].enumerated() {
        addTone(&b, start: Double(index) * 0.11, midi: note, amplitude: 0.5, decay: 0.65, partials: glassish)
    }
    return master(b)
}

func softBellSound() -> [Double] {
    var b = makeBuffer(2.05)
    addTone(&b, midi: 76, amplitude: 0.8, decay: 0.95, partials: warmBell)
    addTone(&b, midi: 64, amplitude: 0.24, decay: 1.15, partials: warmBell)
    return master(b)
}

func harp() -> [Double] {
    var b = makeBuffer(1.9)
    for (index, note) in [72.0, 76.0, 79.0, 84.0].enumerated() {
        addTone(&b, start: Double(index) * 0.11, midi: note, amplitude: 0.55, decay: 0.72, attack: 0.003, partials: plucked)
    }
    return master(b)
}

func kalimba() -> [Double] {
    var b = makeBuffer(1.25)
    addTone(&b, midi: 67, amplitude: 0.68, decay: 0.5, attack: 0.002, partials: kalimbaTine)
    addTone(&b, start: 0.16, midi: 74, amplitude: 0.6, decay: 0.48, attack: 0.002, partials: kalimbaTine)
    addNoiseClick(&b, start: 0, amplitude: 0.05, duration: 0.012, seed: 11)
    return master(b)
}

func marimba() -> [Double] {
    var b = makeBuffer(1.25)
    for (index, note) in [64.0, 67.0, 72.0].enumerated() {
        addTone(&b, start: Double(index) * 0.14, midi: note, amplitude: 0.64, decay: 0.38, attack: 0.003, partials: marimbaBar)
    }
    return master(b)
}

func musicBox() -> [Double] {
    var b = makeBuffer(1.55)
    for (index, note) in [79.0, 84.0, 88.0, 91.0].enumerated() {
        addTone(&b, start: Double(index) * 0.10, midi: note, amplitude: 0.5, decay: 0.48, attack: 0.002, partials: musicBoxTine)
    }
    return master(b)
}

func daybreak() -> [Double] {
    var b = makeBuffer(1.6)
    for (index, note) in [72.0, 76.0, 79.0, 84.0].enumerated() {
        addTone(&b, start: Double(index) * 0.15, midi: note, amplitude: 0.56, decay: 0.55, attack: 0.004, partials: softMallet)
    }
    return master(b)
}

func sunrise() -> [Double] {
    var b = makeBuffer(1.7)
    for (index, note) in [74.0, 76.0, 78.0, 81.0].enumerated() {
        addTone(&b, start: Double(index) * 0.15, midi: note, amplitude: 0.54, decay: 0.62, attack: 0.003, partials: [
            Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
            Partial(ratio: 2.0, gain: 0.32, decayScale: 0.55),
            Partial(ratio: 3.0, gain: 0.14, decayScale: 0.4),
        ])
    }
    return master(b)
}

func singingBowl() -> [Double] {
    var b = makeBuffer(2.55)
    addTone(&b, midi: 60, amplitude: 0.72, decay: 1.1, attack: 0.03, partials: bowlPartials)
    addTone(&b, start: 0.05, midi: 72, amplitude: 0.16, decay: 0.8, attack: 0.03, partials: bowlPartials)
    return master(b)
}

func windChimes() -> [Double] {
    var b = makeBuffer(1.9)
    for (index, note) in [88.0, 90.0, 92.0, 95.0, 97.0].enumerated() {
        let start = [0.0, 0.09, 0.17, 0.27, 0.37][index]
        addTone(&b, start: start, midi: note, amplitude: 0.42, decay: 0.55, attack: 0.002, partials: chimePartials)
    }
    return master(b, peak: 0.78)
}

func triangleSound() -> [Double] {
    var b = makeBuffer(1.8)
    addTone(&b, midi: 83, amplitude: 0.58, decay: 1.05, attack: 0.001, partials: trianglePartials)
    addTone(&b, start: 0.004, midi: 95, amplitude: 0.18, decay: 0.55, attack: 0.001, partials: trianglePartials)
    return master(b, peak: 0.76)
}

func dewdrop() -> [Double] {
    var b = makeBuffer(0.95)
    addChirp(&b, start: 0, from: 620, to: 1350, amplitude: 0.75, duration: 0.16)
    addChirp(&b, start: 0.26, from: 780, to: 1700, amplitude: 0.5, duration: 0.13)
    return master(b)
}

func bubble() -> [Double] {
    var b = makeBuffer(0.9)
    addChirp(&b, start: 0, from: 280, to: 620, amplitude: 0.68, duration: 0.10)
    addChirp(&b, start: 0.16, from: 380, to: 820, amplitude: 0.58, duration: 0.10)
    addChirp(&b, start: 0.33, from: 500, to: 1100, amplitude: 0.52, duration: 0.10)
    addChirp(&b, start: 0.48, from: 640, to: 1300, amplitude: 0.4, duration: 0.08)
    return master(b, peak: 0.78)
}

func rise() -> [Double] {
    var b = makeBuffer(1.0)
    for (index, note) in [62.0, 69.0, 74.0].enumerated() {
        addTone(&b, start: Double(index) * 0.16, midi: note, amplitude: 0.58, decay: 0.42, attack: 0.012, partials: softKeys)
    }
    return master(b)
}

func settle() -> [Double] {
    var b = makeBuffer(1.25)
    addTone(&b, midi: 67, amplitude: 0.6, decay: 0.62, attack: 0.012, partials: softKeys)
    addTone(&b, start: 0.24, midi: 64, amplitude: 0.56, decay: 0.66, attack: 0.012, partials: softKeys)
    return master(b)
}

func woodblock() -> [Double] {
    var b = makeBuffer(0.6)
    let knock: [Partial] = [
        Partial(ratio: 1.0, gain: 1.0, decayScale: 1.0),
        Partial(ratio: 2.3, gain: 0.35, decayScale: 0.5),
        Partial(ratio: 3.9, gain: 0.15, decayScale: 0.3),
    ]
    addTone(&b, frequency: 820, amplitude: 0.76, decay: 0.045, attack: 0.0005, partials: knock)
    addNoiseClick(&b, start: 0, amplitude: 0.22, duration: 0.014, seed: 7)
    addTone(&b, start: 0.14, frequency: 980, amplitude: 0.64, decay: 0.04, attack: 0.0005, partials: knock)
    addNoiseClick(&b, start: 0.14, amplitude: 0.18, duration: 0.012, seed: 23)
    return master(b, peak: 0.8)
}

let tones: [(String, () -> [Double])] = [
    ("Aurora", aurora),
    ("SoftBell", softBellSound),
    ("Harp", harp),
    ("Kalimba", kalimba),
    ("Marimba", marimba),
    ("MusicBox", musicBox),
    ("Daybreak", daybreak),
    ("Sunrise", sunrise),
    ("SingingBowl", singingBowl),
    ("WindChimes", windChimes),
    ("Triangle", triangleSound),
    ("Dewdrop", dewdrop),
    ("Bubble", bubble),
    ("Rise", rise),
    ("Settle", settle),
    ("Woodblock", woodblock),
]

let outputArgument = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Support/Sounds"
let outputDirectory = URL(fileURLWithPath: outputArgument, isDirectory: true)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

for (name, make) in tones {
    let samples = make()
    let url = outputDirectory.appendingPathComponent("\(name).wav")
    try writeWAV(samples, to: url)
    let duration = Double(samples.count) / sampleRate
    print(String(format: "%-12@ %5.2fs  %6d bytes", name as NSString, duration, samples.count * 2 + 44))
}
