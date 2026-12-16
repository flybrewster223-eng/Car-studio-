import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UIKit
import Vision

/// Cuts the car out, evens up its size and position, and puts it on the chosen background in 4K.
struct Processor: @unchecked Sendable {
    let files: CarFiles
    let backdrop: Backdrop
    private let context = CIContext()
    private let canvas = CGRect(x: 0, y: 0, width: 3840, height: 2160)
    private let carWidth: CGFloat = 3000
    private let floorY: CGFloat = 330

    init(files: CarFiles, backdrop: Backdrop) {
        self.files = files
        self.backdrop = backdrop
    }

    private struct Cutout {
        let image: CIImage
        let box: CGRect
        let frame: CGSize
    }

    /// Returns the shots where no car was found.
    func buildAll(progress: @escaping @Sendable (Double) -> Void) -> [String] {
        let shots = Shot.all.filter { files.hasRaw($0.id) }
        var failed: [String] = []
        var boxes: [String: (box: CGRect, frame: CGSize)] = [:]
        let height = sharedHeight(shots, boxes: &boxes)

        for (n, shot) in shots.enumerated() {
            autoreleasepool {
                let ok: Bool
                if shot.isInterior || backdrop == .original {
                    ok = copyPlain(shot.id)
                } else {
                    ok = render(shot, height: height, boxes: boxes)
                }
                if !ok { failed.append(shot.id) }
            }
            progress(Double(n + 1) / Double(max(shots.count, 1)))
        }
        return failed
    }

    /// Every angle gets the same car height, so the car doesn't jump in size while it spins.
    private func sharedHeight(_ shots: [Shot], boxes: inout [String: (box: CGRect, frame: CGSize)]) -> CGFloat {
        guard backdrop != .original else { return 0 }
        var tallest: CGFloat = 1250
        for shot in shots where shot.spinIndex != nil {
            autoreleasepool {
                if let cut = cutout(shot.id, maxPixel: 1200) {
                    boxes[shot.id] = (cut.box, cut.frame)
                    tallest = min(tallest, cut.box.height * carWidth / cut.box.width)
                }
            }
        }
        return tallest
    }

    private func cutout(_ id: String, maxPixel: Int) -> Cutout? {
        guard let cg = ImageFile.cgImage(files.raw(id), maxPixel: maxPixel) else { return nil }
        let handler = VNImageRequestHandler(cgImage: cg)
        let request = VNGenerateForegroundInstanceMaskRequest()
        guard (try? handler.perform([request])) != nil, let found = request.results?.first,
              let main = largestInstance(found),
              let mask = try? found.generateScaledMaskForImage(forInstances: IndexSet(integer: main), from: handler),
              let box = boundingBox(mask) else { return nil }
        let photo = CIImage(cgImage: cg)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = photo
        blend.maskImage = CIImage(cvPixelBuffer: mask)
        blend.backgroundImage = CIImage(color: .clear).cropped(to: photo.extent)
        guard let image = blend.outputImage else { return nil }
        return Cutout(image: image, box: box, frame: photo.extent.size)
    }

