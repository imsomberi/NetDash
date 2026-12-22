.pragma library

/*
    SPDX-FileCopyrightText: 2026 NetDash contributors
    SPDX-License-Identifier: GPL-2.0-or-later

    Pure logic for NetDash: /proc parsing, interface selection, rate math and
    unit formatting. Kept free of QML imports so it can be unit-tested with Node.
*/

// Weight of a fresh sample in the exponential moving average (0..1).
var SMOOTHING = 0.65;

// Samples closer together than this (in seconds) are treated as duplicates.
var MIN_INTERVAL_SECONDS = 0.05;

var NBSP = "\u00A0";

// ---------------------------------------------------------------------------
// Parsing
// ---------------------------------------------------------------------------

/*
    Parses the combined output of `cat /proc/net/dev /proc/net/route`.

    Returns:
        {
            interfaces: { name: { rx: Number, tx: Number }, ... },
            defaultInterface: String   // "" when there is no IPv4 default route
        }
*/
function parseSample(text) {
    var result = { interfaces: {}, defaultInterface: "" };
    if (typeof text !== "string" || text.length === 0) {
        return result;
    }

    var bestMetric = Infinity;
    var lines = text.split("\n");
    for (var i = 0; i < lines.length; ++i) {
        var line = lines[i];
        if (line.length === 0) {
            continue;
        }

        var colon = line.indexOf(":");
        if (colon > 0) {
            // /proc/net/dev row: "  name: rx_bytes rx_packets ... tx_bytes ..."
            var name = line.slice(0, colon).trim();
            if (name.length === 0 || /\s/.test(name)) {
                continue;
            }
            var fields = line.slice(colon + 1).trim().split(/\s+/);
            if (fields.length < 9) {
                continue;
            }
            var rx = Number(fields[0]);
            var tx = Number(fields[8]);
            if (!isFinite(rx) || !isFinite(tx) || rx < 0 || tx < 0) {
                continue;
            }
            result.interfaces[name] = { rx: rx, tx: tx };
        } else {
            // /proc/net/route row: "Iface Destination Gateway Flags RefCnt Use Metric ..."
            var cols = line.trim().split(/\s+/);
            if (cols.length < 8 || cols[1] !== "00000000") {
                continue;
            }
            if (!/^[0-9A-Fa-f]{8}$/.test(cols[1]) || cols[0] === "Iface") {
                continue;
            }
            var metric = Number(cols[6]);
            if (!isFinite(metric)) {
                metric = 0;
            }
            if (metric < bestMetric) {
                bestMetric = metric;
                result.defaultInterface = cols[0];
            }
        }
    }
    return result;
}

// ---------------------------------------------------------------------------
// Interface details
// ---------------------------------------------------------------------------

/*
    Interface names are used in a shell command and a sysfs path, so only
    accept the safe characters real Linux interface names use.
*/
function sanitizeInterfaceName(name) {
    if (typeof name !== "string") {
        return "";
    }
    var trimmed = name.trim();
    return /^[A-Za-z0-9_.:-]+$/.test(trimmed) ? trimmed : "";
}

/*
    Parses the marker lines produced by the details command:
        state=up
        mac=74:19:f8:17:52:ba
        addr=3: wlan0    inet 192.168.1.110/24 brd ...
*/
function parseInterfaceDetails(text) {
    var result = { state: "", mac: "", ipv4: "" };
    if (typeof text !== "string" || text.length === 0) {
        return result;
    }
    var lines = text.split("\n");
    for (var i = 0; i < lines.length; ++i) {
        var line = lines[i].replace(/\r$/, "").trim();
        if (line.indexOf("state=") === 0) {
            result.state = line.slice(6).trim().toLowerCase();
        } else if (line.indexOf("mac=") === 0) {
            result.mac = line.slice(4).trim().toLowerCase();
        } else if (line.indexOf("addr=") === 0) {
            var match = line.match(/\binet\s+([0-9.]+)\/([0-9]{1,2})\b/);
            if (match && result.ipv4 === "") {
                result.ipv4 = match[1] + "/" + match[2];
            }
        }
    }
    return result;
}

// Connection types that mean a VPN/tunnel interface is up.
var VPN_CONNECTION_TYPES = {
    vpn: true,
    wireguard: true,
    tun: true,
    tap: true
};

/*
    Splits one terse (-t) nmcli line on unescaped colons. nmcli escapes
    colons inside fields as "\:".
*/
function splitNmcliTerse(line) {
    var fields = [];
    var current = "";
    for (var i = 0; i < line.length; ++i) {
        var ch = line.charAt(i);
        if (ch === "\\" && i + 1 < line.length) {
            current += line.charAt(++i);
        } else if (ch === ":") {
            fields.push(current);
            current = "";
        } else {
            current += ch;
        }
    }
    fields.push(current);
    return fields;
}

