# 9.4 Native Browser Sign-in Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (the Phase 9 run book forbids subagents) to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Run book:
> `docs/superpowers/plans/2026-11-06-phase9-run.md`; log: `2026-11-06-phase9-progress.md`.

**Goal:** Iris signs in to a Hermes dashboard through the system browser (Hermes' RFC 8252 native flow: PKCE plus a
loopback redirect), keeps that sign-in alive with rotating refresh tokens in the app and in Android's push service, and
says "sign in again" with a notification whose tap reopens the browser when the sign-in lapses.

**Architecture:** Approach B of the spec. Dart owns everything security-relevant: `browser_sign_in.dart` (PKCE, a
one-shot `127.0.0.1` callback server, the flow) and `SignInKeeper` (the one owner of renewal, by password or refresh
token, per `ServerConnection`). A thin platform channel, `iris/browser_sign_in`, only opens and closes the browser:
`ASWebAuthenticationSession` on iOS and a Custom Tab on Android. Requests carry `Authorization: Bearer` from an
interceptor on the connection's Dio; the WebSocket still connects with a ticket, which `ServerConnection.ticket()` mints
and renews in one place.

**Tech Stack:** Flutter 3.41.6 stable / Dart 3.11, dio 5.11, flutter_secure_storage 11, drift 2.34,
flutter_local_notifications 22.3.3, flutter_foreground_task 10.0.0 (all present). Add `crypto` as a direct dependency
(already in `pubspec.lock` as transitive; pin the locked version). Android: `androidx.browser:browser` (use the version
`url_launcher_android` already resolves; check with `gradlew :app:dependencies`). iOS: `AuthenticationServices`
(system framework).

**Spec:** `docs/superpowers/specs/2026-12-08-native-oauth-design.md`

## Global Constraints

- Branch `feat/native-oauth` (from `55baccb`). Flutter stays on `stable` 3.41.6.
- Commits under the user's name only: no `Co-Authored-By`, no `Claude-Session`. Add files by name; never `git add -A`;
  never commit `android/gradle.properties`, `store/screenshots/`, or regenerated `windows/flutter/*`.
- At the end of every task: `flutter analyze lib test` prints **No issues found** (CI fails on infos), and
  `flutter test --exclude-tags live` passes.
- Nothing throws past `lib/data`; wire reads go through `Json`; code style as in earlier phases (`library;` doc,
  `///` docs that say why, single quotes, relative imports in `lib/`, `package:iris/...` in `test/`).
- **Tokens only in the keystore** (`CredentialStore`). Never in the database, preferences, `ServerConfig`, logs,
  `toString`, notification payloads, or the progress log. `TokenSet.toString()` prints no token.
- Server contract (Hermes `v2026.9.24`): `GET /auth/native/authorize` with `provider`, `code_challenge`,
  `code_challenge_method=S256`, `redirect_uri`, `state`; redirect URI **`http://127.0.0.1:<port>/callback`** (never
  `localhost`); `POST /auth/native/token {code, code_verifier}`; `POST /auth/native/refresh {refresh_token, provider}`;
  token body `{access_token, refresh_token, token_type, expires_at (epoch seconds), provider, user_id}`; refresh
  `401 {"error":"session_expired"}` = lapsed; 503 = try later.
- Values: PKCE verifier and `state` each **32 random bytes**, base64url without padding (`Random.secure()`); challenge
  S256; loopback timeout **10 min**; renew when the access token expires within **60 s**; after an iOS/Android
  "dismissed", wait **2 s** for a late callback before calling it cancelled.
- Password sign-in is unchanged for users. One sign-in method per server: saving tokens clears username/password and
  vice versa. Access (Cloudflare service token) headers combine with Bearer.
- **Refresh-token rule:** before refreshing, re-read the keystore; if its refresh token differs from the one in
  memory, adopt the stored set and do not refresh. Write a new set to the keystore before using it.
- Copy (exact):
  - connect button **"Sign in with <display_name>"**; debug-only button **"Sign in in the browser (debug)"**
  - old Hermes: **"This dashboard signs in through the browser, which needs a newer Hermes. Update Hermes and try
    again."**
  - failures:
    - **"The sign-in page couldn't open."**
    - **"Sign-in was cancelled."**
    - **"Sign-in took too long. Try again."**
    - **"The sign-in provider turned the request down."**
    - **"The sign-in response failed its security check."**
    - **"The dashboard didn't accept the sign-in. Try again."**
  - lapse notification: title **"Sign in to <label> again"**, body **"Iris can't reach <label> until you sign in."**
  - link status, browser server: headline **"Sign-in needed"**, detail **"Your sign-in to <label> has ended. Sign in
    again to reconnect."**, action **"Sign in"**
  - loopback page: **"Signed in. You can return to Iris."**, plus on Android a **"Return to Iris"** link
