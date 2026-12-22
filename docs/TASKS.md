# NetDash — Tasks

Status legend: `[ ]` todo · `[~]` in progress · `[x]` done & verified

## 1. Docs
- [x] `docs/SPEC.md`
- [x] `docs/PLAN.md`
- [x] `docs/TASKS.md`

## 2. Logic (`package/contents/code/netdash.js`)
- [x] `parseSample` — `/proc/net/dev` + `/proc/net/route`
- [x] `pickInterface` — explicit / default route / busiest / fallback
- [x] `updateRates` — elapsed-time deltas, EMA, reset handling, duplicate guard
- [x] `formatRate` — bytes/bits modes, decimals, locale separator, unit bump
- [x] `formatRateCompact` — single-token values for stacked layout
- [x] `formatBytes` — totals for tooltip
- [x] `resolveColor` — `#RRGGBB` validation with fallback

## 3. Tests (`tests/netdash.test.mjs`)
- [x] parse tests (normal, missing route, multiple defaults / metric, garbage, headers)
- [x] pick tests (explicit, missing explicit, auto default route, auto busiest, lo excluded)
- [x] rate tests (first tick, steady, EMA, duplicate dt, counter reset, zero dt)
- [x] format tests (all units, bits, decimals, NBSP, locale comma, bump edge, invalid)
- [x] compact format tests
- [x] color tests
- [x] 24/24 passing under `node --test`

## 4. Package shell
- [x] `package/metadata.json`
- [x] `package/contents/config/main.xml` (all 15 keys with defaults)
- [x] `package/contents/ui/config.qml`

## 5. Widget (`package/contents/ui/main.qml`)
- [x] `Plasma5Support.DataSource` polling + error handling
- [x] config → derived effective values (font, padding, spacing, layout, colors)
- [x] row + stacked layout via `GridLayout` (compact tokens when stacked)
- [x] stable width: tabular digits + `TextMetrics` reserved sample
- [x] tooltip (active interface, rates, totals, missing-interface, waiting, error states)
- [x] click-to-open System Monitor + contextual action
- [x] `preferredRepresentation: fullRepresentation`

## 6. Config page (`package/contents/ui/ConfigGeneral.qml`)
- [x] interface combo populated from `ls /sys/class/net` + automatic + absent configured value
- [x] units / decimals / layout / arrows / bold / poll interval / click
- [x] font family combo (`Qt.fontFamilies`, incl. not-installed fallback) + font size spinbox
- [x] padding / item spacing / line spacing spinboxes displaying "Automatic"
- [x] color buttons (`ColorDialog` + swatch + reset) with `cfg_*` bindings
- [x] tooltips for automatic interface/layout semantics + explanatory note label
- [x] render smoke test under `qml6` offscreen: loads, binds, renders, no warnings

## 7. Scripts & README
- [x] `scripts/test.sh` (node tests, xmllint, JSON check, config-key consistency, qmllint)
- [x] `scripts/install.sh` (install or upgrade)
- [x] `README.md` (features, settings, install, development)

## 8. Verification
- [x] `scripts/test.sh` green
- [x] config page render smoke test (qml6 offscreen) with no warnings
- [x] `plasmawindowed org.kde.netdash` loads with no QML errors (offscreen)
- [x] instrumented debug copy in real Plasma runtime: auto → `wlan0`, live rates every
      poll, stable `implicitWidth` (180×21 row at 9 pt theme font), stacked/bits/custom
      font/spacing/color config verified (85×41), missing interface → `—` + tooltip
- [x] installed via `kpackagetool6 --upgrade`; present in `kpackagetool6 --list`
- [x] old `org.kde.plasma.netspeed` / `org.kde.plasma.raze.netspeed` untouched;
      temporary debug package (`org.kde.netdash.debug`) and plasmawindowed config removed

