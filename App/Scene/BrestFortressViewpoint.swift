#if VIEZA_ATLAS_FORTRESS
enum BrestFortressViewpoint {
    case overview, gate
    #if VIEZA_ATLAS_BAYONET
    case bayonet
    #endif

    #if VIEZA_ATLAS_COURAGE
    case courage, courageProfile
    #endif

    init(place: AtlasDestinationPlace?) {
        switch place {
        case .kholmGate: self = .gate
        #if VIEZA_ATLAS_BAYONET
        case .bayonet: self = .bayonet
        #endif
        #if VIEZA_ATLAS_COURAGE
        case .courage: self = .courage
        #endif
        default: self = .overview
        }
    }

    var place: AtlasDestinationPlace? {
        switch self {
        case .overview: nil
        case .gate: .kholmGate
        #if VIEZA_ATLAS_BAYONET
        case .bayonet: .bayonet
        #endif
        #if VIEZA_ATLAS_COURAGE
        case .courage, .courageProfile: .courage
        #endif
        }
    }

    var title: String { place?.title ?? "Обзор крепости" }

    var controlID: String {
        switch self {
        case .overview: "brest.fortress.overview"
        case .gate: "brest.gate.open"
        #if VIEZA_ATLAS_BAYONET
        case .bayonet: "brest.bayonet.open"
        #endif
        #if VIEZA_ATLAS_COURAGE
        case .courage: "brest.courage.open"
        case .courageProfile: "brest.courage.profile"
        #endif
        }
    }

    var titleID: String {
        switch self {
        case .overview: "brest.fortress.title"
        case .gate: "brest.gate.title"
        #if VIEZA_ATLAS_BAYONET
        case .bayonet: "brest.bayonet.title"
        #endif
        #if VIEZA_ATLAS_COURAGE
        case .courage, .courageProfile: "brest.courage.title"
        #endif
        }
    }
}
#endif
