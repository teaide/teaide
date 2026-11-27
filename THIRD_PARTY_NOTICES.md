# Third-party notices

TeaIDE ships the following third-party material as text. Each folder keeps its licence (and notice) beside the
material. Nothing in these folders is executed by TeaIDE.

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
shell already uses through `@carbon/*` packages (Apache License 2.0).
