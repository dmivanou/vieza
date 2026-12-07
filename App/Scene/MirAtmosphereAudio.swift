import AVFoundation
import OSLog
import simd

@MainActor
final class MirAtmosphereAudio {
    private struct Road {
        let start: SIMD2<Float>
        let end: SIMD2<Float>

        func closestPoint(to eye: SIMD2<Float>) -> SIMD2<Float> {
            let direction = end - start
            let fraction = min(1, max(0, simd_dot(eye - start, direction) / simd_length_squared(direction)))
            return start + fraction * direction
        }

        func point(progress: Float, reversed: Bool) -> SIMD2<Float> {
            start + (end - start) * (reversed ? 1 - progress : progress)
        }
    }
    // Road centre lines in east/south metres, sampled from OSM 176922269/602963479, 64776712 and 64765155.
    // The pedestrian lakeside path is excluded.
    private let roads = [
        Road(start: [-280, -74], end: [-235, -42]),
        Road(start: [-222, -33], end: [-164, 10]),
        Road(start: [-468, -219], end: [-442, -262]),
        Road(start: [-442, -262], end: [-416, -305]),
        Road(start: [-416, -305], end: [-391, -348]),
    ]
    private let logger = Logger(subsystem: "by.dima.vieza", category: "Atmosphere")
    private let session = AVAudioSession.sharedInstance()
    private var bed: AVAudioPlayer?
    private var fadingBed: AVAudioPlayer?
    private var shore: AVAudioPlayer?
    private var bedFade: Task<Void, Never>?
    private var car: AVAudioPlayer?
    private var scheduledPass: Task<Void, Never>?
    private var activeRoad: Int?
    private var phase: MirTimeOfDay?
    private var eye = SIMD2<Float>.zero
    private var right = SIMD2<Float>(1, 0)
    private var shoreGain: Float = 0
    private var natureGain: Float = 0.70
    private var configured = false
    private var interrupted = false
    private var sceneCanPlay = false
    private var enabled = false
    private var requestedPhase: MirTimeOfDay = .day
    private let preview: Bool
    var nearTraffic: Bool { activeRoad != nil }

    init(preview: Bool = false) { self.preview = preview }

