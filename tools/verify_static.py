#!/usr/bin/env python3
"""Verifica statica PRIME TV iOS (senza Xcode).

Controlla: struttura progetto, coerenza project.yml/workflow,
bilanciamento parentesi nei sorgenti Swift, assenza di credenziali
o URL playlist reali, icona 1024x1024 senza alpha, requisiti chiave
presenti nel codice. NON compila Swift: la prima compilazione vera
avviene nella CI GitHub Actions (macOS).
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
failures = []
checks = 0


def check(cond, label):
    global checks
    checks += 1
    if cond:
        print(f"  ok  {label}")
    else:
        failures.append(label)
        print(f"FAIL  {label}")


print("== Struttura ==")
required = [
    "project.yml", "README.md", ".github/workflows/ios.yml",
    "PrimeTV/PrimeTVApp.swift", "PrimeTV/Logic.swift",
    "PrimeTV/AppState.swift", "PrimeTV/XtreamAPI.swift",
    "PrimeTV/Keychain.swift", "PrimeTV/LoginView.swift",
    "PrimeTV/MainViews.swift", "PrimeTV/DetailView.swift",
    "PrimeTV/PlayerView.swift", "PrimeTV/ProfileView.swift",
    "PrimeTV/RenewalView.swift", "PrimeTV/Theme.swift",
    "PrimeTV/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
    "PrimeTV/Assets.xcassets/AppIcon.appiconset/Contents.json",
    "PrimeTVTests/LogicTests.swift",
]
for rel in required:
    check((ROOT / rel).is_file(), f"esiste {rel}")

print("== project.yml ==")
project = (ROOT / "project.yml").read_text()
for needle in ["com.primetv.app", 'iOS: "16.0"', "PrimeTVTests",
               "NSAllowsArbitraryLoads", "CFBundleDisplayName: PRIME TV",
               "UIBackgroundModes", "LSApplicationQueriesSchemes"]:
    check(needle in project, f"project.yml contiene {needle!r}")

print("== workflow CI ==")
workflow = (ROOT / ".github/workflows/ios.yml").read_text()
for needle in ["macos-latest", "xcodegen generate", "CODE_SIGNING_ALLOWED=NO",
               "CODE_SIGNING_REQUIRED=NO", "Payload", "PrimeTV.ipa",
               "ios-latest", "--clobber", "contents: write",
               "workflow_dispatch"]:
    check(needle in workflow, f"workflow contiene {needle!r}")

print("== Icona ==")
try:
    from PIL import Image
    icon = Image.open(ROOT / "PrimeTV/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
    check(icon.size == (1024, 1024), f"icona 1024x1024 ({icon.size})")
    check(icon.mode == "RGB", f"icona senza alpha ({icon.mode})")
except ImportError:
    print("  skip PIL non disponibile")
contents = json.loads(
    (ROOT / "PrimeTV/Assets.xcassets/AppIcon.appiconset/Contents.json").read_text())
check(any(i.get("filename") == "icon-1024.png" for i in contents["images"]),
      "Contents.json referenzia icon-1024.png")

print("== Sorgenti Swift ==")
swift_files = sorted((ROOT / "PrimeTV").glob("*.swift")) + \
    sorted((ROOT / "PrimeTVTests").glob("*.swift"))
all_swift = ""
for path in swift_files:
    text = path.read_text()
    all_swift += text + "\n"
    # Bilanciamento parentesi fuori da stringhe/commenti (approssimato)
    stripped = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    stripped = re.sub(r"//.*", "", stripped)
    for open_c, close_c in [("{", "}"), ("(", ")"), ("[", "]")]:
        check(stripped.count(open_c) == stripped.count(close_c),
              f"{path.name}: parentesi {open_c}{close_c} bilanciate "
              f"({stripped.count(open_c)}/{stripped.count(close_c)})")

print("== Requisiti chiave ==")
for needle, label in [
    ("Ultimi film aggiunti", "Home ultimi film"),
    ("Ultime serie TV aggiunte", "Home ultime serie"),
    ("output=m3u8", "playlist Xtream HLS"),
    ("Gngeo00", "Telegram referente"),
    ("Keychain", "password in Keychain"),
    ("allowsPictureInPicturePlayback", "PiP"),
    ("vlc://", "fallback VLC"),
    ("get_vod_info", "trama film API"),
    ("get_series_info", "trama serie API"),
    ("get_short_epg", "ora in onda EPG"),
    ("exp_date", "scadenza credenziali"),
    ("canaleaggiornamenti.com", "portale clienti FAQ"),
]:
    check(needle in all_swift, label)

print("== Nessuna credenziale / URL reale ==")
# Pattern di URL playlist con credenziali incollate nel codice.
bad = [m for m in re.findall(
    r"get\.php\?username=([A-Za-z0-9_%-]+)&password=([A-Za-z0-9_%-]+)", all_swift)
    if m[0] not in ("...",) and not m[0].startswith("utente")]
check(not bad, f"nessun URL get.php con credenziali reali {bad}")
check("markruis" not in all_swift, "nessun nome account personale nel codice")
for word in ["TODO", "FIXME", "Lorem"]:
    check(word not in all_swift, f"nessun {word} residuo")

print(f"\n{checks - len(failures)}/{checks} controlli superati")
if failures:
    print("FALLITI:", *failures, sep="\n - ")
    sys.exit(1)
