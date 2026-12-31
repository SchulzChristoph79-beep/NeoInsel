# NeoInsel

Eine kleine Mac-App, die die Dynamic Island des iPhones auf dem MacBook nachbildet.

## Funktionen

- **Musik und Videos:** zeigt und steuert Apple Music, Spotify sowie Videos in Safari und Chrome
- **Timer:** starten, pausieren und verlängern
- **Kalender:** nächster Termin mit Erinnerung zehn Minuten vorher
- **Wetter:** aktuelle Temperatur am Standort
- **Fußball:** Spielstände des Lieblingsteams (Bundesliga, 2. Bundesliga, 3. Liga, DFB-Pokal)
- **System:** Akku, Netzteil, Lautstärke, Helligkeit und Wahl der Tonausgabe
- **Ablage:** bis zu fünf Dateien griffbereit halten

## Voraussetzungen

- macOS 14.4 oder neuer
- Xcode

## Installation

1. Projekt herunterladen.
2. `NeoInsel installieren.command` doppelklicken.

Das Skript baut die App, legt sie in den Programme-Ordner und ins Dock und startet sie. Alternativ `NeoInsel.xcodeproj` in Xcode öffnen, unter „Signing & Capabilities“ das eigene Team wählen und dort starten.

Die Einstellungen stecken hinter dem Zahnrad in der aufgeklappten Insel.

## Datenschutz

- Für das Wetter wird ein auf etwa 10 km gerundeter Standort an Open-Meteo gesendet. Das Wetter lässt sich ausschalten.
- Spielstände kommen von OpenLigaDB. Übertragen wird nur die gewählte Liga.
- Vorschaubilder von YouTube-Videos werden von YouTube geladen.
- Termine bleiben auf dem Mac.

## Datenquellen

- [Open-Meteo](https://open-meteo.com)
- [OpenLigaDB](https://www.openligadb.de)

NeoInsel ist ein privates Projekt und steht in keiner Verbindung zu Apple.
