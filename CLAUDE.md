# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

TemperAare is a Flutter mobile application that displays live temperature data for the Aare River in Olten, Switzerland. The app fetches temperature readings from a custom IoT sensor station and displays both air and water temperatures in a visual interface with historical charts.

## Architecture

The app uses a repository behind a thin service, loads chart data in fixed 7-day blocks, and draws its charts itself.

### Core Components

#### App Structure
- **lib/main.dart**: Entry point; wraps the app in `ErrorBoundary` and shows `HomeScreen` (three tabs)
- **lib/core/widgets/error_boundary.dart**: Catches errors in its subtree and shows a retry UI
- **lib/core/constants/**: `ChartConstants` (chart layout, colours, easing) and `UiConstants` (error screen)

#### Data Layer
- **services/temperature_repository.dart**: Interface: `data`, `isOffline`, `revision`, `changesSince`, `updateLatestData`, `loadDataForRange`
- **services/temperature_repository_impl.dart**: HTTP client against temperaare.ch, retries with backoff; returns raw readings (no filtering); shares its data in static fields
- **services/block_loader.dart**: Fetches aligned 7-day blocks at most once each, up to 4 in parallel, latest request first
- **services/block_codec.dart**: Compact binary encoding of one week of readings (web-safe arithmetic, no bit shifts)
- **services/block_store.dart**: `BlockStore` interface (encoded week by block index; never throws) plus `MemoryBlockStore`; `block_store_io.dart` (files) and `block_store_web.dart` (IndexedDB) are picked by `block_store_factory.dart`
- **services/block_cache.dart**: Serves complete weeks from the store, otherwise fetches them; stores only fully fetched weeks, raw
- **services/raw_readings.dart**: All raw readings received so far, with a revision counter and a log of changed time spans
- **services/data_filter.dart**: `findHidden` rules (port of the reference script) and incremental `DataFilter` that hides implausible water/air readings at display time
- **services/temperature_service.dart**: What the widgets call: `data` (filtered), `current(key, now)` (newest good reading; circles show "?" and "offline since" after 60 min), `isOffline`, `update`, `load`
- **models/data_loading_level.dart**: `DataRange` (start, end, `withBuffer`)

#### Presentation
- **screens/home_screen.dart**: Tabs, refresh timer, app lifecycle
- **widgets/data_chart.dart**: The chart area: time window, gestures, loading of visible blocks
- **widgets/chart_gesture_handler.dart**: Pan, pinch, vertical-drag and wheel zoom, inertia
- **widgets/temperature_chart.dart** + **temperature_chart_painter.dart**: One chart drawn with a `CustomPainter`; value axis easing
- **lib/core/utils/time_series.dart**, **size_config.dart**: Series helpers, responsive sizing

### Data Flow

1. **Latest data**: `update()` fetches `last=<interval>` at most every 10 s
2. **Chart data**: `load()` asks the block loader for the visible window plus a buffer; it requests `range=$start-$end` per missing block
3. **Cache**: the block cache answers complete weeks from device storage (files, IndexedDB on web) before any `range=` request; only fully fetched weeks are stored
4. **Filter**: raw readings are merged into `RawReadings`; `DataFilter` hides implausible water/air readings for display and recomputes only the spans that changed
5. **Errors**: the repository throws typed exceptions; the service turns them into `false`

## Development Commands

### Build & Run
```bash
flutter run                    # Run on connected device/emulator
flutter run -d chrome         # Run in web browser
flutter run -d android        # Run on Android device
flutter run -d ios           # Run on iOS device
```

### Build for Release
```bash
flutter build apk            # Build Android APK
flutter build ios            # Build iOS app
flutter build web            # Build web version
```

### Testing
```bash
flutter test                 # Run all tests
flutter test --exclude-tags network  # What CI runs: skips tests that call the live API
flutter test test/services/  # Run service layer tests
flutter test test/repositories/  # Run repository tests 
flutter test test/widget_test.dart  # Run widget integration tests
```

### Code Analysis & Formatting
```bash
flutter analyze              # Static analysis
flutter format .             # Format all Dart files
```

### Dependencies
```bash
flutter pub get              # Install dependencies
flutter pub upgrade          # Upgrade dependencies
flutter clean                # Clean build artifacts
```

## Releases
Releases follow the repo-infra v2 standard (oposs/repo-infra) with changelog fragments: every pull request adds a file under `CHANGES.d/{new,changed,fixed}/`, each English entry carrying exactly one `- de:` and one `- fr:` sub-bullet (see `CHANGES.d/README.md`); never edit `CHANGES.md` directly. *Create release PR* (`release-pr.yml`) builds the signed `.aab`, `.ipa` and the per-language store notes through `release-build-local.yml`; merging the release pull request runs `release-publish.yml`, whose `publish-stores-local.yml` hands them to Google Play production and App Store review via `fastlane/Fastfile`. Build scripts, the notes tool (`whatsnew.dart`) and helpers live in `tool/release/`. The version is `version: X.Y.Z` in `pubspec.yaml` (no `+N`); the build number is `major*10000 + minor*100 + patch`. repo-infra pieces are called at `@v2` and never copied or edited.

## Key Dependencies
- `material_ui: ^1.14.0` - Material widgets (replaces the deprecated `package:flutter/material.dart` since Flutter 3.47)
- `time_axis_ticks` (path: `packages/time_axis_ticks`) - Calendar-aware time-axis ticks and labels; the charts themselves are drawn with a `CustomPainter` (`temperature_chart_painter.dart`), no charting library
- `http: ^1.7.0` - HTTP client for API calls
- `intl: ^0.20.3` - Internationalization and date formatting
- `url_launcher: ^6.3.3` - Launch URLs in external browser
- `flutter_markdown_plus: ^1.1.0` - Markdown rendering for the info tab

## Development Notes

### API Integration
- Uses temperaare.ch REST API with hardcoded authorization token in `temperature_repository_impl.dart`
- Supports both `last=$interval` and `range=$start-$end` parameters for different data fetching strategies
- Handles HTTP 200 (data), 204 (no content), timeout, and error responses
- Implements retry logic with exponential backoff for reliability

### UI Design Patterns
- Uses backdrop blur effects extensively with `BackdropFilter`
- Responsive design with SizeConfig utility based on screen dimensions
- Three-tab bottom navigation (current temp circles, historical charts, info text)
- Background image overlay with semi-transparent containers
- Accessibility features including semantic labels and live regions

### Data Management
- Progressive loading with intelligent range management
- 10-second minimum refresh interval for latest data fetching
- Lifecycle-safe setState calls prevent memory leaks
- HTTP responses handle both 200 (data) and 204 (no new content) status codes
- Date/time data stored as DateTime objects, numeric values as doubles

### Testing Infrastructure
- Tests tagged `network` call the live temperaare.ch API; CI excludes them
- `test/mocks/mock_temperature_repository.dart` stands in for the repository
- Widget tests covering UI flows and accessibility

### Code Quality
- Flutter analyze passes with no issues
- All magic numbers extracted to constants
- Proper error boundaries and exception handling
- Clean separation of concerns across architectural layers