# Contributing

Use `feature/phase-3` for Phase 3 milestones. Keep Phase 2 maintenance on `release/phase-2`. Promote verified work to `main` through normal Git history.

- macOS 14 or later with a Swift 6 toolchain and macOS SDK. From `macos/`, run `./scripts/test.sh` and `MINK_PROFILE=dev ./scripts/build-app.sh`.
- Android uses JDK 21, platform 36 and the Gradle wrapper. Run `./gradlew testDebugUnitTest lintDebug assembleDebug` in `android-native/`.
- Web uses Node 22 in CI. Run `npm ci`, then `npm run dev` for local development. The release checks are `npm test && npm run build && npm run verify`.

Copy `.env.example` to `.env` for approved web client configuration. Omit it for offline development. The macOS dev profile ignores production configuration.
