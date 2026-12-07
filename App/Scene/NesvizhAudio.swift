import AVFoundation
import OSLog
import simd

@MainActor
final class NesvizhAudio {
    private struct Loop {
        let node: AVAudioPlayerNode
        let samples: AVAudioPCMBuffer
    }

    private let engine = AVAudioEngine()
    private let session = AVAudioSession.sharedInstance()
    private let logger = Logger(subsystem: "by.dima.vieza", category: "NesvizhAudio")
    private let probe = NesvizhAudioProbe.makeIfRequested()
    private var beds: [NesvizhTimeOfDay: Loop] = [:]
    private let street: Loop
    private let wind: Loop
    private let shore: Loop?
    private let hall: SIMD2<Float>
    private let palace: SIMD2<Float>
    private var phase: NesvizhTimeOfDay = .day
    private var city: Float = 0
    private var proximity: Float = 0
    private var shoreGain: Float = 0
    private var clock: Task<Void, Never>?
    private var active = false
    private var enabled = true
    private var interrupted = false
    private var generation = 0
    private var ticks = 0

    init(anchors: NesvizhAnchors) throws {
        let hall = anchors.roof(of: .townHall) ?? [-630, 0, 400]
        let palace = anchors.roof(of: .palace) ?? .zero
        self.hall = [hall.x, hall.z]
        self.palace = [palace.x, palace.z]
        street = try Self.loop("Nesvizh.06.street", in: engine)
        wind = try Self.loop("Nesvizh.06.wind", in: engine)
        shore = SceneAtmosphere.isEnabled ? try Self.loop("Scene-shore", in: engine) : nil
        for phase in NesvizhTimeOfDay.allCases {
            beds[phase] = try Self.loop("Mir-ambience-\(phase.rawValue)", in: engine)
        }
        if let probe {
            engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
                probe.consume(buffer)
            }
        }
    }

    func sync(active: Bool, enabled: Bool, phase: NesvizhTimeOfDay, reason: String) {
        self.active = active
        self.enabled = enabled
        self.phase = phase
        if !enabled { interrupted = false }
        if active, enabled, !interrupted {
            start()
        } else {
            stop(reason: reason)
        }
    }

    func cameraMoved(_ orbit: NesvizhOrbit) {
        let focus = SIMD2(orbit.target.x, orbit.target.z)
        let eye = SIMD2(orbit.eye.x, orbit.eye.z)
        let altitude = max(0, orbit.eye.y)
        let local = smoothstep(25, 360, altitude)
        let position = simd_mix(eye, focus, SIMD2<Float>(repeating: local))
        let separation = simd_distance(position, palace) - simd_distance(position, hall)
        city = smoothstep(-160, 260, separation)
        proximity = 1 - smoothstep(12, 490, altitude)
        if shore != nil {
            shoreGain = SceneAtmosphere.shoreGain(eye: orbit.eye, target: orbit.target, shore: SceneAtmosphere.nesvizhShore)
        }
    }

    func interruption(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            interrupted = true
            stop(reason: "interruption", deactivateSession: false)
        } else {
            let options = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            interrupted = !AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
            sync(active: active, enabled: enabled, phase: phase, reason: "interruption-ended")
        }
    }

    private func start() {
        guard clock == nil else { return }
        do {
            try session.setCategory(.ambient)
            try session.setActive(true)
            engine.prepare()
            try engine.start()
            generation += 1
            for loop in loops {
                loop.node.volume = 0
                loop.node.scheduleBuffer(loop.samples, at: nil, options: .loops)
                loop.node.play()
            }
            ticks = 0
            clock = Task { [weak self] in
                while !Task.isCancelled {
                    self?.updateMix()
                    do { try await Task.sleep(for: .milliseconds(35)) }
                    catch { return }
                }
            }
        } catch {
            engine.stop()
            try? session.setActive(false)
            logger.error("Could not start audio: \(error.localizedDescription, privacy: .public)")
            record("start-failed")
        }
    }

    private func stop(reason: String, deactivateSession: Bool = true) {
        guard clock != nil else { return }
        clock?.cancel()
        clock = nil
        engine.stop()
        for loop in loops {
            loop.node.volume = 0
            loop.node.stop()
        }
        if deactivateSession { try? session.setActive(false) }
        record("stop-\(reason)")
        if let probe {
            let phase = phase, generation = generation, city = city, proximity = proximity
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard self == nil || (self?.generation == generation && self?.clock == nil) else { return }
                probe.record(event: "quiet-\(reason)", phase: phase, generation: generation, engineRunning: false,
                             city: city, proximity: proximity, gains: [:], street: 0, wind: 0)
            }
        }
    }

    private func updateMix() {
        let nature = (0.58 + 0.39 * proximity) * (1 - 0.35 * city * proximity) * (1 - 0.20 * shoreGain)
        let trafficByTime: Float = phase == .day ? 0.73 : phase == .sunset ? 0.50 : 0.20
        let traffic = trafficByTime * city * proximity
        let windByTime: Float = phase == .day ? 0.78 : phase == .sunset ? 0.64 : 0.48
        let breeze = windByTime * (1 - 0.85 * city) * (0.30 + 0.70 * proximity) * (1 - 0.36 * shoreGain)
        for (time, loop) in beds {
            ramp(loop.node, toward: time == phase ? nature : 0)
        }
        ramp(street.node, toward: traffic)
        ramp(wind.node, toward: breeze)
        if let shore {
            ramp(shore.node, toward: shoreGain * (phase == .night ? 0.58 : 0.76))
        }
        if probe != nil {
            ticks += 1
            if ticks.isMultiple(of: 12) { record("mix") }
        }
    }

    private func record(_ event: String) {
        guard let probe else { return }
        let levels = beds.mapValues { $0.node.volume }
        probe.record(event: event, phase: phase, generation: generation, engineRunning: engine.isRunning,
                     city: city, proximity: proximity, gains: levels, street: street.node.volume,
                     wind: wind.node.volume, shore: shore?.node.volume)
    }

    private var loops: [Loop] { Array(beds.values) + [street, wind] + (shore.map { [$0] } ?? []) }

    private func ramp(_ node: AVAudioPlayerNode, toward target: Float) {
        let difference = target - node.volume
        node.volume = abs(difference) < 0.002 ? target : node.volume + difference * 0.17
    }

    private func smoothstep(_ lower: Float, _ upper: Float, _ value: Float) -> Float {
        let t = min(1, max(0, (value - lower) / (upper - lower)))
        return t * t * (3 - 2 * t)
    }

    private static func loop(_ resource: String, in engine: AVAudioEngine) throws -> Loop {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "m4a") else {
            throw ContentFailure(code: "NESVIZH_AUDIO_ASSET")
        }
        let file = try AVAudioFile(forReading: url)
        guard let samples = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                             frameCapacity: AVAudioFrameCount(file.length)) else {
            throw ContentFailure(code: "NESVIZH_AUDIO_FORMAT")
        }
        try file.read(into: samples)
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: samples.format)
        return Loop(node: node, samples: samples)
    }
}
