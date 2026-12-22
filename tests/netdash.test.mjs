/*
    SPDX-FileCopyrightText: 2026 NetDash contributors
    SPDX-License-Identifier: GPL-2.0-or-later

    Unit tests for package/contents/code/netdash.js.
    Run with: node --test tests/
*/

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const source = readFileSync(
    new URL("../package/contents/code/netdash.js", import.meta.url),
    "utf8",
);
// The .pragma library directive is QML-only; strip it and evaluate the module in
// this realm so returned objects share prototypes with the test assertions.
const NetDash = new Function(
    source.replace(/^\s*\.pragma\s+library\s*$/m, "") +
        "\nreturn { SMOOTHING, MIN_INTERVAL_SECONDS, NBSP, parseSample," +
        " sanitizeInterfaceName, parseInterfaceDetails, parseVpnConnections, splitNmcliTerse," +
        " parseGeoInfo, countryFlag," +
        " emptySessionUsage, updateSessionUsage," +
        " appendHistory, historyPeak, pickInterface," +
        " emptyRateState, updateRates, formatRate, formatRateCompact, formatBytes, resolveColor," +
        " scaledFontSize };",
)();

const NBSP = "\u00A0";

// Realistic combined output of `cat /proc/net/dev /proc/net/route`.
const SAMPLE = `Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo: 2300513    5975    0    0    0     0          0         0  2300513    5975    0    0    0     0       0          0
enp2s0:       0       0    0    0    0     0          0         0        0       0    0    0    0     0       0          0
  wlan0: 1234567890  900000    0    0    0     0          0         0  456789012  500000    0    0    0     0       0          0
docker0: 100        2    0    0    0     0          0         0      200        3    0    0    0     0       0          0
Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT
enp2s0\t00000000\t0101A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0
wlan0\t00000000\t0101A8C0\t0003\t0\t0\t600\t00000000\t0\t0\t0
wlan0\t0001A8C0\t00000000\t0001\t0\t0\t600\t00FFFFFF\t0\t0\t0
`;

// ---------------------------------------------------------------------------
// parseSample
// ---------------------------------------------------------------------------

test("parseSample reads interface counters and the lowest-metric default route", () => {
    const sample = NetDash.parseSample(SAMPLE);
    assert.deepEqual(Object.keys(sample.interfaces).sort(), ["docker0", "enp2s0", "lo", "wlan0"]);
    assert.deepEqual(sample.interfaces.wlan0, { rx: 1234567890, tx: 456789012 });
    assert.deepEqual(sample.interfaces.enp2s0, { rx: 0, tx: 0 });
    assert.equal(sample.defaultInterface, "enp2s0", "metric 100 beats metric 600");
});

test("parseSample ignores route rows that are not default routes", () => {
    const sample = NetDash.parseSample(`wlan0: 10 1 0 0 0 0 0 0 20 1 0 0 0 0 0 0
Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT
wlan0\t0001A8C0\t00000000\t0001\t0\t0\t0\t00FFFFFF\t0\t0\t0
`);
    assert.equal(sample.defaultInterface, "");
});

test("parseSample handles empty, missing and malformed input", () => {
    assert.deepEqual(NetDash.parseSample(""), { interfaces: {}, defaultInterface: "" });
    assert.deepEqual(NetDash.parseSample(undefined), { interfaces: {}, defaultInterface: "" });
    assert.deepEqual(NetDash.parseSample("not a proc file\nat all"), { interfaces: {}, defaultInterface: "" });

    const malformed = `  bad name: 1 2 3 4 5 6 7 8 9
short: 1 2 3
neg: -5 1 0 0 0 0 0 0 10 1 0 0 0 0 0 0
ok: 100 1 0 0 0 0 0 0 200 2 0 0 0 0 0 0
`;
    const sample = NetDash.parseSample(malformed);
    assert.deepEqual(Object.keys(sample.interfaces), ["ok"]);
    assert.deepEqual(sample.interfaces.ok, { rx: 100, tx: 200 });
});

