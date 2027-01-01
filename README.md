<div align="center">
  <img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="112" alt="Aperture Grafik app icon">
  <h1>Aperture Grafik</h1>
  <p>Offline-first Android shift planner and earnings tracker for café and shift workers.</p>
  <p><a href="https://github.com/kotpers67-spec/aperture-grafik/releases/latest">Download for Android</a> · <a href="README.ru.md">Русский</a> · <a href="CONTRIBUTING.md">Contribute</a> · <a href="https://github.com/kotpers67-spec/aperture-grafik/issues">Report an issue</a></p>
  <p><a href="https://github.com/kotpers67-spec/aperture-grafik/releases/latest"><img alt="Latest GitHub release" src="https://img.shields.io/github/v/release/kotpers67-spec/aperture-grafik?label=release"></a> <a href="LICENSE"><img alt="GNU GPL v3" src="https://img.shields.io/badge/license-GPL--3.0-blue"></a> <img alt="Platform Android" src="https://img.shields.io/badge/platform-Android-3DDC84"> <img alt="Built with Flutter" src="https://img.shields.io/badge/Flutter-Dart-02569B"></p>
</div>

## Why Aperture Grafik?

Workers with rotating schedules often need to reconcile which shifts they worked, what they earned and when they will be paid. Aperture Grafik keeps these records together on the device, without requiring an account for the core workflow or a permanent internet connection. It is an independently maintained application, not an official employer or payroll system.

## Features

| Area | What it does |
| --- | --- |
| Shift planning | 3/3, 2/2, 5/2 and weekday patterns, overnight shifts, manual extra shifts, edit history and multiple workplaces. |
| Earnings | Advance and salary dates, payout projections, daily revenue, expenses and statistics (RUB). Estimates are not official payslips. |
| Daily use | Shift reminders, Android home-screen widgets, reports, themes and adjustable motion. |
| Accessibility | Russian and English onboarding, adaptive layouts, 48 dp touch targets and reduced-motion support. |
| Local data | SQLite storage, JSON export/import, app-lock settings and automatic backups before APK updates. |
| Optional integrations | AQSI portal/import and configurable import templates; desktop browser export prototype. |

## Install

1. Open [the latest GitHub release](https://github.com/kotpers67-spec/aperture-grafik/releases/latest).
2. Download the APK under **Assets** (not the source ZIP). Check the supplied checksum if present.
3. On Android, allow installation from the browser or file manager only when needed. Install **over** the existing APK if updating; do not uninstall or clear app data first.
4. Choose a language and work schedule. Export a backup from Profile before making major changes.

The latest published release at the time of this documentation update is [v0.6.11 (build 36)](https://github.com/kotpers67-spec/aperture-grafik/releases/tag/v0.6.11). Check the release page for the current version and release notes.

## Data, privacy and limitations

- Local schedules, earnings and revenue recommendations work offline. Diagnostics are optional and off until explicit consent; see [TELEMETRY.md](TELEMETRY.md) for the exact data flows, consent choices and opt-out.
- JSON backups are **not encrypted** and may contain private schedules and amounts. Export only to a trusted location; never attach a real backup to a public issue. Import validates the top-level schema before writing state. Before opening Android's installer, the updater saves a backup; installation is cancelled if that fails. The newest eight automatic backups are retained.
- The [desktop Chrome/Edge import prototype](browser-import/README.md) reads visible calendar data only on user action in an authorized portal tab. Amounts and coworkers must be reviewed manually. It does not retrieve session credentials or accept invitations. It exports a local JSON file; the app previews import and preserves omitted dates and offline records. Real AQSI compatibility has **not** been verified for v0.6.11.
- Contributions and bug reproductions should use synthetic records. Do not send employee information, invitations, passwords, tokens or financial documents.

## Build from source

Requirements: Flutter with Dart compatible with `pubspec.yaml` (Dart ^3.8.0; the maintained workspace used Flutter 3.44.4 / Dart 3.12.2), Android SDK and JDK 17. See the [Flutter installation guide](https://docs.flutter.dev/get-started/install).

```sh
git clone https://github.com/kotpers67-spec/aperture-grafik.git
cd aperture-grafik
flutter doctor
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

Debug APK: `build/app/outputs/flutter-apk/app-debug.apk`. Run on a connected device or emulator with `flutter run`. A self-built debug APK is not a signed official update. Never share signing keys or Android `key.properties`.

For the optional browser prototype (Node.js):

```sh
cd browser-import
node --test capture.test.mjs export.test.mjs
```

## Repository layout

| Directory | Responsibility |
| --- | --- |
| [lib/domain](lib/domain) | Models, schedules and finance rules |
| [lib/application](lib/application) | Riverpod state and use cases |
| [lib/data](lib/data) | SQLite repository |
| [lib/presentation](lib/presentation) | Material 3 screens and widgets |
| [lib/core](lib/core) | Notifications, update-related platform services, sync, theme, diagnostics and security |
| [android](android) | Android application and native integrations |
| [test](test) | Automated Dart/Flutter regression tests |
| [browser-import](browser-import) | Optional desktop import prototype and tests |

## Help maintain the project

See [CONTRIBUTING.md](CONTRIBUTING.md) for reproducible bug reports, development and pull requests, [SECURITY.md](SECURITY.md) for responsible disclosure, and [DESIGN.md](DESIGN.md) for design context. The source and release history are public under the [GNU General Public License, version 3](LICENSE). For optional financial support, see [SUPPORT.md](SUPPORT.md).

Aperture Grafik is an independent project. GitHub issue reports and contributions are welcome.