/*
    Parses the "vpn=" section of the details command output (nmcli terse
    active connections: NAME:TYPE:DEVICE). Only active VPN-like connections
    are returned: [{ name, type, device }].
*/
function parseVpnConnections(text) {
    var result = [];
    if (typeof text !== "string" || text.length === 0) {
        return result;
    }
    var inVpn = false;
    var seen = {};
    var lines = text.split("\n");
    for (var i = 0; i < lines.length; ++i) {
        var line = lines[i].replace(/\r$/, "").trim();
        if (line.indexOf("vpn=") === 0) {
            inVpn = true;
            line = line.slice(4).trim();
            if (line.length === 0) {
                continue;
            }
        } else if (!inVpn) {
            continue;
        }
        if (line.length === 0) {
            continue;
        }
        var fields = splitNmcliTerse(line);
        var name = (fields[0] || "").trim();
        var type = (fields[1] || "").trim().toLowerCase();
        var device = (fields[2] || "").trim();
        if (name.length === 0 || !VPN_CONNECTION_TYPES[type]) {
            continue;
        }
        if (device === "--") {
            device = "";
        }
        if (device.length === 0) {
            device = name;
        }
        var key = name + "\n" + device + "\n" + type;
        if (seen[key]) {
            continue;
        }
        seen[key] = true;
        result.push({ name: name, type: type, device: device });
    }
    return result;
}

// ---------------------------------------------------------------------------
// VPN exit country (flag)
// ---------------------------------------------------------------------------

/*
    Parses a GeoIP JSON reply (ipwho.is by default: {success, country,
    country_code, ip}; ip-api/ipapi.co spellings are tolerated too).
    Returns { name, code, ip } with code normalised to upper-case ISO-3166
    alpha-2, or empty fields when the reply is unusable.
*/
function parseGeoInfo(text) {
    var result = { name: "", code: "", ip: "" };
    if (typeof text !== "string" || text.length === 0) {
        return result;
    }
    var data;
    try {
        data = JSON.parse(text);
    } catch (e) {
        return result;
    }
    if (!data || data.success === false || data.status === "fail") {
        return result;
    }
    var code = String(data.country_code || data.countryCode || "")
        .trim().toUpperCase();
    if (!/^[A-Z]{2}$/.test(code)) {
        return result;
    }
    result.code = code;
    result.name = String(data.country || data.country_name || "").trim();
    result.ip = String(data.ip || data.query || "").trim();
    return result;
}

/*
    Two-letter country code -> flag emoji via regional indicator symbols
    (e.g. "NL" -> 🇳🇱). Returns "" for anything that is not [A-Z]{2}.
*/
function countryFlag(code) {
    if (typeof code !== "string") {
        return "";
    }
    var clean = code.trim().toUpperCase();
    if (!/^[A-Z]{2}$/.test(clean)) {
        return "";
    }
    var base = 0x1F1E6; // Regional Indicator Symbol Letter A
    return String.fromCodePoint(
        base + (clean.charCodeAt(0) - 65),
        base + (clean.charCodeAt(1) - 65));
}

// ---------------------------------------------------------------------------
// Session usage
// ---------------------------------------------------------------------------

function emptySessionUsage() {
    return { received: 0, sent: 0, counters: {} };
}

/*
    Accumulates bytes transferred since this widget session started.

    Keeps the last counter values per interface so an interface switch (or a
    counter reset) never loses or double-counts already accumulated totals.
*/
function updateSessionUsage(state, iface, rx, tx) {
    var base = (state && state.counters) ? state : emptySessionUsage();
    var received = Number(base.received) || 0;
    var sent = Number(base.sent) || 0;
    var counters = {};
    for (var name in base.counters) {
        if (Object.prototype.hasOwnProperty.call(base.counters, name)) {
            counters[name] = base.counters[name];
        }
    }
    if (typeof iface !== "string" || iface.length === 0
        || !isFinite(rx) || !isFinite(tx) || rx < 0 || tx < 0) {
        return { received: received, sent: sent, counters: counters };
    }
    var prev = counters[iface];
    if (prev) {
        if (rx >= prev.rx) {
            received += rx - prev.rx;
        }
        if (tx >= prev.tx) {
            sent += tx - prev.tx;
        }
    }
    counters[iface] = { rx: rx, tx: tx };
    return { received: received, sent: sent, counters: counters };
}

// ---------------------------------------------------------------------------
// Speed history (for the popup graph)
// ---------------------------------------------------------------------------

