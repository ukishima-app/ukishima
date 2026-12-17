# Ukishima widgets

A widget is a folder with a `manifest.json` and an HTML file. Ukishima shows it in the island's overview and in the dock, next to its own built-in widgets.

## Install

Double-click a `.jbwidget` file. Ukishima shows which permissions the widget asks for and installs it after you confirm. A widget with the same `id` is updated.

Without a package: copy the widget folder to `~/Library/Application Support/Ukishima/Widgets/`.

## Build a package

```sh
Tools/ukishima/pack-widget.sh path/to/my-widget
```

This writes `my-widget.jbwidget` to the current folder. A `.jbwidget` file is a ZIP archive with `manifest.json` at its top level.

## manifest.json

```json
{
  "id": "com.example.widgets.my-widget",
  "name": "My widget",
  "version": "1.0.0",
  "entry": "index.html",
  "sizes": ["medium"],
  "permissions": ["media"]
}
```

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | Unique identifier, in reverse domain style |
| `name` | yes | Display name |
| `version` | no | Version of the widget |
| `entry` | no | Start file in the folder, `index.html` by default |
| `sizes` | no | `small` (1:1), `medium` (2:1) or `large` (3:1); the first one counts |
| `permissions` | no | Permissions, see below |
| `settings` | no | Settings the person sets in Ukishima, see below |

## Permissions

| Permission | Allows |
|---|---|
| `media` | `host.media.nowPlaying()` |
| `system` | `host.system.info()` |
| `network:<host>` | HTTPS access to exactly this host, for example `network:api.open-meteo.com` |

Without a `network:` permission the network is closed. A widget loads files only from its own folder.

## Settings

```json
"settings": [
  { "key": "place", "label": "Place", "type": "text", "default": "Berlin", "placeholder": "e.g. Hamburg" },
  { "key": "unit", "label": "Unit", "type": "choice", "options": ["°C", "°F"] },
  { "key": "seconds", "label": "Seconds", "type": "toggle", "default": false }
]
```

| `type` | Input in Ukishima | Value in the widget |
|---|---|---|
| `text` | Text field, saved on Return or when leaving the field | Text |
| `choice` | Menu with the `options` | Text |
| `toggle` | Switch | `true` or `false` |

The fields appear in Ukishima's settings with the widget. When a value changes, the widget reloads.

## Host API

Every call returns a promise.

| Call | Result |
|---|---|
| `host.widget.info()` | `{ id, name, version, size }` |
| `host.storage.get(key)` | Stored value or `null` |
| `host.storage.set(key, value)` | Stores a JSON value (64 KB at most) |
| `host.settings.get(key)` | Value of the setting or its `default` |
| `host.settings.all()` | All settings as one object |
| `host.media.nowPlaying()` | `{ title, artist, album, isPlaying, elapsed, duration }` or `null` |
| `host.system.info()` | `{ cpu, memoryUsed, memoryTotal, thermal }` |
| `host.app.open()` | In an app's mini widget: opens or closes the app next to the dock |

## Web apps

A web app is built like a widget, with one more field: `"kind": "app"`. It runs in its own resizable window instead of the notch or the dock, scrolls, and follows the Mac's light or dark appearance. Ukishima opens it from Ichiba and from **Apps** in the menu bar menu.

```json
{
  "id": "com.example.apps.notes",
  "name": "Notes",
  "version": "1.0.0",
  "kind": "app",
  "window": [960, 680],
  "permissions": ["network:api.example.com"]
}
```

| Field | Meaning |
|---|---|
| `kind` | `"app"`; without it the package is a widget |
| `window` | Starting size of the window in points, `[width, height]`; 960 × 680 by default |
| `widget` | Optional: a second HTML file in the folder, the app's mini widget |
| `widgetSizes` | Sizes of the mini widget, as in `sizes`; `medium` by default |
| `icon` | The app's icon, an SVG or PNG in the folder |
| `screenshot` | A picture of the app for Ichiba, a PNG in the folder; `publish.py` also puts it into the catalog, so Ichiba shows it before installing |

The mini widget appears among the widgets under "Apps" and goes into the dock or the notch like any other. It shares the app's `host.storage` and settings, so both show the same state. `host.app.open()` in the mini widget opens the app in a panel next to the dock; a second call, a click elsewhere or Esc closes it again.

An app has the same limits and the same host API as a widget: only its own folder, the network only to its `network:` hosts, and data only through `host.storage`, with up to 1 MB per value. `sizes` and `places` do not apply. Apps are kept in `~/Library/Application Support/Ukishima/Apps/`.

## Blueprint widgets

A blueprint widget is a `.jbwidget` package like any other, with `"kind": "blueprint"`
in its manifest and a `blueprint.json` beside it. Ukishima draws it natively with
its own building blocks and data services. It is installed, updated and removed
through Ichiba, apart from Ukishima itself.

### manifest.json

```json
{
  "id": "de.jblab.widgets.weather.forecast",
  "name": "Vorhersage",
  "version": "1.0.0",
  "kind": "blueprint",
  "data": ["weather"],
  "dockWidths": [150, 260, 360],
  "dockHeight": 2.4,
  "tintable": true,
  "category": "Wetter",
  "description": "…",
  "preview": ["Vorhersage", "12°", "14 · 15 · 16 Uhr"],
  "changes": "…"
}
```

