import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import MotionCore

/// Draws a layer with its pixel effects: the layer is rasterized once per look (cached), then run
/// through a Core Image chain each frame. The result is larger than the layer by `pad` on every side
/// so blur, glow and shadow aren't clipped.
@MainActor enum EffectRenderer {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static var rasters: [ContentKey: CGImage] = [:]

    static func hasPixelEffects(_ l: Layer) -> Bool { l.effects.contains { $0.enabled && !$0.kind.isTransform } }

    /// Room needed around the layer for the enabled effects at time t.
    static func pad(_ l: Layer, _ t: Double) -> Double {
        let p = l.effects.filter(\.enabled).map { e -> Double in
            switch e.kind {
            case .gaussianBlur: e.v("radius", t) * 3
            case .directionalBlur: e.v("radius", t)
            case .zoomBlur: e.v("amount", t) * 4
            case .glow: e.v("radius", t) * 3
            case .dropShadow: e.v("distance", t) + e.v("blur", t) * 3
            case .outline: e.v("width", t) + 2
            case .rgbSplit: e.v("amount", t)
            case .glitch: e.v("amount", t) * 1.3
            default: 0
            }
        }.reduce(0, +)
        return min(ceil(p), 800)
    }

    static func render(_ l: Layer, reveal: Int? = nil, frame: CGImage? = nil, at t: Double) -> (image: CGImage, pad: Double)? {
        guard let raster = frame.map({ videoRaster(l, $0) }) ?? raster(l, reveal: reveal, at: t) else { return nil }
        return chain(raster, effects: l.effects, pad: pad(l, t), at: t)
    }

    /// A group: its members' composite (canvas space, rendered every frame) through the group's effects.
    static func renderComposite(_ content: some View, size: CGSize, effects: [Effect], at t: Double) -> (image: CGImage, pad: Double)? {
        let r = ImageRenderer(content: content.frame(width: size.width, height: size.height))
        r.scale = 1
        guard let cg = r.cgImage else { return nil }
        var probe = Project.newLayer(.group, in: Project()) // only for pad()
        probe.effects = effects
        return chain(cg, effects: effects, pad: pad(probe, t), at: t)
    }

    private static func chain(_ raster: CGImage, effects: [Effect], pad p: Double, at t: Double) -> (image: CGImage, pad: Double)? {
        let rect = CGRect(x: 0, y: 0, width: Double(raster.width) + 2 * p, height: Double(raster.height) + 2 * p)
        let base = CIImage(cgImage: raster).transformed(by: CGAffineTransform(translationX: p, y: p))
        let center = CIVector(x: rect.midX, y: rect.midY)
        var img = base
        for e in effects where e.enabled && !e.kind.isTransform { img = apply(e, to: img, t: t, center: center, rect: rect) }
        guard let cg = context.createCGImage(img.cropped(to: rect), from: rect) else { return nil }
        return (cg, p)
    }

    // MARK: Raster cache

    private struct ContentKey: Hashable {
        let kind: LayerKind, color: RGBA, text: String, fontSize: Double, fontName: String?, alignment: TextAlign, tracking: Double
        let cornerRadius: Double, width: Double, height: Double, sides: Int, innerRadius: Double, fill: Fill, stroke: Stroke, image: Data?
        let reveal: Int?
        var lineSpacing = 0.0, textBox = TextBox(), symbol: String?, letterAnim = LetterAnimation(), animT: Double?
    }

    /// A video frame changes every frame, so it is drawn at layer size without caching.
    private static func videoRaster(_ l: Layer, _ frame: CGImage) -> CGImage? {
        let s = l.naturalSize
        let r = ImageRenderer(content: LayerView(layer: l, frame: frame).frame(width: s.width, height: s.height))
        r.scale = 1
        return r.cgImage
    }

