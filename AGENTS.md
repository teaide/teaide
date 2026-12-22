# Working on TeaIDE

These rules are for every coding agent (Codex, Claude Code, Cursor, Gemini) and for people. `CLAUDE.md` is a link to this file.

## Where things are

- **Priority 1:** [`docs/home.md`](docs/home.md), the home screen and apps. Rule 0 is in §3: the agent always talks.
- **Everything else asked for:** [`docs/roadmap.md`](docs/roadmap.md).
- **The design system:** [`docs/design/DESIGN.md`](docs/design/DESIGN.md) gives the laws (Law 0 in §14), the closed Carbon set, and the `Ui` components.
- **Mock-ups:** [`docs/design/mockups/index.html`](docs/design/mockups/index.html) opens the interactive gallery. [`docs/design/mockups/README.md`](docs/design/mockups/README.md) lists approval status.
- **Build, run, the pinned Dartea:** [`docs/dev.md`](docs/dev.md).
- **Past decisions:** [`docs/decisions.md`](docs/decisions.md). The Store is in [`docs/store.md`](docs/store.md).
- **Half-finished work:** branch notes in `docs/status/*.md`, when present.

## UI work: design first

1. Read `DESIGN.md`, the matching section of `home.md`, and the mock-up index.
2. Build only a board marked **approved**, 1:1: sizes, colours, spacing and wording come from its `.dc.html`. If something has no board yet, draw one in `docs/design/mockups/` (same format) and get it approved before you build.
3. Compose UI from `shell/src/Ui/*` components. Law 0 holds: view-owned classes, divs, spans and CSS lines may only fall.
4. Hand in screenshots of your build side by side with the board, at 1440 and at 390. Everything works at every width, on the phone too.

## Code rules (OCaml, Elm, any language)

- Make illegal states unrepresentable.
- Parse, don't validate: a check returns the refined type, never `bool` or `unit`.
- No boolean blindness: no `bool` arguments, fields or results that code branches on. Name the states with variants.
- No aliases of any kind: no `module X = Y`, no `type t = U.t`, no `let f = g`, no partial-application aliases.
- Nothing at top level that is used once: a helper with one caller is a local `let` inside it.
- Prefer `Option.map`/`bind`/`value`/`fold` and `List.find_map` to a `match` on an option.
- Never comment functions. Only types, constructors, fields and modules get a comment: one short line.
- Property-based tests (qcheck, fast-check) come with serious code. Test in proportion: e2e and live runs are costly, so keep them few.
- Every bug fix comes with the test that would have caught it: a unit test or a property test, plus an e2e step when the bug is on a person's path. Coverage may only rise.
- All JSON goes through `[@@deriving json]` from jsonkit, read with `Derived.read`. No hand-written codecs: no `Yojson.Safe.Util`, no `` `Assoc `` built by hand. `@runtest` counts what is left per file (`core/derived/by_hand`), and the counts may only fall.
- No code a ppx can write. Derive it instead: `equal`, `compare`, `show`, lists of every constructor and their index (`[@@deriving eq, ord, show, enum]`, `enumerate`), `[@@deriving variants, fields]`, and `[@@deriving string]` for a type without JSON. A type with JSON takes its words from jsonkit's `[@name]` (`Derived.word`), so each value has one spelling.
- Everything a model sees (tool arguments, structured answers) takes its schema from `[@@deriving jsonschema]` on the same type that reads the answer.
- JavaScript only as a thin adapter for Elm: ports, browser APIs and third-party libraries. Logic lives in OCaml (the core, or Melange in the browser) and in Elm. Hand-written JS may only shrink.
- No keyword lists for reading people's words; use the existing readers.
- No meaning kept in strings: a fixed set of values is a variant (`[@name "…"]` for its wire form), a string with rules an abstract type with a smart constructor. A variant's words are said once, by `[@name]` and the codec jsonkit derives; no printer or parser by hand beside it (`Reads -> "reads"`, `"reads" -> Reads`). `@runtest` counts per file the string literals matched on, those compared against, and the arms that print a constructor as a string literal (`core/derived/by_string`), and the counts may only fall.
- No meaning kept in bare numbers: a duration, an HTTP status, an exit code, a port or a size is a type of ours (`Exit_status`, not `128 + signal`). `@runtest` counts per file the 1000s that turn seconds into milliseconds by hand, the statuses and exit codes (100–599) compared against or matched on a `status` or a `code`, and the numbers given as is to an argument named for a unit (`~timeout:20.`) (`core/derived/by_number`), and the counts may only fall.
- No meaning kept in other bare values, and nothing by hand that a deriver writes (`ppx_deriving`, `ppx_enumerate`, `ppx_compare`, `ppx_string_conv`, jsonkit). `@runtest` counts per file what the two ratchets above do not (`core/derived/by_value`): strings looked up or keyed (`List.mem x [ "a" ]`, `List.assoc "k"`, `= Some "x"`, `( <> ) ""`, `"goal:" ^ id`, a split matched by position), chars matched on or compared against, a bare number given to a sleep or a timeout (a `Duration.t` says its unit), a `true` or `false` given to a function, and a hand `equal`, `compare` or list of constructors. A lexer's or another program's syntax goes to `allowed` with its column and the reason. The counts may only fall.

## Gates

```
eval $(opam env --switch=test54 --set-switch)
export DARTEA=<absolute path to the pinned dartea main.exe>   # docs/dev.md
dune build @default
dune build @runtest            # includes Law 0 and the ratchet of JSON by hand
cd test/e2e && node workspace-home.mjs   # plus the suite for what you touched
```

To lower the Law 0 baseline after a count falls: `dune exec shell/law0/main.exe -- write shell shell/law0/baseline shell/law0/allowed`.
To lower the one of JSON by hand: `dune exec core/derived/by_hand/main.exe -- write . core/derived/by_hand/baseline core/derived/by_hand/allowed`.
To lower the one of strings where a type should be: `dune exec core/derived/by_string/main.exe -- write . core/derived/by_string/baseline core/derived/by_string/allowed`.
To lower the one of numbers where a type should be: `dune exec core/derived/by_number/main.exe -- write . core/derived/by_number/baseline`.
To lower the one of other bare values: `dune exec core/derived/by_value/main.exe -- write . core/derived/by_value/baseline core/derived/by_value/allowed`.
To lower the one of hand-written JS: `dune exec shell/js_lines/main.exe -- write . shell/js_lines/baseline`.

## Process

- Everything in the repo is in English: code, UI text, demo data, docs, commits.
- Every commit has one author, the person who made it. Verify the active Git identity before committing. Commits and PRs carry no co-author trailers or AI attribution.
- Dartea and teagent are separate projects. Report what they lack as an issue in their own repositories (`jongleb/dartea`, `jongleb/teagent`); don't patch the vendored copies.
- Test and live runs work on a clone in a scratch folder. Never touch a person's real projects, `~/.config/teaide`, or this repo's `.teaide/`.
- Share a local preview from a scratch clone at intermediate UI milestones.
- Live model runs need the maintainer's yes; tests use replay.
- No force-push. Merge to `main` only after the gates pass.
- Mock-ups and slides are edited in place; don't add a new one to clarify an old one.
