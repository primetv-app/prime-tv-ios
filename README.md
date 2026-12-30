# PRIME TV per iPhone (iOS)

Versione iPhone nativa (SwiftUI, iOS 16+, iPhone e iPad) della stessa
app PRIME TV Android: login con server/username/password oppure URL
playlist M3U, Home con soli **Ultimi film aggiunti** e **Ultime serie
TV aggiunte**, barra in basso Home/Live/Cerca/Preferiti/Profilo,
scadenza credenziali in alto con rinnovo Telegram @Gngeo00, FAQ e
assistenza. L'app parte **vuota**: nessun server e nessuna credenziale
incorporati, i dati li inserisce l'utente dentro l'app (password e URL
playlist custoditi nel Portachiavi iOS).

## ⚠️ Su iPhone non esiste l'installazione tipo APK/Downloader

A differenza di Android/Fire TV, su iOS **non si può installare
un'app da un codice o da un link diretto**: Apple richiede che ogni
app sia **firmata** con un certificato collegato a un Apple ID.
Per questo qui produciamo un file **IPA non firmato** (compilato
automaticamente da GitHub Actions su macOS) che va firmato e
installato con uno dei metodi sotto.

## Metodo 1 — AltStore / SideStore (gratis, con il proprio Apple ID)

È il metodo consigliato per uso personale.

1. Scarica l'ultimo `PrimeTV.ipa` dalla release GitHub **ios-latest**
   di questo repository (oppure dall'artifact della GitHub Action).
2. Installa **AltStore** (https://altstore.io) oppure **SideStore**
   (https://sidestore.io) seguendo la loro guida:
   - AltStore richiede un computer (Windows/Mac) con AltServer per la
     prima installazione e per i rinnovi via Wi-Fi.
   - SideStore, dopo la prima configurazione, rinnova da solo
     sull'iPhone (richiede una VPN locale gratuita, come spiegato
     nella loro guida).
3. Apri AltStore/SideStore sull'iPhone, accedi con il **tuo Apple ID**
   (le credenziali vanno solo in AltStore/SideStore, mai in chat) e
   installa `PrimeTV.ipa` da *Le mie app → +*.
4. Se iOS lo chiede: Impostazioni → Generali → VPN e gestione
   dispositivi → autorizza il tuo Apple ID come sviluppatore.

### Limiti dell'Apple ID gratuito

- La firma dura **7 giorni**: allo scadere l'app non si apre più
  finché non viene "rinnovata" (AltStore lo fa via Wi-Fi con il
  computer acceso; SideStore lo fa da solo se configurato bene).
  I dati dentro l'app (accesso salvato, preferiti) **non si perdono**
  con il rinnovo.
- Massimo **3 app** firmate contemporaneamente con lo stesso Apple ID
  gratuito e 10 App ID a settimana.
- A ogni nuova versione dell'IPA si reinstalla sopra la precedente
  con lo stesso metodo, senza perdere i dati.

## Metodo 2 — TestFlight / App Store (Apple Developer, 99 €/anno)

Con un account **Apple Developer Program** a pagamento:

- l'app si firma con il certificato del team e si distribuisce via
  **TestFlight** (fino a 10.000 tester, build valida 90 giorni,
  installazione con un link, niente rinnovi settimanali);
- oppure si pubblica su **App Store** dopo la revisione Apple.
  Attenzione: Apple è severa con i player IPTV — l'app deve restare
  un player generico senza contenuti/servizi precaricati e la
  descrizione deve chiarirlo, altrimenti rischia il rifiuto
  (guideline 5.2.3 / 4.2.3).

In questo caso la firma va fatta da Xcode/Fastlane con le credenziali
del team: il workflow CI qui produce l'IPA **non firmato** e non
contiene certificati né password.

## Limiti dei formati video su iOS

Il player di iPhone (AVPlayer) riproduce **HLS (.m3u8)** e **MP4/MOV**
(H.264/HEVC). Rispetto ad Android:

- i canali live `.ts` vengono richiesti nella variante `.m3u8`
  (la playlist Xtream è scaricata con `output=m3u8`);
- i film/episodi **MKV/AVI** (comuni in molti cataloghi VOD) **non**
  sono riproducibili da AVPlayer: l'app lo dichiara e propone
  l'apertura in **VLC** per iOS, se installato;
- alcuni codec audio (es. AC3/DTS) possono restare muti anche in MP4;
- Picture in Picture disponibile durante la riproduzione.

## Come si compila (CI)

`.github/workflows/ios.yml`, a ogni push su `main` o manualmente
(*Actions → PRIME TV iOS → Run workflow*):

1. runner `macos-latest`, installa XcodeGen (`brew install xcodegen`);
2. `xcodegen generate` da `project.yml` (bundle id `com.primetv.app`,
   nome PRIME TV, versione 1.0, iOS 16+);
3. `xcodebuild` Release per `iphoneos` con
   `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO`;
4. impacchetta `Payload/PrimeTV.app` in `PrimeTV.ipa`;
5. pubblica/aggiorna la release **ios-latest** con asset
   `PrimeTV.ipa` (`gh release upload --clobber`, idempotente).

Per compilare in locale serve un Mac con Xcode: `brew install
xcodegen && xcodegen generate && open PrimeTV.xcodeproj`.

## Struttura

- `PrimeTV/Logic.swift` — logica pura (parser M3U, classificazione
  Live/Film/Serie TV con sport sempre in Live, ordinamento ultimi
  aggiunti, messaggio rinnovo senza password), porting dell'Android.
- `PrimeTV/AppState.swift` — sessione, catalogo con cache su disco,
  preferiti/recenti/nascosti, ricerca in background.
- `PrimeTV/XtreamAPI.swift` — scadenza, trama film/serie
  (`get_vod_info`/`get_series_info`), ora in onda (`get_short_epg`).
- `PrimeTV/*View.swift` — schermate SwiftUI (login, Home, Live,
  Cerca, Preferiti, Profilo, dettaglio, player AVPlayer con PiP,
  rinnovo Telegram, FAQ).
- `PrimeTVTests/LogicTests.swift` — test XCTest della logica pura
  (solo dati finti, nessun server reale).
- `tools/verify_static.py` — verifica statica senza Xcode
  (struttura, coerenza project/workflow, nessuna credenziale).

## Note oneste

- La prima compilazione vera avviene nella CI GitHub Actions:
  l'ambiente di sviluppo qui non ha Xcode, quindi eventuali errori
  di compilazione Swift emergeranno al primo run e andranno corretti.
- Riproduzione, trama/EPG e scadenza dipendono dal servizio
  dell'utente: se il pannello non li fornisce, l'app lo dichiara
  senza inventare dati.
- Il messaggio di rinnovo Telegram contiene username, scadenza e
  durata scelta: **mai la password**. È solo una richiesta al
  referente, non modifica la scadenza.
