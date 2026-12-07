import AppKit

guard CommandLine.arguments.count == 2 else { fatalError("Usage: swift mir-quarter-sheets.swift REVIEW_DIR") }
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let square = [("squareNorth-evening", "Север"), ("squareEast-evening", "Восток"),
              ("squareSouth-evening", "Юг"), ("squareWest-evening", "Запад")]
let details = [("squareMarket-evening", "Фронт площади"), ("squareYards-evening", "Дворы"),
               ("mirumApproach-evening", "Подход"), ("mirumThreshold-evening", "Ступени"),
               ("mirumGallery-evening", "Галерея вечером"), ("mirumGallery-night", "Галерея ночью")]

func label(_ string: String, at point: NSPoint, size: CGFloat, weight: NSFont.Weight) {
    (string as NSString).draw(at: point, withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(calibratedRed: 0.12, green: 0.20, blue: 0.16, alpha: 1),
    ])
}

func sheet(_ shots: [(String, String)], title: String, columns: Int, to file: String) throws {
    let margin: CGFloat = 24
    let width: CGFloat = 302
    let height = (width * 2622 / 1206).rounded()
    let stride = height + 42
    let rows = (shots.count + columns - 1) / columns * 2
    let size = NSSize(width: CGFloat(columns) * (width + margin) + margin,
                      height: CGFloat(rows) * stride + 2 * margin + 41)
    let canvas = NSImage(size: size)
    canvas.lockFocus()
    NSColor(calibratedRed: 0.95, green: 0.94, blue: 0.90, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    label(title, at: NSPoint(x: margin, y: size.height - 43), size: 26, weight: .semibold)
    for (index, shot) in shots.enumerated() {
        let column = index % columns
        let x = margin + CGFloat(column) * (width + margin)
        for (variant, version) in ["36", "37"].enumerated() {
            let row = (index / columns) * 2 + variant
            let y = size.height - 2 * margin - 49 - CGFloat(row) * stride - height
            let path = root.appendingPathComponent("\(version)/frames/\(shot.0).png")
            guard let image = NSImage(contentsOf: path) else { fatalError("Missing \(path.path)") }
            image.draw(in: NSRect(x: x, y: y, width: width, height: height))
            label("Vieža \(version)  /  \(shot.1)", at: NSPoint(x: x, y: y + height + 8), size: 15, weight: .medium)
        }
    }
    canvas.unlockFocus()
    guard let tiff = canvas.tiffRepresentation,
          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
        fatalError("Could not encode \(file)")
    }
    try png.write(to: root.appendingPathComponent(file))
}

try sheet(square, title: "Мир · площадь 17 Сентября", columns: 4, to: "square-comparison.png")
try sheet(details, title: "Мир · дворы и галерея «Мирума»", columns: 3, to: "details-comparison.png")
