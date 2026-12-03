// Renders the PoniMotion app icon (1024 px PNG) from scripts/icon-source.png: crops the black tile, masks it to the macOS squircle.
// Usage: swift scripts/icon.swift <out.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let src = NSImage(contentsOfFile: "scripts/icon-source.png")!
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// macOS icon grid: 824 px body, 100 px margin; the source tile spans x 79–1174, y 83–1170 of the 1254 px image (flipped: AppKit y is bottom-up)
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185).addClip()
src.draw(in: body, from: NSRect(x: 79, y: 1254 - 1171, width: 1096, height: 1088), operation: .copy, fraction: 1)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
