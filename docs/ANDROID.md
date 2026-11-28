# Android app: builds, signing and releases

The Android app (MINK 2.0) is the native project in `android-native/`. The older
Capacitor project in `android/` built MINK 1.x and is kept only to rebuild 1.x.

## Identity and versioning (must not change)

| | Value | Where |
|---|---|---|
| Application id | `com.ayush8311.habit` | `android-native/app/build.gradle.kts` (`applicationId`) |
| Signing key | The MINK release key, certificate SHA-256 `25:E0:43:05:DE:F2:6B:55:FE:C1:3C:25:DF:18:08:A5:DE:07:DC:2D:80:22:CE:75:59:99:CF:7E:05:80:2B:DC` (`CN=Habit`) | repository secrets / a local `keystore.properties` |
| versionName | `package.json` `version` | read by Gradle |
| versionCode | `MAJOR×10000 + MINOR×100 + PATCH` (1.0.1 → 10001, 2.0.0 → 20000) | computed by Gradle |
| minSdk / targetSdk | 24 (Android 7.0) / 36 | `build.gradle.kts` |

Android installs an update only if the application id and the signing certificate
are the same and the versionCode is higher. Changing either of the first two, or
losing the key, means existing users can't update: they would have to uninstall,
which deletes their on-phone data. Never create a new keystore for MINK.

Bump the version only with `npm version X.Y.Z --no-git-tag-version` (web and Android
follow `package.json`). MINOR and PATCH must stay below 100.

## Build variants

| Variant | Id | Signed with | Minified | Use |
|---|---|---|---|---|
| `debug` | `com.ayush8311.habit.debug` ("mink debug") | local debug key | no | development; installs next to the real app |
| `staging` | `com.ayush8311.habit.staging` ("mink staging") | local debug key | yes (R8 + resource shrinking, not debuggable) | release-like testing and performance measurements without the release key |
| `release` | `com.ayush8311.habit` | **MINK release key only** | yes | what users install |

`assembleRelease` stops with an error if release signing isn't configured; it never
produces an unsigned or debug-signed "release".

## Local setup (once)

1. Android Studio (or the command-line tools) with **Android SDK 36** and
   **Build-Tools 36**; JDK 21. `android-native/local.properties` (git-ignored) holds
   `sdk.dir=…` (Android Studio writes it).
2. `.env` in the repository root with the Supabase URL and publishable key
   (copy `.env.example`; see [SUPABASE.md](SUPABASE.md)). Without it the app builds
   with sync switched off (Settings shows sign-in as unavailable).

## Local builds

```bash
cd android-native
./gradlew testDebugUnitTest      # 55 JVM unit tests (Robolectric): sync, migration, settings, tasks, widgets
./gradlew lintDebug              # Android lint (report: app/build/reports/lint-results-debug.html)
./gradlew assembleDebug          # app/build/outputs/apk/debug/app-debug.apk
./gradlew assembleStaging        # app/build/outputs/apk/staging/app-staging.apk
../scripts/check-widget-classes.sh app/build/outputs/mapping/staging/mapping.txt   # R8 kept both widget types
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

From the repository root, `npm test` runs the web tests (the web sync model shares
the rules).

## Signing

The release key is the existing `habit-release.jks` (PKCS12, alias `habit`). Gradle
reads the signing values from, in order:

1. environment variables `HABIT_KEYSTORE_FILE`, `HABIT_KEYSTORE_PASSWORD`,
   `HABIT_KEY_ALIAS`, `HABIT_KEY_PASSWORD` (used by CI);
2. `android-native/keystore.properties`, or else `android/keystore.properties`
   (git-ignored):

   ```properties
   storeFile=/absolute/path/to/habit-release.jks
   storePassword=…
   keyAlias=habit
   keyPassword=…
   ```

Check a keystore and password **without printing the password** (it is read from an
environment variable you set in your shell):

```bash
read -rs KS_PW && export KS_PW      # type the password; nothing is shown
keytool -list -v -keystore /path/to/habit-release.jks -storepass:env KS_PW | grep SHA256:
# must print the certificate above; "keystore password was incorrect" means it doesn't open
shasum -a 256 /path/to/habit-release.jks   # compare with the CI log line "Keystore file SHA-256"
unset KS_PW
```

Never commit a keystore, `keystore.properties`, or a password; never paste them into
an issue, a log or a chat. Back up the keystore file and its password in a password
manager.

### Building a release locally

With signing configured as above:

```bash
cd android-native && ./gradlew assembleRelease
ANDROID_HOME=~/Library/Android/sdk EXPECTED_CERT=25:E0:43:05:DE:F2:6B:55:FE:C1:3C:25:DF:18:08:A5:DE:07:DC:2D:80:22:CE:75:59:99:CF:7E:05:80:2B:DC \
  ../scripts/android-apk.sh package release app/build/outputs/apk/release/app-release.apk /tmp/mink-apk
