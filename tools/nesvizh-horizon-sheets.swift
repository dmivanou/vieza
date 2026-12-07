import AppKit

guard CommandLine.arguments.count == 2 else { fatalError("Usage: swift nesvizh-horizon-sheets.swift RELEASE_DIR") }
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let margin: CGFloat = 23
let width: CGFloat = 300
let height = round(width * 2622 / 1206)
let step = height + 41

func label(_ raw: String, x: CGFloat, y: CGFloat, size: CGFloat) {
    (raw as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .semibold),
        .foregroundColor: NSColor(calibratedRed: 0.13, green: 0.21, blue: 0.16, alpha: 1),
    ])
}

func sheet(phase: String, name: String, zoomedOut: Bool = false) throws {
    let versions = zoomedOut ? ["38"] : ["37", "38"]
    let size = NSSize(width: 4 * width + 5 * margin, height: CGFloat(versions.count) * step + 2 * margin + 45)
    let canvas = NSImage(size: size)
    canvas.lockFocus()
    NSColor(calibratedRed: 0.95, green: 0.94, blue: 0.90, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    label("Несвиж · \(name)", x: margin, y: size.height - 41, size: 24)
    for (row, version) in versions.enumerated() {
        for (column, angle) in [0, 90, 180, 270].enumerated() {
            let far = zoomedOut ? "far-" : ""
            let source = root.appendingPathComponent("\(version)/frames/nesvizh-horizon-\(far)\(angle)-\(phase).png")
            guard let image = NSImage(contentsOf: source) else { fatalError("Missing \(source.path)") }
            let x = margin + CGFloat(column) * (width + margin)
            let y = size.height - 2 * margin - 45 - CGFloat(row) * step - height
            image.draw(in: NSRect(x: x, y: y, width: width, height: height))
            label("Vieža \(version)  /  \(angle)°", x: x, y: y + height + 8, size: 15)
        }
    }
    canvas.unlockFocus()
    guard let tiff = canvas.tiffRepresentation,
          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
        fatalError("Could not encode \(phase) sheet")
    }
    try png.write(to: root.appendingPathComponent(zoomedOut ? "maximum-distance.png" : "comparison-\(phase).png"))
}

try sheet(phase: "day", name: "день")
try sheet(phase: "sunset", name: "вечер")
try sheet(phase: "night", name: "ночь")
try sheet(phase: "day", name: "максимальное отдаление", zoomedOut: true)