    /// The biggest subject is the car. People and other cars are left out.
    private func largestInstance(_ result: VNInstanceMaskObservation) -> Int? {
        let map = result.instanceMask
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return result.allInstances.first }
        let width = CVPixelBufferGetWidth(map), height = CVPixelBufferGetHeight(map)
        let stride = CVPixelBufferGetBytesPerRow(map)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var counts = [Int](repeating: 0, count: 256)
        for y in 0..<height { for x in 0..<width { counts[Int(bytes[y * stride + x])] += 1 } }
        return result.allInstances.max { counts[min($0, 255)] < counts[min($1, 255)] }
    }

    /// Car bounds with the origin at the bottom left, as Core Image uses.
    private func boundingBox(_ mask: CVPixelBuffer) -> CGRect? {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float,
              let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        let stride = CVPixelBufferGetBytesPerRow(mask) / MemoryLayout<Float>.size
        let values = base.assumingMemoryBound(to: Float.self)
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in Swift.stride(from: 0, to: height, by: 2) {
            for x in Swift.stride(from: 0, to: width, by: 2) where values[y * stride + x] > 0.5 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX > minX, maxY > minY else { return nil }
        return CGRect(x: minX, y: height - 1 - maxY, width: maxX - minX, height: maxY - minY)
    }

    private func render(_ shot: Shot, height: CGFloat, boxes: [String: (box: CGRect, frame: CGSize)]) -> Bool {
        guard let cut = cutout(shot.id, maxPixel: 5000) else { return false }
        // Open-door shots use the closed photo's placement, so only the doors appear to move.
        var box = cut.box
        if let saved = boxes[shot.base ?? shot.id] {
            let k = cut.frame.width / saved.frame.width
            box = saved.box.applying(CGAffineTransform(scaleX: k, y: k))
        }
        let scale = height / box.height
        let move = CGAffineTransform(translationX: -box.midX, y: -box.minY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: canvas.midX, y: floorY))
        let car = cut.image.transformed(by: move, highQualityDownsample: true)

        // A soft shadow: the car's own shape, flattened onto the floor.
        let flat = CGAffineTransform(translationX: 0, y: -floorY)
            .concatenating(CGAffineTransform(scaleX: 1, y: 0.10))
            .concatenating(CGAffineTransform(translationX: 0, y: floorY - 50))
        let tint = CIFilter.colorMatrix()
        tint.inputImage = car
        tint.rVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        tint.gVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        tint.bVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        tint.aVector = CIVector(x: 0, y: 0, z: 0, w: 0.6)
        let shadow = tint.outputImage?.transformed(by: flat).applyingGaussianBlur(sigma: 24)

        var scene = background()
        if let shadow { scene = shadow.composited(over: scene) }
        scene = car.composited(over: scene)
        if shot.id == "lights" { scene = night(car: car, shadow: shadow) }
        return write(scene.cropped(to: canvas), to: files.final(shot.id))
    }

    /// Dims everything except the bright lamps.
    private func night(car: CIImage, shadow: CIImage?) -> CIImage {
        let dim = { (image: CIImage, stops: Float) -> CIImage in
            let f = CIFilter.exposureAdjust()
            f.inputImage = image
            f.ev = stops
            return f.outputImage ?? image
        }
        var scene = dim(background(), -3.2)
        if let shadow { scene = shadow.composited(over: scene) }
        let curve = CIFilter.toneCurve()
        curve.inputImage = car
        curve.point0 = CGPoint(x: 0, y: 0)
        curve.point1 = CGPoint(x: 0.4, y: 0.10)
        curve.point2 = CGPoint(x: 0.7, y: 0.28)
        curve.point3 = CGPoint(x: 0.9, y: 0.60)
        curve.point4 = CGPoint(x: 1, y: 1)
        let body = (curve.outputImage ?? car).composited(over: scene)
        let bloom = CIFilter.bloom()
        bloom.inputImage = body.cropped(to: canvas)
        bloom.radius = 60
        bloom.intensity = 0.9
        return bloom.outputImage?.cropped(to: canvas) ?? body
    }

    private func background() -> CIImage {
        switch backdrop {
        case .white: return studio(wall: (0.97, 0.90), floor: (0.86, 0.70))
        case .gray: return studio(wall: (0.62, 0.48), floor: (0.46, 0.30))
        case .dark: return studio(wall: (0.12, 0.05), floor: (0.17, 0.04))
        case .sunset:
            return split(top: CIColor(red: 0.20, green: 0.26, blue: 0.46), low: CIColor(red: 0.96, green: 0.62, blue: 0.40),
                         far: CIColor(red: 0.38, green: 0.31, blue: 0.31), near: CIColor(red: 0.16, green: 0.14, blue: 0.15))
        case .photo:
            guard let cg = ImageFile.cgImage(files.backdropPhoto, maxPixel: 4400) else {
                return studio(wall: (0.97, 0.90), floor: (0.86, 0.70))
            }
            let image = CIImage(cgImage: cg)
            let k = max(canvas.width / image.extent.width, canvas.height / image.extent.height)
            let sized = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
            return sized.transformed(by: CGAffineTransform(translationX: canvas.midX - sized.extent.midX, y: 0))
                .cropped(to: canvas)
        case .original: return CIImage(color: .white).cropped(to: canvas)
        }
    }

    private func studio(wall: (CGFloat, CGFloat), floor: (CGFloat, CGFloat)) -> CIImage {
        func gray(_ v: CGFloat) -> CIColor { CIColor(red: v, green: v, blue: v) }
        return split(top: gray(wall.0), low: gray(wall.1), far: gray(floor.0), near: gray(floor.1))
    }

    /// Wall above, floor below, with a soft line where they meet.
    private func split(top: CIColor, low: CIColor, far: CIColor, near: CIColor) -> CIImage {
        let horizon: CGFloat = 820
        func ramp(_ a: CIColor, _ ya: CGFloat, _ b: CIColor, _ yb: CGFloat) -> CIImage {
            let g = CIFilter.smoothLinearGradient()
            g.point0 = CGPoint(x: 0, y: ya); g.color0 = a
            g.point1 = CGPoint(x: 0, y: yb); g.color1 = b
            return (g.outputImage ?? CIImage(color: a)).cropped(to: canvas)
        }
        let blend = CIFilter.blendWithMask()
        blend.inputImage = ramp(low, horizon, top, canvas.height)
        blend.backgroundImage = ramp(near, 0, far, horizon)
        blend.maskImage = ramp(.black, horizon - 60, .white, horizon + 60)
        return (blend.outputImage ?? CIImage(color: top)).cropped(to: canvas)
    }

    private func copyPlain(_ id: String) -> Bool {
        guard let cg = ImageFile.cgImage(files.raw(id), maxPixel: 4032) else { return false }
        return write(CIImage(cgImage: cg), to: files.final(id))
    }

    private func write(_ image: CIImage, to url: URL) -> Bool {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return false }
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        return (try? context.writeJPEGRepresentation(of: image, to: url, colorSpace: space, options: [quality: 0.9])) != nil
    }
}
