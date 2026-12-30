import UIKit
import SwiftUI

/// Scheda dettaglio film/serie/canale: poster, trama se il servizio
/// la fornisce (API Xtream), programma in onda per i live, Guarda,
/// trailer YouTube. Se la trama manca alla fonte, lo dichiara.
struct ItemDetailView: View {
    @EnvironmentObject var state: AppState
    let item: CatalogItem

    @State private var meta: MetaInfo?
    @State private var epg: [EpgProgram] = []
    @State private var metaLoaded = false
    @State private var playback: PlaybackRequest?
    @State private var showUnsupported = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    PosterImage(url: item.logoURL, width: 120, height: 170)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(item.name)
                            .font(.title3.bold())
                        Text("\(item.type.label)\(item.group.isEmpty ? "" : " · \(item.group)")")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        if let meta = meta {
                            if !meta.year.isEmpty || !meta.genre.isEmpty {
                                Text([meta.year, meta.genre]
                                    .filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            if !meta.duration.isEmpty {
                                Text("Durata: \(meta.duration)")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            if !meta.rating.isEmpty {
                                Text("Valutazione: \(meta.rating)")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                        FavoriteButton(item: item)
                    }
                    Spacer()
                }

                Button {
                    if Logic.isUnsupportedOnIOS(item.url) {
                        showUnsupported = true
                    } else {
                        playback = PlaybackRequest(item: item)
                    }
                } label: {
                    Label("Guarda", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.green)

                trailerButton

                if item.type == .live {
                    liveInfoSection
                } else {
                    plotSection
                }

                Button(role: .destructive) {
                    state.hide(item)
                } label: {
                    Label("Nascondi questo contenuto", systemImage: "eye.slash")
                }
                .font(.subheadline)
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadMeta() }
        .fullScreenCover(item: $playback) { request in
            PlayerScreen(item: request.item)
                .environmentObject(state)
        }
        .alert("Formato non supportato da iPhone", isPresented: $showUnsupported) {
            if let vlc = URL(string: "vlc://" + item.url),
               UIApplication.shared.canOpenURL(vlc) {
                Button("Apri in VLC") { UIApplication.shared.open(vlc) }
            }
            Button("Prova comunque") { playback = PlaybackRequest(item: item) }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Questo contenuto è in un formato (es. MKV) che il player di iPhone non riproduce. Con VLC installato puoi aprirlo lì.")
        }
    }

    @ViewBuilder
    private var trailerButton: some View {
        if item.type != .live {
            if let trailerId = meta?.trailerYouTubeId, !trailerId.isEmpty,
               let url = URL(string: "https://www.youtube.com/watch?v=\(trailerId)") {
                Link(destination: url) {
                    Label("Guarda il trailer", systemImage: "film")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(Theme.greenDark)
            } else if let query = trailerSearchURL {
                Link(destination: query) {
                    Label("Cerca trailer su YouTube", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(Theme.greenDark)
            }
        }
    }

    private var trailerSearchURL: URL? {
        var title = item.type == .serie ? item.seriesName : item.name
        if title.isEmpty { title = item.name }
        let year = meta?.year ?? ""
        let query = (title + " " + year + " trailer")
            .trimmingCharacters(in: .whitespaces)
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed)
        else { return nil }
        return URL(string: "https://www.youtube.com/results?search_query=\(encoded)")
    }

    @ViewBuilder
    private var plotSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Trama").font(.headline)
            if let plot = meta?.plot, !plot.isEmpty {
                Text(plot).font(.body)
            } else if metaLoaded {
                Text("Trama non disponibile per questo contenuto: il servizio non la fornisce.")
                    .foregroundColor(.secondary)
            } else {
                ProgressView()
            }
            if let cast = meta?.cast, !cast.isEmpty {
                Text("Cast: \(cast)").font(.subheadline).foregroundColor(.secondary)
            }
            if let director = meta?.director, !director.isEmpty {
                Text("Regia: \(director)").font(.subheadline).foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.white.opacity(0.8))
        .cornerRadius(14)
    }

    @ViewBuilder
    private var liveInfoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ora in onda").font(.headline)
            if !epg.isEmpty {
                ForEach(Array(epg.enumerated()), id: \.offset) { index, program in
                    VStack(alignment: .leading, spacing: 2) {
                        Text((index == 0 ? "" : "A seguire: ") + program.title)
                            .font(index == 0 ? .body.bold() : .subheadline)
                        if let start = program.start {
                            Text(timeLabel(start, program.end))
                                .font(.caption).foregroundColor(.secondary)
                        }
                        if index == 0 && !program.description.isEmpty {
                            Text("Trama / descrizione: \(program.description)")
                                .font(.subheadline)
                        }
                    }
                }
            } else if metaLoaded {
                Text("Programma in onda non disponibile per questo canale.")
                    .foregroundColor(.secondary)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.white.opacity(0.8))
        .cornerRadius(14)
    }

    private func timeLabel(_ start: Date, _ end: Date?) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.timeZone = TimeZone(identifier: "Europe/Rome")
        formatter.dateFormat = "HH:mm"
        var label = formatter.string(from: start)
        if let end = end { label += " – " + formatter.string(from: end) }
        return label
    }

    private func loadMeta() async {
        guard !metaLoaded else { return }
        if let creds = state.credentials {
            switch item.type {
            case .film:
                meta = await XtreamAPI.vodInfo(creds, item: item)
            case .serie:
                meta = await XtreamAPI.seriesInfo(creds, item: item)
            case .live:
                epg = await XtreamAPI.shortEpg(creds, item: item)
            }
        }
        metaLoaded = true
    }
}

/// Dettaglio serie: poster, trama (se fornita), episodi per stagione.
struct SeriesDetailView: View {
    @EnvironmentObject var state: AppState
    let group: SeriesGroup

