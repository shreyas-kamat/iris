# Native browser sign-in (PKCE) — design

Phase 9.4. Branch `feat/native-oauth` (from `feat/offline-cache` at `55baccb`, which is `feat/push` plus the log).
Status: draft for the user's approval, 2026-12-08.

## Intent

Iris is open source and meant for anyone's Hermes dashboard. Today it signs in only with a username and password (or
to an open dashboard). A dashboard whose only sign-in is through a browser is a dead end: the connect screen says
"browser sign-in, not supported yet" (`DashboardAccess.browserOnly` in `lib/data/net/dashboard_auth.dart`).

Two groups hit that wall, and this is for both:

- **Nous-hosted Hermes** users, who sign in with their Nous Portal account (Hermes provider `nous`).
- **Self-hosted** users who put their own OpenID Connect login in front of Hermes (Authentik, Keycloak, Pocket ID,
  Authelia...; Hermes provider `self_hosted`).

Success: such a user adds their dashboard in Iris, signs in once in the browser, and from then on every part of Iris
(chat, lists, images, voice, push, offline outbox, plugin installer, GenUI) works exactly as it does for a password
user, until their identity provider ends the session. When it does, they are told and can sign in again in one tap.

## Goals

1. Sign in to a dashboard that offers browser login, through the system browser, using Hermes' native-app flow
   (RFC 8252: PKCE + loopback redirect).
2. Keep that sign-in alive without the user: tokens in the keystore, access token renewed from the refresh token,
   in the app and in Android's push service.
3. When renewal is no longer possible, tell the user with a notification ("sign in again"); a tap opens the browser
   sign-in for that dashboard directly.
4. Every existing request path works with the new sign-in, with no feature left password-only.

## Non-goals