## 9. Follow-up fixes (after first user test)
- [x] **"No settings available"**: config model was at `contents/ui/config.qml` instead of
      `contents/config/config.qml`, so Plasma found 0 categories and fell back to the
      shortcuts page. Moved it; `scripts/test.sh` now validates the KPackage layout
      (`contents/config/config.qml` exists, every `ConfigCategory.source` resolves under
      `contents/ui/`, `X-Plasma-MainScript` target exists).
- [x] Verified against the real config-dialog path (`Plasmoid.internalAction("configure")`
      in an instrumented debug copy under `plasmawindowed`): `ConfigGeneral.qml` loads with
      all 15 `cfg_*` values initialised from config (`layout=stacked iface=auto unit=bytes
      decimals=1 font=@0 padding=-1 …`), no fallback to shortcut settings.
- [x] **Default layout is now `stacked`** (`main.xml`, `ConfigGeneral.qml` default,
      `main.qml` fallback, layout combo order + tooltip, SPEC, README). Runtime check:
      compact values `4.8k` / `657B`, implicit size ≈ `58×40` instead of `180×21`, so the
      widget no longer crowds its neighbors on a horizontal panel.
- [x] **Overlapping text on color buttons**: custom `contentItem` label was drawn on top of
      the label painted by Plasma's desktop `QQC2.Button` style. Removed the custom
      `contentItem`; the swatch is now a separate `Rectangle` next to the plain button.
      Re-rendered the config page with `QT_QUICK_CONTROLS_STYLE=org.kde.desktop` and
      inspected the screenshot: "Theme color" / `#38BDF8` labels are clean.
- [x] `scripts/test.sh` green again (24 tests, layout check, 15 config keys, qmllint).

## 10. Details popup, graph & session usage
- [x] `netdash.js`: `sanitizeInterfaceName`, `parseInterfaceDetails`, `emptySessionUsage`,
      `updateSessionUsage` (per-interface baselines, survives resets/switches),
      `appendHistory`, `historyPeak`; 9 new unit tests (33 total).
- [x] `main.qml`: separate `compactRepresentation` (unchanged inline readout) and
      `fullRepresentation` (`NetDashPopup.qml`); removed `preferredRepresentation` override
      so plasma uses the compact readout inline and shows full rep in the applet popup.
- [x] Session totals accumulate positive rx/tx deltas since widget start; history keeps
      last ~60 s (`clamp(60000/pollInterval, 12, 120)` samples), cleared on interface
      change / counter reset; duplicate samples skipped.
- [x] Details source (executable, 5 s interval, only connected while popup is open) fetches
      operstate, MAC and IPv4/prefix via `sh -c` with sanitized interface name; parsed into
      Status / IPv4 address / Hardware address.
- [x] `NetDashPopup.qml`: interface details, current speeds, Canvas graph (two series,
      translucent fills, guide lines, peak label, legend), session Downloaded/Uploaded/
      Total, Open System Monitor button. Download/upload lines distinguishable even with
      default theme colors (upload falls back to `positiveTextColor` when equal to download).
- [x] Config: `launchOnClick` (Bool) replaced by `clickAction` (String, default `popup`;
      values `popup`, `systemmonitor`, `none`); combo added in ConfigGeneral, defaults
      updated in `main.xml`/`ConfigGeneral.qml`/`main.qml`.
- [x] Render smoke of `NetDashPopup.qml` under `qml6` offscreen + desktop style: loads
      378×411, graph and layout inspected in screenshot; no layout warnings.
- [x] Runtime check of debug copy under `plasmawindowed` (offscreen, `inPanel` forced true):
      click toggles `expanded` true↔false, full representation is 378×444, details
      `up|192.168.1.110/24|74:19:f8:17:52:ba` populated, session totals and history grow
      each poll, no QML warnings.
- [x] Config page re-rendered with desktop style: "On click: Open System Monitor" combo
      selection persists in `cfg_clickAction`; no overlap or warnings.
- [x] `scripts/test.sh` includes `NetDashPopup.qml` in qmllint and passes (33 tests).

