import Foundation

// Logica pura PRIME TV (niente SwiftUI/UIKit): parsing M3U,
// classificazione Live/Film/Serie TV, ordinamento "ultimi aggiunti",
// messaggio rinnovo Telegram. Porting fedele della logica Android
// (M3uParser.java, V31Logic.java, AccountExpiry.java), testabile
// con XCTest e, dove disponibile, con swift su Linux.

enum ItemType: Int, Codable, Hashable {
    case live = 0
    case film = 1
    case serie = 2

    var label: String {
        switch self {
        case .live: return "Live"
        case .film: return "Film"
        case .serie: return "Serie TV"
        }
    }
}

struct CatalogItem: Codable, Identifiable, Hashable {
    var name: String
    var group: String
    var logo: String
    var url: String
    var type: ItemType
    var seriesName: String
    var season: Int   // -1 sconosciuta
    var episode: Int  // -1 sconosciuto
    var extId: String // tvg-id
    var addedAt: Int64 // epoch ms, 0 = non fornito dalla playlist
    var position: Int  // ordine nel catalogo

    /// ID stabile dall'URL (FNV-1a 64): preferiti/recenti/nascosti
    /// sopravvivono agli aggiornamenti contenuti.
    var id: String { Logic.stableId(for: url) }

    var numericId: Int64 { Logic.numericCatalogId(extId: extId, url: url) }

    var streamURL: URL? { URL(string: url) }
    var logoURL: URL? { logo.isEmpty ? nil : URL(string: logo) }
}

struct SeriesGroup: Identifiable, Hashable {
    var name: String
    var episodes: [CatalogItem]

    var id: String { "serie:" + Logic.normText(name) }
    var posterURL: URL? { episodes.first(where: { !$0.logo.isEmpty })?.logoURL }
    var group: String { episodes.first?.group ?? "" }
    /// Recentenza della serie = episodio aggiunto più di recente.
    var newestAddedAt: Int64 { episodes.map(\.addedAt).max() ?? 0 }
    var newestNumericId: Int64 { episodes.map(\.numericId).max() ?? -1 }
    var newestPosition: Int { episodes.map(\.position).max() ?? 0 }

