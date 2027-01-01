# Contributing to Aperture Grafik

Thank you for helping improve this independent Android project. Contributions in English or Russian are welcome.

## Report issues

Check the [existing issues](https://github.com/kotpers67-spec/aperture-grafik/issues) first. Include the app version/build, Android version, affected area, steps to reproduce, expected and actual behavior. Use fictitious workplaces, shift dates and amounts. Redact identifying information from screenshots; never upload real backups, portal links containing invitations or login data. For vulnerabilities, follow [SECURITY.md](SECURITY.md).

## Develop locally

Follow the [build instructions](README.md#build-from-source). Fork and branch from current `main`, keep changes focused, and run:

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

If changing the browser prototype, run `node --test capture.test.mjs export.test.mjs` from `browser-import`.

Add regression coverage for new behavior. For shift, import, persistence or update changes, cover overnight dates, missing versus zero amounts, duplicate imports, offline records and backup/restore. Do not use real accounts or production diagnostic events in tests. For UI changes, include sanitized screenshots and check small screens, large text, light/dark themes and reduced motion.

## Open a pull request

Describe the problem, solution, tests actually run and any limitations. Keep generated APKs, signing keys, credentials and personal information out of source changes. Note any data migration or compatibility changes. Contributions are provided under the repository's existing [GPL v3 license](LICENSE); do not submit material you cannot license.

Please keep discussions constructive. Reviews and releases are performed by the project maintainer; response times are not guaranteed.
