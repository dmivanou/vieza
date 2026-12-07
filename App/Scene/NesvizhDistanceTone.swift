import SwiftUI
import simd

struct NesvizhDistanceTone: View {
    let orbit: NesvizhOrbit
    let size: CGSize
    let subjects: [SIMD3<Float>]
    let phase: NesvizhTimeOfDay
    let palace: SIMD3<Float>
    let hall: SIMD3<Float>

    var body: some View {
        let stops = toneStops()
        LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
            .overlay {
                if phase == .night && !SceneAtmosphere.isEnabled {
                    Canvas { context, size in
                        let transform = simd_inverse(orbit.transform)
                        lift(palace, span: 57, transform: transform, in: size, context: context)
                        lift(hall, span: 31, transform: transform, in: size, context: context)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func lift(_ point: SIMD3<Float>, span: Float, transform: simd_float4x4,
                      in size: CGSize, context: GraphicsContext) {
        let radiusPoint = point + orbit.right * span
        guard let center = SceneProjection.point(world: point, worldToCamera: transform,
                                                 horizontalFOV: orbit.horizontalFOV, size: size),
              let edge = SceneProjection.point(world: radiusPoint, worldToCamera: transform,
                                               horizontalFOV: orbit.horizontalFOV, size: size) else { return }
        let radius = abs(edge.x - center.x)
        guard radius > 1 else { return }
        let warm = Color(red: 0.64, green: 0.59, blue: 0.50)
        let falloff = Gradient(stops: [
            .init(color: warm.opacity(0.17), location: 0),
            .init(color: warm.opacity(0.12), location: 0.45),
            .init(color: warm.opacity(0.045), location: 0.80),
            .init(color: .clear, location: 1)
        ])
        let bounds = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        context.fill(Path(ellipseIn: bounds), with: .radialGradient(falloff, center: center, startRadius: 0, endRadius: radius))
    }

    private func toneStops() -> [Gradient.Stop] {
        let verticalSlope = tan(orbit.horizontalFOV * .pi / 360) * Float(size.height / max(1, size.width))
        guard verticalSlope > 0 else { return [
            .init(color: .clear, location: 0), .init(color: .clear, location: 1)
        ] }
        let farthestSubject = subjects.reduce(orbit.distance) { depth, point in
            max(depth, orbit.distance - simd_dot(point - orbit.target, orbit.backward))
        }
        let start = SceneAtmosphere.isEnabled
            ? min(farthestSubject + 60, orbit.distance + 290) : farthestSubject + 95
        let span: Float = SceneAtmosphere.isEnabled ? 660 : 775
        // Project a plane at the scene's upper elevation so foreground roofs
        // remain clear. Perspective sets the gradient on the distant terrain.
        let clearance = max(1, orbit.eye.y - (SceneAtmosphere.isEnabled ? 8 : 45))
        let sine = sin(orbit.pitch)
        let cosine = cos(orbit.pitch)
        let topSlope = sine - verticalSlope * cosine
        let topDepth = topSlope > 0 ? clearance / topSlope : start + span
        let stops: [Gradient.Stop] = [Float(1), 0.75, 0.5, 0.25, 0].compactMap { fraction in
            let depth = start + span * fraction
            let projectedHeight = (sine - clearance / depth) / cosine
            let location = 0.5 - projectedHeight / (2 * verticalSlope)
            guard (0...1).contains(location) else { return nil }
            return .init(color: tone(fraction), location: CGFloat(location))
        }
        return [.init(color: tone((topDepth - start) / span), location: 0)] + stops
            + [.init(color: .clear, location: 1)]
    }

    private func tone(_ input: Float) -> Color {
        let t = Double(min(1, max(0, input)))
        let blend = t * t * (3 - 2 * t)
        switch phase {
        case .day: return Color(red: 0.57, green: 0.65, blue: 0.67).opacity(blend * 0.44)
        case .sunset: return Color(red: 0.43, green: 0.40, blue: 0.49).opacity(blend * 0.35)
        case .night: return Color(red: 0.08, green: 0.105, blue: 0.16).opacity(blend * 0.33)
        }
    }
}