test("parseSample accepts interface names with dots and hyphens", () => {
    const sample = NetDash.parseSample(`br-1a2b.3c: 7 1 0 0 0 0 0 0 9 1 0 0 0 0 0 0`);
    assert.deepEqual(sample.interfaces["br-1a2b.3c"], { rx: 7, tx: 9 });
});

// ---------------------------------------------------------------------------
// pickInterface
// ---------------------------------------------------------------------------

test("pickInterface honours an explicit interface even when absent", () => {
    const sample = NetDash.parseSample(SAMPLE);
    assert.equal(NetDash.pickInterface(sample, "docker0"), "docker0");
    assert.equal(NetDash.pickInterface(sample, "wg0"), "wg0");
    assert.equal(NetDash.pickInterface(sample, "  wlan0 "), "wlan0");
});

test("pickInterface auto uses the default-route interface when present", () => {
    const sample = NetDash.parseSample(SAMPLE);
    assert.equal(NetDash.pickInterface(sample, "auto"), "enp2s0");
    assert.equal(NetDash.pickInterface(sample, ""), "enp2s0");
    assert.equal(NetDash.pickInterface(sample, "AUTO"), "enp2s0");
    assert.equal(NetDash.pickInterface(sample, undefined), "enp2s0");
});

test("pickInterface auto falls back to the busiest non-loopback interface", () => {
    const sample = NetDash.parseSample(`lo: 900 1 0 0 0 0 0 0 900 1 0 0 0 0 0 0
eth0: 100 1 0 0 0 0 0 0 100 1 0 0 0 0 0 0
eth1: 500 1 0 0 0 0 0 0 700 1 0 0 0 0 0 0
`);
    assert.equal(NetDash.pickInterface(sample, "auto"), "eth1");
});

test("pickInterface auto ignores a default route that has no counters", () => {
    const sample = { interfaces: { eth0: { rx: 1, tx: 1 } }, defaultInterface: "ppp0" };
    assert.equal(NetDash.pickInterface(sample, "auto"), "eth0");
});

test("pickInterface never selects loopback in auto mode", () => {
    assert.equal(NetDash.pickInterface({ interfaces: { lo: { rx: 5, tx: 5 } }, defaultInterface: "" }, "auto"), "");
    assert.equal(NetDash.pickInterface({ interfaces: {}, defaultInterface: "" }, "auto"), "");
    assert.equal(NetDash.pickInterface(null, "auto"), "");
});

// ---------------------------------------------------------------------------
// updateRates
// ---------------------------------------------------------------------------

test("updateRates establishes a baseline on the first sample", () => {
    const state = NetDash.updateRates(NetDash.emptyRateState(), 1000, 500, 10000, NetDash.SMOOTHING);
    assert.equal(state.down, 0);
    assert.equal(state.up, 0);
    assert.equal(state.time, 10000);
    assert.equal(state.rx, 1000);
    assert.equal(state.tx, 500);
    assert.equal(state.initialized, false);
});

test("updateRates reports raw rates on the first valid interval, then smooths", () => {
    let state = NetDash.updateRates(NetDash.emptyRateState(), 1000, 500, 10000, 0.5);
    // +2000 bytes rx, +1000 bytes tx over 1 second
    state = NetDash.updateRates(state, 3000, 1500, 11000, 0.5);
    assert.equal(state.down, 2000);
    assert.equal(state.up, 1000);
    assert.equal(state.initialized, true);

    // +4000 bytes over 1 second -> 0.5 * 4000 + 0.5 * 2000 = 3000
    state = NetDash.updateRates(state, 7000, 1500, 12000, 0.5);
    assert.equal(state.down, 3000);
    assert.equal(state.up, 500);
});

test("updateRates uses real elapsed time, not the nominal poll interval", () => {
    let state = NetDash.updateRates(NetDash.emptyRateState(), 0, 0, 0 + 1, 1);
    state = NetDash.updateRates(state, 950, 0, 951, 1);
    assert.equal(state.down, 1000, "950 bytes over 0.95 s");
});

