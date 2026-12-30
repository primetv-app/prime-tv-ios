import SwiftUI
import UIKit

/// Barra scadenza in alto + pulsante Telegram referente.
struct ExpiryBar: View {
    @EnvironmentObject var state: AppState
    @State private var showRenewal = false

    var body: some View {
        HStack(spacing: 10) {
            Text(Logic.expiryLabel(expDateSec: state.expirySec))
                .font(.subheadline.bold())
                .foregroundColor(Logic.expiryIsWarning(expDateSec: state.expirySec)
                                 ? Theme.warn : Theme.greenDark)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer()
            Button {
                showRenewal = true
            } label: {
                Label("Telegram @\(Logic.telegramUsername)",
                      systemImage: "paperplane.fill")
                    .font(.subheadline.bold())
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.green)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.sageLight)
        .sheet(isPresented: $showRenewal) {
            RenewalSheet()
                .environmentObject(state)
        }
    }
}

/// Rinnovo: scelta 1/3/6/12 mesi, anteprima messaggio, apertura
/// Telegram con testo precompilato + copia negli appunti come
/// rete di sicurezza. Il messaggio contiene username, scadenza e
/// durata: mai la password. È solo una richiesta, non modifica
/// la scadenza.
struct RenewalSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) var dismiss
    @State private var message: String?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let message = message {
                    preview(message)
                } else {
                    Text("Per quanto vuoi rinnovare?")
                        .font(.title3.bold())
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                              spacing: 14) {
                        ForEach(Logic.renewalDurations, id: \.self) { duration in
                            Button(duration) {
                                message = Logic.renewalMessage(
                                    username: state.usernameForRenewal,
                                    expDateSec: state.expirySec,
                                    duration: duration)
                            }
                            .font(.title3.bold())
                            .frame(maxWidth: .infinity, minHeight: 60)
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.green)
                        }
                    }
                    Button("Annulla", role: .cancel) { dismiss() }
                        .font(.headline)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Rinnovo abbonamento")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func preview(_ message: String) -> some View {
        Text("Messaggio di rinnovo")
            .font(.title3.bold())
        Text(message)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.sageLight)
            .cornerRadius(14)
        Text("In Telegram dovrai solo premere Invia. Se il messaggio non compare già scritto, tieni premuto nella chat e incolla: lo copiamo noi negli appunti.")
            .font(.footnote)
            .foregroundColor(.secondary)
        Button {
            UIPasteboard.general.string = message
            if let url = Logic.telegramRenewalURL(message: message) {
                UIApplication.shared.open(url)
            }
            dismiss()
        } label: {
            Label("Apri Telegram", systemImage: "paperplane.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.green)
        Button {
            UIPasteboard.general.string = message
            copied = true
        } label: {
            Label(copied ? "Messaggio copiato" : "Copia messaggio",
                  systemImage: copied ? "checkmark" : "doc.on.doc")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(Theme.greenDark)
        Button("Annulla", role: .cancel) { dismiss() }
            .font(.headline)
    }
}
