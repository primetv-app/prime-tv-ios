import SwiftUI

/// Palette PRIME TV: verde salvia / verde scuro, sfondi chiari.
enum Theme {
    static let greenDark = Color(red: 0x1B / 255, green: 0x4D / 255, blue: 0x2A / 255)
    static let green = Color(red: 0x2E / 255, green: 0x7D / 255, blue: 0x32 / 255)
    static let sage = Color(red: 0xA8 / 255, green: 0xC3 / 255, blue: 0xA0 / 255)
    static let sageLight = Color(red: 0xE6 / 255, green: 0xEF / 255, blue: 0xE2 / 255)
    static let warn = Color(red: 0xB3 / 255, green: 0x26 / 255, blue: 0x1E / 255)

    static var background: LinearGradient {
        LinearGradient(colors: [sageLight, Color.white],
                       startPoint: .top, endPoint: .bottom)
    }
}

struct PosterImage: View {
    let url: URL?
    var width: CGFloat = 110
    var height: CGFloat = 155
    var cornerRadius: CGFloat = 12

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                ZStack {
                    Theme.sage.opacity(0.45)
                    Image(systemName: "play.tv.fill")
                        .font(.title2)
                        .foregroundColor(Theme.greenDark.opacity(0.6))
                }
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .cornerRadius(cornerRadius)
    }
}

struct LogoImage: View {
    let url: URL?
    var size: CGFloat = 52

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFit()
            default:
                Image(systemName: "tv.fill")
                    .foregroundColor(Theme.greenDark.opacity(0.55))
            }
        }
        .frame(width: size, height: size)
        .background(Color.white.opacity(0.85))
        .cornerRadius(10)
    }
}

struct FavoriteButton: View {
    @EnvironmentObject var state: AppState
    let item: CatalogItem

    var body: some View {
        Button {
            state.toggleFavorite(item)
        } label: {
            Image(systemName: state.isFavorite(item) ? "heart.fill" : "heart")
                .foregroundColor(state.isFavorite(item) ? Theme.warn : Theme.greenDark)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state.isFavorite(item)
                            ? "Togli dai preferiti" : "Aggiungi ai preferiti")
    }
}

/// Riga canale/contenuto nelle liste.
struct ItemRow: View {
    let item: CatalogItem
    var subtitle: String?

    var body: some View {
        HStack(spacing: 12) {
            LogoImage(url: item.logoURL)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.body)
                    .foregroundColor(.primary)
                    .lineLimit(2)
                Text(subtitle ?? "\(item.type.label)\(item.group.isEmpty ? "" : " · \(item.group)")")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            FavoriteButton(item: item)
        }
        .padding(.vertical, 4)
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 44))
                .foregroundColor(Theme.green.opacity(0.7))
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