test("updateRates ignores duplicate samples closer than 50 ms", () => {
    let state = NetDash.updateRates(NetDash.emptyRateState(), 100, 100, 5000, 0.65);
    state = NetDash.updateRates(state, 200, 200, 6000, 0.65);
    const before = { ...state };
    const duplicate = NetDash.updateRates(state, 200, 200, 6000, 0.65);
    assert.equal(duplicate, state, "same state object is returned");
    assert.deepEqual(duplicate, before);
});

test("updateRates restarts the baseline when counters go backwards", () => {
    let state = NetDash.updateRates(NetDash.emptyRateState(), 5000, 5000, 1000, 0.65);
    state = NetDash.updateRates(state, 6000, 5500, 2000, 0.65);
    const reset = NetDash.updateRates(state, 10, 20, 3000, 0.65);
    assert.equal(reset.down, 0);
    assert.equal(reset.up, 0);
    assert.equal(reset.initialized, false);
    assert.equal(reset.rx, 10);

    // First tick after the reset is raw again (no EMA lag from stale values).
    const next = NetDash.updateRates(reset, 310, 20, 4000, 0.65);
    assert.equal(next.down, 300);
    assert.equal(next.up, 0);
});

test("updateRates handles a zero second jump and clamps smoothing", () => {
    let state = NetDash.updateRates(NetDash.emptyRateState(), 0, 0, 1000, 0.65);
    state = NetDash.updateRates(state, 1000, 0, 2000, 5); // clamped to 1
    assert.equal(state.down, 1000);
    const steady = NetDash.updateRates(state, 2000, 0, 3000, -3); // clamped to 0
    assert.equal(steady.down, 1000, "alpha 0 keeps the previous value");
});

// ---------------------------------------------------------------------------
// formatRate
// ---------------------------------------------------------------------------

test("formatRate formats byte rates across units", () => {
    const opts = { bits: false, decimals: 1 };
    assert.equal(NetDash.formatRate(0, opts), `0${NBSP}B/s`);
    assert.equal(NetDash.formatRate(0.4, opts), `0${NBSP}B/s`);
    assert.equal(NetDash.formatRate(512, opts), `512${NBSP}B/s`);
    assert.equal(NetDash.formatRate(1500, opts), `1.5${NBSP}kB/s`);
    assert.equal(NetDash.formatRate(1234567, opts), `1.2${NBSP}MB/s`);
    assert.equal(NetDash.formatRate(2500000000, opts), `2.5${NBSP}GB/s`);
    assert.equal(NetDash.formatRate(5e12, { decimals: 2 }), `5.00${NBSP}TB/s`);
});

test("formatRate promotes the unit when rounding reaches 1000", () => {
    assert.equal(NetDash.formatRate(999.6, { decimals: 1 }), `1.0${NBSP}kB/s`);
    assert.equal(NetDash.formatRate(999960, { decimals: 1 }), `1.0${NBSP}MB/s`);
    assert.equal(NetDash.formatRate(999960, { decimals: 0 }), `1${NBSP}MB/s`);
});

test("formatRate supports bit units", () => {
    const bits = { bits: true, decimals: 1 };
    assert.equal(NetDash.formatRate(0, bits), `0${NBSP}bit/s`);
    assert.equal(NetDash.formatRate(500, bits), `4.0${NBSP}kbit/s`);
    assert.equal(NetDash.formatRate(125000, bits), `1.0${NBSP}Mbit/s`);
    assert.equal(NetDash.formatRate(125000000, bits), `1.0${NBSP}Gbit/s`);
});

