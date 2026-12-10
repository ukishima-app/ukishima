<p align="center">
  <img src="docs/banner-dark.png" alt="Ukishima 浮島: notch, dock, launcher and widgets for your Mac" width="100%">
</p>

<p align="center">
  <a href="https://github.com/ukishima-app/ukishima/releases/latest"><img src="https://img.shields.io/github/v/release/ukishima-app/ukishima?label=download&color=c94133" alt="Latest release"></a>
  <a href="https://github.com/ukishima-app/ukishima/stargazers"><img src="https://img.shields.io/github/stars/ukishima-app/ukishima?color=1f2a57" alt="GitHub stars"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-111111" alt="macOS 26 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-555555" alt="License: GPL-3.0"></a>
</p>

<p align="center">
  <img src="docs/demo.gif" alt="Ukishima in action: widgets in the dock, pages of widgets, a dock on every display and the key strip above it" width="440">
</p>

<p align="center"><a href="https://github.com/ukishima-app/ukishima/releases/latest"><b>Download for Mac</b></a> · free · Apple Silicon · macOS 26 or later</p>

Ukishima (浮島, "floating island") is a macOS app for the notch, a dock of its own, a launcher and widgets. It gathers everyday system tools in the menu bar and under the notch, and it grows with widgets you install from its own market, Ichiba.

- Apple Silicon, macOS 26 or later
- Download the installer, or build it yourself with the Xcode Command Line Tools
- Not notarized by Apple, so macOS asks you to allow it once in System Settings

## A fork of Vorssaint

Ukishima is a fork of [Vorssaint](https://github.com/vorssaint/vorssaint-utils) (based on version 3.4.6). The core features and the foundation of the app come from Vorssaint and its team: the menu bar panel, the Dynamic Island in the notch, the tools for windows, screen and sound, and the system monitor. Without their work, Ukishima would not exist.

Ukishima adds its own dock with widgets and a toolbar, the launcher, the Ichiba widget market, a welcome tour and its own look. Ukishima is not an official Vorssaint build and does not use Vorssaint's name, logo or design.

If Ukishima helps you, please support the Vorssaint team as well: [buymeacoffee.com/vorssaint](https://buymeacoffee.com/vorssaint) or a star on [their GitHub](https://github.com/vorssaint/vorssaint-utils).

## Features

- **Notch:** music, timer, calendar, downloads, clipboard, a shelf for files and live activities for charging, headphones and volume. On a MacBook, the area under the camera stays clear.
- **Dock:** a dock of its own for apps and widgets, at the bottom, left or right, on the display you choose, in three sizes. Widgets include clocks (flip, segment, matrix, analog), calendar, weather, music (with a turntable and a tape deck), focus timer and system stats, each with its own colors and per-display looks. An optional key strip above the dock spans its full width: keys for the app in front on the left (Safari, Chrome, Firefox, Finder, Mail, Notes, Xcode and more), the system keys you choose on the right, a fold key when space runs out, and a key in the dock to hide it. The system dock is only set to hide automatically.
- **Launcher:** all apps full screen, with search, folders, file search and a calculator (⌥ Space).
- **Ichiba (市場, "market"):** every widget by category, plus widgets and extensions from the catalog [ukishima-app/widgets](https://github.com/ukishima-app/widgets).
- **Welcome tour:** language, a walk through every part of the app, the features you want and the permissions they need, in one flow.

## Install

### The easy way: download the app

1. Open the [latest release](https://github.com/ukishima-app/ukishima/releases/latest) and download the `.dmg` file under Assets.
2. Open the downloaded file and drag **Ukishima** onto the **Applications** folder in the window that appears.
3. Open Ukishima from your Applications folder.

The first time, macOS shows a warning, because Ukishima is not notarized by Apple. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Ukishima, then confirm with your password or Touch ID. You only need to do this once. Ukishima then starts with the welcome tour.

### Build it yourself

You need the Xcode Command Line Tools. If you are not sure whether they are installed, run this first; if they are, macOS says so and nothing changes:

```sh
xcode-select --install
```

Then download, build and install Ukishima with one command:

```sh
git clone https://github.com/ukishima-app/ukishima.git ~/Ukishima && cd ~/Ukishima && ./build.sh --install && open /Applications/Ukishima.app
```

This downloads the source to `~/Ukishima`, builds the app, signs it locally and puts it in `/Applications`. The first build takes a few minutes. When it is done, Ukishima starts with the welcome tour.

To make the installer yourself, run `./build.sh` and then `zsh Tools/ukishima/make-dmg.sh`. The disk image lands in `dist/`.

## Update

If you installed the app from the download, get the new version from the [latest release](https://github.com/ukishima-app/ukishima/releases/latest) and drag it onto Applications again. If you built it yourself:

```sh
cd ~/Ukishima && git pull && ./build.sh --install && open /Applications/Ukishima.app
```

## Uninstall

Quit Ukishima from its menu bar icon, then:

```sh
rm -rf /Applications/Ukishima.app
```

If you built it yourself, the source in `~/Ukishima` can be deleted the same way.

## Like it?

If Ukishima is useful to you, a ⭐ on this repository helps other Mac users find it. Bugs and ideas are welcome in [Issues](https://github.com/ukishima-app/ukishima/issues).

## License

GPL-3.0-or-later, like Vorssaint. See `LICENSE` and `NOTICE`.

© 2026 Jakob Benkner · jblab.de, based on Vorssaint © 2026 Vorssaint
