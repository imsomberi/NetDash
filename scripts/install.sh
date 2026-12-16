#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 NetDash contributors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Installs NetDash into the current user's Plasma setup (no sudo needed).
set -euo pipefail
cd "$(dirname "$0")/.."

ID="org.kde.netdash"

if kpackagetool6 --type Plasma/Applet --list 2>/dev/null | grep -qx "$ID"; then
    kpackagetool6 --type Plasma/Applet --upgrade package
    echo "NetDash upgraded. Restart plasmashell or re-add the widget to pick up changes."
else
    kpackagetool6 --type Plasma/Applet --install package
    echo "NetDash installed. Add it via Panel Settings → Add Widgets → search for \"NetDash\"."
fi
