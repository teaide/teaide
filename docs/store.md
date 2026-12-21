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
  - `kinds`, `category` (developer-tools, browser, docs, productivity, games or utilities; `store.json` may name
    it, else games for a game and utilities otherwise) and `rights` (the lines the consent card shows);
  - `tags`, `licence`, `icon` (a path in the store, or null) and `screenshots` (paths in the store);
  - `releases`, newest first, each with `version`, `hash`, `file` and `size`;
  - `chain`.
- **The hash chain** follows the evidence pack's:
  - Each entry starts at `sha256("teaide-store/1 entry\n" ^ its core)` and folds in each release, oldest first, as
    `sha256(prev ^ "\n" ^ sha256(release))`.
  - The head folds every entry's chain into `sha256("teaide-store/1 index\n" ^ header)`.
  - The signature is over `teaide-store/1\n<head>`.
  - Reading checks the printed form, every chain, the store's key from settings and the signature. Any changed byte
    fails (a property).
- **Built-in catalog.** When neither settings file specifies `store.sources`, TeaIDE reads the signed example catalog and its assets from the executable. An explicit empty list disables it. Organisation locks take precedence. The example key only vouches for packages whose hashes are in the bundled catalog.
- **Sources.** The setting `store.sources` is a list of `{name, at, key}`. `at` is a folder, `file://`, or `https://`
  (fetched with `curl`). It is read from the person's layer (`<config>/workspace/settings.json`) and the
  organisation's (`<config>/org/settings.json`): the organisation's sources first, then the person's, deduplicated
  by name.
- **Organisations.** A lock in `<config>/org/policy.json`, `{"locks": {"store.sources": [...]}}`, pins the sources.
  Then only those stores are read, the person's list is ignored, and the Store screen says "Pinned by your
  organisation". This is how an organisation keeps a private store and blocks the public one.
- **The example store** is `examples/store/`:
  - the six example apps, plus Snake (`examples/store/apps/snake`) and Lane Hop (`examples/store/apps/lane-hop`, a runner on three lanes of track drawn on a `Canvas.draw`, stepped by `Widget.onFrame`), the four MCP apps below and the vendors'
    integrations (`docs/store-catalog.md`), packed, signed and published with the test key
    `examples/store/keys/example.key`;
  - `index.json` and `packages/`, built by `examples/store/build.sh`.

  The test key is public and for tests only. `test/pbt/store` fails when the store is stale.

## MCP apps

An app may bring one MCP server, declared in `app.json` as `server`. The consent card lists the server with the
app's other rights. Once the person allows it, the hub runs the server as the app's integration. The server is either
a package that runs on this machine or a server its vendor runs, reached over MCP's Streamable HTTP.

```json
"server": {
  "name": "playwright",
  "npm": "@playwright/mcp", "version": "0.0.86",
  "args": [ "--headless", "--isolated", "--output-dir", "output" ],
  "network": "any", "browser": "headless", "files": "data"
}
"server": { "name": "linear", "url": "https://mcp.linear.app/mcp", "sign_in": "oauth" }
"server": { "name": "github", "url": "https://api.githubcopilot.com/mcp/x/all", "sign_in": { "token": "GITHUB_PERSONAL_ACCESS_TOKEN" } }
"server": { "name": "grafana", "pypi": "mcp-grafana", "version": "2.7.0", "args": [ "--usage-stats=disabled" ], "secrets": [ "GRAFANA_URL", "GRAFANA_SERVICE_ACCOUNT_TOKEN" ], "network": "any" }
"server": { "name": "kubernetes", "npm": "kubernetes-mcp-server", "version": "0.2.0", "uses": [ "~/.kube/config" ], "network": "any" }
```

- **The manifest.** `Apps.App.Server` parses it once into `Local` or `Remote`:
  - a local server has exactly one of `npm` or `pypi`, with a valid package name;
  - an exact `x.y.z` version, so no ranges, tags or `latest`;
  - `args` as non-empty strings;
  - `secrets`: distinct variable names (`A-Z`, digits, `_`) the person gives once; each is set in the server's
    environment under its own name;
  - `uses`: distinct folders of the person's own sign-in it reads, under `~/` with no `.` or `..`, such as `~/.aws`;
  - `network` as `"none"`, `"any"` or `{"hosts": [...]}`;
  - `browser` as `"none"` or `"headless"`;
  - `files` as `"none"` or `"data"`.
  - A remote server has only `name`, `url` (https, no user, no fragment) and `sign_in`: `"oauth"` (OAuth 2.1 with
    PKCE and dynamic client registration, as the MCP authorization spec asks), `{"token": "VARIABLE"}` (a token the
    person gives, sent as a bearer) or `"none"`. A package field on a remote server, or `sign_in` on a local one, is
    refused.

  Unknown keys are refused. The server's `name` is the integration it serves as. Its Elm module is the name in
  CamelCase, such as `Playwright`, `Context7`, `Web` or `Timezones`. The app's `rights.modules` names that
  integration too.