## 11. Connected VPN interfaces in popup
- [x] Details command also runs `nmcli -t -f NAME,TYPE,DEVICE connection show --active`
      under a `vpn=` marker (errors suppressed, `; true` keeps exit status 0).
- [x] `netdash.js`: `splitNmcliTerse` (handles `\:` escapes) and `parseVpnConnections`
      (only `vpn`/`wireguard`/`tun`/`tap`, dedupes, falls back to connection name when
      device is missing/`--`); 3 new unit tests (36 total).
- [x] `NetDashPopup.qml`: "VPN connections" section using a `Repeater` of `DetailRow`s;
      shows interface/connection name and type, hidden when none connected.
- [x] Runtime debug check under `plasmawindowed`: popup parsed
      `[{"name":"2316F_lux_wg","type":"wireguard","device":"2316F_lux_wg"}]` from live
      NetworkManager state; no QML warnings.
- [x] Popup render smoke with VPN rows inspected (378 px wide, section layout clean).
- [x] `scripts/test.sh` green (36 tests, layout/config/qmllint checks).

## 12. Single-row spacing fix
- [x] Cause: in row layout both value labels reserved the worst-case `999.9 MB/s`
      width via `TextMetrics`/`Layout.minimumWidth`, leaving a large trailing blank
      inside each cell plus `itemSpacing` between them. Fix: reserve width only in the
      stacked layout (`999k`); single-row values size to their text (tabular digits
      still keep digit widths uniform).

## 13. KDE Store packaging
- [x] `scripts/package.sh` builds `dist/org.kde.netdash-0.1.0.plasmoid` from `package/`
      (metadata.json + contents at archive root), verifies the structure, and installs
      the archive with `kpackagetool6 --packageroot <temp>` as a smoke test.
- [x] `dist/` ignored by git; archive is a build artifact.
- [x] `docs/KDE_STORE.md` with category, title, summary, description, tags, license,
      screenshot suggestions, upload steps and optional Website/BugReportUrl metadata.
- [x] README packaging section; `scripts/test.sh` still green.
- [x] `.github/workflows/release.yml`: on `v*` tags, run unit tests, build the
      `.plasmoid`, upload it as a workflow artifact and attach it to a GitHub Release.
- [x] Documented that store upload cannot be reliably automated: no documented
      publishing API, Anubis-protected interactive upload, old third-party action gone;
      recommended tag → GitHub Release → manual store asset upload.
