import SwiftUI

/// Barra in basso: Home, Live, Cerca, Preferiti, Profilo.
/// Scadenza + Telegram sempre in alto.
struct MainView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            ExpiryBar()
            TabView {
                HomeView()
                    .tabItem { Label("Home", systemImage: "house.fill") }
                LiveView()
                    .tabItem { Label("Live", systemImage: "tv.fill") }
                SearchView()
                    .tabItem { Label("Cerca", systemImage: "magnifyingglass") }
                FavoritesView()
                    .tabItem { Label("Preferiti", systemImage: "heart.fill") }
                ProfileView()
                    .tabItem { Label("Profilo", systemImage: "person.crop.circle.fill") }
            }
            .tint(Theme.green)
        }
        .alert("PRIME TV", isPresented: Binding(
            get: { state.statusMessage != nil },
            set: { if !$0 { state.statusMessage = nil } })) {
            Button("OK", role: .cancel) { state.statusMessage = nil }
        } message: {
            Text(state.statusMessage ?? "")
        }
    }
}

/// Registra le destinazioni di navigazione comuni a ogni scheda.
struct CatalogDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: CatalogItem.self) { item in
                ItemDetailView(item: item)
            }
            .navigationDestination(for: SeriesGroup.self) { group in
                SeriesDetailView(group: group)
            }
    }
}

extension View {
    func catalogDestinations() -> some View { modifier(CatalogDestinations()) }
}

// MARK: - Home: solo ultimi film e ultime serie aggiunte

