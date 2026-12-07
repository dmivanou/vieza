import simd

enum SceneAtmosphere {
    static var isEnabled: Bool {
        #if VIEZA_SCENE_ATMOSPHERE
        true
        #else
        false
        #endif
    }

    // East/south coordinates in the same metre grid as the scene and its masks.
    static let mirShore: [SIMD2<Float>] = [[-24, 89], [31, 88], [103, 100]]
    static let nesvizhShore: [SIMD2<Float>] = [[-286, 110], [-184, 59], [-53, -46], [75, 64], [148, 109]]

    static func shoreGain(eye: SIMD3<Float>, target: SIMD3<Float>, shore: [SIMD2<Float>]) -> Float {
        let near = 1 - simd_smoothstep(15, 235, max(0, eye.y))
        let listener = simd_mix(SIMD2(eye.x, eye.z), SIMD2(target.x, target.z),
                                SIMD2(repeating: simd_smoothstep(15, 145, eye.y)))
        let distance = shore.map { simd_distance(listener, $0) }.min() ?? .infinity
        return near * (1 - simd_smoothstep(24, 125, distance))
    }
}