- The debug switch exists only when `kDebugMode`; release builds never show it.
- Demo mode never signs in; nothing here touches it.

## Review Focus

1. **App and push service renewing at once.** Both hold the same refresh token, and the access token expires while
   both are running. Neither may present a replaced refresh token. Pinned in Task 5:
   `a second keeper adopts the stored set instead of refreshing`.
2. **Browser closed by the user after the code already arrived** (iOS reports `canceledLogin` as Iris cancels the
   sheet). This must still sign in. Pinned in Task 4: `a dismissal after the code still signs in`.
3. **A stray or hostile request to the loopback port** (wrong path, wrong state, a second hit, a POST) must neither end
   nor hijack the flow. Pinned in Task 3: `wrong path and wrong method are ignored and the flow keeps waiting`.
4. **No network while renewing** is not a lapse: tokens stay, no "sign in again" notification. Pinned in Task 5:
   `a 503 or offline refresh keeps the tokens and reports unavailable`.
5. **A 401 on an ordinary REST call** (access token revoked early) renews once and retries once, never loops. Pinned in
   Task 5: `a 401 renews once and retries the request once`.

---

## File map

| File | Responsibility |
|---|---|
| `lib/data/net/credentials.dart` (modify) | `TokenSet`; `ServerSecrets.tokens`, `hasTokens` |
| `lib/data/net/server_config.dart`, `lib/data/db/database.dart` (modify) | `browserProvider`; schema v6 column `browser_provider` |
| `lib/data/net/browser_sign_in.dart` (new) | `PkcePair`, `authorizeUri`, `parseCallback`, `LoopbackReceiver`, `BrowserPresenter`, `BrowserSignIn` |
| `lib/data/net/browser_channel.dart` (new) | `PlatformBrowserPresenter` over `iris/browser_sign_in` |
| `lib/data/net/dashboard_auth.dart` (modify) | `SignInProvider`, provider-aware `probe()`, `redeem`, `refresh`, `supportsBrowserSignIn` |
| `lib/data/net/sign_in_keeper.dart` (new) | `Renewal`, `SignInKeeper` (bearer, renew, single-flight, cross-isolate rule) |
| `lib/data/net/server_connection.dart` (modify) | owns the keeper; Bearer interceptor with one retry; `ticket()` |
| `lib/data/rpc/dashboard_session.dart`, `lib/data/push/push_stream_client.dart`, `lib/data/voice/voice_backend.dart` (modify) | use `ticket()` / `renew()` instead of their own password sign-in |
| `lib/data/repositories/server_repository.dart` (modify) | `addServer` with tokens; `reauthorize`; secrets reach the keeper |
| `lib/features/servers/connect_screen.dart` (modify) | provider buttons, debug switch, old-Hermes note, failures |
| `lib/features/home/link_status_screen.dart`, `lib/features/servers/server_switcher.dart` (modify) | "Sign in" for a browser server |
| `lib/data/push/push_models.dart`, `android_push_task.dart`, `push_intents.dart`, `lib/app/push_host.dart` (modify) | `PushConnection.needsSignIn`, lapse notification, `sign_in` tap |
| `lib/app/sign_in_lapse.dart` (new) | app-side lapse notification while backgrounded (iOS; Android with push off) |
| `android/.../BrowserSignInChannel.kt` (new), `MainActivity.kt`, `AndroidManifest.xml`, `build.gradle.kts` (modify) | Custom Tab, bring-to-front, `iris://signed-in` fallback |
| `ios/Runner/AppDelegate.swift` (modify) | `BrowserSignInPlugin` with `ASWebAuthenticationSession` |

## Segments

| Segment | Tasks | Model | Why |
|---|---|---|---|
| NB1 | 1–5: probe, secrets and schema, PKCE and loopback, the flow and token exchange, renewal | **Opus** | Security core: PKCE, callback validation, rotating refresh tokens across isolates |
| NB2 | 6–9: probe providers, repository, screens, push and lapse notifications | **Sonnet** | Wiring and UI against fixed interfaces |
| NB3 | 10: native channel (Android, iOS) | **Opus** | Native, security-sensitive browser handling |
| NB4 | 11: device pass (Moto G45, iPhone) | **Sonnet** | Needs the user and phones |
| NB5 | 12: final review, PR | **Opus** | Whole branch, then PR only with the user's yes |

