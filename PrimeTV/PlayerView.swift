import SwiftUI
import AVKit
import AVFoundation

struct PlaybackRequest: Identifiable {
    let item: CatalogItem
    var id: String { item.id }
}

/// Player AVPlayer: HLS (.m3u8) e MP4. Per i live .ts prova prima la
/// variante .m3u8 (AVPlayer non riproduce il .ts grezzo), poi
/// l'originale; se il formato non è supportato (es. MKV) messaggio
/// chiaro e apertura in VLC se installato. PiP tramite
/// AVPlayerViewController.
@MainActor
final class PlayerModel: ObservableObject {
    @Published var player: AVPlayer?
    @Published var errorMessage: String?
    @Published var isLoading = true

    let item: CatalogItem
    private var candidates: [URL] = []
    private var attempt = 0
    private var statusObservation: NSKeyValueObservation?

    init(item: CatalogItem) {
        self.item = item
        var urls: [URL] = []
        if item.type == .live, let hls = Logic.hlsVariant(of: item.url),
           let hlsURL = URL(string: hls) {
            urls.append(hlsURL)
        }
        if let original = item.streamURL, !urls.contains(original) {
            urls.append(original)
        }
        candidates = urls
    }

    func start() {
        attempt = 0
        playCurrent()
    }

    func stop() {
        statusObservation?.invalidate()
        statusObservation = nil
        player?.pause()
        player = nil
    }

    private func playCurrent() {
        guard attempt < candidates.count else {
            isLoading = false
            errorMessage = Logic.isUnsupportedOnIOS(item.url)
                ? "Questo formato video non è supportato da iPhone. Puoi aprirlo con VLC, se è installato."
                : "Impossibile riprodurre questo contenuto. Controlla la connessione o riprova più tardi: alcuni contenuti possono essere offline sul server."
            return
        }
        isLoading = true
        errorMessage = nil
        let asset = AVURLAsset(url: candidates[attempt], options: [
            "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": XtreamAPI.userAgent]
        ])
        let playerItem = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: playerItem)
        newPlayer.allowsExternalPlayback = true
        player = newPlayer
        statusObservation?.invalidate()
        statusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self = self else { return }
                switch observed.status {
                case .readyToPlay:
                    self.isLoading = false
                    self.player?.play()
                case .failed:
                    self.attempt += 1
                    self.playCurrent()
                default:
                    break
                }
            }
        }
        newPlayer.play()
    }

    func retry() { start() }

    var vlcURL: URL? { URL(string: "vlc://" + item.url) }
    var canOpenVLC: Bool {
        guard let url = vlcURL else { return false }
        return UIApplication.shared.canOpenURL(url)
    }
}

struct PlayerScreen: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) var dismiss
    @StateObject var model: PlayerModel

    init(item: CatalogItem) {
        _model = StateObject(wrappedValue: PlayerModel(item: item))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player = model.player {
                AVPlayerControllerView(player: player)
                    .ignoresSafeArea()
            }
            if model.isLoading && model.errorMessage == nil {
                VStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text("Carico \(model.item.name)…")
                        .foregroundColor(.white)
                        .font(.subheadline)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
            if let error = model.errorMessage {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundColor(Theme.sage)
                    Text(error)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button("Riprova") { model.retry() }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.green)
                        if model.canOpenVLC, let vlc = model.vlcURL {
                            Button("Apri in VLC") {
                                UIApplication.shared.open(vlc)
                            }
                            .buttonStyle(.bordered)
                            .tint(.white)
                        }
                        Button("Chiudi") { dismiss() }
                            .buttonStyle(.bordered)
                            .tint(.white)
                    }
                }
                .padding(28)
            }
            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundColor(.white.opacity(0.9))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Chiudi player")
                    Spacer()
                }
                Spacer()
            }
            .padding(.horizontal, 8)
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            state.markRecent(model.item)
            model.start()
        }
        .onDisappear { model.stop() }
        .statusBarHidden(true)
    }
}

struct AVPlayerControllerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        if #available(iOS 14.2, *) {
            controller.canStartPictureInPictureAutomaticallyFromInline = true
        }
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
    }
}
