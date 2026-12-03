import Vision
import CoreImage

enum Cutout {
    /// The photo with its background removed (the people, animals or objects in front), cropped to them, as PNG.
    /// Nil when Vision finds nothing standing out.
    static func removeBackground(_ data: Data) -> Data? {
        guard let ci = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        let req = VNGenerateForegroundInstanceMaskRequest(), h = VNImageRequestHandler(ciImage: ci)
        guard (try? h.perform([req])) != nil, let r = req.results?.first,
              let buf = try? r.generateMaskedImage(ofInstances: r.allInstances, from: h, croppedToInstancesExtent: true)
        else { return nil }
        return CIContext().pngRepresentation(of: CIImage(cvPixelBuffer: buf), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}
