# TemperAare

[![CI](https://github.com/oetiker/Temp-Aar-atur/actions/workflows/ci.yml/badge.svg)](https://github.com/oetiker/Temp-Aar-atur/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/oetiker/Temp-Aar-atur)](https://github.com/oetiker/Temp-Aar-atur/releases/latest)

Live temperature tracking for the Aare River in Olten, Switzerland.

## Overview

TemperAare is a Flutter mobile application that displays live temperature data for the Aare River in Olten. The app fetches temperature readings from a custom IoT sensor station and displays both air and water temperatures in a visual interface with historical charts.

<img src="docs/screenshot.png" alt="TemperAare showing the current air and Aare temperature over a photo of Olten" width="300">

## Install

- iPhone and iPad: [App Store](https://apps.apple.com/ch/app/temperaare/id1470201037)
- Android: [Google Play](https://play.google.com/store/apps/details?id=ch.oetiker.temp_aar_ature)

## Features

- **Real-time Temperature Data**: Live air and water temperature readings
- **Interactive Charts**: Historical temperature data with zoom and pan navigation
- **Progressive Data Loading**: Intelligent data fetching for smooth chart navigation
- **Multilingual Support**: Available in German, English, and French
- **Responsive Design**: Optimized for both portrait and landscape orientations

## Development

### Prerequisites

- Flutter SDK (latest stable version)
- Dart SDK
- Android Studio / Xcode for platform-specific development
- Git

### Setup

```bash
# Clone the repository
git clone https://github.com/oetiker/Temp-Aar-atur.git
cd Temp-Aar-atur

# Install dependencies
flutter pub get

# Run the app
flutter run
```

### Testing

```bash
# Run the tests (the ones tagged network call the live API)
flutter test

# Run static analysis
flutter analyze

# Format code
dart format .
```

## Releasing

A release is two clicks in GitHub. Merging the release pull request puts the
new version on Google Play (production, all users) and submits it to App Store
review, released automatically once Apple approves it.

1. **Every pull request adds a changelog fragment** under `CHANGES.d/new/`,
   `CHANGES.d/changed/` or `CHANGES.d/fixed/`. Each entry is written in
   English, with one German and one French translation:

   ```markdown
   - Charts load faster when zooming out to a year.
     - de: Diagramme laden beim Herauszoomen auf ein Jahr schneller.
     - fr: Les graphiques se chargent plus vite en vue annuelle.
   ```

   The entries become the "What's new" text in the stores, so write them for
   app users. [CHANGES.d/README.md](CHANGES.d/README.md) explains the file
   names; CI refuses an entry without both translations and notes longer than
   Google Play's 500 characters per language.
2. **Dispatch *Create release PR*** under Actions and choose the release type
   (bugfix, feature or major). It rolls the fragments into `CHANGES.md`, sets
   the version in `pubspec.yaml`, builds the signed Android App Bundle and
   App Store package, and opens the release pull request.
3. **Merge the release pull request.** *Publish release* tags it, uploads the
   bundle to Google Play and the package to App Store Connect with the notes
   for each listing language (English where a translation is missing), and
   then publishes the GitHub release.

Apple's review runs after the GitHub release is public. Its result arrives by
email and shows in App Store Connect under the app's version; a rejection is
answered there, and the fix goes out as the next release.

The build number is `major*10000 + minor*100 + patch` (1.9.0 is 10900), the
same on both stores. The build scripts are in `tool/release/` and the store
lanes in `fastlane/Fastfile`; both run on a Mac too, with the secrets the
workflows take from the repository settings in the environment.