    static func == (lhs: SeriesGroup, rhs: SeriesGroup) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum Logic {

    // MARK: - ID stabile

    static func stableId(for url: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in url.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    // MARK: - Parsing M3U (streaming su Data, playlist enormi)

    struct ParseResult {
        var items: [CatalogItem] = []
        var live = 0
        var film = 0
        var serie = 0
        var sawExtM3u = false
    }

    static func parseM3U(_ data: Data,
                         progress: ((Int) -> Void)? = nil) -> ParseResult {
        var result = ParseResult()
        var pendingName: String?
        var pendingGroup: String?
        var pendingLogo: String?
        var pendingExtId: String?
        var pendingAddedAt: Int64 = 0
        var position = 0

        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            let bytes = base.assumingMemoryBound(to: UInt8.self)
            let count = raw.count
            var start = 0
            var i = 0
            while i <= count {
                if i == count || bytes[i] == 0x0A { // \n
                    var end = i
                    if end > start && bytes[end - 1] == 0x0D { end -= 1 } // \r
                    if end > start {
                        let slice = Data(bytes: bytes + start, count: end - start)
                        if let rawLine = String(data: slice, encoding: .utf8) {
                            let line = rawLine.trimmingCharacters(in: .whitespaces)
                            if !line.isEmpty {
                                if line.hasPrefix("#EXTM3U") {
                                    result.sawExtM3u = true
                                } else if line.hasPrefix("#EXTINF") {
                                    pendingName = extractName(line)
                                    pendingGroup = attr(line, "group-title")
                                    pendingLogo = attr(line, "tvg-logo") ?? attr(line, "logo")
                                    pendingExtId = attr(line, "tvg-id")
                                    pendingAddedAt = addedAtAttr(line)
                                } else if line.hasPrefix("#") {
                                    if line.hasPrefix("#EXTGRP:"), pendingGroup == nil {
                                        pendingGroup = String(line.dropFirst("#EXTGRP:".count))
                                            .trimmingCharacters(in: .whitespaces)
                                    }
                                } else if pendingName != nil || isStreamUrl(line) {
                                    let name = pendingName ?? nameFromUrl(line)
                                    let item = classify(name: name,
                                                        group: pendingGroup ?? "",
                                                        logo: pendingLogo ?? "",
                                                        url: line,
                                                        extId: pendingExtId ?? "",
                                                        addedAt: pendingAddedAt,
                                                        position: position)
                                    result.items.append(item)
                                    position += 1
                                    switch item.type {
                                    case .live: result.live += 1
                                    case .film: result.film += 1
                                    case .serie: result.serie += 1
                                    }
                                    if position % 2000 == 0 { progress?(position) }
                                    pendingName = nil
                                    pendingGroup = nil
                                    pendingLogo = nil
                                    pendingExtId = nil
                                    pendingAddedAt = 0
                                }
                            }
                        }
                    }
                    start = i + 1
                }
                i += 1
            }
        }
        progress?(position)
        return result
    }

    static func isStreamUrl(_ s: String) -> Bool {
        let l = s.lowercased()
        return l.hasPrefix("http://") || l.hasPrefix("https://")
            || l.hasPrefix("rtmp://") || l.hasPrefix("rtsp://")
    }

    static func nameFromUrl(_ url: String) -> String {
        var u = url
        if let q = u.firstIndex(of: "?") { u = String(u[..<q]) }
        if let slash = u.lastIndex(of: "/"), slash < u.index(before: u.endIndex) {
            u = String(u[u.index(after: slash)...])
        }
        return u
    }

    /// Nome dopo l'ultima virgola fuori dalle virgolette.
    static func extractName(_ extinf: String) -> String {
        var inQuotes = false
        var lastComma: String.Index?
        for idx in extinf.indices {
            let c = extinf[idx]
            if c == "\"" { inQuotes.toggle() }
            else if c == "," && !inQuotes { lastComma = idx }
        }
        if let comma = lastComma {
            let rest = extinf[extinf.index(after: comma)...]
                .trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { return rest }
        }
        return attr(extinf, "tvg-name") ?? "Senza nome"
    }

    static func attr(_ line: String, _ key: String) -> String? {
        let needle = key + "=\""
        guard let range = line.range(of: needle, options: .caseInsensitive) else { return nil }
        let rest = line[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let value = rest[..<end].trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    /// Data aggiunta/modifica reale se esposta come attributo EXTINF.
    /// Le date di uscita non sono date di aggiunta: non usate.
    static func addedAtAttr(_ line: String) -> Int64 {
        let keys = ["added", "added-at", "added_at", "date-added", "date_added",
                    "last-modified", "last_modified", "modified",
                    "updated-at", "updated_at", "updated"]
        for key in keys {
            let value = parseAddedAt(attr(line, key))
            if value > 0 { return value }
        }
        return 0
    }

    // MARK: - Date aggiunta (V31Logic)

    private static let minPlausibleMs: Int64 = 946_684_800_000   // 2000-01-01 UTC
    private static let maxPlausibleMs: Int64 = 4_102_444_800_000 // 2100-01-01 UTC

    static func parseAddedAt(_ raw: String?) -> Int64 {
        guard let raw = raw else { return 0 }
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return 0 }
        if isUnsignedNumber(s), let v = Int64(s) {
            let ms = v < 100_000_000_000 ? v * 1000 : v
            return plausible(ms) ? ms : 0
        }
        let chars = Array(s)
        // ISO: 2026-12-30 [17:47:03]
        if chars.count >= 10, chars[4] == "-", chars[7] == "-" {
            let year = digits(chars, 0, 4), month = digits(chars, 5, 2), day = digits(chars, 8, 2)
            var hour = 0, minute = 0, second = 0
            if chars.count >= 19, chars[10] == " " || chars[10] == "T",
               chars[13] == ":", chars[16] == ":" {
                hour = digits(chars, 11, 2); minute = digits(chars, 14, 2); second = digits(chars, 17, 2)
            }
            return toEpochMs(year, month, day, hour, minute, second)
        }
        // Italiano: 30/12/2026 [17:47:03]
        if chars.count >= 10, chars[2] == "/", chars[5] == "/" {
            let day = digits(chars, 0, 2), month = digits(chars, 3, 2), year = digits(chars, 6, 4)
            var hour = 0, minute = 0, second = 0
            if chars.count >= 19, chars[10] == " ", chars[13] == ":", chars[16] == ":" {
                hour = digits(chars, 11, 2); minute = digits(chars, 14, 2); second = digits(chars, 17, 2)
            }
            return toEpochMs(year, month, day, hour, minute, second)
        }
        return 0
    }

    private static func plausible(_ ms: Int64) -> Bool {
        ms >= minPlausibleMs && ms <= maxPlausibleMs
    }

    static func isUnsignedNumber(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 16 && s.allSatisfy { $0.isNumber && $0.isASCII }
    }

    private static func digits(_ chars: [Character], _ start: Int, _ len: Int) -> Int {
        guard start + len <= chars.count else { return -1 }
        var value = 0
        for i in start..<(start + len) {
            guard let d = chars[i].wholeNumberValue, chars[i].isASCII else { return -1 }
            value = value * 10 + d
        }
        return value
    }

    private static func toEpochMs(_ year: Int, _ month: Int, _ day: Int,
                                  _ hour: Int, _ minute: Int, _ second: Int) -> Int64 {
        guard (2000...2100).contains(year), (1...12).contains(month),
              (1...31).contains(day), (0...23).contains(hour),
              (0...59).contains(minute), (0...59).contains(second) else { return 0 }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.day = day
        comps.hour = hour; comps.minute = minute; comps.second = second
        guard let date = cal.date(from: comps) else { return 0 }
        // Rifiuta date impossibili normalizzate (es. 31/02 -> 03/03).
        let back = cal.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else { return 0 }
        let ms = Int64(date.timeIntervalSince1970 * 1000)
        return plausible(ms) ? ms : 0
    }

    /// ID numerico per il ripiego ordinamento: tvg-id numerico,
    /// altrimenti numero finale del percorso URL (Xtream .../12345.mp4).
    /// La query string non viene letta (niente credenziali nell'ordine).
    static func numericCatalogId(extId: String, url: String) -> Int64 {
        if let fromExt = parsePositiveLong(extId) { return fromExt }
        var path = url
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        var stem = last
        if let dot = last.lastIndex(of: ".") { stem = String(last[..<dot]) }
        return parsePositiveLong(stem) ?? -1
    }

    private static func parsePositiveLong(_ raw: String) -> Int64? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard isUnsignedNumber(s), let v = Int64(s), v > 0 else { return nil }
        return v
    }

    /// true se A è più recente di B: data reale, poi ID numerico
    /// più alto, poi ordine inverso del catalogo. Nessuna data inventata.
    static func isNewer(addedA: Int64, numericA: Int64, positionA: Int,
                        addedB: Int64, numericB: Int64, positionB: Int) -> Bool {
        let datedA = addedA > 0, datedB = addedB > 0
        if datedA != datedB { return datedA }
        if datedA && addedA != addedB { return addedA > addedB }
        if numericA != numericB { return numericA > numericB }
        return positionA > positionB
    }

    // MARK: - Classificazione Live/Film/Serie TV (come Android v2.6+)

    static func classify(name: String, group: String, logo: String, url: String,
                         extId: String, addedAt: Int64, position: Int) -> CatalogItem {
        let ep = parseEpisode(name)
        let type = classifyType(name: name, group: group, url: url,
                                episodePattern: ep != nil)
        var seriesName = ""
        var season = -1
        var episode = -1
        if type == .serie {
            if let ep = ep {
                seriesName = ep.seriesName
                season = ep.season
                episode = ep.episode
            } else {
                seriesName = cleanSeriesName(name)
            }
            if seriesName.isEmpty { seriesName = name }
        }
        return CatalogItem(name: name, group: group, logo: logo, url: url,
                           type: type, seriesName: seriesName,
                           season: season, episode: episode,
                           extId: extId, addedAt: addedAt, position: position)
    }

    static func classifyType(name: String, group: String, url: String,
                             episodePattern: Bool) -> ItemType {
        var path = url
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
        let lowerPath = path.lowercased()
        let segLive = lowerPath.contains("/live/")
        let segMovie = lowerPath.contains("/movie/")
        let segSeries = lowerPath.contains("/series/")
        let g = normText(group)
        let n = normText(name)
        let ext = fileExtension(path).lowercased()
        let vodExt = ["mp4", "mkv", "avi", "mov", "webm", "mpg", "mpeg"].contains(ext)
        let liveExt = ["ts", "m3u8", "m3u"].contains(ext)

        if segLive { return .live }
        // Episodio vero: Serie TV anche con parola sport nel titolo.
        if episodePattern && (!segMovie || isSportChannel(g, n) || isKnownLiveChannel(n)) {
            return .serie
        }
        // Sport/canali live vincono su "serie"/"cinema" generici e su
        // segmenti /movie/ /series/ sbagliati alla fonte.
        if isSportChannel(g, n) || isKnownLiveChannel(n) || isLiveGroup(g) {
            return .live
        }
        if hasWeakSport(n) && !segMovie && !(vodExt && isFilmText(g)) {
            return .live
        }
        if liveExt && (hasStrongSport(g) || hasStrongSport(n)
                        || hasWeakSport(g) || hasWeakSport(n)) {
            return .live
        }
        if segMovie { return .film }
        if segSeries { return .serie }
        if isSeriesText(g) || isSeriesText(n) { return .serie }
        if isFilmText(g) {
            if liveExt && hasWeakSport(n) { return .live }
            return .film
        }
        if hasWeakSport(g) || hasWeakSport(n) {
            if vodExt && isFilmText(n) { return .film }
            return .live
        }
        if isFilmText(n) && vodExt { return .film }
        if vodExt { return episodePattern ? .serie : .film }
        if liveExt { return .live }
        return episodePattern ? .serie : .live
    }

    /// Minuscolo, solo lettere/numeri/spazi singoli, spazi ai bordi.
    static func normText(_ s: String) -> String {
        if s.isEmpty { return "  " }
        var out = " "
        var lastSpace = true
        for ch in s.lowercased() {
            var c = ch
            switch c {
            case "à", "á", "â": c = "a"
            case "è", "é", "ê": c = "e"
            case "ì", "í": c = "i"
            case "ò", "ó": c = "o"
            case "ù", "ú": c = "u"
            default: break
            }
            let keep = (c >= "a" && c <= "z") || (c >= "0" && c <= "9") || c == "+"
            if keep {
                out.append(c)
                lastSpace = false
            } else if !lastSpace {
                out.append(" ")
                lastSpace = true
            }
        }
        if !lastSpace { out.append(" ") }
        return out
    }

    private static func hasPhrase(_ norm: String, _ phrases: [String]) -> Bool {
        phrases.contains { norm.contains(" " + $0 + " ") }
    }

    private static func hasTokenPrefix(_ norm: String, _ prefixes: [String]) -> Bool {
        prefixes.contains { norm.contains(" " + $0) }
    }

    private static func hasStrongSport(_ norm: String) -> Bool {
        hasPhrase(norm, ["serie a", "serie b", "serie c", "lega serie a",
                         "lega serie b", "serie a femminile", "serie b femminile",
                         "champions league", "premier league", "bundesliga",
                         "la liga", "ligue 1", "europa league", "conference league",
                         "sky sport", "formula 1", "formula1", "motogp", "moto gp",
                         "eurolega", "euroleague", "nba", "coppa italia",
                         "superbike", "grand prix", "gran premio"])
            || hasTokenPrefix(norm, ["dazn", "eurosport"])
    }

    private static func hasWeakSport(_ norm: String) -> Bool {
        hasPhrase(norm, ["calcio", "football", "soccer", "basket", "basketball",
                         "pallavolo", "volleyball", "volley", "tennis", "sport",
                         "sports", "atp", "wta", "ufc", "mma", "boxe", "boxing",
                         "wrestling", "olimpiadi", "olympics", "f1"])
    }

    private static func isSportChannel(_ g: String, _ n: String) -> Bool {
        hasStrongSport(g) || hasStrongSport(n) || hasWeakSport(g)
    }

    private static func isKnownLiveChannel(_ n: String) -> Bool {
        hasPhrase(n, ["sky uno", "sky serie", "sky cinema", "sky tg24",
                      "sky tg 24", "sky sport", "rai 1", "rai 2", "rai 3",
                      "rai1", "rai2", "rai3", "rainews", "rai news",
                      "canale 5", "canale5", "italia 1", "italia1",
                      "rete 4", "rete4", "la7", "la 7", "tv8", "nove",
                      "real time", "dmax", "cielo", "iris", "cine34",
                      "focus", "giallo", "boing", "frisbee", "k2",
                      "tg24", "tg 24", "euronews", "mediaset"])
            || hasTokenPrefix(n, ["dazn", "eurosport"])
    }

    private static func isLiveGroup(_ g: String) -> Bool {
        if hasPhrase(g, ["live action"]) { return false }
        return hasPhrase(g, ["live", "canali", "canale", "channels", "channel",
                             "diretta", "dirette", "news", "notizie", "tv live",
                             "live tv", "televisione", "generalisti"])
    }

    private static func isSeriesText(_ norm: String) -> Bool {
        hasPhrase(norm, ["serie tv", "series", "tv show", "tv shows", "telefilm",
                         "fiction", "stagione", "stagioni", "season", "seasons"])
            || hasTokenPrefix(norm, ["telefilm"])
    }

    private static func isFilmText(_ norm: String) -> Bool {
        hasPhrase(norm, ["film", "movie", "movies", "vod", "cinema", "pellicole"])
            || hasTokenPrefix(norm, ["pellicol"])
    }

    static func fileExtension(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/"),
              let dot = path.lastIndex(of: "."),
              dot > slash else {
            if let dot = path.lastIndex(of: "."),
               path.distance(from: dot, to: path.endIndex) <= 6 {
                return String(path[path.index(after: dot)...])
            }
            return ""
        }
        let ext = path[path.index(after: dot)...]
        return ext.count <= 5 ? String(ext) : ""
    }

    // MARK: - Episodi

    struct Episode {
        var seriesName: String
        var season: Int
        var episode: Int
    }

    private static let reSE = try! NSRegularExpression(
        pattern: #"\bS(\d{1,2})\s*[.\-_ ]?\s*E(\d{1,3})\b"#, options: .caseInsensitive)
    private static let reX = try! NSRegularExpression(
        pattern: #"(?:^|[\s\-\(\[])0?(\d{1,2})x(\d{1,3})\b"#, options: .caseInsensitive)
    private static let reIT = try! NSRegularExpression(
        pattern: #"stagione\s*(\d{1,2})\D{0,12}episodio\s*(\d{1,3})"#,
        options: .caseInsensitive)
    private static let reEpOnly = try! NSRegularExpression(
        pattern: #"\bepisodio\s*(\d{1,3})\b"#, options: .caseInsensitive)

    static func parseEpisode(_ name: String) -> Episode? {
        guard name.contains(where: { $0.isNumber }) else { return nil }
        let ns = name as NSString
        let full = NSRange(location: 0, length: ns.length)
        for regex in [reSE, reIT, reX] {
            if let m = regex.firstMatch(in: name, range: full),
               m.numberOfRanges >= 3 {
                let season = Int(ns.substring(with: m.range(at: 1))) ?? -1
                let episode = Int(ns.substring(with: m.range(at: 2))) ?? -1
                return makeEpisode(name: name, patternStart: m.range.location,
                                   season: season, episode: episode)
            }
        }
        if let m = reEpOnly.firstMatch(in: name, range: full),
           m.numberOfRanges >= 2 {
            let episode = Int(ns.substring(with: m.range(at: 1))) ?? -1
            return makeEpisode(name: name, patternStart: m.range.location,
                               season: -1, episode: episode)
        }
        return nil
    }

    private static func makeEpisode(name: String, patternStart: Int,
                                    season: Int, episode: Int) -> Episode {
        let ns = name as NSString
        var seriesName = cleanSeriesName(ns.substring(to: min(patternStart, ns.length)))
        if seriesName.isEmpty { seriesName = cleanSeriesName(name) }
        return Episode(seriesName: seriesName, season: season, episode: episode)
    }

    static func cleanSeriesName(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        let suffixes = ["[hd]", "[fhd]", "[4k]", "[sd]", "[ita]", "[sub ita]"]
        var changed = true
        while changed {
            changed = false
            while let last = t.last, " \t-–—:|".contains(last) {
                t.removeLast()
                changed = true
            }
            let lower = t.lowercased()
            for suffix in suffixes where lower.hasSuffix(suffix) {
                t = String(t.dropLast(suffix.count))
                    .trimmingCharacters(in: .whitespaces)
                changed = true
            }
        }
        return t
    }

    // MARK: - Raggruppamento serie e Home

    static func groupSeries(_ items: [CatalogItem]) -> [SeriesGroup] {
        var byKey: [String: SeriesGroup] = [:]
        var order: [String] = []
        for item in items where item.type == .serie {
            let key = normText(item.seriesName)
            if byKey[key] == nil {
                byKey[key] = SeriesGroup(name: item.seriesName, episodes: [])
                order.append(key)
            }
            byKey[key]?.episodes.append(item)
        }
        return order.compactMap { key in
            guard var group = byKey[key] else { return nil }
            group.episodes.sort {
                ($0.season, $0.episode, $0.position) < ($1.season, $1.episode, $1.position)
            }
            return group
        }
    }

    static let homeRowLimit = 30

    static func latestFilms(_ items: [CatalogItem], limit: Int = homeRowLimit) -> [CatalogItem] {
        topNewest(items.filter { $0.type == .film }, limit: limit) {
            ($0.addedAt, $0.numericId, $0.position)
        }
    }

    static func latestSeries(_ items: [CatalogItem], limit: Int = homeRowLimit) -> [SeriesGroup] {
        topNewest(groupSeries(items), limit: limit) {
            ($0.newestAddedAt, $0.newestNumericId, $0.newestPosition)
        }
    }

    /// Top-N senza ordinare tutto il catalogo (playlist enormi).
    private static func topNewest<T>(_ values: [T], limit: Int,
                                     key: (T) -> (Int64, Int64, Int)) -> [T] {
        guard limit > 0 else { return [] }
        var top: [(value: T, key: (Int64, Int64, Int))] = []
        top.reserveCapacity(limit + 1)
        for value in values {
            let k = key(value)
            if top.count == limit, let worst = top.last,
               !isNewer(addedA: k.0, numericA: k.1, positionA: k.2,
                        addedB: worst.key.0, numericB: worst.key.1,
                        positionB: worst.key.2) {
                continue
            }
            let insertAt = top.firstIndex {
                isNewer(addedA: k.0, numericA: k.1, positionA: k.2,
                        addedB: $0.key.0, numericB: $0.key.1, positionB: $0.key.2)
            } ?? top.count
            top.insert((value, k), at: insertAt)
            if top.count > limit { top.removeLast() }
        }
        return top.map(\.value)
    }

    // MARK: - Scadenza e rinnovo Telegram (mai password)

    static let telegramUsername = "Gngeo00"
    static let renewalDurations = ["1 mese", "3 mesi", "6 mesi", "12 mesi"]

    static func renewalDuration(_ duration: String) -> String {
        renewalDurations.contains(duration) ? duration : renewalDurations[0]
    }

    static func cleanUsername(_ username: String) -> String {
        username.replacingOccurrences(of: "\"", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Giorni di calendario rimanenti (Europe/Rome), come Android.
    static func daysRemaining(expDateSec: Int64, now: Date = Date()) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        let expiry = Date(timeIntervalSince1970: TimeInterval(expDateSec))
        let from = cal.startOfDay(for: now)
        let to = cal.startOfDay(for: expiry)
        return cal.dateComponents([.day], from: from, to: to).day ?? 0
    }

    static func formatDate(expDateSec: Int64) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.timeZone = TimeZone(identifier: "Europe/Rome")
        formatter.dateFormat = "dd/MM/yyyy"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(expDateSec)))
    }

    /// Etichetta barra scadenza. expDateSec <= 0 = non disponibile.
    static func expiryLabel(expDateSec: Int64, now: Date = Date()) -> String {
        guard expDateSec > 0 else { return "Scadenza non disponibile" }
        let date = formatDate(expDateSec: expDateSec)
        let days = daysRemaining(expDateSec: expDateSec, now: now)
        if days < 0 { return "⚠ Credenziali scadute il \(date)" }
        if days == 0 { return "⏳ Scadenza: \(date) · scade oggi" }
        if days == 1 { return "⏳ Scadenza: \(date) · manca 1 giorno" }
        return "⏳ Scadenza: \(date) · mancano \(days) giorni"
    }

    static func expiryIsWarning(expDateSec: Int64, now: Date = Date()) -> Bool {
        expDateSec > 0 && daysRemaining(expDateSec: expDateSec, now: now) <= 7
    }

    /// Messaggio rinnovo: username, scadenza, durata. MAI password.
    static func renewalMessage(username: String, expDateSec: Int64,
                               duration: String, now: Date = Date()) -> String {
        let user = cleanUsername(username)
        let durata = renewalDuration(duration)
        if user.isEmpty {
            return "Ciao, vorrei rinnovare il mio abbonamento per \(durata). Puoi aiutarmi?"
        }
        guard expDateSec > 0 else {
            return "Ciao, vorrei rinnovare le mie credenziali \"\(user)\" per \(durata). Puoi aiutarmi?"
        }
        let date = formatDate(expDateSec: expDateSec)
        if TimeInterval(expDateSec) <= now.timeIntervalSince1970 {
            return "Ciao, le mie credenziali \"\(user)\" sono scadute il \(date). Posso rinnovarle per \(durata)?"
        }
        let days = daysRemaining(expDateSec: expDateSec, now: now)
        if days <= 0 {
            return "Ciao, le mie credenziali \"\(user)\" scadono oggi (\(date)). Posso rinnovarle per \(durata)?"
        }
        if days == 1 {
            return "Ciao, le mie credenziali \"\(user)\" stanno scadendo fra 1 giorno (scadenza \(date)). Posso rinnovarle per \(durata)?"
        }
        return "Ciao, le mie credenziali \"\(user)\" stanno scadendo fra \(days) giorni (scadenza \(date)). Posso rinnovarle per \(durata)?"
    }

    static func telegramRenewalURL(message: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?\"'()")
        let encoded = message.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: "https://t.me/\(telegramUsername)?text=\(encoded)")
    }

