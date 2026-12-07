import Foundation
import simd

struct SceneData: Decodable {
    struct Point: Decodable {
        let xyz: [Float]
        let latitude: Double
        let longitude: Double
        var position: SIMD3<Float> { .init(xyz[0], xyz[1], xyz[2]) }
    }

    struct Camera: Decodable {
        let eye: [Float]
        let target: [Float]
        let lensMM: Float
        let sensorWidthMM: Float
        let aspect: Float
        var pose: Pose {
            Pose(eye: .init(eye[0], eye[1], eye[2]), target: .init(target[0], target[1], target[2]),
                 horizontal: 2 * atan(sensorWidthMM / (2 * lensMM)), aspect: aspect)
        }
    }

    struct Origin: Decodable {
        let latitude: Double
        let longitude: Double

        private func ecef(_ latitude: Double, _ longitude: Double) -> SIMD3<Double> {
            let p = latitude * .pi / 180
            let l = longitude * .pi / 180
            let (a, e2) = (6_378_137.0, 0.0066943799901413165)
            let n = a / sqrt(1 - e2 * sin(p) * sin(p))
            return .init(n * cos(p) * cos(l), n * cos(p) * sin(l), n * (1 - e2) * sin(p))
        }

        func horizontal(_ point: Point) -> SIMD2<Double> {
            let p = latitude * .pi / 180
            let l = longitude * .pi / 180
            let d = ecef(point.latitude, point.longitude) - ecef(latitude, longitude)
            return .init(simd_dot(d, .init(-sin(l), cos(l), 0)),
                         -simd_dot(d, .init(-sin(p) * cos(l), -sin(p) * sin(l), cos(p))))
        }
    }

    let originWGS84: Origin
    let anchors: [String: Point]
    let cameras: [String: Camera]
}

struct Pose {
    let eye: SIMD3<Float>
    let target: SIMD3<Float>
    let horizontal: Float
    let aspect: Float

    var vertical: Float { 2 * atan(tan(horizontal / 2) / aspect) }

    func coordinates(up: SIMD3<Float> = [0, 1, 0]) -> (right: SIMD3<Float>, up: SIMD3<Float>, back: SIMD3<Float>) {
        let back = normalize(eye - target)
        let right = normalize(cross(up, back))
        return (right, cross(back, right), back)
    }

    func projection(of point: SIMD3<Float>) -> SIMD2<Float>? {
        let basis = coordinates()
        let delta = point - eye
        let depth = -dot(delta, basis.back)
        guard depth > 0 else { return nil }
        let x = dot(delta, basis.right) / (depth * tan(horizontal / 2))
        let y = dot(delta, basis.up) / (depth * tan(vertical / 2))
        return .init((1 + x) / 2, (1 - y) / 2)
    }

    func reflectionMatrix(waterHeight: Float) -> simd_float4x4 {
        let mirrored = Pose(
            eye: [eye.x, 2 * waterHeight - eye.y, eye.z],
            target: [target.x, 2 * waterHeight - target.y, target.z],
            horizontal: horizontal, aspect: aspect
        )
        let (r, u, b) = mirrored.coordinates(up: [0, -1, 0])
        let e = mirrored.eye
        let view = simd_float4x4(rows: [
            .init(r, -dot(r, e)), .init(u, -dot(u, e)), .init(b, -dot(b, e)), [0, 0, 0, 1]
        ])
        let near: Float = 0.08
        let far: Float = 900
        let projection = simd_float4x4(columns: (
            [1 / tan(horizontal / 2), 0, 0, 0], [0, 1 / tan(vertical / 2), 0, 0],
            [0, 0, far / (near - far), -1], [0, 0, far * near / (near - far), 0]
        ))
        return projection * view
    }
}
