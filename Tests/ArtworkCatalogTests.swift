import Foundation
import Testing

struct ArtworkCatalogTests {
    private let track = Track(title: "Les voix dans ma tête", artist: "BEN plg", album: "Réalité Rap Musique, Vol. 3", duration: 246.047)

    private func song(_ title: String, _ artist: String, _ album: String, _ seconds: Double) -> CatalogSong {
        CatalogSong(trackName: title, artistName: artist, collectionName: album, trackTimeMillis: seconds * 1000,
                    artworkUrl100: URL(string: "https://example.com/a.jpg"))
    }

    @Test func rejectsOtherSongs() {
        let songs = [
            song("Histoire sans fin", "BEN plg & MATHILDE", "Histoire sans fin - Single", 209),
            song("Les voix dans ma tête", "Souleymane Diamanka", "L'hiver peul", 246),
            song("Les voix dans ma tête", "BEN plg", "Live", 300),
        ]
        #expect(ArtworkCatalog.bestMatch(for: track, in: songs) == nil)
    }

    @Test func prefersSameAlbum() {
        let single = song("Les voix dans ma tête", "BEN plg", "Les voix dans ma tête - Single", 246)
        let album = song("Les voix dans ma tete", "Ben PLG", "Réalité Rap Musique, Vol. 3", 246)
        #expect(ArtworkCatalog.bestMatch(for: track, in: [single, album]) == album)
        #expect(ArtworkCatalog.bestMatch(for: track, in: [single]) == single)
    }

    @Test func readsSongIDsFromPage() {
        let html = #"<a href="https://music.apple.com/fr/album/un/12?i=34"></a>"url":"https://music.apple.com/fr/album/un/12?i=34" /album/deux/56 /album/trois/7?i=89""#
        #expect(ArtworkCatalog.songIDs(inPage: html) == ["34", "89"])
    }
}
