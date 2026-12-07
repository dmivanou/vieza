import Foundation
import simd

@main
struct VerifyNesvizhReader {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static func check(_ value: Bool, _ message: String) throws {
        if !value { throw Failure(message) }
    }

    static func main() throws {
        let paths = Array(CommandLine.arguments.dropFirst())
        try check(paths.count == 2, "Передайте JSON Несвижа и JSON Мира")
        let nesvizh = try PackageReader.decode(Data(contentsOf: URL(fileURLWithPath: paths[0])))
        let mir = try PackageReader.decode(Data(contentsOf: URL(fileURLWithPath: paths[1])))
        try check(mir.packageId == "by.mir", "Текущий каталог Мира")
        try check(nesvizh.packageId == "by.nesvizh" && nesvizh.edition == "review", "Идентификатор пакета")
        try check(nesvizh.stories.count == 1 && nesvizh.pois.count == 21, "Состав каталога")
        try check(nesvizh.visible(categories: []).map(\.id) == ["story.nesvizh.castle"], "Пустой фильтр")
        try check(nesvizh.visible(categories: [.parking]).count == 10, "Девять парковок и история")
        try check(nesvizh.places.allSatisfy { $0.route == nil && $0.sceneAnchor == nil }, "Маршрут или якорь без проверки")

        guard let castle = nesvizh.stories.first else { throw Failure("Нет карточки замка") }
        let distance = simd_length(castle.position.sceneXZ)
        try check(distance.isFinite, "Проекция дала нечисловое значение")
        print("Нативный PackageReader.decode принял Мир и Несвиж. Фильтры и пустые входы проверены.")
        print("Текущий Coordinate.sceneXZ помещает Несвижский замок в \(Int(distance.rounded())) м от начала Мира.")
    }
}
