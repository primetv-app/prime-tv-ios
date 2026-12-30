import XCTest
@testable import PrimeTV

/// Test logica pura: classificazione (sport mai in Serie TV),
/// parsing M3U, ordinamento ultimi aggiunti, rinnovo senza password.
/// Solo dati finti: nessun server reale viene contattato.
final class LogicTests: XCTestCase {

    private func type(_ name: String, _ group: String, _ url: String) -> ItemType {
        let ep = Logic.parseEpisode(name)
        return Logic.classifyType(name: name, group: group, url: url,
                                  episodePattern: ep != nil)
    }

    func testSportStaysLive() {
        // Serie A/B/C, calcio, basket: Live, mai Serie TV/Film,
        // anche con gruppo o segmento URL sbagliati.
        XCTAssertEqual(type("Serie A TIM", "Serie TV", "http://x/series/u/p/1.ts"), .live)
        XCTAssertEqual(type("Calcio Serie B", "Film", "http://x/movie/u/p/2.ts"), .live)
        XCTAssertEqual(type("Basket Eurolega", "Serie TV", "http://x/series/u/p/3.m3u8"), .live)
        XCTAssertEqual(type("Sky Sport 24", "Cinema", "http://x/movie/u/p/4.ts"), .live)
        XCTAssertEqual(type("DAZN 1", "Serie TV", "http://x/series/u/p/5.ts"), .live)
        XCTAssertEqual(type("Champions League", "VOD", "http://x/movie/u/p/6.ts"), .live)
    }

    func testKnownChannelsLive() {
        XCTAssertEqual(type("Sky Cinema Uno", "Film", "http://x/movie/u/p/1.ts"), .live)
        XCTAssertEqual(type("Sky TG24", "News", "http://x/live/u/p/2.ts"), .live)
        XCTAssertEqual(type("Rai 1 HD", "Italia", "http://x/live/u/p/3.m3u8"), .live)
        XCTAssertEqual(type("Canale 5", "Generalisti", "http://x/4.ts"), .live)
    }

    func testEpisodeStaysSeries() {
        // Episodio vero con parola sport nel titolo: resta Serie TV.
        XCTAssertEqual(type("Calcio Totale S01E02", "Serie TV", "http://x/series/u/p/9.mp4"), .serie)
        XCTAssertEqual(type("La Casa S02E05", "Serie TV", "http://x/series/u/p/10.mkv"), .serie)
        XCTAssertEqual(type("Dark Stagione 1 Episodio 3", "", "http://x/11.mp4"), .serie)
        let ep = Logic.parseEpisode("La Casa di Carta S02E05")
        XCTAssertEqual(ep?.seriesName, "La Casa di Carta")
        XCTAssertEqual(ep?.season, 2)
        XCTAssertEqual(ep?.episode, 5)
    }

    func testFilmAndSeriesSegments() {
        XCTAssertEqual(type("Un Film Qualsiasi", "Film 2024", "http://x/movie/u/p/100.mp4"), .film)
        XCTAssertEqual(type("Titolo", "Serie TV Italia", "http://x/series/u/p/101.mp4"), .serie)
        XCTAssertEqual(type("Titolo", "VOD", "http://x/u/p/102.mkv"), .film)
        XCTAssertEqual(type("Canale", "Live Italia", "http://x/u/p/103.ts"), .live)
    }

