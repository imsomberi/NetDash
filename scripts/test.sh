#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 NetDash contributors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Runs all NetDash checks. Exits non-zero on failure.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> Unit tests (node --test)"
node --test tests/

echo "==> XML / JSON validation"
xmllint --noout package/contents/config/main.xml
python3 -m json.tool package/metadata.json > /dev/null
echo "main.xml, metadata.json OK"

echo "==> Package layout (KPackage structure, config model, page paths)"
python3 - <<'PY'
import json, re, sys, pathlib
root = pathlib.Path("package")
contents = root / "contents"
errors = []

meta = json.loads((root / "metadata.json").read_text())
if meta.get("KPackageStructure") != "Plasma/Applet":
    errors.append("KPackageStructure must be 'Plasma/Applet'")
main_script = meta.get("X-Plasma-MainScript", "ui/main.qml")
if not (contents / main_script).is_file():
    errors.append(f"X-Plasma-MainScript target missing: contents/{main_script}")
if not meta.get("KPlugin", {}).get("Id"):
    errors.append("KPlugin.Id missing")

# The config model must live at contents/config/config.qml; Plasma looks for it
# there, and silently offers no settings if it is missing.
config_model = contents / "config" / "config.qml"
if not config_model.is_file():
    errors.append("contents/config/config.qml is missing (Plasma would show no settings)")
else:
    model_text = config_model.read_text()
    sources = re.findall(r'\bsource:\s*["\']([^"\']+)["\']', model_text)
    if not sources:
        errors.append("contents/config/config.qml declares no ConfigCategory source")
    for src in sources:
        if not (contents / "ui" / src).is_file():
            errors.append(f"ConfigCategory source does not resolve under contents/ui/: {src}")
if not (contents / "config" / "main.xml").is_file():
    errors.append("contents/config/main.xml is missing")

for err in errors:
    print("  ERROR:", err)
if errors:
    sys.exit(1)
print("  KPackage layout OK")
PY

echo "==> Config consistency (main.xml <-> ConfigGeneral.qml)"
python3 - <<'PY'
import re, sys, pathlib
xml = pathlib.Path("package/contents/config/main.xml").read_text()
qml = pathlib.Path("package/contents/ui/ConfigGeneral.qml").read_text()
keys = set(re.findall(r'<entry name="([^"]+)"', xml))
ui_keys = set()
for line in qml.splitlines():
    m = re.search(r'\bcfg_([A-Za-z0-9_]+)\b', line)
    if m and line.lstrip().startswith("property"):
        ui_keys.add(m.group(1))
missing_ui = sorted(keys - ui_keys)
extra_ui = sorted(ui_keys - keys)
if missing_ui or extra_ui:
    print("  main.xml keys missing from ConfigGeneral.qml:", missing_ui)
    print("  ConfigGeneral.qml keys missing from main.xml:", extra_ui)
    sys.exit(1)
print(f"  {len(keys)} config keys bound in ConfigGeneral.qml")
PY

echo "==> qmllint"
QMLLINT=""
if command -v qmllint >/dev/null 2>&1; then
    QMLLINT=qmllint
elif [ -x /usr/lib/qt6/bin/qmllint ]; then
    QMLLINT=/usr/lib/qt6/bin/qmllint
fi
if [ -z "$QMLLINT" ]; then
    echo "  qmllint not found; skipping"
else
    LINT_OUT="$("$QMLLINT" package/contents/ui/main.qml package/contents/ui/NetDashPopup.qml \
        package/contents/ui/ConfigGeneral.qml package/contents/config/config.qml 2>&1 || true)"
    UNEXPECTED="$(printf '%s\n' "$LINT_OUT" | grep -E '^(Warning|Error)' \
        | grep -vE '\[(missing-property|unqualified)\]$' || true)"
    if [ -n "$UNEXPECTED" ]; then
        echo "Unexpected qmllint findings:"
        printf '%s\n' "$UNEXPECTED"
        exit 1
    fi
    # Known plasmoid noise: dynamic KConfigPropertyMap keys (missing-property)
    # and the plasma-provided global i18n() (unqualified).
    echo "  only expected plasmoid warnings (config keys / i18n)"
fi

echo "All checks passed."
