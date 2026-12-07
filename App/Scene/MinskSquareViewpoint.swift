#if VIEZA_ATLAS_MINSK
enum MinskSquareViewpoint {
    case square, townHall
    #if VIEZA_ATLAS_MINSK_CATHEDRAL
    case cathedral
    #endif

    init(place: AtlasDestinationPlace?) {
        switch place {
        case .minskTownHall: self = .townHall
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        case .minskCathedral: self = .cathedral
        #endif
        default: self = .square
        }
    }

    var title: String {
        switch self {
        case .square: "Площадь Свободы"
        case .townHall: "Минская ратуша"
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        case .cathedral: "Мариинский собор"
        #endif
        }
    }

    var controlTitle: String {
        switch self {
        case .square: "К площади Свободы"
        case .townHall: "Показать ратушу"
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        case .cathedral: "Мариинский собор"
        #endif
        }
    }

    var controlID: String {
        switch self {
        case .square: "minsk.square.open"
        case .townHall: "minsk.facade.open"
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        case .cathedral: "minsk.cathedral.open"
        #endif
        }
    }

    var titleID: String {
        switch self {
        case .square: "minsk.square.title"
        case .townHall: "minsk.facade.title"
        #if VIEZA_ATLAS_MINSK_CATHEDRAL
        case .cathedral: "minsk.cathedral.title"
        #endif
        }
    }
}
#endif