    private static func raster(_ l: Layer, reveal: Int?, at t: Double) -> CGImage? {
        let animT: Double? = l.kind == .text && l.letterAnim.kind != .none ? t : nil // animated letters change every frame
        let s = l.naturalSize
        let key = ContentKey(kind: l.kind, color: l.color, text: l.text, fontSize: l.fontSize, fontName: l.fontName, alignment: l.alignment,
                             tracking: l.tracking, cornerRadius: l.cornerRadius, width: l.width, height: l.height, sides: l.sides,
                             innerRadius: l.innerRadius, fill: l.fill, stroke: l.stroke, image: l.imageData, reveal: reveal,
                             lineSpacing: l.lineSpacing, textBox: l.textBox, symbol: l.symbol, letterAnim: l.letterAnim, animT: animT)
        if let hit = rasters[key] { return hit }
        let r = ImageRenderer(content: LayerView(layer: l, reveal: reveal, time: t).frame(width: s.width, height: s.height))
        r.scale = 1
        guard let cg = r.cgImage else { return nil }
        if rasters.count > 64 { rasters.removeAll() } // shortcut: wholesale eviction; switch to LRU if editing many effect layers stutters
        rasters[key] = cg
        return cg
    }

    // MARK: Filters

    private static func apply(_ e: Effect, to img: CIImage, t: Double, center: CIVector, rect: CGRect) -> CIImage {
        func v(_ id: String) -> Double { e.v(id, t) }
        func color(_ id: String) -> CIColor { let c = e.colors[id] ?? RGBA(0, 0, 0); return CIColor(red: c.r, green: c.g, blue: c.b, alpha: c.a) }
        func mix(_ to: CIImage, _ amount: Double) -> CIImage { // dissolve from the input towards `to`
            to.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: to, kCIInputImageKey: img, kCIInputTimeKey: amount])
        }
        /// A solid color in the shape of `shape`'s alpha.
        func silhouette(_ shape: CIImage, _ c: CIColor) -> CIImage {
            CIImage(color: c).cropped(to: rect).applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: shape])
        }

        switch e.kind {
        case .gaussianBlur:
            return img.applyingGaussianBlur(sigma: v("radius"))
        case .directionalBlur:
            return img.applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: v("radius"), kCIInputAngleKey: -v("angle") * .pi / 180])
        case .zoomBlur:
            return img.applyingFilter("CIZoomBlur", parameters: [kCIInputCenterKey: center, "inputAmount": v("amount")])
        case .sharpen:
            return img.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: v("sharpness")])
        case .brightnessContrast:
            return img.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: v("brightness"), kCIInputContrastKey: v("contrast")])
        case .hueSaturation:
            return img.applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: v("hue") * .pi / 180])
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: v("saturation"), kCIInputBrightnessKey: v("lightness")])
        case .exposure:
            return img.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: v("ev")])
        case .vibrance:
            return img.applyingFilter("CIVibrance", parameters: ["inputAmount": v("amount")])
        case .tint:
            return mix(img.applyingFilter("CIFalseColor", parameters: ["inputColor0": color("dark"), "inputColor1": color("light")]), v("amount"))
        case .blackWhite:
            return mix(img.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0]), v("amount"))
        case .invert:
            return mix(img.applyingFilter("CIColorInvert"), v("amount"))
        case .posterize:
            return img.applyingFilter("CIColorPosterize", parameters: ["inputLevels": v("levels")])
        case .threshold:
            return img.applyingFilter("CIColorThreshold", parameters: ["inputThreshold": v("level")])
        case .glow:
            let k = v("intensity")
            let glow = img.applyingGaussianBlur(sigma: v("radius"))
                .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
                                                              "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: min(k, 1))])
            return img.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: glow])
        case .dropShadow:
            let a = v("angle") * .pi / 180, d = v("distance")
            let shadow = silhouette(img, color("color"))
                .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: v("opacity"))])
                .applyingGaussianBlur(sigma: v("blur"))
                .transformed(by: CGAffineTransform(translationX: cos(a) * d, y: -sin(a) * d)) // screen y points down, CI y up
            return img.composited(over: shadow)
        case .outline:
            let grown = img.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: v("width")])
            return img.composited(over: silhouette(grown, color("color")))
        case .pixelate:
            return img.applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: v("size"), kCIInputCenterKey: CIVector(x: 0, y: 0)])
        case .vignette:
            return img.applyingFilter("CIVignette", parameters: [kCIInputIntensityKey: v("intensity"), kCIInputRadiusKey: v("radius")])
        case .noise:
            let shift = CGAffineTransform(translationX: (t * 997).truncatingRemainder(dividingBy: 512), y: (t * 571).truncatingRemainder(dividingBy: 512))
            let grain = CIFilter.randomGenerator().outputImage!.transformed(by: shift)
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0]).cropped(to: rect)
            let noisy = grain.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: img])
            return mix(noisy, v("amount")).applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: img])
        case .edges:
            return img.applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: v("intensity")])
        case .chromaKey:
            return img.applyingFilter("CIColorCube", parameters: ["inputCubeDimension": 32,
                                                                 "inputCubeData": keyCube(e.colors["key"] ?? RGBA(0, 1, 0), v("tolerance"), v("softness"))])
        case .twirl:
            return img.applyingFilter("CITwirlDistortion", parameters: [kCIInputCenterKey: center, kCIInputRadiusKey: v("radius"),
                                                                       kCIInputAngleKey: v("angle") * .pi / 180])
        case .bulge:
            return img.applyingFilter("CIBumpDistortion", parameters: [kCIInputCenterKey: center, kCIInputRadiusKey: v("radius"),
                                                                      kCIInputScaleKey: v("scale")])
        case .rgbSplit:
            return split(img, v("amount"), v("angle"))
        case .glitch:
            // horizontal bands jump sideways a few times a second, with colour fringes
            let n = max(Int(v("slices")), 1), h = rect.height / Double(n), step = (t * v("speed")).rounded(.down), a = v("amount")
            func rnd(_ i: Int) -> Double { let s = sin((Double(i) * 12.9898 + step * 78.233)) * 43758.5453; return (s - s.rounded(.down)) * 2 - 1 }
            var out = CIImage.empty()
            for i in 0..<n {
                let band = CGRect(x: rect.minX - a * 2, y: rect.minY + Double(i) * h, width: rect.width + a * 4, height: h)
                let r = rnd(i), dx = abs(r) > 0.55 ? r * a : 0 // only some bands move
                out = img.cropped(to: band).transformed(by: CGAffineTransform(translationX: dx, y: 0)).composited(over: out)
            }
            return split(out, a * 0.25, 0)
        case .shine:
            // a soft white band sweeping across, only on the layer's own pixels
            let w = v("width"), p = (v("position") + t * v("speed")).truncatingRemainder(dividingBy: 1)
            let band = CIFilter.gaussianGradient()
            band.center = .init(x: 0, y: 0); band.radius = Float(w)
            band.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: v("intensity")); band.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: 0)
            let x = rect.minX - w + p * (rect.width + 2 * w)
            let beam = band.outputImage!
                .transformed(by: CGAffineTransform(scaleX: 1, y: 60).concatenating(CGAffineTransform(rotationAngle: -v("angle") * .pi / 180))
                    .concatenating(CGAffineTransform(translationX: x, y: rect.midY)))
                .cropped(to: rect).applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: img])
            return beam.applyingFilter("CISourceAtopCompositing", parameters: [kCIInputBackgroundImageKey: img])
        case .gradientOverlay:
            let a = v("angle") * .pi / 180, r = max(rect.width, rect.height) / 2
            let g = CIFilter.linearGradient()
            g.point0 = CGPoint(x: center.x - cos(a) * r, y: center.y + sin(a) * r); g.point1 = CGPoint(x: center.x + cos(a) * r, y: center.y - sin(a) * r)
            g.color0 = color("color1"); g.color1 = color("color2")
            let tinted = g.outputImage!.cropped(to: rect).applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: img])
            return mix(tinted, v("amount"))
        case .halftone:
            return img.applyingFilter("CIDotScreen", parameters: [kCIInputCenterKey: center, kCIInputWidthKey: v("size"),
                                                                 kCIInputAngleKey: v("angle") * .pi / 180, kCIInputSharpnessKey: 0.7])
                .applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: img])
        case .kaleidoscope:
            return img.applyingFilter("CIKaleidoscope", parameters: ["inputCount": Int(v("count")), kCIInputCenterKey: center,
                                                                    kCIInputAngleKey: v("angle") * .pi / 180])
        case .puffy:
            // inflated look: a height field from the layer's shape, lit from the top left, kept inside the layer
            let r = v("radius"), d = max(r * 0.15, 1), k = v("intensity") * 8
            let white = CIVector(x: 0, y: 0, z: 0, w: 1)
            let mask = img.applyingFilter("CIColorMatrix", parameters: ["inputRVector": white, "inputGVector": white, "inputBVector": white,
                                                                       "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": white])
                .composited(over: CIImage(color: .black)).cropped(to: rect)
            let h = mask.applyingFilter("CIHeightFieldFromMask", parameters: [kCIInputRadiusKey: r])
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: r * 0.3]).cropped(to: rect) // rounder than the linear ramp
            // each point sees the height towards the bottom right (CISubtractBlendMode is background − input)
            let ahead = h.clampedToExtent().transformed(by: CGAffineTransform(translationX: -d, y: d)).cropped(to: rect)
            func gain(_ i: CIImage) -> CIImage {
                i.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
                                                              "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
            }
            let lit = gain(h.applyingFilter("CISubtractBlendMode", parameters: [kCIInputBackgroundImageKey: ahead]))
            let dark = gain(ahead.applyingFilter("CISubtractBlendMode", parameters: [kCIInputBackgroundImageKey: h]))
                .applyingFilter("CIColorInvert")
            return lit.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: img])
                .applyingFilter("CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: dark])
                .applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: img])
        case .wiggle, .repeater, .breathe, .hop, .sway, .float, .walk:
            return img
        }
    }

    /// Red and blue pulled apart by `d` px along `angle` (chromatic aberration).
    private static func split(_ img: CIImage, _ d: Double, _ angle: Double) -> CIImage {
        func channel(_ r: Double, _ g: Double, _ b: Double, _ shift: Double) -> CIImage {
            let a = angle * .pi / 180
            return img.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
                                                                    "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0)])
                .transformed(by: CGAffineTransform(translationX: cos(a) * d * shift, y: -sin(a) * d * shift))
        }
        return channel(1, 0, 0, -1).applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: channel(0, 1, 0, 0)])
            .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: channel(0, 0, 1, 1)])
    }

    private static var cubes: [[Double]: Data] = [:]

    /// 32³ color cube: alpha 0 near the key color, ramping to 1 over `soft`.
    private static func keyCube(_ key: RGBA, _ tol: Double, _ soft: Double) -> Data {
        let id = [key.r, key.g, key.b, tol, soft]
        if let hit = cubes[id] { return hit }
        let n = 32
        var data = [Float](repeating: 0, count: n * n * n * 4)
        for b in 0..<n { for g in 0..<n { for r in 0..<n {
            let c = [Double(r), Double(g), Double(b)].map { $0 / Double(n - 1) }
            let d = sqrt(pow(c[0] - key.r, 2) + pow(c[1] - key.g, 2) + pow(c[2] - key.b, 2)) / sqrt(3)
            let a = d <= tol ? 0 : d >= tol + soft ? 1 : (d - tol) / max(soft, 1e-6)
            let o = ((b * n + g) * n + r) * 4
            data[o] = Float(c[0] * a); data[o + 1] = Float(c[1] * a); data[o + 2] = Float(c[2] * a); data[o + 3] = Float(a)
        } } }
        let out = data.withUnsafeBufferPointer { Data(buffer: $0) }
        if cubes.count > 16 { cubes.removeAll() }
        cubes[id] = out
        return out
    }
}
