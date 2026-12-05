# Carbon rulebook

TeaIDE is built only from Carbon (law 0, `docs/design/DESIGN.md` §14). These files are Carbon's guidance distilled into
numbered rules, in our words, each with its source page. A **checkable** rule names what a script over the Elm source or
the rendered DOM measures; a **review** rule needs a person or the design critic. Carbon is Apache-2.0; nothing here is
copied whole. Where Carbon's site and the shipped `@carbon/web-components` 2.66 disagree, the file says both and picks one.

| File | Covers | Checkable | Review |
| --- | --- | --- | --- |
| [grid.md](grid.md) | 2x Grid: breakpoints, gutters, columns, subgrids, reference layouts (C-GRID) | 17 | 6 |
| [spacing.md](spacing.md) | Spacing scale, Stack, component sizes (C-SPACE) | 11 | 3 |
| [type.md](type.md) | Productive and expressive type sets (C-TYPE) | 12 | 4 |
| [color.md](color.md) | Themes, layering, status colour, contrast (C-COLOR) | 14 | 6 |
| [icons-motion.md](icons-motion.md) | Icons, pictograms, motion (C-ICON, C-PICTO, C-MOTION) | 16 | 7 |
| [components.md](components.md) | Every component the shell uses, with tags and allowed sizes (C-COMP, C-SHELL, C-TABLE …) | 103 | 45 |
| [patterns.md](patterns.md) | Forms, dialogs, empty states, notifications, loading, status … (C-P-*) | 89 | 35 |
| [ai.md](ai.md) | Carbon for AI: AI label, explainability, presence, chat (C-AI-*) | 18 | 8 |
| [ibm-products.md](ibm-products.md) | Carbon for IBM Products: status, web-component availability, how we get React-only pieces (C-X-*) | 23 | 21 |
| [surfaces.md](surfaces.md) | Every TeaIDE surface mapped to its Carbon pattern and reference; IDE surfaces Carbon lacks (C-IDE) | 5 | 1 |
| [widgets.md](widgets.md) | Every `Widget` constructor mapped to one Carbon component or pattern | | |
| **Total** | | **308** | **136** |

`vendor/carbon-builder/` is Carbon's own carbon-builder skill (v1.3.1, Apache-2.0), cited by the rules above; its
MCP-first rule does not apply (we have no MCP access).

In code: `shell/src/Ui.elm` and `shell/src/Ui/*.elm` name these primitives and components in Elm, `test/ui` checks their
markup, and `shell/law0` is the ratchet that lets views' own classes, styles, raw divs and our CSS only fall.