- **How it runs.** A local server runs as `npx -y package@version …` or `uvx package==version …`, from the app's data
  folder `<config>/apps/<name>/data/server`. Nothing is vendored. A remote one is reached at its `url`; with `oauth`
  the integration waits for the person's sign-in (Integrations → Connect) and refreshes its tokens.
  - **Secrets stay in the app's folder.** What the person gives (`secrets`, a sign-in token) and the OAuth tokens are
    kept in `<config>/apps/<name>/secrets/`, one 0600 file per secret in a 0700 folder (`Integration.Vault`), not in
    the Keychain and never in our cloud. The folder is not bound into the app's handle, so its widget cannot read
    it; Remove deletes it, whether or not the data is kept. A variable set in the environment is used first. The hub
    blanks these values from what it reports (`Hub.secrets`).
  - It starts when the install is allowed, and at start for every installed app whose grant is consented.
  - `Integration.Hub.bring` adds it as an entry of origin `Brought`. `withdraw` stops it on Remove and puts back a
    project integration of the same name, if there is one.
  - TeaIDE does not sandbox the program yet, and the card says so.
- **The card.** `Apps.App.lines` adds these lines:
  - "Use NAME, the server it brings: what you do in the app runs it without asking again";
  - "Runs PACKAGE VERSION from REGISTRY on this machine, as you: TeaIDE does not sandbox it yet", or "Connects to
    URL, a server its vendor runs, as you";
  - the server's network, browser and files;
  - "Asks you once for VARIABLE, kept in the app's own folder on this machine and given only to its server";
  - "Its server uses your own sign-in on this machine: ~/.aws";
  - "You sign in to HOST in your browser; its tokens stay in the app's own folder on this machine";
  - "Agents may call its NAME tools too; their changes still ask you".
- **Growth.** `Store.Growth` counts these as rights:
  - a new program (registry and package);
  - a host or any site;
  - a browser;
  - the data folder;
  - a secret it asks for, one of the person's sign-in folders, a vendor's host it connects to, and signing in there.

  A version bump of the same package is not growth, and neither is another path on the same vendor host. A host the
  old version could already reach as "any site" is not growth either. The property in `test/pbt/store` covers these.
- **Consent for its calls.** An installed app whose card named its server has the provenance
  `Consent.Serving name`.
  - A call to that integration, made from the person's own input with a plain question, answers as the person. The
    install card already covered it.
  - Every other call asks like a foreign app's: an unattended call, a steered one, or a call to another integration.
  - Agents reach the same tools through the normal integration path, and their changing calls ask.
- **Images.** A tool's image content comes back to a widget as `images: [{mimeType, data}]`, so a widget can draw it
  with `Canvas.Image`. Agents get only the sizes.
- **The example store apps:**
  - **Eye Break** (`examples/apps/eye-break`): tracks active time in TeaIDE, shows a reminder in the app bar, and can cover the screen for a 20-second guided eye break. It never reads chat words.
  - **Playwright** (`@playwright/mcp` 0.0.86, developer tools, network any, a headless browser, its data folder):
    - opens an address and shows its screenshot and accessibility snapshot;
    - runs a check of `open`, `click`, `fill` and `see` lines, and shows the step that failed;
    - its home widget is a live tile with the last check and a thumbnail.
  - **Library docs** (`@upstash/context7-mcp` 4.9.6, docs, network context7.com): finds a library and answers
    questions from its current docs. It needs no key.
  - **Web reader** (`mcp-server-fetch` 2026.12.5, browser, network any): reads a page as Markdown.
  - **World clock** (`mcp-server-time` 2026.12.5, productivity, no network): the time in kept zones, and a time
    carried between them.
  - **The vendors' integrations** (GitHub, GitLab, Linear, Jira and Confluence, Notion, Sentry, Datadog, Grafana,
    Netlify, Cloudflare, AWS, Google Cloud, Azure, Postgres, Supabase, Stripe, Kubernetes): each brings its vendor's
    official MCP server; `docs/store-catalog.md` lists each one's server, licence, version, sign-in and rights, and
    the ones left out and why. Agents in any chat use the tools.