struct HomeView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    filmRow
                    seriesRow
                }
                .padding(.vertical)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("PRIME TV")
            .refreshable { await state.refreshContents() }
            .catalogDestinations()
        }
    }

    @ViewBuilder
    private var filmRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ultimi film aggiunti").font(.title3.bold())
                Spacer()
                NavigationLink {
                    ItemListView(title: "Film", items: state.filmItems)
                } label: {
                    Text("Vedi tutto").font(.subheadline.bold())
                }
            }
            .padding(.horizontal)
            if state.latestFilms.isEmpty {
                Text("Nessun film nella playlist.")
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(state.latestFilms) { film in
                            NavigationLink(value: film) {
                                VStack(alignment: .leading, spacing: 6) {
                                    PosterImage(url: film.logoURL)
                                    Text(film.name)
                                        .font(.caption.bold())
                                        .foregroundColor(.primary)
                                        .lineLimit(2)
                                        .frame(width: 110, alignment: .leading)
                                    if !film.group.isEmpty {
                                        Text(film.group)
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                            .frame(width: 110, alignment: .leading)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    @ViewBuilder
    private var seriesRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ultime serie TV aggiunte").font(.title3.bold())
                Spacer()
                NavigationLink {
                    SeriesListView(groups: state.seriesGroups)
                } label: {
                    Text("Vedi tutto").font(.subheadline.bold())
                }
            }
            .padding(.horizontal)
            if state.latestSeries.isEmpty {
                Text("Nessuna serie TV nella playlist.")
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(state.latestSeries) { series in
                            NavigationLink(value: series) {
                                VStack(alignment: .leading, spacing: 6) {
                                    PosterImage(url: series.posterURL)
                                    Text(series.name)
                                        .font(.caption.bold())
                                        .foregroundColor(.primary)
                                        .lineLimit(2)
                                        .frame(width: 110, alignment: .leading)
                                    Text("\(series.episodes.count) episodi")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .frame(width: 110, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }
}

// MARK: - Liste con filtro categoria

struct ItemListView: View {
    let title: String
    let items: [CatalogItem]
    @State private var category: String? = nil
    @State private var query = ""

    private var categories: [String] {
        Array(Set(items.map(\.group).filter { !$0.isEmpty })).sorted()
    }

    private var filtered: [CatalogItem] {
        items.filter { item in
            (category == nil || item.group == category)
                && (query.isEmpty
                    || item.name.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        List {
            if !categories.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("Tutte le categorie", selected: category == nil) {
                            category = nil
                        }
                        ForEach(categories, id: \.self) { cat in
                            chip(cat, selected: category == cat) { category = cat }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            ForEach(filtered) { item in
                NavigationLink(value: item) {
                    ItemRow(item: item)
                }
                .contextMenu {
                    HideMenuButton(item: item)
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Cerca in \(title)")
        .navigationTitle("\(title) (\(filtered.count))")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if filtered.isEmpty {
                EmptyStateView(icon: "tray", title: "Nessun contenuto",
                               message: "Prova un'altra categoria o aggiorna i contenuti dal Profilo.")
            }
        }
    }

    private func chip(_ label: String, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(selected ? Theme.green : Theme.sageLight)
                .foregroundColor(selected ? .white : Theme.greenDark)
                .cornerRadius(20)
        }
        .buttonStyle(.plain)
    }
}

struct HideMenuButton: View {
    @EnvironmentObject var state: AppState
    let item: CatalogItem

    var body: some View {
        Button(role: .destructive) {
            state.hide(item)
        } label: {
            Label("Nascondi", systemImage: "eye.slash")
        }
        Button {
            state.toggleFavorite(item)
        } label: {
            Label(state.isFavorite(item) ? "Togli dai preferiti" : "Aggiungi ai preferiti",
                  systemImage: "heart")
        }
    }
}

struct SeriesListView: View {
    let groups: [SeriesGroup]
    @State private var query = ""

    private var filtered: [SeriesGroup] {
        groups.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        List(filtered) { group in
            NavigationLink(value: group) {
                HStack(spacing: 12) {
                    PosterImage(url: group.posterURL, width: 46, height: 66,
                                cornerRadius: 8)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.name).lineLimit(2)
                        Text("\(group.episodes.count) episodi\(group.group.isEmpty ? "" : " · \(group.group)")")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Cerca serie TV")
        .navigationTitle("Serie TV (\(filtered.count))")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if filtered.isEmpty {
                EmptyStateView(icon: "tray", title: "Nessuna serie TV",
                               message: "Aggiorna i contenuti dal Profilo.")
            }
        }
    }
}

// MARK: - Live

struct LiveView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        NavigationStack {
            ItemListView(title: "Live", items: state.liveItems)
                .catalogDestinations()
        }
    }
}

// MARK: - Cerca

struct SearchView: View {
    @EnvironmentObject var state: AppState
    @State private var query = ""
    @State private var results: [CatalogItem] = []
    @State private var searching = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Group {
                if query.trimmingCharacters(in: .whitespaces).count < 2 {
                    if state.recentItems.isEmpty {
                        EmptyStateView(icon: "magnifyingglass",
                                       title: "Cosa vuoi guardare?",
                                       message: "Cerca tra canali live, film e serie TV della tua playlist.")
                    } else {
                        List {
                            Section("Recenti") {
                                ForEach(state.recentItems) { item in
                                    NavigationLink(value: item) {
                                        ItemRow(item: item)
                                    }
                                }
                            }
                        }
                        .listStyle(.plain)
                    }
                } else if searching && results.isEmpty {
                    ProgressView("Cerco…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    EmptyStateView(icon: "magnifyingglass",
                                   title: "Nessun risultato",
                                   message: "Nessun contenuto corrisponde a «\(query)».")
                } else {
                    List(results) { item in
                        NavigationLink(value: item) {
                            ItemRow(item: item)
                        }
                        .contextMenu { HideMenuButton(item: item) }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Cerca")
            .searchable(text: $query, prompt: "Canali, film, serie TV…")
            .onChange(of: query) { newValue in
                searchTask?.cancel()
                let current = newValue
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    if Task.isCancelled { return }
                    searching = true
                    let found = await state.search(current)
                    if Task.isCancelled { return }
                    results = found
                    searching = false
                }
            }
            .catalogDestinations()
        }
    }
}

// MARK: - Preferiti

struct FavoritesView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        NavigationStack {
            Group {
                if state.favoriteItems.isEmpty {
                    EmptyStateView(icon: "heart",
                                   title: "Nessun preferito",
                                   message: "Tocca il cuore su un canale, un film o una serie per ritrovarlo qui.")
                } else {
                    List(state.favoriteItems) { item in
                        NavigationLink(value: item) {
                            ItemRow(item: item)
                        }
                        .contextMenu { HideMenuButton(item: item) }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Preferiti")
            .catalogDestinations()
        }
    }
}