    func testParseM3U() {
        let playlist = """
        #EXTM3U
        #EXTINF:-1 tvg-id="rai1.it" tvg-logo="http://img/rai1.png" group-title="Italia",Rai 1 HD
        http://server/live/user/pass/1.m3u8
        #EXTINF:-1 tvg-id="500" group-title="Film" added="1735689600",Film Nuovo
        http://server/movie/user/pass/500.mp4
        #EXTINF:-1 group-title="Serie TV",Serie Bella S01E01
        http://server/series/user/pass/900.mp4
        #EXTINF:-1 group-title="Serie TV",Serie Bella S01E02
        http://server/series/user/pass/901.mp4
        #EXTINF:-1 group-title="Sport",Serie A Live
        http://server/live/user/pass/2.m3u8
        """
        let result = Logic.parseM3U(Data(playlist.utf8))
        XCTAssertTrue(result.sawExtM3u)
        XCTAssertEqual(result.items.count, 5)
        XCTAssertEqual(result.live, 2)
        XCTAssertEqual(result.film, 1)
        XCTAssertEqual(result.serie, 2)
        XCTAssertEqual(result.items[1].addedAt, 1_735_689_600_000)
        let groups = Logic.groupSeries(result.items)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.episodes.count, 2)
    }

    func testLatestOrdering() {
        func film(_ name: String, added: Int64, id: String, pos: Int) -> CatalogItem {
            CatalogItem(name: name, group: "Film", logo: "",
                        url: "http://x/movie/u/p/\(id).mp4", type: .film,
                        seriesName: "", season: -1, episode: -1,
                        extId: id, addedAt: added, position: pos)
        }
        let items = [
            film("Vecchio con data", added: 1_700_000_000_000, id: "10", pos: 0),
            film("Nuovo con data", added: 1_735_689_600_000, id: "11", pos: 1),
            film("Senza data ID alto", added: 0, id: "999", pos: 2),
            film("Senza data ID basso", added: 0, id: "5", pos: 3),
        ]
        let latest = Logic.latestFilms(items)
        XCTAssertEqual(latest.map(\.name),
                       ["Nuovo con data", "Vecchio con data",
                        "Senza data ID alto", "Senza data ID basso"])
    }

    func testParseAddedAt() {
        XCTAssertEqual(Logic.parseAddedAt("1735689600"), 1_735_689_600_000)
        XCTAssertEqual(Logic.parseAddedAt("1735689600000"), 1_735_689_600_000)
        XCTAssertGreaterThan(Logic.parseAddedAt("2025-01-01"), 0)
        XCTAssertGreaterThan(Logic.parseAddedAt("01/01/2025"), 0)
        XCTAssertEqual(Logic.parseAddedAt("31/02/2025"), 0)
        XCTAssertEqual(Logic.parseAddedAt(""), 0)
        XCTAssertEqual(Logic.parseAddedAt(nil), 0)
        XCTAssertEqual(Logic.parseAddedAt("123"), 0)
    }

    func testRenewalMessageNeverContainsPassword() {
        let now = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 UTC
        let expiry: Int64 = 1_768_262_400 // +12 giorni circa
        let message = Logic.renewalMessage(username: "utente_prova",
                                           expDateSec: expiry,
                                           duration: "3 mesi", now: now)
        XCTAssertTrue(message.contains("utente_prova"))
        XCTAssertTrue(message.contains("3 mesi"))
        XCTAssertFalse(message.lowercased().contains("password"))
        let url = Logic.telegramRenewalURL(message: message)
        XCTAssertTrue(url?.absoluteString.hasPrefix("https://t.me/Gngeo00?text=") ?? false)
        XCTAssertFalse(url?.absoluteString.contains(" ") ?? true)
        // Durata non valida -> ripiego 1 mese; username vuoto -> generico.
        XCTAssertTrue(Logic.renewalMessage(username: "", expDateSec: 0,
                                           duration: "99 anni", now: now)
            .contains("1 mese"))
    }

    func testXtreamURLAndVariants() {
        let url = Logic.xtreamPlaylistURL(server: "server.example:8080/",
                                          username: "utente prova",
                                          password: "p@ss word")
        XCTAssertTrue(url.hasPrefix("http://server.example:8080/get.php?"))
        XCTAssertTrue(url.contains("type=m3u_plus&output=m3u8"))
        XCTAssertFalse(url.contains(" "))
        XCTAssertEqual(Logic.hlsVariant(of: "http://x/live/u/p/1.ts"),
                       "http://x/live/u/p/1.m3u8")
        XCTAssertNil(Logic.hlsVariant(of: "http://x/movie/u/p/1.mp4"))
        XCTAssertTrue(Logic.isUnsupportedOnIOS("http://x/movie/u/p/1.mkv"))
        XCTAssertFalse(Logic.isUnsupportedOnIOS("http://x/movie/u/p/1.mp4"))
    }

    func testExpiryLabel() {
        XCTAssertEqual(Logic.expiryLabel(expDateSec: 0), "Scadenza non disponibile")
        let now = Date(timeIntervalSince1970: 1_767_225_600)
        let label = Logic.expiryLabel(expDateSec: 1_768_262_400, now: now)
        XCTAssertTrue(label.contains("Scadenza:"))
        XCTAssertTrue(Logic.expiryIsWarning(expDateSec: 1_767_225_600 + 3 * 86_400,
                                            now: now))
    }
}
