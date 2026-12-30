import UIKit
import SwiftUI

/// Accesso: server + username + password (Xtream) oppure URL M3U.
/// I dati si inseriscono solo dentro l'app e restano su questo
/// iPhone (password/URL playlist in Keychain).
struct LoginView: View {
    @EnvironmentObject var state: AppState

    @State private var mode = 0 // 0 credenziali, 1 URL M3U
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var playlistURL = ""
    @State private var save = true
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Image(systemName: "play.tv.fill")
                        .font(.system(size: 56))
                        .foregroundColor(Theme.green)
                    Text("PRIME TV")
                        .font(.largeTitle.bold())
                        .foregroundColor(Theme.greenDark)
                    Text("Inserisci i dati del tuo servizio per iniziare.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 36)

                if let label = state.savedAccessLabel {
                    Button {
                        busy = true
                        Task {
                            error = await state.loginSaved()
                            busy = false
                        }
                    } label: {
                        Label("Entra come \(label)", systemImage: "person.crop.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.green)
                    .disabled(busy)
                    Text("oppure inserisci altri dati")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Picker("Modalità di accesso", selection: $mode) {
                    Text("Credenziali").tag(0)
                    Text("URL playlist M3U").tag(1)
                }
                .pickerStyle(.segmented)

                if mode == 0 {
                    VStack(spacing: 12) {
                        field("Server (es. http://server:porta)", text: $server,
                              keyboard: .URL)
                        field("Username", text: $username)
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                            .padding(14)
                            .background(Color.white)
                            .cornerRadius(12)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        field("Indirizzo playlist M3U", text: $playlistURL,
                              keyboard: .URL)
                        Text("L'indirizzo contiene le tue credenziali: incollalo solo qui dentro l'app, non condividerlo in chat.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Toggle("Salva accesso su questo iPhone", isOn: $save)
                    .tint(Theme.green)

                if let error = error {
                    Text(error)
                        .font(.subheadline)
                        .foregroundColor(Theme.warn)
                        .multilineTextAlignment(.center)
                }

                Button {
                    busy = true
                    error = nil
                    Task {
                        if mode == 0 {
                            error = await state.loginXtream(server: server,
                                                            username: username,
                                                            password: password,
                                                            save: save)
                        } else {
                            error = await state.loginM3U(urlString: playlistURL,
                                                         save: save)
                        }
                        busy = false
                    }
                } label: {
                    if busy {
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    } else {
                        Text("Entra")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.greenDark)
                .disabled(busy)

                Text("PRIME TV è un player: non contiene canali né abbonamenti. Usa solo un servizio di cui hai i diritti.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private func field(_ placeholder: String, text: Binding<String>,
                       keyboard: UIKeyboardType = .default) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .padding(14)
            .background(Color.white)
            .cornerRadius(12)
    }
}

struct LoadingView: View {
    let message: String

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .tint(Theme.green)
            Text(message)
                .font(.headline)
                .foregroundColor(Theme.greenDark)
            Text("Con playlist molto grandi può volerci un minuto.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
    }
}
