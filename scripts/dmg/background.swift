import AppKit

// Finder places the app and Applications link over this 640 × 332 point canvas.
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let size = NSSize(width: 640, height: 332)

func label(_ text: String, at y: CGFloat, pointSize: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: pointSize, weight: weight), .foregroundColor: color,
    ]
    let title = NSAttributedString(string: text, attributes: attributes)
    let bounds = title.size()
    title.draw(at: NSPoint(x: round((size.width - bounds.width) / 2), y: round(y - bounds.height / 2)))
}

for scale in [1, 2] {
    let pixels = CGFloat(scale)
    guard
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * pixels),
            pixelsHigh: Int(size.height * pixels), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
            bitsPerPixel: 0), let graphics = NSGraphicsContext(bitmapImageRep: rep)
    else { throw CocoaError(.fileWriteUnknown) }
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    graphics.cgContext.scaleBy(x: pixels, y: pixels)
    NSGradient(
        starting: NSColor(srgbRed: 0.91, green: 0.95, blue: 1, alpha: 1),
        ending: .white
    )!.draw(in: NSRect(origin: .zero, size: size), angle: 90)
    label(
        "ImageHarvester", at: 287, pointSize: 24, weight: .semibold,
        color: NSColor(srgbRed: 0.09, green: 0.15, blue: 0.24, alpha: 1))
    label(
        "Drag ImageHarvester to Applications to install.", at: 40, pointSize: 15, weight: .regular,
        color: NSColor(srgbRed: 0.24, green: 0.33, blue: 0.45, alpha: 1))

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 275, y: 171))
    arrow.line(to: NSPoint(x: 365, y: 171))
    arrow.move(to: NSPoint(x: 341, y: 195))
    arrow.line(to: NSPoint(x: 365, y: 171))
    arrow.line(to: NSPoint(x: 341, y: 147))
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth = 8
    NSColor(srgbRed: 0.06, green: 0.46, blue: 0.94, alpha: 1).setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let name = scale == 1 ? "background.png" : "background@2x.png"
    try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
}
