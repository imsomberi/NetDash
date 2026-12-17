/*
    SPDX-FileCopyrightText: 2026 NetDash contributors
    SPDX-License-Identifier: GPL-2.0-or-later

    Contents of the NetDash details popup: interface information, live
    speeds, a speed history graph and usage since NetDash started.
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

Item {
    id: popup

    property string interfaceName: ""
    property bool interfaceAvailable: false
    property bool hasSample: false
    property string statusMessage: ""

    property string interfaceState: ""
    property string interfaceIpv4: ""
    property string interfaceMac: ""
    property var vpnConnections: []
    property string vpnCountryText: ""
    property bool systemMonitorAvailable: false

    // Section visibility. Always true in the panel popup; on the desktop
    // (where this full representation is the widget itself) these follow the
    // desktop-only settings so sections can be hidden there.
    property bool interfaceSectionVisible: true
    property bool graphSectionVisible: true
    property bool sessionSectionVisible: true
    property bool vpnSectionVisible: true

    property string downloadNowText: "\u2014"
    property string uploadNowText: "\u2014"
    property color downloadArrowColor: Kirigami.Theme.highlightColor
    property color uploadArrowColor: Kirigami.Theme.highlightColor
    property color downloadValueColor: Kirigami.Theme.textColor
    property color uploadValueColor: Kirigami.Theme.textColor

    property var history: []
    property int historyCapacity: 60
    property real peakRate: 0
    property string peakText: ""

    property color downloadLineColor: Kirigami.Theme.highlightColor
    property color uploadLineColor: Kirigami.Theme.positiveTextColor
    readonly property color downloadFillColor: Qt.rgba(
        downloadLineColor.r, downloadLineColor.g, downloadLineColor.b, 0.16)
    readonly property color uploadFillColor: Qt.rgba(
        uploadLineColor.r, uploadLineColor.g, uploadLineColor.b, 0.16)
    readonly property color gridColor: Qt.rgba(
        Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.16)

    property string sessionDownloadedText: ""
    property string sessionUploadedText: ""
    property string sessionTotalText: ""

    signal openSystemMonitorRequested()

    readonly property int padding: Kirigami.Units.largeSpacing
    readonly property int graphHeight: Math.round(Kirigami.Units.gridUnit * 4.5)

    implicitWidth: Kirigami.Units.gridUnit * 21
    implicitHeight: contentColumn.implicitHeight + padding * 2
    Layout.minimumWidth: implicitWidth
    Layout.preferredWidth: implicitWidth
    Layout.maximumWidth: implicitWidth
    Layout.minimumHeight: implicitHeight
    Layout.preferredHeight: implicitHeight
    Layout.maximumHeight: implicitHeight

    onHistoryChanged: chartCanvas.requestPaint()
    onHistoryCapacityChanged: chartCanvas.requestPaint()
    onPeakRateChanged: chartCanvas.requestPaint()
    onDownloadLineColorChanged: chartCanvas.requestPaint()
    onUploadLineColorChanged: chartCanvas.requestPaint()

    component DetailRow: RowLayout {
        id: detailRow

        property string labelText: ""
        property string valueText: ""
        property bool emphasize: false

        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        Text {
            text: detailRow.labelText
            color: Kirigami.Theme.textColor
            opacity: 0.7
            font: Kirigami.Theme.defaultFont
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
        Text {
            text: detailRow.valueText
            color: Kirigami.Theme.textColor
            font.family: Kirigami.Theme.defaultFont.family
            font.pointSize: Kirigami.Theme.defaultFont.pointSize
            font.weight: detailRow.emphasize ? Font.DemiBold : Font.Normal
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
        }
    }

    ColumnLayout {
        id: contentColumn
        anchors.fill: parent
        anchors.margins: popup.padding
        spacing: Kirigami.Units.largeSpacing

        // --- Header + interface details ---
        ColumnLayout {
            visible: popup.interfaceSectionVisible
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Text {
                text: i18n("Network interface")
                color: Kirigami.Theme.textColor
                opacity: 0.7
                font: Kirigami.Theme.smallFont
            }
            Kirigami.Heading {
                Layout.fillWidth: true
                level: 2
                text: popup.interfaceAvailable
                    ? popup.interfaceName
                    : (popup.hasSample ? i18n("Unavailable") : i18n("NetDash"))
                elide: Text.ElideRight
            }

            Text {
                visible: !popup.interfaceAvailable
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Kirigami.Theme.textColor
                font: Kirigami.Theme.defaultFont
                text: popup.statusMessage
            }

            ColumnLayout {
                visible: popup.interfaceAvailable
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing
                spacing: Math.round(Kirigami.Units.smallSpacing / 2)

                DetailRow {
                    labelText: i18n("Status")
                    valueText: popup.interfaceState.length > 0
                        ? popup.interfaceState
                        : i18n("Unknown")
                }
                DetailRow {
                    labelText: i18n("IPv4 address")
                    valueText: popup.interfaceIpv4.length > 0 ? popup.interfaceIpv4 : i18n("None")
                }
                DetailRow {
                    labelText: i18n("Hardware address")
                    valueText: popup.interfaceMac.length > 0 ? popup.interfaceMac : i18n("Unknown")
                }
            }
        }

        // --- Connected VPN interfaces ---
        ColumnLayout {
            visible: popup.vpnSectionVisible && popup.vpnConnections.length > 0
            Layout.fillWidth: true
            spacing: Math.round(Kirigami.Units.smallSpacing / 2)

            Text {
                text: i18n("VPN connections")
                color: Kirigami.Theme.textColor
                opacity: 0.7
                font: Kirigami.Theme.smallFont
                Layout.bottomMargin: Math.round(Kirigami.Units.smallSpacing / 2)
            }

            Repeater {
                model: popup.vpnConnections

                DetailRow {
                    labelText: {
                        const base = modelData.name === modelData.device
                            ? modelData.device
                            : i18n("%1 (%2)", modelData.name, modelData.device);
                        return popup.vpnCountryText.length > 0
                            ? popup.vpnCountryText + " · " + base
                            : base;
                    }
                    valueText: modelData.type
                }
            }
        }

        // --- Current speeds ---
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Text {
                text: i18n("Current speed")
                color: Kirigami.Theme.textColor
                opacity: 0.7
                font: Kirigami.Theme.smallFont
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    RowLayout {
                        spacing: Math.round(Kirigami.Units.smallSpacing / 2)

                        Text {
                            text: "↓"
                            color: popup.downloadArrowColor
                            font.family: Kirigami.Theme.defaultFont.family
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize
                            font.weight: Font.Bold
                        }
                        Text {
                            text: i18n("Download")
                            color: Kirigami.Theme.textColor
                            opacity: 0.7
                            font: Kirigami.Theme.smallFont
                        }
                    }
                    Text {
                        text: popup.downloadNowText
                        color: popup.downloadValueColor
                        font.family: Kirigami.Theme.defaultFont.family
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize
                        font.weight: Font.DemiBold
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    RowLayout {
                        spacing: Math.round(Kirigami.Units.smallSpacing / 2)

                        Text {
                            text: "↑"
                            color: popup.uploadArrowColor
                            font.family: Kirigami.Theme.defaultFont.family
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize
                            font.weight: Font.Bold
                        }
                        Text {
                            text: i18n("Upload")
                            color: Kirigami.Theme.textColor
                            opacity: 0.7
                            font: Kirigami.Theme.smallFont
                        }
                    }
                    Text {
                        text: popup.uploadNowText
                        color: popup.uploadValueColor
                        font.family: Kirigami.Theme.defaultFont.family
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize
                        font.weight: Font.DemiBold
                    }
                }
            }
        }

        // --- Speed history graph ---
        // Absorbs any extra height the popup container grants beyond the
        // implicit height, so no dead space collects below the footer button.
        ColumnLayout {
            visible: popup.graphSectionVisible
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Kirigami.Units.smallSpacing

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Text {
                    text: i18n("Speed history (last minute)")
                    color: Kirigami.Theme.textColor
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                }
                Item {
                    Layout.fillWidth: true
                }
                Text {
                    text: popup.peakText
                    color: Kirigami.Theme.textColor
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                    elide: Text.ElideRight
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: popup.graphHeight
                color: Kirigami.Theme.alternateBackgroundColor
                radius: Kirigami.Units.smallSpacing

                Canvas {
                    id: chartCanvas
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.smallSpacing

                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()

                    onPaint: {
                        const ctx = getContext("2d");
                        const w = width;
                        const h = height;
                        ctx.clearRect(0, 0, w, h);
                        if (w <= 2 || h <= 2) {
                            return;
                        }

                        // Horizontal guide lines.
                        ctx.strokeStyle = popup.gridColor;
                        ctx.lineWidth = 1;
                        for (let g = 0; g <= 2; ++g) {
                            const gy = Math.round((h - 1) * g / 2) + 0.5;
                            ctx.beginPath();
                            ctx.moveTo(0, gy);
                            ctx.lineTo(w, gy);
                            ctx.stroke();
                        }

                        const points = popup.history || [];
                        if (points.length === 0) {
                            return;
                        }
                        const capacity = Math.max(2, popup.historyCapacity);
                        const start = Math.max(0, points.length - capacity);
                        const count = points.length - start;
                        const scaleMax = popup.peakRate > 0 ? popup.peakRate : 1;

                        function xFor(i) {
                            return w * (i + (capacity - count)) / (capacity - 1);
                        }
                        function yFor(value) {
                            const normalized = Math.max(0, value) / scaleMax;
                            return Math.max(0.5, Math.min(h - 0.5, h - normalized * h));
                        }
                        function drawSeries(key, strokeColor, fillColor) {
                            const pts = [];
                            for (let i = 0; i < count; ++i) {
                                const point = points[start + i];
                                let value = Number(point && point[key]);
                                if (!isFinite(value) || value < 0) {
                                    value = 0;
                                }
                                pts.push({
                                    x: xFor(i),
                                    y: yFor(value)
                                });
                            }
                            if (pts.length === 1) {
                                ctx.fillStyle = strokeColor;
                                ctx.beginPath();
                                ctx.arc(pts[0].x, pts[0].y, 2, 0, Math.PI * 2);
                                ctx.fill();
                                return;
                            }
                            ctx.beginPath();
                            ctx.moveTo(pts[0].x, pts[0].y);
                            for (let i = 1; i < pts.length; ++i) {
                                ctx.lineTo(pts[i].x, pts[i].y);
                            }
                            ctx.strokeStyle = strokeColor;
                            ctx.lineWidth = 1.75;
                            ctx.lineJoin = "round";
                            ctx.lineCap = "round";
                            ctx.stroke();

                            ctx.lineTo(pts[pts.length - 1].x, h);
                            ctx.lineTo(pts[0].x, h);
                            ctx.closePath();
                            ctx.fillStyle = fillColor;
                            ctx.fill();
                        }

                        drawSeries("down", popup.downloadLineColor, popup.downloadFillColor);
                        drawSeries("up", popup.uploadLineColor, popup.uploadFillColor);
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignLeft
                spacing: Kirigami.Units.smallSpacing

                Rectangle {
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: 2
                    radius: 1
                    color: popup.downloadLineColor
                }
                Text {
                    text: i18n("Download")
                    color: Kirigami.Theme.textColor
                    opacity: 0.8
                    font: Kirigami.Theme.smallFont
                }
                Item {
                    implicitWidth: Kirigami.Units.smallSpacing
                }
                Rectangle {
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: 2
                    radius: 1
                    color: popup.uploadLineColor
                }
                Text {
                    text: i18n("Upload")
                    color: Kirigami.Theme.textColor
                    opacity: 0.8
                    font: Kirigami.Theme.smallFont
                }
            }
        }

        // --- Session totals ---
        ColumnLayout {
            visible: popup.sessionSectionVisible
            Layout.fillWidth: true
            spacing: Math.round(Kirigami.Units.smallSpacing / 2)

            Text {
                text: i18n("This session")
                color: Kirigami.Theme.textColor
                opacity: 0.7
                font: Kirigami.Theme.smallFont
                Layout.bottomMargin: Math.round(Kirigami.Units.smallSpacing / 2)
            }
            DetailRow {
                labelText: i18n("Downloaded")
                valueText: popup.sessionDownloadedText
            }
            DetailRow {
                labelText: i18n("Uploaded")
                valueText: popup.sessionUploadedText
            }
            DetailRow {
                labelText: i18n("Total")
                valueText: popup.sessionTotalText
                emphasize: true
            }
        }

        // --- Footer ---
        RowLayout {
            visible: popup.systemMonitorAvailable
            Layout.fillWidth: true

            Item {
                Layout.fillWidth: true
            }
            QQC2.Button {
                text: i18n("Open System Monitor")
                icon.name: "utilities-system-monitor"
                onClicked: popup.openSystemMonitorRequested()
            }
        }
    }
}
