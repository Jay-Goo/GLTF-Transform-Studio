import AppKit

let outputDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let iconsetPath = (outputDir as NSString).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(atPath: iconsetPath)
try! FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(size: Int, scale: Int, filename: String) {
    let pointSize = size / scale
    let cgSize = CGSize(width: pointSize, height: pointSize)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = cgSize

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(origin: .zero, size: cgSize)
    let inset = CGFloat(pointSize) * 0.08
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let cornerRadius = CGFloat(pointSize) * 0.22

    // Rounded squircle gradient background
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: cornerRadius, yRadius: cornerRadius)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.11, green: 0.16, blue: 0.28, alpha: 1.0),
        NSColor(calibratedRed: 0.06, green: 0.42, blue: 0.58, alpha: 1.0),
        NSColor(calibratedRed: 0.10, green: 0.65, blue: 0.55, alpha: 1.0)
    ])!
    gradient.draw(in: bgPath, angle: -45)

    // Subtle inner highlight border
    NSColor.white.withAlphaComponent(0.22).setStroke()
    bgPath.lineWidth = max(1.0, CGFloat(pointSize) * 0.015)
    bgPath.stroke()

    // Draw stylized isometric 3D cube in center
    let cx = CGFloat(pointSize) * 0.5
    let cy = CGFloat(pointSize) * 0.5
    let r = CGFloat(pointSize) * 0.26
    let dx = r * 0.866
    let dy = r * 0.5

    let top = NSPoint(x: cx, y: cy + r)
    let topRight = NSPoint(x: cx + dx, y: cy + dy)
    let bottomRight = NSPoint(x: cx + dx, y: cy - dy)
    let bottom = NSPoint(x: cx, y: cy - r)
    let bottomLeft = NSPoint(x: cx - dx, y: cy - dy)
    let topLeft = NSPoint(x: cx - dx, y: cy + dy)
    let center = NSPoint(x: cx, y: cy)

    let topFace = NSBezierPath()
    topFace.move(to: center); topFace.line(to: topLeft); topFace.line(to: top); topFace.line(to: topRight); topFace.close()
    NSColor.white.withAlphaComponent(0.92).setFill()
    topFace.fill()

    let leftFace = NSBezierPath()
    leftFace.move(to: center); leftFace.line(to: bottom); leftFace.line(to: bottomLeft); leftFace.line(to: topLeft); leftFace.close()
    NSColor.white.withAlphaComponent(0.68).setFill()
    leftFace.fill()

    let rightFace = NSBezierPath()
    rightFace.move(to: center); rightFace.line(to: topRight); rightFace.line(to: bottomRight); rightFace.line(to: bottom); rightFace.close()
    NSColor.white.withAlphaComponent(0.45).setFill()
    rightFace.fill()

    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    let filePath = (iconsetPath as NSString).appendingPathComponent(filename)
    try! pngData.write(to: URL(fileURLWithPath: filePath))
}

let specs: [(Int, Int, String)] = [
    (16, 1, "icon_16x16.png"),
    (32, 2, "icon_16x16@2x.png"),
    (32, 1, "icon_32x32.png"),
    (64, 2, "icon_32x32@2x.png"),
    (128, 1, "icon_128x128.png"),
    (256, 2, "icon_128x128@2x.png"),
    (256, 1, "icon_256x256.png"),
    (512, 2, "icon_256x256@2x.png"),
    (512, 1, "icon_512x512.png"),
    (1024, 2, "icon_512x512@2x.png")
]

for (sz, scale, name) in specs {
    renderIcon(size: sz, scale: scale, filename: name)
}
print("Generated iconset at \(iconsetPath)")
