# VitaLink

Continuous glucose/vitals monitoring across Apple Watch, Wear OS, and Dexcom CGM, with automated
emergency escalation and a future AI-powered emergency co-pilot for caregivers.

See [`docs/PRODUCT_PLAN.md`](docs/PRODUCT_PLAN.md) for the full product/technical plan, including
architecture, regulatory posture, and the phased roadmap. §10 of that document tracks exactly
what's implemented so far.

## Status

**Phase 1 (in progress):** local event quick-logging (meals, insulin, exercise, symptoms) with
offline-first SQLite storage. This is the foundation the future AI co-pilot and emergency
escalation flows will build on top of.

## Getting started

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

Requires the Flutter SDK (stable channel). See [flutter.dev](https://docs.flutter.dev/get-started/install)
for setup instructions.

## Branching strategy

This repo follows a lightweight Gitflow model:

- `main` — always releasable; protected, updated only via PRs merged from `develop` (or hotfixes).
- `develop` — integration branch for completed features; protected, requires passing CI to merge.
- `feature/*` — one branch per feature or unit of work, branched from `develop`, merged back via PR.

All PRs into `main` and `develop` must pass the CI workflow (`flutter analyze` + `flutter test`)
defined in [`.github/workflows/flutter_ci.yml`](.github/workflows/flutter_ci.yml) before merging.
