# Ukishima

Ukishima (浮島, „schwimmende Insel“) ist eine Mac-App für Notch, Dock, Launcher und Widgets.
Sie bündelt Systemwerkzeuge in der Menüleiste und unter der Notch und lässt sich über
installierbare Widgets erweitern.

- Apple Silicon, macOS 26 oder neuer
- Gebaut mit den Xcode Command Line Tools, ohne Xcode-Projekt
- Lokal signiert, ohne Apple-Developer-ID

## Funktionen

- **Notch:** Übersicht mit Musik, Widgets, Monat und Terminen; dazu Ablage, Zwischenablage,
  Timer, Kalender und Live-Anzeigen für Musik, Laden, Kopfhörer, Lautstärke und Downloads.
  Auf dem MacBook bleibt die Fläche unter der Kamera frei.
- **Dock:** eigenes Dock mit Apps, Widgets (Uhr, Termin, Musik, Fokus-Timer), laufenden Apps,
  Downloads und Papierkorb. Unten, links oder rechts, in drei Größen, auf einem wählbaren
  Bildschirm. Das System-Dock wird dafür nur automatisch ausgeblendet.
- **Launcher:** alle Apps im Vollbild, mit Suche, Ordnern, Dateisuche und Rechner (⌥ Leertaste).
- **Ichiba (市場):** Fenster zum Laden, Aktualisieren und Entfernen von Widgets aus dem
  Katalog [ukishima-app/widgets](https://github.com/ukishima-app/widgets).
- **Widgets:** Web-Pakete (`manifest.json` + HTML), abgeschottet in einer eigenen Ansicht,
  Netzwerk nur zu den Adressen aus dem Manifest. Siehe `Widgets/README.md`.

## Bauen

```sh
./build.sh --install
```

Das baut die App, signiert sie lokal und installiert sie nach `/Applications`.

## Lizenz

GPL-3.0-or-later. Siehe `LICENSE` und `NOTICE`.

© 2026 Jakob Benkner · jblab.de
