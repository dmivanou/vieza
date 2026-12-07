import SwiftUI

struct WalkTrace: View {
    let points: [CGPoint?]
    let current: Int
    let emphasized: ClosedRange<Int>?

    var body: some View {
        Canvas { context, _ in
            let route = trace(points[...])
            let ink = Color(red: 0.08, green: 0.20, blue: 0.17)
            let amber = Color(red: 1, green: 0.83, blue: 0.39)
            if let emphasized, points.indices.contains(emphasized.upperBound) {
                context.stroke(route, with: .color(ink.opacity(0.8)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                context.stroke(route, with: .color(amber.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                let segment = trace(points[emphasized])
                draw(segment, in: context, ink: ink, amber: amber)
            } else {
                draw(route, in: context, ink: ink, amber: amber)
            }
        }
        .overlay {
            WalkWaypoints(start: points.first ?? nil, end: points.last ?? nil,
                          current: current > 0 && current < points.count - 1 ? points[current] : nil)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func trace(_ points: ArraySlice<CGPoint?>) -> Path {
        Path { path in
            var connected = false
            for point in points {
                guard let point else { connected = false; continue }
                if connected { path.addLine(to: point) } else { path.move(to: point) }
                connected = true
            }
        }
    }

    private func draw(_ route: Path, in context: GraphicsContext, ink: Color, amber: Color) {
        context.stroke(route, with: .color(ink), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
        context.stroke(route, with: .color(amber), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
    }

}

struct WalkWaypoints: View {
    let start: CGPoint?
    let end: CGPoint?
    let current: CGPoint?

    var body: some View {
        if let start { waypoint("parkingsign", at: start) }
        if let end { waypoint("flag.fill", at: end) }
        if let current {
            Circle().fill(.yellow).overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .frame(width: 16, height: 16)
                .position(current)
        }
    }

    private func waypoint(_ symbol: String, at point: CGPoint) -> some View {
        Image(systemName: symbol)
            .font(.caption.bold())
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Color(red: 0.16, green: 0.29, blue: 0.24), in: Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .position(x: point.x, y: point.y - 12)
    }
}

struct VisitCardActions {
    let walk: MirWalk?
    let mapAvailable: Bool
    let startWalk: () -> Void
    let showCafe: (Place) -> Void
}

struct WalkStepsCard: View {
    let walk: MirWalk
    let index: Int
    let changeStep: (Int) -> Void
    let finish: () -> Void
    @AccessibilityFocusState private var stepFocused: Bool

    private var step: MirWalk.Step { walk.steps[index] }
    private var isLast: Bool { index == walk.steps.count - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(walk.followsTerrain ? "Пешая прогулка" : "Пеший подход") · около \(walk.approximateMetres) м")
                .font(.subheadline.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Шаг \(index + 1) из \(walk.steps.count) · \(step.title)")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($stepFocused)
                        .accessibilityIdentifier("walk.step.\(index)")
                    Text(step.instruction)
                    if isLast {
                        Text(walk.destinationNote).font(.footnote).foregroundStyle(.secondary)
                    } else if index == 0 {
                        Text("На пути есть ступени.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.top)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 140)
            .id(index)
            ViewThatFits(in: .horizontal) {
                HStack { previous; advance }
                VStack { previous; advance }
            }
        }
        .padding(16)
        .onChange(of: index) { _, _ in stepFocused = true }
    }

    private var previous: some View {
        Button("Назад", systemImage: "chevron.left") { changeStep(index - 1) }
            .frame(minHeight: 44)
            .disabled(index == 0)
            .accessibilityIdentifier("walk.previous")
    }

    private var advance: some View {
        Button {
            if isLast { finish() } else { changeStep(index + 1) }
        } label: {
            Text(isLast ? (walk.followsTerrain ? "Посещение и кафе" : "Посещение замка") : "Следующий шаг")
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier(isLast ? "walk.arrive" : "walk.next")
    }
}