- [ ] Capture store screenshots and submit the product through the store.kde.org web
      form (requires the maintainer's KDE Store login).

## 14. Compatibility statement + optional System Monitor
- [x] README: prominent **Plasma 6 only, Qt 6.7+** requirement (no Plasma 5 / Qt 6.6);
      `font.features` is unconditional, so Qt 6.6 support was dropped rather than guarded.
- [x] `main.qml`: detect `plasma-systemmonitor` once at startup (`command -v` via a
      one-shot executable source) into `systemMonitorAvailable`; `openSystemMonitor()`
      no-ops without it.
- [x] `NetDashPopup.qml`: footer row (and its button) hidden when unavailable.
- [x] `scripts/test.sh` green (36 tests at the time).

## 15. Activity light
- [x] Small circular green light left of the readouts; blinks (450 ms timers) while
      samples show new rx/tx bytes, dim at idle; starts only on real counter deltas,
      not on baseline/reset ticks.
- [x] `showActivityLight` (Bool, default `true`); 16 config keys at the time.

## 16. Desktop-specific details
- [x] `onDesktop` = `Planar` form factor. Compact representation gains, under the
      speeds: interface/state header, session totals, mini Canvas graph, VPN list —
      each behind its own toggle (`desktopShowInterface/Graph/SessionTotals/Vpn`).
- [x] Interface details (state/IP/MAC/VPN) now fetched while the popup is open **or**
      a desktop section needs them (`detailsNeeded()`), previously popup-only.
- [x] Settings grouped under a Kirigami `Separator` section heading **Desktop**
      (`FormData.isSection`); row labels shortened accordingly.

## 17. VPN country flag
- [x] `netdash.js`: `parseGeoInfo` (ipwho.is shape, tolerant of ip-api spellings) and
      `countryFlag` (regional-indicator emoji); 3 new unit tests (39 total). An early
      test caught a wrong regional-indicator base offset (`127397` → `0x1F1E6`).
- [x] `main.qml`: GeoIP lookup via `curl https://ipwho.is/` only while a VPN is listed
      and the toggle is on (5 min interval); flag + name prefix VPN entries in the
      desktop section **and** the panel popup.
- [x] Default flipped to **on** after finding per-instance config: the desktop instance
      had the toggle on while panel instances (no stored key) fell back to `false` and
      showed no flag. Verified live: popup renders `🇱🇺 Luxembourg · 2316F_lux_wg (wg0)`.

## 18. Popup bottom-gap fix
- [x] Cause: container granted 500 px height vs 432 px content; top-anchored column
      left a 68 px dead gap below the footer button.
- [x] Fix: content column fills the popup, graph section `Layout.fillHeight` absorbs
      extra height, `Layout.maximumWidth/Height = implicit` on the popup root.
      Verified in `plasmawindowed` screenshot; `scripts/package.sh` rebuilt.

## 19. Desktop toggles applied to the full representation
- [x] Bug: desktop toggles did nothing because Plasma shows the **full**
      representation as the desktop widget; the toggles were wired only into compact.
- [x] Fix: `NetDashPopup` section-visibility properties (`interface/graph/session/vpn`),
      driven by `!onDesktop || desktopShow*` from `main.qml` — panel popup always shows
      all sections. Verified with a forced-`onDesktop` test copy (graph+totals hidden,
      interface+VPN retained).

## 20. Tight desktop defaults
- [x] Defaults: interface **on**, graph **on**, session totals **off**, VPN **off**
      (speeds always shown) — `main.xml`, QML fallbacks, checkbox defaults, README/SPEC.
- [x] Measured implicit size with new defaults: 378×355 (was 378×440). Existing
      instances keep stored geometry until resized/re-added.

## 21. CI on Node 26
- [x] First push's Tests run failed: `node --test tests/` (directory form) breaks on
      Node 22. Both workflows now run `node --test tests/netdash.test.mjs` explicitly.
- [x] `node-version: 26` in `tests.yml` and `release.yml`; actions bumped to v7.
      CI run on the Node 26 commit: success (39/39).
- [x] This section + `docs/PLAN.md` brought back in sync with shipped behavior
      (details-fetch scope, desktop sections in both representations, GeoIP,
      System Monitor detection, Node 26 test invocation, Qt 6.7+ requirement).

## 22. Widget picker icon
- [x] `KPlugin.Icon`: `network-transmit-receive` → `speedometer`. The old status icon
      is sparse at picker sizes (and can fall back to a missing-icon document);
      `speedometer` ships in Breeze's actions theme (scalable SVG) and renders as a
      gauge dial via `QIcon::fromTheme`. A custom SVG shipped inside the package was
      rejected: picker/icon lookup is theme-only, so a package-local name would show
      as missing for KDE Store installs that never run `scripts/install.sh`.

## 23. Text scales with panel size
- [x] `netdash.js`: `scaledFontSize(baseSize, panelThickness, referenceThickness, min, max)`
      with guarded inputs and clamping; 2 new unit tests (41 total).
- [x] `main.qml`: `baseFontSize` (configured size or theme font), `panelThickness`
      (applet height for horizontal panels, width for vertical; 0 on desktop),
      `referencePanelThickness = max(32, 2 × gridUnit)` and
      `effectiveFontSize = scaledFontSize(..., 6, 72)`. Arrows and values share the
      binding, so both scale together and update live as the panel thickness changes.
- [x] Desktop/planar placement and the details popup keep their theme fonts.
- [x] Config label/tooltip clarified: base font size at standard panel thickness; docs
      updated (SPEC, README, PLAN).
