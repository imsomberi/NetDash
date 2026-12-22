/*
    SPDX-FileCopyrightText: 2026 NetDash contributors
    SPDX-License-Identifier: GPL-2.0-or-later

    Settings page for the NetDash plasmoid.
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as Plasma5Support

Kirigami.ScrollablePage {
    id: page

    // -----------------------------------------------------------------------
    // KConfigXT bindings — Plasma's config dialog reads/writes these.
    // -----------------------------------------------------------------------

    property string cfg_interfaceName: "auto"
    property string cfg_unitMode: "bytes"
    property alias cfg_decimals: decimalsBox.value
    property string cfg_layoutMode: "stacked"
    property alias cfg_showArrows: arrowsBox.checked
    property alias cfg_bold: boldBox.checked
    property alias cfg_showActivityLight: activityLightBox.checked

    property alias cfg_fontSize: fontSizeBox.value
    property string cfg_fontFamily: ""

    property alias cfg_horizontalPadding: paddingBox.value
    property alias cfg_itemSpacing: spacingBox.value
    property alias cfg_lineSpacing: lineSpacingBox.value

    property string cfg_downloadColor: "theme"
    property string cfg_uploadColor: "theme"

    property alias cfg_pollInterval: intervalBox.value
    property string cfg_clickAction: "popup"

    property alias cfg_desktopShowInterface: desktopInterfaceBox.checked
    property alias cfg_desktopShowGraph: desktopGraphBox.checked
    property alias cfg_desktopShowSessionTotals: desktopTotalsBox.checked
    property alias cfg_desktopShowVpn: desktopVpnBox.checked
    property alias cfg_showVpnCountry: vpnCountryBox.checked

    // -----------------------------------------------------------------------
    // Helpers & discovered interfaces
    // -----------------------------------------------------------------------

    function valueIndex(model, value) {
        for (let i = 0; i < model.length; ++i) {
            if (model[i].value === value) {
                return i;
            }
        }
        return 0;
    }

    property var detectedInterfaces: []

    readonly property var interfaceModel: {
        const items = [{ label: i18n("Automatic (default route)"), value: "auto" }];
        const seen = { auto: true };
        for (const name of page.detectedInterfaces) {
            if (!seen[name]) {
                seen[name] = true;
                items.push({ label: name, value: name });
            }
        }
        // Keep an explicitly configured interface selectable even while it is absent.
        const configured = (page.cfg_interfaceName || "").trim();
        if (configured.length > 0 && !seen[configured]) {
            items.push({ label: configured, value: configured });
        }
        return items;
    }

    readonly property var fontModel: {
        const families = Qt.fontFamilies();
        const items = [{ label: i18n("Theme default"), value: "" }];
        for (const family of families) {
            items.push({ label: family, value: family });
        }
        const configured = page.cfg_fontFamily || "";
        if (configured.length > 0 && !families.includes(configured)) {
            items.push({ label: i18n("%1 (not installed)", configured), value: configured });
        }
        return items;
    }

    Plasma5Support.DataSource {
        id: interfacesSource
        engine: "executable"
        connectedSources: ["ls /sys/class/net"]

        onNewData: function(sourceName, data) {
            if (data["exit code"] !== 0) {
                return;
            }
            page.detectedInterfaces = String(data.stdout || "")
                .split("\n")
                .map(name => name.trim())
                .filter(name => name.length > 0 && name !== "lo")
                .sort();
        }
    }

    // -----------------------------------------------------------------------
    // Small reusable controls
    // -----------------------------------------------------------------------

    // QQC2.SpinBox has no suffix/specialValueText, so the sentinel value (-1 for
    // sizes, 0 for font size) is rendered through textFromValue instead.
    component SizeSpinBox: QQC2.SpinBox {
        id: spin

        from: -1
        to: 64
        editable: true

        textFromValue: function(value, locale) {
            return value < 0 ? i18n("Automatic") : Number(value).toLocaleString(locale, "f", 0);
        }
        valueFromText: function(text, locale) {
            const trimmed = String(text).trim();
            if (trimmed.length === 0 || trimmed === i18n("Automatic")) {
                return -1;
            }
            const parsed = parseInt(trimmed.replace(/[^\d-]/g, ""), 10);
            if (isNaN(parsed)) {
                return -1;
            }
            return Math.max(spin.from, Math.min(spin.to, parsed));
        }
    }

    component ColorRow: RowLayout {
        id: colorRow

        property string value: "theme"
        signal valueEdited(string newValue)

        readonly property bool custom: /^#[0-9A-Fa-f]{6}$/.test(colorRow.value)

        spacing: Kirigami.Units.smallSpacing

        // No custom contentItem here: Plasma's desktop QQC2 style paints the Button
        // label itself inside its background style item, so an extra contentItem
        // label would render the text twice. The swatch is a separate item instead.
        QQC2.Button {
            id: colorButton

            text: colorRow.custom ? colorRow.value.toUpperCase() : i18n("Theme color")

            onClicked: {
                colorDialog.selectedColor = colorRow.custom
                    ? colorRow.value
                    : Kirigami.Theme.highlightColor;
                colorDialog.open();
            }
        }

        Rectangle {
            visible: colorRow.custom
            implicitWidth: Kirigami.Units.iconSizes.small
            implicitHeight: Kirigami.Units.iconSizes.small
            radius: 2
            color: colorRow.custom ? colorRow.value : "transparent"
            border.width: 1
            border.color: Kirigami.Theme.disabledTextColor
        }

        QQC2.ToolButton {
            icon.name: "edit-undo"
            enabled: colorRow.value !== "theme"
            text: i18n("Reset to theme color")
            display: QQC2.AbstractButton.IconOnly
            onClicked: colorRow.valueEdited("theme")

            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.text: i18n("Reset to theme color")
        }

        Dialogs.ColorDialog {
            id: colorDialog
            title: i18n("Select Color")
            onAccepted: colorRow.valueEdited(selectedColor.toString())
        }
    }

    // -----------------------------------------------------------------------
    // Form
    // -----------------------------------------------------------------------

    Kirigami.FormLayout {
        // --- Data source ---
        QQC2.ComboBox {
            id: interfaceBox
            Kirigami.FormData.label: i18n("Network interface:")
            model: page.interfaceModel
            textRole: "label"
            valueRole: "value"
            currentIndex: Math.max(0, page.valueIndex(page.interfaceModel, page.cfg_interfaceName || "auto"))
            onActivated: page.cfg_interfaceName = currentValue

            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            QQC2.ToolTip.text: i18n("Automatic follows the preferred default route and falls back to the busiest non-loopback interface.")
        }

        QQC2.ComboBox {
            id: unitBox
            Kirigami.FormData.label: i18n("Speed units:")
            model: [
                { label: i18n("Bytes (kB/s, MB/s)"), value: "bytes" },
                { label: i18n("Bits (kbit/s, Mbit/s)"), value: "bits" }
            ]
            textRole: "label"
            valueRole: "value"
            currentIndex: Math.max(0, page.valueIndex(model, page.cfg_unitMode || "bytes"))
            onActivated: page.cfg_unitMode = currentValue
        }

        QQC2.SpinBox {
            id: decimalsBox
            Kirigami.FormData.label: i18n("Decimal places:")
            from: 0
            to: 3
            value: 1
            editable: false
        }

        QQC2.SpinBox {
            id: intervalBox
            Kirigami.FormData.label: i18n("Refresh interval (ms):")
            from: 500
            to: 5000
            stepSize: 250
            value: 1000
            editable: true
        }

        // --- Layout ---
        QQC2.ComboBox {
            id: layoutBox
            Kirigami.FormData.label: i18n("Layout:")
            model: [
                { label: i18n("Stacked (two rows)"), value: "stacked" },
                { label: i18n("Single row"), value: "row" },
                { label: i18n("Automatic (by panel orientation)"), value: "auto" }
            ]
            textRole: "label"
            valueRole: "value"
            currentIndex: Math.max(0, page.valueIndex(model, page.cfg_layoutMode || "stacked"))
            onActivated: page.cfg_layoutMode = currentValue

            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            QQC2.ToolTip.text: i18n("Stacked puts download above upload and uses compact values such as “1.2M”; hover the widget for full values and totals.")
        }

        QQC2.CheckBox {
            id: arrowsBox
            Kirigami.FormData.label: i18n("Indicators:")
            text: i18n("Show ↓ download and ↑ upload arrows")
            checked: true
        }

        QQC2.CheckBox {
            id: boldBox
            Kirigami.FormData.label: i18n("Text weight:")
            text: i18n("Use a heavier weight for the values")
            checked: true
        }

        QQC2.CheckBox {
            id: activityLightBox
            Kirigami.FormData.label: i18n("Activity light:")
            text: i18n("Show a green light that blinks when data is transferred")
            checked: true
        }

        QQC2.CheckBox {
            id: vpnCountryBox
            Kirigami.FormData.label: i18n("VPN country flag:")
            text: i18n("Show the VPN exit country's flag where VPNs are listed")
            checked: true

            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            QQC2.ToolTip.text: i18n("Requires curl and an internet connection. While a VPN is connected, the public IP is looked up at ipwho.is (refreshed every 5 minutes) to show its country flag; nothing is sent otherwise.")
        }

        // --- Font ---
        QQC2.ComboBox {
            id: fontBox
            Kirigami.FormData.label: i18n("Font:")
            model: page.fontModel
            textRole: "label"
            valueRole: "value"
            currentIndex: Math.max(0, page.valueIndex(page.fontModel, page.cfg_fontFamily || ""))
            onActivated: page.cfg_fontFamily = currentValue
        }

        QQC2.SpinBox {
            id: fontSizeBox
            Kirigami.FormData.label: i18n("Base font size (pt):")
            from: 0
            to: 48
            editable: true

            textFromValue: function(value, locale) {
                return value <= 0 ? i18n("Theme default") : Number(value).toLocaleString(locale, "f", 0);
            }
            valueFromText: function(text, locale) {
                const trimmed = String(text).trim();
                if (trimmed.length === 0 || trimmed === i18n("Theme default")) {
                    return 0;
                }
                const parsed = parseInt(trimmed.replace(/[^\d]/g, ""), 10);
                if (isNaN(parsed)) {
                    return 0;
                }
                return Math.max(fontSizeBox.from, Math.min(fontSizeBox.to, parsed));
            }

            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            QQC2.ToolTip.text: i18n("Text in the panel scales automatically with the panel height (or width for a vertical panel). This is the base size at a standard panel thickness; 0 uses the Plasma theme font size.")
        }

        // --- Geometry ---
        SizeSpinBox {
            id: paddingBox
            Kirigami.FormData.label: i18n("Horizontal padding (px):")
            to: 64
            value: -1
        }

        SizeSpinBox {
            id: spacingBox
            Kirigami.FormData.label: i18n("Spacing between readouts (px):")
            to: 64
            value: -1
        }

        SizeSpinBox {
            id: lineSpacingBox
            Kirigami.FormData.label: i18n("Spacing between rows (px):")
            to: 32
            value: -1
        }

        // --- Colors ---
        ColorRow {
            Kirigami.FormData.label: i18n("Download color:")
            value: page.cfg_downloadColor
            onValueEdited: newValue => page.cfg_downloadColor = newValue
        }

        ColorRow {
            Kirigami.FormData.label: i18n("Upload color:")
            value: page.cfg_uploadColor
            onValueEdited: newValue => page.cfg_uploadColor = newValue
        }

        // --- Interaction ---
        QQC2.ComboBox {
            id: clickActionBox
            Kirigami.FormData.label: i18n("On click:")
            model: [
                { label: i18n("Show details popup"), value: "popup" },
                { label: i18n("Open System Monitor"), value: "systemmonitor" },
                { label: i18n("Do nothing"), value: "none" }
            ]
            textRole: "label"
            valueRole: "value"
            currentIndex: Math.max(0, page.valueIndex(model, page.cfg_clickAction || "popup"))
            onActivated: page.cfg_clickAction = currentValue

            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            QQC2.ToolTip.text: i18n("The details popup shows interface information, a live speed graph and usage since NetDash started. It is available for panel widgets.")
        }

        // --- Desktop-only details (no popup exists there) ---
        Kirigami.Separator {
            Kirigami.FormData.label: i18n("Desktop")
            Kirigami.FormData.isSection: true
        }

        QQC2.CheckBox {
            id: desktopInterfaceBox
            Kirigami.FormData.label: i18n("Interface:")
            text: i18n("Show interface name and state")
            checked: true
        }

        QQC2.CheckBox {
            id: desktopGraphBox
            Kirigami.FormData.label: i18n("Graph:")
            text: i18n("Show a mini speed graph")
            checked: true
        }

        QQC2.CheckBox {
            id: desktopTotalsBox
            Kirigami.FormData.label: i18n("Session totals:")
            text: i18n("Show downloaded and uploaded this session")
            checked: false
        }

        QQC2.CheckBox {
            id: desktopVpnBox
            Kirigami.FormData.label: i18n("VPN:")
            text: i18n("Show connected VPN connections")
            checked: false
        }

        QQC2.Label {
            Kirigami.FormData.label: i18n("Note:")
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 18
            wrapMode: Text.Wrap
            opacity: 0.7
            text: i18n("With theme colors, arrows use the Plasma accent color and values use the normal text color. A custom color applies to both the arrow and the value of that readout.")
        }
    }
}