- Changing password sign-in. The username and password form stays as it is for password providers (my call: it works
  today, needs no browser hop, and Hermes' native flow would only hand the same form back in a browser).
- Cloudflare Access interactive (browser) login. Access still needs a service token, as today; it combines with
  browser sign-in because the two use different headers.
- Hermes' deployment session token (`X-Hermes-Session-Token`, a newer Hermes feature Conduit supports). Not in the
  Hermes version this is written against; a later small addition.
- Any server-side change: no route in `hermes-iris`, no upstream Hermes change.
- Demo mode: it never signs in, so nothing changes there.

## Anti-goals (would be failure even if it "works")

- A web view inside Iris for the identity provider's page. The user's saved passwords, passkeys and existing Portal
  login must work, and Iris must never be able to see what they type.
- A refresh token used twice past Hermes' 30 s replay window. Nous Portal and most OIDC providers treat reuse as theft
  and revoke the whole session, which would sign the user out on every device.
- Push silently stopping because a sign-in lapsed.
- Tokens anywhere but the keystore: not in the database, preferences, `ServerConfig`, logs, crash reports or the
  progress log.

## The server contract (read from hermes-agent `v2026.9.24`, `hermes_cli/dashboard_auth/`)

| Step | Route | Detail |
|---|---|---|
| Discover | `GET /api/auth/providers` | `{"providers":[{"name","display_name","supports_password"}]}`; 503 when none |
| Start | `GET /auth/native/authorize?provider=&code_challenge=&code_challenge_method=S256&redirect_uri=&state=` | Public. `redirect_uri` must be `http://127.0.0.1[:port]/...` or `http://[::1][:port]/...`; `localhost` and any custom scheme are refused (400). Empty `provider` with several providers renders a chooser page. Then the normal upstream round trip in the browser |
| Return | browser is redirected to `<redirect_uri>?code=<gw_code>&state=<state>` | `gw_code` is single use, 120 s TTL, bound to the S256 challenge. Pending login window: 600 s |
| Redeem | `POST /auth/native/token` `{code, code_verifier}` | `{access_token, refresh_token, token_type:"Bearer", expires_at, provider, user_id}`; any failure is a generic 400 and consumes the code |
| Use | `Authorization: Bearer <access_token>` | Accepted by the auth middleware on every auth-required route, including `POST /api/auth/ws-ticket` (the WebSocket still connects with a ticket) |
| Renew | `POST /auth/native/refresh` `{refresh_token, provider}` | New token set (refresh token rotates). `401 {"error":"session_expired"}` = start a new sign-in. 503 = provider unreachable, try later. Same old refresh token within 30 s gets the same rotated result (server single-flight + replay cache) |
| Support check | `GET /auth/native/authorize` with no parameters | 400 (validation runs first, nothing is stored) on a Hermes that has the flow; 404 on one that predates it |

There is no native logout: `/auth/logout` revokes only cookie sessions.

## Approaches

- **A. Dart only, with `url_launcher`.** Dart does everything and opens the page in an in-app browser tab (Custom
  Tab / `SFSafariViewController`). No native code. But Android cannot close a Custom Tab, so the user taps back from
  an "all done" page, and on iOS the Safari view shares no logins with Safari, so a Portal user signs in again every
  time.
- **B. Dart does the security work, a thin native channel opens and closes the browser. Chosen by the user
  (2026-12-08).** PKCE, loopback server, code exchange, storage and renewal stay in Dart, testable like the rest of the
  data layer. iOS uses `ASWebAuthenticationSession` (shares Safari's logins; Iris cancels the sheet the moment the
  redirect arrives, as Conduit does). Android uses a Custom Tab and brings Iris back to the front on the redirect.
  Cost: about a hundred lines of Kotlin and Swift, and the iOS part needs a real iPhone to verify.
- **C. An `iris://` redirect** via an upstream Hermes change or a `hermes-iris` route. Dropped: Nous-hosted users
  cannot install our plugin, upstream is not ours, and a second sign-in broker is security code we would own for
  nothing.

Why B: the people this is for are mostly Portal users who are already signed in to the Portal in their browser, and
they go through this flow again every time a session lapses (the notification path). B makes that one tap.

## Design

### 1. Discovery and the connect screen

`DashboardAuth.probe()` stops collapsing browser providers into "not supported". The probe result carries the
provider list (name and display name, and whether each takes a password). The connect screen shows:

- the username and password form when any provider takes a password (as today);
- one button per browser provider: "Sign in with <display_name>" (e.g. "Sign in with Nous Portal");
- both, when the dashboard offers both.

A dashboard whose Hermes predates the native routes (support check gives 404) keeps an explanation in place of the
buttons: browser sign-in needs a newer Hermes. A redirect or 401 on `/api/auth/providers` (today's other
`browserOnly` cases) keeps its current message: that is usually a proxy in front, not Hermes.

### 2. The sign-in flow

1. Dart creates the PKCE verifier (32 random bytes, base64url) and S256 challenge, plus a random `state`.
2. Dart binds an `HttpServer` on `127.0.0.1`, port 0 (any free port), path `/callback`. It answers only that path,
   only `GET`, only once, with a small "Signed in, return to Iris" page, and shuts down on the first valid hit, on
   cancel, or after 10 minutes (the server's pending window).
3. Dart asks the native channel to open `<dashboard>/auth/native/authorize?...&provider=<name>` and waits.
   - **iOS:** `ASWebAuthenticationSession`, `prefersEphemeralWebBrowserSession = false` (share Safari's logins), with
     a callback scheme that never matches, so only Iris can end it. Dart's server receiving the code ends it.
   - **Android:** a Custom Tab from `MainActivity`. On the code, Iris brings `MainActivity` back to the front, closing
     the tab above it. If Android refuses that (background activity start rules), the "return to Iris" page carries a
     button that opens Iris; the builder confirms which happens on the Moto G45 and keeps the fallback either way.
   - The user closing the browser (iOS reports it; Android: Iris comes back to the front without a code) cancels the
     flow: server shut, nothing stored, the connect screen says sign-in was cancelled.
4. The callback must match `state` exactly and carry a non-empty `code`, with no repeated parameters; an `error`
   parameter means the provider refused. Anything else fails with a plain message and nothing stored.
5. Dart redeems the code at `/auth/native/token` with the verifier, then proves the tokens by minting a WebSocket
   ticket, exactly as password sign-in does today. Only then is anything saved.

### 3. Tokens: where they live and who renews them

- `ServerSecrets` gains the token set: access token, refresh token, `expires_at`, provider name. The provider name
  is also kept non-secretly on the server's config, so a re-sign-in knows which button the user used. Saving a browser
  sign-in clears any saved username and password for that server, and a password sign-in clears tokens: one
  sign-in method per server.
- Requests carry `Authorization: Bearer <access token>` from the connection's Dio (an interceptor on
  `ServerConnection`), alongside the Access headers when there is a service token. Cookies are not used for these
  servers.
- **One owner for renewal.** Today three places each sign in again with the saved password on an unauthorized answer
  (`DashboardSession._connectOnce`, `PushStreamClient`'s transport, `ServerRepository`). They become one: the
  connection renews itself, by whichever method the server uses (password, or refresh token), and callers just ask
  for a ticket or retry once. That removes the duplication rather than adding a fourth copy.
- **Renewal rules:**
  - Renew before use when the access token expires within 60 s, and after any 401.
  - Within an isolate, one renewal at a time; everything waiting shares its result.
  - **Across isolates** (the app and Android's push service each hold the server): read the token set from the
    keystore immediately before renewing; if the stored refresh token differs from the one in memory, adopt the
    stored set instead of renewing. Write the new set to the keystore before using it. Together with the server's
    30 s replay cache this means a refresh token is never presented after it has been replaced.
  - 503 or no network: not a lapse. Keep the tokens, back off as the link does today, try again.
  - 401 `session_expired`: the sign-in has lapsed (section 4). Keep the provider name, drop the tokens.

### 4. When the sign-in lapses

- **Android, push service running** (the user's choice, 2026-12-08): the service posts a notification "Sign in to
  <server name> again" ("Iris can't reach <server> until you sign in."). It stops its stream for that server instead
  of retrying. Tapping it opens Iris and starts the browser sign-in for that server and provider at once. After a
  successful sign-in the app tells the service to reload, and push resumes.
- **App in the foreground:** the same prompt in the app (the existing connection status area), with a "Sign in"
  action that starts the browser flow. Offline cached reading keeps working meanwhile, as it does when the server is
  unreachable; queued writes wait.
- **iOS:** there is no background stream; pushes come from the APNs relay and keep arriving. The lapse is found the
  next time Iris talks to the server: if the app is in the background then, a local notification as on Android;
  otherwise the in-app prompt.
- One notification per lapse per server; signing in again (or removing the server) clears it.

### 5. Removing or switching servers

Removing a server deletes its tokens with its other secrets (as now). There is no native revoke route; the identity
provider's session ends on its own schedule. Switching servers needs nothing new: each connection has its own tokens.

### 6. Errors (plain words on the connect screen)

Browser could not open; sign-in cancelled; took too long (10 min); provider refused; security check failed (state
mismatch or malformed callback); dashboard rejected the code; dashboard too old for browser sign-in. None of them
mention HTTP codes unless nothing better is known.

### 7. Security

- The loopback server binds `127.0.0.1` only, a random port, answers one path once, and checks `state`; the verifier
  never leaves Dart except to `/auth/native/token`.
- Tokens only in the keystore; never logged (the `IrisLog` redaction rules cover the new fields); never in
  diagnostics or the progress log.
- Bearer over a plain-`http` dashboard is the same exposure as today's password over plain `http`; the existing
  cleartext warning on the connect screen covers it.
- Android: no new permissions. iOS: no new entitlements (`ASWebAuthenticationSession` needs none).

## Testing

- **Unit (Dart, fake dashboard):** PKCE pair, authorize URL, callback parsing (state mismatch, error, repeats,
  wrong path), loopback server lifetime, token exchange, the Bearer interceptor, renewal (expiry skew, 401, 503,
  `session_expired`, single-flight in one isolate, cross-isolate adopt-stored rule), probe with mixed providers and
  with an old Hermes, the lapse notification in the push service, and every caller that used to re-sign-in with the
  password still working for both methods.
- **Native:** the channel is thin; its behaviour is checked on devices.
- **Device pass:** Moto G45 (Android) and an iPhone, against the user's own dashboard (`hermes.shreyaskamat.in`,
  password provider, behind Cloudflare Access with a service token). Hermes' native flow brokers password providers
  through its own `/login` page, so the whole browser path runs there: authorize, the Hermes login page in the
  browser, loopback redirect, token exchange, Bearer use, renewal. Since the connect screen shows only the form for
  password providers, a **debug-only** switch (debug builds only, never in release) offers "Sign in in the browser"
  for a password provider. Check: sign in, use chat, voice, images and push; force a lapse; tap the notification;
  sign in again; push resumes.
- **Deferred (user's decision, 2026-12-08):** a live check against Nous Portal or a self-hosted OIDC provider. The
  user has no account yet; it runs when they do. Until then the upstream identity-provider leg (Portal's own pages,
  its token lifetimes, its refresh rotation) is verified only by Hermes' own tests, not by us.

## Left to the builder

Package choices (e.g. `crypto` for SHA-256 if not already present), the channel's method names, where the renewal
owner lives (`ServerConnection` or `DashboardAuth`), the notification channel (reuse push's or a new one), exact
copy within the wording above, and the Android bring-to-front mechanism.

## Open questions

None. (Test dashboard: the user's own server via the debug switch; Nous Portal check deferred, see Testing.)
