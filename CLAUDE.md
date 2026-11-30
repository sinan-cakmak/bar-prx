# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

A SwiftPM macOS menu bar app for inspecting selected hosts in a dedicated debug client, mocking responses and testing CORS. Settings live in one SwiftUI menu bar popup.

## Commands

```bash
# Build (debug)
swift build

# Build release + assemble MITMMenuBar.app bundle
./build.sh

# Run the raw binary
.build/release/MITMMenuBar        # or .build/debug/MITMMenuBar

# Run the app bundle
open /Applications/MITMMenuBar.app
```

Run `swift test` for routing and addon regression tests.

Install the capture engine with `brew install mitmproxy`. The app leaves system proxy settings alone.

## Architecture

Swift files are under `Sources/MITMMenuBar/`.

- **`MITMMenuBarApp.swift`** — Hosts the menu bar popup and status icon. The app delegate stops the owned capture process on quit.
- **`MenuContentView.swift`** — Host selection, capture and browser controls, and the existing live response rule editor.
- **`OverridesStore.swift`** — `ObservableObject` owning override rules + `corsBypass`, persisted to `~/.mitmmenubar/overrides.json`. Also holds `OverridePaths`, the `OverrideRule` model, and the **embedded Python addon** (`addonScript`) written to `~/.mitmmenubar/response_override.py` on launch.
- **`CaptureScope.swift`** — Validated exact hostnames generate the browser PAC and the mitmproxy inspection filter.
- **`MitmwebManager.swift`** — Launches a loopback mitmweb child, verifies its PAC and session token, and only stops that child. Chrome uses a separate debug profile for each host selection.

### The mitmproxy addon (`OverridesStore.addonScript`)
The Swift app and a Python addon share `~/.mitmmenubar/overrides.json`. The addon re-reads that file (mtime-cached) on each request, so **rule/CORS edits apply live without restarting mitmweb** — only changes to the addon *code* need a console restart (mitmproxy hot-reloads `-s` scripts on file change, which the app rewrites at launch). The addon: short-circuits matching requests in the `request` hook (upstream never contacted), answers CORS preflight `OPTIONS`, always adds CORS headers to mocks, and — when `corsBypass` is on — injects CORS headers into all passed-through responses in the `response` hook. Origin is reflected (not `*`) so credentialed requests work.

### Gotchas
- Capture becomes ready after the listener returns the current session’s PAC. A different process on port 8080 cannot satisfy the readiness check.
- Both the PAC and the HTTPS inspection filter must come from the same `CaptureScope`.
- macOS proxy settings are read only to detect a legacy manual proxy left enabled.

### Configuration
- **In-app:** capture hosts and console port persist in `UserDefaults`.
- **Loopback listener:** port 8080 serves selected traffic and the `/capture.pac` setup URL.

## Notes

- `Package.swift` excludes `Resources/Info.plist` from the build; `build.sh` copies it into the `.app` bundle. `LSUIElement = true` in Info.plist is what makes it an accessory (no dock icon) under the SwiftUI lifecycle. Bundle identifier is `com.local.MITMMenuBar`.
- Info.plist still carries a stale `NSAppleEventsUsageDescription` about controlling Warp; the app no longer uses AppleEvents/Warp.
