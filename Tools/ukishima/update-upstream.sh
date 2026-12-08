#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Jakob Benkner
#
# Spielt einen neuen Stand von Vorssaint in Ukishima ein.
#
#   Tools/ukishima/update-upstream.sh            neueste Release-Version (v*-Tag)
#   Tools/ukishima/update-upstream.sh main       neuester Stand, auch ohne Release
#   Tools/ukishima/update-upstream.sh v3.4.7     eine bestimmte Version
#
# Danach: bauen, testen, committen. Rückgängig vor dem Commit: git checkout -- . && git clean -fd
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
UPSTREAM_DIR="${UKISHIMA_UPSTREAM:-$REPO_DIR/../Ukishima-Upstream}"
URL="https://github.com/vorssaint/vorssaint-utils.git"
REF="${1:-}"

if [ -n "$(git -C "$REPO_DIR" status --porcelain)" ]; then
    echo "update: In Ukishima gibt es ungespeicherte Änderungen. Bitte erst committen." >&2
    exit 1
fi

if [ ! -d "$UPSTREAM_DIR/.git" ]; then
    echo "update: Lade Vorssaint nach $UPSTREAM_DIR …"
    git clone --quiet "$URL" "$UPSTREAM_DIR"
fi
git -C "$UPSTREAM_DIR" fetch --quiet --tags origin

if [ -z "$REF" ]; then
    REF="$(git -C "$UPSTREAM_DIR" tag --list 'v*' --sort=-v:refname | head -1)"
fi
if [ "$REF" = "main" ]; then
    REF="origin/main"
fi
git -C "$UPSTREAM_DIR" checkout --quiet --detach "$REF"
COMMIT="$(git -C "$UPSTREAM_DIR" rev-parse HEAD)"

OLD="(unbekannt)"
[ -f "$REPO_DIR/Tools/ukishima/UPSTREAM" ] && OLD="$(cat "$REPO_DIR/Tools/ukishima/UPSTREAM")"
echo "update: bisher  $OLD"
echo "update: jetzt   $REF $COMMIT"

# Core files with Ukishima hooks that Vorssaint changed: these need a look,
# because a hook could sit next to the fix. All other files take the update as is.
OLD_COMMIT="$(echo "$OLD" | awk '{print $2}')"
if [ -n "$OLD_COMMIT" ] && [ -f "$REPO_DIR/Tools/ukishima/HOOKS" ] \
   && git -C "$UPSTREAM_DIR" cat-file -e "$OLD_COMMIT" 2>/dev/null; then
    CHANGED="$(git -C "$UPSTREAM_DIR" diff --name-only "$OLD_COMMIT" HEAD -- $(cat "$REPO_DIR/Tools/ukishima/HOOKS"))"
    TOTAL="$(git -C "$UPSTREAM_DIR" diff --name-only "$OLD_COMMIT" HEAD | wc -l | tr -d ' ')"
    echo "update: Vorssaint hat $TOTAL Dateien geändert."
    if [ -n "$CHANGED" ]; then
        echo "update: davon mit Ukishima-Haken (bitte prüfen):"
        echo "$CHANGED" | sed 's/^/  /'
    else
        echo "update: keine davon hat einen Ukishima-Haken."
    fi
fi

OUT="$(mktemp -d)/ukishima"
python3 "$REPO_DIR/Tools/ukishima/rebrand.py" "$UPSTREAM_DIR" "$OUT"

# Copy the new tree over the repo. Tracked files that no longer exist are
# removed; untracked and ignored files (build/, build-log.txt …) stay.
python3 - "$OUT" "$REPO_DIR" <<'PY'
import os, shutil, subprocess, sys
out, repo = sys.argv[1:]
new = set()
for root, _, files in os.walk(out):
    for name in files:
        source = os.path.join(root, name)
        rel = os.path.relpath(source, out)
        new.add(rel)
        target = os.path.join(repo, rel)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        if os.path.islink(target) or (os.path.islink(source) and os.path.exists(target)):
            os.remove(target)
        if os.path.islink(source):
            os.symlink(os.readlink(source), target)
        else:
            shutil.copy2(source, target)
tracked = subprocess.run(["git", "-C", repo, "ls-files", "-z"], capture_output=True, check=True).stdout
for rel in tracked.decode().split("\0"):
    path = os.path.join(repo, rel)
    if rel and rel not in new and os.path.lexists(path):
        os.remove(path)
PY
echo "$REF $COMMIT" > "$REPO_DIR/Tools/ukishima/UPSTREAM"
rm -rf "$(dirname "$OUT")"

echo "update: geänderte Dateien:"
git -C "$REPO_DIR" status --short | wc -l | tr -d ' '
echo "update: Vorssaint-Änderungen seit dem letzten Stand: https://github.com/vorssaint/vorssaint-utils/blob/main/CHANGELOG.md"
