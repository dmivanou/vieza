import SwiftUI
import UIKit

/// A screen-space atmospheric layer clipped above the projected 3D terrain.
struct MirClouds: View {
    let distance: Float
    let ceiling: CGFloat
    let phase: MirTimeOfDay
    var animates = false

    private static let textures: [UIImage] = [1, 2].compactMap { number in
        Bundle.main.url(forResource: "Mir-cloud-\(number)", withExtension: "png")
            .flatMap { UIImage(contentsOfFile: $0.path) }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !animates)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            let drift = animates ? sin(seconds * 2 * .pi / 390) * 0.06 : 0
            cloudCanvas(drift: drift)
        }
        .colorMultiply(phase == .night ? Color(red: 0.42, green: 0.51, blue: 0.67)
            : phase == .sunset ? Color(red: 1, green: 0.88, blue: 0.80) : .white)
        .opacity(phase == .night ? 0.56 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func cloudCanvas(drift: Double) -> some View {
        Canvas { context, size in
            let sky = min(ceiling - 16, size.height * 0.60)
            let fraction = Double(min(1, max(0, (distance - 650) / 265)))
            let blend = fraction * fraction * (3 - 2 * fraction)
            guard sky > 58, blend > 0, Self.textures.count == 2 else { return }
            let clip = CGRect(x: 0, y: 0, width: size.width, height: sky)
            context.clip(to: Path(clip))

            func draw(_ index: Int, x: CGFloat, y: CGFloat, width: CGFloat, opacity: Double) {
                let texture = Self.textures[index]
                let height = width * texture.size.height / texture.size.width
                let rect = CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
                var layer = context
                layer.opacity = opacity * blend
                layer.draw(Image(uiImage: texture), in: rect)
            }

            let y = SceneAtmosphere.isEnabled ? 2 * sky : size.height
            draw(0, x: size.width * (0.20 + drift), y: y * 0.22, width: size.width * 0.68, opacity: 0.70)
            draw(1, x: size.width * (0.80 + drift * 0.70), y: y * 0.18, width: size.width * 0.55, opacity: 0.55)
            draw(0, x: size.width * (0.87 + drift * 0.82), y: y * 0.29, width: size.width * 0.34, opacity: 0.29)
        }
    }
}