    @State private var meta: MetaInfo?
    @State private var metaLoaded = false

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    PosterImage(url: group.posterURL, width: 100, height: 145)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.name).font(.title3.bold())
                        Text("Serie TV · \(group.episodes.count) episodi")
                            .font(.subheadline).foregroundColor(.secondary)
                        if !group.group.isEmpty {
                            Text(group.group)
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
                if let plot = meta?.plot, !plot.isEmpty {
                    Text(plot).font(.body)
                } else if metaLoaded {
                    Text("Trama non disponibile per questa serie: il servizio non la fornisce.")
                        .foregroundColor(.secondary)
                }
                if let query = trailerSearchURL {
                    Link(destination: query) {
                        Label("Cerca trailer su YouTube", systemImage: "magnifyingglass")
                    }
                }
                Button(role: .destructive) {
                    state.hideSeries(group)
                } label: {
                    Label("Nascondi questa serie", systemImage: "eye.slash")
                }
            }
            ForEach(seasons, id: \.self) { season in
                Section(season > 0 ? "Stagione \(season)" : "Episodi") {
                    ForEach(group.episodes.filter { $0.season == season }) { episode in
                        NavigationLink(value: episode) {
                            ItemRow(item: episode, subtitle: episodeLabel(episode))
                        }
                    }
                }
            }
        }
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadMeta() }
    }

    private var seasons: [Int] {
        Array(Set(group.episodes.map(\.season))).sorted()
    }

    private func episodeLabel(_ episode: CatalogItem) -> String {
        if episode.season > 0 && episode.episode > 0 {
            return "S\(episode.season) E\(episode.episode)"
        }
        if episode.episode > 0 { return "Episodio \(episode.episode)" }
        return episode.group
    }

    private var trailerSearchURL: URL? {
        let query = group.name + " trailer"
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed)
        else { return nil }
        return URL(string: "https://www.youtube.com/results?search_query=\(encoded)")
    }

    private func loadMeta() async {
        guard !metaLoaded else { return }
        if let creds = state.credentials, let first = group.episodes.first {
            meta = await XtreamAPI.seriesInfo(creds, item: first)
        }
        metaLoaded = true
    }
}
