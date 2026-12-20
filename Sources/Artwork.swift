import AppKit
import CoreImage
import ImageIO

struct Artwork {
    let image: NSImage
    let tint: NSColor?
    let backdrop: NSImage?
    private static let imageContext = CIContext(options: [.useSoftwareRenderer: true])

    init?(data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1200
        ]
        guard let full = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        image = NSImage(cgImage: full, size: .zero)

        var small = options
        small[kCGImageSourceThumbnailMaxPixelSize] = 48
        if let sample = CGImageSourceCreateThumbnailAtIndex(source, 0, small as CFDictionary) {
            tint = Self.dominantColor(sample)
            let input = CIImage(cgImage: sample)
            let blurred = input.clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 3.8])
                .cropped(to: input.extent)
            backdrop = Self.imageContext.createCGImage(blurred, from: input.extent)
                .map { NSImage(cgImage: $0, size: .zero) }
        } else {
            tint = nil
            backdrop = nil
        }
    }

    private static func dominantColor(_ sample: CGImage) -> NSColor? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: sample.width, height: sample.height,
                                     bitsPerComponent: 8, bytesPerRow: sample.width * 4, space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let bitmap = canvas.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        canvas.draw(sample, in: CGRect(x: 0, y: 0, width: sample.width, height: sample.height))

        var hues = Array(repeating: (weight: 0.0, red: 0.0, green: 0.0, blue: 0.0), count: 12)
        for offset in stride(from: 0, to: sample.width * sample.height * 4, by: 4) {
            let alpha = Double(bitmap[offset + 3])
            guard alpha > 210 else { continue }
            let red = Double(bitmap[offset]) / alpha
            let green = Double(bitmap[offset + 1]) / alpha
            let blue = Double(bitmap[offset + 2]) / alpha
            let top = max(red, green, blue)
            let spread = top - min(red, green, blue)
            guard spread > 0.045, top > 0.10 else { continue }
            let hue: Double
            if top == red { hue = (green - blue) / spread }
            else if top == green { hue = 2 + (blue - red) / spread }
            else { hue = 4 + (red - green) / spread }
            let index = (Int((hue * 2).rounded()) + hues.count) % hues.count
            let weight = 0.1 + min(0.43, spread) * min(0.75, top)
            hues[index].weight += weight
            hues[index].red += red * weight
            hues[index].green += green * weight
            hues[index].blue += blue * weight
        }
        guard let dominant = hues.max(by: { $0.weight < $1.weight }),
              dominant.weight > Double(sample.width * sample.height) * 0.004 else { return nil }
        let red = dominant.red / dominant.weight
        let green = dominant.green / dominant.weight
        let blue = dominant.blue / dominant.weight
        let neutral = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        return NSColor(srgbRed: 0.72 * red + 0.28 * neutral,
                       green: 0.72 * green + 0.28 * neutral,
                       blue: 0.72 * blue + 0.28 * neutral, alpha: 1)
    }
}
