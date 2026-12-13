# TeaIDE cloud v0

Built 2026-12-12. This is the first piece of the network in [`network.md`](network.md) §11.5: rendezvous and a blind relay. It is for one person and their own devices, for example a Mac and an iPhone. It runs locally (`docs/dev.md`) and on an OrbStack Ubuntu machine through puppetx (`infra/cloud/`). Nothing is hosted yet.

There is no UI yet. The sign-in page and "Add a device" wait for an approved board (`docs/design/mockups/`). Until then the command line is the interface:

```
teaide cloud login --name NAME --server URL [--device NAME]   # sign in; enrols this machine
teaide cloud devices [--json]                                 # the account's live devices
teaide cloud revoke DEVICE                                    # remove a device by name or id; its link drops at once
teaide cloud connect DEVICE [--relay]                         # open that device's core here
```

## In the shell

A core started with `TEAIDE_CLOUD=http://host:port` knows its server. Home's top line says **Sign in**; the sheet signs this computer in by name, under its host name as the device. Signed in, the top line shows the face and the name, which open **Your devices** (board L): the account with Sign out, this computer and the account's other devices with Revoke, the phones paired here, how a phone reaches this computer, and Add a device. Signing in in the sheet starts the core's link to the server at once (stderr `cloud: linked to … as …`), with no restart, and Sign out stops it (`cloud: unlinked`), removes this computer from the account and forgets `cloud.json`. Only the owner sees the sheet: a guest's or member's socket gets none of its frames. The core reads the account's devices again every 20 seconds. Every request to the server gives up after 10 seconds as unreachable, and so does every Cloud call a widget makes (sign-in, sign-out, Revoke, the devices, a test notification), however many requests it chains: a server that takes the connection and never answers ends the call with "The TeaIDE cloud isn't answering. Try again in a moment." and clears its pending state instead of waiting forever (`test/e2e/devices.mjs` stops the server in the middle of a Revoke). A Revoke or Unpair card names the device, never its id. The server writes its log lines to stderr through a bounded queue that never blocks a request (when nobody reads the pipe, lines are dropped and counted), and SIGTERM or SIGINT always stops it (`test/pbt/cloud/unread_output.ml`). The sheet is the factory widget `packs/home/devices`, on the public `Cloud` and `Phone` modules; the owner's socket drives it through `cloud.sign_in`, `cloud.sign_out` and `cloud.revoke` (`core/cloud/account.ml`). With no server set, the sheet says so and names `TEAIDE_CLOUD`.

## What it does

- **One account.** The first sign-in on a fresh server creates the account. Signing in again under the same name opens a new session for that account and reuses this machine's device: a core keeps its keys in `cloud.json` and signs in with them again, and the server answers an enrolment whose signing key a live device of the account already has with that device, so any number of sign-ins from one key leave one device (`test/pbt/cloud`). A core signs in once at a time. Only when another live device with *different* keys already has this machine's name (a fresh config folder on the same computer, say) does it enrol beside it as `<name> 2` and say which device holds the name; the old one stays listed with Revoke and is never revoked silently. Any other name gets `one_account_only` (403). The server refuses a second account in its schema as well: `account.slot` is `CHECK (slot = 1)`.
- **Sign-in is pseudo.** In v0, `Identity.Dev name` signs in with the name alone and no proof, for local testing only. `Identity.t` is a variant with a provider and a subject, so OAuth providers can be added as new constructors without changing the store.
- **What a device is.** Each device records its kind, `phone` or `computer`, when it enrols (`Cloud_wire.Kind`, the `kind` column of `devices`): a core enrolling itself (`teaide cloud login`, the Sign in sheet) is a computer; a phone signing in through the PWA enrols as a phone. No phone enrols in the cloud yet (that is "The phone's browser through the cloud", below): a phone pairs with one computer and is listed there as a phone paired here. The column is added to a database made before it existed (`ALTER TABLE` through sqlgg on every open, harmless once it is there), and a device enrolled before kinds were reads as unknown, never guessed from its name. A device keeps the kind its first enrolment recorded through any re-enrolment with its key; one with none records the kind of its next enrolment, so a core signing in again fills its own (`test/pbt/cloud`, "a device keeps the kind…"). Your devices draws it (`Cloud.devices`'s `form`, docs/apps.md).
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

## The wire

`cloud/wire` holds every type and its JSON codec. Identifiers are typed (`a_`, `d_` and `s_` plus 32 hex digits). Names are 1–64 bytes of UTF-8 with no control characters. Keys are exactly 32 octets, in base64url.

| Route | Who | What |
| --- | --- | --- |
| `POST /signin {name}` | anyone | `{account, session}` (an account session, 30 days) |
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
- **Who may connect.** The answering core accepts a peer only if the peer is a live device of the same account, according to a `GET /devices` no older than 10 s. A relayed stream must also come from the device that the server says opened it.

## Threat model

- **A curious server or relay** sees who is online, when, and how many bytes each stream carries. It never sees plaintext. `test/pbt/cloud/pbt_cloud_relay.ml` checks this: no 8-octet run of plaintext ever passes through the hub.
- **A malicious server** can do more in v0, because it is trusted for the key directory. It could list a key of its own as one of your devices, act as the man in the middle, or enrol a device of its own. Even then it does not get the core: the core's token is still required, and it never leaves the machine through the cloud. The fix comes with "Add a device" (next steps).
- **The network between a device and the server** is plain HTTP in v0. On the local machine or the OrbStack network that is acceptable. Hosting needs TLS first. Frames are end-to-end sealed either way, but sessions are bearer tokens.
- **Anyone who can reach the server** can sign in by name, because sign-in is pseudo. Never expose a v0 server beyond the machine or the OrbStack network.
- **A lost device.** Run `teaide cloud revoke` from another device; revoking this very device from its own CLI forgets `cloud.json` too. Its sessions are deleted, its challenges are dropped, and its open links close at once (`Hub.revoked`).
- **Floods.** Each account has a token bucket: 4 MiB/s with a 16 MiB burst. Every message costs 256 octets plus its data. A frame over budget closes its stream at both ends and gets `rate_limited` with `retry_after`.

## What is next

1. **OAuth** (GitHub and Apple) as new `Identity` constructors. The pseudo sign-in goes away on any server that is not local.
2. **Keys approved by a device.** Board L's Your devices now signs in, lists and removes devices, and shows a phone's one-time pairing code (`packs/home/devices`, `docs/apps.md`). Next, a device already signed in approves the new device's keys, for example by QR code or short code. This removes the server from key trust. Cores pin the keys they have seen.
3. **The phone's browser through the cloud.** The page itself does the end-to-end handshake with WebCrypto (X25519, HKDF and ChaCha20-Poly1305, or AES-GCM where Safari lacks ChaCha). The phone then needs no `teaide` install, and the cloud sees only sealed frames. For this, the codecs move to Elm or to `cloud/wire` built with Melange.
4. **iroh** for hole punching and QUIC, with our relay as its fallback.
5. **Ops:**
   - TLS in front of the server;
   - SQLite foreign keys (sqlgg cannot read `PRAGMA`, so the pragma has to be set outside the generated code);
   - hosting, after the maintainer says yes.

## Known bugs (found by the maintainer, 2026-12-13)

- **`pbt_chats` "a reply shows once" fails on seed 961590953** (`PBT_SEED=961590953 dune exec test/pbt/chats/pbt_chats.exe`); unrelated to the cloud, recorded here until it has a home.