test("formatRate honours decimals, locale separators and defaults", () => {
    assert.equal(NetDash.formatRate(1500, { decimals: 0 }), `2${NBSP}kB/s`);
    assert.equal(NetDash.formatRate(1540, { decimals: 2 }), `1.54${NBSP}kB/s`);
    assert.equal(NetDash.formatRate(1540, { decimals: 3 }), `1.540${NBSP}kB/s`);
    assert.equal(NetDash.formatRate(1540, { decimals: 9 }), `1.540${NBSP}kB/s`, "clamped to 3");
    assert.equal(NetDash.formatRate(1540, {}), `1.5${NBSP}kB/s`, "default decimals = 1");
    assert.equal(NetDash.formatRate(1540, { decimals: 2 }, ","), `1,54${NBSP}kB/s`);
    assert.equal(NetDash.formatRate(1540, undefined, "."), `1.5${NBSP}kB/s`);
});

test("formatRate returns an em dash for invalid input", () => {
    assert.equal(NetDash.formatRate(-1, {}), "\u2014");
    assert.equal(NetDash.formatRate(NaN, {}), "\u2014");
    assert.equal(NetDash.formatRate(Infinity, {}), "\u2014");
    assert.equal(NetDash.formatRate("abc", {}), "\u2014");
});

// ---------------------------------------------------------------------------
// formatRateCompact
// ---------------------------------------------------------------------------

test("formatRateCompact produces single-token values for the stacked layout", () => {
    const opts = { bits: false, decimals: 1 };
    assert.equal(NetDash.formatRateCompact(0, opts), "0B");
    assert.equal(NetDash.formatRateCompact(512, opts), "512B");
    assert.equal(NetDash.formatRateCompact(1500, opts), "1.5k");
    assert.equal(NetDash.formatRateCompact(12300000, opts), "12.3M");
    assert.equal(NetDash.formatRateCompact(1500, { decimals: 0 }), "2k");
    assert.equal(NetDash.formatRateCompact(1500, { decimals: 2 }, ","), "1,50k");
    assert.equal(NetDash.formatRateCompact(125000, { bits: true, decimals: 1 }), "1.0M");
    assert.equal(NetDash.formatRateCompact(999960, opts), "1.0M");
    assert.equal(NetDash.formatRateCompact(-1, opts), "\u2014");
});

// ---------------------------------------------------------------------------
// formatBytes
// ---------------------------------------------------------------------------

test("formatBytes formats totals for tooltips", () => {
    assert.equal(NetDash.formatBytes(0), `0${NBSP}B`);
    assert.equal(NetDash.formatBytes(999.4), `999${NBSP}B`);
    assert.equal(NetDash.formatBytes(1500), `1.50${NBSP}kB`);
    assert.equal(NetDash.formatBytes(12345678), `12.35${NBSP}MB`);
    assert.equal(NetDash.formatBytes(123456789), `123.5${NBSP}MB`);
    assert.equal(NetDash.formatBytes(1500, ","), `1,50${NBSP}kB`);
    assert.equal(NetDash.formatBytes(-5), `0${NBSP}B`);
    assert.equal(NetDash.formatBytes(NaN), `0${NBSP}B`);
});

test("formatBytes promotes the unit when rounding reaches 1000", () => {
    assert.equal(NetDash.formatBytes(999999), `1.00${NBSP}MB`);
});

// ---------------------------------------------------------------------------
// parseInterfaceDetails / sanitizeInterfaceName
// ---------------------------------------------------------------------------

test("parseInterfaceDetails reads state, MAC and IPv4 from the command output", () => {
    const text = "state=up\nmac=74:19:F8:17:52:BA\naddr=3: wlan0    inet 192.168.1.110/24 brd 192.168.1.255 scope global dynamic wlan0\n";
    assert.deepEqual(NetDash.parseInterfaceDetails(text), {
        state: "up",
        mac: "74:19:f8:17:52:ba",
        ipv4: "192.168.1.110/24",
    });
});

