import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Artwork: Equatable, Sendable {
    var thumbnail: Data
    var accent: UInt32

    /// Miniature assez légère pour tenir dans l'état de l'activité.
    /// Sans pochette locale (titres en streaming), on la cherche dans le catalogue d'Apple.
    @concurrent
    static func load(from original: Data?, track: Track) async -> Artwork? {
        if let original, let artwork = make(original) { return artwork }
        guard !track.artist.isEmpty, let remote = await download(track) else { return nil }
        return make(remote)
    }

    private static func make(_ data: Data) -> Artwork? {
        compress(data).map { Artwork(thumbnail: $0, accent: accent(of: data)) }
    }

    /// Couleur moyenne, pondérée par la saturation pour ne pas tomber sur un gris terne.
    private static func accent(of data: Data) -> UInt32 {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return 0xFFFFFF }
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.interpolationQuality = .medium
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var sum = (r: 0.0, g: 0.0, b: 0.0), total = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let (r, g, b) = (Double(pixels[index]), Double(pixels[index + 1]), Double(pixels[index + 2]))
            let high = max(r, g, b), low = min(r, g, b)
            let weight = 0.02 + (high > 0 ? (high - low) / high : 0) * (high / 255)
            sum = (sum.r + r * weight, sum.g + g * weight, sum.b + b * weight)
            total += weight
        }
        let channels = [sum.r, sum.g, sum.b].map { UInt32(min(max($0 / total, 0), 255)) }
        return channels[0] << 16 | channels[1] << 8 | channels[2]
    }

    private static func compress(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // JPEG de plus en plus petit jusqu'à passer sous 1,5 Ko (2 Ko une fois en base64).
        for (size, quality) in [(72, 0.5), (64, 0.4), (48, 0.4), (40, 0.3)] {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(destination), output.length <= 1_500 { return output as Data }
        }
        return nil
    }

    private static func download(_ track: Track) async -> Data? {
        let country = Locale.current.region?.identifier ?? "US"
        guard let url = await ArtworkCatalog.artworkURL(for: track, country: country) else { return nil }
        return try? await URLSession.shared.data(from: url).0
    }
}
