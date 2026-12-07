import SwiftUI
import simd

struct NesvizhWalkPlanner: View {
    let walk: NesvizhWalk
    let start: (NesvizhWalk.Plan) -> Void
    @State private var selectedPlan = 0

    private var plan: NesvizhWalk.Plan { walk.plans[selectedPlan] }

    var body: some View {
        List {
            Section {
                Label("Около \(plan.approximateMetres) м", systemImage: "figure.walk")
                ForEach(plan.steps, id: \.pointIndex) { step in
                    Label(step.title, systemImage: step.role == .cafe ? "cup.and.saucer" : "mappin")
                }
            } header: {
                Text("Остановки")
            }
            Section("Кафе по пути") {
                ForEach(walk.plans.indices, id: \.self) { index in
                    let variant = walk.plans[index]
                    let cafe = variant.steps.first { $0.role == .cafe }
                    Button {
                        selectedPlan = index
                    } label: {
                        HStack {
                            Text(cafe?.title ?? "Без остановки в кафе")
                            Spacer()
                            if index == selectedPlan {
                                Image(systemName: "checkmark").accessibilityHidden(true)
                            }
                        }
                    }
                    .accessibilityAddTraits(index == selectedPlan ? .isSelected : [])
                    .accessibilityIdentifier("nesvizh.walk.cafe.\(variant.cafeID ?? "none")")
                }
            }
            Section {
                Text("На улицах, где тротуар размечен вместе с дорогой, линия показывает направление. Идите по тротуару и пользуйтесь отмеченными переходами.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Пешая прогулка")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                start(plan)
            } label: {
                Text("Начать прогулку")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(spruce)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.regularMaterial)
            .accessibilityIdentifier("nesvizh.walk.start")
        }
    }
}

struct NesvizhWalkPanel: View {
    let session: NesvizhWalkSession
    let move: (Int) -> Void
    let toggleOverview: () -> Void
    let openPlace: () -> Void
    let finish: () -> Void
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack { exit; Spacer(minLength: 12); overview }
                VStack(alignment: .leading, spacing: 0) { exit; overview }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Шаг \(session.index + 1) из \(session.plan.steps.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(session.step.title)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($headingFocused)
                        .accessibilityIdentifier("nesvizh.walk.step.\(session.index)")
                    Text(session.step.instruction).font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 100)
            .id(session.index)
            Button("О месте", systemImage: "info.circle", action: openPlace)
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .accessibilityIdentifier("nesvizh.walk.place")
            ViewThatFits(in: .horizontal) {
                HStack { previous; next }
                VStack { previous; next }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .onChange(of: session.index) { _, _ in headingFocused = true }
    }

    private var exit: some View {
        Button("К карте", systemImage: "xmark", action: finish)
            .frame(minHeight: 44)
            .accessibilityIdentifier("nesvizh.walk.exit")
    }

    private var overview: some View {
        Button(session.showsOverview ? "К текущему шагу" : "Весь путь",
               systemImage: session.showsOverview ? "viewfinder" : "map", action: toggleOverview)
            .frame(minHeight: 44)
            .accessibilityIdentifier("nesvizh.walk.overview")
    }

    private var previous: some View {
        Button("Назад", systemImage: "chevron.left") { move(session.index - 1) }
            .frame(minHeight: 44)
            .padding(.trailing, 8)
            .disabled(session.index == 0)
            .accessibilityIdentifier("nesvizh.walk.previous")
    }

    private var next: some View {
        Button {
            if session.isLast { finish() } else { move(session.index + 1) }
        } label: {
            Text(session.isLast ? "Завершить" : "Следующий шаг")
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 38)
        }
        .buttonStyle(.borderedProminent)
        .tint(spruce)
        .accessibilityIdentifier(session.isLast ? "nesvizh.walk.finish" : "nesvizh.walk.next")
    }
}
