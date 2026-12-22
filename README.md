# NetDash

A small KDE Plasma 6 panel widget that shows the current **download (↓)** and **upload (↑)**
speed of a network interface, straight from `/proc/net/dev`.

> **Compatibility:** NetDash requires **KDE Plasma 6** and **Qt 6.7 or newer**. It does
> not support Plasma 5 or Qt 6.6 and older.

Built and verified against Plasma 6.8.4 / Qt 6.12 on CachyOS, following the Plasma 6 /
Kirigami style guide (theme colors, `Kirigami.Units`, theme font by default, no custom
painted background).

## Features

- Live download/upload rates with automatic unit scaling (`B/s` … `TB/s`, or bits mode).
- Text size scales automatically with the panel thickness (panel height, or width for a
  vertical panel), so the readout stays proportional as the panel is made larger or
  smaller.
- Optional small green activity light that blinks while data is being transferred.
- **Automatic interface**: follows the kernel default route (`/proc/net/route`), falls back
  to the busiest non-loopback interface. Or pin any interface.
- Horizontal panel → single row (`↓ 1.2 MB/s  ↑ 300 kB/s`). Vertical panel → stacked
  compact readouts (`↓ 1.2M` above `↑ 300k`). Stacked layout also selectable anywhere.
- Tooltip with active interface, full rates and total received/sent.
- **Details popup on click** (default): interface state, IPv4 and hardware address,
  connected VPN interfaces (from NetworkManager's active `vpn`/`wireguard`/`tun`/`tap`
  connections), current speeds, a speed graph for the last minute and download/upload/
  total usage for this session, plus an *Open System Monitor* button when
  `plasma-systemmonitor` is installed. The click action can be switched to System
  Monitor directly or to do nothing.
- Stable width in the stacked layout; single-row readouts size to their text so there
  is no large gap between download and upload (tabular figures keep digits aligned).
- Robust states: missing interface, command failure, counter reset / interface switch.
- **Desktop placement** shows selected extra details (interface/state, session totals,
  mini graph, connected VPNs — each toggleable in the Settings *Desktop* section),
  since the desktop has no details popup; the toggles apply to both the compact
  readout and the full desktop widget, never to the panel popup. Panel placement is
  otherwise unchanged.

## Settings

| Setting | Default | Notes |
|---|---|---|
| Network interface | Automatic (default route) | Combo of auto + detected non-loopback interfaces |
| Speed units | Bytes | Bytes (`kB/s`, `MB/s`) or bits (`kbit/s`, `Mbit/s`) |
| Decimal places | 1 | 0–3 |
| Refresh interval | 1000 ms | 500–5000 ms |
| Layout | Stacked (two rows) | Stacked puts download above upload with compact values (`↓ 1.2M`); `Single row` and `Automatic (by panel orientation)` are also available |
| Arrows | on | Show ↓ / ↑ |
| Text weight | heavier (demi-bold) | |
| Activity light | on | Small green light that blinks when data is transferred |
| Font family / base size | Plasma theme font | Any installed family; base size in pt (0 = theme size). The readout scales with panel thickness (clamped 6–72 pt) |
| Horizontal padding | Automatic | Auto = 2 × `smallSpacing` (1 × in vertical panels) |
| Spacing between readouts / rows | Automatic | Auto = 2 × `smallSpacing` / `smallSpacing / 2` |
| Download / upload color | Theme | Color button + dialog, reset to theme; custom `#RRGGBB` colors arrow and value |
| On click | Show details popup | `Show details popup` (toggle the popup), `Open System Monitor`, or `Do nothing` |
| On the desktop: interface | on | Desktop-only: interface name and state above the speeds |
| Desktop graph | on | Desktop-only: mini last-minute speed graph under the speeds |
| Desktop session totals | off | Desktop-only: downloaded/uploaded this session |
| Desktop VPN | off | Desktop-only: connected VPN connections (section hidden when none) |
| VPN country flag | on | Shows the VPN exit country's flag (e.g. 🇳🇱 Netherlands) wherever VPNs are listed; needs `curl` + internet, looked up at ipwho.is only while a VPN is connected. Note settings are per widget instance — enable it on each instance if you turn it off |

## Requirements

- **KDE Plasma 6** (developed against Plasma 6.8 / Qt 6.12). Plasma 5 is not supported.
- **Qt 6.7 or newer** (required; tabular digits use the Qt 6.7+ `font.features`
  property). Qt 6.6 and older are not supported.
