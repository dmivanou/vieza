import SwiftUI

@main
struct LidaViewerApp: App {
    var body: some Scene {
        WindowGroup {
            ViewerView()
                .preferredColorScheme(.dark)
        }
    }
}

enum Viewpoint: String, CaseIterable, Identifiable {
    case church = "Church"
    case monument = "GediminasView"
    case gate = "WestApproach"
    case lake = "LakeView"
    case orbit = "Orbit"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .church: "Костёл"
        case .monument: "Гедимин"
        case .gate: "Ворота"
        case .lake: "Озеро"
        case .orbit: "Обзор"
        }
    }
}

struct LaunchOptions {
    let capture: Viewpoint?
    let audit: Bool
    let freeze: Bool
    let reflection: Bool
    let geometryReview: Bool

    init(_ arguments: [String] = ProcessInfo.processInfo.arguments) {
        capture = arguments.firstIndex(of: "--capture").flatMap { index in
            arguments.indices.contains(index + 1) ? Viewpoint(rawValue: arguments[index + 1]) : nil
        }
        audit = arguments.contains("--audit")
        freeze = arguments.contains("--freeze-water")
        reflection = !arguments.contains("--no-reflection")
        geometryReview = capture != nil && arguments.contains("--geometry-review")
    }
}

struct ViewerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewer = ViewerModel()
    @State private var viewpoint = Viewpoint.church
    @State private var marks = true
    @State private var waves = true
    @State private var orbitDegrees: Float = 0
    private let options = LaunchOptions()

    var body: some View {
        VStack(spacing: 16) {
            if options.capture == nil {
                VStack(spacing: 10) {
                    Text("Лида 06").font(.title2.weight(.semibold))
                    HStack(spacing: 10) {
                        ForEach(Viewpoint.allCases) { item in
                            Button(item.title) { viewpoint = item }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                                .tint(viewpoint == item ? .yellow : .white)
                                .accessibilityAddTraits(viewpoint == item ? .isSelected : [])
                        }
                    }
                }
            }
            if let data = viewer.data {
                let selected = options.capture ?? viewpoint
                let pose = selected == .orbit ? overview : data.cameras[selected.rawValue]?.pose ?? overview
                SceneSurface(viewer: viewer, pose: pose, options: options,
                    showMarks: options.audit || (options.capture == nil && marks),
                    animateWater: scenePhase == .active && !options.freeze && !reduceMotion && waves
                        && (selected == .lake || selected == .orbit))
                    .aspectRatio(CGFloat(pose.aspect), contentMode: .fit)
                    .overlay {
                        if viewer.error != nil || !viewer.loaded {
                            ZStack {
                                Color.black.opacity(0.8)
                                if let error = viewer.error { Text(error).font(.footnote).padding() }
                                else { ProgressView("Открывается сцена") }
                            }
                        }
                    }
            } else if let error = viewer.error {
                Text(error).font(.footnote).padding()
            } else {
                ProgressView("Открывается сцена")
            }
            if options.capture == nil {
                if viewpoint == .orbit {
                    VStack {
                        Text("Поворот · \(Int(orbitDegrees))°").font(.caption.monospacedDigit())
                        Slider(value: $orbitDegrees, in: 0...360, step: 1) {
                            Text("Поворот камеры")
                        }
                    }
                    .padding(.horizontal, 24)
                }
                HStack(spacing: 24) {
                    Toggle("Метки", isOn: $marks)
                    Toggle("Рябь", isOn: $waves)
                }
                .font(.footnote)
                .padding(.horizontal, 24)
                if let problem = viewer.waterError {
                    Text(problem).font(.caption).padding(.horizontal)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.black.ignoresSafeArea() }
        .task { viewer.loadData() }
    }

    private var overview: Pose {
        let angle = orbitDegrees * .pi / 180
        let target = SIMD3<Float>(0, 0, -66)
        return Pose(eye: target + [sin(angle) * 395, 285, cos(angle) * 395],
                    target: target, horizontal: .pi / 3, aspect: 1.5)
    }
}