```

The second command copies the APK under its release name with a `.sha256` and
checks the signature, the certificate, the package name, the version and that it
isn't debuggable.

## CI: `.github/workflows/android-native-apk.yml`

| Trigger | Builds | Publishes |
|---|---|---|
| Push of a version tag `vX.Y.Z` | signed release | `habit-vX.Y.Z.apk` + `.sha256` attached to the release created by `release.yml` |
| Actions → *Android APK (native)* → Run workflow → `debug` | debug | workflow artifact `mink-android-debug` |
| … → `release` | signed release | workflow artifact `mink-android-release` only |

Every run: `npm ci`, web tests, native unit tests and lint, build, the R8 widget-class
check (release), then `scripts/android-apk.sh` verification; a second job downloads the artifact and
verifies it again. Release runs fail (never fall back) when a signing secret, the
certificate variable or the Supabase values are missing, when the password doesn't
open the keystore, or when the APK's certificate isn't the MINK one. The log prints
the keystore **file's** SHA-256 (not a secret) to compare with a local copy.

Repository configuration (Settings → Secrets and variables → Actions):

| Name | Kind | Value |
|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | secret | `base64 -i habit-release.jks` (macOS) / `base64 -w0 …` (Linux) |
| `ANDROID_KEYSTORE_PASSWORD` | secret | keystore password |
| `ANDROID_KEY_ALIAS` | secret | `habit` |
| `ANDROID_KEY_PASSWORD` | secret | key password |
| `ANDROID_SIGNING_CERT_SHA256` | variable | the certificate fingerprint above |
| `VITE_SUPABASE_URL` | variable | `https://<ref>.supabase.co` |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | variable | the publishable key (public; never a secret key) |

Because the alias `habit` is a secret, GitHub masks the word "habit" in logs, so file
names show as `***-v2.0.0.apk` there; artifacts and release files keep their names.

`.github/workflows/android-apk.yml` (Capacitor 1.x) now runs only by hand.

## Release procedure

1. **Prerequisites.** The four signing secrets open the MINK keystore and produce the
   certificate above (prove it with a manual `release` run of the workflow first: its
   verify step must say "Signed with the Habit release key."). The Supabase variables
   are set. All tests pass locally.
2. Write the notes in `.github/release-notes/vX.Y.Z.md` (copy the previous file's
   sections; for 2.0 explain the in-place update and sign-in).
3. `npm version X.Y.Z --no-git-tag-version`, commit, merge to `main`, push.
4. Optional dry runs: Actions → *Release* → Run workflow with `vX.Y.Z`; Actions →
   *Android APK (native)* → Run workflow → `release`.
5. `git tag -a vX.Y.Z -m "MINK vX.Y.Z" && git push origin vX.Y.Z`.
   `release.yml` publishes the release (web build and notes);
   `android-native-apk.yml` attaches `habit-vX.Y.Z.apk`.
6. Check the release: download the APK and its `.sha256`, run
   `scripts/android-apk.sh verify release <dir>` with `TAG=vX.Y.Z` and
   `EXPECTED_CERT=…`, then install it **over** the previous version on a test phone
   (`adb install -r`): it must update without uninstalling and keep the data.
7. Tags are never reused or moved. A fix after a release gets the next patch version.

## Installing on a phone

Download `habit-vX.Y.Z.apk` from the release's assets on the phone and open it
(allow "install unknown apps" for the browser or file manager when asked). A newer
version installs over the existing app and keeps all data, including when updating
from 1.x.
