import AVFoundation
import Foundation

// Opt-in simulator measurement of the actual main mixing bus.
final class NesvizhAudioProbe: @unchecked Sendable {
    private struct Window {
        var frames = 0
        var samples = 0
        var squares: Double = 0
        var peak: Float = 0
        var clippedSamples = 0
    }

    private struct Entry: Encodable {
        let graph: UUID
        let event: String
        let phase: String
        let generation: Int
        let engineRunning: Bool
        let city, proximity, street, wind: Float
        let shore: Float?
        let gains: [String: Float]
        let frames: Int
        let endFrame: Int
        let sampleRate: Double?
        let rmsDBFS: Double?
        let peak: Float
        let clippedSamples: Int
    }

    private let graph = UUID()
    private let lock = NSLock()
    private var window = Window()
    private var totalFrames = 0
    private var sampleRate: Double?
    private let output: URL
    private let capturePCM: Bool
    private let writeQueue = DispatchQueue(label: "by.dima.vieza.nesvizh-pcm")
    private var recording: AVAudioFile?

    private init(output: URL, capturePCM: Bool) {
        self.output = output
        self.capturePCM = capturePCM
    }

    static func makeIfRequested() -> NesvizhAudioProbe? {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.arguments.contains("--nesvizh-audio-probe"),
              let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return NesvizhAudioProbe(output: directory.appendingPathComponent("nesvizh-audio-probe.jsonl"),
                                capturePCM: ProcessInfo.processInfo.arguments.contains("--nesvizh-audio-pcm"))
        #else
        return nil
        #endif
    }

    func consume(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        var addition = Window()
        addition.frames = Int(buffer.frameLength)
        let stride = buffer.stride
        for channel in 0..<Int(buffer.format.channelCount) {
            let values = channels[channel]
            for frame in 0..<addition.frames {
                let value = abs(values[frame * stride])
                addition.peak = max(addition.peak, value)
                addition.squares += Double(value) * Double(value)
                if value >= 1 { addition.clippedSamples += 1 }
            }
            addition.samples += addition.frames
        }
        let endFrame = lock.withLock {
            window.frames += addition.frames
            window.samples += addition.samples
            window.squares += addition.squares
            window.peak = max(window.peak, addition.peak)
            window.clippedSamples += addition.clippedSamples
            sampleRate = buffer.format.sampleRate
            totalFrames += addition.frames
            return totalFrames
        }
        if capturePCM, Double(endFrame) <= buffer.format.sampleRate * 120 {
            writePCM(buffer)
        }
    }

    @MainActor
    func record(event: String, phase: NesvizhTimeOfDay, generation: Int, engineRunning: Bool,
                city: Float, proximity: Float, gains: [NesvizhTimeOfDay: Float], street: Float, wind: Float,
                shore: Float? = nil) {
        let (captured, endFrame, sampleRate) = lock.withLock {
            let result = window
            window = Window()
            return (result, totalFrames, sampleRate)
        }
        let entry = Entry(graph: graph, event: event, phase: phase.rawValue, generation: generation,
                          engineRunning: engineRunning, city: city, proximity: proximity, street: street, wind: wind,
                          shore: shore,
                          gains: Dictionary(uniqueKeysWithValues: gains.map { ($0.key.rawValue, $0.value) }),
                          frames: captured.frames, endFrame: endFrame, sampleRate: sampleRate,
                          rmsDBFS: captured.squares > 0 ? 10 * log10(captured.squares / Double(captured.samples)) : nil,
                          peak: captured.peak, clippedSamples: captured.clippedSamples)
        guard var line = try? JSONEncoder().encode(entry) else { return }
        line.append(0x0a)
        if !FileManager.default.fileExists(atPath: output.path) {
            FileManager.default.createFile(atPath: output.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: output) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: line)
    }

    private func writePCM(_ buffer: AVAudioPCMBuffer) {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength),
              let source = buffer.floatChannelData, let destination = copy.floatChannelData else { return }
        copy.frameLength = buffer.frameLength
        let interleaved = buffer.format.isInterleaved
        let channels = Int(buffer.format.channelCount)
        for channel in 0..<(interleaved ? 1 : channels) {
            destination[channel].update(from: source[channel],
                                        count: Int(buffer.frameLength) * (interleaved ? channels : 1))
        }
        writeQueue.async { [self] in
            if recording == nil {
                let file = output.deletingLastPathComponent().appendingPathComponent("nesvizh-\(graph).caf")
                recording = try? AVAudioFile(forWriting: file, settings: copy.format.settings,
                                             commonFormat: .pcmFormatFloat32, interleaved: interleaved)
            }
            try? recording?.write(from: copy)
        }
    }
}
