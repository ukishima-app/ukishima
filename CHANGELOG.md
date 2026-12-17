# Changelog

## [Unreleased]

## [0.4.0] - 2026-12-17

### Added
- Dock: edit the widgets right in the dock: "Widgets bearbeiten" in a widget's menu or in the settings makes them wiggle; drag them to another place, remove them with the minus, and click or drag new ones in from a strip of every widget above the dock; Esc or "Fertig" ends it
- Dock: while editing, "Neue Seite" starts a page with the next widget, and Trenner and Abstand sit in the strip as the dock's tools
- Dock: while editing, a click on a widget sets its colours, variant and width right above the dock; "Anpassen …" in a widget's menu, the settings and Ichiba open the same card
- Settings: "Anfragen" for Finder automation, playback automation and app audio, so macOS shows its prompt without a detour through System Settings

### Changed
- Ichiba: the calendar, music, focus timer and system widgets are blueprints now too, 23 of them; each one installs, updates and uninstalls on its own
- Dock: these widgets move over to their blueprints by themselves, in the same place and with the same colours, without the internet
- Ichiba and the widget gallery no longer list Trenner and Abstand; they are part of the dock and come in as its tools while editing
- Settings: the widget page shows what each dock holds and opens editing in the dock; the second gallery and the drag targets there are gone
- Settings: a widget's look is no longer set in a sheet in the dock's settings, only at the dock
- Tour: "Dynamic Island einschalten" turns the island on in one step; the Ichiba and everyday tools steps only explain, the features are chosen in the step after
- Tour and settings: the further permissions are always open, no longer folded away

### Fixed
- Settings: the window opens wide enough on the first start, so the dock's preview and cards show in full
- Tour: a step about a feature offers to turn it on or set it up, opens the right place in the settings and moves on; "Schritt überspringen" below goes on without it
- Tour: the dock step sets how see-through the dock is and whether it is milk glass
- Dock: a new installation starts see-through (30 %) with milk glass
- Settings: settings that turn something on or off are switches on every page, no longer check boxes
- Tour: "Werkzeugleiste einschalten" turns the toolbar on for the main display and opens the settings right at it
- Dock: "100%" fits inside the small CPU, memory and battery rings

## [0.3.0] - 2026-12-16

### Added
- Ichiba: blueprint widgets, a new kind of widget that Ukishima draws itself with the system's symbols, sharp at every dock size and with hardly any memory; each one installs, updates and uninstalls on its own
- Ichiba: the clocks and weather widgets are blueprints now, among them Vorhersage, Wetterdetails, Sonne und Regen, Horizont and the analog clocks

### Changed
- Dock: clocks and weather widgets already in a dock move over to their blueprints by themselves, in the same place and with the same colours; they come with Ukishima, so this works without the internet
- Dock: the forecast shows two lines per hour in small docks, so it stays readable

## [0.2.2] - 2026-12-16

### Added
- Dock: apps show the number of their notifications on the icon, such as unread messages, as in the macOS dock; can be turned off in the dock settings under „Kennzeichen“

### Changed
- Dock: for places in Germany the weather comes from the Deutscher Wetterdienst through Bright Sky, elsewhere from Open-Meteo; if one fails, the other steps in

### Fixed
- Ichiba: installed apps update on their own again, not only widgets
- Dock: the weather loads again by itself after a failed try or after sleep, instead of waiting 15 minutes; a click on the empty tile loads it at once

## [0.2.1] - 2026-12-15

### Added
- Dock: the turntable shows the playing app's icon before the title; a click brings that app to the front, in Chrome, Brave, Edge, Vivaldi and Safari together with the tab that plays
- Dock: the toolbar can be shown and hidden on each display on its own; in a dock of widgets only, its key swaps the widgets for the toolbar and back
- Dock: while a drive is dragged, a place to eject it opens at the end of the dock; dropping the drive there ejects it
- Dock: in a dock set to widgets only, a key swaps the widgets for the apps and back, on each display
- Dock: names over every key and app while the pointer rests on it, as in the system dock
- Dock: a click on a weather widget opens the detailed forecast for the place in the browser
- Settings: a list of all displays to turn the dock on or off on each, with "main display only" and "all displays"
- Ichiba: web apps, which run in their own window; open them from Ichiba or from Apps in the menu bar menu
- Dock: an app's mini widget goes into the dock like any widget; a click opens the app in a panel right above the dock
- Ichiba: the first apps: Focus (focus rounds with breathing pauses), Notes, Todo and Kō (the 72 seasons of the Japanese calendar), each with its own icon and a picture in Ichiba
- Ichiba: installed widgets and apps update on their own, each one separately, when the catalog has a newer version, without a new Ukishima release; can be turned off in the settings or for a single widget or app on its Ichiba page

### Fixed
- Dock: the record on the turntable turns smoothly, driven by Core Animation, instead of jerking once a turn
- Dock: the tape deck's reels no longer jerk once a turn

## [0.2.0] - 2026-12-10

### Added
- Welcome tour with language choice, a step for every part of the app, feature selection and permissions in one flow; drawings in Japanese line art with the real interface on top
- Own look: Japanese line drawings in Ichiba, the menu bar panel, the About page and the tour
- Dock: widgets with free colors, readable contrast, symbol styles and a look per display
- Dock: clocks (flip, segment with neon glow, matrix, minimal, analog modern and classic), calendar widgets with event alerts, weather widgets, music with turntable and tape deck
- Dock: toolbar row above the dock, dividers and spacers, drag and drop into the bars
- Dock: the toolbar spans the full width of the dock, with keys for the app in front on the left (Safari, Finder, Mail, Notes, Xcode and more), more system keys to choose from (media, Spotlight, launcher, emoji) and a key in the dock to show and hide it
- Ichiba: catalog with categories; installed widgets and extensions in one place
- About: where Ukishima comes from, with links to Vorssaint and the license
- Support page for Ukishima and for the Vorssaint team

### Changed
- The core's news, highlight and support windows no longer appear after updates
- Donations point to the Vorssaint team

## [0.1.0] - 2026-12-07

### Summary
First version of Ukishima with its own name, icon and bundle ID.
