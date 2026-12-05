<p align="center">
  <img src="Resources/icon.png" width="112" height="112" alt="Risubs icon" />
</p>

<h1 align="center">Risubs</h1>

<p align="center">
  A native macOS subscription and renewal tracker built with SwiftUI and AppKit.
</p>

## Features

- **Subscription & Trial Tracking**: Organize active plans, free trials, paused, and cancelled subscriptions by category or account email.
- **Multi-Currency Spend Summary**: View monthly, yearly, and per-currency totals in your preferred display currency. Exchange rates are fetched on demand when adding or editing a foreign-currency plan and saved locally.
- **Native macOS Reminders**: Schedules local `UNUserNotificationCenter` alerts (customizable reminder time and lead days) so notifications continue firing after the app is closed—no background agent required.
- **Site Icons & Quick Presets**: Includes presets for common services and caches site icons locally when entering a website URL.
- **Local JSON Storage & Backups**: Stores everything in `~/Library/Application Support/Risubs/` with one-click JSON export, merge import, and full restore.

Upcoming shows charges due today and over the following 29 days, grouped by billing currency. Potential first trial charges appear separately. Set cancellation notice in the subscription editor to see the deadline and receive an alert when reminders are enabled.

Price and billing-cycle changes appear in the editor’s Price History with the save date and annual difference for same-currency edits. Use a row’s context menu to export its next renewal or trial end as an all-day calendar event. The More menu exports dates for the visible list.

## Requirements

- macOS 14.0 (Sonoma) or later
- Xcode with Swift 6 toolchain (required for SwiftUI macros and `iconutil`)

## Build & Install

Build a signed app bundle at `dist/Risubs.app`:

```bash
./scripts/build-app.sh
```

Build and install directly into `/Applications/Risubs.app`:

```bash
./scripts/build-app.sh --install
open /Applications/Risubs.app
```

> **Note:** macOS notifications require launching the packaged `.app` bundle (`dist/Risubs.app` or `/Applications/Risubs.app`) rather than running the raw executable via `swift run`.

## Testing

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

## Project Structure

```text
Sources/
  RisubsCore/        # Pure Swift models, date math, billing calculator, reminder planner, local JSON store
  RisubsApp/         # SwiftUI + AppKit desktop app, icon & exchange-rate services, notification manager
Tests/
  RisubsCoreTests/   # Swift Testing suite for RisubsCore
Resources/
  Info.plist         # App bundle metadata
scripts/
  build-app.sh       # Release build, icon generation, ad-hoc codesign, optional /Applications install
  generate-icon.swift
```

## Data & Network

All subscription data and cached icons stay on disk at `~/Library/Application Support/Risubs/`. The app only makes network requests when you explicitly add, edit, or refresh a subscription's website icon or foreign exchange rate (`open.er-api.com`, fallback `frankfurter.dev`).