---

### Task 1: Read-only live probe

**Files:** none in `lib/`. Result goes in the log.

- [ ] **Step 1:** With the user's yes in the chat (read-only, no login), use the Access service-token headers from
  `~/.iris-live.json` (never print them) to request, on `hermes.shreyaskamat.in`:
  `GET /api/status` (record `version`), `GET /api/auth/providers` (record names and `supports_password`), and
  `GET /auth/native/authorize` with no parameters.
  Expected: the last answers **400** with `code_challenge_method must be S256`. A 404 means the server predates the flow:
  stop and tell the user (the device pass needs an upgrade).
- [ ] **Step 2:** Log the three results (no headers, no secrets) as `NB1 Task 1`. Commit the log.

### Task 2: Token set, browser provider, schema v6

**Files:** Modify `lib/data/net/credentials.dart`, `lib/data/net/server_config.dart`, `lib/data/db/database.dart`
(+ regenerated `database.g.dart`); Test `test/data/credentials_test.dart`, `test/data/database_migration_test.dart`,
`test/data/server_repository_test.dart`.

**Interfaces:**
- Produces:
  - `final class TokenSet { accessToken, refreshToken, expiresAt (DateTime, UTC), provider, userId }`:
    - `factory TokenSet.fromWire(Json)` reads the server body (`expires_at` epoch seconds) and returns null when either
      token is missing; `fromJson`/`toJson` for the keystore.
    - `bool expiresWithin(Duration d, DateTime now)`.
    - `toString` prints only the provider and expiry.
  - `ServerSecrets.tokens` (`TokenSet?`), `bool get hasTokens`. `isEmpty` counts tokens.
  - `ServerSecrets.withTokens(TokenSet?)` keeps the Access token and drops username/password.
  - `ServerSecrets.withLogin(u, p)` keeps the Access token and drops tokens.
  - `ServerConfig.browserProvider` (`String?`, JSON key `browser_provider`), with a `copyWith` parameter.
  - `Servers.browserProvider` nullable text column, `schemaVersion` 6, `from < 6` adds it.

- [ ] **Step 1: Failing tests**
  - `credentials_test.dart`:
    - `a token set round-trips through the keystore JSON`
    - `fromWire reads epoch seconds as UTC` (`expires_at: 1767225600` → `DateTime.utc(2026, 1, 1)`)
    - `fromWire is null without a refresh token`
    - `toString never prints a token` (`expect(set.toString(), isNot(contains('at-secret')))`)
    - `withTokens drops the login and keeps the Access token`
    - `withLogin drops tokens`
  - `database_migration_test.dart`: `a v5 database gains browser_provider`
  - `server_repository_test.dart`: `browserProvider survives listServers`
- [ ] **Step 2:** Run `flutter test test/data/credentials_test.dart test/data/database_migration_test.dart
  test/data/server_repository_test.dart`. Expected: compile errors / FAIL.
- [ ] **Step 3:** Implement. Map the column in `listServers` and the `addServer` insert. Run
  `dart run build_runner build --delete-conflicting-outputs`.
- [ ] **Step 4:** Run the same tests (PASS), then analyze and the full suite.
- [ ] **Step 5:** Commit: `feat(auth): token set in the keystore and browser provider on the server`.

### Task 3: PKCE, authorize URL, callback parsing, loopback receiver

**Files:** Create `lib/data/net/browser_sign_in.dart`; Test `test/data/browser_sign_in_test.dart`. Add `crypto` to
`pubspec.yaml`.

**Interfaces:**
- Produces:
  - `final class PkcePair { verifier, challenge }`
  - `PkcePair.generate(Random random)`
  - `static String challengeFor(String verifier)`
  - `String randomUrlSafe(Random random)`: 32 bytes, base64url, no padding
  - `Uri authorizeUri({required Uri base, required String provider, required String challenge, required Uri
    redirectUri, required String state})`. It appends `/auth/native/authorize` to the base path, so a dashboard under a
    path prefix works.
  - `sealed class CallbackResult`, with `CallbackCode(String code)` and `CallbackFailure(IrisFailure failure)`
  - `CallbackResult? parseCallback(Uri requestUri, {required String expectedState})`. It returns null for a request
    that is not the callback (wrong path), so the receiver ignores it.
  - `final class LoopbackReceiver`:
    - `static Future<LoopbackReceiver> bind({required String state, required bool returnLink})`
    - `Uri get redirectUri`
    - `Future<CallbackResult> get result`
    - `Future<void> close()`

