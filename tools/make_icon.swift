import Cocoa
// usage: make_icon <out.iconset dir>
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let rect = NSRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowBlurRadius = s * 0.02; sh.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    sh.shadowColor = NSColor.black.withAlphaComponent(0.3); sh.set()
    NSColor.black.setFill(); path.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [NSColor(red: 0.20, green: 0.24, blue: 0.34, alpha: 1), NSColor(red: 0.07, green: 0.08, blue: 0.12, alpha: 1)])!.draw(in: path, angle: -90)
    let font = NSFont.monospacedSystemFont(ofSize: s * 0.25, weight: .bold)
    let str = NSAttributedString(string: "ed3z", attributes: [.font: font, .foregroundColor: NSColor(red: 0.55, green: 0.95, blue: 0.75, alpha: 1)])
    let sz = str.size()
    str.draw(at: NSPoint(x: (s - sz.width) / 2 - s * 0.02, y: (s - sz.height) / 2 + s * 0.02))
    // text caret
    NSColor(red: 0.55, green: 0.95, blue: 0.75, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: (s + sz.width) / 2 + s * 0.02, y: (s - sz.height) / 2 + s * 0.115, width: s * 0.11, height: s * 0.045), xRadius: s * 0.01, yRadius: s * 0.01).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for (base, scale) in [(16,1),(16,2),(32,1),(32,2),(128,1),(128,2),(256,1),(256,2),(512,1),(512,2)] {
    let file = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
    try! render(base * scale).write(to: URL(fileURLWithPath: "\(out)/\(file)"))
}
