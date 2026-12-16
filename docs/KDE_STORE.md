# Publishing NetDash on the KDE Store

The package is ready to upload as a `.plasmoid` archive. Uploading itself has to
be done from a browser while signed in to your own store.kde.org account.

## Build the archive

```bash
./scripts/package.sh
```

This creates `dist/org.kde.netdash-0.1.0.plasmoid` and verifies that it has
`metadata.json` and `contents/` at the archive root and that `kpackagetool6`
can install it. `dist/` is not tracked by git.

## Store listing

Use these values in the **Add Product** form.

- **Category**: Plasma 6 Applets → System Information
- **Title**: NetDash
- **Summary**: Download/upload speed widget for the Plasma 6 panel with a details popup,
  speed graph, session totals and VPN list.
- **License**: GPL-2.0-or-later
- **Version**: 0.1.0
- **Plasma version**: 6.0 or newer
- **Qt version**: 6.7 or newer (recommended for tabular digits)
- **Homepage / source**: your GitHub repository URL
- **Bug reports**: your GitHub issues URL
- **Tags**: `plasma6`, `network`, `bandwidth`, `speed`, `monitor`, `system`, `vpn`, `widget`

### Description

```text
NetDash is a small, theme-aware Plasma 6 panel widget that shows the current
download and upload speed of a network interface.

Features:
• Live download/upload rates with automatic unit scaling (B/s to TB/s, or bits)
• Automatic interface selection from the default route, or pin a specific interface
• Click to open a details popup with:
  – interface state, IPv4 address and hardware address
  – active VPN connections reported by NetworkManager
  – current speeds and a graph of the last minute
  – downloaded, uploaded and total usage since NetDash started
• Configurable font, padding, spacing, colors, refresh interval, decimals and units
• Single-row or stacked layout, automatically matched to panel orientation
• Left click can show the popup, open Plasma System Monitor, or do nothing

Requirements:
• Plasma 6 / Qt 6
• plasma5support (ships with Plasma)
• iproute2 for the IPv4 address in the popup
• NetworkManager (nmcli) for the VPN list
• plasma-systemmonitor only for the System Monitor click action

The widget reads statistics from /proc/net/dev and /proc/net/route. No network
traffic leaves the machine.
```

## Screenshots

The store recommends at least one preview image. Two good shots:

1. The panel readout with real traffic (single-row or stacked).
2. The details popup showing the graph and VPN section.

A screenshot of the settings page is also useful. Save them outside `package/`
(for example in a local `screenshots/` folder) and upload them in the product form.

## Upload steps

1. Sign in at <https://store.kde.org/> (KDE Identity or a store account).
2. Choose **Add Product**.
3. Select **Plasma 6 Applets** and the **System Information** category.
4. Paste the listing values above, upload `dist/org.kde.netdash-0.1.0.plasmoid`
   and the screenshots.
5. Submit for review. New products are normally reviewed before they appear in
   the store and in Plasma's *Get New Widgets* dialog.
6. For later releases, bump `KPlugin.Version` in `package/metadata.json`, rebuild
   with `./scripts/package.sh`, and add the new archive to the existing product.

## Automating releases with GitHub Actions

The repository includes `.github/workflows/release.yml`. Pushing a tag such as
`v0.1.0` runs the unit tests, builds the `.plasmoid`, uploads it as a workflow
artifact and attaches it to a GitHub Release. That part is fully automated.

The final KDE Store upload is **not** automated, because as of December 2026 the
store has no documented publishing API:

- The KDE Store is an OpenDesktop/OCS site. The OCS specification has a
  `content/add` endpoint, but the store's web upload requires an interactive
  login and is protected by an anti-bot challenge (Anubis).
- The old third-party `YoannDev90/kde-store-publish` GitHub Action is no longer
  available (the repository returns 404 and its author removed it from their own
  release workflow).
- KDE/OpenDesktop are discussing a documented CI/CD publishing API with scoped
  tokens, but it is not available yet. See the
  [KDE Discuss proposal](https://discuss.kde.org/t/proposal-official-ci-cd-publishing-workflow-for-kde-store-opendesktop/50377).

So the safe workflow is: tag → GitHub Actions builds and creates a GitHub
Release → upload that release's `.plasmoid` to the existing KDE Store product
page. That keeps store credentials out of GitHub and avoids brittle browser
automation.

If you deliberately choose browser automation instead, it has to drive a real
logged-in browser (for example Playwright/Firefox) with the store session stored
as an encrypted GitHub secret. It is fragile, can break whenever the store or
its anti-bot page changes, and exposes a full account session to the workflow.
It is not included here.

## Optional metadata

Once the GitHub repository exists, consider adding these keys to
`package/metadata.json` before publishing:

```json
"Website": "https://github.com/<user>/NetDash",
"BugReportUrl": "https://github.com/<user>/NetDash/issues"
```

They appear in the widget's About dialog and in the generated AppStream metadata.
