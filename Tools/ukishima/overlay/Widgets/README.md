# Ukishima-Widgets

Ein Widget ist ein Ordner mit einer `manifest.json` und einer HTML-Datei.
Ukishima zeigt es im Notch-Bereich „Widgets“ an.

## Installieren

Doppelklick auf eine `.jbwidget`-Datei. Ukishima zeigt, welche Rechte das Widget
verlangt, und installiert es nach deiner Bestätigung. Ein Widget mit derselben `id`
wird dabei aktualisiert.

Ohne Paket geht es auch: den Widget-Ordner nach
`~/Library/Application Support/Ukishima/Widgets/` kopieren.

## Paket bauen

```sh
Tools/ukishima/pack-widget.sh Widgets/uhr
```

Das erzeugt `uhr.jbwidget` im aktuellen Ordner. Eine `.jbwidget`-Datei ist ein
ZIP-Archiv mit der `manifest.json` auf oberster Ebene.

## manifest.json

```json
{
  "id": "de.jblab.widgets.uhr",
  "name": "Uhr",
  "version": "1.0.0",
  "entry": "index.html",
  "sizes": ["medium"],
  "permissions": ["media"]
}
```

| Feld | Pflicht | Bedeutung |
|---|---|---|
| `id` | ja | Eindeutige Kennung, z. B. `de.jblab.widgets.uhr` |
| `name` | ja | Anzeigename |
| `version` | nein | Version des Widgets |
| `entry` | nein | Start-Datei im Ordner, Standard `index.html` |
| `sizes` | nein | `small` (1:1), `medium` (2:1) oder `large` (3:1); die erste zählt |
| `permissions` | nein | Rechte, siehe unten |
| `settings` | nein | Einstellungen, die du in Ukishima setzt, siehe unten |

## Rechte

| Recht | Erlaubt |
|---|---|
| `media` | `host.settings.get(key)` | Wert der Einstellung oder ihr `default` |
| `host.settings.all()` | alle Einstellungen als Objekt |
| `host.media.nowPlaying()` |
| `system` | `host.system.info()` |
| `network:<host>` | Netzwerkzugriff auf genau diesen Host per HTTPS, z. B. `network:api.open-meteo.com` |

Ohne `network:`-Recht ist das Netzwerk gesperrt. Dateien lädt ein Widget nur aus seinem eigenen Ordner.

## Einstellungen

```json
"settings": [
  { "key": "ort", "label": "Ort", "type": "text", "default": "Berlin" },
  { "key": "einheit", "label": "Einheit", "type": "choice", "options": ["°C", "°F"] },
  { "key": "sekunden", "label": "Sekunden", "type": "toggle", "default": false }
]
```

| `type` | Eingabe in Ukishima | Wert im Widget |
|---|---|---|
| `text` | Textfeld, gespeichert mit Return oder beim Verlassen des Felds | Text |
| `choice` | Auswahlmenü aus `options` | Text |
| `toggle` | Schalter | `true` oder `false` |

Optional ist `placeholder`: ein Beispieltext, der im leeren Textfeld steht, etwa `"z. B. Hamburg"`.

Die Felder stehen in den Notch-Einstellungen von Ukishima beim Bereich Widgets. Ändert sich ein Wert,
lädt das Widget neu.

## host-API

Alle Aufrufe liefern ein Promise.

| Aufruf | Ergebnis |
|---|---|
| `host.widget.info()` | `{ id, name, version, size }` |
| `host.storage.get(key)` | gespeicherter Wert oder `null` |
| `host.storage.set(key, value)` | speichert einen JSON-Wert (max. 64 KB) |
| `host.settings.get(key)` | Wert der Einstellung oder ihr `default` |
| `host.settings.all()` | alle Einstellungen als Objekt |
| `host.media.nowPlaying()` | `{ title, artist, album, isPlaying, elapsed, duration }` oder `null` |
| `host.system.info()` | `{ cpu, memoryUsed, memoryTotal, thermal }` |

## Beispiele

| Ordner | Zeigt | Rechte |
|---|---|---|
| `uhr` | Uhrzeit, Datum, laufender Titel; Klick schaltet Sekunden | `media` |
| `wetter` | Temperatur, Wetterlage, Tageshöchst- und -tiefstwert von Open-Meteo | `network:api.open-meteo.com`, `network:geocoding-api.open-meteo.com` |

Den Ort für `wetter` stellst du in den Notch-Einstellungen von Ukishima beim Bereich Widgets ein.

## Ichiba

Ichiba (市場) ist das Fenster in Ukishima, in dem man Widgets lädt, aktualisiert und entfernt. Es liest den
Katalog aus dem öffentlichen Repo `ukishima-app/widgets`. Für die Karten dort kennt `manifest.json` diese
zusätzlichen Felder:

| Feld | Inhalt |
|---|---|
| `description` | ein bis zwei Sätze für Karte und Detailansicht |
| `places` | wo das Widget passt: `"notch"`, `"desktop"` (ohne Angabe nur Notch) |
| `preview` | drei Zeilen für die Vorschau: Beschriftung, Wert, Beschriftung |
| `changes` | was in dieser Version neu ist |

Veröffentlichen:

```sh
python3 Widgets/publish.py ../Ukishima-Widgets
```

Das Skript packt jeden Widget-Ordner als `packages/<id>-<version>.jbwidget`, schreibt `index.json` mit
SHA-256-Prüfsummen und bricht ab, wenn sich ein Widget geändert hat, die Version aber nicht. Ukishima
installiert ein Paket aus dem Katalog nur, wenn Prüfsumme, ID, Version und Rechte zum Katalog passen.
