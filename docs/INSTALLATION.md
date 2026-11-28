# Install MINK

## macOS

For an Apple silicon Mac running macOS 14 or later, choose a notarized Apple silicon DMG from [Releases](https://github.com/Ayush8311/mink/releases). Open the image, drag MINK to Applications, and open it from Applications. If upgrading, quit the old app first. Replace the bundle while keeping your existing Application Support data.

You can use MINK locally or sign in when sync is configured. Allow notifications in System Settings if you want reminders. Test builds are ad-hoc signed, and macOS may block downloaded copies. Wait for a notarized package for ordinary installation.

## Android

Download the signed APK from Releases, open it, and allow your browser or file manager to install from that source if Android asks. Install MINK and open it. You can revoke installation permission for that source afterward.

For updates, install over the existing app. Export a backup first when moving from the 1.x app to the native Android app. If older records are missing, use Settings → Data → Restore from previous version. Android requires the same signing key and application ID. If Android refuses the update, keep the existing app and data while resolving the signing or version mismatch. Debug builds have a separate ID and cannot update the production app. AAB files are intended for store distribution.

## Web

Open [the hosted app](https://ayush8311.github.io/mink/) in your browser. Use the same browser profile and origin for local data. Export a backup before changing browser profiles or clearing site data. If an older home-screen shortcut still opens the former project path, open the new URL in the same browser profile and reinstall the shortcut from there.
