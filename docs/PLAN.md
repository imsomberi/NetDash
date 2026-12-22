# NetDash — Implementation Plan

## Approach

Lightweight spec-driven loop: **spec → plan → tasks → build → verify → install**.
The spec (`docs/SPEC.md`) is the source of truth; tasks (`docs/TASKS.md`) are checked off
as they are verified. No build system: the package directory *is* the deliverable.

## Architecture

```
package/                         KPackage root (installed by kpackagetool6)
├── metadata.json              Plasma/Applet plugin metadata
└── contents/
    ├── code/netdash.js          pure logic: parse, pick interface, rates, format
    ├── config/
    │   ├── config.qml           ConfigModel (one "General" category) — must live here
    │   └── main.xml             KConfigXT schema + defaults
    └── ui/
        ├── main.qml             PlasmoidItem: DataSource, state, layout, tooltip, click
        ├── NetDashPopup.qml     details popup: interface info, Canvas graph, session totals
        └── ConfigGeneral.qml    Kirigami config page bound via cfg_* properties
tests/netdash.test.mjs           node:test unit tests for netdash.js
scripts/test.sh                  tests + qmllint + xmllint + metadata sanity
scripts/install.sh               kpackagetool6 install-or-upgrade helper
docs/                            SPEC.md, PLAN.md, TASKS.md
```

### Why this split

- **netdash.js** (`.pragma library`) has zero QML dependencies, so the trickiest logic
  (parsing `/proc` text, rate math, unit formatting) is unit-testable under Node.
- **main.qml** only wires configuration → data source → JS → themed Text items.
- **ConfigGeneral.qml** is a thin view over `cfg_*` properties; it never touches the
  widget directly.

## Key technical decisions

| Decision | Rationale |
|---|---|
| One `cat /proc/net/dev /proc/net/route` per poll via `plasma5support` `executable` engine | One process per tick, works on every Plasma 6 install, no C++ |
| Default-route interface from `/proc/net/route` for `auto` | Matches user expectation better than "busiest" (ignores docker/veth noise) |
| EMA 0.65 after the first interval | Stable readout without visible lag; raw first sample avoids startup ramp |
| `-1`/`0` sentinel defaults resolved in QML via `Kirigami.Units` / `Theme` | Keeps automatic spacing DPI-aware while config values stay plain ints |
| `font.features: {"tnum": 1}` + `TextMetrics` reserved width (stacked only) | Tabular digits and a fixed `999k` sample stop the narrow column from changing width every tick; single-row sizing to text avoids a huge blank gap from a worst-case `999.9 MB/s` reserve |
| Compact single-token values in stacked layout (`1.2M`) | Full `↓ 1.2 MB/s` rows are too wide for ~48 px vertical panels; tooltip keeps full values |
| Separate `compactRepresentation` + `fullRepresentation` (`NetDashPopup.qml`) | Lets Plasma show the readout inline and the details in its native panel popup when `expanded` is toggled; `clickAction` chooses popup / System Monitor / none |
| Popup is a component file with explicit properties | Keeps `main.qml` focused on state and lets the popup render standalone in an offscreen smoke test |
| Details fetched via `sh -c` executable source only while popup is open or a desktop detail section needs them | Avoids extra work when not used; sanitized interface name prevents injection; 5 s refresh keeps state/IP current |
| Activity light = blink timers driven by counter deltas (`activityActive`/`activityBlinkOn`, off after ~1.5 poll intervals) | No animation thread; state is a pure function of recent samples, dim at idle |
| Desktop details wired into both representations (`compactRepresentation` sections + `NetDashPopup` section visibility) | Plasma shows the full representation as the desktop widget and the compact one only when sized small, so compact-only wiring would make the desktop toggles appear dead; panel popup ignores them |
| VPN country via `curl` to ipwho.is only while a VPN is listed (5 min refresh, `parseGeoInfo`/`countryFlag` in `netdash.js`) | `nmcli` has no geolocation; HTTPS JSON keeps parsing in the tested pure-JS module; failures degrade to no flag; on by default because Plasma config is per-instance |
| `plasma-systemmonitor` presence detected once at startup (`command -v`), footer button hidden when absent | The binary is not installed by every distro's Plasma metapackage |
| Full representation capped at implicit size; graph section `Layout.fillHeight` | Containers that grant extra height (e.g. `plasmawindowed`, desktop grid snap) stretch the graph instead of leaving a gap below the footer |
| Session totals via per-interface counter deltas in `netdash.js` | Survives interface switch/counter reset without losing or double-counting; unit-tested under Node |
| `Canvas` graph of last ~60 s from a capped history array | No extra QML module dependency; repaints on new samples / theme colors; tuned via `historyCapacity` from `pollInterval` |
| `textFromValue`-based "Automatic"/"Theme default" spinbox display | `QQC2.SpinBox` has no `suffix`/`specialValueText` (verified at runtime) |
| `plasma-systemmonitor` launched through a one-shot `executable` source | No process killed on disconnect; no shell needed |
| Panel font scale = `panelThickness / max(32, 2 × gridUnit)`, clamped 6–72 pt | `panelThickness` is the applet's usable panel height (or width when vertical), which tracks panel thickness inside theme margins; `gridUnit` ties the default reference to the 9 pt theme font's default panel content area; clamping prevents unreadable or oversized text; `fontSize` remains the base size |
| Tests run JS through `node:vm` after stripping `.pragma library` | Lets Node consume the QML pragma file unchanged |

