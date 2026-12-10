# iOS deferred tasks

Everything that needs the Mac (or an iPhone) and was put off. The `/ios` command runs this list in one go on the Mac.
Add an item whenever iOS work is deferred; tick it and note the result when done. Never put secrets here.

Minimum model: **Sonnet** for the build and device steps; **Opus** for any Swift fix that changes design.

## Setup (the Mac, once)

- `git fetch && git checkout <branch named in the item>`; Xcode installed; iPhone paired and in developer mode.
- `flutter pub get && (cd ios && pod install)`.

## Items

### I1 — Swift compile of push (from PS5 Task 10) — todo
- Branch: `feat/push`. Files never compiled: `ios/Runner/AppDelegate.swift` (`IrisPushPlugin`), `ios/Runner/Runner.entitlements`,
  `ios/Runner.xcodeproj/project.pbxproj` (entitlements on Debug, Release, Profile).
- Run `flutter build ios --no-codesign`. Fix any Swift error test-first where Dart is involved; commit each fix.
- Check in Xcode that the Push Notifications capability is on the Runner target with the team's signing.
- Done when the build succeeds.

### I2 — Push device pass on the iPhone (from PS6 Task 11, Step 3) — todo
- Needs: plugin on the server with `<iris root>/push/apns.json` and the key placed by the user (`GET push/status` shows
  `apns_configured: true`); the Iris plugin installed (see I3 if the installer exists); a build on the iPhone.
- Check: notification permission prompt; register (Settings -> Notifications -> test notification arrives); reply
  notice in the user's text while the app is closed; approval notice with Approve once / Deny asking for unlock, opening
  the chat and "Approved once."; a cron job notice; the open chat is not notified; a `text`-mode event shows no content
  on the lock screen; a tap from a cold start opens the chat.
- Screenshots (no private content) go to `docs/superpowers/plans/2026-11-13-push-device/`. Log results and defects in
  the Phase 9 progress log; fix defects test-first.

### I4 — Swift compile of browser sign-in (from 9.4 NB3 Task 10) — todo
- Branch: `feat/native-oauth` (or wherever 9.4 has merged). File never compiled: `ios/Runner/AppDelegate.swift`
  (`BrowserSignInPlugin`, `ASWebAuthenticationSession`, `iris/browser_sign_in` channel).
- Run `flutter build ios --no-codesign`. Fix any Swift error; commit each fix. Done when the build succeeds.

### I5 — Browser sign-in pass on the iPhone (from 9.4 NB4 Task 11, Step 5) — todo
- Needs: I4 done; a debug build on the iPhone (the "Sign in in the browser (debug)" button is debug-only); server
  `hermes.shreyaskamat.in`.
- Check: add the server via the debug button; the sheet shows Hermes' login and closes by itself after sign-in; chat
  works on that entry; closing the sheet with no sign-in shows "Sign-in was cancelled."; the in-app "Sign in again"
  prompt after a lapse. Decide whether the iOS background lapse notification (off since NB3) should be wired.
- Log results in the Phase 9 progress log; screenshots (no private content) to
  `docs/superpowers/plans/2026-12-08-native-oauth-device/`.

### I6 — Usage widget extension (from 9.5 WB3 Task 9) — todo
- Branch: `feat/usage-widgets` (or wherever 9.5 has merged). Files never compiled: `ios/IrisUsageWidget/`
  (`IrisUsageWidget.swift`, `IrisUsageWidgetBundle.swift`, `Info.plist`, `IrisUsageWidget.entitlements`).
- In Xcode: File -> New -> Target -> Widget Extension, product name `IrisUsageWidget`, no Live Activity, no
  configuration intent, embedded in Runner. Delete the files Xcode generates and add the four above to the target
  instead (Info.plist and entitlements as the target's `INFOPLIST_FILE` and `CODE_SIGN_ENTITLEMENTS`). Bundle id
  `com.iflotech.iris.IrisUsageWidget`; deployment target **iOS 14.0** (WidgetKit's minimum; Runner stays at 13.0).
- App Group `group.com.iflotech.iris`: enable it on **both** Runner and the extension (Signing & Capabilities), adding
  `com.apple.security.application-groups` to `ios/Runner/Runner.entitlements` only now, not before, so a Mac build
  without the profile keeps working. Register the group in the developer account and regenerate both provisioning
  profiles.
- Run `flutter build ios --no-codesign`, then a signed build on the iPhone. Fix any Swift error; commit each fix.
- Check: add the small and medium widgets; with no snapshot they say "Open Iris to load usage"; open Iris, go home, and
  they draw Main (small) and Main + Secondary (medium) with "as of" times matching the app's numbers; a tap opens the
  app; switching server in the app rewrites them, removing it clears them. Note that iOS has no background refresh:
  they update only when the app runs, and the stamp turns red an hour later.
- Log results in the Phase 9 progress log.

## Order

I1, then I2, then I4, then I5, then I6. Items added later go after these.
