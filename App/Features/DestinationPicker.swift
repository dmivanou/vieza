import SwiftUI

struct DestinationPicker: View {
    enum City: String, CaseIterable, Identifiable {
        case mir, nesvizh
        #if VIEZA_LIDA
        case lida
        #endif
        #if VIEZA_ATLAS_FORTRESS
        case brestFortress
        #endif
        #if VIEZA_ATLAS_MINSK
        case minskTownHall
        #endif

        var id: String { rawValue }

        var markerTitle: String {
            #if VIEZA_ATLAS_FORTRESS
            if self == .brestFortress { return "Брестская\nкрепость" }
            #endif
            #if VIEZA_ATLAS_MINSK
            if self == .minskTownHall { return "Минская\nратуша" }
            #endif
            return title
        }
        var markerLineCount: Int {
            #if VIEZA_ATLAS_FORTRESS
            if self == .brestFortress { return 2 }
            #endif
            #if VIEZA_ATLAS_MINSK
            if self == .minskTownHall { return 2 }
            #endif
            return 1
        }

        var title: String {
            switch self {
            #if VIEZA_ATLAS_FORTRESS
            case .brestFortress: "Брестская крепость"
            #endif
            #if VIEZA_ATLAS_MINSK
            case .minskTownHall: "Минская ратуша"
            #endif
            case .mir: "Мир"
            case .nesvizh: "Несвиж"
            #if VIEZA_LIDA
            case .lida: "Лида"
            #endif
            }
        }

        var detail: String {
            switch self {
            #if VIEZA_ATLAS_FORTRESS
            case .brestFortress: "Цитадель и Холмские ворота"
            #endif
            #if VIEZA_ATLAS_MINSK
            case .minskTownHall: "Площадь Свободы"
            #endif
            case .mir: "Замок и парк"
            case .nesvizh: "Дворец и исторический центр"
            #if VIEZA_LIDA
            case .lida: "Замок, сквер и костёл"
            #endif
            }
        }
        private var previewName: String {
            #if VIEZA_ATLAS_FORTRESS
            if self == .brestFortress { return "Atlas-05-card-brestFortress" }
            #endif
            #if VIEZA_ATLAS_MINSK
            if self == .minskTownHall { return "Atlas-08-card-minskTownHall" }
            #endif
            #if VIEZA_NESVIZH_HORIZON
            if self == .nesvizh { return "Destination-nesvizh.05" }
            #endif
            return "Destination-\(rawValue)"
        }

        var preview: UIImage? {
            Bundle.main.url(forResource: previewName, withExtension: "jpg")
                .flatMap { UIImage(contentsOfFile: $0.path) }
        }
    }

    @State private var selected: City?
    #if VIEZA_ATLAS_PLACES
    @State private var atlasPlace: AtlasDestinationPlace?
    #endif
    #if VIEZA_BELARUS_ATLAS
    @State private var atlas: BelarusAtlas?
    @State private var atlasPose = BelarusAtlasPose()
    @State private var atlasSelection: City?
    @State private var showsList = ProcessInfo.processInfo.arguments.contains("--destination-list")
    #endif

    var body: some View {
        Group {
            switch selected {
            case .mir:
                #if VIEZA_ATLAS_PLACES
                ExploreView(returnToDestinations: returnToDestinations,
                            initialCamera: atlasPlace?.mirViewpoint, initialStoryID: atlasPlace?.mirStoryID)
                #else
                ExploreView(returnToDestinations: returnToDestinations)
                #endif
            case .nesvizh:
                #if VIEZA_ATLAS_PLACES
                NesvizhView(returnToDestinations: returnToDestinations, initialLandmark: atlasPlace?.nesvizhLandmark)
                #else
                NesvizhView(returnToDestinations: returnToDestinations)
                #endif
            #if VIEZA_LIDA
            case .lida:
                #if VIEZA_ATLAS_PLACES
                LidaView(returnToDestinations: returnToDestinations, initialLandmark: atlasPlace?.lidaLandmark)
                #else
                LidaView(returnToDestinations: returnToDestinations)
                #endif
            #endif
            #if VIEZA_ATLAS_FORTRESS
            case .brestFortress:
                BrestFortressView(returnToDestinations: returnToDestinations, initialViewpoint: .init(place: atlasPlace))
            #endif
            #if VIEZA_ATLAS_MINSK
            case .minskTownHall:
                MinskTownHallView(returnToDestinations: returnToDestinations, initialViewpoint: .init(place: atlasPlace))
            #endif
            case nil:
                #if VIEZA_BELARUS_ATLAS
                VStack(spacing: 0) {
                    Picker("Вид каталога", selection: $showsList) {
                        Text("Карта").tag(false).accessibilityIdentifier("destination.mode.map")
                        Text("Список").tag(true).accessibilityIdentifier("destination.mode.list")
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)

                    if showsList {
                        cityList
                    } else {
                        #if VIEZA_ATLAS_PLACES
                        BelarusAtlasView(atlas: $atlas, pose: $atlasPose, selection: $atlasSelection,
                                         showList: { showsList = true }, open: { selected = $0 }, openPlace: openAtlasPlace)
                        #else
                        BelarusAtlasView(atlas: $atlas, pose: $atlasPose, selection: $atlasSelection,
                                         showList: { showsList = true }, open: { selected = $0 })
                        #endif
                    }
                }
                #else
                cityList
                #endif
            }
        }
        .background(ivory.ignoresSafeArea())
        .tint(spruce)
        .preferredColorScheme(.light)
        .statusBarHidden()
    }

    private var cityList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vieža").font(.system(.largeTitle, design: .serif, weight: .bold))
                    #if VIEZA_ATLAS_FORTRESS
                    Text("Выберите направление").font(.subheadline)
                    #else
                    Text("Выберите город").font(.subheadline)
                    #endif
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                ForEach(City.allCases) { city in
                    Button {
                        #if VIEZA_BELARUS_ATLAS
                        atlasSelection = city
                        #endif
                        selected = city
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            if let preview = city.preview {
                                Color.clear
                                    .frame(height: 145)
                                    .overlay {
                                        Image(uiImage: preview).resizable().scaledToFill()
                                            .allowsHitTesting(false)
                                    }
                                    .clipped()
                                    .accessibilityHidden(true)
                            }
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(city.title).font(.system(.title2, design: .serif, weight: .bold))
                                    Text(city.detail).font(.subheadline)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right").accessibilityHidden(true)
                            }
                            .padding(14)
                            .background(.white.opacity(0.54))
                        }
                        .clipShape(.rect(cornerRadius: 18))
                        .contentShape(.rect(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("destination.\(city.rawValue)")
                }
            }
            .frame(maxWidth: 500)
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .foregroundStyle(spruce)
    }

    #if VIEZA_ATLAS_PLACES
    private func openAtlasPlace(_ place: AtlasDestinationPlace) {
        atlasPlace = place
        selected = place.city
    }
    #endif

    private func returnToDestinations() {
        #if VIEZA_ATLAS_PLACES
        atlasPlace = nil
        #endif
        selected = nil
    }
}
