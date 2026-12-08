#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Jakob Benkner
#
# Packs a widget folder into a .jbwidget file that Ukishima installs on double-click.
# Usage: Tools/ukishima/pack-widget.sh <widget-folder> [output-file]
set -euo pipefail

src="${1:?Aufruf: Tools/ukishima/pack-widget.sh <Widget-Ordner> [Ziel-Datei]}"
src="${src%/}"
[[ -f "$src/manifest.json" ]] || { echo "Fehler: $src/manifest.json fehlt" >&2; exit 1; }
out="${2:-$PWD/$(basename "$src").jbwidget}"

rm -f "$out"
# Without --keepParent the manifest lands at the top of the archive.
ditto -c -k --norsrc --noextattr "$src" "$out"
echo "✓ Widget-Paket: $out"
