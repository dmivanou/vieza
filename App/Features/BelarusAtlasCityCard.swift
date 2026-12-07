#if VIEZA_ATLAS_MINIATURES
import SwiftUI

struct BelarusAtlasCityCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let city: DestinationPicker.City
    let open: () -> Void
    #if VIEZA_ATLAS_PLACES
    let openPlace: (AtlasDestinationPlace) -> Void
    #endif

    private var subtitle: String {
        switch city {
        #if VIEZA_ATLAS_FORTRESS
        case .brestFortress: "Холмские ворота выходят к мосту через южный рукав Мухавца."
        #endif
        #if VIEZA_ATLAS_MINSK
        case .minskTownHall: "Белая башня с часами возвышается над колонным портиком ратуши на площади Свободы."
        #endif
        case .mir: "Мирский замок окружает двор стенами и пятью башнями."
        case .nesvizh: "В Несвиже сохранилась дворцовая резиденция Радзивиллов."
        case .lida: "Две башни Лидского замка стоят в противоположных углах двора."
        }
    }

    private var openTitle: String {
        switch city {
        #if VIEZA_ATLAS_FORTRESS
        case .brestFortress: "Открыть крепость"
        #endif
        #if VIEZA_ATLAS_MINSK
        case .minskTownHall: "Открыть площадь Свободы"
        #endif
        case .mir: "Открыть Мир"
        case .nesvizh: "Открыть Несвиж"
        case .lida: "Открыть Лиду"
        }
    }

    private var previewDescription: String {
        switch city {
        #if VIEZA_ATLAS_FORTRESS
        case .brestFortress: "Музейный участок Брестской крепости"
        #endif
        #if VIEZA_ATLAS_MINSK
        case .minskTownHall: "Минская ратуша со стороны площади Свободы"
        #endif
        case .mir: "Мирский замок со стороны пруда"
        case .nesvizh: "Парадный двор Несвижского дворца"
        case .lida: "Две башни Лидского замка с восточного берега"
        }
    }

    private var preview: UIImage? {
        #if VIEZA_ATLAS_FORTRESS
        if city == .brestFortress { return city.preview }
        #endif
        #if VIEZA_ATLAS_MINSK
        if city == .minskTownHall { return city.preview }
        #endif
        return Bundle.main.url(forResource: "Atlas-02-card-" + city.rawValue, withExtension: "jpg")
            .flatMap { UIImage(contentsOfFile: $0.path) }
    }

    #if VIEZA_ATLAS_MINSK_CATHEDRAL
    private var cathedralPreview: UIImage? {
        Bundle.main.url(forResource: "Atlas-09-card-minskCathedral", withExtension: "jpg")
            .flatMap { UIImage(contentsOfFile: $0.path) }
    }
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            layout {
                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 112, height: 64)
                        .clipShape(.rect(cornerRadius: 9))
                        .accessibilityLabel(previewDescription)
                        .accessibilityIdentifier("destination.atlas.card.preview." + city.rawValue)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(city.title)
                        .font(.system(.title3, design: .serif, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("destination.atlas.selection")
                    Text(subtitle)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("destination.atlas.card.summary")
                }
            }
            #if VIEZA_ATLAS_PLACES
            VStack(alignment: .leading, spacing: 0) {
                ForEach(AtlasDestinationPlace.allCases.filter { $0.city == city }) { place in
                    Button {
                        openPlace(place)
                    } label: {
                        HStack(spacing: 8) {
                            placeContent(place)
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.up.right")
                                .font(.footnote.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 5)
                        .frame(minHeight: 44)
                        #if VIEZA_ATLAS_MINSK_CATHEDRAL
                        .fixedSize(horizontal: false, vertical: place == .minskCathedral)
                        #endif
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Открывает место на карте города")
                    .accessibilityIdentifier("destination.atlas.place." + place.id)
                    Divider()
                }
            }
            #endif
            Button(action: open) {
                Label(openTitle, systemImage: "arrow.up.right")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(ivory)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(spruce, in: .rect(cornerRadius: 11))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("destination.atlas.open")
        }
        .padding(10)
        .background(.white.opacity(0.48), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("destination.atlas.card." + city.rawValue)
    }

    #if VIEZA_ATLAS_PLACES
    @ViewBuilder
    private func placeContent(_ place: AtlasDestinationPlace) -> some View {
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        if place == .minskCathedral {
            if let cathedralPreview {
                Image(uiImage: cathedralPreview)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 44)
                    .clipShape(.rect(cornerRadius: 6))
                    .padding(.vertical, 4)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(place.title)
                Text("Две башни собора обрамляют фигурный фронтон на площади Свободы.")
                    .font(.caption)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
        } else {
            placeLabel(place)
        }
        #else
        placeLabel(place)
        #endif
    }

    private func placeLabel(_ place: AtlasDestinationPlace) -> some View {
        HStack(spacing: 8) {
            Image(systemName: place.symbol)
                .frame(width: 21)
                .accessibilityHidden(true)
            Text(place.title)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    #endif
}
#endif
