# Third-party notices

TeaIDE ships the following third-party material. Each folder keeps its licence (and notice) beside the material. The
skills are text that TeaIDE never executes; the accessibility engines and the pixel comparison are JavaScript that
`design.critique` and `design.diff` run inside the headless Chrome page they judge, never in TeaIDE's own process.

## Impeccable

- **Where:** `skills/impeccable/` (`SKILL.md`, `reference/**/*.md`)
- **Original work:** https://github.com/pbakaus/impeccable, the skill `.claude/skills/impeccable`, version 4.11.1
  (engine 0.1.31)
- **Copyright:** Paul Bakaus and the Impeccable contributors
- **Licence:** Apache License 2.0, `skills/impeccable/LICENSE`; its NOTICE, `skills/impeccable/NOTICE.md`, which
  credits ehmo's `platform-design-skills` (MIT) for `reference/ios.md` and `reference/android.md`
- **Changes made by TeaIDE:** `SKILL.md` has a new front matter and a note that maps the skill's scripts to TeaIDE's
  tools; the reference files are unmodified. The skill's `scripts/` (the launcher, its engine download, the live
  browser and the detector hooks) and its font index are not included.

## UI/UX Pro Max

- **Where:** `skills/ui-ux-pro-max/` (`SKILL.md`, `references/*.md`, `data/*.csv`, `data/stacks/*.csv`)
- **Original work:** https://github.com/nextlevelbuilder/ui-ux-pro-max-skill, the skill
  `.claude/skills/ui-ux-pro-max`, version 2.15.0
- **Copyright:** Copyright (c) 2024 Next Level Builder
- **Licence:** MIT, `skills/ui-ux-pro-max/LICENSE`
- **Changes made by TeaIDE:** `SKILL.md` is shortened and rewritten where it described the Python search scripts,
  which are not included; TeaIDE searches the CSV data with its own `design.search`. The references and the CSV
  files are unmodified; the Google Fonts index, icons, motion, landing, app-interface and React-performance data are
  not included.

## IBM Carbon Design System

The skill `skills/carbon-design/` is TeaIDE's own text. It names IBM Carbon's tokens and their values, which TeaIDE's
shell already uses through `@carbon/*` packages (Apache License 2.0). `shell/www/icons/agent.svg`, the face of an
agent whose model's maker is unknown, is Carbon's `bot` icon (32 px) from `@carbon/icons`, unmodified.

## ripgrep

- **Where:** the program `rg` beside `teaide` in every release; `scripts/fetch-ripgrep.sh` takes it from ripgrep's own
  release and checks it. TeaIDE runs it to search a project's files.
- **Original work:** https://github.com/BurntSushi/ripgrep, version 16.0.0, unmodified
- **Copyright:** Copyright (c) 2015 Andrew Gallant
- **Licence:** MIT or the Unlicense, at your choice; its MIT text ships as `LICENSE-ripgrep` (macOS) or
  `licenses/ripgrep.txt` (Linux)

## SQLite

- **Where:** linked into the Linux programs; on macOS the system's own is used. It holds the code index.
- **Original work:** https://sqlite.org
- **Licence:** public domain

## axe-core

- **Where:** `core/design/axe/axe.min.js`, built into the core and run in the page by every `design.critique`
- **Original work:** https://github.com/dequelabs/axe-core, the npm package `axe-core` version 4.6.3, its
  `axe.min.js` (sha256 `bce86593db20af2ae95193afebcd356bdb9886e1ba67f3412663896f46804104`)
- **Copyright:** Copyright (c) 2023 Deque Systems, Inc.
- **Licence:** Mozilla Public License 2.0, `core/design/axe/LICENSE`; the file keeps its own notice at its top. The MPL
  is a file-level licence: TeaIDE ships the file unmodified and runs it as it is, configured only through `axe.run`'s
  options (WCAG 2.0, 2.1 and 2.2 A and AA rules); its source is at the address above. The bundle carries small
  dependencies under their own permissive licences (MIT and ISC), as axe-core's repository lists them.
- **Why this version:** axe-core 4.7 and later bundle colorjs.io, whose `contrastAPCA` ships the APCA contrast
  method. APCA's licence forbids commercial use, so TeaIDE ships no version that contains it; 4.6.3 has none, and
  TeaIDE judges contrast by WCAG 2.x only (its own `Design.Colour`, and axe's and IBM's WCAG rules).
- **Changes made by TeaIDE:** none.

## IBM Equal Access Accessibility Checker engine

- **Where:** `core/design/ace/ace.js`, built into the core and run in the page by every `design.critique`
- **Original work:** https://github.com/IBMa/equal-access, the npm package `accessibility-checker-engine` version
  4.0.34, its `ace.js` (sha256 `1fd7c18b2aa5ba3ec0444a275e2e08e2823c317316c6613d1c273d2a688760fa`)
