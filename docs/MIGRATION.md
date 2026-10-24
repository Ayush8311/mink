# Migration: MINK 1.x (Capacitor) → 2.0 (native)

MINK 2.0 replaces the Capacitor app **in place**: same application id
(`com.ayush8311.habit`), same release signing key, higher `versionCode` (1.0.1 =
10001, 2.0.0 = 20000). Android therefore installs it as an update over 1.0.1 and
keeps the app's private storage, which is where the 1.x data is.

## Where the 1.x data is

1.0.1 saved its whole state in the WebView's LocalStorage and, after every save
(including the save on every launch), mirrored it to Android SharedPreferences via
`@capacitor/preferences` (`src/data/nativeMirror.js`):

- file `shared_prefs/CapacitorStorage.xml`
- key `habit.state.v1`
- value `{"savedAt": <ms>, "raw": "<state JSON>"}`

The mirror shipped with the first Android release, so every 1.x install that was
opened at least once has it. The native app reads this file directly; it does not
read the WebView's LocalStorage.

## What happens on the first launch of 2.0

`LegacyImporter.runAtLaunch()` runs before any screen is shown (`AppContainer.ready()`):

1. If the import already ran (`meta: legacy.imported`), nothing happens.
2. If there is no 1.x data, this is a new install: the default habits are created
   and the copy is marked *pristine*.
3. Otherwise the 1.x state is parsed with the same validation as the web app
   (`BackupFormat.parse`: bad or duplicate entries are dropped, unknown lists become
   "no list", invalid dates and times are removed, only known preference values are
   kept) and written to Room **in one transaction together with the "done" marker**.

Safety properties (each covered by `LegacyImporterTest`):

- **All or nothing.** An interrupted import leaves no marker and simply runs again
  at the next launch.
- **Never duplicates.** Only records whose id isn't in Room yet are inserted;
  re-running adds nothing and never overwrites a record edited since.
- **Never touches the source.** `CapacitorStorage.xml` is not modified or deleted, so
  the import can be repeated (Settings → Data → **Restore from previous version**).
- **Never wins over the cloud.** Imported rows get `updatedAt = 1`, so if the same
  record already exists in the user's account (e.g. synced from the web), the cloud
  copy wins.
- **Doesn't delete completed tasks.** Task retention starts counting at the moment of
  the upgrade (`retentionSince`), so old completed tasks are not deleted on first
  launch.
- **Unreadable data is reported, not guessed.** A corrupt state, or one written by a
  newer schema version, is left alone and reported; nothing is half-imported.

After the import the data is local-only, exactly as in 1.x, until the user signs in;
the first sign-in merges it into the account (see [SYNC.md](SYNC.md), owner check).

## Web app users

The web app keeps its LocalStorage data. When it signs in for the first time, its
existing data is merged into the account the same way (untouched default habits are
dropped if the account already has data). Moving data between apps without an
account still works through Export / Import backup.

## Verifying a migration

- Unit tests: `./gradlew testDebugUnitTest --tests '*LegacyImporterTest'`.
- On a device, with debug builds (the Capacitor and native debug builds share the id
  `com.ayush8311.habit.debug` and the local debug key, so the native one installs
  over the Capacitor one exactly like the release does):
  1. build and install 1.0.1's debug APK (`git worktree add /tmp/mink-101 v1.0.1`,
     then `npm ci && npm run android:debug` there), add habits, check-ins and data;
  2. `adb install -r android-native/app/build/outputs/apk/debug/app-debug.apk`;
  3. open the app: everything from step 1 is there; Settings → Data shows the counts.
- Never test on a phone whose real 1.x data matters without an exported backup.

## Recovery

| Problem | What to do |
|---|---|
| Something from 1.x is missing after the upgrade | Settings → Data → **Restore from previous version** re-reads the untouched 1.x data and adds anything missing. |
| "The saved data from mink 1.x couldn't be read" | The 1.x data is still on the phone, untouched. Export what 2.0 has, then report the problem; a fixed build can import it later. |
| Need to go back to 1.x | Android can't downgrade an app. Export a backup in 2.0, uninstall, install 1.0.1, Import backup. 1.0.1 has no tasks, lists or newer settings, so only habits and check-ins come back. Uninstalling deletes the 1.x mirror too. |
| Update refused ("App not installed", package conflicts) | The APK isn't signed with the MINK release key (see [ANDROID.md](ANDROID.md)). Never ask users to uninstall to work around this: it deletes their data. |