function appendHistory(history, point, maxPoints) {
    var limit = (typeof maxPoints === "number" && isFinite(maxPoints) && maxPoints > 0)
        ? Math.floor(maxPoints)
        : 60;
    var next = Array.isArray(history) ? history.slice() : [];
    if (point && typeof point === "object") {
        next.push(point);
    }
    if (next.length > limit) {
        next = next.slice(next.length - limit);
    }
    return next;
}

function historyPeak(history) {
    var peak = 0;
    if (!Array.isArray(history)) {
        return peak;
    }
    for (var i = 0; i < history.length; ++i) {
        var p = history[i];
        if (!p) {
            continue;
        }
        var down = Number(p.down);
        var up = Number(p.up);
        if (isFinite(down) && down > peak) {
            peak = down;
        }
        if (isFinite(up) && up > peak) {
            peak = up;
        }
    }
    return peak;
}

// ---------------------------------------------------------------------------
// Interface selection
// ---------------------------------------------------------------------------

function isAuto(configured) {
    var wanted = (configured || "auto").trim();
    return wanted === "" || wanted.toLowerCase() === "auto";
}

/*
    Returns the interface name to read counters from, or "" if none applies.
    Explicit names are returned verbatim (even when absent, so the UI can explain).
*/
function pickInterface(sample, configured) {
    var interfaces = (sample && sample.interfaces) || {};
    if (!isAuto(configured)) {
        return (configured || "").trim();
    }

    var preferred = sample && sample.defaultInterface;
    if (preferred && interfaces[preferred]) {
        return preferred;
    }

    var busiest = "";
    var busiestTotal = -1;
    var fallback = "";
    for (var name in interfaces) {
        if (!Object.prototype.hasOwnProperty.call(interfaces, name) || name === "lo") {
            continue;
        }
        if (fallback === "") {
            fallback = name;
        }
        var total = interfaces[name].rx + interfaces[name].tx;
        if (total > busiestTotal) {
            busiestTotal = total;
            busiest = name;
        }
    }
    return busiest !== "" ? busiest : fallback;
}

// ---------------------------------------------------------------------------
// Rate calculation
// ---------------------------------------------------------------------------

function emptyRateState() {
    return { time: 0, rx: 0, tx: 0, down: 0, up: 0, initialized: false };
}

/*
    Advances the rate state by one counter sample.

    state:    previous state as returned by this function (or emptyRateState())
    rx, tx:   cumulative byte counters of the active interface
    nowMs:    wall-clock time of the sample in milliseconds
    smoothing: EMA weight of the new sample (0..1)
*/
function updateRates(state, rx, tx, nowMs, smoothing) {
    var prev = state || emptyRateState();
    var alpha = typeof smoothing === "number" && isFinite(smoothing)
        ? Math.max(0, Math.min(1, smoothing))
        : SMOOTHING;

    if (!prev.time) {
        return { time: nowMs, rx: rx, tx: tx, down: 0, up: 0, initialized: false };
    }

    var dt = (nowMs - prev.time) / 1000;
    if (!(dt > MIN_INTERVAL_SECONDS)) {
        // Duplicate or out-of-order emission: keep the previous state untouched.
        return prev;
    }

    if (rx < prev.rx || tx < prev.tx) {
        // Counters went backwards (interface reset/replugged): restart baseline.
        return { time: nowMs, rx: rx, tx: tx, down: 0, up: 0, initialized: false };
    }

    var rawDown = (rx - prev.rx) / dt;
    var rawUp = (tx - prev.tx) / dt;
    var down = rawDown;
    var up = rawUp;
    if (prev.initialized) {
        down = alpha * rawDown + (1 - alpha) * prev.down;
        up = alpha * rawUp + (1 - alpha) * prev.up;
    }
    return { time: nowMs, rx: rx, tx: tx, down: down, up: up, initialized: true };
}

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------

function localizeNumber(value, decimals, decimalSeparator) {
    var text = value.toFixed(decimals);
    if (decimalSeparator && decimalSeparator !== ".") {
        text = text.replace(".", decimalSeparator);
    }
    return text;
}

function formatScaled(value, units, decimals, decimalSeparator) {
    var unit = 0;
    while (value >= 1000 && unit < units.length - 1) {
        value /= 1000;
        ++unit;
    }

    // The base unit is shown as a whole number, larger units with decimals.
    var places = unit === 0 ? 0 : decimals;
    var rounded = Number(value.toFixed(places));

    // 999.96 kB/s -> 1000.0 kB/s reads badly; move up one unit instead.
    if (rounded >= 1000 && unit < units.length - 1) {
        value = rounded / 1000;
        ++unit;
        places = unit === 0 ? 0 : decimals;
        rounded = Number(value.toFixed(places));
    }

    return { text: localizeNumber(rounded, places, decimalSeparator), unit: units[unit] };
}

