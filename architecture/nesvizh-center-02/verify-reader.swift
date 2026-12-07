import Foundation

@main
struct VerifyNesvizhCenterReader {
    struct BindingFile: Decodable {
        struct Landmark: Decodable {
            let storyId: String
            let position: Coordinate
        }
        let landmarks: [Landmark]
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static func check(_ value: Bool, _ message: String) throws {
        if !value { throw Failure(message) }
    }

    static func main() throws {
        let paths = Array(CommandLine.arguments.dropFirst())
        try check(paths.count == 3, "Передайте ревизии 1 и 2 и файл landmarks.json")
        let base = try PackageReader.decode(Data(contentsOf: URL(fileURLWithPath: paths[0])))
        let center = try PackageReader.decode(Data(contentsOf: URL(fileURLWithPath: paths[1])))
        let bindings = try JSONDecoder().decode(BindingFile.self, from: Data(contentsOf: URL(fileURLWithPath: paths[2])))
        try check(center.packageId == base.packageId && center.revision == 2 && center.edition == "review", "Ревизия")
        try check(center.pois.map(\.id) == base.pois.map(\.id) && center.pois.count == 21, "Дворцовые POI")
        try check(center.stories.map(\.id) == base.stories.map(\.id) + bindings.landmarks.map(\.storyId), "Порядок историй")
        for landmark in bindings.landmarks {
            let story = center.stories.first { $0.id == landmark.storyId }
            try check(story?.position == landmark.position && story?.text?.isEmpty == false, landmark.storyId)
        }
        try check(center.visible(categories: []).count == 4, "Истории видны без категорий")
        try check(center.visible(categories: [.parking]).count == 13, "Четыре истории и девять парковок")
        try check(center.places.allSatisfy { $0.route == nil && $0.sceneAnchor == nil }, "Маршрут или якорь без сцены")
        print("PackageReader.decode принял обе ревизии. Четыре истории, 21 POI, обзорные координаты и пустые route проверены.")
    }
}
