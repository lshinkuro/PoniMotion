// Draws the PoniMotion app icon (1024 px PNG): gold serif "P" with motion trails on a dark squircle.
// Usage: swift scripts/icon.swift <out.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let goldLight = rgb(0xF3DDA8), gold = rgb(0xEBCF94), goldDeep = rgb(0xB8893F)

// Squircle body (macOS icon grid: 824 px body, 100 px margin) with a soft drop shadow
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: NSColor.black.withAlphaComponent(0.45).cgColor)
rgb(0x111014).setFill(); squircle.fill()
ctx.restoreGState()
squircle.addClip()
NSGradient(colors: [rgb(0x2A2320), rgb(0x141218), rgb(0x0B0A0F)])!.draw(in: body, angle: -60)
// warm glow behind the letter
NSGradient(colors: [gold.withAlphaComponent(0.28), gold.withAlphaComponent(0)])!
    .draw(fromCenter: NSPoint(x: 560, y: 540), radius: 0, toCenter: NSPoint(x: 560, y: 540), radius: 420, options: [])

// Letter "P" as a path, so it can be filled with a gradient
let font = NSFont(name: "Didot-Bold", size: 640) ?? NSFont(name: "NewYork-Bold", size: 640) ?? .boldSystemFont(ofSize: 640)
var glyph = font.glyph(withName: "P")
let glyphPath = NSBezierPath()
glyphPath.move(to: .zero)
glyphPath.append(withCGGlyph: CGGlyph(glyph), in: font)
let gb = glyphPath.bounds
var shift = AffineTransform(translationByX: 590 - gb.midX, byY: 512 - gb.midY)
glyphPath.transform(using: shift)
let letter = glyphPath.bounds

// Motion trails: three gold speed lines leaving the letter to the left, fading out
for (i, y) in [letter.maxY - 70, letter.midY + 40, letter.midY - 50].enumerated() {
    let len: CGFloat = [240, 300, 190][i], h: CGFloat = [26, 34, 20][i]
    let r = CGRect(x: letter.minX - len - 18, y: y - h / 2, width: len, height: h)
    ctx.saveGState()
    NSBezierPath(roundedRect: r, xRadius: h / 2, yRadius: h / 2).addClip()
    NSGradient(colors: [gold.withAlphaComponent(0), gold.withAlphaComponent(0.9)])!.draw(in: r, angle: 0)
    ctx.restoreGState()
}

// The letter, gold gradient with a fine highlight edge
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.5).cgColor)
goldDeep.setFill(); glyphPath.fill()
ctx.restoreGState()
ctx.saveGState()
glyphPath.addClip()
NSGradient(colors: [goldLight, gold, goldDeep])!.draw(in: letter.insetBy(dx: -10, dy: -10), angle: -70)
ctx.restoreGState()
rgb(0xFFF4D6, 0.55).setStroke(); glyphPath.lineWidth = 3; glyphPath.stroke()

// Keyframe diamond at the bottom right
let k = NSBezierPath()
let c = NSPoint(x: letter.maxX + 40, y: letter.minY + 40), d: CGFloat = 46
k.move(to: NSPoint(x: c.x, y: c.y + d)); k.line(to: NSPoint(x: c.x + d, y: c.y)); k.line(to: NSPoint(x: c.x, y: c.y - d)); k.line(to: NSPoint(x: c.x - d, y: c.y)); k.close()
NSGradient(colors: [goldLight, goldDeep])!.draw(in: k, angle: -90)

// Thin inner border for a jewel-like edge
rgb(0xEBCF94, 0.35).setStroke()
let border = NSBezierPath(roundedRect: body.insetBy(dx: 3, dy: 3), xRadius: 182, yRadius: 182); border.lineWidth = 4; border.stroke()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