### An app's page, connecting it, and its first screen (board N)

Board N (`docs/design/mockups/AppPage.dc.html`, approved 2026-12-18) is built by `Ui.AppPage` and composed by
`shell/src/Store.elm`. No env var names, file paths or module names reach the person.

- **The page's words are data.** `store.json` holds `page` (`core/store/page.ml`, read with jsonkit, refined so a bad
  page is refused when the catalog is built):
  - `promise`, one line, and `by`, whose server it is ("GitHub’s official MCP server");
  - `screens`, sample screens as rows (`tone`, `title`, `under`, a `pill` or a `note`);
  - exactly three `asks`, each `reads` (with `from` for what it reads) or `writes` ("Asks you before it writes");
  - exactly three `facts` ("Safe by design");
  - `reach`, what it will be able to do, shown before connecting;
  - `feeds`, what it brings to Waiting for you ("Review requests and failed checks");
  - `connect`, only where the server's sign-in needs words: a `token` (`site`, the https `link` that makes one with
    its permissions filled in, `placeholder`), `fields` (a label and placeholder per secret), or `own` (how the
    person's own sign-in on this machine works).
  The signed index carries `page` (left out when absent, so old indexes stay canonical); the `app` tool gives it, and
  `installed` gives it with the icon and `connect`.
- **Connect** is derived from `app.json`'s server (`Store.Service`, `connect` in `installed`): OAuth → one "Sign in
  with <App>" button that opens the hub's sign-in address in the browser and waits ("Finish signing in in your
  browser", Cancel); a token → two steps (open the site, paste), Connect disabled until something is pasted, the token
  kept through `IntegrationSecret` in the app's `secrets/`; fields → one field per value; the person's own sign-in →
  its words and the link's state. Install from the Store opens the app straight on Connect.
- **Connected**, the app's window shows the banner ("<App> is connected. <feeds> now arrive in Waiting for you."),
  its first screen and the three asks (each starts a chat with its words). The first screen is the app's own entry
  when it is a full app (GitHub's `GitHubKit`), else rows the `store` tool `first` reads through the app's server.
  `core/store/first.ml` is the one place that maps a vendor's read-only tools to rows (for later sharing with
  Waiting for you): Sentry unresolved issues, Linear my open issues, Datadog monitors in alert, Grafana firing
  alerts, Notion recent pages, Stripe failed payments, GitLab open merge requests, Jira my open issues, Kubernetes
  pods (not running first), Postgres tables.
- **Tests.** `test/e2e/store-connect.mjs` installs GitHub (token) and Sentry (OAuth) against `fake-vendor.mjs`, a
  vendor faked on 127.0.0.1 in front of the demo MCP servers (`TEAIDE_REMOTE_<NAME>` points an app's remote server
  there; tests only). `test/e2e/grafana-widget.mjs` connects Grafana by its two fields (a fake `uvx` on PATH runs the
  demo Grafana server) and makes a widget from it on Home by asking.

## The Store screen

- **Scope.** Store is global to TeaIDE, not a project document. Its sources come from the person's and organisation's
  settings; it should open from the launcher even when no project is open.
- **Where it is.**
  - A built-in screen (palette: "Open the IDE Store", "IDE Store: installed apps and updates", and the Store item in
    the Home dock).
  - The phone's "IDE Store" screen (`#/store`).
- **What it shows.**
  - **Browse:** a search over names, titles, summaries, authors and tags, and the kinds as filter tags (views,
    canvas, games, servers, filesystems, agents, layers). Each row has the app's icon (or its kind's glyph), its
    category and kinds, and Install.
  - **An app's page:** for an app whose `store.json` has a `page`, board N (above). Otherwise its screenshots, its
    rights as the consent card lists them, its seal with what the check said, its key, store, versions with size and
    hash, licence, and its data size once installed. It has Install, or Open, Update and Remove.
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
- **Agents.** The core-hosted `store` integration has the tools `search`, `app`, `first`, `installed`, `install`,
  `update` and `remove`.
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