function sanitizeRateOptions(options) {
    options = options || {};
    return {
        bits: options.bits === true,
        decimals: typeof options.decimals === "number" && isFinite(options.decimals)
            ? Math.max(0, Math.min(3, Math.round(options.decimals)))
            : 1
    };
}

/*
    Formats a byte-per-second rate.

    options: { bits: Boolean, decimals: Number (0..3) }
    Returns e.g. "0 B/s", "812 B/s", "1.5 kB/s", "12.3 MB/s", "1.0 Gbit/s".
    Invalid input returns an em dash.
*/
function formatRate(bytesPerSecond, options, decimalSeparator) {
    var opts = sanitizeRateOptions(options);
    var value = Number(bytesPerSecond);
    if (!isFinite(value) || value < 0) {
        return "\u2014";
    }
    if (opts.bits) {
        value *= 8;
    }

    var units = opts.bits
        ? ["bit/s", "kbit/s", "Mbit/s", "Gbit/s", "Tbit/s"]
        : ["B/s", "kB/s", "MB/s", "GB/s", "TB/s"];

    var scaled = formatScaled(value, units, opts.decimals, decimalSeparator);
    return scaled.text + NBSP + scaled.unit;
}

/*
    Compact single-token form for the stacked layout, where horizontal space is
    scarce (vertical panels): "0B", "512B", "1.5k", "12.3M", "1.0G".
    The unit letter is the same for bytes and bits; the tooltip carries the
    unambiguous value. Invalid input returns an em dash.
*/
function formatRateCompact(bytesPerSecond, options, decimalSeparator) {
    var opts = sanitizeRateOptions(options);
    var value = Number(bytesPerSecond);
    if (!isFinite(value) || value < 0) {
        return "\u2014";
    }
    if (opts.bits) {
        value *= 8;
    }

    var scaled = formatScaled(value, ["B", "k", "M", "G", "T"], opts.decimals, decimalSeparator);
    return scaled.text + scaled.unit;
}

/*
    Formats a byte total for tooltips, e.g. "0 B", "1.50 kB", "123.5 MB".
*/
function formatBytes(bytes, decimalSeparator) {
    var value = Number(bytes);
    if (!isFinite(value) || value < 0) {
        return "0" + NBSP + "B";
    }
    var units = ["B", "kB", "MB", "GB", "TB", "PB"];
    var unit = 0;
    while (value >= 1000 && unit < units.length - 1) {
        value /= 1000;
        ++unit;
    }
    if (unit === 0) {
        return Math.round(value) + NBSP + units[0];
    }
    var places = value >= 100 ? 1 : 2;
    var rounded = Number(value.toFixed(places));
    if (rounded >= 1000 && unit < units.length - 1) {
        return localizeNumber(1000 / 1000, 2, decimalSeparator) + NBSP + units[unit + 1];
    }
    return localizeNumber(rounded, places, decimalSeparator) + NBSP + units[unit];
}

// ---------------------------------------------------------------------------
// Colors
// ---------------------------------------------------------------------------

/*
    Returns value when it is a #RRGGBB color, otherwise fallback.
    Typed as "#RRGGBB or any fallback value" so QML can pass a QColor.
*/
function resolveColor(value, fallback) {
    if (typeof value === "string" && /^#[0-9A-Fa-f]{6}$/.test(value)) {
        return value;
    }
    return fallback;
}

// ---------------------------------------------------------------------------
// Panel scaling
// ---------------------------------------------------------------------------

/*
    Scales a base point size with the panel thickness (height of a horizontal
    panel, width of a vertical panel) relative to a reference thickness, then
    clamps it to a readable range. A non-positive thickness (desktop placement
    or not laid out yet) keeps the unscaled base size.
*/
function scaledFontSize(baseSize, panelThickness, referenceThickness, minSize, maxSize) {
    var base = Number(baseSize);
    if (!isFinite(base) || base <= 0) {
        base = 10;
    }
    var min = Number(minSize);
    if (!isFinite(min) || min <= 0) {
        min = 6;
    }
    var max = Number(maxSize);
    if (!isFinite(max) || max < min) {
        max = 72;
    }
    var result = base;
    var thickness = Number(panelThickness);
    var reference = Number(referenceThickness);
    if (isFinite(thickness) && thickness > 0 && isFinite(reference) && reference > 0) {
        result = base * thickness / reference;
    }
    return Math.max(min, Math.min(max, result));
}
