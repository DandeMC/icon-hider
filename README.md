# Icon Hider

[![Tests](https://github.com/DandeMC/icon-hider/actions/workflows/tests.yml/badge.svg)](https://github.com/DandeMC/icon-hider/actions/workflows/tests.yml)

Versteckt Menüleisten-Icons auf **macOS 27** – mit einer festen Liste pro App statt
Positionen in der Leiste. Wo ein Icon steht, spielt keine Rolle.

![App-Symbol](docs/app-symbol.png)

> **Wichtig:** Icon Hider nutzt eine **private Apple-Schnittstelle** (den Prüfungsmodus des
> Frameworks `MenuBarClientCore`). Eine öffentliche Schnittstelle zum Verstecken fremder Icons
> gibt es unter macOS 27 nicht. Jedes macOS-Update kann das ändern; dann meldet Icon Hider
> „nicht verfügbar“ und versteckt nichts. Kein Apple-Produkt, Nutzung auf eigenes Risiko.

## Funktionen

- **Drei Stufen pro App:** „Sichtbar“, „Versteckt“ (weg, solange eingeklappt) und
  „Immer versteckt“ (bleibt auch beim Zeigen weg).
- **Pfeil in der Menüleiste** zum Zeigen und Verstecken, vier schwarz-weiße Stile.
- **Schublade** (Rechtsklick auf den Pfeil): zeigt eine versteckte App kurz, öffnet ihr Menü
  und versteckt sie von selbst wieder, sobald du fertig bist.
- **Suchfeld** (⌃⌥⌘F): App-Namen tippen, ↩ öffnet ihr Menü.
- **Präsentationsmodus** (⌃⌥⌘P): versteckt alle Icons fremder Apps; auf Wunsch automatisch,
  sobald der Bildschirm gespiegelt wird.
- **Unterwegs-Modus:** Ohne externen Bildschirm verschwinden zusätzlich markierte Apps.
- **Automatisch wieder verstecken** nach 5–60 Sekunden.
- **Neue Apps:** Taucht eine neue App mit Icon auf, fragt Icon Hider einmal nach.
- **Klick auf die Uhr** öffnet die Mitteilungszentrale, auch während Icons versteckt sind.
- **Doppelpfeil (»)** von macOS auf Wunsch automatisch mit öffnen.
- **Engere Icon-Abstände** für mehr Platz neben der Notch.
- **Frei wählbare Kurzbefehle**, Einstellungen mit Diagnose („Diagnose kopieren“).

## Was anders ist als bei Hidden Bar

| Hidden Bar | Icon Hider |
|---|---|
| Liest bei jedem Einklappen die **Positionen** der Icons und rät daraus, was links vom Pfeil steht | Feste Zuordnung pro App, ohne Positionen und ohne Timing |
| Apps, die nicht schnell genug antworten, bleiben sichtbar | Jede App mit Bundle-ID lässt sich verstecken, auch ohne Antwort |
| Bedienungshilfen sind Pflicht | Verstecken klappt auch ohne; Bedienungshilfen nur für Komfortfunktionen |
| Viele verstreute Zustände | Eine reine Planungsfunktion plus eine zentrale Steuerung, beide mit Tests |
| Fehler sieht man nur im Terminal-Log | Die Einstellungen zeigen pro App, warum macOS sie trotzdem versteckt |
| Hält den Prüfungsmodus auch, wenn nichts zu verstecken ist | Hält ihn nur, solange wirklich eine versteckte App läuft |

## Voraussetzungen

- macOS 27 auf einem Mac mit Apple-Chip
- Xcode 27 (für Swift, `actool` und das App-Symbol)
- Die App muss aus **/Applications** laufen. Sonst versteckt macOS auch ihren eigenen Knopf;
  Icon Hider verweigert das Verstecken dann.

## Fertige App herunterladen

Unter [Releases](https://github.com/DandeMC/icon-hider/releases) liegt die fertige App als Zip.

1. Zip herunterladen und doppelklicken.
2. `IconHider.app` nach **/Applications** ziehen.
3. Öffnen. Die App ist nicht von Apple beglaubigt, darum blockiert macOS sie beim ersten Mal:
   Systemeinstellungen › Datenschutz & Sicherheit › ganz unten „Dennoch öffnen“ und bestätigen.
   Oder im Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/IconHider.app
   ```

4. Rechtsklick auf den Pfeil › Einstellungen › Bedienungshilfen „Freigeben …“.

Neue Version hochladen (baut, packt, prüft die Signatur und lädt das Zip zum Release
„v<Version>“ aus `Resources/Info.plist`; gibt es das Release schon, wird die App ersetzt):

```bash
scripts/release.sh
```

## Bauen und installieren

```bash
scripts/build.sh --install
```

Das baut eine Release-Version, übersetzt das App-Symbol, signiert die App, kopiert sie nach
`/Applications` und startet sie. Der Build-Ordner liegt in `~/Library/Caches/IconHider/build`,
also außerhalb des Projektordners (praktisch, falls der in einem Cloud-Sync-Ordner liegt).

Tests (Kernlogik, 62 Tests):

```bash
swift test --scratch-path ~/Library/Caches/IconHider/build
```

Auf GitHub laufen Bauen, Tests und das komplette App-Paket bei jedem Push automatisch auf
macOS 27 mit Xcode 27.2 (`.github/workflows/tests.yml`); das Abzeichen oben zeigt das Ergebnis.

Prüfen, ob macOS den Prüfungsmodus von dieser App annimmt (erlaubt alle Apps, versteckt also
nichts absichtlich, und hebt nach einer Sekunde wieder auf):

```bash
/Applications/IconHider.app/Contents/MacOS/IconHider --selftest
```

### Signatur

`build.sh` signiert mit dem ersten, was es findet:

1. `SIGN_IDENTITY` aus der Umgebung,
2. einem „Apple Development“-Zertifikat (Xcode › Einstellungen › Accounts),
3. dem lokalen Zertifikat „Icon Hider Local Signing“,
4. sonst ad hoc.

Wichtig ist eine **gleichbleibende Signatur**: Bei einer Ad-hoc-Signatur vergisst macOS die
Freigabe für die Bedienungshilfen nach jedem Build. Ohne Apple-Konto hilft das lokale
Zertifikat – es gilt nur auf dem eigenen Mac, und nur `codesign` darf seinen Schlüssel benutzen:

```bash
scripts/create-signing-cert.sh            # anlegen
scripts/create-signing-cert.sh --remove   # wieder entfernen
```

Ändert sich die Signatur doch einmal, die Freigabe neu erteilen: Systemeinstellungen ›
Datenschutz & Sicherheit › Bedienungshilfen › alten Eintrag „IconHider“ mit „–“ entfernen, dann
in Icon Hider › Einstellungen auf „Freigeben …“ klicken.

Eine fertige App zum Weitergeben bräuchte eine Apple-Entwickler-ID und Apples Beglaubigung
(Notarisierung); ohne sie warnt macOS beim Öffnen einer heruntergeladenen Kopie.

### Erster Start

1. Rechtsklick auf den Pfeil › Einstellungen.
2. Bedienungshilfen freigeben (für Icon-Erkennung, Schublade, Suche, Uhr-Klick, Doppelpfeil).
3. In der Liste „Apps in der Menüleiste“ festlegen, was „Versteckt“ oder „Immer versteckt“ ist.
4. Auf den Pfeil klicken.

## Bedienung

- **Klick auf den Pfeil:** Icons verstecken oder zeigen.
- **Rechtsklick (oder ⌥-/⌃-Klick):** die **Schublade** mit allem, was gerade versteckt ist, nach
  Grund sortiert, dazu Suchen, Präsentationsmodus und Einstellungen. Ein Klick auf eine App zeigt
  nur diese und öffnet ihr Menü. Sie verschwindet von selbst wieder, sobald du danach woanders
  hinklickst; solange ihr Menü oder Popover offen ist, bleibt sie stehen. Unter „Von macOS
  versteckt“ stehen Apps, die außerhalb von /Applications laufen – für sie wird kurz die ganze
  Leiste gezeigt.
- **Kurzbefehle** (in den Einstellungen änderbar oder abschaltbar):
  - ⌃⌥⌘M Icons zeigen / verstecken – auch der Notausgang, falls der Knopf nicht zu sehen ist
  - ⌃⌥⌘F Suchfeld: tippen, mit ↑↓ wählen, ↩ öffnet das Menü der App, esc schließt
  - ⌃⌥⌘P Präsentationsmodus: Der Pfeil bekommt einen Punkt; ein Klick darauf beendet ihn. Im
    Präsentationsmodus blitzt nichts auf (kein Uhr-Trick, keine „ganze Leiste“).
- **Unterwegs verstecken:** Haken pro sichtbarer App. Ist nur der eingebaute Bildschirm
  angeschlossen, verschwindet sie zusätzlich; mit externem Bildschirm ist sie wieder da.
- **Automatisch wieder verstecken** nach 5–60 s (Standard: aus). Gewartet wird, solange die
  Maus in der Menüleiste ist oder ein Menü bzw. Popover offen ist.
- **Neue Apps:** „Sichtbar lassen“, „Verstecken“ oder „Immer verstecken“.
- **Klick auf die Uhr:** Solange etwas versteckt ist, ignoriert macOS Klicks auf Datum und
  Uhrzeit. Icon Hider hebt die Einschränkung kurz auf, spielt den Klick nach und setzt sie nach
  etwa 40 ms zurück; die Mitteilungszentrale bleibt offen, die versteckten Icons blitzen ganz
  kurz auf. Abschaltbar.
- **Doppelpfeil (»):** Passen nicht alle Icons neben die Notch, zeigt macOS einen Doppelpfeil.
  „Automatisch mit öffnen“ öffnet ihn beim Zeigen (gemessen: 0,6 s danach) und schließt ihn
  beim Verstecken. Standard: „Selbst öffnen“.
- **Abstand zwischen den Icons:** „Eng“ spart rund 8 pt pro Icon. Ändert eine versteckte
  Systemeinstellung, die jede App bei ihrem nächsten Start übernimmt – für alle auf einmal: ab-
  und wieder anmelden.
- **Neustart der Menüleiste:** Startet macOS sie neu (Absturz, Update), setzt Icon Hider das
  Verstecken nach etwa 2 Sekunden wieder durch.
- **Einstellungen öffnen:** Rechtsklick › Einstellungen, oder die laufende App noch einmal
  öffnen (Finder, Spotlight). Das Fenster stellt sich so hoch, dass alle Einstellungen zu sehen
  sind; nur die App-Liste darunter scrollt.

### Symbol in der Menüleiste

Vier schwarz-weiße Pfeile, links jeweils „versteckt“, rechts „sichtbar“. macOS färbt sie selbst
passend zu heller oder dunkler Leiste:

![Pfeil-Stile](docs/pfeil-stile.png)

### App-Symbol

Der Pfeil mit Kante, dahinter lugt ein halb verdecktes App-Symbol hervor. Gebaut als
Icon-Composer-Symbol (`Resources/AppIcon.icon`) mit zwei Glas-Ebenen: macOS 26/27 zeigt es im
Glas-Stil und erzeugt dunkle und getönte Variante selbst; ältere Systeme bekommen die
mitgelieferte `AppIcon.icns`. Die Ebenen zeichnet `scripts/make-icon.swift`:

```bash
swift scripts/make-icon.swift
```

### Notausgang, Zurücksetzen, Protokoll

Beendet sich Icon Hider (auch per `pkill -x IconHider` oder Absturz), hebt macOS die
Einschränkung selbst auf, und alles ist wieder sichtbar.

```bash
defaults delete io.github.dandemc.IconHider
```

```bash
log stream --predicate 'subsystem == "io.github.dandemc.IconHider"'
```

Bis Version 0.1.0 lautete die interne Kennung `local.iconhider.IconHider`; deren Einstellungen
übernimmt Icon Hider beim ersten Start einmalig.

## Grenzen (macOS 27, gelten für jedes Tool)

- **Nur ganze Apps:** Eine App mit mehreren Icons ist ganz sichtbar oder ganz versteckt.
- **Apps außerhalb von /Applications** versteckt macOS beim Einklappen immer, egal was
  eingestellt ist (z. B. Synology Drive aus `~/Library/Application Support`). Die Einstellungen
  zeigen diese Apps mit Warnung und „Im Finder zeigen“.
- **Prozesse ohne Bundle-ID** lassen sich nicht erlauben und verschwinden beim Einklappen.
- **macOS' eigene Elemente** wie Fokus, „Läuft gerade“, Live-Aktivitäten und die Kamera- bzw.
  Mikrofonanzeige versteckt macOS im Prüfungsmodus selbst.
- **Tastenkürzel** für Kontroll- und Mitteilungszentrale bleiben gesperrt, solange etwas
  versteckt ist; den Klick auf die Uhr fängt Icon Hider ab.
- Für Icons, die du **nie** brauchst, ist Systemeinstellungen › Menüleiste besser: Dort lässt
  sich das Icon einer App ganz abschalten, ohne Nebenwirkungen.

## Aufbau

```
Sources/
  MenuBarPrivate/          Objective-C-Brücke zum privaten Framework (fängt Exceptions ab)
  IconHiderCore/           reine Logik ohne AppKit, mit Tests
    VisibilityPolicy         berechnet die Erlaubt-Liste aus Zuordnung, Modus und laufenden Apps
    RestrictionCoordinator   einzige Stelle, die Einschränkungen anlegt, tauscht und aufhebt:
                             neueste Anfrage gewinnt, erst neu dann alt, Timeout, im Zweifel sichtbar
    SectionStore             speichert alle Einstellungen
    SettingsMigration        übernimmt Einstellungen der früheren Kennung
    AppCatalog               baut die Einstellungsliste inkl. Warnungen
    Drawer                   Einträge von Schublade und Suche und wann eine kurz gezeigte App fertig ist
    Clock                    Uhr-Klick: Trefferfläche, Versuche, Zeitpunkte
    Overflow                 Doppelpfeil: Einstellung und welcher geöffnet wird
    Features                 Auto-Hide, unterwegs/Schreibtisch, neue Apps, Icon-Abstand
    Shortcuts                Tastenkombinationen, Standardwerte, doppelt vergeben
    SearchRanking            Reihenfolge der Treffer im Suchfeld
  IconHider/               die App
    BarController            Pfeil, Schublade, Präsentation, unterwegs, Auto-Hide, neue Apps,
                             Kurzbefehle, Neustart der Menüleiste, Ruhezustand
    Extras                   Bildschirme, offene Menüs, Icon-Abstand, Rückfrage, Suchfeld
    ArrowStyle               die Pfeil-Symbole
    AssessmentActivator      Anbindung an den Prüfungsmodus
    MenuBarInventory         Bedienungshilfen: Icons zählen, Icon „anklicken“
    MenuBarClock             Uhr finden, Mitteilungszentrale erkennen, Klick nachspielen
    SystemOverflow           Doppelpfeil finden, öffnen und schließen
    RunningAppsMonitor       laufende Apps (auch Hintergrund-Apps)
    Settings                 Einstellungsfenster (SwiftUI), passt seine Höhe dem Inhalt an
    Support                  Protokoll, Kurzbefehle (Carbon), Autostart, Hinweise
    SelfTest                 --selftest
Tests/IconHiderCoreTests/  62 Tests
Resources/
  Info.plist
  AppIcon.icon/            App-Symbol (Icon Composer)
scripts/
  build.sh                 bauen, Symbol übersetzen, signieren, installieren
  release.sh               bauen, packen und als GitHub-Release hochladen
  create-signing-cert.sh   lokales Signatur-Zertifikat anlegen oder entfernen
  make-icon.swift          Ebenen des App-Symbols zeichnen
```

## Nächste Schritte

- Am Gerät noch ungetestet: der Wechsel zwischen „unterwegs“ und „Schreibtisch“ beim An- und
  Abstecken des Bildschirms und der automatische Präsentationsmodus beim Spiegeln (die Logik
  dahinter ist getestet).

## Lizenz und Herkunft

MIT-Lizenz, siehe [LICENSE](LICENSE).

Den Weg über den Prüfungsmodus von `MenuBarClientCore` und viele Erkenntnisse zu seinen Grenzen
hat das Projekt [Hidden Bar](https://github.com/consolelabs/hidden) gefunden und dokumentiert.
Der Code hier ist neu geschrieben; Einzelheiten und Hidden Bars Lizenz stehen in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
