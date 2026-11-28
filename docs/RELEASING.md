# Releasing MINK

The default `main` branch holds verified stable code. Maintain Phase 2 on `release/phase-2` and milestone work on `feature/phase-3`. Fast-forward or merge after acceptance. Preserve published tags and use draft releases before approving a public release.

## Versions

`macos-v1.1.0-phase.2` identifies the macOS Phase 2 checkpoint. Its bundle version is 1.1.0, with a numeric build number above the previous installation. For future builds set `BUILD_NUMBER` explicitly and increase it. Android and web currently use 2.0.0 from `package.json`; Android calculates its version code from major × 10000 + minor × 100 + patch. A macOS tag does not imply Android or web feature parity.

## macOS artifacts

Run the macOS tests and build from the verified tag. Set `SIGN_IDENTITY` to the Developer ID Application identity, use `./scripts/build-app.sh` and `./scripts/make-dmg.sh`, then call `./scripts/notarize.sh PATH_TO_DMG` with a configured notarytool Keychain profile. Attach the DMG to verify the app and Applications link. Check the stapled ticket and Gatekeeper. Generate SHA-256 checksums before draft upload. Ad-hoc packages carry a Test suffix and are for local verification.

Optional ZIP packaging uses `ditto -c -k --sequesterRsrc --keepParent MINK.app MINK.zip`. A public ZIP needs its own notarized, stapled application bundle.

## Android and web artifacts

The Android workflow builds a test APK or a signed release APK and AAB. A verified `android-v*` tag on the Phase 2 release history can request signed artifacts without publishing them. A release requires the historical signing key in Actions Secrets and the verified release certificate fingerprint. The workflow checks the APK before artifact promotion. Use the APK for direct installation. Compare version code and certificate against the previous public release and run an upgrade test before publishing.

The manual web release workflow tests and packages the tagged static build and creates a draft. GitHub Pages still deploys via its existing workflow and trigger setting. The project-path deployment preserves the original PWA ID. The renamed Pages URL currently serves the previous main deployment. Promote the updated web build after verification. Use `npm run build && npm run verify` to build for self-hosting.

## Draft verification and rollback

Confirm platform compatibility, launch or update on a supported system, verify signatures and checksums, and attach reviewed artifacts to the draft. Release publication is separately approved. Quit MINK before rollback. Restore the backed-up app bundle first and leave the user database in place when the schema is compatible. If restoring the data is necessary, archive the current database and WAL, then restore the consistent SQLite backup while MINK is closed. Restore preferences only if needed. Keychain credentials stay in the system Keychain.

## Future updater

Sparkle 2 is a candidate for the existing SwiftPM-built AppKit bundle after the Developer ID and notarization pipeline is operational. Embed and sign the framework and helpers, use a stable HTTPS appcast linked to immutable notarized installers, and sign the updates and feed with managed EdDSA keys. Keep stable and opted-in prerelease feeds separate, and omit the updater from MINK Dev. Test signed upgrades and reject modified artifacts before activation. [Sparkle setup](https://sparkle-project.org/documentation/) · [Publishing updates](https://sparkle-project.org/documentation/publishing/)

The manual notarized macOS workflow uses the `macos-release` environment. Configure its Developer ID identity and PKCS#12 certificate secrets (`MACOS_SIGN_IDENTITY`, `MACOS_CERTIFICATE_BASE64`, `MACOS_CERTIFICATE_PASSWORD`) and App Store Connect notarization secrets (`MACOS_NOTARY_KEY`, `MACOS_NOTARY_KEY_ID`, `MACOS_NOTARY_ISSUER`). Limit that environment to trusted release refs and require review where available. New manually dispatched workflows need to be present on the default branch before GitHub exposes them.