test("parseInterfaceDetails handles missing and malformed values", () => {
    assert.deepEqual(NetDash.parseInterfaceDetails(""), { state: "", mac: "", ipv4: "" });
    assert.deepEqual(NetDash.parseInterfaceDetails(undefined), { state: "", mac: "", ipv4: "" });
    assert.deepEqual(NetDash.parseInterfaceDetails("garbage\naddr=no address here"), {
        state: "",
        mac: "",
        ipv4: "",
    });
    // First IPv4 wins if the command printed several addresses.
    const multi = "addr= inet 10.0.0.2/8\naddr= inet 192.168.1.2/24\n";
    assert.equal(NetDash.parseInterfaceDetails(multi).ipv4, "10.0.0.2/8");
});

test("sanitizeInterfaceName accepts real names and rejects shell/path injection", () => {
    assert.equal(NetDash.sanitizeInterfaceName("wlan0"), "wlan0");
    assert.equal(NetDash.sanitizeInterfaceName("  eth0.100 "), "eth0.100");
    assert.equal(NetDash.sanitizeInterfaceName("br-1a2b_3c:1"), "br-1a2b_3c:1");
    assert.equal(NetDash.sanitizeInterfaceName(""), "");
    assert.equal(NetDash.sanitizeInterfaceName(null), "");
    assert.equal(NetDash.sanitizeInterfaceName("wlan0; rm -rf /"), "");
    assert.equal(NetDash.sanitizeInterfaceName("../../etc/passwd"), "");
    assert.equal(NetDash.sanitizeInterfaceName("wlan 0"), "");
});

test("splitNmcliTerse splits on unescaped colons", () => {
    assert.deepEqual(NetDash.splitNmcliTerse("wlan0:802-11-wireless:wlan0"), ["wlan0", "802-11-wireless", "wlan0"]);
    assert.deepEqual(NetDash.splitNmcliTerse("My\\: VPN:vpn:tun0"), ["My: VPN", "vpn", "tun0"]);
    assert.deepEqual(NetDash.splitNmcliTerse("single"), ["single"]);
});

test("parseVpnConnections reports only active VPN-like connections", () => {
    const output = [
        "state=up",
        "mac=74:19:f8:17:52:ba",
        "addr=3: wlan0    inet 192.168.1.110/24 brd 192.168.1.255 scope global dynamic wlan0",
        "vpn=",
        "FIBRELY:802-11-wireless:wlan0",
        "2316F_lux_wg:wireguard:2316F_lux_wg",
        "lo:loopback:lo",
        "AMS:vpn:tun0",
        "",
    ].join("\n");
    assert.deepEqual(NetDash.parseVpnConnections(output), [
        { name: "2316F_lux_wg", type: "wireguard", device: "2316F_lux_wg" },
        { name: "AMS", type: "vpn", device: "tun0" },
    ]);
});

test("parseVpnConnections handles escaped names, missing device, dedupe and no section", () => {
    assert.deepEqual(NetDash.parseVpnConnections(""), []);
    assert.deepEqual(NetDash.parseVpnConnections("wlan0:802-11-wireless:wlan0"), []);
    const output = [
        "vpn=",
        "Work\\: Corp:vpn:tun1",
        "Work\\: Corp:vpn:tun1",
        "tailscale0:wireguard:--",
        "odd:vpn",
    ].join("\n");
    assert.deepEqual(NetDash.parseVpnConnections(output), [
        { name: "Work: Corp", type: "vpn", device: "tun1" },
        { name: "tailscale0", type: "wireguard", device: "tailscale0" },
        { name: "odd", type: "vpn", device: "odd" },
    ]);
});

// ---------------------------------------------------------------------------
// Session usage
// ---------------------------------------------------------------------------

test("updateSessionUsage establishes a baseline without counting existing totals", () => {
    const state = NetDash.updateSessionUsage(NetDash.emptySessionUsage(), "wlan0", 1000, 500);
    assert.equal(state.received, 0);
    assert.equal(state.sent, 0);
    assert.deepEqual(state.counters.wlan0, { rx: 1000, tx: 500 });
});