| Field | Meaning |
|---|---|
| `kind` | `"blueprint"` |
| `data` | Data the widget shows: `weather`, `time`, `calendar`, `music`, `system`; Ichiba lists it before installing |
| `dockWidths` | Width in the dock for narrow, normal and wide, in points at an icon size of 56 |
| `dockHeight` | Height in a vertical dock as a multiple of the icon size, 1 by default |
| `tintable` | Offers "colour of the sky" in the widget's style (weather) |
| `tap` | What a click does: `"forecast"` opens the weather forecast in the browser |
| `minAppVersion` | The oldest Ukishima that can show it; older versions skip it |
| `builtIn` | The widget Ukishima brought itself before; docks move over to the blueprint |

Settings that belong to a data service (the weather's place) are set once for all widgets.

### blueprint.json

```json
{
  "formatVersion": 1,
  "layouts": [
    { "when": { "vertical": true }, "view": { … } },
    { "when": { "width": "narrow" }, "view": { … } },
    { "when": { "density": "compact" }, "view": { … } },
    { "view": { … } }
  ]
}
```

Ukishima draws the first layout whose `when` matches; all its conditions must hold.
`when` can test `vertical` (true or false), `width` (`narrow`, `normal`, `wide`, or a
list of them) and `density` (`compact`, `regular`, `roomy`, `large`, or a list;
`"regular+"` means regular and larger). A layout with a condition Ukishima does not
know is skipped.

### Building blocks

Sizes are fractions of the dock's icon size, like the built-in widgets; `min` is the
smallest size in points.

| Block | Keys |
|---|---|
| `row` | list of blocks; `spacing`, `align` (`top`, `center`, `bottom`), `padding` (`"inset"` or a fraction) |
| `column` | list of blocks; `spacing`, `align` (`leading`, `center`, `trailing`) |
| `text` | template; `size`, `min`, `weight` (`regular`, `medium`, `semibold`, `bold`), `color` (`ink`, `secondary`, `accent`), `digits` (tabular figures) |
| `symbol` | an SF Symbol name or a template; `size`, `min`, `color` (`auto` follows the widget's symbol style) |
| `figure` | a symbol over a value: `symbol`, `value` |
| `spacer` | fills the room left |
| `divider` | the thin line between the weather now and its details |
| `repeat` | a list from the data: `items`, `count` (number or one per width), `item` (a block using `{item.…}`) |
| `if` | draws `then` when the condition holds, otherwise `else`; the condition is a `when` object or a template that must not be empty |
| `clock` | a native clock, as the whole view: `face` (`standard`, `minimal`, `matrix`, `segment`, `flip`, `analog`), `dial` (`minimal`, `modern`, `classic`) |
| `sky` | the sky of the moment with the sun on its arc, as the whole view: `{}` |
| `native` | a widget Ukishima draws itself, as the whole view, with its own data: `"agenda"`, `"music.vinyl"`, `"cpu.chart"` and the other built-in names |

Every block also takes `frame` (`"fill"` to share the row's width equally). `spacer`
and `divider` take an empty object: `{"spacer": {}}`. A `count` per width takes
`normal` for a width it does not name.

A blueprint has no code and no network: it only shows what Ukishima gives it. Ukishima
draws at most 400 blocks, 12 levels deep. A block it does not know makes it draw its
`builtIn` widget instead, or a placeholder. `publish.py` checks every blueprint before
it goes into the catalog.

### Templates

`{service.key|format}`. Formats: `deg` (12°), `percent` (72 %), `round`, `time` (08:14),
`hour` (14), `kmh` (14 km/h).

#### weather

`place`, `temperature`, `feelsLike`, `humidity`, `wind`, `high`, `low`, `text`,
`symbol` (SF Symbol for the conditions, day or night), `sunrise`, `sunset`,
`rainChance` (empty when unknown), `daylight` (`Tag` or `Nacht`), and `hours`, a list
with `time`, `temperature`, `symbol`.

`time` has no template keys yet; a `clock` draws the time itself.

## Updates

Ukishima checks the catalog 20 seconds after launch and every 4 hours. Every installed widget and app is compared on its own: when the catalog has a higher `version`, that one package is downloaded, checked and installed, the others stay as they are. An update that asks for other permissions waits in Ichiba until it is confirmed. Automatic updates can be turned off for everything in the dock settings, or for one widget or app on its Ichiba page.

A fix or a new widget therefore ships as a new catalog version, and Ukishima itself stays as it is.

## Ichiba

Ichiba (市場, "market") is the window in Ukishima for finding, installing and removing widgets. It reads the catalog from the public repository [ukishima-app/widgets](https://github.com/ukishima-app/widgets). For its cards, `manifest.json` knows these extra fields:

| Field | Content |
|---|---|
| `description` | One or two sentences for the card and the detail view |
| `category` | Category in Ichiba, for example `Uhr`, `Wetter` or `System` |
| `places` | Where the widget fits: `"notch"`, `"desktop"` (without it: the notch only) |
| `preview` | Three lines for the preview: label, value, label |
| `changes` | What is new in this version |

To publish, put the widget and app folders next to this file and run:

```sh
python3 Widgets/publish.py ../Ukishima-Widgets
```

The script packs every folder as `packages/<id>-<version>.jbwidget`, writes `index.json` with widgets under `widgets` and apps under `apps`, adds SHA-256 checksums and stops when a widget changed but its version did not. Ukishima installs a package from the catalog only when checksum, id, version and permissions match the catalog.
