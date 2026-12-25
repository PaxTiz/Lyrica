import AppKit
import SwiftUI

extension LyricsState {
    var accentColor: Color {
        guard let accent else { return .white }
        let color = NSColor(
            srgbRed: CGFloat(accent >> 16 & 0xFF) / 255,
            green: CGFloat(accent >> 8 & 0xFF) / 255,
            blue: CGFloat(accent & 0xFF) / 255,
            alpha: 1
        )
        return Color(hue: color.hueComponent, saturation: min(color.saturationComponent, 0.45), brightness: 1)
    }
}

struct ArtworkView: View {
    let data: Data?
    let size: CGFloat

    var body: some View {
        Group {
            if let data, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.6))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.22))
        .accessibilityHidden(true)
    }
}

struct ArtworkBackdrop: View {
    let artwork: Data?

    var body: some View {
        ZStack {
            Color.black
            if let image = colorWash {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .saturation(1.3)
                Color.black.opacity(0.5)
            }
        }
    }

    /// Shrinks the artwork to a few pixels, then enlarges it: a strong blur without any filter.
    private var colorWash: CGImage? {
        guard let artwork,
              let image = NSImage(data: artwork)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }
        return [4, 12, 36, 108].reduce(Optional(image)) { image, side in
            guard let image, let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return nil }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return context.makeImage()
        }
    }
}