- [ ] **Step 1: Failing tests**
  - `the challenge of the RFC 7636 example verifier` (verifier `dBjftJeZ4CVP-mJ92IpvVqN6t_XfF6eUfi_e0hDVoEU`,
    challenge `E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM`)
  - `random values are 43 url-safe characters`
  - `the authorize uri carries every parameter and keeps a path prefix` (base `https://h.example/hermes` → path
    `/hermes/auth/native/authorize`, `code_challenge_method` `S256`)
  - `parseCallback`:
    - wrong `state` → failure with "The sign-in response failed its security check."
    - `error=access_denied` → "The sign-in provider turned the request down."
    - repeated `code` → security-check failure
    - empty `code` → security-check failure
    - `/favicon.ico` → null
  - Receiver:
    - `the receiver redirect uri is 127.0.0.1 with a port and /callback`
    - `a valid GET completes with the code and answers the signed-in page`
    - **`wrong path and wrong method are ignored and the flow keeps waiting`** (a POST to `/callback` and a GET to
      `/x` each get 404, then a valid GET completes)
    - `a second callback after completion is refused`
    - `close before a callback completes nothing and frees the port`
- [ ] **Step 2:** Run `flutter test test/data/browser_sign_in_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Bind `HttpServer.bind(InternetAddress.loopbackIPv4, 0)`.
  - Answer only `GET /callback`. Every other request gets 404 and does not complete `result`.
  - The page is the exact loopback copy. With `returnLink`, add `<a href="iris://signed-in">Return to Iris</a>`.
  - Include no token or code in the page.
  - After the first callback (valid or a failure), close the server.
- [ ] **Step 4:** Run the tests (PASS), then analyze and the full suite.
- [ ] **Step 5:** Commit: `feat(auth): PKCE and a one-shot loopback receiver for browser sign-in`.

### Task 4: The browser flow and token exchange

**Files:** Modify `lib/data/net/browser_sign_in.dart`, `lib/data/net/dashboard_auth.dart`; Create
`lib/data/net/browser_channel.dart`; Test `test/data/browser_sign_in_test.dart`, `test/data/dashboard_auth_test.dart`.

**Interfaces:**
- Consumes: Task 3, `TokenSet.fromWire` (Task 2).
- Produces:
  - `enum BrowserOutcome { dismissed, closed }`
  - `abstract interface class BrowserPresenter { Future<BrowserOutcome> open(Uri url); Future<void> close(); }`.
    `open` completes when the browser goes away: `closed` if Iris closed it, `dismissed` if the user did. It throws
    `PlatformException` if the browser cannot open.
  - `final class PlatformBrowserPresenter implements BrowserPresenter` over `MethodChannel('iris/browser_sign_in')`:
    `open` → `'open' {url}` returns `'dismissed'|'closed'`; `close` → `'close'`.
  - `DashboardAuth.redeem({required String code, required String verifier})` → `Future<Result<TokenSet>>`. A 400 maps
    to "The dashboard didn't accept the sign-in. Try again."
  - `DashboardAuth.refresh(TokenSet current)` → `Future<Result<TokenSet>>`. `401 session_expired` maps to
    `FailureKind.unauthorized`; 503 and network errors map to their existing kinds.
  - `final class BrowserSignIn`:
    - constructor `BrowserSignIn({required BrowserPresenter browser, Random? random, Duration timeout =
      const Duration(minutes: 10), Future<LoopbackReceiver> Function({required String state, required bool returnLink})?
      bind})`
    - `Future<Result<TokenSet>> run({required DashboardAuth auth, required Uri base, required String provider})`
- Flow (`run`):
  1. Generate the PKCE pair and `state`, bind the receiver (`returnLink: Platform.isAndroid`), and open the authorize
     URL.
  2. Race the receiver's result, the browser's outcome and the timeout.
  3. On a code: `browser.close()`, then `auth.redeem`, then return the set. Proving it with a ticket is the
     repository's job (Task 7), through the connection's keeper.
  4. On `dismissed`: wait 2 s for the receiver, then cancel.
  5. Always close the receiver.

- [ ] **Step 1: Failing tests** (fake presenter, a fake `DashboardAuth` over a stub Dio adapter, `fake_async` for the
  timeout):
  - `a code redeems and returns the token set`
  - `the browser is closed when the code arrives`
  - **`a dismissal after the code still signs in`**
  - `a dismissal with no code is cancelled after 2 s` ("Sign-in was cancelled.")
  - `ten minutes without a callback times out and closes the receiver`
  - `a browser that will not open fails with "The sign-in page couldn't open."`
  - `a rejected code fails and stores nothing`
  - `dashboard_auth_test.dart`:
    - `redeem posts code and verifier`
    - `refresh returns the rotated set`
    - `refresh 401 session_expired is unauthorized`
    - `refresh 503 is a server failure`
- [ ] **Step 2:** Run both test files. Expected: FAIL.
- [ ] **Step 3:** Implement as the Interfaces block says.
- [ ] **Step 4:** Run (PASS), then analyze and the full suite.
- [ ] **Step 5:** Commit: `feat(auth): browser sign-in flow and native token exchange`.

### Task 5: SignInKeeper, Bearer, one place that renews

**Files:** Create `lib/data/net/sign_in_keeper.dart`; Modify `lib/data/net/server_connection.dart`,
`lib/data/rpc/dashboard_session.dart`, `lib/data/push/push_stream_client.dart`, `lib/data/voice/voice_backend.dart`,
`lib/data/repositories/server_repository.dart` (the factory passes the store); Test `test/data/sign_in_keeper_test.dart`,
`test/data/dashboard_session_test.dart`, `test/data/push_stream_client_test.dart`.

**Interfaces:**
- Consumes: `DashboardAuth.signIn`, `refresh`, `mintTicket`; `CredentialStore`; `TokenSet`.
- Produces:
  - `enum Renewal { renewed, lapsed, unavailable }`
  - `final class SignInKeeper`:
    - constructor `SignInKeeper({required String serverId, required ServerSecrets secrets, required DashboardAuth auth,
      CredentialStore? store, DateTime Function()? clock})`
    - `ServerSecrets get secrets`
    - `Stream<Renewal> get lapses` (emits `lapsed` once per lapse)
    - `Future<String?> bearer()`: the access token, renewed first if it expires within 60 s; null without tokens
    - `Future<Renewal> renew()`:
      - password: `signIn` with the stored login
      - tokens: the refresh-token rule (Global Constraints), then `refresh`, then the keystore write
      - neither: `lapsed`
    - `void adopt(ServerSecrets secrets)`: after a new sign-in
  - `ServerConnection.create(..., CredentialStore? store)`
  - `SignInKeeper get keeper`
  - `Future<Result<String>> ticket()`: mint; on unauthorized `renew()` once:
    - `renewed`: mint again
    - `lapsed`: unauthorized "Sign in again."
    - `unavailable`: the original failure
  - The Bearer interceptor:
    - Skips paths starting with `/auth/` (the refresh call must not recurse).
    - Adds `Authorization: Bearer` when `bearer()` gives a token.
    - On a 401 response for a request that carried one, calls `renew()` once and, if `renewed`, retries the request once
      with `dio.fetch` (mark the retry in `options.extra` so it never retries twice).
  - `PushStreamTransport.signIn()` becomes `Future<Renewal> renew()`.
  - `DashboardSession._connectOnce`, `voice_backend` and `_prove` use `ticket()` / the keeper. Delete their own
    `secrets.hasLogin` re-sign-in code.
- Locking: within one keeper, concurrent `renew()` calls share one future. A lapse sets the stored secrets to
  `withTokens(null)`, keeping the Access token (`browserProvider` stays on the config).

- [ ] **Step 1: Failing tests** (`sign_in_keeper_test.dart`, in-memory `CredentialStore`, stub adapter):
  - `bearer renews when the token expires within 60 s`
  - `bearer does not renew a token valid for longer`
  - `concurrent renewals send one refresh`
  - **`a second keeper adopts the stored set instead of refreshing`** (keeper A refreshes and writes; keeper B, holding
    the old set, calls `renew()`: no request sent, B's bearer is A's new token)
  - `the new set is in the keystore before it is used`
  - **`a 503 or offline refresh keeps the tokens and reports unavailable`**
  - `session_expired clears tokens, keeps the Access token and emits one lapse`
  - `a password server renews by signing in again`
  - **`a 401 renews once and retries the request once`** (stub answers 401, 401 → exactly one refresh, two attempts,
    the result is the second 401's failure)
  - `the refresh call carries no Bearer`
  - `Access headers and Bearer travel together over https`
  - Update `dashboard_session_test.dart` and `push_stream_client_test.dart` so they drive `ticket()`/`renew()`; keep
    their existing password re-sign-in cases green.
- [ ] **Step 2:** Run the three test files. Expected: FAIL.
- [ ] **Step 3:** Implement. `ticket()` replaces every direct `auth.mintTicket()` outside `DashboardAuth` (grep to
  confirm none remain). Each renewal logs one `IrisLog('auth')` info line with the new expiry time only (the device
  pass reads it); never a token.
- [ ] **Step 4:** Run (PASS), then analyze and the full suite.
- [ ] **Step 5:** Commit: `feat(auth): one keeper renews every sign-in, with Bearer on every request`.
- [ ] **Step 6:** Log `segment NB1 complete` (next: NB2, Sonnet, Task 6) and commit the log. Stop (run book, Segment
  boundaries).

### Task 6: Provider-aware probe

**Files:** Modify `lib/data/net/dashboard_auth.dart`; Test `test/data/dashboard_auth_test.dart`.

**Interfaces:**
- Produces:
  - `final class SignInProvider { name, displayName, takesPassword }`
  - `DashboardProbe.providers` (`List<SignInProvider>`, empty by default)
  - `DashboardProbe.browserSignIn` (`bool`)
  - `DashboardAuth.supportsBrowserSignIn()` → `Future<bool>`: `GET /auth/native/authorize` gives 400 → true; anything
    else → false.
  - New `DashboardAccess.browser` (browser providers only, flow supported) and `DashboardAccess.browserNeedsUpdate`
    (browser providers only, flow missing).
  - `browserOnly` keeps its meaning for a redirect or 401 on `/api/auth/providers` (a proxy); update its doc comment.
  - `password` is unchanged and now also carries any browser providers.
- `supportsBrowserSignIn` is called only when the list has a browser provider, or in debug builds (the debug switch).

- [ ] **Step 1: Failing tests:**
  - `browser providers with the flow are browser`
  - `browser providers on an old Hermes need an update`
  - `password plus a browser provider is password and lists both`
  - `display names come from the provider list`
  - `a redirect is still browserOnly with no providers`
- [ ] **Step 2:** Run `flutter test test/data/dashboard_auth_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run (PASS), then analyze and the full suite.
- [ ] **Step 5:** Commit: `feat(auth): the probe lists sign-in providers and checks for browser sign-in`.

