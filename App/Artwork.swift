import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Artwork {
    var thumbnail: Data
    var accent: UInt32

    @concurrent
    static func load(from original: Data?, track: Track) async -> Artwork? {
        if let original, let artwork = Artwork(original) { return artwork }
        guard !track.artist.isEmpty else { return nil }
        let country = Locale.current.region?.identifier ?? "US"
        guard let url = await ArtworkCatalog.artworkURL(for: track, country: country),
              let data = try? await URLSession.shared.data(from: url).0 else { return nil }
        return Artwork(data)
    }

    private init?(_ data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = Self.thumbnail(of: source) else { return nil }
        self.thumbnail = thumbnail
        accent = Self.accent(of: source)
    }

    /// Limited to 1.5 KB (2 KB in base64) to fit in the activity's state.
    private static func thumbnail(of source: CGImageSource) -> Data? {
        for (size, quality) in [(72, 0.5), (64, 0.4), (48, 0.4), (40, 0.3)] {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
            ]
            let output = NSMutableData()
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(destination), output.length <= 1_500 { return output as Data }
        }
        return nil
    }

    /// Average color, weighted by saturation to avoid a dull gray.
    private static func accent(of source: CGImageSource) -> UInt32 {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return 0xFFFFFF }
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.interpolationQuality = .medium
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }

        var sums = [0.0, 0.0, 0.0]
        var total = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let channels = pixels[index..<index + 3].map(Double.init)
            let high = channels.max()!, low = channels.min()!
            let saturation = high > 0 ? (high - low) / high : 0
            let weight = 0.02 + saturation * (high / 255)
            for channel in 0..<3 { sums[channel] += channels[channel] * weight }
            total += weight
        }
        return sums.reduce(0) { $0 << 8 | UInt32(min(max($1 / total, 0), 255)) }
    }
}
