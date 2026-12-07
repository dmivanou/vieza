import Foundation

struct Coordinate: Codable, Equatable, Sendable {
    let lat: Double
    let lon: Double
    var valid: Bool { lat.isFinite && lon.isFinite && (-90...90).contains(lat) && (-180...180).contains(lon) }
    /// Ellipsoidal WGS84 -> ECEF -> ENU. Scene x=east, y=up, z=south.
    var sceneXZ: SIMD2<Double> {
        sceneXZ(relativeTo: Coordinate(lat: 53.451083, lon: 26.472722))
    }

    func sceneXZ(relativeTo origin: Coordinate) -> SIMD2<Double> {
        func ecef(_ c: Coordinate) -> SIMD3<Double> {
            let p = c.lat * .pi / 180, l = c.lon * .pi / 180
            let e2 = 6.6943799901413165e-3
            let n = 6378137 / sqrt(1 - e2 * sin(p) * sin(p))
            return SIMD3(n * cos(p) * cos(l), n * cos(p) * sin(l), n * (1-e2) * sin(p))
        }
        let d = ecef(self) - ecef(origin)
        let p = origin.lat * .pi / 180, l = origin.lon * .pi / 180
        let east = -sin(l)*d.x + cos(l)*d.y
        let north = -sin(p)*cos(l)*d.x - sin(p)*sin(l)*d.y + cos(p)*d.z
        return SIMD2(east, -north)
    }
}

enum PlaceCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case cafe, restaurant, shop, parking, toilet, attraction
    static let mirCategories: [Self] = [.cafe, .restaurant, .shop, .parking, .toilet]
    static let nesvizhCategories: [Self] = [.attraction, .cafe, .restaurant, .parking, .shop, .toilet]
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cafe: "Кафе"
        case .restaurant: "Рестораны"
        case .shop: "Магазины"
        case .parking: "Парковки"
        case .toilet: "Туалеты"
        case .attraction: "Достопримечательности"
        }
    }
    var symbol: String {
        switch self {
        case .cafe: "cup.and.saucer.fill"
        case .restaurant: "fork.knife"
        case .shop: "bag.fill"
        case .parking: "parkingsign"
        case .toilet: "figure.stand"
        case .attraction: "building.columns"
        }
    }
}

struct Source: Codable, Identifiable, Sendable {
    let id: String
    let url: String
    let kind: String
    let asOf: String
    let rights: String
    let attribution: String
}

struct Fact: Codable, Sendable {
    let key: String
    let state: String
    let value: String?
    let sourceIds: [String]
    let checkedOn: String?
    let reviewBy: String?
    func status(on day: String) -> String {
        switch state {
        case "conflict": return "Источники расходятся"
        case "unknown": return "Нет проверенных сведений"
        case "reported": return "По данным источника, без редакционной проверки"
        default:
            return reviewBy.map { day > $0 } == true ? "Сведения требуют обновления" : "Проверено"
        }
    }
    static func minskDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Minsk")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

struct RouteEntrance: Codable, Sendable {
    let position: Coordinate
    let kind: String
    let sourceId: String
    let verifiedOn: String
    let reviewBy: String
    let mode: String
    let access: String
    func allowed(on day: String, sources: [Source]) -> Bool {
        guard position.valid, kind == "visitor_entrance", mode == "walking",
              access == "visitor_allowed", verifiedOn <= day, day <= reviewBy,
              let source = sources.first(where: { $0.id == sourceId }) else { return false }
        return ["operator", "field"].contains(source.kind)
    }
}

struct Place: Codable, Identifiable, Sendable {
    let id: String
    let name: String?
    let title: String?
    let category: PlaceCategory?
    let text: String?
    let sourceId: String
    let position: Coordinate
    let facts: [Fact]
    let route: RouteEntrance?
    let sceneAnchor: String?
    let searchAliases: [String]?
    var displayName: String { title ?? name ?? "Место" }
    var symbol: String { category?.symbol ?? "building.2.crop.circle.fill" }
}

struct Catalogue: Codable, Sendable {
    let schemaVersion: String
    let packageId: String
    let revision: Int
    let edition: String
    let asOf: String
    let title: String
    let sources: [Source]
    let stories: [Place]
    let pois: [Place]
    var places: [Place] { stories + pois }
    func visible(categories: Set<PlaceCategory>) -> [Place] {
        stories + pois.filter { $0.category.map(categories.contains) ?? false }
    }
}
