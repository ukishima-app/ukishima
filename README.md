<p align="center">
  <img src="docs/banner.png" alt="Ukishima 浮島: notch, dock, launcher and widgets for your Mac" width="100%">
</p>

Ukishima (浮島, "floating island") is a macOS app for the notch, a dock of its own, a launcher and widgets. It gathers everyday system tools in the menu bar and under the notch, and it grows with widgets you install from its own market, Ichiba.

- Apple Silicon, macOS 26 or later
- Built with the Xcode Command Line Tools, no Xcode project needed
- Signed locally on your Mac, no Apple Developer ID

## A fork of Vorssaint

Ukishima is a fork of [Vorssaint](https://github.com/vorssaint/vorssaint-utils) (based on version 3.4.6). The core features and the foundation of the app come from Vorssaint and its team: the menu bar panel, the Dynamic Island in the notch, the tools for windows, screen and sound, and the system monitor. Without their work, Ukishima would not exist.

Ukishima adds its own dock with widgets and a toolbar, the launcher, the Ichiba widget market, a welcome tour and its own look. Ukishima is not an official Vorssaint build and does not use Vorssaint's name, logo or design.

If Ukishima helps you, please support the Vorssaint team as well: [buymeacoffee.com/vorssaint](https://buymeacoffee.com/vorssaint) or a star on [their GitHub](https://github.com/vorssaint/vorssaint-utils).

## Features

- **Notch:** music, timer, calendar, downloads, clipboard, a shelf for files and live activities for charging, headphones and volume. On a MacBook, the area under the camera stays clear.
- **Dock:** a dock of its own for apps and widgets, at the bottom, left or right, on the display you choose, in three sizes. Widgets include clocks (flip, segment, matrix, analog), calendar, weather, music (with a turntable and a tape deck), focus timer and system stats, each with its own colors and per-display looks. An optional toolbar above the dock holds screenshot, color picker, media and display keys. The system dock is only set to hide automatically.
- **Launcher:** all apps full screen, with search, folders, file search and a calculator (⌥ Space).
- **Ichiba (市場, "market"):** every widget by category, plus widgets and extensions from the catalog [ukishima-app/widgets](https://github.com/ukishima-app/widgets).
- **Welcome tour:** language, a walk through every part of the app, the features you want and the permissions they need, in one flow.

## Install

You need the Xcode Command Line Tools. If you are not sure whether they are installed, run this first; if they are, macOS says so and nothing changes:

```sh
xcode-select --install
```

Then download, build and install Ukishima with one command:

```sh
git clone https://github.com/ukishima-app/ukishima.git ~/Ukishima && cd ~/Ukishima && ./build.sh --install && open /Applications/Ukishima.app
```

This downloads the source to `~/Ukishima`, builds the app, signs it locally and puts it in `/Applications`. The first build takes a few minutes. When it is done, Ukishima starts with the welcome tour.

## Update

```sh
cd ~/Ukishima && git pull && ./build.sh --install && open /Applications/Ukishima.app
```

## Uninstall

Quit Ukishima from its menu bar icon, then:

```sh
rm -rf /Applications/Ukishima.app
```

The downloaded source in `~/Ukishima` can be deleted the same way.

## License

GPL-3.0-or-later, like Vorssaint. See `LICENSE` and `NOTICE`.

© 2026 Jakob Benkner · jblab.de, based on Vorssaint © 2026 Vorssaint
