#if VIEZA_LIDA_QUARTER
import SwiftUI

struct LidaQuarterCatalogue: View {
    let places: [LidaQuarterPlace]
    let openQuarter: () -> Void
    let select: (LidaQuarterPlace) -> Void

    var body: some View {
        Section {
            Button(action: openQuarter) {
                Label("Квартал у замка", systemImage: "building.2.crop.circle")
            }
            .accessibilityIdentifier("lida.quarter.open")
        }
        ForEach(PlaceCategory.allCases) { category in
            let entries = places.filter { $0.category == category }
            if !entries.isEmpty {
                Section(category.title) {
                    ForEach(entries) { place in
                        Button { select(place) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(place.title, systemImage: category.symbol)
                                if let address = place.address {
                                    Text(address).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("lida.quarter.place.\(place.id)")
                    }
                }
            }
        }
    }
}

struct LidaQuarterPlaceCard: View {
    let place: LidaQuarterPlace
    let returnTitle: String
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(place.title, systemImage: place.category.symbol)
                .font(.system(.title3, design: .serif, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("lida.quarter.focus.title")
            if let address = place.address {
                Text(address).font(.subheadline)
            }
            Text(place.accuracy)
                .font(.footnote)
                .accessibilityIdentifier("lida.quarter.focus.accuracy")
            DisclosureGroup("Источники и координаты") {
                VStack(alignment: .leading, spacing: 6) {
                    coordinates(place.coordinate)
                    if let entrance = place.entrance {
                        Text(entrance.title).font(.footnote)
                        coordinates(entrance.coordinate)
                    }
                    ForEach(place.references) { source in
                        Link(source.title, destination: source.url)
                            .font(.footnote)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }
            .font(.subheadline)
            .accessibilityIdentifier("lida.quarter.focus.sources")
            Button(returnTitle, systemImage: "arrow.uturn.backward", action: close)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("lida.quarter.place.back")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ivory, in: .rect(cornerRadius: 18))
    }

    private func coordinates(_ coordinate: Coordinate) -> some View {
        Text("\(coordinate.lat.formatted(.number.precision(.fractionLength(5...7)))) · \(coordinate.lon.formatted(.number.precision(.fractionLength(5...7)))) · WGS84")
            .font(.caption)
    }
}
#endif