### Task 7: Repository: add with a browser sign-in, sign in again

**Files:** Modify `lib/data/repositories/server_repository.dart`, `lib/app/providers.dart` (a `browserSignInProvider`
holding `BrowserSignIn(browser: PlatformBrowserPresenter())`); Test `test/data/server_repository_test.dart`.

**Interfaces:**
- Consumes: `BrowserSignIn.run`, `SignInKeeper.adopt`, `ServerSecrets.withTokens`.
- Produces:
  - `ServerRepository.addServerWithBrowser({required String baseUrl, required String label, required String provider,
    ServerSecrets access = ServerSecrets.none, bool allowSelfSigned = false, ConnectionMode? mode, required
    BrowserSignIn browser})` → `Future<Result<ServerConfig>>`. It runs the flow on a probe connection, then saves
    exactly as `addServer` does, with `browserProvider` set and secrets `access.withTokens(set)`. Before saving, it
    proves the set: `connection.keeper.adopt(secrets)`, then `connection.ticket()` must succeed. Nothing is written
    otherwise.
  - `ServerRepository.reauthorize(ServerConfig config, {required BrowserSignIn browser})` → `Future<Result<void>>`. It
    runs the flow with `config.browserProvider`, writes the secrets, calls `keeper.adopt`, and reconnects the live link
    (release and reopen the session). A server without `browserProvider` gets `FailureKind.rejected`.
  - `ServerRepository.lapses` → `Stream<ServerConfig>`: a merged stream of each connection keeper's lapses.