test("updateSessionUsage accumulates deltas across samples", () => {
    let state = NetDash.updateSessionUsage(NetDash.emptySessionUsage(), "wlan0", 1000, 500);
    state = NetDash.updateSessionUsage(state, "wlan0", 1600, 700);
    state = NetDash.updateSessionUsage(state, "wlan0", 2000, 900);
    assert.equal(state.received, 1000);
    assert.equal(state.sent, 400);
});

test("updateSessionUsage keeps totals on counter reset and interface switch", () => {
    let state = NetDash.updateSessionUsage(NetDash.emptySessionUsage(), "wlan0", 1000, 500);
    state = NetDash.updateSessionUsage(state, "wlan0", 1500, 800);
    assert.equal(state.received, 500);
    assert.equal(state.sent, 300);

    // Counters went backwards (interface restarted): keep accumulated, rebaseline.
    state = NetDash.updateSessionUsage(state, "wlan0", 100, 50);
    assert.equal(state.received, 500);
    assert.equal(state.sent, 300);
    state = NetDash.updateSessionUsage(state, "wlan0", 200, 80);
    assert.equal(state.received, 600);
    assert.equal(state.sent, 330);

    // Switching interface keeps previous bytes and tracks the new interface from its baseline.
    state = NetDash.updateSessionUsage(state, "eth0", 9000, 9000);
    assert.equal(state.received, 600);
    assert.equal(state.sent, 330);
    state = NetDash.updateSessionUsage(state, "eth0", 9100, 9050);
    assert.equal(state.received, 700);
    assert.equal(state.sent, 380);
});

test("updateSessionUsage ignores invalid input and does not mutate previous state", () => {
    const base = NetDash.updateSessionUsage(NetDash.emptySessionUsage(), "wlan0", 10, 10);
    const frozen = JSON.stringify(base);
    const same = NetDash.updateSessionUsage(base, "", 20, 20);
    assert.equal(same.received, 0);
    assert.equal(JSON.stringify(base), frozen);
    assert.equal(NetDash.updateSessionUsage(base, "wlan0", NaN, 20).received, 0);
    assert.equal(NetDash.updateSessionUsage(base, "wlan0", -5, 20).received, 0);
    assert.equal(NetDash.updateSessionUsage(null, "wlan0", 5, 5).received, 0);
});

// ---------------------------------------------------------------------------
// appendHistory / historyPeak
// ---------------------------------------------------------------------------

test("appendHistory appends points and trims to the limit without mutating input", () => {
    const a = NetDash.appendHistory([], { down: 1, up: 2 }, 3);
    assert.deepEqual(a, [{ down: 1, up: 2 }]);
    const b = NetDash.appendHistory(a, { down: 3, up: 4 }, 3);
    const c = NetDash.appendHistory(b, { down: 5, up: 6 }, 3);
    const d = NetDash.appendHistory(c, { down: 7, up: 8 }, 3);
    assert.deepEqual(d, [
        { down: 3, up: 4 },
        { down: 5, up: 6 },
        { down: 7, up: 8 },
    ]);
    assert.equal(a.length, 1, "input history was not modified");
    assert.equal(NetDash.appendHistory(undefined, { down: 1, up: 1 }, 2).length, 1);
});

test("historyPeak returns the highest down or up rate", () => {
    assert.equal(NetDash.historyPeak([]), 0);
    assert.equal(NetDash.historyPeak(undefined), 0);
    assert.equal(NetDash.historyPeak([
        { down: 100, up: 50 },
        { down: 20, up: 400 },
        { down: NaN, up: -5 },
    ]), 400);
});

// ---------------------------------------------------------------------------
// parseGeoInfo / countryFlag
// ---------------------------------------------------------------------------