- The `plasma5support` QML module (normally installed with Plasma 6).
- `kpackagetool6` for installing/upgrading the package.
- Optional runtime helpers: `ip` (iproute2) for the popup's IPv4 address, NetworkManager
  (`nmcli`) for the popup's VPN list, `plasma-systemmonitor` for the System Monitor
  action (the popup button is hidden when it is not installed), and `curl` + internet
  access for the optional VPN country flag (ipwho.is lookup, only while a VPN is
  connected).

## Install

From a clone of this repository:

```bash
./scripts/install.sh
```

or manually:

```bash
kpackagetool6 --type Plasma/Applet --install package     # first time
kpackagetool6 --type Plasma/Applet --upgrade package     # after changes
```

Then add it: right-click panel → *Enter Edit Mode* → *Add Widgets* → **NetDash**.
Remove with `kpackagetool6 --type Plasma/Applet --remove org.kde.netdash`.

After upgrading an already-added widget, reload the shell so it picks up the new package
and config model: `systemctl --user restart plasma-plasmashell.service` (the panel blinks
for a second), or remove and re-add the widget.

## Development

```
package/                     KPackage root (this is what gets installed)
├── metadata.json
└── contents/
    ├── code/netdash.js      pure logic (parse /proc, pick interface, rates, format)
    ├── config/
    │   ├── config.qml       ConfigModel — Plasma only finds settings at this path
    │   └── main.xml         KConfigXT schema (21 keys)
    └── ui/
        ├── main.qml         PlasmoidItem: data source, state, layout, tooltip, click
        ├── NetDashPopup.qml details popup: interface info, graph, session totals
        └── ConfigGeneral.qml  settings page (Kirigami.ScrollablePage + FormLayout)
docs/                        SPEC.md (source of truth), PLAN.md, TASKS.md
tests/netdash.test.mjs       Node unit tests for netdash.js (41 tests)
scripts/test.sh              tests + XML/JSON/config-key checks + qmllint
scripts/install.sh           install or upgrade the package
scripts/package.sh           build dist/<id>-<version>.plasmoid for the KDE Store
```

```bash
./scripts/test.sh                       # everything
node --test tests/                      # just the logic tests
plasmawindowed org.kde.netdash          # run the widget in a test window
```

`scripts/test.sh` needs `node` (26; CI uses 26), `xmllint`, `python3`, and optionally `qmllint`
(from Qt 6) for the QML lint check. GitHub Actions runs the unit tests on pushes and
pull requests.

## Package for the KDE Store

```bash
./scripts/package.sh
```

This writes `dist/org.kde.netdash-0.1.0.plasmoid`, checks the archive layout, and
verifies it installs with `kpackagetool6`. See
[`docs/KDE_STORE.md`](docs/KDE_STORE.md) for the ready-to-paste listing text,
screenshot suggestions and upload steps.

Pushing a tag (`v0.1.0`, `v0.2.0`, …) runs the `Release` GitHub Actions workflow:
it tests, builds the `.plasmoid`, and attaches it to a GitHub Release. The KDE
Store upload itself is still manual because the store has no supported publishing
API yet; see `docs/KDE_STORE.md` for details.

Preview/smoke notes:

- `qmllint` reports only the usual plasmoid noise (`KConfigPropertyMap` dynamic keys and
  the Plasma-provided global `i18n()`); `scripts/test.sh` rejects any other finding.
- `font.features` (tabular digits) requires Qt ≥ 6.7, so NetDash supports only Qt 6.7+
  on KDE Plasma 6. Runtime dependencies: `plasma5support`, `/proc/net/dev`,
  `/proc/net/route`, and `sh`/`ip` for the popup's interface details;
  `plasma-systemmonitor` is only needed for the System Monitor action, and its popup
  button is hidden when the binary is not installed.

## Session usage and graph

- "This session" means since NetDash was loaded (normally since plasmashell started).
  Totals are accumulated from `/proc/net/dev` deltas per interface, so changing the
  configured interface or a counter reset does not lose or double-count bytes already
  seen. Restarting plasmashell / re-adding the widget starts a new session.
- The graph keeps roughly the last 60 seconds of samples (12–120 points depending on
  the refresh interval) and is cleared on interface change or counter reset. Its vertical
  scale is the peak in the visible window; hover the widget for cumulative interface
  totals.
- The details popup is a panel applet popup. On the desktop/planar containment Plasma
  does not provide that popup, so the "Show details popup" click action falls back to
  opening System Monitor there.

## License

GPL-2.0-or-later
