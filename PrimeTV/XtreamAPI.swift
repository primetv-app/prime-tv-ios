import Foundation

/// Chiamate player_api.php del servizio configurato dall'utente:
/// scadenza account, trama film/serie, programma in onda (EPG breve).
/// Le credenziali viaggiano solo verso il server dell'utente e non
/// vengono mai mostrate in UI o scritte nei log.
struct XtreamCredentials {
    var base: String
    var username: String
    var password: String

    /// Ricava le credenziali da un URL playlist Xtream incollato
    /// (get.php?username=...&password=...), se presenti.
    static func fromPlaylistURL(_ urlString: String) -> XtreamCredentials? {
        guard let comps = URLComponents(string: urlString),
              let scheme = comps.scheme, let host = comps.host else { return nil }
        let query = comps.queryItems ?? []
        guard let user = query.first(where: { $0.name == "username" })?.value,
              let pass = query.first(where: { $0.name == "password" })?.value,
              !user.isEmpty, !pass.isEmpty else { return nil }
        var base = scheme + "://" + host
        if let port = comps.port { base += ":\(port)" }
        var path = comps.path
        if path.lowercased().hasSuffix("/get.php") {
            path = String(path.dropLast("/get.php".count))
        }
        while path.hasSuffix("/") { path.removeLast() }
        base += path
        return XtreamCredentials(base: base, username: user, password: pass)
    }
}

struct AccountInfo {
    var expDateSec: Int64 = 0
    var status: String = ""
    var maxConnections: String = ""
    var activeConnections: String = ""
}

struct MetaInfo {
    var plot: String = ""
    var genre: String = ""
    var year: String = ""
    var duration: String = ""
    var rating: String = ""
    var cast: String = ""
    var director: String = ""
    var trailerYouTubeId: String = ""

    var isEmpty: Bool {
        plot.isEmpty && genre.isEmpty && year.isEmpty && cast.isEmpty
    }
}

struct EpgProgram {
    var title: String
    var description: String
    var start: Date?
    var end: Date?
}

