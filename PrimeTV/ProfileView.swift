import SwiftUI

/// Profilo: account/scadenza, rinnovo Telegram, aggiornamento
/// contenuti, impostazioni base, FAQ, nascosti, logout.
struct ProfileView: View {
    @EnvironmentObject var state: AppState
    @State private var showRenewal = false
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            List {
                Section("Account") {
                    LabeledContent("Scadenza credenziali",
                                   value: state.expirySec > 0
                                       ? Logic.formatDate(expDateSec: state.expirySec)
                                       : "Non disponibile")
                    if state.expirySec > 0 {
                        LabeledContent("Giorni rimanenti",
                                       value: "\(max(Logic.daysRemaining(expDateSec: state.expirySec), 0))")
                    }
                    if let status = state.account?.status, !status.isEmpty {
                        LabeledContent("Stato", value: status)
                    }
                    if let max = state.account?.maxConnections, !max.isEmpty {
                        let active = state.account?.activeConnections ?? ""
                        LabeledContent("Connessioni",
                                       value: active.isEmpty ? max : "\(active) / \(max)")
                    }
                    Button {
                        showRenewal = true
                    } label: {
                        Label("Rinnova su Telegram @\(Logic.telegramUsername)",
                              systemImage: "paperplane.fill")
                    }
                }

                Section("Contenuti") {
                    LabeledContent("Canali live", value: "\(state.liveItems.count)")
                    LabeledContent("Film", value: "\(state.filmItems.count)")
                    LabeledContent("Serie TV", value: "\(state.seriesGroups.count)")
                    if let updated = state.lastUpdated {
                        LabeledContent("Ultimo aggiornamento",
                                       value: updated.formatted(date: .abbreviated,
                                                                time: .shortened))
                    }
                    Button {
                        Task { await state.refreshContents() }
                    } label: {
                        if state.isRefreshing {
                            HStack {
                                ProgressView()
                                Text("Aggiorno i contenuti…")
                            }
                        } else {
                            Label("Aggiorna contenuti ora", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(state.isRefreshing)
                }

                Section("Impostazioni") {
                    Toggle("Salva accesso su questo iPhone",
                           isOn: Binding(get: { state.saveAccess },
                                         set: { state.saveAccess = $0 }))
                        .tint(Theme.green)
                    NavigationLink {
                        HiddenView()
                    } label: {
                        Label("Contenuti nascosti (\(state.hiddenItems.count))",
                              systemImage: "eye.slash")
                    }
                    Button {
                        state.clearCache()
                    } label: {
                        Label("Svuota cache contenuti", systemImage: "trash")
                    }
                }

                Section("Assistenza") {
                    NavigationLink {
                        FaqView()
                    } label: {
                        Label("FAQ e assistenza", systemImage: "questionmark.circle")
                    }
                }

                Section {
                    Button(role: .destructive) {
                        confirmLogout = true
                    } label: {
                        Label("Esci dal profilo", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } footer: {
                    Text("PRIME TV 1.0 · Player per il tuo servizio autorizzato. Le credenziali restano solo su questo iPhone.")
                }
            }
            .navigationTitle("Profilo")
            .sheet(isPresented: $showRenewal) {
                RenewalSheet().environmentObject(state)
            }
            .confirmationDialog("Uscire dal profilo?", isPresented: $confirmLogout,
                                titleVisibility: .visible) {
                Button("Esci", role: .destructive) { state.logout() }
                Button("Annulla", role: .cancel) {}
            } message: {
                Text(state.saveAccess
                     ? "I contenuti non saranno visibili finché non rientri. L'accesso salvato resta su questo iPhone per rientrare con un tocco."
                     : "Dovrai reinserire i dati di accesso.")
            }
        }
    }
}

struct HiddenView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Group {
            if state.hiddenItems.isEmpty {
                EmptyStateView(icon: "eye",
                               title: "Nessun contenuto nascosto",
                               message: "Tieni premuto un canale o un film nella lista e tocca «Nascondi» per non vederlo più.")
            } else {
                List {
                    Section {
                        Button("Ripristina tutto") { state.restoreHidden() }
                    }
                    ForEach(state.hiddenItems) { item in
                        HStack {
                            LogoImage(url: item.logoURL, size: 40)
                            Text(item.name).lineLimit(2)
                            Spacer()
                            Button("Ripristina") {
                                state.unhide(item)
                            }
                            .font(.subheadline.bold())
                        }
                    }
                }
            }
        }
        .navigationTitle("Contenuti nascosti")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - FAQ (testi coerenti con l'app Android)

struct FaqEntry: Identifiable {
    let title: String
    let text: String
    var portalButton: Bool = false
    var id: String { title }
}

enum Faq {
    static let portalURL = "https://u-ils0jxukgulw.canaleaggiornamenti.com/"

    static let entries: [FaqEntry] = [
        FaqEntry(
            title: "Nascondere canali inutili",
            text: """
            Quei canali aggiuntivi non sono un errore, ma sono inseriti appositamente per garantire un'alternativa nel caso in cui qualche canale presenti problemi.

            Sono infatti forniti da provider differenti, quindi, se uno dovesse avere difficoltà, è possibile utilizzare un altro canale alternativo.

            Per questo motivo, è consigliabile non modificare la configurazione originale.

            La soluzione più pratica è selezionare i canali che interessano e inserirli nei preferiti, così da visualizzare soltanto quelli utilizzati abitualmente.

            Se proprio non vuoi vedere alcuni canali, tienili premuti nella lista e tocca «Nascondi»: non compariranno più in Home, liste e ricerca. Non vengono cancellati: puoi ripristinarli da Profilo → Contenuti nascosti.
            """),
        FaqEntry(
            title: "Area riservata clienti",
            text: """
            📺 NOVITÀ ESCLUSIVA – PORTALE CLIENTI

            Abbiamo attivato una funzione dedicata ai nostri clienti: un portale dove consultare in anticipo i contenuti e i canali sui quali trovare ciò che interessa.

            Film, serie TV, sport, eventi e contenuti premium: tutto organizzato in un unico spazio.

            Una soluzione pensata per permettere ai clienti di sapere dove cercare i contenuti desiderati.

            LINK:
            \(portalURL)
            """,
            portalButton: true),
        FaqEntry(
            title: "Guida per risolvere i blocchi durante la visione IPTV",
            text: """
            Se durante la visione di film, serie TV o dirette televisive si verificano blocchi o rallentamenti, è consigliabile seguire queste procedure:

            1. Manutenzione del dispositivo
            • Aggiornare l'iPhone all'ultima versione disponibile.
            • Svuotare la cache dell'app (Profilo → Svuota cache contenuti).
            • Liberare memoria ed eliminare le applicazioni inutilizzate.

            2. Applicazioni in background
            Durante l'utilizzo dell'app, limitare il più possibile l'esecuzione di altre applicazioni in background.

            3. Riavvio del modem
            • Spegnere il modem per circa 4-5 minuti.
            • Riaccenderlo e attendere il ripristino della connessione.

            4. Connessione 5G
            In caso di blocchi con rete 5G, riavviare il dispositivo, disattivare la connessione dati, attendere qualche minuto e riattivarla.

            5. Utilizzo di una VPN
            In alternativa, provare una VPN gratuita, come Proton VPN (disponibile su App Store). Collegarsi alla VPN prima di aprire l'app.

            6. Blocchi durante le dirette TV
            Se una diretta continua a bloccarsi, il problema potrebbe dipendere anche dalla sorgente del segnale: provare lo stesso canale attraverso un fornitore di segnale differente.

            IMPORTANTE: i blocchi possono dipendere dal dispositivo, dalla connessione Internet o dalla sorgente del segnale.
            """),
        FaqEntry(
            title: "Privacy",
            text: """
            Per quanto riguarda la privacy, tranquillo: utilizziamo server dedicati con sistemi VPN che servono a proteggere la connessione e a mascherare il tuo indirizzo IP. In pratica, il tuo operatore Internet non vede direttamente il traffico verso il servizio finale, perché la connessione viene instradata attraverso un server VPN. Questo aggiunge un livello di privacy e protegge i dati durante il collegamento.

            Le tue credenziali restano solo su questo iPhone (la password è custodita nel Portachiavi iOS) e non vengono inviate a nessun altro server oltre a quello del tuo servizio.
            """),
        FaqEntry(
            title: "Come usare l'app",
            text: """
            • Home: trovi solo gli ultimi film aggiunti e le ultime serie TV aggiunte. Canali live, ricerca, preferiti e profilo sono nella barra in basso.

            • Contenuti nuovi: l'app li aggiorna in automatico; puoi anche aggiornarli subito da Profilo → Aggiorna contenuti ora, oppure trascinando in basso la Home.

            • Un canale non parte: riprova e controlla la connessione. Alcuni contenuti possono essere offline sul server. Su iPhone i formati riproducibili sono HLS e MP4: per i file MKV l'app propone l'apertura con VLC, se installato.

            • Accesso: i dati si inseriscono una volta. Da Profilo puoi attivare o disattivare «Salva accesso» e uscire dal profilo; dopo l'uscita i contenuti non sono visibili finché non rientri.

            • Finestra piccola: mentre guardi, scorri verso l'alto per tornare alla Home: il video continua in una finestra piccola (Picture in Picture).

            • Scadenza e rinnovo: in alto vedi sempre la scadenza delle credenziali; con il pulsante Telegram puoi chiedere il rinnovo al referente (1, 3, 6 o 12 mesi) con un messaggio già pronto.

            • Le tue credenziali restano solo su questo iPhone: non condividerle e non incollarle in chat.
            """),
    ]
}

struct FaqView: View {
    var body: some View {
        List(Faq.entries) { entry in
            NavigationLink {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(entry.text)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if entry.portalButton, let url = URL(string: Faq.portalURL) {
                            Link(destination: url) {
                                Label("Apri il portale clienti",
                                      systemImage: "safari.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.green)
                        }
                    }
                    .padding()
                }
                .background(Theme.background.ignoresSafeArea())
                .navigationTitle(entry.title)
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                Text(entry.title)
            }
        }
        .navigationTitle("FAQ e assistenza")
        .navigationBarTitleDisplayMode(.inline)
    }
}
