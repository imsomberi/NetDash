# NetDash — Specification

## 1. Summary

NetDash is a KDE Plasma 6 panel widget (plasmoid, `org.kde.netdash`) that shows the
current download and upload speed of a network interface. It is intentionally small:
one QML widget, one details popup, one config page, one pure-logic JS module, no C++ and
no extra runtime dependencies beyond Plasma itself. **Requires KDE Plasma 6 and
Qt 6.7 or newer** (tabular digits use the Qt 6.7+ `font.features` property); Plasma 5
and Qt 6.6 or older are not supported.

## 2. Goals

- Show live download (`↓`) and upload (`↑`) rates for a chosen network interface.
- Fit naturally in horizontal and vertical panels and on the desktop, following the
  Plasma 6 / Kirigami style guide; readout text scales with the panel thickness.
- Offer a focused set of settings: interface, units/decimals, layout, font family/size/
  weight, padding & spacing, colors, refresh interval, click action.
- Be robust: missing interface, counter resets, unreadable `/proc/net/dev`.
- Be testable: all parsing/formatting/rate math lives in a pure JS module with unit tests.

## 3. Non-goals

- No per-process traffic, no full traffic dashboard, no persistent long-term history.
- No custom painted background (the panel/containment provides it).
- No new C++ plugin, no KCM, no systemd service.
- No modification of other installed plasmoids.

## 4. Data source

A single `Plasma5Support.DataSource` (engine `executable`) polls

```
cat /proc/net/dev /proc/net/route
```

every `pollInterval` ms (default 1000 ms).

- `/proc/net/dev` lines `name: rx_bytes ... tx_bytes ...` give cumulative counters
  (receive = field 0, transmit = field 8 after the colon).
- `/proc/net/route` default-route rows (Destination `00000000`, lowest Metric wins) give
  the preferred interface name for the `auto` setting.

### 4.1 Interface details & popup data

- While the details popup is open, a second `executable` `DataSource` (5 s interval,
  disconnected when the popup closes) runs a small shell command for the active
  interface: `/sys/class/net/<iface>/operstate`, `/sys/class/net/<iface>/address`,
  `ip -4 -o addr show dev <iface>`, and
  `nmcli -t -f NAME,TYPE,DEVICE connection show --active` (NetworkManager). The
  interface name is sanitized to `[A-Za-z0-9_.:-]+` before building the command.
- Parsed details: link state (`state=`), IPv4 address/prefix (`inet a.b.c.d/len`),
  hardware address (`mac=`), and active VPN connections (`vpn=` section; connection
  types `vpn`, `wireguard`, `tun`, `tap`; non-VPN connections filtered out, escaped
  colons in nmcli names handled). The popup shows a "VPN connections" section listing
  each connected VPN interface/connection name and type; the section is hidden when no
  VPN is connected.
- Session usage (`sessionUsage`) accumulates positive `rx`/`tx` deltas since the widget
  started, keeping a baseline per interface; counter resets and interface switches keep
  already accumulated totals and only rebaseline.
- Rate history keeps the last ~60 seconds of `{down, up}` samples (capacity =
  `clamp(60000 / pollInterval, 12, 120)`), cleared on interface change or counter reset.
  Dropped duplicate emissions are not appended.

### 4.2 Interface selection

1. If `interfaceName` is not empty/`auto`, use it verbatim (even if absent → unavailable state).
2. Otherwise use the kernel default-route interface when it has counters.
3. Otherwise use the non-loopback interface with the largest cumulative `rx + tx`.
4. Otherwise the first non-loopback interface; never `lo` in automatic mode.

When the active interface changes, the rate baseline is reset (one tick of `0 B/s`).

### 4.3 Rate calculation

- Elapsed time comes from wall-clock `Date.now()` so irregular polling never skews rates.
- `raw = Δbytes / Δseconds`.
- Samples closer than 50 ms (duplicate first emission) are ignored.
- Counter resets (`Δ < 0`) reset the baseline and report `0` for that tick.
- Exponential moving average with factor `0.65` after the first valid interval.

### 4.4 Formatting

- SI units (factor 1000). Bytes mode: `B/s`, `kB/s`, `MB/s`, `GB/s`, `TB/s`.
  Bits mode: `bit/s`, `kbit/s`, `Mbit/s`, `Gbit/s`, `Tbit/s`.
- `B/s`/`bit/s` values are shown as integers; larger units use the configured decimals
  (0–3, default 1). Rounding that reaches 1000.0 bumps to the next unit.
- Number and unit are separated by a non-breaking space; the decimal separator follows
  the user's locale.
- **Compact form** (stacked layout only): a single token with no space and a short unit
  letter — `0B`, `512B`, `1.5k`, `12.3M`, `1.0G` (bits mode shows the same letters on the
  bit value; the tooltip always carries the unambiguous value).
- Unavailable state shows `—` (em dash).

## 5. Settings