    func sync(active: Bool, enabled: Bool, phase: MirTimeOfDay, crossfade: Bool = false) {
        sceneCanPlay = active
        self.enabled = enabled
        requestedPhase = phase
        if !enabled { interrupted = false }
        guard active, enabled, !interrupted else {
            stopAudio()
            return
        }
        guard self.phase != phase || bed == nil else { return }
        do {
            if !configured {
                // Ambient follows the physical Silent switch and mixes with other apps.
                try session.setCategory(.ambient)
                try session.setActive(true)
                configured = true
            }
            guard let url = Bundle.main.url(forResource: "Mir-ambience-\(phase.rawValue)", withExtension: "m4a") else {
                return
            }
            let incoming = try AVAudioPlayer(contentsOf: url)
            incoming.numberOfLoops = -1
            incoming.volume = 0
            guard incoming.play() else { return }
            stopFadingBed()
            if crossfade, let outgoing = bed {
                fadingBed = outgoing
                outgoing.setVolume(0, fadeDuration: 0.38)
                bedFade = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(390)) }
                    catch { return }
                    self?.stopFadingBed()
                }
            } else {
                bed?.stop()
            }
            bed = incoming
            self.phase = phase
            incoming.setVolume(natureGain, fadeDuration: 0.38)
            if SceneAtmosphere.isEnabled {
                startShoreIfNeeded()
                updateShore()
            }
            logger.info("bed=\(phase.rawValue, privacy: .public) category=\(self.session.category.rawValue, privacy: .public)")
            schedulePassIfNeeded()
        } catch {
            stopAudio()
            logger.error("audio failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func cameraMoved(eye: SIMD3<Float>, toward target: SIMD3<Float>, allowsTraffic: Bool) {
        self.eye = [eye.x, eye.z]
        let direction = SIMD2(target.x - eye.x, target.z - eye.z)
        let forward = simd_length_squared(direction) > 0.001 ? simd_normalize(direction) : SIMD2<Float>(0, -1)
        self.right = [-forward.y, forward.x]
        var eligible: Int?
        if allowsTraffic, eye.y < 46 {
            var nearestDistance: Float = 52
            for index in roads.indices {
                let offset = roads[index].closestPoint(to: self.eye) - self.eye
                let distance = simd_length(offset)
                if distance < nearestDistance, distance < 14 || simd_dot(offset, forward) > -0.22 * distance {
                    eligible = index
                    nearestDistance = distance
                }
            }
        }
        if SceneAtmosphere.isEnabled {
            let nextShore = SceneAtmosphere.shoreGain(eye: eye, target: target, shore: SceneAtmosphere.mirShore)
            let nextNature = (eligible == nil ? Float(0.70) : 0.56) - 0.17 * nextShore
            if abs(nextShore - shoreGain) > 0.02 || abs(nextNature - natureGain) > 0.02 {
                shoreGain = nextShore
                natureGain = nextNature
                bed?.setVolume(natureGain, fadeDuration: 0.4)
                updateShore()
                if preview {
                    logger.info("shore gain=\(self.shoreGain) nature gain=\(self.natureGain)")
                }
            }
        }
        guard activeRoad != eligible else { return }
        activeRoad = eligible
        cancelPass()
        schedulePassIfNeeded()
        if preview { logger.info("traffic zone=\(eligible.map(String.init) ?? "none", privacy: .public)") }
    }

    func interruption(_ notification: Notification) {
        guard let value = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let kind = AVAudioSession.InterruptionType(rawValue: value) else { return }
        if kind == .began {
            interrupted = true
            stopAudio(deactivate: false)
        } else {
            let options = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            interrupted = !AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
            sync(active: sceneCanPlay, enabled: enabled, phase: requestedPhase)
        }
    }

    private func schedulePassIfNeeded() {
        guard sceneCanPlay, bed != nil, scheduledPass == nil, let activeRoad else { return }
        scheduledPass = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: .seconds(preview ? 1 : Double.random(in: 14...32)))
                try await playPass(on: roads[activeRoad])
            } catch {
                if Task.isCancelled { return }
                logger.error("traffic audio failed: \(error.localizedDescription, privacy: .public)")
            }
            scheduledPass = nil
            schedulePassIfNeeded()
        }
    }

    private func playPass(on road: Road) async throws {
        guard let url = Bundle.main.url(forResource: "Mir-ambience-car", withExtension: "m4a") else { return }
        let player = try AVAudioPlayer(contentsOf: url)
        let reversed = preview ? false : Bool.random()
        spatialMix(player, on: road, reversed: reversed)
        guard player.play() else { return }
        car = player
        logger.info("traffic audio started")
        while player.isPlaying {
            try await Task.sleep(for: .milliseconds(60))
            spatialMix(player, on: road, reversed: reversed)
        }
        car = nil
    }

    private func spatialMix(_ player: AVAudioPlayer, on road: Road, reversed: Bool) {
        let fraction = Float(min(1, player.currentTime / player.duration))
        let offset = road.point(progress: fraction, reversed: reversed) - eye
        let distance = simd_length(offset)
        let proximity = min(1, max(0, (52 - simd_distance(road.closestPoint(to: eye), eye)) / 20))
        player.pan = min(1, max(-1, simd_dot(offset, right) / max(18, distance)))
        let phaseGain: Float = SceneAtmosphere.isEnabled ? (phase == .night ? 0.26 : 0.41) : 0.48
        player.volume = phaseGain * proximity / (1 + (distance / 31) * (distance / 31))
    }

    private func startShoreIfNeeded() {
        guard shore == nil, let url = Bundle.main.url(forResource: "Scene-shore", withExtension: "m4a"),
              let player = try? AVAudioPlayer(contentsOf: url) else { return }
        player.numberOfLoops = -1
        player.volume = 0
        if player.play() { shore = player }
    }

    private func updateShore() {
        shore?.setVolume(shoreGain * (phase == .night ? 0.55 : 0.75), fadeDuration: 0.45)
    }

    private func cancelPass() {
        scheduledPass?.cancel()
        scheduledPass = nil
        car?.stop()
        car = nil
    }

    private func stopAudio(deactivate: Bool = true) {
        cancelPass()
        stopFadingBed()
        if bed != nil { logger.info("bed stopped") }
        bed?.stop()
        bed = nil
        shore?.stop()
        shore = nil
        phase = nil
        if configured, deactivate { try? session.setActive(false) }
        configured = false
    }

    private func stopFadingBed() {
        bedFade?.cancel()
        bedFade = nil
        fadingBed?.stop()
        fadingBed = nil
    }
}
