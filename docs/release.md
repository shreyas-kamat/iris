# Releasing Iris

Application ID (Android) and bundle ID (iOS): **`com.iflotech.iris`**. Both are permanent once the
first build is uploaded.

## Android upload key (once)

Generate the key outside the repository and keep a backup somewhere safe. Losing it means going
through Google's upload-key reset.

One line, in **PowerShell**:

```
keytool -genkeypair -v -keystore "$env:USERPROFILE\iris-upload.jks" -alias upload -keyalg RSA -keysize 2048 -validity 10000
```

In **Git Bash**, use `"$USERPROFILE/iris-upload.jks"` for the path. In the old `cmd.exe` it is
`%USERPROFILE%\iris-upload.jks`; that form is taken literally anywhere else and fails with
"path not found". keytool asks for a password and for your name and organisation. The password
protects the key, so pick a strong one and store it in a password manager with the file.

Create `android/key.properties` (git-ignored, as are `*.jks` and `*.keystore`):

```
storeFile=C:/Users/<you>/iris-upload.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

`storeFile` may be absolute or relative to `android/`. Without `key.properties`, a release build
falls back to the debug key so `flutter run --release` still works, but Google Play rejects it.

## Build

```
flutter build appbundle --release      # Play Console: upload build/app/outputs/bundle/release/app-release.aab
flutter build apk --release            # sideloading and emulator checks
```

Raise the build number in `pubspec.yaml` (`version: 1.0.0+N`) for every upload; Play needs a new
`+N` each time.

Use Play App Signing when asked. Google then holds the app-signing key and the key above is only
the upload key.

## Store listing assets

- `store/play-icon-512.png`: the Play Console app icon (512 x 512, opaque).
- The App Store icon is in `ios/Runner/Assets.xcassets/AppIcon.appiconset/` (1024 x 1024, with
  dark and tinted variants for iOS 18).

## iOS

Iris has not been built for iOS yet; every device check so far was on an Android emulator. It
needs a Mac or a cloud build service, and an Apple Developer account, to build, sign and upload.
The project is set up for it: bundle ID, icons, `ITSAppUsesNonExemptEncryption = false` (the app
only uses standard HTTPS), a Local Network usage string, and `PrivacyInfo.xcprivacy` (no tracking
and no data collected).

## Permissions the store forms must match

- **Internet.** To reach the user's own Hermes server.
- **Local network (iOS).** To reach a server on the same Wi-Fi or tailnet.
- **Microphone.** Only when the person taps the mic to dictate; the clip goes to their own server for
  speech-to-text and is not kept. Android declares `RECORD_AUDIO`; iOS has a microphone usage string.
- **Photos and files.** Chosen through the system picker, so Android needs no storage permission; iOS has a
  photo library usage string.
- Nothing else: no camera, location or contacts. Notifications only for an ongoing voice call's own notification. QR pairing was dropped
  for 1.0 because no screen used it; if it returns, the camera permission and its usage string come
  back with it, along with the privacy policy and support wording.

Phase 6 adds none: deleting, pinning, branching and the prompts use the existing network permission only.

## Phase 8: voice

- **Android permissions added:** `FOREGROUND_SERVICE` and `FOREGROUND_SERVICE_MICROPHONE` (a call keeps running
  in the background), `POST_NOTIFICATIONS` (the call's notification, asked once), `WAKE_LOCK` (the call screen
  keeps the screen on), `MODIFY_AUDIO_SETTINGS` (the speaker and earpiece), and `BLUETOOTH_CONNECT` (headsets).
  `RECEIVE_BOOT_COMPLETED` from the foreground-service plugin is removed: a call never restarts after a reboot.
- **iOS:** the `audio` background mode. The microphone usage string already exists. `permission_handler` needs
  `PERMISSION_MICROPHONE=1` in the Podfile's `GCC_PREPROCESSOR_DEFINITIONS`, or it reports the microphone as
  denied; add it when the iOS project is first built.
- **Data safety:** audio. Voice and dictation clips go to the user's own server and are not collected or stored
  by Iris. GPT-Live is not in the build (add `--dart-define=IRIS_GPT_LIVE=true` to put it back; its audio then goes from the phone to OpenAI).
- **Privacy policy:** the voice paragraphs in `site-src/src/pages/Privacy.tsx` (effective 19 October 2026).
- Still to check on a device (Phase 8 Task 18): earpiece routing, echo cancellation during playback, the iOS
  audio session after playback setup, and `flutter_webrtc` with the audio route for GPT-Live.

## Phase 9.2: push notifications (Android)

- **Android permissions added:** `FOREGROUND_SERVICE_REMOTE_MESSAGING` (with notifications on, the shared foreground
  service holds Iris's own connection to the server; no Google services), `VIBRATE` (from
  `flutter_local_notifications`). `RECEIVE_BOOT_COMPLETED` is back: with notifications on, the connection restarts
  after a reboot or an app update. A call alone still never restarts. The service's types are now
  `microphone|remoteMessaging`, and it no longer stops with the app's task.
- **Play Console:** the foreground-service declaration needs `remoteMessaging` alongside `microphone`, with what the
  user sees ("Iris is connected", shown only while notifications are on) and a short video of turning it on.
- **No Google:** `flutter pub deps` and `:app:dependencies` (release) show no Firebase or Play services; the only new
  Google-authored artifact is `com.google.code.gson:gson` (a JSON library) via `flutter_local_notifications`.

## Phase 9.2: push notifications (iOS)

- **Capability:** Push Notifications on the `com.iflotech.iris` App ID (Apple developer portal), and the
  `ios/Runner/Runner.entitlements` file (`aps-environment`, `development` in the repo; Xcode signs App Store and
  TestFlight builds as `production`). The server's `push/apns.json` `environment` must match the build it sends to.
- **No background mode** is added: alerts only. Approval buttons (`iris.approval`: Approve once, Deny) need the phone
  unlocked and open Iris, which answers the approval itself.
- **Permission prompt:** asked when the person turns notifications on in Settings, not at launch.
- **Not yet verified:** the Swift side (`IrisPushPlugin` in `AppDelegate.swift`) has not been compiled, and the iOS
  device pass has not run (`docs/superpowers/plans/ios-deferred.md`, items I1 and I2). Do not ship an iOS build with
  push until both are done.
- **Server:** push works per Hermes profile; `iris` must be in each profile's `plugins.enabled` (plugin README).