- **Copyright:** Copyright 2016, 2017, 2019, 2020- IBM, Inc (`core/design/ace/ace.js.LICENSE.txt`)
- **Licence:** Apache License 2.0, `core/design/ace/LICENSE`. The package ships no NOTICE file. It contains no APCA code.
- **Changes made by TeaIDE:** none; TeaIDE calls `new ace.Checker().check(document, ["IBM_Accessibility"])` and keeps the
  violations that fail.

## pixelmatch

- **Where:** `core/design/pixelmatch.js`, run in the page by `design.diff`
- **Original work:** https://github.com/mapbox/pixelmatch, its comparison algorithm (YIQ colour distance and
  anti-aliasing detection)
- **Copyright:** Copyright (c) 2019, Mapbox
- **Licence:** ISC; the notice is kept at the top of the file
- **Changes made by TeaIDE:** ported to a self-contained function with no module system, so it can be injected into a
  page and loaded in Node for the property tests (`test/e2e/pixels.mjs`).

## Design rules in the widget skills

`skills/project-widgets/SKILL.md` ("Taste, in eight rules"), `skills/project-widgets/reference/patterns.md`,
`skills/carbon-design/SKILL.md` and `skills/carbon-design/reference/widgets.md` ("Carbon has a component for it") are
TeaIDE's own text. Some of their rules restate, shortened and fitted to Carbon and TeaIDE's Widget library, rules from
the works below; no file of them is shipped. Each work's licence asks for its notice with substantial portions; the
notices are kept here.

- **Impeccable** (`reference/mode-operate.md`: every control a standard one, never a costume of a tool; real content
  and one state worth seeing, never placeholder tiles): https://github.com/pbakaus/impeccable, Copyright 2025 Paul
  Bakaus, Apache License 2.0 (`skills/impeccable/LICENSE`, above).
- **Web Interface Guidelines** (redundant status cues, never colour alone; empty, sparse, dense and error states and
  no dead ends; skeletons that mirror the content; the ellipsis on loading and on what opens more; resilience to long
  content; tabular numbers): https://github.com/vercel-labs/web-interface-guidelines, Copyright (c) 2025 Vercel Labs,
  MIT License.
- **Design engineering** by Emil Kowalski (never animate what a key or a click does a hundred times a day; motion
  only with a purpose): the skill `emil-design-eng`, Copyright (c) 2026 Emil Kowalski, MIT License.
- **tasteskill** (real data only, never invented figures; one system; headings name things and buttons say a verb and
  an object; no filler words): the skill `taste-skill` 2.5, Copyright (c) 2026 Leonxlnx, MIT License.

The MIT License of the last three reads:

> Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
> documentation files (the "Software"), to deal in the Software without restriction, including without limitation the
> rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to
> permit persons to whom the Software is furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all copies or substantial portions of
> the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
> WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
> COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
> OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

## libcurl, OpenSSL, zlib and libev (in the Linux programs)

`bin/teaide` and `bin/teaide-mcp` of the Linux tarball, `.deb` and `.rpm` carry these four libraries, linked in
statically by `scripts/build-linux-libs.sh` (docs/release.md, "Linux"). Their licences are in the package's
`licenses/` folder (`packaging/linux/licenses/` in the repository). None is modified by TeaIDE; libcurl is built with
only HTTP and HTTPS.

- **libcurl** 8.24.0: https://curl.se, Copyright (c) 1996 - 2026, Daniel Stenberg and many contributors; the curl
  licence (MIT-like), `licenses/curl.txt`.
- **OpenSSL** 3.0 as Ubuntu ships it (`libssl-dev`): https://www.openssl.org, Copyright 1995-2022 The OpenSSL Project
  Authors; Apache License 2.0, `licenses/openssl.txt`.
- **zlib** 1.3 as Ubuntu ships it (`zlib1g-dev`): https://zlib.net, Copyright (C) 1995-2023 Jean-loup Gailly and Mark
  Adler; the zlib licence, `licenses/zlib.txt`.
- **libev** 4.33 as Ubuntu ships it (`libev-dev`): http://software.schmorp.de/pkg/libev.html, Copyright (c) 2007-2020
  Marc Alexander Lehmann; dual-licensed, used under the 2-clause BSD licence, `licenses/libev.txt`.

## Chrome or Chromium (required at runtime, not shipped)

- **Where:** not bundled. The shared browser (`core/browse`) and `design.critique` start the Chrome or Chromium
  already on the computer (or the program `TEAIDE_CHROME` names) and drive it over its DevTools pipe. No Playwright
  or Puppeteer package is used.
- **Original work:** https://www.chromium.org/
- **Copyright:** The Chromium Authors
- **Licence:** BSD 3-Clause (Chromium's own code; its third-party parts carry their own licences, listed in
  `chrome://credits`)