- [ ] **Step 1: Failing tests** (fake `BrowserSignIn` returning a set or a failure):
  - `adding with the browser saves tokens and the provider`
  - `a failed browser sign-in saves nothing`
  - `reauthorize replaces tokens and reconnects`
  - `reauthorize refuses a password server`
  - `forget deletes the tokens`
  - `a keeper lapse appears on lapses with its server`
- [ ] **Step 2:** Run `flutter test test/data/server_repository_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run (PASS), then analyze and the full suite.
- [ ] **Step 5:** Commit: `feat(servers): add a dashboard and sign in again through the browser`.

### Task 8: Connect screen, link status, switcher

**Files:** Modify `lib/features/servers/connect_screen.dart`, `lib/features/home/link_status_screen.dart`,
`lib/features/servers/server_switcher.dart`; Test `test/features/connect_screen_test.dart`,
`test/features/link_status_screen_test.dart`.

**Interfaces:**
- Consumes: `DashboardProbe.providers`, `browserSignIn`, `DashboardAccess.browser`, `browserNeedsUpdate`;
  `addServerWithBrowser`; `reauthorize`; `browserSignInProvider`.
- Behaviour:
  - Connect screen buttons:
    - One "Sign in with <display_name>" per browser provider, under the form when there is one.
    - `browserNeedsUpdate` shows the old-Hermes copy instead of buttons.
    - In `kDebugMode`, a password provider on a dashboard with `browserSignIn` also gets "Sign in in the browser
      (debug)", which runs the browser flow with that provider.
  - While a flow runs, buttons are disabled and the form is busy. A failure shows its message in the existing
    `_FailureNote`.
  - Link status and switcher: for `LinkPhase.needsSignIn` on a server with `browserProvider`, use the browser-server
    copy and add a "Sign in" button that calls `reauthorize`. Password servers keep today's text.

- [ ] **Step 1: Failing tests:**
  - `a browser-only dashboard shows one button per provider`
  - `password plus browser shows the form and the button`
  - `an old Hermes shows the update note and no button`
  - `the debug button appears only in debug builds for a password dashboard` (inject the flag; default `kDebugMode`)
  - `a cancelled sign-in shows "Sign-in was cancelled."`
  - `a lapsed browser server shows Sign in, which reauthorizes`
  - `a lapsed password server keeps today's text`
