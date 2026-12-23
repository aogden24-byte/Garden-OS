// Draws the Garden OS app icon (a white leaf on a green rounded square, in the standard macOS icon shape)
// and writes every size the asset catalog needs.  Run:  swift tools/make_icon.swift
import AppKit

let outDir = URL(fileURLWithPath: "GardenOS/Resources/Assets.xcassets/AppIcon.appiconset")

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: 1024, height: 1024)   // draw in 1024-point space at any pixel size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Apple's macOS icon grid: an 824-point rounded square centered on a 1024 canvas, with a soft shadow under it.
    let plate = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: plate, xRadius: 186, yRadius: 186)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: NSColor.black.withAlphaComponent(0.30).cgColor)
    NSColor(srgbRed: 0.24, green: 0.56, blue: 0.33, alpha: 1).setFill()
    shape.fill()
    ctx.restoreGState()
    NSGradient(colors: [NSColor(srgbRed: 0.45, green: 0.76, blue: 0.47, alpha: 1), NSColor(srgbRed: 0.16, green: 0.47, blue: 0.29, alpha: 1)])!
        .draw(in: shape, angle: -90)
    // A faint highlight along the top edge, like other Mac icons.
    ctx.saveGState()
    shape.addClip()
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
        .draw(in: NSRect(x: 100, y: 624, width: 824, height: 300), angle: -90)
    ctx.restoreGState()

    let config = NSImage.SymbolConfiguration(pointSize: 500, weight: .regular).applying(.init(paletteColors: [.white]))
    let leaf = NSImage(systemSymbolName: "leaf.fill", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
    let s = leaf.size
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: NSColor.black.withAlphaComponent(0.22).cgColor)
    // Ask for a bitmap at the full pixel size. Drawing the symbol directly reuses a small cached copy and looks blocky.
    var big = NSRect(x: 0, y: 0, width: s.width * 2, height: s.height * 2)
    let cg = leaf.cgImage(forProposedRect: &big, context: nil, hints: nil)!
    ctx.interpolationQuality = .high
    ctx.draw(cg, in: CGRect(x: 512 - s.width / 2, y: 512 - s.height / 2, width: s.width, height: s.height))
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [String] = []
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try! render(points * scale).write(to: outDir.appendingPathComponent(name))
    images.append(#" {"filename":"\#(name)","idiom":"mac","scale":"\#(scale)x","size":"\#(points)x\#(points)"}"#)
}
let json = "{ \"images\" : [\n" + images.joined(separator: ",\n") + "\n], \"info\" : { \"author\" : \"xcode\", \"version\" : 1 } }\n"
try! json.write(to: outDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("Wrote \(images.count) icon sizes to \(outDir.path)")