Stored in `contents/config/main.xml`, edited in `contents/ui/ConfigGeneral.qml`.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `interfaceName` | String | `auto` | `auto` or an interface name |
| `unitMode` | String | `bytes` | `bytes` or `bits` |
| `decimals` | Int | `1` | Decimal places for scaled units (0–3) |
| `layoutMode` | String | `stacked` | `stacked` (default), `row`, or `auto`; `auto` = stacked in vertical panels, row in horizontal panels |
| `showArrows` | Bool | `true` | Show ↓/↑ direction arrows |
| `bold` | Bool | `true` | Demi-bold value text |
| `showActivityLight` | Bool | `true` | Small green light that blinks while traffic is seen |
| `fontFamily` | String | `""` | Empty = Plasma theme font; otherwise a family name |
| `fontSize` | Int | `0` | Base size: 0 = Plasma theme font size; otherwise points. The effective size scales with the panel thickness and is clamped to 6–72 pt |
| `horizontalPadding` | Int | `-1` | −1 = automatic (`2 × smallSpacing`, or `1 × smallSpacing` in vertical panels); otherwise px |
| `itemSpacing` | Int | `-1` | Gap between the two readouts; −1 = automatic (`2 × smallSpacing`) |
| `lineSpacing` | Int | `-1` | Gap between rows when stacked; −1 = automatic (`smallSpacing / 2`) |
| `downloadColor` | String | `theme` | `theme` or `#RRGGBB` |
| `uploadColor` | String | `theme` | `theme` or `#RRGGBB` |
| `pollInterval` | Int | `1000` | Refresh interval in ms (500–5000) |
| `clickAction` | String | `popup` | Left click: `popup` (details popup), `systemmonitor` (`plasma-systemmonitor`), or `none` |
| `desktopShowInterface` | Bool | `true` | Desktop only: interface name/state header above the speeds |
| `desktopShowGraph` | Bool | `true` | Desktop only: mini last-minute graph under the speeds |
| `desktopShowSessionTotals` | Bool | `false` | Desktop only: session downloaded/uploaded rows |
| `desktopShowVpn` | Bool | `false` | Desktop only: connected VPN rows (hidden when none) |
| `showVpnCountry` | Bool | `true` | Prefix VPN entries (desktop + popup) with the exit country's flag/name; GeoIP via `curl https://ipwho.is/` only while a VPN is listed, refreshed every 5 min. On by default so instances without the key set (e.g. panel instances added before the toggle existed) show the flag; config is per-instance in Plasma |

Color semantics: with `theme`, arrows use `Kirigami.Theme.highlightColor` and values use
`Kirigami.Theme.textColor`. With a custom `#RRGGBB`, both arrow and value of that readout
use that color. Anything else falls back to the theme behavior.

Config UI rules:

- The config model lives at `contents/config/config.qml` (`ConfigModel` with one
  `ConfigCategory`); Plasma looks for it at exactly that path and silently offers **no
  settings** when it is missing. Page `source` paths are relative to `contents/ui/`
  (`"ConfigGeneral.qml"` → `contents/ui/ConfigGeneral.qml`). `scripts/test.sh` validates
  this layout.
- Every widget sits in a `Kirigami.ScrollablePage` → `Kirigami.FormLayout` and uses
  `Kirigami.FormData.label`. Units belong in the label (e.g. "Horizontal padding (px):")
  because `QQC2.SpinBox` has neither `suffix` nor `specialValueText`.
- Sentinel values (`-1` for sizes, `0` for font size) are rendered as "Automatic" /
  "Theme default" through `textFromValue`, with a matching `valueFromText` parser.
- Interface list is discovered by running `ls /sys/class/net` (loopback and empty entries
  removed), with `Automatic (default route)` first; a configured but currently absent
  interface stays selectable. Font list is `Qt.fontFamilies()` prefixed with
  "Theme default"; a missing configured family stays selectable as "… (not installed)".
- Colors use a button (text + swatch) opening a `ColorDialog` plus a reset-to-theme
  toolbar button.

## 6. Appearance & Plasma 6 style guide compliance

- Root is a `PlasmoidItem` with separate `compactRepresentation` (the inline panel
  readout) and `fullRepresentation` (`NetDashPopup.qml`, shown by Plasma in the applet
  popup when expanded). No `preferredRepresentation` override, so horizontal/vertical
  panels use the compact readout and expand into the popup.
- No custom background; the panel/containment/popup draws it. No hardcoded palette colors:
  all fallbacks come from `Kirigami.Theme` and `Kirigami.Units`; graph fills are derived
  with `Qt.rgba(..., 0.16)` from the theme/custom line colors.
