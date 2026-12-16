#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Jakob Benkner
"""Packs every widget and web app in this folder and writes the Ichiba catalog.

Usage: python3 Widgets/publish.py <catalog-folder>

The catalog folder is a checkout of ukishima-app/widgets. Commit and push
there afterwards; Ukishima loads index.json and packages/ from GitHub.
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
                sys.exit(f"publish: links are not allowed: {path}")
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
        sys.exit("Usage: python3 Widgets/publish.py <catalog-folder>")
    source = os.path.dirname(os.path.abspath(__file__))
    catalog = os.path.abspath(sys.argv[1])
    packages = os.path.join(catalog, "packages")
    os.makedirs(packages, exist_ok=True)

    entries = []
    apps = []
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
                sys.exit(f"publish: {name} has changed, but version {manifest['version']} already exists. "
                         "Please raise the version in manifest.json.")
        entry = {
            "id": manifest["id"],
            "name": manifest["name"],
            "version": manifest["version"],
            "publisher": PUBLISHER,
            "package": f"packages/{file_name}",
            "sha256": sha256(target),
        }
        for key in ("description", "permissions", "places", "preview", "changes", "kind", "window"):
            if key in manifest:
                entry[key] = manifest[key]
        # The picture for Ichiba lies beside the packages, so the catalog shows it before installing.
        shot = manifest.get("screenshot")
        if shot and os.path.isfile(os.path.join(folder, shot)):
            shots = os.path.join(catalog, "screenshots")
            os.makedirs(shots, exist_ok=True)
            ext = os.path.splitext(shot)[1]
            shot_name = f"{manifest['id']}-{manifest['version']}{ext}"
            shutil.copyfile(os.path.join(folder, shot), os.path.join(shots, shot_name))
            entry["screenshot"] = f"screenshots/{shot_name}"
        (apps if manifest.get("kind") == "app" else entries).append(entry)
        print(f"  {manifest['name']} {manifest['version']}  {entry['sha256'][:12]}")

    readme = os.path.join(catalog, "README.md")
    if not os.path.exists(readme):
        with open(readme, "w", encoding="utf-8") as fh:
            fh.write("# Ukishima Widgets\n\nThe catalog behind Ichiba, the widget market in Ukishima.\n"
                     "index.json and packages/ are generated with Widgets/publish.py in the Ukishima repository.\n\n"
                     "© 2026 Jakob Benkner · jblab.de\n")
    with open(os.path.join(catalog, "index.json"), "w", encoding="utf-8") as fh:
        json.dump({"version": 1, "widgets": entries, "apps": apps}, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    print(f"publish: {len(entries)} Widgets, {len(apps)} Apps -> {os.path.join(catalog, 'index.json')}")


if __name__ == "__main__":
    main()