## Milestones

1. **Docs** — SPEC, PLAN, TASKS committed to the repo.
2. **Logic** — `netdash.js` + Node unit tests (parse, pick, rates, format, color).
3. **Widget** — metadata, `main.xml`, `config.qml`, `main.qml`, `ConfigGeneral.qml`.
4. **Verification** — `scripts/test.sh`, config page render smoke test, `plasmawindowed`
   live check, install + upgrade check, revert check.
5. **Install** — `kpackagetool6 --type Plasma/Applet --install package` (user installs
   to panel themselves).

## Verification strategy

- **Unit**: `node --test tests/netdash.test.mjs` covers every branch of `netdash.js`
  (explicit file: the directory form `node --test tests/` fails on Node 22; CI pins Node 26).
- **Static**: `qmllint` on all QML; `xmllint` on `main.xml`; `python3 -m json.tool` on metadata.
- **Render smoke**: load `ConfigGeneral.qml` and `NetDashPopup.qml` with `qml6` (offscreen)
  under a stub `i18n` and `QT_QUICK_CONTROLS_STYLE=org.kde.desktop` to catch binding/layout
  errors and inspect screenshots.
- **Integration**: `plasmawindowed org.kde.netdash` (offscreen) — confirm the applet
  loads, poll emits data, no QML warnings; optionally let it run for a few seconds
  against `/proc/net/dev` and check logged sample values.
- **Install**: install, `kpackagetool6 --list` contains it, upgrade works, then leave it
  installed for the user to add to the panel.

## Risks & mitigations

| Risk | Mitigation |
|---|---|
| `plasma5support` polling interval behaves differently (observed min ~1 s) | Rates use real elapsed time, not the nominal interval |
| Interface name in config refers to a device that is gone | Keep it selectable, show `—` + explanatory tooltip |
| Invalid color strings from hand-edited config | `resolveColor` validates `#RRGGBB`, falls back to theme |
| Details command unavailable (`sh`/`cat`/`ip` missing or iface gone) | `parseInterfaceDetails` yields empty fields; UI shows "Unknown"/"None" without breaking rates |
| Qt < 6.7 lacks `font.features` (used unconditionally for tabular digits) | Hard requirement: KDE Plasma 6 + Qt 6.7 or newer, stated in README and SPEC; developed against Plasma 6.8 / Qt 6.12 |
| Config page scroll behavior differs inside Plasma's dialog | `Kirigami.ScrollablePage` + `FormLayout` is the Plasma 6 convention; verified with render smoke test |