test("parseGeoInfo reads ipwho.is-shaped replies and normalises the code", () => {
    assert.deepEqual(
        NetDash.parseGeoInfo('{"success":true,"country":"Netherlands","country_code":"nl","ip":"203.0.113.7"}'),
        { name: "Netherlands", code: "NL", ip: "203.0.113.7" });
    // ip-api spelling is tolerated too.
    assert.deepEqual(
        NetDash.parseGeoInfo('{"status":"success","country":"Germany","countryCode":"DE","query":"198.51.100.3"}'),
        { name: "Germany", code: "DE", ip: "198.51.100.3" });
});

test("parseGeoInfo rejects failed or malformed replies", () => {
    const empty = { name: "", code: "", ip: "" };
    assert.deepEqual(NetDash.parseGeoInfo('{"success":false}'), empty);
    assert.deepEqual(NetDash.parseGeoInfo('{"status":"fail"}'), empty);
    assert.deepEqual(NetDash.parseGeoInfo('{"country_code":"NLD"}'), empty);
    assert.deepEqual(NetDash.parseGeoInfo('{"country_code":"1N"}'), empty);
    assert.deepEqual(NetDash.parseGeoInfo("not json"), empty);
    assert.deepEqual(NetDash.parseGeoInfo(""), empty);
    assert.deepEqual(NetDash.parseGeoInfo(undefined), empty);
});

test("countryFlag renders regional-indicator flags and rejects bad codes", () => {
    assert.equal(NetDash.countryFlag("NL"), "\u{1F1F3}\u{1F1F1}");
    assert.equal(NetDash.countryFlag("de"), "\u{1F1E9}\u{1F1EA}");
    assert.equal(NetDash.countryFlag(" GB "), "\u{1F1EC}\u{1F1E7}");
    assert.equal(NetDash.countryFlag("USA"), "");
    assert.equal(NetDash.countryFlag(""), "");
    assert.equal(NetDash.countryFlag(undefined), "");
});

// ---------------------------------------------------------------------------
// resolveColor
// ---------------------------------------------------------------------------

test("resolveColor accepts only #RRGGBB and otherwise returns the fallback", () => {
    assert.equal(NetDash.resolveColor("#38bdf8", "fallback"), "#38bdf8");
    assert.equal(NetDash.resolveColor("#ABCDEF", "fallback"), "#ABCDEF");
    assert.equal(NetDash.resolveColor("theme", "fallback"), "fallback");
    assert.equal(NetDash.resolveColor("#fff", "fallback"), "fallback");
    assert.equal(NetDash.resolveColor("#12345g", "fallback"), "fallback");
    assert.equal(NetDash.resolveColor("", "fallback"), "fallback");
    assert.equal(NetDash.resolveColor(undefined, "fallback"), "fallback");
    const fallback = { name: "theme" };
    assert.equal(NetDash.resolveColor("theme", fallback), fallback);
});

// ---------------------------------------------------------------------------
// scaledFontSize
// ---------------------------------------------------------------------------

test("scaledFontSize scales with panel thickness and clamps to 6–72 pt", () => {
    assert.equal(NetDash.scaledFontSize(9, 45, 45, 6, 72), 9);
    assert.equal(NetDash.scaledFontSize(9, 90, 45, 6, 72), 18);
    assert.equal(NetDash.scaledFontSize(9, 72, 45, 6, 72), 14.4);
    assert.equal(NetDash.scaledFontSize(9, 20, 45, 6, 72), 6);
    assert.equal(NetDash.scaledFontSize(9, 500, 45, 6, 72), 72);
});

test("scaledFontSize keeps the base size without panel thickness and sanitises bad input", () => {
    assert.equal(NetDash.scaledFontSize(12, 0, 45, 6, 72), 12);
    assert.equal(NetDash.scaledFontSize(12, -10, 45, 6, 72), 12);
    assert.equal(NetDash.scaledFontSize(12, 45, 0, 6, 72), 12);
    assert.equal(NetDash.scaledFontSize(0, 45, 45, 6, 72), 10);
    assert.equal(NetDash.scaledFontSize("bad", 45, 45, 6, 72), 10);
    assert.equal(NetDash.scaledFontSize(9, 90, 45, 6, 12), 12);
});
