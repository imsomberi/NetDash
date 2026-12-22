/*
    SPDX-FileCopyrightText: 2026 NetDash contributors
    SPDX-License-Identifier: GPL-2.0-or-later

    NetDash — upload/download speed readout for the Plasma 6 panel.
    Data comes from /proc/net/dev (+ /proc/net/route for the automatic interface).
    Clicking opens a details popup with interface info, a speed graph and usage
    for the current session (or System Monitor, depending on settings).
*/

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.plasma5support as Plasma5Support

import "../code/netdash.js" as NetDash

PlasmoidItem {
    id: root

    // -----------------------------------------------------------------------
    // Configuration → effective values
    // -----------------------------------------------------------------------

    readonly property string configuredInterface: Plasmoid.configuration.interfaceName ?? "auto"
    readonly property string configuredLayout: Plasmoid.configuration.layoutMode ?? "stacked"
    readonly property bool useBits: Plasmoid.configuration.unitMode === "bits"
    readonly property int decimals: Math.max(0, Math.min(3, Plasmoid.configuration.decimals ?? 1))
    readonly property int pollInterval: Math.max(500, Plasmoid.configuration.pollInterval ?? 1000)
    readonly property bool showArrows: Plasmoid.configuration.showArrows ?? true
    readonly property bool boldValues: Plasmoid.configuration.bold ?? true
    readonly property bool showActivityLight: Plasmoid.configuration.showActivityLight ?? true

    // Desktop-only details (shown under the speeds when placed on the desktop,
    // where there is no panel popup). Panel placement is unaffected.
    readonly property bool desktopShowInterface: Plasmoid.configuration.desktopShowInterface ?? true
    readonly property bool desktopShowGraph: Plasmoid.configuration.desktopShowGraph ?? true
    readonly property bool desktopShowSessionTotals: Plasmoid.configuration.desktopShowSessionTotals ?? false
    readonly property bool desktopShowVpn: Plasmoid.configuration.desktopShowVpn ?? false
    readonly property bool showVpnCountry: Plasmoid.configuration.showVpnCountry ?? true

    readonly property string clickAction: {
        const value = Plasmoid.configuration.clickAction;
        if (value === "systemmonitor" || value === "none") {
            return value;
        }
        return "popup";
    }

    readonly property bool verticalPanel: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    readonly property bool inPanel: Plasmoid.formFactor !== PlasmaCore.Types.Planar
    readonly property bool onDesktop: Plasmoid.formFactor === PlasmaCore.Types.Planar

    // Stacked = download above upload (narrow column). Row = side by side.
    readonly property bool stacked: {
        if (root.configuredLayout === "stacked") {
            return true;
        }
        if (root.configuredLayout === "row") {
            return false;
        }
        return root.verticalPanel;
    }

    readonly property string effectiveFontFamily: {
        const family = Plasmoid.configuration.fontFamily ?? "";
        return family.length > 0 ? family : Kirigami.Theme.defaultFont.family;
    }

    readonly property real baseFontSize: {
        const size = Plasmoid.configuration.fontSize ?? 0;
        if (size > 0) {
            return size;
        }
        const themeSize = Kirigami.Theme.defaultFont.pointSize;
        return themeSize > 0 ? themeSize : 10;
    }

    // Usable thickness of the panel for this widget: height in horizontal
    // panels, width in vertical panels (the containment fills the applet cell,
    // so this tracks the panel thickness minus theme margins). 0 on the desktop
    // or before the first layout pass.
    readonly property real panelThickness: {
        if (Plasmoid.formFactor === PlasmaCore.Types.Vertical) {
            return root.width;
        }
        if (Plasmoid.formFactor === PlasmaCore.Types.Horizontal) {
            return root.height;
        }
        return 0;
    }

    // Reference thickness for a standard panel with the theme font (~36 px
    // inside margins with the default 9 pt font; the default panel is
    // 2.5 × gridUnit tall). gridUnit tracks the theme font and display scale,
    // so the text scales proportionally across fonts and DPI settings.
    readonly property real referencePanelThickness: Math.max(32,
        Kirigami.Units.gridUnit * 2)

    // Text grows and shrinks with the panel thickness; the configured size is
    // the base at the reference thickness, clamped to 6–72 pt.
    readonly property real effectiveFontSize: NetDash.scaledFontSize(
        root.baseFontSize,
        root.panelThickness,
        root.referencePanelThickness,
        6,
        72)

    readonly property int horizontalPadding: {
        const value = Plasmoid.configuration.horizontalPadding ?? -1;
        if (value >= 0) {
            return value;
        }
        return root.verticalPanel ? Kirigami.Units.smallSpacing : Kirigami.Units.smallSpacing * 2;
    }

    readonly property int verticalPadding: Math.max(1, Math.round(Kirigami.Units.smallSpacing / 2))

    readonly property int itemSpacing: {
        const value = Plasmoid.configuration.itemSpacing ?? -1;
        return value >= 0 ? value : Kirigami.Units.smallSpacing * 2;
    }

    readonly property int lineSpacing: {
        const value = Plasmoid.configuration.lineSpacing ?? -1;
        if (value >= 0) {
            return value;
        }
        return root.stacked ? Math.max(1, Math.round(Kirigami.Units.smallSpacing / 2)) : 0;
    }

    readonly property int arrowSpacing: Math.max(2, Math.round(Kirigami.Units.smallSpacing * 0.75))

    // -----------------------------------------------------------------------
    // Live state
    // -----------------------------------------------------------------------

    property var rateState: NetDash.emptyRateState()
    property var sessionUsage: NetDash.emptySessionUsage()
    property var rateHistory: []
    property string activeInterface: ""
    property bool interfaceAvailable: false
    property bool hasSample: false
    property string readError: ""
    property real downloadRate: 0
    property real uploadRate: 0
    property real receivedTotal: 0
    property real sentTotal: 0

    // Blinks while samples show new received/sent bytes, then goes dim.
    property bool activityActive: false
    property bool activityBlinkOn: false

    // System Monitor is optional; detected once at startup via the PATH.
    property bool systemMonitorAvailable: false

    // Details fetched only while the popup is open, or while the desktop
    // representation shows details that need them (interface state, VPN list).
    property string detailsInterface: ""
    property string interfaceState: ""
    property string interfaceIpv4: ""
    property string interfaceMac: ""
    property var vpnConnections: []

    // VPN exit country from a GeoIP lookup (empty unless showVpnCountry and a
    // VPN is connected). Displayed as e.g. "🇳🇱 Netherlands".
    property string vpnCountryName: ""
    property string vpnCountryCode: ""

    readonly property string vpnCountryText: {
        const flag = NetDash.countryFlag(root.vpnCountryCode);
        if (flag.length > 0) {
            return root.vpnCountryName.length > 0
                ? flag + " " + root.vpnCountryName
                : flag + " " + root.vpnCountryCode;
        }
        return root.vpnCountryName;
    }

    // Header for the desktop representation.
    readonly property string desktopInterfaceText: {
        if (!root.interfaceAvailable) {
            return root.hasSample ? i18n("Unavailable") : i18n("NetDash");
        }
        let text = root.activeInterface;
        if (root.interfaceState.length > 0) {
            text += " · " + root.interfaceState;
        }
        return text;
    }

    readonly property string unavailableText: "\u2014"
    readonly property string decimalSeparator: Qt.locale().decimalPoint

    // Number of samples in the popup graph: roughly the last minute.
    readonly property int historyCapacity: Math.max(12, Math.min(120,
        Math.ceil(60000 / Math.max(250, root.pollInterval))))
    readonly property real historyPeak: NetDash.historyPeak(root.rateHistory)

    readonly property color graphDownloadColor: root.arrowColor(Plasmoid.configuration.downloadColor)
    readonly property color graphUploadColor: {
        const configured = root.arrowColor(Plasmoid.configuration.uploadColor);
        const isCustom = /^#[0-9A-Fa-f]{6}$/.test(Plasmoid.configuration.uploadColor || "");
        // Theme colors resolve to the same accent for both readouts; use a
        // contrasting theme color for the upload line unless it was customized.
        if (Qt.colorEqual(configured, root.graphDownloadColor) && !isCustom) {
            return Kirigami.Theme.positiveTextColor;
        }
        return configured;
    }

    function flashActivity() {
        if (!root.activityActive) {
            root.activityBlinkOn = true;
        }
        root.activityActive = true;
        activityTimeout.restart();
    }

    function formatRate(bytesPerSecond) {
        return NetDash.formatRate(bytesPerSecond, {
            bits: root.useBits,
            decimals: root.decimals
        }, root.decimalSeparator);
    }

    function formatRateCompact(bytesPerSecond) {
        return NetDash.formatRateCompact(bytesPerSecond, {
            bits: root.useBits,
            decimals: root.decimals
        }, root.decimalSeparator);
    }

    function formatBytes(bytes) {
        return NetDash.formatBytes(bytes, root.decimalSeparator);
    }

    function arrowColor(configured) {
        return NetDash.resolveColor(configured, Kirigami.Theme.highlightColor);
    }

    function valueColor(configured) {
        return NetDash.resolveColor(configured, Kirigami.Theme.textColor);
    }

    readonly property string downloadText: {
        if (!root.interfaceAvailable) {
            return root.unavailableText;
        }
        return root.stacked ? root.formatRateCompact(root.downloadRate) : root.formatRate(root.downloadRate);
    }

    readonly property string uploadText: {
        if (!root.interfaceAvailable) {
            return root.unavailableText;
        }
        return root.stacked ? root.formatRateCompact(root.uploadRate) : root.formatRate(root.uploadRate);
    }

    // -----------------------------------------------------------------------
    // Sampling
    // -----------------------------------------------------------------------

    function clearInterfaceDetails() {
        root.detailsInterface = "";
        root.interfaceState = "";
        root.interfaceIpv4 = "";
        root.interfaceMac = "";
        root.vpnConnections = [];
    }

    function resetRates() {
        root.rateState = NetDash.emptyRateState();
        root.activeInterface = "";
        root.downloadRate = 0;
        root.uploadRate = 0;
        root.receivedTotal = 0;
        root.sentTotal = 0;
        root.interfaceAvailable = false;
        root.rateHistory = [];
        root.clearInterfaceDetails();
    }

    function handleSample(output, nowMs) {
        const sample = NetDash.parseSample(output);
        const iface = NetDash.pickInterface(sample, root.configuredInterface);
        const counters = (iface && sample.interfaces[iface]) ? sample.interfaces[iface] : null;

        root.hasSample = true;

        if (!counters) {
            root.activeInterface = iface;
            root.interfaceAvailable = false;
            root.downloadRate = 0;
            root.uploadRate = 0;
            root.receivedTotal = 0;
            root.sentTotal = 0;
            root.rateState = NetDash.emptyRateState();
            root.rateHistory = [];
            root.clearInterfaceDetails();
            return;
        }

        // A different interface means unrelated counters: start a new baseline.
        const ifaceChanged = iface !== root.activeInterface;
        let state = root.rateState;
        if (ifaceChanged) {
            state = NetDash.emptyRateState();
        }
        const counterReset = !ifaceChanged && state.time > 0
            && (counters.rx < state.rx || counters.tx < state.tx);
        const sawTraffic = !ifaceChanged && state.time > 0
            && (counters.rx > state.rx || counters.tx > state.tx);

        const next = NetDash.updateRates(state, counters.rx, counters.tx, nowMs, NetDash.SMOOTHING);
        const duplicate = next === state && state.time > 0;

        if (ifaceChanged || counterReset) {
            root.rateHistory = [];
        }
        root.rateState = next;
        root.activeInterface = iface;
        root.interfaceAvailable = true;
        root.downloadRate = next.down;
        root.uploadRate = next.up;
        root.receivedTotal = counters.rx;
        root.sentTotal = counters.tx;
        root.sessionUsage = NetDash.updateSessionUsage(root.sessionUsage, iface, counters.rx, counters.tx);
        if (!duplicate) {
            root.rateHistory = NetDash.appendHistory(root.rateHistory, {
                down: next.down,
                up: next.up
            }, root.historyCapacity);
        }
        if (sawTraffic) {
            root.flashActivity();
        }
    }

    onConfiguredInterfaceChanged: root.resetRates()

    onExpandedChanged: root.refreshDetailsIfNeeded()

    onActiveInterfaceChanged: root.refreshDetailsIfNeeded()

    onDesktopShowInterfaceChanged: root.refreshDetailsIfNeeded()

    onDesktopShowVpnChanged: root.refreshDetailsIfNeeded()

    onShowVpnCountryChanged: root.refreshVpnCountry()

    onVpnConnectionsChanged: root.refreshVpnCountry()

    function detailsNeeded() {
        return root.expanded
            || (root.onDesktop && (root.desktopShowInterface || root.desktopShowVpn));
    }

    function refreshDetailsIfNeeded() {
        if (root.detailsNeeded()) {
            root.refreshInterfaceDetails();
            root.refreshVpnCountry();
        } else {
            root.disconnectInterfaceDetails();
            root.refreshVpnCountry();
        }
    }

    Plasma5Support.DataSource {
        id: networkSource
        engine: "executable"
        connectedSources: ["cat /proc/net/dev /proc/net/route"]
        interval: root.pollInterval

        onNewData: function(sourceName, data) {
            if (data["exit code"] !== 0) {
                root.readError = String(data.stderr || "").trim()
                    || i18n("Could not read network statistics.");
                root.interfaceAvailable = false;
                root.downloadRate = 0;
                root.uploadRate = 0;
                root.rateState = NetDash.emptyRateState();
                root.rateHistory = [];
                root.clearInterfaceDetails();
                return;
            }
            root.readError = "";
            root.handleSample(data.stdout || "", Date.now());
        }
    }

    // -----------------------------------------------------------------------
    // Interface details for the popup (state, IPv4, MAC)
    // -----------------------------------------------------------------------

    function detailsCommand(iface) {
        // The interface name is sanitized before this is called, so it is safe
        // to embed in the shell script and sysfs path.
        return "sh -c 'printf \"state=\"; cat /sys/class/net/" + iface
            + "/operstate 2>/dev/null; printf \"\\nmac=\"; cat /sys/class/net/" + iface
            + "/address 2>/dev/null; printf \"\\naddr=\"; ip -4 -o addr show dev " + iface
            + " 2>/dev/null; printf \"\\nvpn=\\n\"; nmcli -t -f NAME,TYPE,DEVICE connection show --active 2>/dev/null; true'";
    }

    function disconnectInterfaceDetails() {
        for (const source of detailsSource.connectedSources.slice()) {
            detailsSource.disconnectSource(source);
        }
    }

    function refreshInterfaceDetails() {
        const iface = NetDash.sanitizeInterfaceName(root.activeInterface);
        if (root.detailsInterface !== iface) {
            root.clearInterfaceDetails();
            root.detailsInterface = iface;
        }
        if (iface.length === 0) {
            root.disconnectInterfaceDetails();
            return;
        }
        const command = root.detailsCommand(iface);
        if (detailsSource.connectedSources.length === 1
            && detailsSource.connectedSources[0] === command) {
            return;
        }
        root.disconnectInterfaceDetails();
        detailsSource.connectSource(command);
    }

    Plasma5Support.DataSource {
        id: detailsSource
        engine: "executable"
        connectedSources: []
        interval: 5000

        onNewData: function(sourceName, data) {
            if (detailsSource.connectedSources.indexOf(sourceName) === -1) {
                return;
            }
            if (data["exit code"] !== 0 && !data.stdout) {
                return;
            }
            const output = data.stdout || "";
            const details = NetDash.parseInterfaceDetails(output);
            root.interfaceState = details.state;
            root.interfaceIpv4 = details.ipv4;
            root.interfaceMac = details.mac;
            root.vpnConnections = NetDash.parseVpnConnections(output);
        }
    }

    // -----------------------------------------------------------------------
    // VPN exit country (only while a VPN is listed and the toggle is on)
    // -----------------------------------------------------------------------

    function disconnectVpnCountry() {
        for (const source of geoSource.connectedSources.slice()) {
            geoSource.disconnectSource(source);
        }
    }

    function refreshVpnCountry() {
        const needed = root.showVpnCountry
            && root.vpnConnections.length > 0
            && (root.expanded || (root.onDesktop && root.desktopShowVpn));
        if (!needed) {
            root.disconnectVpnCountry();
            if (root.vpnConnections.length === 0) {
                root.vpnCountryName = "";
                root.vpnCountryCode = "";
            }
            return;
        }
        const command = "curl -fsS -m 5 -A NetDash https://ipwho.is/";
        if (geoSource.connectedSources.indexOf(command) === -1) {
            root.disconnectVpnCountry();
            geoSource.connectSource(command);
        }
    }

    Plasma5Support.DataSource {
        id: geoSource
        engine: "executable"
        connectedSources: []
        interval: 300000

        onNewData: function(sourceName, data) {
            if (geoSource.connectedSources.indexOf(sourceName) === -1) {
                return;
            }
            const geo = NetDash.parseGeoInfo(data.stdout || "");
            root.vpnCountryName = geo.name;
            root.vpnCountryCode = geo.code;
        }
    }

    // -----------------------------------------------------------------------
    // Click actions & System Monitor launcher
    // -----------------------------------------------------------------------

    function openSystemMonitor() {
        if (!root.systemMonitorAvailable) {
            return;
        }
        const cmd = "plasma-systemmonitor";
        if (launcher.connectedSources.indexOf(cmd) === -1) {
            launcher.connectSource(cmd);
        }
    }

    function handlePrimaryClick() {
        if (root.clickAction === "systemmonitor") {
            root.openSystemMonitor();
        } else if (root.clickAction === "popup") {
            if (root.inPanel) {
                root.expanded = !root.expanded;
            } else {
                // No popup on the desktop/planar containment.
                root.openSystemMonitor();
            }
        }
    }

    Plasma5Support.DataSource {
        id: systemMonitorCheck
        engine: "executable"
        connectedSources: ["sh -c 'if command -v plasma-systemmonitor >/dev/null 2>&1; then printf yes; else printf no; fi'"]

        onNewData: function(sourceName, data) {
            root.systemMonitorAvailable = String(data.stdout || "").trim() === "yes";
            systemMonitorCheck.disconnectSource(sourceName);
        }
    }

    Plasma5Support.DataSource {
        id: launcher
        engine: "executable"
        connectedSources: []

        onNewData: function(sourceName, data) {
            // The process ended (or handed off to an already running instance).
            launcher.disconnectSource(sourceName);
        }
    }

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Open System Monitor")
            icon.name: "utilities-system-monitor"
            onTriggered: root.openSystemMonitor()
        }
    ]

    // -----------------------------------------------------------------------
    // Tooltip
    // -----------------------------------------------------------------------

    toolTipMainText: {
        if (root.readError.length > 0) {
            return i18n("Network statistics unavailable");
        }
        if (!root.hasSample) {
            return i18n("NetDash");
        }
        if (!root.interfaceAvailable) {
            return i18n("Network interface not found");
        }
        return i18n("NetDash — %1", root.activeInterface);
    }

    toolTipSubText: {
        if (root.readError.length > 0) {
            return root.readError;
        }
        if (!root.hasSample) {
            return i18n("Waiting for the first sample…");
        }
        if (!root.interfaceAvailable) {
            const wanted = (root.configuredInterface || "").trim();
            if (wanted.length > 0 && wanted.toLowerCase() !== "auto") {
                return i18n("No network interface named “%1” is present.", wanted);
            }
            return i18n("No active network interface was found.");
        }
        return i18n("Download: %1\nUpload: %2\nReceived: %3 · Sent: %4",
            root.formatRate(root.downloadRate),
            root.formatRate(root.uploadRate),
            root.formatBytes(root.receivedTotal),
            root.formatBytes(root.sentTotal));
    }

    // -----------------------------------------------------------------------
    // Small components
    // -----------------------------------------------------------------------

    Timer {
        id: activityTimeout
        interval: Math.max(1000, root.pollInterval * 1.5)
        repeat: false
        onTriggered: {
            root.activityActive = false;
            root.activityBlinkOn = false;
        }
    }

    Timer {
        id: activityBlink
        interval: 450
        repeat: true
        running: root.activityActive
        onTriggered: root.activityBlinkOn = !root.activityBlinkOn
    }

    component ActivityLight: Item {
        id: activityLight

        implicitWidth: Math.max(6, Math.round(Kirigami.Units.smallSpacing * 0.9))
        implicitHeight: implicitWidth

        readonly property bool lit: root.activityActive && root.activityBlinkOn

        // Soft halo, visible only on the lit half of the blink.
        Rectangle {
            anchors.centerIn: parent
            width: Math.round(parent.width * 1.8)
            height: width
            radius: width / 2
            color: Kirigami.Theme.positiveTextColor
            opacity: activityLight.lit ? 0.22 : 0
        }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Kirigami.Theme.positiveTextColor
            opacity: activityLight.lit ? 1 : 0.22
        }
    }

    // Text used to reserve a stable width in the stacked layout, so the
    // narrow column does not change width as digits come and go (tabulated
    // digits make the sample exact). The single-row layout sizes to its
    // text instead: reserving a worst-case "999.9 MB/s" there left a large
    // blank gap between the download and upload readouts.
    readonly property string reservedValueSample: root.stacked ? "999k" : ""

    component ValueLabel: Text {
        id: valueText

        font.family: root.effectiveFontFamily
        font.pointSize: root.effectiveFontSize
        font.weight: root.boldValues ? Font.DemiBold : Font.Normal
        font.features: ({ "tnum": 1 })
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
        Layout.alignment: Qt.AlignVCenter

        TextMetrics {
            id: reservedMetrics
            font: valueText.font
            text: root.reservedValueSample
        }
        Layout.minimumWidth: Math.ceil(Math.max(reservedMetrics.advanceWidth, valueText.implicitWidth))
    }

    component ArrowLabel: Text {
        font.family: root.effectiveFontFamily
        font.pointSize: root.effectiveFontSize
        font.weight: Font.Bold
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
        Layout.alignment: Qt.AlignVCenter
    }

    // Label/value row used by the desktop-only details under the speeds.
    component DesktopDetailRow: RowLayout {
        id: desktopRow

        property string labelText: ""
        property string valueText: ""

        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        Text {
            text: desktopRow.labelText
            color: Kirigami.Theme.textColor
            opacity: 0.7
            font: Kirigami.Theme.smallFont
            textFormat: Text.PlainText
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
        Text {
            text: desktopRow.valueText
            color: Kirigami.Theme.textColor
            font: Kirigami.Theme.smallFont
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
        }
    }

    // -----------------------------------------------------------------------
    // Representations
    // -----------------------------------------------------------------------

    compactRepresentation: Item {
        id: representation

        implicitWidth: Math.ceil(detailsColumn.implicitWidth + root.horizontalPadding * 2)
        implicitHeight: Math.ceil(detailsColumn.implicitHeight + root.verticalPadding * 2)
        Layout.minimumWidth: implicitWidth
        Layout.minimumHeight: implicitHeight
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight

        ColumnLayout {
            id: detailsColumn
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing

            // Interface header (desktop only).
            Text {
                visible: root.onDesktop && root.desktopShowInterface
                text: root.desktopInterfaceText
                color: Kirigami.Theme.textColor
                opacity: 0.7
                font: Kirigami.Theme.smallFont
                textFormat: Text.PlainText
                elide: Text.ElideRight
                Layout.alignment: Qt.AlignHCenter
            }

            RowLayout {
                id: contentRow
                spacing: root.showActivityLight ? Math.max(2, Kirigami.Units.smallSpacing) : 0
                Layout.alignment: Qt.AlignHCenter

                ActivityLight {
                    visible: root.showActivityLight
                    Layout.alignment: Qt.AlignVCenter
                }

                GridLayout {
                    id: layout
                    columns: root.stacked ? 1 : 2
                    columnSpacing: root.stacked ? 0 : root.itemSpacing
                    rowSpacing: root.lineSpacing

                    // Download readout
                    RowLayout {
                        spacing: root.arrowSpacing
                        Layout.alignment: Qt.AlignCenter

                        ArrowLabel {
                            visible: root.showArrows
                            text: "↓"
                            color: root.arrowColor(Plasmoid.configuration.downloadColor)
                        }
                        ValueLabel {
                            text: root.downloadText
                            color: root.valueColor(Plasmoid.configuration.downloadColor)
                        }
                    }

                    // Upload readout
                    RowLayout {
                        spacing: root.arrowSpacing
                        Layout.alignment: Qt.AlignCenter

                        ArrowLabel {
                            visible: root.showArrows
                            text: "↑"
                            color: root.arrowColor(Plasmoid.configuration.uploadColor)
                        }
                        ValueLabel {
                            text: root.uploadText
                            color: root.valueColor(Plasmoid.configuration.uploadColor)
                        }
                    }
                }
            }

            // Session totals (desktop only).
            ColumnLayout {
                visible: root.onDesktop && root.desktopShowSessionTotals
                Layout.fillWidth: true
                spacing: Math.round(Kirigami.Units.smallSpacing / 2)

                DesktopDetailRow {
                    labelText: i18n("↓ Downloaded")
                    valueText: root.formatBytes(root.sessionUsage.received)
                }
                DesktopDetailRow {
                    labelText: i18n("↑ Uploaded")
                    valueText: root.formatBytes(root.sessionUsage.sent)
                }
            }

            // Mini speed graph (desktop only).
            Rectangle {
                visible: root.onDesktop && root.desktopShowGraph
                Layout.fillWidth: true
                Layout.minimumWidth: Kirigami.Units.gridUnit * 10
                Layout.preferredWidth: Kirigami.Units.gridUnit * 12
                Layout.preferredHeight: Kirigami.Units.gridUnit * 3
                color: Kirigami.Theme.alternateBackgroundColor
                radius: Kirigami.Units.smallSpacing

                Canvas {
                    id: desktopChart
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.smallSpacing

                    Timer {
                        interval: Math.max(250, root.pollInterval)
                        repeat: true
                        running: desktopChart.visible
                        onTriggered: desktopChart.requestPaint()
                    }

                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onVisibleChanged: if (visible) requestPaint()

                    onPaint: {
                        const ctx = getContext("2d");
                        const w = width;
                        const h = height;
                        ctx.clearRect(0, 0, w, h);
                        if (w <= 2 || h <= 2) {
                            return;
                        }

                        const gridColor = Qt.rgba(
                            Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                            Kirigami.Theme.textColor.b, 0.16);
                        ctx.strokeStyle = gridColor;
                        ctx.lineWidth = 1;
                        for (let g = 0; g <= 2; ++g) {
                            const gy = Math.round((h - 1) * g / 2) + 0.5;
                            ctx.beginPath();
                            ctx.moveTo(0, gy);
                            ctx.lineTo(w, gy);
                            ctx.stroke();
                        }

                        const points = root.rateHistory || [];
                        if (points.length === 0) {
                            return;
                        }
                        const capacity = Math.max(2, root.historyCapacity);
                        const start = Math.max(0, points.length - capacity);
                        const count = points.length - start;
                        const scaleMax = root.historyPeak > 0 ? root.historyPeak : 1;

                        function xFor(i) {
                            return w * (i + (capacity - count)) / (capacity - 1);
                        }
                        function yFor(value) {
                            const normalized = Math.max(0, value) / scaleMax;
                            return Math.max(0.5, Math.min(h - 0.5, h - normalized * h));
                        }
                        function drawSeries(key, strokeColor) {
                            ctx.beginPath();
                            for (let i = 0; i < count; ++i) {
                                const point = points[start + i];
                                let value = Number(point && point[key]);
                                if (!isFinite(value) || value < 0) {
                                    value = 0;
                                }
                                const x = xFor(i);
                                const y = yFor(value);
                                if (i === 0) {
                                    ctx.moveTo(x, y);
                                } else {
                                    ctx.lineTo(x, y);
                                }
                            }
                            ctx.strokeStyle = strokeColor;
                            ctx.lineWidth = 1.5;
                            ctx.lineJoin = "round";
                            ctx.lineCap = "round";
                            ctx.stroke();
                        }

                        drawSeries("down", root.graphDownloadColor);
                        drawSeries("up", root.graphUploadColor);
                    }
                }
            }

            // Connected VPNs (desktop only, hidden when none are active).
            ColumnLayout {
                visible: root.onDesktop && root.desktopShowVpn
                    && root.vpnConnections.length > 0
                Layout.fillWidth: true
                spacing: Math.round(Kirigami.Units.smallSpacing / 2)

                Text {
                    text: i18n("VPN")
                    color: Kirigami.Theme.textColor
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                }

                Repeater {
                    model: root.vpnConnections

                    DesktopDetailRow {
                        labelText: {
                            const base = modelData.name === modelData.device
                                ? modelData.device
                                : i18n("%1 (%2)", modelData.name, modelData.device);
                            return root.vpnCountryText.length > 0
                                ? root.vpnCountryText + " · " + base
                                : base;
                        }
                        valueText: modelData.type
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onClicked: root.handlePrimaryClick()
        }
    }

    fullRepresentation: NetDashPopup {
        id: detailsPopup

        interfaceName: root.activeInterface
        interfaceAvailable: root.interfaceAvailable
        hasSample: root.hasSample
        statusMessage: root.toolTipSubText
        interfaceState: root.interfaceState
        interfaceIpv4: root.interfaceIpv4
        interfaceMac: root.interfaceMac
        vpnConnections: root.vpnConnections
        vpnCountryText: root.vpnCountryText
        systemMonitorAvailable: root.systemMonitorAvailable

        // Desktop toggles apply here too: on the desktop Plasma shows this
        // full representation as the widget itself, not the compact one.
        // In the panel popup all sections always show.
        interfaceSectionVisible: !root.onDesktop || root.desktopShowInterface
        graphSectionVisible: !root.onDesktop || root.desktopShowGraph
        sessionSectionVisible: !root.onDesktop || root.desktopShowSessionTotals
        vpnSectionVisible: !root.onDesktop || root.desktopShowVpn

        downloadNowText: root.interfaceAvailable ? root.formatRate(root.downloadRate) : root.unavailableText
        uploadNowText: root.interfaceAvailable ? root.formatRate(root.uploadRate) : root.unavailableText
        downloadArrowColor: root.arrowColor(Plasmoid.configuration.downloadColor)
        uploadArrowColor: root.arrowColor(Plasmoid.configuration.uploadColor)
        downloadValueColor: root.valueColor(Plasmoid.configuration.downloadColor)
        uploadValueColor: root.valueColor(Plasmoid.configuration.uploadColor)

        history: root.rateHistory
        historyCapacity: root.historyCapacity
        peakRate: root.historyPeak
        peakText: root.historyPeak > 0
            ? i18n("Peak: %1", root.formatRate(root.historyPeak))
            : i18n("No data yet")
        downloadLineColor: root.graphDownloadColor
        uploadLineColor: root.graphUploadColor

        sessionDownloadedText: root.formatBytes(root.sessionUsage.received)
        sessionUploadedText: root.formatBytes(root.sessionUsage.sent)
        sessionTotalText: root.formatBytes(root.sessionUsage.received + root.sessionUsage.sent)

        onOpenSystemMonitorRequested: {
            root.openSystemMonitor();
            root.expanded = false;
        }
    }
}
