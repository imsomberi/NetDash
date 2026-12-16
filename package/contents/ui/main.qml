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

    readonly property string clickAction: {
        const value = Plasmoid.configuration.clickAction;
        if (value === "systemmonitor" || value === "none") {
            return value;
        }
        return "popup";
    }

    readonly property bool verticalPanel: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    readonly property bool inPanel: Plasmoid.formFactor !== PlasmaCore.Types.Planar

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

    readonly property real effectiveFontSize: {
        const size = Plasmoid.configuration.fontSize ?? 0;
        if (size > 0) {
            return size;
        }
        const themeSize = Kirigami.Theme.defaultFont.pointSize;
        return themeSize > 0 ? themeSize : 10;
    }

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

    // Details fetched only while the popup is open.
    property string detailsInterface: ""
    property string interfaceState: ""
    property string interfaceIpv4: ""
    property string interfaceMac: ""
    property var vpnConnections: []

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
    }

    onConfiguredInterfaceChanged: root.resetRates()

    onExpandedChanged: {
        if (root.expanded) {
            root.refreshInterfaceDetails();
        } else {
            root.disconnectInterfaceDetails();
        }
    }

    onActiveInterfaceChanged: {
        if (root.expanded) {
            root.refreshInterfaceDetails();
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
    // Click actions & System Monitor launcher
    // -----------------------------------------------------------------------

    function openSystemMonitor() {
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

    // -----------------------------------------------------------------------
    // Representations
    // -----------------------------------------------------------------------

    compactRepresentation: Item {
        id: representation

        implicitWidth: Math.ceil(layout.implicitWidth + root.horizontalPadding * 2)
        implicitHeight: Math.ceil(layout.implicitHeight + root.verticalPadding * 2)
        Layout.minimumWidth: implicitWidth
        Layout.minimumHeight: implicitHeight
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight

        GridLayout {
            id: layout
            anchors.centerIn: parent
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