- [ ] **Step 2:** Run both test files. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run (PASS), then analyze and the full suite. Update goldens only if a golden covers these screens and
  the change is intended (`flutter test --update-goldens <file>`, then review the diff).
- [ ] **Step 5:** Commit: `feat(servers): browser sign-in buttons and a Sign in action when it lapses`.

### Task 9: Lapse notifications and the sign-in tap

**Files:** Modify `lib/data/push/push_models.dart`, `lib/data/push/push_stream_client.dart`,
`lib/data/push/android_push_task.dart`, `lib/data/push/push_intents.dart`, `lib/app/push_host.dart`; Create
`lib/app/sign_in_lapse.dart`; Test `test/data/push_stream_client_test.dart`, `test/data/android_push_task_test.dart`,
`test/data/push_intents_test.dart`, `test/app/sign_in_lapse_test.dart`.

**Interfaces:**
- Consumes: `Renewal`, `ServerRepository.lapses`, `reauthorize`.
- Produces:
  - `PushConnection.needsSignIn`. `PushStreamClient.run` sets it when `renew()` gives `lapsed`, then stops retrying
    until `reload`. `serviceNoticeFor(needsSignIn)` uses the lapse copy.
  - `signInNotice(ServerConfig server)` → `(int id, String title, String body, String payload)`:
    - `id` is a stable per-server number, so the app and the service replace rather than duplicate each other's
      notification.
    - `payload` is `{"kind":"sign_in","server_id":<id>}`.
  - `PushTap.fromPayload` accepts `kind: 'sign_in'` with `server_id` in place of `session_id`, with getter
    `String? get serverId`. Other kinds still require a session.
  - `push_host._open` sends a `sign_in` tap to `reauthorize` for that server, after switching to it if it is not the
    active one.
  - `SignInLapseNotifier` (app isolate) listens to `lapses`. It posts `signInNotice` when the app is not `resumed`,
    except on Android while push is on for that server (the service posts there). It cancels the notification after a
    successful `reauthorize` or `forget`.

- [ ] **Step 1: Failing tests:**
  - `a lapsed renewal sets needsSignIn and stops retrying`
  - `the service posts the sign-in notice once per lapse`
  - `a sign_in payload parses with its server id`
  - `a sign_in tap reauthorizes that server`
  - `backgrounded app posts the notice, foregrounded does not`
  - `android with push on leaves the notice to the service`
  - `signing in again cancels the notice`
- [ ] **Step 2:** Run the four test files. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run (PASS), then analyze and the full suite.
- [ ] **Step 5:** Commit: `feat(push): a sign-in-again notification whose tap reopens the browser`.
- [ ] **Step 6:** Log `segment NB2 complete` (next: NB3, Opus, Task 10), commit, stop.

### Task 10: Native browser channel

**Files:**
- Create `android/app/src/main/kotlin/com/iflotech/iris/BrowserSignInChannel.kt`.
- Modify `MainActivity.kt`, `android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle.kts`,
  `ios/Runner/AppDelegate.swift`.
- Test `test/data/browser_channel_test.dart` (Dart side of the channel, mocked `MethodChannel`).

**Interfaces:**
- Channel `iris/browser_sign_in`:
  - `open {url: String}` returns `'closed'` or `'dismissed'`; a failure to open is a `PlatformException` with code
    `browser_failed`.
  - `close` returns null.
