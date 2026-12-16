#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 NetDash contributors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Builds the KDE Store upload archive: dist/<id>-<version>.plasmoid
set -euo pipefail
cd "$(dirname "$0")/.."

ID="$(python3 -c 'import json; print(json.load(open("package/metadata.json"))["KPlugin"]["Id"])')"
VERSION="$(python3 -c 'import json; print(json.load(open("package/metadata.json"))["KPlugin"]["Version"])')"
OUT="dist/${ID}-${VERSION}.plasmoid"

mkdir -p dist
rm -f "$OUT"

python3 - "$OUT" <<'PY'
import pathlib
import sys
import zipfile

out = pathlib.Path(sys.argv[1])
root = pathlib.Path("package")
files = sorted(path for path in root.rglob("*") if path.is_file())

with zipfile.ZipFile(out, "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for path in files:
        archive.write(path, path.relative_to(root).as_posix())

print(f"  built {out} ({out.stat().st_size} bytes, {len(files)} files)")
PY

# The archive must contain metadata.json and the whole contents/ tree at its
# root, with no absolute paths or parent-directory entries.
python3 - "$OUT" <<'PY'
import json
import sys
import zipfile

with zipfile.ZipFile(sys.argv[1]) as archive:
    names = set(archive.namelist())
    assert "metadata.json" in names, "metadata.json is not at the archive root"
    metadata = json.loads(archive.read("metadata.json"))
    main_script = metadata.get("X-Plasma-MainScript", "ui/main.qml")
    assert f"contents/{main_script}" in names, f"contents/{main_script} is missing"
    unsafe = [name for name in names if name.startswith("/") or ".." in name.split("/")]
    assert not unsafe, f"unsafe archive paths: {unsafe}"
print("  package structure OK")
PY

if command -v kpackagetool6 >/dev/null 2>&1; then
    ROOT="$(mktemp -d)"
    trap 'rm -rf "$ROOT"' EXIT
    kpackagetool6 --type Plasma/Applet --install "$OUT" --packageroot "$ROOT" >/dev/null
    echo "  archive installs with kpackagetool6"
fi

echo "Upload ${OUT} at https://store.kde.org/ (Plasma 6 Applets)."