- Details popup (`NetDashPopup.qml`): heading with active interface (or "Unavailable" /
  "NetDash" with the tooltip's status message), Status / IPv4 / Hardware address rows,
  a "VPN connections" section when NetworkManager reports active `vpn`/`wireguard`/`tun`/
  `tap` connections (interface name and type), current download & upload rates, a
  `Canvas` line graph of the last minute (download
  and upload series, translucent area, three horizontal guide lines, `Peak:` label,
  legend), "This session" Downloaded / Uploaded / Total rows, and an
  "Open System Monitor" button shown only when `plasma-systemmonitor` is actually
  installed (detected once at startup via `command -v`; the launcher also no-ops
  without it). Download/upload graph lines use the readout colors;
  when both are theme defaults the upload line uses `Kirigami.Theme.positiveTextColor`
  to stay distinguishable.
- Font defaults to `Kirigami.Theme.defaultFont`; text is tabular (`tnum`, Qt ≥ 6.7). In
  the stacked layout each value label reserves the width of `999k` via `TextMetrics`, so
  the narrow column does not change width as digits change. The single-row layout sizes
  each value to its text (no worst-case reserve) so the two readouts sit close together.
  All text is `Text.PlainText` with `Layout.alignment: Qt.AlignVCenter`.
- **Panel-size scaling**: in a horizontal panel the readout font scales with the applet's
  panel height; in a vertical panel it scales with the panel width. The base size is the
  configured `fontSize` (or the theme font when 0), scaled by
  `panelThickness / referencePanelThickness` where the reference is
  `max(32, 2 × Kirigami.Units.gridUnit)` (~36 px of usable panel height for the default
  9 pt theme font, matching the default panel content area), and clamped to 6–72 pt.
  Arrows and values scale together; desktop placement and the details popup keep their
  normal theme fonts. The pure helper `NetDash.scaledFontSize()` is unit-tested.
- Layout: `GridLayout` with 2 columns (row mode: `↓ 1.2 MB/s  ↑ 300 kB/s`) or 1 column
  (stacked mode: download above upload, compact tokens). **Stacked is the default**;
  `auto` gives stacked in vertical panels and row in horizontal panels.
- On the desktop (`Planar` form factor, where no popup exists) the widget gains
  optional detail sections, each with its own setting: interface/state header,
  session totals, a mini graph (last minute, download/upload lines in the readout
  colors) and connected VPNs. These are wired into **both** representations,
  because Plasma shows the full representation as the desktop widget (the compact
  one only when the widget is sized small): the compact representation shows them
  under the speeds, and the full representation hides the matching sections
  (header/interface block, graph, session totals, VPN list) — while the panel
  popup always shows every section. Interface details are fetched while such a
  section needs them, not only while the popup is open. By default only the
  interface section and the graph are on (session totals and VPN default off), so
  a newly placed desktop widget's implicit/preferred size hugs that content
  (≈378×355) instead of the all-sections size; existing instances keep their
  stored geometry until resized or re-added.
  When `showVpnCountry` is on and a VPN is listed, the public IP's country is looked
  up with `curl` (ipwho.is, HTTPS, 5 s timeout, refreshed every 5 min) and shown as
  a regional-indicator flag emoji plus country name before the VPN entry, in both
  the desktop section and the popup; failures simply show no flag. Panel placement
  is unaffected by the desktop sections.
- An optional circular activity light sits left of the readouts and blinks with
  `Kirigami.Theme.positiveTextColor` (green in Breeze) when a sample shows new
  received/sent bytes; it goes back to a dim idle state when traffic stops.
- Sizes: compact `implicitWidth = details column + 2 × horizontalPadding`,
  `implicitHeight = details column + vertical padding`, so panels can place it without
  clipping. The full representation caps its size at its implicit size
  (`Layout.maximumWidth/Height`), its content column fills it, and the graph section
  absorbs any extra height a container grants, so no dead gap collects below the
  footer button.
- Tooltip: main text names the active interface, sub text lists download/upload/totals.
- Context menu action "Open System Monitor" is always available. Left click follows
  `clickAction`: toggle the details popup (panel only; on planar/desktop the popup is
  unavailable so it falls back to System Monitor), open System Monitor, or do nothing.
- All user-visible strings go through `i18n()`.

## 7. Error & edge states

| Situation | Display | Tooltip |
|---|---|---|
| Interface missing / not yet present | `—` values | "No network interface named “X” is present." |
| Command failed (`exit code != 0`) | `—` values | error text from stderr or fallback |
| No traffic | `0 B/s` | normal |
| Counter reset / interface switch | one `0 B/s` tick, then normal | normal |

## 8. Acceptance criteria

1. Package installs with `kpackagetool6 --type Plasma/Applet --install package`.
2. Widget loads in Plasma (`plasmawindowed`) with no QML errors and displays values
   that update once per poll interval.
3. Changing `interfaceName`, units, decimals, layout, font, spacing, colors and poll
   interval from the config page updates the widget live and persists.
4. `Auto` selects the default-route interface; explicit selection shows that interface.
5. Clicking with `clickAction = popup` toggles the details popup (on a panel); the popup
   shows interface state/IPv4/MAC, any connected VPN interfaces, current rates, a graph
   of the last ~minute and session downloaded/uploaded/total bytes. `systemmonitor` launches
   System Monitor instead.
6. Changing `fontSize` or resizing the panel thickness scales the readout text up and
   down proportionally (clamped 6–72 pt) without clipping.
7. `scripts/test.sh` passes: JS unit tests, `qmllint`, XML validation, metadata and
   KPackage layout checks.
