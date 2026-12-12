// Run from the project root on macOS with swift Tools/generate_app_icon.swift.
import AppKit

let root = URL(fileURLWithPath: "Sources/MiniRegnskapApp/Assets.xcassets")
func makeIcon(_ size: Int, file: String) throws {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let gc = NSGraphicsContext(bitmapImageRep: image)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = gc
    let scale = CGFloat(size) / 1024
    gc.cgContext.scaleBy(x: scale, y: scale)
    func shape(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    let sea = NSColor(srgbRed: 0.03, green: 0.43, blue: 0.43, alpha: 1)
    let navy = NSColor(srgbRed: 0.025, green: 0.12, blue: 0.21, alpha: 1)
    NSGradient(starting: navy, ending: sea)!.draw(in: shape(52, 52, 920, 920, 214), angle: 60)
    NSColor(srgbRed: 1, green: 0.97, blue: 0.89, alpha: 1).setFill()
    shape(234, 208, 556, 608, 80).fill()
    sea.setFill()
    shape(310, 650, 404, 58, 29).fill()
    shape(310, 314, 104, 132, 23).fill()
    shape(460, 314, 104, 206, 23).fill()
    NSColor(srgbRed: 0.96, green: 0.49, blue: 0.23, alpha: 1).setFill()
    shape(610, 314, 104, 274, 23).fill()
    gc.flushGraphics()
    try image.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(file))
}
for side in [16, 32, 128, 256, 512] {
    let stem = "AppIcon.appiconset/icon_\(side)x\(side)"
    try makeIcon(side, file: stem + ".png")
    try makeIcon(side * 2, file: stem + "@2x.png")
}
try makeIcon(512, file: "AppBrandMark.imageset/AppBrandMark.png")
