#if VIEZA_ATLAS_PLACES
enum AtlasDestinationPlace: String, CaseIterable, Identifiable {
    case mirCastle, mirSquare, nesvizhPalace, nesvizhTownHall, lidaCastle, lidaChurch

    #if VIEZA_ATLAS_FORTRESS
    case kholmGate
    #endif

    #if VIEZA_ATLAS_BAYONET
    case bayonet
    #endif

    #if VIEZA_ATLAS_COURAGE
    case courage
    #endif

    #if VIEZA_ATLAS_MINSK
    case minskTownHall
    #endif

    #if VIEZA_ATLAS_MINSK_CATHEDRAL
    case minskCathedral
    #endif

    var id: String { rawValue }

    var city: DestinationPicker.City {
        switch self {
        #if VIEZA_ATLAS_FORTRESS
        case .kholmGate: .brestFortress
        #endif
        #if VIEZA_ATLAS_BAYONET
        case .bayonet: .brestFortress
        #endif
        #if VIEZA_ATLAS_COURAGE
        case .courage: .brestFortress
        #endif
        #if VIEZA_ATLAS_MINSK
        case .minskTownHall: .minskTownHall
        #endif
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        case .minskCathedral: .minskTownHall
        #endif
        case .mirCastle, .mirSquare: .mir
        case .nesvizhPalace, .nesvizhTownHall: .nesvizh
        case .lidaCastle, .lidaChurch: .lida
        }
    }

    var title: String {
        switch self {
        #if VIEZA_ATLAS_FORTRESS
        case .kholmGate: "Холмские ворота"
        #endif
        #if VIEZA_ATLAS_BAYONET
        case .bayonet: "Штык-обелиск"
        #endif
        #if VIEZA_ATLAS_COURAGE
        case .courage: "Мужество"
        #endif
        #if VIEZA_ATLAS_MINSK
        case .minskTownHall: "Минская ратуша"
        #endif
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        case .minskCathedral: "Мариинский собор"
        #endif
        case .mirCastle: "Мирский замок"
        case .mirSquare: "Площадь 17 Сентября"
        case .nesvizhPalace: "Дворец Радзивиллов"
        case .nesvizhTownHall: "Ратуша"
        case .lidaCastle: LidaLandmark.castle.title
        case .lidaChurch: LidaLandmark.church.title
        }
    }

    var symbol: String {
        switch self {
        #if VIEZA_ATLAS_FORTRESS
        case .kholmGate: "building"
        #endif
        #if VIEZA_ATLAS_BAYONET
        case .bayonet: "triangle"
        #endif
        #if VIEZA_ATLAS_COURAGE
        case .courage: "viewfinder"
        #endif
        #if VIEZA_ATLAS_MINSK
        case .minskTownHall: "building.columns"
        #endif
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        case .minskCathedral: "building.columns"
        #endif
        case .mirCastle, .nesvizhPalace, .lidaCastle: "building.columns"
        case .mirSquare: "square.grid.2x2"
        case .nesvizhTownHall: "clock"
        case .lidaChurch: "building"
        }
    }

    var mirViewpoint: CityViewpoint? {
        switch self {
        case .mirCastle: .castle0
        case .mirSquare: .atlasSquare
        default: nil
        }
    }

    var mirStoryID: String? { self == .mirCastle ? "story.mir.castle" : nil }

    var nesvizhLandmark: NesvizhLandmark? {
        switch self {
        case .nesvizhPalace: .palace
        case .nesvizhTownHall: .townHall
        default: nil
        }
    }

    var lidaLandmark: LidaLandmark? {
        switch self {
        case .lidaCastle: .castle
        case .lidaChurch: .church
        default: nil
        }
    }
}
#endif
