# NeoInsel

Eine kleine Mac-App, die die Dynamic Island des iPhones auf dem MacBook nachbildet.

<p>
  <img src="Bilder/insel-klein.png" width="212" alt="Kleine Insel mit laufender Musik und Timer">
</p>

<p>
  <img src="Bilder/insel-musik.png" width="352" alt="Aufgeklappte Insel mit Musik, nächstem Spiel, Timer-Knöpfen, Wetter und Akku">
  <img src="Bilder/insel-timer.png" width="352" alt="Aufgeklappte Insel mit laufendem Timer">
</p>

## Funktionen

- **Musik und Videos:** zeigt und steuert Apple Music, Spotify sowie Videos in Safari und Chrome
- **Timer:** starten, pausieren und verlängern
- **Kalender:** nächster Termin mit Erinnerung zehn Minuten vorher
- **Wetter:** aktuelle Temperatur am Standort
- **Fußball:** Spielstände des Lieblingsteams (Bundesliga, 2. Bundesliga, 3. Liga, DFB-Pokal)
- **System:** Akku, Netzteil, Lautstärke, Helligkeit und Wahl der Tonausgabe
- **Ablage:** bis zu fünf Dateien griffbereit halten

## Installation

NeoInsel läuft ab macOS 14.4.

1. `NeoInsel.zip` unter [Releases](../../releases/latest) herunterladen und öffnen.
2. `NeoInsel` in den Ordner **Programme** ziehen und starten.
3. Die Berechtigungen für Kalender, Standort und die Steuerung von Musik und Browser erlauben. Jede davon ist freiwillig, ohne sie fehlt nur die jeweilige Funktion.

Die App ist signiert und von Apple notarisiert.

Die Einstellungen stecken hinter dem Zahnrad in der aufgeklappten Insel.

## Datenschutz

- Für das Wetter wird ein auf etwa 10 km gerundeter Standort an Open-Meteo gesendet. Das Wetter lässt sich ausschalten.
- Spielstände kommen von OpenLigaDB. Übertragen wird nur die gewählte Liga.
- Vorschaubilder von YouTube-Videos werden von YouTube geladen.
- Termine bleiben auf dem Mac.

## Selbst bauen

Dafür wird Xcode gebraucht. `NeoInsel installieren.command` baut die App, legt sie in den Programme-Ordner und ins Dock und startet sie. Alternativ `NeoInsel.xcodeproj` in Xcode öffnen, unter „Signing & Capabilities“ das eigene Team wählen und dort starten.

## Datenquellen

- [Open-Meteo](https://open-meteo.com)
- [OpenLigaDB](https://www.openligadb.de)

## Lizenz

Der Code steht unter der [MIT-Lizenz](LICENSE).

NeoInsel ist ein privates Projekt und steht in keiner Verbindung zu Apple.
