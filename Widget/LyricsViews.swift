import AppKit
import SwiftUI

typealias LyricsState = LyricsAttributes.ContentState

extension LyricsState {
    /// Couleur de la pochette, éclaircie pour rester lisible sur fond noir.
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

// MARK: - Karaoké

/// Texte qui se remplit de gauche à droite pendant qu'il est chanté, une bande par mot.
/// Une mise à jour programme plusieurs mots à l'avance : chacun a son propre délai d'animation.
/// (Une `ProgressView` minutée serait plus simple, mais macOS 27.3 ne l'applique pas comme masque.)
struct KaraokeText: View {
    let segment: LyricsAttributes.Segment
    let window: LyricsAttributes.Window
    let state: LyricsState
    let font: Font
    let color: Color
    var minimumScale: CGFloat = 1

    var body: some View {
        if state.isSynced {
            label
                .foregroundStyle(.white.opacity(0.42))
                .overlay {
                    label
                        .foregroundStyle(color)
                        .mask(alignment: .leading) { fill }
                }
        } else {
            label.foregroundStyle(.white)
        }
    }

    private var label: some View {
        Text(segment.text)
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(minimumScale)
    }

    private var fill: some View {
        GeometryReader { geometry in
            ForEach(segment.strips.indices, id: \.self) { index in
                let strip = segment.strips[index]
                let start = index == 0 ? 0 : CGFloat(segment.strips[index - 1][0]) / 1000 * geometry.size.width
                let end = CGFloat(strip[0]) / 1000 * geometry.size.width
                let isSung = strip[1] < window.until
                Rectangle()
                    // Jamais tout à fait zéro : macOS ne créerait pas le masque et ne pourrait pas l'animer.
                    .scaleEffect(x: isSung ? 1 : 0.0005, anchor: .leading)
                    .animation(animation(for: strip), value: isSung)
                    // Léger débord, pour ne pas laisser de trait entre deux bandes.
                    .frame(width: max(end - start, 0) + 0.5)
                    .offset(x: start)
            }
        }
    }

    private func animation(for strip: [Int]) -> Animation {
        guard state.isPlaying else { return .linear(duration: 0.1) }
        // Un mot déjà commencé rattrape son retard : il finit à l'heure prévue, ou tout de suite.
        let start = max(strip[1], window.from)
        let end = max(strip[1] + strip[2], start + 60)
        return .linear(duration: Double(end - start) / 1000).delay(Double(start - window.from) / 1000)
    }
}

/// Barre qui avance toute seule entre deux dates.
struct TimedBar: View {
    let start: Date
    let end: Date

    var body: some View {
        ProgressView(timerInterval: start...max(end, start + 0.1), countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
    }
}

// MARK: - Barre des menus

/// macOS limite chaque zone à environ 110 pt. La largeur est fixe pour que les icônes voisines
/// ne bougent pas à chaque vers.
private let zoneWidth: CGFloat = 108
private let compactFont = Font.system(size: 12.5, weight: .semibold)

struct CompactLeading: View {
    let state: LyricsState

    var body: some View {
        if state.compact.count == 2 {
            // Version large : le vers est centré, à cheval sur les deux zones.
            CompactLine(segment: state.compact[0], state: state)
                .frame(width: zoneWidth, alignment: .trailing)
        } else {
            ArtworkView(data: state.artwork, size: 18)
        }
    }
}

struct CompactTrailing: View {
    let state: LyricsState

    var body: some View {
        if let segment = state.compact.last {
            CompactLine(segment: segment, state: state)
                .frame(width: zoneWidth, alignment: .leading)
        }
    }
}

private struct CompactLine: View {
    let segment: LyricsAttributes.Segment
    let state: LyricsState

    var body: some View {
        KaraokeText(
            segment: segment, window: state.compactWindow, state: state,
            font: compactFont, color: state.accentColor, minimumScale: 0.75
        )
        .opacity(state.isPlaying ? 1 : 0.6)
        .id(segment.id)
        .transition(.push(from: .bottom))
    }
}

// MARK: - Vue étendue

struct LyricsCard: View {
    let state: LyricsState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ArtworkView(data: state.artwork, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.title).font(.system(size: 13, weight: .semibold))
                    Text(state.artist).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
                    .foregroundStyle(state.accentColor)
                    .accessibilityLabel(state.isPlaying ? "Lecture en cours" : "En pause")
            }
            LyricsLines(state: state)
            songProgress
        }
        .foregroundStyle(.white)
        .frame(width: 372)
    }

    private var songProgress: some View {
        Group {
            if let pausedAt = state.pausedAt {
                let fraction = pausedAt.timeIntervalSince(state.start) / state.end.timeIntervalSince(state.start)
                ProgressView(value: min(max(fraction, 0), 1)).progressViewStyle(.linear)
            } else {
                TimedBar(start: state.start, end: state.end)
            }
        }
        .tint(.white.opacity(0.7))
        .scaleEffect(y: 0.6)
    }
}

private struct LyricsLines: View {
    let state: LyricsState

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(state.previous.enumerated()), id: \.element.id) { position, row in
                neighbour(row, opacity: position == state.previous.count - 1 ? 0.35 : 0.2)
            }
            VStack(alignment: .leading, spacing: 1) {
                ForEach(state.current) { segment in
                    KaraokeText(
                        segment: segment, window: state.currentWindow, state: state,
                        font: .system(size: 22, weight: .bold), color: .white, minimumScale: 0.7
                    )
                }
            }
            .padding(.vertical, 2)
            .id(state.currentID)
            .transition(.push(from: .bottom))
            ForEach(Array(state.next.enumerated()), id: \.element.id) { position, row in
                neighbour(row, opacity: max(0.6 - Double(position) * 0.04, 0.35))
            }
        }
        // Hauteur fixe : la fenêtre ne change pas de taille à chaque vers.
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: state.isSynced ? 16 : 0)
            }
        }
    }

    private var height: CGFloat? { state.isSynced ? 292 : nil }

    private func neighbour(_ row: LyricsAttributes.Row, opacity: Double) -> some View {
        Text(row.text)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white.opacity(opacity))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .id(row.id)
            .transition(.push(from: .bottom))
    }
}

/// Fond aux couleurs de la pochette, assombri pour garder le texte lisible.
struct ArtworkBackdrop: View {
    let state: LyricsState

    var body: some View {
        ZStack {
            Color.black
            if let image = Self.colorWash(from: state.artwork) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .saturation(1.3)
                Color.black.opacity(0.5)
            }
        }
    }

    /// Réduit la pochette à quelques couleurs, puis l'agrandit : un flou total, sans filtre.
    private static func colorWash(from data: Data?) -> CGImage? {
        guard let data, let image = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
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
