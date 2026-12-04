# The IDE Store

The IDE Store is how people and their LLMs share apps (`docs/apps.md`). Everyone finds, installs, updates and
removes apps from inside TeaIDE. A store is a folder of signed packages with a signed index. A person can read any
number of stores, and an organisation can pin its own and block the rest. Nothing is installed without the person's
consent card, and an app's rights never grow without asking them again.

Built 2026-12-05 (`core/store`, `shell/src/Store.elm`, `examples/store`). Rating is not built yet (see "What is left").

## App storage

- **One folder per app.** `<config>/apps/<name>/data/` belongs to that app alone. TeaIDE binds it into that app's
  own handle as `/data` (`Store.Storage.bound`) and into no other app's.
  - A path is parsed before it is used (`Storage.Path`): empty, `.`, `..`, NUL and `\` are refused.
  - The folder is resolved without following links, so neither `..` nor a symlink reaches another app's data. The
    property in `test/pbt/store` checks this, with a link into the other app's folder.
- **Filesystem apps persist.** A filesystem app's server is fed its files back from `data/<scheme>/` when TeaIDE
  starts, and every write it takes is written there first. Requests wait until the files are restored. A refused
  write answers the agent `Refused`. `apps-served.mjs` restarts the core and reads the agent's write back.
- **Quota.** 64 MiB per app by default. The setting `store.quota` (MiB) changes it for every app, and
  `store.quotas.<name>` for one. A write past the quota is refused, never truncated.
- **Removal asks about data.** `teaide app remove NAME --keep-data|--delete-data`, or the Store's Remove, which asks
  "Keep its data" or "Delete its data". The journal's `app.removed` records which.

## Packages

- **A `.teaapp` is a deterministic ustar tarball.**
  - Its files are sorted by path. Modes are 0644, or 0755 for executables; uid and gid are 0; mtimes are 0.
  - Hidden names are left out.
  - Reading demands the canonical form: `write (read bytes) = bytes`.
  - `teaide app pack FOLDER [--out FILE]` makes one, and packing the same folder twice gives the same bytes (a
    property).
- **The content hash** is `sha256:<hex>` over the tar of the files alone, without the seal.
- **The seal** is the last entry, `teaapp.seal`:

  ```json
  {"schema":"teaide.seal/1","author":"<handle>","key":"ed25519:<base64url>","signature":"<base64url>"}
  ```

  - The signed message is `teaide-app/1\n<name>\n<version>\n<author>\n<hash>`.
  - The author must be app.json's `author`.

## Signatures

- **Keys are ed25519,** through mirage-crypto-ec (already a dependency of the push service; no new opam package).
- `teaide app keygen` makes the author's key.
  - On macOS it is kept in the Keychain (account `app-signing`). Elsewhere, or with `TEAIDE_KEY_STORE=file`, it is
    kept in `<config>/keys/app-signing.key`, created 0600 with `O_EXCL`. `--key FILE` names another file.
  - It binds the public half to the owner's handle in `<config>/apps/authors.json`.
  - The private key is never printed or journaled.
- `teaide app sign FILE.teaapp [--key FILE]` seals a package as app.json's author.
- **A verdict is typed** (`Store.Verdict.t`):
  - `Verified of author`: the seal checks, and a store the person reads, or `authors.json`, vouches for the key as
    that author's.
  - `Unknown_author of author`: the seal checks, and no one vouches for the key.
  - `Unsigned`.
  - `Mismatch` is a refusal: the hash is not what the index lists, the signature is forged, the seal's author is not
    app.json's, or the key is not one of the author's keys.
- **Standing.** A verified app runs with the rights the person allowed on the install card. An unsigned app, or one by
  an unknown author, runs withheld (reading only: no network, no project writes) until the person allows its rights,
  as before (`docs/apps.md`).
- **The property:** sign then verify gives `Verified`, and any changed byte in a package gives a `Mismatch` or a
  refusal to read it.

## Install, update, remove

- **Install.** `teaide app install FILE|URL|NAME [--yes]`, the Store screen, or the words "install snake".
  - TeaIDE fetches the package and checks the hash the index lists and the seal.
  - It then shows a consent card, `app_install`, with the app, its version, author, seal, store and rights.
  - It installs only on Allow, into `<config>/apps/<name>/app/` with `install.json` beside it. `install.json` holds
    the version, hash, verdict, source, the rights granted and the time.
  - `--yes` grants only a verified app. An unsigned or unknown one installs withheld.
- **Update.** `teaide app update [NAME] [--yes]`, the Store's Update, or "обнови приложения" ("update my apps").
  - `Store.Growth.between` compares the rights as atoms; `acts` implies `reads`.
  - When nothing grows, the update is done at once and keeps the grant.
  - When rights grow, a new card lists only the new rights. The property in `test/pbt/store` checks that it asks
    exactly then, with exactly those rights.
  - The new code is unpacked beside the old one and renamed in, so a failed update leaves the old version.
- **Remove.** Remove asks whether to keep the app's data or delete it.
- **The journal.** The project's journal records `app.installed` (hash, seal, source, rights), `app.updated` (from,
  hash, seal, what grew) and `app.removed` (version, data kept or deleted). The CLI records the same events in
  `<config>/apps/.teaide/log/`.

## The catalog

- **The index** is `index.json`, printed as compact JSON with a newline. It holds the store's title, its key, its
  entries, a head and a signature. Each entry holds:
  - `name`, `title`, `summary`, `author` and `key`;
  - `kinds` and `rights` (the lines the consent card shows);
  - `tags`, `licence` and `screenshots` (paths in the store);
  - `releases`, newest first, each with `version`, `hash`, `file` and `size`;
  - `chain`.
- **The hash chain** follows the evidence pack's:
  - Each entry starts at `sha256("teaide-store/1 entry\n" ^ its core)` and folds in each release, oldest first, as
    `sha256(prev ^ "\n" ^ sha256(release))`.
  - The head folds every entry's chain into `sha256("teaide-store/1 index\n" ^ header)`.
  - The signature is over `teaide-store/1\n<head>`.
  - Reading checks the printed form, every chain, the store's key from settings and the signature. Any changed byte
    fails (a property).
- **Sources.** The setting `store.sources` is a list of `{name, at, key}`. `at` is a folder, `file://`, or `https://`
  (fetched with `curl`). It is read from the person's layer (`<config>/workspace/settings.json`) and the
  organisation's (`<config>/org/settings.json`): the organisation's sources first, then the person's, deduplicated
  by name.