- Android:
  - `open` launches a `CustomTabsIntent` from `MainActivity` and remembers the pending result.
  - `close` marks it closing and starts `MainActivity` with `FLAG_ACTIVITY_CLEAR_TOP | FLAG_ACTIVITY_SINGLE_TOP`, which
    removes the tab above it, then completes `'closed'`.
  - `MainActivity.onResume` with a pending open that is not closing completes `'dismissed'`.
  - Manifest: an intent filter on `MainActivity` with `VIEW`, `DEFAULT` and `BROWSABLE`, scheme `iris`, host
    `signed-in`. It only brings Iris forward, and Dart ignores the data.
  - Dependency `androidx.browser:browser` (see Tech Stack).
- iOS:
  - `BrowserSignInPlugin`, registered next to `IrisPushPlugin`. `open` starts
    `ASWebAuthenticationSession(url:callbackURLScheme:"iris-browser-sign-in")` with
    `prefersEphemeralWebBrowserSession = false`, presenting from the key window.
  - Completion with `canceledLogin`: `'closed'` if `close` was called, else `'dismissed'`. Any other error:
    `browser_failed`.
  - `close` calls `session.cancel()`.
  - No new entitlements or Info.plist keys.

- [ ] **Step 1: Failing test:** `open maps closed, dismissed and browser_failed`; `close invokes close`.
- [ ] **Step 2:** Run `flutter test test/data/browser_channel_test.dart`. Expected: FAIL (if Task 4 already covers it,
  extend it).
- [ ] **Step 3:** Implement the Kotlin and Swift.
- [ ] **Step 4:** Run the test (PASS), then:
  - `flutter build apk --debug` succeeds.
  - Swift compiles where a Mac is available. Without one, log it as unverified until NB4, as PS5 did.
  - Analyze and the full suite.
- [ ] **Step 5:** Commit: `feat(auth): native browser channel (Custom Tab, ASWebAuthenticationSession)`.
- [ ] **Step 6:** Log `segment NB3 complete` (next: NB4, Sonnet, Task 11), commit, stop.

### Task 11: Device pass

**Files:** Create `docs/superpowers/plans/2026-12-08-native-oauth-device/RESULTS.md` (screenshots alongside).

Needs the user and phones. Use a debug build (the debug switch is debug-only); install over the existing data with
`adb install -r`. Server: `hermes.shreyaskamat.in` (password provider, behind Access with a service token).

- [ ] **Step 1, Android (Moto G45):** add the server again as a second entry via "Sign in in the browser (debug)":
  - The Custom Tab shows Hermes' login page. After the user signs in, Iris comes back to the front by itself. Record
    whether it did, or whether the "Return to Iris" fallback was needed.
  - Chat, image, voice and push all work on that entry.
- [ ] **Step 2: Cancel paths.** Close the tab with no sign-in: "Sign-in was cancelled." Leave the page for 10 minutes
  (or note that this was skipped): "Sign-in took too long."
- [ ] **Step 3: Renewal.** With the user's yes, shorten nothing on the server. Instead, wait past the access token's
  expiry (read `expires_at` from the debug log line, which logs the expiry only), then use the app. It keeps working,
  and the log shows one refresh.
- [ ] **Step 4: Lapse.** With the user's yes, restart `hermes-dashboard`. Native refresh state is in memory, so the
  password provider's refresh may lapse; record what happens. If it does not lapse, end the session from the dashboard
  side as the user decides.
  - Expect the "Sign in to <label> again" notification within one push retry.
  - Tapping it opens the browser. After signing in, push resumes ("Iris is connected").
- [ ] **Step 5, iPhone:** Steps 1–2 and the lapse prompt in the app (the background notification if feasible).
  Confirm the sheet closes by itself.
- [ ] **Step 6:** Write RESULTS.md. Fix findings in their owning task's files with a test first. Log, commit, then
  `segment NB4 complete` (next: NB5, Opus).
- Deferred by the user (2026-12-08): Nous Portal / self-hosted OIDC live check, until they have an account.

### Task 12: Final review and PR

- [ ] **Step 1:** Review `55baccb..HEAD` against the spec, the Global Constraints and the Review Focus. Grep that no
  token reaches a log, `toString`, payload or DB, and that no direct `mintTicket()` remains outside `DashboardAuth` and
  `ServerConnection`.
- [ ] **Step 2:** `flutter analyze lib test` → No issues found; `flutter test --exclude-tags live` passes;
  `flutter build apk --release --split-per-abi --target-platform android-arm64` succeeds.
- [ ] **Step 3:** With the user's yes only: push and open the PR. The base is whichever of `feat/push` or `main` holds
  9.3 by then (ask). Log `done` with the sha.
