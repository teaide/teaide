# TeaIDE cloud

Built 2026-12-12. This is the first piece of the network in [`network.md`](network.md) §11.5: rendezvous and a blind relay. It is for one person and their own devices, for example a Mac and an iPhone. It runs locally (`docs/dev.md`) and on an Ubuntu machine through puppetx (`infra/cloud/`): Caddy terminating TLS in front of the server on loopback, the sign-in config placed by hand, a daily backup (`docs/dev.md`). It runs at cloud.teaide.dev.

People sign in with GitHub, Google, Microsoft, Apple or their company's SSO, finishing in the browser (below). The shell's sheet is board L; the command line does the same:

```
teaide cloud login --with github|google|microsoft|apple --server URL [--device NAME]   # sign in in the browser; enrols this machine
teaide cloud login --email WORK_EMAIL --server URL [--device NAME]                    # the company's SSO for that email's domain
teaide cloud login --name NAME --server URL [--device NAME]                           # by name, only on a server started with --local-sign-in
teaide cloud devices [--json]                                 # the account's live devices
teaide cloud revoke DEVICE                                    # remove a device by name or id; its link drops at once
teaide cloud connect DEVICE [--relay]                         # open that device's core here
```

## In the shell

A core's server is `Release.cloud_origin` (`release/release.ml`, the one place the domain is written), or `TEAIDE_CLOUD=https://host[:port]` when set (`http://` only to this machine or the local network, see Transport below). Home's top line says **Sign in**; the sheet (board L: account-out, account-sso, account-code) offers exactly the providers the server offers (`GET /sign-in/providers`), in the board's order, and Continue with SSO under At work when the server knows any company. A press starts the sign-in, the core opens its page in the browser, and the sheet shows **Finish in your browser** with the page's code, Cancel and Open the page again; once the person has signed in there it turns into Your devices by itself. The device is named after the host. Signed in, the top line shows the face and the name, which open **Your devices** (board L): the account with Sign out, this computer and the account's other devices with Revoke, the phones paired here, how a phone reaches this computer, and Add a device. Signing in in the sheet starts the core's link to the server at once (stderr `cloud: linked to … as …`), with no restart, and Sign out stops it (`cloud: unlinked`), removes this computer from the account and forgets `cloud.json`. Only the owner sees the sheet: a guest's or member's socket gets none of its frames. The core reads the account's devices again every 20 seconds. Every request to the server gives up after 10 seconds as unreachable, and so does every Cloud call a widget makes (sign-in, sign-out, Revoke, the devices, a test notification), however many requests it chains: a server that takes the connection and never answers ends the call with "The TeaIDE cloud isn't answering. Try again in a moment." and clears its pending state instead of waiting forever (`test/e2e/devices.mjs` stops the server in the middle of a Revoke). A Revoke or Unpair card names the device, never its id. The server records spans, metrics and logs over OTLP when `OTEL_EXPORTER_OTLP_ENDPOINT` is set or `--telemetry FILE` names the settings, and nothing otherwise (`docs/observability.md`, "Cloud server"). The server writes its log lines to stderr through a bounded queue that never blocks a request (when nobody reads the pipe, lines are dropped and counted), and SIGTERM or SIGINT always stops it (`test/pbt/cloud/unread_output.ml`). The sheet is the factory widget `packs/home/devices`, on the public `Cloud` and `Phone` modules; the owner's socket drives it through `cloud.sign_in`, `cloud.sign_out` and `cloud.revoke` (`core/cloud/account.ml`). With no server set, the sheet says so and names `TEAIDE_CLOUD`.

## What it does

