#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Jakob Benkner
"""Packs every widget in this folder and writes the Ichiba catalog.

Aufruf: python3 Widgets/publish.py <Katalog-Ordner>

Der Katalog-Ordner ist ein Checkout von ukishima-app/widgets. Danach dort
committen und pushen; Ukishima lädt index.json und packages/ von GitHub.
"""
import hashlib
import json
import os
import shutil
import sys
import tempfile
import zipfile

PUBLISHER = "jblab"
FIXED_TIME = (2026, 1, 1, 0, 0, 0)


def pack(folder, target):
    """Zip with fixed dates and order, so the same files give the same checksum."""
    files = []
    for root, dirs, names in os.walk(folder):
        dirs[:] = sorted(d for d in dirs if not d.startswith("."))
        for name in sorted(names):
            if name.startswith("."):
                continue
            path = os.path.join(root, name)
            if os.path.islink(path):
                sys.exit(f"publish: Verknüpfung nicht erlaubt: {path}")
            files.append(path)
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in files:
            info = zipfile.ZipInfo(os.path.relpath(path, folder), FIXED_TIME)
            info.external_attr = 0o644 << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            with open(path, "rb") as fh:
                archive.writestr(info, fh.read())


def contents(path):
    """Names and bytes inside an archive. zlib versions compress differently,
    so two packs of the same files are compared by content, not by checksum."""
    with zipfile.ZipFile(path) as archive:
        return sorted((name, hashlib.sha256(archive.read(name)).hexdigest()) for name in archive.namelist())


def sha256(path):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


def main():
    if len(sys.argv) != 2:
        sys.exit("Aufruf: python3 Widgets/publish.py <Katalog-Ordner>")
    source = os.path.dirname(os.path.abspath(__file__))
    catalog = os.path.abspath(sys.argv[1])
    packages = os.path.join(catalog, "packages")
    os.makedirs(packages, exist_ok=True)

    entries = []
    for name in sorted(os.listdir(source)):
        folder = os.path.join(source, name)
        manifest_path = os.path.join(folder, "manifest.json")
        if not os.path.isfile(manifest_path):
            continue
        with open(manifest_path, encoding="utf-8") as fh:
            manifest = json.load(fh)
        for key in ("id", "name", "version"):
            if not manifest.get(key):
                sys.exit(f"publish: {name}/manifest.json braucht „{key}“")
        file_name = f"{manifest['id']}-{manifest['version']}.jbwidget"
        target = os.path.join(packages, file_name)
        with tempfile.TemporaryDirectory() as temp:
            fresh = os.path.join(temp, file_name)
            pack(folder, fresh)
            if not os.path.exists(target):
                shutil.copyfile(fresh, target)
            elif contents(target) != contents(fresh):
                sys.exit(f"publish: {name} hat sich geändert, aber Version {manifest['version']} gibt es schon. "
                         "Bitte die Version im manifest.json erhöhen.")
        entry = {
            "id": manifest["id"],
            "name": manifest["name"],
            "version": manifest["version"],
            "publisher": PUBLISHER,
            "package": f"packages/{file_name}",
            "sha256": sha256(target),
        }
        for key in ("description", "permissions", "places", "preview", "changes"):
            if key in manifest:
                entry[key] = manifest[key]
        entries.append(entry)
        print(f"  {manifest['name']} {manifest['version']}  {entry['sha256'][:12]}")

    readme = os.path.join(catalog, "README.md")
    if not os.path.exists(readme):
        with open(readme, "w", encoding="utf-8") as fh:
            fh.write("# Ukishima Widgets\n\nDer Katalog für Ichiba, den Widget-Bereich von Ukishima.\n"
                     "index.json und packages/ entstehen mit Widgets/publish.py aus dem Ukishima-Repo.\n\n"
                     "© 2026 Jakob Benkner · jblab.de\n")
    with open(os.path.join(catalog, "index.json"), "w", encoding="utf-8") as fh:
        json.dump({"version": 1, "widgets": entries, "apps": []}, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    print(f"publish: {len(entries)} Widgets -> {os.path.join(catalog, 'index.json')}")


if __name__ == "__main__":
    main()
