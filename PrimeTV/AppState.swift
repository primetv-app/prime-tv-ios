import Foundation
import SwiftUI

/// Stato app: sessione (login salvato o solo sessione), catalogo,
/// preferiti/recenti/nascosti, scadenza. L'app parte vuota: nessun
/// server e nessuna credenziale incorporati, i dati li inserisce
/// l'utente dentro l'app.
@MainActor
final class AppState: ObservableObject {

    enum Phase {
        case login
        case loading(String)
        case ready
    }

    @Published var phase: Phase = .login
    @Published var items: [CatalogItem] = []
    @Published var latestFilms: [CatalogItem] = []
    @Published var latestSeries: [SeriesGroup] = []
    @Published var liveItems: [CatalogItem] = []
    @Published var filmItems: [CatalogItem] = []
    @Published var seriesGroups: [SeriesGroup] = []
    @Published var favorites: Set<String> = []
    @Published var recents: [String] = []
    @Published var hidden: Set<String> = []
    @Published var account: AccountInfo?
    @Published var statusMessage: String?
    @Published var isRefreshing = false
    @Published var lastUpdated: Date?

    // Sessione corrente (password solo in memoria/Keychain)
    private(set) var credentials: XtreamCredentials?
    private(set) var usernameForRenewal: String = ""
    private var playlistURLString: String = ""
    private var downloadGeneration = 0

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let saveAccess = "saveAccess"
        static let mode = "accessMode" // "xtream" | "m3u"
        static let server = "server"
        static let username = "username"
        static let favorites = "favorites"
        static let recents = "recents"
        static let hidden = "hidden"
        static let lastUpdated = "lastUpdated"
        static let passwordKeychain = "password"
        static let playlistKeychain = "playlistURL"
    }

    var saveAccess: Bool {
        get { defaults.bool(forKey: Keys.saveAccess) }
        set {
            defaults.set(newValue, forKey: Keys.saveAccess)
            if !newValue { clearSavedAccess() }
        }
    }

    var hasSavedAccess: Bool {
        defaults.string(forKey: Keys.mode) != nil
            && (Keychain.get(Keys.passwordKeychain) != nil
                || Keychain.get(Keys.playlistKeychain) != nil)
    }

    var savedAccessLabel: String? {
        guard hasSavedAccess else { return nil }
        if defaults.string(forKey: Keys.mode) == "xtream" {
            let host = URL(string: defaults.string(forKey: Keys.server) ?? "")?.host ?? "server"
            let user = defaults.string(forKey: Keys.username) ?? ""
            return user.isEmpty ? host : "\(user) @ \(host)"
        }
        return "Playlist M3U salvata"
    }

    init() {
        favorites = Set(defaults.stringArray(forKey: Keys.favorites) ?? [])
        recents = defaults.stringArray(forKey: Keys.recents) ?? []
        hidden = Set(defaults.stringArray(forKey: Keys.hidden) ?? [])
        if let ts = defaults.object(forKey: Keys.lastUpdated) as? Date {
            lastUpdated = ts
        }
        // Accesso salvato: entra subito con la cache, aggiorna dopo.
        if saveAccess, restoreSavedSession() {
            if let cached = loadCachedCatalog(), !cached.isEmpty {
                applyCatalog(cached)
                phase = .ready
                Task { await refreshIfStale() }
            } else {
                phase = .loading("Carico i contenuti…")
                Task { await downloadPlaylist(showErrors: true) }
            }
            Task { await refreshAccount() }
        }
    }

    // MARK: - Login / logout

    func loginXtream(server: String, username: String, password: String,
                     save: Bool) async -> String? {
        let base = Logic.normalizeServerBase(server)
        let user = username.trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty, URL(string: base)?.host != nil else {
            return "Inserisci l'indirizzo del server (es. http://server:porta)."
        }
        guard !user.isEmpty, !password.isEmpty else {
            return "Inserisci username e password."
        }
        credentials = XtreamCredentials(base: base, username: user, password: password)
        usernameForRenewal = user
        playlistURLString = Logic.xtreamPlaylistURL(server: base, username: user,
                                                    password: password)
        if save {
            defaults.set(true, forKey: Keys.saveAccess)
            defaults.set("xtream", forKey: Keys.mode)
            defaults.set(base, forKey: Keys.server)
            defaults.set(user, forKey: Keys.username)
            Keychain.set(password, forKey: Keys.passwordKeychain)
            Keychain.remove(Keys.playlistKeychain)
        } else {
            defaults.set(false, forKey: Keys.saveAccess)
            clearSavedAccess()
        }
        return await enterAfterLogin()
    }

    func loginM3U(urlString: String, save: Bool) async -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else {
            return "Inserisci un indirizzo playlist valido (http:// o https://)."
        }
        playlistURLString = trimmed
        credentials = XtreamCredentials.fromPlaylistURL(trimmed)
        usernameForRenewal = credentials?.username ?? ""
        if save {
            defaults.set(true, forKey: Keys.saveAccess)
            defaults.set("m3u", forKey: Keys.mode)
            Keychain.set(trimmed, forKey: Keys.playlistKeychain)
            Keychain.remove(Keys.passwordKeychain)
            defaults.removeObject(forKey: Keys.server)
            defaults.removeObject(forKey: Keys.username)
        } else {
            defaults.set(false, forKey: Keys.saveAccess)
            clearSavedAccess()
        }
        return await enterAfterLogin()
    }

    /// Rientro con un tocco dall'accesso salvato.
    func loginSaved() async -> String? {
        guard restoreSavedSession() else {
            return "Nessun accesso salvato su questo iPhone."
        }
        if let cached = loadCachedCatalog(), !cached.isEmpty {
            applyCatalog(cached)
            phase = .ready
            Task { await refreshIfStale() }
            Task { await refreshAccount() }
            return nil
        }
        return await enterAfterLogin()
    }

    private func enterAfterLogin() async -> String? {
        phase = .loading("Scarico la playlist…")
        let error = await downloadPlaylist(showErrors: false)
        if let error = error {
            phase = .login
            return error
        }
        phase = .ready
        Task { await refreshAccount() }
        return nil
    }

    func logout() {
        downloadGeneration += 1
        credentials = nil
        usernameForRenewal = ""
        playlistURLString = ""
        account = nil
        items = []
        latestFilms = []
        latestSeries = []
        liveItems = []
        filmItems = []
        seriesGroups = []
        phase = .login
        // L'accesso salvato resta per il rientro con un tocco, se
        // "Salva accesso" è attivo; altrimenti è già stato rimosso.
        if !saveAccess { clearSavedAccess() }
    }

    func clearSavedAccess() {
        defaults.removeObject(forKey: Keys.mode)
        defaults.removeObject(forKey: Keys.server)
        defaults.removeObject(forKey: Keys.username)
        Keychain.remove(Keys.passwordKeychain)
        Keychain.remove(Keys.playlistKeychain)
    }

    private func restoreSavedSession() -> Bool {
        switch defaults.string(forKey: Keys.mode) {
        case "xtream":
            guard let server = defaults.string(forKey: Keys.server),
                  let user = defaults.string(forKey: Keys.username),
                  let password = Keychain.get(Keys.passwordKeychain) else { return false }
            credentials = XtreamCredentials(base: server, username: user, password: password)
            usernameForRenewal = user
            playlistURLString = Logic.xtreamPlaylistURL(server: server, username: user,
                                                        password: password)
            return true
        case "m3u":
            guard let url = Keychain.get(Keys.playlistKeychain) else { return false }
            playlistURLString = url
            credentials = XtreamCredentials.fromPlaylistURL(url)
            usernameForRenewal = credentials?.username ?? ""
            return true
        default:
            return false
        }
    }

    // MARK: - Download playlist

    func refreshContents() async {
        guard !playlistURLString.isEmpty, !isRefreshing else { return }
        isRefreshing = true
        let error = await downloadPlaylist(showErrors: false)
        isRefreshing = false
        if let error = error {
            statusMessage = error
        } else {
            statusMessage = "Contenuti aggiornati: \(liveItems.count) live, "
                + "\(filmItems.count) film, \(seriesGroups.count) serie TV."
        }
        await refreshAccount()
    }

    private func refreshIfStale() async {
        let stale = lastUpdated.map { Date().timeIntervalSince($0) > 12 * 3600 } ?? true
        if stale { await refreshContents() }
    }

    /// Scarica e parsa la playlist in background. Ritorna un errore
    /// italiano semplice, senza mai mostrare URL/credenziali.
    @discardableResult
    private func downloadPlaylist(showErrors: Bool) async -> String? {
        guard let url = URL(string: playlistURLString) else {
            return "Indirizzo playlist non valido."
        }
        downloadGeneration += 1
        let generation = downloadGeneration
        var request = URLRequest(url: url)
        request.setValue(XtreamAPI.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120
        do {
            let (data, response) = try await XtreamAPI.makeSession().data(for: request)
            guard generation == downloadGeneration else { return nil }
            if let http = response as? HTTPURLResponse,
               !(200...299).contains(http.statusCode) {
                if http.statusCode == 401 || http.statusCode == 403 {
                    return "Accesso rifiutato dal server: controlla server, username e password."
                }
                return "Il server ha risposto con un errore (\(http.statusCode)). Riprova più tardi."
            }
            let parsed = await Task.detached(priority: .userInitiated) {
                Logic.parseM3U(data)
            }.value
            guard generation == downloadGeneration else { return nil }
            if parsed.items.isEmpty {
                return "La playlist è vuota o non è nel formato atteso. Controlla i dati di accesso."
            }
            applyCatalog(parsed.items)
            lastUpdated = Date()
            defaults.set(lastUpdated, forKey: Keys.lastUpdated)
            saveCachedCatalog(parsed.items)
            return nil
        } catch {
            guard generation == downloadGeneration else { return nil }
            return "Impossibile raggiungere il server. Controlla la connessione e i dati di accesso."
        }
    }

    private func applyCatalog(_ catalog: [CatalogItem]) {
        items = catalog
        rebuildIndexes()
    }

    /// Indici precalcolati fuori dal percorso di rendering; i nascosti
    /// sono esclusi da Home/liste/ricerca.
    func rebuildIndexes() {
        let visible = items.filter { !hidden.contains($0.id) }
        liveItems = visible.filter { $0.type == .live }
        filmItems = visible.filter { $0.type == .film }
        seriesGroups = Logic.groupSeries(visible)
        latestFilms = Logic.latestFilms(visible)
        latestSeries = Logic.latestSeries(visible)
    }

    // MARK: - Cache catalogo su disco

    private var catalogCacheURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory,
                                                 in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("catalogo.json")
    }

    private func saveCachedCatalog(_ catalog: [CatalogItem]) {
        guard let url = catalogCacheURL else { return }
        Task.detached(priority: .background) {
            if let data = try? JSONEncoder().encode(catalog) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private func loadCachedCatalog() -> [CatalogItem]? {
        guard let url = catalogCacheURL,
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode([CatalogItem].self, from: data)
        else { return nil }
        return catalog
    }

    func clearCache() {
        if let url = catalogCacheURL {
            try? FileManager.default.removeItem(at: url)
        }
        statusMessage = "Cache svuotata. I contenuti si riscaricano al prossimo aggiornamento."
    }

    // MARK: - Scadenza

    func refreshAccount() async {
        guard let creds = credentials else {
            account = nil
            return
        }
        if let info = await XtreamAPI.accountInfo(creds) {
            account = info
        }
    }

    var expirySec: Int64 { account?.expDateSec ?? 0 }

    // MARK: - Preferiti / recenti / nascosti

    func isFavorite(_ item: CatalogItem) -> Bool { favorites.contains(item.id) }

    func toggleFavorite(_ item: CatalogItem) {
        if favorites.contains(item.id) { favorites.remove(item.id) }
        else { favorites.insert(item.id) }
        defaults.set(Array(favorites), forKey: Keys.favorites)
    }

    func markRecent(_ item: CatalogItem) {
        recents.removeAll { $0 == item.id }
        recents.insert(item.id, at: 0)
        if recents.count > 50 { recents = Array(recents.prefix(50)) }
        defaults.set(recents, forKey: Keys.recents)
    }

    func hide(_ item: CatalogItem) {
        hidden.insert(item.id)
        defaults.set(Array(hidden), forKey: Keys.hidden)
        rebuildIndexes()
    }

    func hideSeries(_ group: SeriesGroup) {
        for episode in group.episodes { hidden.insert(episode.id) }
        defaults.set(Array(hidden), forKey: Keys.hidden)
        rebuildIndexes()
    }

    func unhide(_ item: CatalogItem) {
        hidden.remove(item.id)
        defaults.set(Array(hidden), forKey: Keys.hidden)
        rebuildIndexes()
    }

    func restoreHidden() {
        hidden = []
        defaults.set([String](), forKey: Keys.hidden)
        rebuildIndexes()
    }

    var favoriteItems: [CatalogItem] {
        items.filter { favorites.contains($0.id) && !hidden.contains($0.id) }
    }

    var recentItems: [CatalogItem] {
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return recents.compactMap { byId[$0] }.filter { !hidden.contains($0.id) }
    }

    var hiddenItems: [CatalogItem] {
        items.filter { hidden.contains($0.id) }
    }

    /// Ricerca in tutti i contenuti, in background, tetto 500 risultati.
    func search(_ query: String) async -> [CatalogItem] {
        let q = Logic.normText(query).trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        let snapshot = items
        let hiddenSnapshot = hidden
        return await Task.detached(priority: .userInitiated) {
            var exact: [CatalogItem] = []
            var prefix: [CatalogItem] = []
            var contains: [CatalogItem] = []
            for item in snapshot where !hiddenSnapshot.contains(item.id) {
                let name = Logic.normText(item.name)
                if name.trimmingCharacters(in: .whitespaces) == q {
                    exact.append(item)
                } else if name.hasPrefix(" " + q) {
                    prefix.append(item)
                } else if name.contains(q) {
                    contains.append(item)
                }
                if exact.count + prefix.count + contains.count >= 2000 { break }
            }
            return Array((exact + prefix + contains).prefix(500))
        }.value
    }
}