- **An account per person.** A server serves any number of accounts, one per identity: the first sign-in with an identity creates its account, named as the provider names the person. Signing in again under the same name opens a new session for that account and reuses this machine's device: a core keeps its keys in `cloud.json` and signs in with them again, and the server answers an enrolment whose signing key a live device of the account already has with that device, so any number of sign-ins from one key leave one device (`test/pbt/cloud`). A core signs in once at a time. Only when another live device with *different* keys already has this machine's name (a fresh config folder on the same computer, say) does it enrol beside it as `<name> 2` and say which device holds the name; the old one stays listed with Revoke and is never revoked silently. A v0 database's one account moves into `accounts` the first time a new server opens it, with its identity `(dev, name)`, so it still signs in by name on a server with `--local-sign-in`.
- **Identities.** `Identity.t` (`cloud/wire/identity.ml`) is one constructor per provider: `Github {user}` (the numeric user id, never the login, which can change), `Google sub`, `Microsoft {tenant; user}` (`tid` and `oid`: Microsoft's `sub` differs per app), `Apple sub`, `Work {issuer; user}` for a company's OpenID provider, and `Dev name`, the sign-in by name, which a server takes only when started with `--local-sign-in` (never by default; `local_off`, 403, otherwise).
- **What a device is.** Each device records its kind, `phone` or `computer`, when it enrols (`Cloud_wire.Kind`, the `kind` column of `devices`): a core enrolling itself (`teaide cloud login`, the Sign in sheet) is a computer; a phone signing in through the PWA enrols as a phone. A phone enrols itself from its browser ("The phone's browser through the cloud", below) and pairs with one computer, which lists it as a phone paired here. The column is added to a database made before it existed (`ALTER TABLE` through sqlgg on every open, harmless once it is there), and a device enrolled before kinds were reads as unknown, never guessed from its name. A device keeps the kind its first enrolment recorded through any re-enrolment with its key; one with none records the kind of its next enrolment, so a core signing in again fills its own (`test/pbt/cloud`, "a device keeps the kind…"). Your devices draws it (`Cloud.devices`'s `form`, docs/apps.md).
- **Devices.** `teaide cloud login` makes an Ed25519 key (to sign challenges) and an X25519 key (for end-to-end keys) on the machine. Only the public halves go to the server. The secrets stay in `<config>/cloud.json`, mode 0600.
- **Device sessions.** These use challenge and response:
  - `POST /challenge {device}` returns 32 random octets.
  - The device signs `"teaide cloud v0 device session\n" ^ device_id ^ "\n" ^ challenge`.
  - `POST /session` returns a device session for one day.
  - A challenge works once and expires after 120 s. A revoked device gets no challenge, and its sessions are deleted.
- **No secrets in URLs.** Sessions travel only in `Authorization: Bearer …`. The server stores only their SHA-256 digests.
- **Presence.** A signed-in core keeps a WebSocket open to `/link` and announces its own origin and its direct candidates:
  - loopback always;
  - the LAN address only when `TEAIDE_CLOUD_LAN=<ip>` is set.

  Every link of the account hears `presence`, the account's other devices whose cores are online.
- **Connect.** `teaide cloud connect Mac` waits for the Mac in the presence list. It tries each candidate directly: 2 s to connect, 15 s for the handshake. If none answers, it opens a stream through the relay. It then serves the Mac's core on a local port with `Node.Proxy`, so the browser sees the core as its own origin.
- **The core still asks for its token.** The cloud only carries bytes. The page, `/ws` and `/device` need the core's own token or cookie, exactly as on the LAN.

## Signing in

Every provider goes the same way, so the core never holds a provider's secret and the browser never holds TeaIDE's:

1. The core calls `POST /sign-in/start {provider}` or `{email}`. The server answers a code (`User_code`: 8 symbols of Crockford's base32 as `XXXX-XXXX`, ambiguous letters read as digits), the page `<base>/sign-in/in_<32 hex>` and a poll secret (32 random octets; the server keeps only its SHA-256). The core opens the page with `open` or `xdg-open` (`TEAIDE_BROWSER` names another program, as tests do) and the sheet shows the code.
2. The page shows the same code and Continue. Continue (`/sign-in/<page>/continue`) sends the browser to the provider with a fresh `state`, a PKCE S256 challenge and, for OpenID, a `nonce`. Each Continue mints new ones, so only the latest state is accepted.
3. The provider sends the browser back to `<base>/sign-in/callback/<provider>`. The server finds the sign-in by its state (compared in constant time, accepted once), checks the answer came back to that provider's address, trades the code at the token endpoint over TLS with the client secret and the PKCE verifier, and reads the identity: GitHub's `GET /user`, else the ID token (`core/openid/id_token.ml`: issuer, audience and `azp`, expiry with 5 minutes' skew, the nonce, a subject; `alg: none` is refused, HS256 is checked with the client secret). It finds or creates the account and the page says "You’re signed in. Return to TeaIDE."
4. The core polls `POST /sign-in/poll {poll}` every 2 s, gets the account session once, and enrols this device exactly as before (keys, challenge, device session). `POST /sign-in/cancel {poll}` ends one early.

A sign-in works for 15 minutes and is answered to its core once. Pending sign-ins live in the server's memory: a restart forgets them and the person starts again. The pages are small static HTML with no script, `no-store` and `no-referrer`.

### Limits

Every endpoint anyone may call goes through a token bucket per client (`cloud/server/gate.ml`, on the relay's `Limit`): the client is the peer's address, an IPv6 address's /64, and the last `X-Forwarded-For` entry only when the peer is `127.0.0.1` (Caddy, which replaces what a client sends there). Over its bucket a call gets 429 `rate_limited` with `Retry-After` in whole seconds and `retry_after` in the body. The hosted numbers are `Service.launch`:

| What | Endpoints | Limit |
| --- | --- | --- |
| Calls that leave state | `POST /sign-in/start`, `POST /challenge`, `POST /signin` | 20 at once, then one every 3 s, per client |
| Other open calls | `GET /`, `GET /sign-in/providers`, `POST /sign-in/poll`, `POST /sign-in/cancel`, `GET /sign-in/<page>`, `GET /sign-in/<page>/continue`, `GET`/`POST /sign-in/callback/<provider>`, `POST /session` | 120 at once, then one every 250 ms, per client |
| Clients tracked | both kinds together | 16384 buckets; a full bucket is forgotten when room is needed, and clients beyond that share one bucket a kind |
| Sign-ins under way | the server's memory | 10000; past that a start gets 503 `sign_ins_full` with `Retry-After` until the oldest expires |
| The relay | `/link`, per account (authenticated) | 4 MiB/s, 16 MiB at once (Threat model, Floods) |

A full table refuses a new sign-in rather than evicting the oldest: a started sign-in is a code a person is already reading, and evicting it would let a flood break every sign-in in progress, while a refusal only delays new ones and is said at once. The authenticated endpoints (`/devices`, `/devices/<id>/revoke`, `/link`) have no per-client limit. `test/pbt/cloud/pbt_cloud_limits.ml` checks the bucket never admits more than its burst plus its rate over any window, the table's bound, the addresses, the cap, and the handler's 429 and 503.

### Configuring sign-in

Client ids and secrets live in a JSON file the operator writes on the server's machine, never in this repository: `teaide-cloud --config FILE` or `TEAIDE_CLOUD_CONFIG=FILE`. `--base-url URL` (or `base_url` in the file) is the server's public origin, which the callbacks start with; on the hosted server the machine definition passes `Release.cloud_origin`. Only the providers in the file are offered; Apple stays off until it is there.

```json
{
  "github":    { "client_id": "…", "client_secret": "…" },
  "google":    { "client_id": "….apps.googleusercontent.com", "client_secret": "…" },
  "microsoft": { "client_id": "…", "client_secret": "…" },
  "apple":     { "client_id": "com.example.teaide.signin", "team_id": "…", "key_id": "…", "private_key_file": "/etc/teaide/AuthKey_KEY.p8" },
  "sso": [ { "domain": "acme.com", "issuer": "https://acme.okta.com", "client_id": "…", "client_secret": "…" } ]
}
```

Register each client with its callback, `<base>/sign-in/callback/<provider>`, where `<base>` is `Release.cloud_origin`:

| Provider | Register at | Callback | Notes |
| --- | --- | --- | --- |
| GitHub | an OAuth App (github.com/settings/developers) | `<base>/sign-in/callback/github` | scope `read:user user:email`; the identity is the numeric user id |
| Google | a Web client (console.cloud.google.com, APIs & Services, Credentials) | `<base>/sign-in/callback/google` | scope `openid email profile`; the identity is `sub` |
| Microsoft | an app registration (Entra admin center), "any organisation and personal accounts", Web platform | `<base>/sign-in/callback/microsoft` | the `common` endpoint; the issuer is checked per tenant (`tid`); the identity is (`tid`, `oid`) |
| Apple | a Services ID with Sign in with Apple, and a key (developer.apple.com) | `<base>/sign-in/callback/apple` | `response_mode=form_post`; the client secret is an ES256 JWT the server signs with the `.p8` key, 5 minutes at a time; the name comes only on the first sign-in |
| A company | an OpenID Connect web app at its provider (Okta, Entra, Google Workspace…) | `<base>/sign-in/callback/sso` | found by the work email's domain, then OpenID discovery at the issuer; SAML is not supported |

Every URL must be `https://`, or `http://` to loopback for a fake provider in tests (`authorize_url`, `token_url`, `api_url` and `issuer` override each provider's own, so `test/pbt/cloud/fake_providers.ml` and `test/e2e/fake-providers.mjs` run every flow offline).

## The wire

`cloud/wire` holds every type and its JSON codec. Identifiers are typed (`a_`, `d_` and `s_` plus 32 hex digits). Names are 1–64 bytes of UTF-8 with no control characters. Keys are exactly 32 octets, in base64url.

| Route | Who | What |
| --- | --- | --- |
| `GET /sign-in/providers` | anyone | `{providers, sso, local}`: the providers offered, whether companies' SSO is (`offered` or `none`), and the sign-in by name |
| `POST /sign-in/start {provider}` or `{email}` | anyone | `{code, page, poll, left}`; `provider_off` or `no_sso` (404) |
| `POST /sign-in/poll {poll}` | the poll secret | `{state: "waiting"}`, or `{state: "signed", signed: {account, session, via}}` once; `sign_in_expired` (410), `sign_in_failed` (401) with the report, `sign_in_unknown` (404) |
| `POST /sign-in/cancel {poll}` | the poll secret | forgets the sign-in |
| `GET /sign-in/:page`, `GET /sign-in/:page/continue`, `GET`/`POST /sign-in/callback/:provider` | the browser | the pages and the provider's return |
| `POST /signin {name}` | anyone, on a server started with `--local-sign-in` | `{account, session, via}` (an account session, 30 days); else `local_off` (403) |
| `POST /devices {name, sign, box, kind}` | account session | enrol a device, `kind` `phone` or `computer` (absent from older clients); a live device with the same `sign` key is answered as it is, with this `kind` recorded only if it had none; else `device_name_taken` (409) if a live device has the name |
| `GET /devices` | either session | the account's live devices, each with its `kind` when one was recorded |
| `POST /devices/:id/revoke` | account session | revoke; the device's links are dropped |
| `POST /challenge {device}`, `POST /session {device, challenge, signature}` | anyone | a device session |
| `GET /link` (WebSocket) | device session | presence and streams |

Refusals are typed problems such as `{code: "rate_limited", retry_after}`, with status 401, 403, 404, 409, 429 or 400.

On `/link`, a device sends a batch of `serve`, `open`, `frame` and `close` messages as one JSON text frame. It waits for `taken` before sending the next batch, because Dream 1.0.0 loses WebSocket messages that arrive back to back. The server sends `presence`, `opened`, `frame`, `closed`, `refused` and `taken`, one per frame.

A link never outlives its peer:

- **Keepalive.** A core with nothing to send sends an empty batch every 20 s. A batch not answered by `taken` within 30 s closes the socket, and the core links again.
- **Idle.** The server drops a link that has sent nothing for `--idle` seconds (60 by default).
- **A failed send drops the link.** A send that fails, or does not finish within 10 s, drops that link and closes its streams.
- **The writer cannot spin.** The server serves Dream through its own connection loop (`cloud/server/listen.ml`). A write that fails closes the socket and ends the connection at once. Dream's own loop leaves the unwritten bytes queued in the WebSocket writer, which then retries `writev` on the dead socket forever. `test/pbt/cloud/dead_peer.ml` kills a peer in the middle of a send, then checks that `/devices` answers within 1 s and the server stays idle.

## The crypto

- **The tunnel's first frame.** Each side sends `{device, hello}` in the clear, where `hello` is a fresh X25519 key. Every later frame is sealed.
- **The shared secret.** Each side computes `X25519(eph, eph') ‖ X25519(static, static')` from the fresh keys and the devices' own box keys.
- **Key derivation.** HKDF-SHA256 uses the salt `"teaide cloud v0 channel"` and the info `"teaide cloud v0 keys"` followed by the transcript. The transcript is both hellos and both static keys, in opener-then-answerer order. The output is 64 octets: one key for each direction.
- **Frames.** ChaCha20-Poly1305 seals each frame. The nonce is a 64-bit counter per direction, preceded by 4 zero octets.
- **Detection.** A frame that was changed, replayed, reordered or sealed for another stream fails to open, and the tunnel closes.
- **Same path either way.** Direct connections and relayed ones use the same handshake. Only the carrier differs:
  - direct: frames with a 4-octet length prefix over TCP;
  - relayed: base64url `frame` messages on `/link`.
- **Many streams on one link.** A link sends batches of at most 1 MiB of frame data: its own messages (serve, open) first, then one frame from each stream with something waiting, in turn. A stream may have 64 frames waiting; the next waits for room. So a 2 MB answer on one stream never keeps another stream's handshake past its 15 s, which is what broke a browser opening a core through the relay over the internet (`core/cloud/outbox.ml`, `test/pbt/cloud/pbt_cloud_outbox.ml`).
- **Who may connect.** The answering core accepts a peer only if the peer is a live device of the same account, according to a `GET /devices` no older than 10 s. A relayed stream must also come from the device that the server says opened it.

## Transport

`Cloud_wire.Origin` reads `https://host[:port]` for any host and `http://host[:port]` only for a host on this machine (`localhost`, `*.localhost`, 127.0.0.0/8) or on the local network (10/8, 172.16/12, 192.168/16, 100.64/10, 169.254/16, `.local`, `.internal`, `.lan`, `.home.arpa` or a one-label name); an IPv4 address in any other notation never reads. `core/cloud/line.ml` opens every connection the core makes to the cloud: TCP for `http://`; for `https://`, TLS through the system's libcurl (`core/cloud/tls_stubs.c`, connect only, HTTP/1.1, TLS 1.2 or later), which checks the certificate against the system's roots and the host name, with no way to turn that off. `TEAIDE_CLOUD_CA=FILE` makes that PEM file the only root, and only for an `https://` origin on loopback: `test/e2e/cloud.mjs` puts a TLS front with a throwaway CA, made for the run, between the cores and the server, and checks that a certificate for another host and one from another CA are refused. No OCaml TLS library: `tls` needs `x509` and `mirage-crypto-pk`, which need the LGPL `zarith` and GMP. The server itself stays plain HTTP behind a TLS-terminating proxy.

## Threat model

- **A curious server or relay** sees who is online, when, and how many bytes each stream carries. It never sees plaintext. `test/pbt/cloud/pbt_cloud_relay.ml` checks this: no 8-octet run of plaintext ever passes through the hub.
- **A malicious server** can do more in v0, because it is trusted for the key directory. It could list a key of its own as one of your devices, act as the man in the middle, or enrol a device of its own. Even then it does not get the core: the core's token is still required, and it never leaves the machine through the cloud. The fix comes with "Add a device" (next steps).
- **The network between a device and the server** is TLS for an `https://` server, which the hosted one is (`Release.cloud_origin`): every request, the `/link` WebSocket and so every relayed stream (see Transport). Plain `http://` reaches only loopback or the local network, for development and OrbStack. Frames are end-to-end sealed either way, but sessions are bearer tokens.
- **Signing in.** A person proves who they are to their provider; the server trusts an ID token because it got it straight from the provider's token endpoint over TLS (OpenID Core §3.1.3.7), and checks HS256 signatures with the client secret where a provider uses them; RS256 signatures are not checked (no RSA without an LGPL bignum). PKCE, a state that works once and the nonce stop a code or a token from another session. The code on the page and in the sheet lets the person see that the page is the one their own TeaIDE opened; a page with another code, or one nobody started, says to close it. The poll secret never leaves the core and the server keeps only its digest. With `--local-sign-in` anyone who reaches the server signs in by name: never on a server beyond the machine.
- **A guest's link** carries the invite's secret in its fragment, which no server sees. The cloud gets a door key derived from it, from which neither the secret nor the stream proof follows, and the core keeps only its digest: see "Guests through the cloud".
- **A lost device.** Run `teaide cloud revoke` from another device; revoking this very device from its own CLI forgets `cloud.json` too. Its sessions are deleted, its challenges are dropped, and its open links close at once (`Hub.revoked`).
- **Telemetry.** With an OTLP endpoint set (off by default), the server sends its spans, metrics and logs to the operator's backend: routes, outcomes, providers, counts and the opaque ids of accounts and devices, never a session, a poll secret, a code, OAuth state, a client secret, an email, a provider's id for a person, a name, a key, stream data or an address (`docs/observability.md`, "Cloud server"; `test/pbt/cloud/pbt_cloud_telemetry.ml` checks every exported byte against the secrets its flows used). A core's request carries `traceparent` only when the core records the span it is made under.
- **Floods.** Each account has a token bucket: 4 MiB/s with a 16 MiB burst. Every message costs 256 octets plus its data. A frame over budget closes its stream at both ends and gets `rate_limited` with `retry_after`. The endpoints anyone may call are limited per client, and the sign-ins under way are capped (Signing in, Limits).

## The phone's browser through the cloud

A phone opens its Mac from any network with nothing installed: its browser loads the shell from `https://app.teaide.dev` (`Release.app_origin`), signs in to the cloud, enrols itself as a device of kind `phone`, and reaches the Mac's core through the relay, sealed end to end. The cloud server process never sees plaintext, the pairing code or the phone's credential. The page that does the sealing is code too, though: whoever controls the host that serves `app.teaide.dev` could change it. So that host is not the cloud's: the app is served by Cloudflare Pages (the project `teaide-app`, `scripts/publish-app.sh`), apart from the cloud host and its Caddy, and someone with root on the cloud host can read and drop sealed traffic but cannot change the phone's page. Against whoever controls the Cloudflare account, or the Pages deploy, the page is only as safe as the files it is served. Being listed in the account is never enough: the phone pairs once with a code the Mac shows, exactly as on Wi-Fi.

```
phone browser (app.teaide.dev)                cloud.teaide.dev                  Mac core
  shell www, static ─────────────────────── Caddy files
  keys: Ed25519 + X25519, kept as JWK with the enrolment
  POST /sign-in/start {provider, back: app} ─► page ─► provider ─► 303 app.teaide.dev/#signed
  POST /sign-in/poll, POST /devices {kind: phone}, /challenge, /session   (CORS: app origin only)
  /link (Sec-WebSocket-Protocol: teaide.link.v0, dev.<session>) ═══ relay ═══ /link ◄── the core's link
  stream: {device, hello, claim, paired?} clear, then sealed frames ═══════════► bridge ─► the listener, side Relayed
```

### The browser's keys

- `elements/phone.ml` (Melange, bundled as `www/phone.js`, the global `TeaidePhone`) makes an Ed25519 key and an X25519 key with WebCrypto at enrolment and keeps their private halves as JWK inside the enrolment in IndexedDB (`teaide-phone`, store `kv`, key `enrolment`), so a device and the keys it enrolled are written and forgotten together. Not `CryptoKey`s: WebKit (Safari, every iOS browser) cannot put an X25519 `CryptoKey` in IndexedDB — the write reports success and nothing is kept — so each page made new keys and every `/session` failed (`Signature_invalid`). In memory the page imports them non-extractable. Only the public halves leave the page. Safari 17, Chrome 133 and Firefox 130 have both curves. `test/e2e/phone-cloud.mjs` runs the phone in WebKit.
- An installed iOS app has its own storage, so it signs in and pairs once more; revoking either is independent.
- What IndexedDB holds: the enrolment (the device `d_…`, its name, the account's name, how it signed in, and its keys), the chosen Mac, and per Mac the phone's credential from pairing (`paired:<mac>`). Sessions stay in memory.

### Signing in and enrolling

1. The page offers exactly what `GET /sign-in/providers` answers, in the Mac's words: Continue with each provider, and Continue with SSO under At work when `sso` is offered, which asks for the work email. Then `POST /sign-in/start {provider, back: "app"}` (or `{email, back}`). `back` is `core` when absent. The poll secret and the way the sign-in began go to `sessionStorage` (`teaide-sign-in`), and the page goes straight to `<page>/continue`, the provider or the company's: the phone is the browser, so there is no code to compare. `no_sso` and an email that does not read keep the email page, with the Mac's words under the field.
2. After the provider, the callback of a sign-in started with `back: app` answers `303` to `<app origin>/#signed` instead of "Return to TeaIDE" (and so does the sign-in page itself, once signed). The app origin is the server's `--app-origin` (`Release.app_origin` on the hosted server); without one the server shows its own page. No secret travels in the URL: the page polls with the secret it kept.
3. `POST /sign-in/poll` gives the account session once; `POST /devices {name, sign, box, kind: "phone"}` enrols the phone (the server already takes `phone`); `/challenge` and `/session` give the device session, the challenge signed with the enrolment's Ed25519 key. A pending sign-in wins over a kept enrolment, and an enrolment the cloud refuses (revoked, unknown, a proof that fails) is forgotten, so signing in again always enrols afresh instead of retrying a dead device.
4. **CORS.** The server answers `OPTIONS` and adds `Access-Control-Allow-Origin` only for its `--app-origin`, with `Authorization` and `Content-Type` allowed, no credentials (nothing is a cookie). Any other origin gets no CORS headers, so a browser on another site cannot read an answer.
5. **The link.** A browser cannot set `Authorization` on a WebSocket, so `/link` also takes the device session as the second subprotocol, `Sec-WebSocket-Protocol: teaide.link.v0, dev.<session>`; the server answers `teaide.link.v0`. A `/link` request that sends an `Origin` must send the app origin (cores send none).

### The /link client and the sealed channel

The page speaks the same `/link` as a core (`cloud/wire/link.ml`): batches, one at a time, each waiting for `taken`; an empty batch every 20 s; base64url data. A phone only dials: it never sends `serve`, so it is never in presence and nobody opens a stream to it.

Each relayed stream is sealed as in "The crypto" above, with one addition that binds the stream to what only the phone and the Mac know (`Cloud_seal.Channel.vouched`):

- The phone's clear first frame is `{device, hello, claim, paired?}`: `claim` is `asking`, `pairing` or `paired`, and `paired` names the Mac's device record for this phone (`dev-3`). The Mac answers in the clear with its own hello, as for a Mac.
- The input keying material is `X25519(eph, eph') ‖ X25519(static, static') ‖ proof`, the salt `"teaide phone v0 channel"`, the info `"teaide phone v0 keys"` and the same transcript. The `proof` is 32 octets:
  - **asking:** `SHA-256("teaide phone v0 asking")`, a constant: anyone signed in as the account can ask, and asking only makes the Mac show a code;
  - **pairing:** `PBKDF2-HMAC-SHA256(code, salt = "teaide phone v0 pairing\n" ‖ transcript, 1,000,000 rounds, 32 octets)` (`Cloud_seal.Channel.Proof.rounds`), the code as its 8 symbols (`Devices.Pairing_code`, Crockford, upper case, no dash), the transcript both hellos and both box keys as in the info;
  - **paired:** `HKDF-SHA256(salt "", ikm credential, info "teaide phone v0 paired")`, the phone's key. The Mac keeps that key, not the cookie's fingerprint, in `devices.json` beside the phone's cloud device and box key (its bond, `Devices.Registry.bond`), written when the phone paired through the cloud.
- The Mac tries the derivation of the claim the hello makes: the bonded device's key, only when the stream's peer is the bonded cloud device with the bonded box key, or each live code in turn. A frame that opens under none of them is answered in the clear with `{refused: "code" | "locked" | "unpaired" | "busy"}` and the stream closes: a wrong code counts toward the lock (five in a row stop every code, `Devices.Pairing.missed`; only a pairing clears the count, a new code does not), and the misses are kept in `devices.json` for Wi-Fi pairing too. A Mac stretches at most two codes at once, off the main loop; a third pairing stream is refused `busy`.
- **Why the code is stretched.** A code has 40 bits. Online guessing is cut by the lock, but a malicious cloud could do better: it lists its own box key as the Mac, answers the phone's pairing stream with its own hello, and then knows every input of the derivation except the code, and the phone's first sealed frame is predictable. With a plain hash it could try all 2^40 codes offline on GPUs within the code's 300 s and pair with the real Mac as the phone. Stretched by a million rounds over that stream's own hellos, each guess costs a million HMACs and serves that one stream only, so 2^40 guesses (2^60 HMACs) do not fit in 300 s. The phone pays the million rounds once per typed code (WebCrypto's PBKDF2, under a second on a phone).
- **Unauthenticated refusals.** The clear refusals are not sealed, so a cloud can forge them. The phone never forgets its credential on one: an `unpaired` answer shows the pair form with "That didn't pair. Ask for a new code.", and the credential stays until a new pairing replaces it.
- So a malicious server that lists keys of its own as the phone or the Mac still cannot open a stream: it lacks the code, or the phone's key and its box key. The key and the code never travel in the clear.
- ChaCha20-Poly1305 comes from `@noble/ciphers` (MIT; no browser has it in WebCrypto); X25519, HKDF-SHA256, SHA-256 and Ed25519 are WebCrypto's (`elements/phone_seal.ml`). `test/pbt/cloud/phone_vectors.ml` writes vectors from `cloud/seal` (keys, hellos, the pairing and paired proofs, a signed challenge, sealed frames both ways), and `test/e2e/phone-seal.mjs` checks the page's own code (the built `phone_seal.mjs`) against them in node, byte for byte, with fast-check properties beside them; `test/pbt/cloud/pbt_cloud_phone.ml` holds the OCaml side's.
- The Mac-to-Mac channel (`Cloud_seal.Channel.agree`) is the same derivation with an empty proof and its own salt and info, so its bytes are as before.

### What goes over a stream

One stream carries one request or one socket (`core/cloud/phone.ml`, `Cloud.Phone`). After the handshake every frame is sealed; the first two are JSON:

| Frame | From | What |
| --- | --- | --- |
| opening | phone | `{v: 1, shell, open: "socket", path}`, `{v, shell, open: "fetch", method, path, body}` (paired claim), `{v, shell, open: "ask", name}` (asking) or `{v, shell, open: "pair", name}` (pairing) |
| answer | Mac | `{answer: "opened"}`, `{answer: "fetched", status, type, body}`, `{answer: "asked"}`, `{answer: "paired", device, name, credential}`, or `{answer: "refused", refusal, core?}` |
| then | both | a socket's messages, one sealed frame each, as they are; an empty frame ends that direction |

- **The refusals** are typed (`Cloud.Phone.refusal`): `version` (with the core's version), `unpaired`, `opening` (an opening that does not read, or a `path` that is not a request target: it must start with `/` and hold only printable ASCII without a space, `Cloud.Phone.Target`), `code`, `used`, `expired`, `locked`, `name`, `socket` and `busy`.
- **Wrong codes** count towards the lock only while a code is live, and only for a code's lifetime (300 s): misses typed with no live code, or longer ago, never lock a fresh code on its first typo (`Devices.Registry.miss`).
- **Asking** makes the Mac mint a code (`Devices.Pairing.ask`), which it logs as `device.asked {pairing, name, expires}`, without the code: the log is what widgets may listen to. One asked code is live at a time (a new ask replaces the last), an ask within 5 s of the last is refused `busy`, and the name must be a person's name (`Collab.Person.Name`). The Mac's shell reads the live codes with `device.asks` (owner and paired phones; a member gets none), and a widget only through the feed `phone.asked`, for apps whose rights say `devices: pair` or `reach`. `device.asks` is not an MCP tool, so a live code never enters a model's context; the API parity baseline (`shell/apiparity/baseline`) keeps it and its reply `pairing.asks` as the shell's own. The Mac's Home shows the card "“iPhone” asks to reach this Mac" under Waiting for you, with the code, Not mine (`device.decline`, the code stops: `device.declined`) and Make a new code (`device.pair {replaces}`, a new `device.asked` with the same name). The card leaves on `device.paired`.
- **Version skew.** `v` is the stream protocol's version, and `shell` is the release the page came from (`Node.Release.version`, stamped into `phone.js` when it is built). The protocol alone decides: a page that speaks the Mac's `v` always connects, whatever the two releases, so an app host that still serves an older release (a release that skipped `scripts/publish-app.sh`) never locks a phone out. Bump `Skew.protocol` whenever the shell and the core stop understanding each other across releases. A different `v` is refused with `refused: version, core: "<its release>", v: <its protocol>`, before anything else runs. The page then shows the version screen (below) and does not retry: `older` when the Mac speaks the lower protocol, else `newer`; after Reload brings back the same release (`sessionStorage` `teaide-reloaded`), `stale` says the new app isn't published yet instead of offering Reload again. Both sides read one rule, `Skew.between` (`core/cloud/skew`, native and Melange): the same protocol is `Speaks` with which release is behind (numbers by value, 0.1.10 after 0.1.9, before words), a different one names the lower side; its property tests are `test/pbt/skew`, and `test/e2e/phone-cloud.mjs` signs in with a phone stamped an older release than its Mac.
- **The bridge** (Mac side) never pumps raw bytes for a phone: a peer of kind `phone` always gets the bridge, never `Tunnel.pump`. For `socket` and `fetch` it opens an in-process connection to the listener (a socket pair, `Listener.started.relayed`) on a side of its own, `Relayed device`, writes the request with `Origin: <app origin>`, and translates the answer: a `101` and WebSocket frames, or the status and the body. `pair` redeems the code with `Devices.Pairing.redeem` and hands the phone its credential inside the sealed stream; there is no cookie.

### How the core admits a relayed phone

- `Relayed device` is a side of the listener beside `Loopback` and `Network`. Its principal is `Phone device`, the device the bridge proved with its bond; there is no token and no cookie on it, and it never admits the launch token, invitations or SSO. A revoked device has no bond to prove, so its streams close; a revocation also cuts its open sockets (`Devices.Pairing.revoked`), as on Wi-Fi.
- **The `Origin` check** on that side accepts exactly the app origin (`Release.app_origin`, or `TEAIDE_APP_ORIGIN` for tests), which the bridge itself writes: a phone's page never reaches the listener directly. In the browser the same check is the cloud's: CORS and the `/link` origin.
- Routes on `Relayed`: `/device`, `/push-key`, `/unpair`, `/ws`, `/collab/*` and terminals, as for a paired phone; the page's files never (they come from the app origin).

### What the page shows (board L, the w-* states)

`TeaidePhone` keeps one state and sends it as the event `teaide-cloud` (`detail`), which `connect.js` hands the shell as `["cloud", detail]`. Board L ("Your phone from anywhere", People.dc.html) draws each:

| State | When | Board |
| --- | --- | --- |
| `signed-out {providers, sso}` | no device of the cloud on this page; without `providers` while the cloud does not answer (asked again every 4 s) | w-start |
| `at-work {email, refused, domain?, providers, sso}` | the cloud did not start a company's sign-in: `refused` is `no-sso` (with the `domain`) or `not-an-email` | w-sso-none (w-sso is the page's own) |
| `signing {provider}` or `{email}` | back from the provider or the company's sign-in, polling | w-signing, w-signing-sso |
| `sign-in-failed {provider}` or `{email}` | the sign-in did not start or the poll ended without one; neither when the page did not begin it | w-signin-failed |
| `choosing {account, via, phone, macs: [{device, name}]}` | signed in, no Mac chosen (no Mac: w-none) | w-macs |
| `asking {device, name}` | the Mac is making a code | w-ask |
| `pairing {device, name, refused}` | the code is to type; `refused` is `wrong`, `expired`, `locked` or `unknown` after a try | w-code, w-wrong, w-expired, w-locked |
| `connecting {device, name}` | a paired stream is opening | w-connecting |
| `offline {device, name}` | the link or the Mac's stream does not answer | w-offline |
| `older` / `newer` / `stale {device, name, core, shell}` | the Mac refused the shell's protocol; `stale` when a reload brought back the same release | w-old, w-new |
| `ready {device, name}` | paired: the shell's own device check runs through the streams and lands on Home | w-home |

The screens answer with the browser order `{action: "cloud", do}`, `do` being `sign-in` (with `provider` or `email`), `back` (to the ways to sign in), `choose` (`device`), `ask`, `pair` (`code`, `name`), `retry`, `macs`, `reload` or `sign-out`. The page's own calls go through `TeaidePhone.request` and `TeaidePhone.socket(url)`, which are `fetch` and `new WebSocket` themselves when the page is served by its core (no `teaide-cloud` meta); on the app origin they wait for `ready` and are streams. `test/e2e/phone-cloud.mjs` drives the whole path on loopback.

## Guests through the cloud

An owner signed in to the cloud invites with a link that opens anywhere: `https://app.teaide.dev/#invite=<id>.<secret>&mac=<device>&box=<the Mac's X25519 key>&name=<the Mac's name>&by=<the inviter's name>` (`Listener`, the invite's link). The guest has no account and signs in to nothing. The fragment never leaves the browser: `TeaidePhone` keeps it in `sessionStorage` (`teaide-guest`) and in the address, so the same link opens again when an in-app browser (Telegram's) hands the page to Safari, which carries the address but not the storage; the ended page drops it from both. Signed out, the link is the Tailscale or Wi-Fi one of step 1 (People, "Reach, honestly"); with neither, no link at all.

```
guest browser (app.teaide.dev)              cloud.teaide.dev                      Mac core
  secret ─ SHA-256 ─ digest (hex) ─ HKDF-SHA256, salt "teaide guest v0" ─┬─ proof  (info "…invited")   stays in the browser
                                                                          └─ key    (info "…door") ─ SHA-256 ─ lock
                                                         ◄── Serve {doors: [{id, lock, expires}]} ── the core's link
  /link (Sec-WebSocket-Protocol: teaide.link.v0, door.<mac>.<id>.<key>) ─► hub: lock = SHA-256(key)? live? host serving?
  stream: {claim: invited, box, hello} clear, then frames sealed under (X25519 hellos, both box keys, proof) ═► bridge ─► side Invited id
```

- **What the cloud learns.** The core keeps only the secret's SHA-256 (`Team.Door`), so the browser and the core both reach the same digest; everything else comes from it by HKDF. The cloud gets the door's `lock` from the Mac and the `key` from the guest. Neither gives the proof (another HKDF output of the same key material) or the secret, so the cloud can open a guest's link but cannot seal or open a frame of its streams, and cannot present the invite to the Mac's listener. Its log names doors by id and counts them; no key, lock or code is written.
- **The door** is a field of the Mac's `Serve`: every live invite with its id, lock and expiry. The core announces again on every invite, and whenever an invite is revoked or a person departs (`Team.Door.changed`, `Cloud.Account.announce`). The hub admits a guest's link only to a Mac that serves now, through a door it announced that has not expired and whose lock is the SHA-256 of the key shown (compared in constant time, `Eqaf`); otherwise `401` and no link. A guest's party is `Guest {host; visit}`: it is told no presence, serves no core (`malformed`), opens streams only to its host (the host hears `visited {stream, door}`), at most 32 at once (`streams_full`), and every frame on a guest's stream, either way, spends a bucket of the guest's own, a quarter of an account's, never its host's, so a guest can't starve the Mac's own devices or its announcements. While the Mac is away a guest's Open hears `peer_offline` and its link and invite stand. A door takes at most 4 guest links. A Mac that announces without a door, the Mac's own revocation, or the door's expiry (seen at the guest's next word or the next frame to it) sends each guest of that door `refused {code: door_closed}` and drops it, which closes every stream it held at both ends (`test/pbt/cloud/pbt_cloud_doors.ml`).
- **The Mac** answers a visit with `Cloud.Phone.visit`: the clear greeting must claim `invited` and carry the guest's box key, fresh for each page so the cloud can't tie a guest to a phone it enrolled, within 10 s, and the first sealed frame within 10 s more; the door must be a live invite (`Listener.started.invited`), and the stream is vouched with `Proof.invited` (`Cloud_seal.Invited`). A wrong or ended door, or a frame that does not open, ends the stream with `refused: ended` before anything runs. Past that, only `socket` and `fetch` are bridged, to the listener's side `Invited id`: it admits only the invite's own token (a member who joined by that very invite), checks the origin against the app origin, and gives no collaboration rights beyond the invite's, no terminals and no pairing. Revoking the invite, or its expiry, cuts the member's sockets as on Tailscale (`Team.Door.ended`), and the cloud drops the link.
- **The guest's page** (board L: link-relay, w-guest, w-guest-away, guest-ended) shows `visiting` ("Opening Greg's invite…"), `unvisited` (no door opened in 4 s: the Mac is away or the invite ended, with Try now) and `ended` (the Mac or the cloud said so). Once the door opens it is the Join card and the room, exactly as a guest over Tailscale sees them; `TeaidePhone.token()` hands `connect.js` the code as its token. A guest who joined is held in Chats: no Home, dock, switcher or other app (the shell drops any move away from Chats), a one-chat guest sees that chat alone, a project's guest that project's chats. When the link drops after the room opened, the page says `unvisited` with Try now and tries again by itself after 3 s; a guest never falls back to the owner's sign-in.
- **A plan answers its owner.** A guest is a `By_invite` member, so the owner's Claude or ChatGPT plan never runs a guest's words (decisions.md, 2026-12-19): the guest's turns need the owner's API keys or a Pool. Her words are still kept in the chat, under her name, for the owner and everyone in it; only the turn is not taken. She reads one calm line under them ("Codex here answers only Gleb. Gleb sees your message.", `Backing.heard_only`), and her composer says "Gleb sees what you write here." The same holds when no model is set up ("Gleb hasn’t set up a model here yet.") or the project is not trusted to run agents (`heard_unanswered`), and in a room the agent says the line in the thread instead of a failed turn.
- **What it does not hide.** The cloud sees that a guest of a given door is linked, when, and how many bytes flow. Whoever holds the link is the guest until it is revoked or runs out: send it only to them. The page that reads the fragment is the one app.teaide.dev serves, so the guest is only as safe as those files (see Hosting). The names on the guest's page (`name`, `by`) are the link's own words, shown as text. The ended page forgets the invite (`sessionStorage`). Images the core serves (`/shots/`, `/attachments/`) don't reach a guest through the cloud yet, as for phones.

Tests: `test/pbt/cloud/pbt_cloud_doors.ml` (the gate, the routing, presence, a re-announce that closes exactly the doors left out, the derivations), `pbt_cloud_phone.ml` (a guest's stream opens only under the same invite's proof, never under its door key), `phone_vectors.ml` with `test/e2e/phone-seal.mjs` (the browser derives the same key and proof byte for byte), and `test/e2e/guest-cloud.mjs` (a guest on loopback: the link, a key that fits no door, Join, revoke and the ended page, and the cloud never sees the secret).

### Companies

A company in the cloud is a name and a domain its people work at (`Cloud_wire.Company`). An account sets one up from Your devices with a name and a work email; the cloud gives a TXT record (`teaide-domain=…`), and the account becomes the company's admin once the domain shows it. The core asks again by itself; **Check now** asks at once. No list of personal mail providers is kept: an address at one stops at a record nobody but its owner can add. An admin adds others by work email and sets the rule for links: `unless_chosen` (a new link is for the company, a colleague may pick anyone) or `only_company`.

- **Who is in it.** Whoever signs in with a work account at the domain, vouched for by the company's own directory: Google Workspace (the token's `hd`), the Microsoft tenant found when the domain was proved, or the company's own sign-in in the config's `sso`. The address alone is not enough, and GitHub and Apple vouch for no company. Google or Microsoft must therefore be configured on the server. The sign-in vouches for a day.
- **A company's link** adds `&opens=chat|project&company=<its name>&domain=<its domain>`. The page asks for a work email, signs in in the same tab (`sessionStorage`, `teaide-guest-session`) and asks `POST /pass {domain, door, box}`. The pass lasts an hour, for that door and that page's box key alone, and goes sealed in every stream's opening. The Mac reads it back with `POST /pass/read`, keeps the answer until it runs out, and bridges nothing without one that fits (`Cloud_wire.Pass.fits`): `refused: company`, or `unchecked` when the cloud doesn't answer. The words in the fragment only choose the page: without them the Mac still refuses.
- **The rule holds on the Mac.** `Team.Door.keep` refuses new links for anyone while the rule is `only_company`, and revokes the live ones for good; the core keeps the last standing it heard (`company.json`), so the rule holds from the start and offline. Signing out drops it.
- **Only through the cloud.** A company's link never opens over Tailscale or Wi-Fi, where nobody checks a pass, and an agent can't be brought in with one yet.

Not there yet: removing an admin, checking the domain again later, and teams inside a company.

Tests: `test/pbt/cloud/pbt_cloud_companies.ml`, `test/pbt/team/pbt_team.ml` (who a link admits under each rule) and `test/e2e/company.mjs` (the whole path, from setting Acme up to a colleague coming in and an outsider turned away).

### Hosting

`infra/cloud/site.ml` starts the server with `--app-origin Release.app_origin` and serves nothing at `Release.app_host` (`app.teaide.dev`): Cloudflare Pages does. `scripts/package-app.sh WWW OUT` copies the built shell (`_build/default/shell/www`, after `npm run kit`) with `<meta name="teaide-cloud" content="<cloud origin>">` and a content security policy stamped into `index.html` (`script-src 'self'`, no inline script; `connect-src` the page itself and the cloud's `https:` and `wss:` origin; `object-src 'none'`, `base-uri 'none'`; `test/e2e/phone-cloud.mjs` checks that nothing the app runs is refused), and writes the same policy as a header in `_headers`, with `frame-ancestors 'none'`, `nosniff`, `Referrer-Policy: no-referrer`, HSTS and `Cache-Control: …, no-transform` (every file revalidated; no injected scripts). `scripts/publish-app.sh` builds, packages and deploys it (docs/release.md, "The phone app"); `app.` is a proxied CNAME to `teaide-app.pages.dev`.

## What is next

1. **Sign-in, the rest.** Avatars (the providers give a picture; none is kept yet), linking a second identity to an account, SAML, and pending sign-ins that survive a restart.
2. **Keys approved by a device.** Board L's Your devices now signs in, lists and removes devices, and shows a phone's one-time pairing code (`packs/home/devices`, `docs/apps.md`). Next, a device already signed in approves the new device's keys, for example by QR code or short code. This removes the server from key trust. Cores pin the keys they have seen.
3. **The phone's browser through the cloud, the rest.** Images the core serves (`/shots/`, `/attachments/`) through streams; the shell's sockets in `elements/js/presence.js` and the collaborative editor; Web Push from the app origin; the boards of the states above.
4. **iroh** for hole punching and QUIC, with our relay as its fallback.
5. **Ops:**
   - SQLite foreign keys (sqlgg cannot read `PRAGMA`, so the pragma has to be set outside the generated code);
   - hosting, after the maintainer says yes.

## Known bugs (found by the maintainer, 2026-12-13)

- **`pbt_chats` "a reply shows once" fails on seed 961590953** (`PBT_SEED=961590953 dune exec test/pbt/chats/pbt_chats.exe`); unrelated to the cloud, recorded here until it has a home.