    // MARK: - URL Xtream

    /// Base server ripulita: aggiunge http:// se manca, toglie
    /// eventuale /get.php finale e slash finali.
    static func normalizeServerBase(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        let lower = s.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            s = "http://" + s
        }
        if s.lowercased().hasSuffix("/get.php") {
            s = String(s.dropLast("/get.php".count))
        }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    static func queryEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// Playlist Xtream per iOS: output=m3u8 (HLS, riproducibile da
    /// AVPlayer); il fallback .ts resta per i live singoli.
    static func xtreamPlaylistURL(server: String, username: String,
                                  password: String) -> String {
        let base = normalizeServerBase(server)
        return base + "/get.php?username=" + queryEncode(username.trimmingCharacters(in: .whitespaces))
            + "&password=" + queryEncode(password)
            + "&type=m3u_plus&output=m3u8"
    }

    /// Variante HLS di un live .ts (AVPlayer non riproduce .ts grezzo).
    static func hlsVariant(of urlString: String) -> String? {
        var path = urlString
        var query = ""
        if let q = path.firstIndex(of: "?") {
            query = String(path[q...])
            path = String(path[..<q])
        }
        guard path.lowercased().hasSuffix(".ts") else { return nil }
        return String(path.dropLast(3)) + ".m3u8" + query
    }

    static func isUnsupportedOnIOS(_ urlString: String) -> Bool {
        var path = urlString
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
        let ext = fileExtension(path).lowercased()
        return ["mkv", "avi", "webm", "mpg", "mpeg", "flv", "wmv"].contains(ext)
    }
}