- **Organisations.** A lock in `<config>/org/policy.json`, `{"locks": {"store.sources": [...]}}`, pins the sources.
  Then only those stores are read, the person's list is ignored, and the Store screen says "Pinned by your
  organisation". This is how an organisation keeps a private store and blocks the public one.
- **The example store** is `examples/store/`:
  - the five example apps and Snake (`examples/store/apps/snake`), packed, signed and published with the test key
    `examples/store/keys/example.key`;
  - `index.json` and `packages/`, built by `examples/store/build.sh`.

  The test key is public and for tests only. `test/pbt/store` fails when the store is stale.

## The Store screen

- **Where it is.**
  - A document of the workbench (palette: "Open the IDE Store", "IDE Store: installed apps and updates").
  - A built-in screen ("IDE Store" in the side navigation).
  - The phone's "IDE Store" screen (`#/store`).
- **What it shows.**
  - **Browse:** a search over names, titles, summaries, authors and tags, and the kinds as filter tags (views,
    canvas, games, servers, filesystems, agents, layers).
  - **An app's page:** its screenshots, its rights as the consent card lists them, its seal with what the check said,
    its key, store, versions with size and hash, licence, and its data size once installed. It has Install, or
    Open, Update and Remove.
  - **Installed:** each app's seal, version, data size and store, with the updates available and Update all.
- **The look.** It follows `docs/design/DESIGN.md`: Carbon tokens only, rows edge to edge on the inset, one primary
  per view, the seal as an icon and a word. It holds at 320, 390, 768, 1024 and 1440 (`store.mjs` probes each). Shots
  are in `docs/design/store-2026-12-05/`.
- **Words with no model** (`Store.Asked`):
  - "open the store", "открой магазин";
  - "найди игру в сторе", "find a game in the store";
  - "install snake", "установи snake";
  - "обнови приложения", "update my apps";
  - "show snake in the store".

  "install X" is read only when a store lists X or the words name the store, so "install the dependencies" stays a
  goal.
- **The self map** has the kind `store` (`teaide:store/<name>`), so "the snake app in the store" resolves to its page.
  - Its `where` is a document: closed when the app is not installed, open as "installed, <version>" when it is.
  - Its `can` holds the words' Show and Focus. Its messages are `install` for an app that is not installed, and
    `open`, `remove` and `update` for one that is (`update` only when the store has a newer version).
- **Agents.** The core-hosted `store` integration has the tools `search`, `app`, `installed`, `install`, `update` and
  `remove`.
  - `install` and a growing `update` only propose. The person gets the same consent card, and nothing is installed
    until they allow it.
  - `remove` changes something, so an agent's call is asked like any changing call.

## Publishing

1. `teaide new app NAME --kind …`. It also writes `store.json` (summary, licence, tags, screenshots).
2. `teaide app keygen`, once.
3. `teaide app pack FOLDER`, then `teaide app sign FILE.teaapp`.
4. `teaide app publish FILE.teaapp --store DIR [--title T] [--key FILE]`.
   - It checks the seal.
   - It reads the store's index with the publisher's key, so only the store's key can add to it.
   - It refuses a version that is not newer.
   - It copies the package to `packages/<name>-<version>.teaapp` and the screenshots to `screenshots/<name>/`, and
     signs the index again.

`docs/llms.txt` ("Publishing to a store") and `docs/skills/teaide-app` give an outside LLM the same path.

## How a public store would be hosted (not done; needs the maintainer's approval)

Nothing public was created or uploaded. The steps, when approved:

1. **A Git repository of packages and a signed index.** It would be, say, `teaide/store`, laid out as `examples/store`
   is (`index.json`, `packages/`, `screenshots/`), served as static files over https, for example from the
   repository's raw files or Pages.
   - TeaIDE's public store key would be made with `teaide app keygen` on an offline machine. The default
     `store.sources` would ship its public half.
   - Publishing is a pull request with the signed package. A maintainer runs `teaide app publish` with the store key
     and merges.
2. **Later, our cloud** (`docs/network.md`). The store becomes a service on the relay's side:
   - the same index format, so clients do not change;
   - authors upload packages themselves, and the service checks each seal against keys bound to verified accounts;
   - ratings and download counts are journaled;
   - an organisation's private store is a space with its own key, which the organisation's policy pins.

## What is left before a public store

- **The store's key ceremony and rotation.** An index signed by a new key, cross-signed by the old one, and revocation
  of an author's key.
- **Ratings and reviews.** The maintainer's ask lists "rates". Nothing is built yet.
- **Abuse handling.** Takedown, so an index can mark a release as withdrawn, and a report button.
- **Size limits.** Package and screenshot limits per store.
- **Mirrors.** Fetching the index and packages through the core's own HTTP client instead of `curl`, with a timeout
  and a size cap.
- **Hosting.** The repository and the key (above), approved by the maintainer.
