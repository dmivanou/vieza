import Foundation

enum NesvizhQuarterCamera: String, CaseIterable {
    case front, reverse, approach

    static var reviewEnabled: Bool {
        #if DEBUG && VIEZA_NESVIZH_BASE && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--review-nesvizh-quarter")
        #else
        false
        #endif
    }

    var orbit: NesvizhOrbit {
        switch self {
        case .front, .reverse:
            // Blender nesvizh-11/camera.json, in RealityKit metres (east/up/south).
            let front = NesvizhOrbit(eye: SIMD3(-567, 73, 642), target: SIMD3(-625, 4.5, 537), horizontalFOV: 55)
            return self == .front ? front : Self.rotated(front, by: .pi)
        case .approach:
            // Street-side threshold of Belorusskaya 7, from Blender's entry pose.
            return NesvizhOrbit(eye: SIMD3(-626.973, 4.3, 492.081),
                                target: SIMD3(-642.974, 1.6, 523.052), horizontalFOV: 53)
        }
    }

    func orbit(sweptBy offset: Float) -> NesvizhOrbit {
        Self.rotated(orbit, by: offset)
    }

    func orbit(at azimuth: Float) -> NesvizhOrbit {
        let pose = orbit
        return NesvizhOrbit(target: pose.target, distance: pose.distance, azimuth: azimuth,
                            pitch: pose.pitch, horizontalFOV: pose.horizontalFOV)
    }

    private static func rotated(_ pose: NesvizhOrbit, by offset: Float) -> NesvizhOrbit {
        return NesvizhOrbit(target: pose.target, distance: pose.distance, azimuth: pose.azimuth + offset,
                            pitch: pose.pitch, horizontalFOV: pose.horizontalFOV)
    }
}