enum XtreamAPI {
    static let userAgent = "ExoPlayerLib/1.4.1 (Linux; Android 13) PrimeTV/1.0 iOS"

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = ["User-Agent": userAgent]
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }

    private static func apiURL(_ creds: XtreamCredentials,
                               action: String? = nil,
                               extra: [(String, String)] = []) -> URL? {
        var s = creds.base + "/player_api.php?username="
            + Logic.queryEncode(creds.username)
            + "&password=" + Logic.queryEncode(creds.password)
        if let action = action { s += "&action=" + action }
        for (key, value) in extra {
            s += "&" + key + "=" + Logic.queryEncode(value)
        }
        return URL(string: s)
    }

    private static func fetchJSON(_ url: URL) async -> Any? {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await makeSession().data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    // MARK: - Scadenza account

    static func accountInfo(_ creds: XtreamCredentials) async -> AccountInfo? {
        guard let url = apiURL(creds),
              let json = await fetchJSON(url) as? [String: Any],
              let user = json["user_info"] as? [String: Any] else { return nil }
        var info = AccountInfo()
        info.expDateSec = parseExpDate(user["exp_date"])
        info.status = stringValue(user["status"])
        info.maxConnections = stringValue(user["max_connections"])
        info.activeConnections = stringValue(user["active_cons"])
        return info
    }

    /// exp_date Xtream: timestamp secondi/ms (numero o stringa),
    /// data testuale, null/0 = non disponibile. Nessuna data inventata.
    static func parseExpDate(_ raw: Any?) -> Int64 {
        if let number = raw as? NSNumber {
            return normalizeEpoch(number.int64Value)
        }
        guard let s = (raw as? String)?.trimmingCharacters(in: .whitespaces),
              !s.isEmpty, s.lowercased() != "null" else { return 0 }
        if let v = Int64(s) { return normalizeEpoch(v) }
        let ms = Logic.parseAddedAt(s)
        return ms > 0 ? ms / 1000 : 0
    }

    private static func normalizeEpoch(_ v: Int64) -> Int64 {
        guard v > 0 else { return 0 }
        let sec = v >= 100_000_000_000 ? v / 1000 : v
        // Plausibile: 2000...2100
        return (946_684_800...4_102_444_800).contains(sec) ? sec : 0
    }

    // MARK: - Trama film / serie

    /// ID numerico per l'API: tvg-id o numero finale URL.
    static func apiId(for item: CatalogItem) -> String? {
        let numeric = item.numericId
        return numeric > 0 ? String(numeric) : nil
    }

    static func vodInfo(_ creds: XtreamCredentials, item: CatalogItem) async -> MetaInfo? {
        guard let id = apiId(for: item),
              let url = apiURL(creds, action: "get_vod_info", extra: [("vod_id", id)]),
              let json = await fetchJSON(url) as? [String: Any] else { return nil }
        let info = (json["info"] as? [String: Any]) ?? json
        let meta = meta(from: info)
        return meta.isEmpty && meta.trailerYouTubeId.isEmpty ? nil : meta
    }

    static func seriesInfo(_ creds: XtreamCredentials, item: CatalogItem) async -> MetaInfo? {
        guard let id = apiId(for: item),
              let url = apiURL(creds, action: "get_series_info", extra: [("series_id", id)]),
              let json = await fetchJSON(url) as? [String: Any] else { return nil }
        let info = (json["info"] as? [String: Any]) ?? json
        let meta = meta(from: info)
        return meta.isEmpty && meta.trailerYouTubeId.isEmpty ? nil : meta
    }

    private static func meta(from info: [String: Any]) -> MetaInfo {
        var meta = MetaInfo()
        meta.plot = firstString(info, ["plot", "description", "overview", "synopsis"])
        meta.genre = firstString(info, ["genre", "genres"])
        meta.year = firstString(info, ["year", "releaseDate", "release_date", "releasedate"])
        if meta.year.count > 4 { meta.year = String(meta.year.prefix(4)) }
        meta.duration = firstString(info, ["duration", "episode_run_time"])
        meta.rating = firstString(info, ["rating", "rating_5based"])
        meta.cast = firstString(info, ["cast", "actors"])
        meta.director = firstString(info, ["director"])
        let trailer = firstString(info, ["youtube_trailer", "trailer"])
        meta.trailerYouTubeId = youTubeId(from: trailer)
        return meta
    }

    static func youTubeId(from raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return "" }
        let idPattern = "^[A-Za-z0-9_-]{6,20}$"
        if s.range(of: idPattern, options: .regularExpression) != nil { return s }
        if let comps = URLComponents(string: s) {
            if let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
               v.range(of: idPattern, options: .regularExpression) != nil { return v }
            let last = comps.path.split(separator: "/").last.map(String.init) ?? ""
            if last.range(of: idPattern, options: .regularExpression) != nil { return last }
        }
        return ""
    }

    // MARK: - Programma in onda (EPG breve del servizio)

    static func shortEpg(_ creds: XtreamCredentials, item: CatalogItem) async -> [EpgProgram] {
        guard let id = apiId(for: item),
              let url = apiURL(creds, action: "get_short_epg",
                               extra: [("stream_id", id), ("limit", "4")]),
              let json = await fetchJSON(url) as? [String: Any],
              let listings = json["epg_listings"] as? [[String: Any]] else { return [] }
        return listings.compactMap { entry in
            let title = decodeMaybeBase64(stringValue(entry["title"]))
            if title.isEmpty { return nil }
            return EpgProgram(
                title: title,
                description: decodeMaybeBase64(stringValue(entry["description"])),
                start: epochDate(entry["start_timestamp"]),
                end: epochDate(entry["stop_timestamp"]))
        }
    }

    private static func epochDate(_ raw: Any?) -> Date? {
        let sec = parseExpDate(raw)
        return sec > 0 ? Date(timeIntervalSince1970: TimeInterval(sec)) : nil
    }

    /// I titoli EPG Xtream sono spesso base64.
    static func decodeMaybeBase64(_ s: String) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 8, trimmed.count % 4 == 0,
              trimmed.range(of: "^[A-Za-z0-9+/=]+$", options: .regularExpression) != nil,
              let data = Data(base64Encoded: trimmed),
              let decoded = String(data: data, encoding: .utf8),
              !decoded.isEmpty,
              decoded.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) || $0 == "\n" })
        else { return s }
        return decoded
    }

    // MARK: - Helper JSON

    static func stringValue(_ raw: Any?) -> String {
        switch raw {
        case let s as String: return s.trimmingCharacters(in: .whitespaces)
        case let n as NSNumber: return n.stringValue
        case let list as [Any]:
            return list.map { stringValue($0) }.filter { !$0.isEmpty }
                .joined(separator: ", ")
        default: return ""
        }
    }

    private static func firstString(_ dict: [String: Any], _ keys: [String]) -> String {
        for key in keys {
            let value = stringValue(dict[key])
            if !value.isEmpty && value.lowercased() != "null" { return value }
        }
        return ""
    }
}
