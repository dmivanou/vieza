import AppKit

guard (4...5).contains(CommandLine.arguments.count) else {
    fatalError("Usage: swift nesvizh-quarter-sheet.swift BASE_DIR UPDATED_DIR OUTPUT_PNG [UPDATED_BUILD]")
}

let rootFolders = CommandLine.arguments[1...2].map { URL(fileURLWithPath: $0) }
let subjects = [("front", "Фронт"), ("reverse", "Обратный · 180°"), ("approach", "Вход · Белорусская, 7")]
let updatedBuild = CommandLine.arguments.count == 5 ? CommandLine.arguments[4] : "35"
let headings = ["Vieža 34", "Vieža \(updatedBuild)"]
let margin: CGFloat = 26
let width: CGFloat = 330
let height = (width * 2622 / 1206).rounded()
let rowGap: CGFloat = 43
let canvasSize = NSSize(width: 4 * margin + 3 * width, height: 2 * (height + rowGap) + 2 * margin + 49)
let canvas = NSImage(size: canvasSize)

func label(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular) {
    (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(calibratedRed: 0.12, green: 0.20, blue: 0.16, alpha: 1),
    ])
}

canvas.lockFocus()
NSColor(calibratedRed: 0.95, green: 0.94, blue: 0.90, alpha: 1).setFill()
NSRect(origin: .zero, size: canvasSize).fill()
label("Несвиж · дворы Белорусской улицы", x: margin, y: canvasSize.height - 44, size: 26, weight: .semibold)
for (row, folder) in rootFolders.enumerated() {
    let y = margin + CGFloat(1 - row) * (height + rowGap)
    for (column, subject) in subjects.enumerated() {
        let file = folder.appendingPathComponent("\(subject.0).png")
        guard let image = NSImage(contentsOf: file) else { fatalError("Missing frame \(file.path)") }
        let x = margin + CGFloat(column) * (width + margin)
        image.draw(in: NSRect(x: x, y: y, width: width, height: height))
        label("\(headings[row])  /  \(subject.1)", x: x, y: y + height + 8, size: 15, weight: .medium)
    }
}
canvas.unlockFocus()

guard let tiff = canvas.tiffRepresentation,
      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
    fatalError("Could not encode the comparison PNG")
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[3]))
