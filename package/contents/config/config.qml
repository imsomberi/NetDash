/*
    SPDX-FileCopyrightText: 2026 NetDash contributors
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick

import org.kde.plasma.configuration

ConfigModel {
    ConfigCategory {
        name: i18n("General")
        icon: "preferences-system"
        source: "ConfigGeneral.qml"
    }
}
