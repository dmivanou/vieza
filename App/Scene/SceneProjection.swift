import CoreGraphics
import simd

/// Uses the same explicit horizontal field of view and camera transform as the renderer.
enum SceneProjection {
    static func point(world: SIMD3<Float>, cameraTransform: float4x4, horizontalFOV: Float, size: CGSize) -> CGPoint? {
        point(world: world, worldToCamera: simd_inverse(cameraTransform), horizontalFOV: horizontalFOV, size: size)
    }

    static func point(world: SIMD3<Float>, worldToCamera: float4x4, horizontalFOV: Float, size: CGSize) -> CGPoint? {
        guard size.width > 0, size.height > 0 else { return nil }
        let position = worldToCamera * SIMD4(world, 1)
        let depth = -position.z
        guard depth > 0.01 else { return nil }
        let focal = Float(size.width) / (2 * tan(horizontalFOV * .pi / 360))
        return CGPoint(x: size.width / 2 + CGFloat(position.x / depth * focal),
                       y: size.height / 2 - CGFloat(position.y / depth * focal))
    }
}
