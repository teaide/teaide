# Design

Product and context: taxonomy's deploy status page. The people who open it are its developers, mid-task, checking
whether their branch reached staging or why production changed; they glance at it in a browser tab next to their
editor, often at half a laptop's width. Mode: operate. Success: in two seconds they know what is live where, what is
running, and what failed.

Direction: a quiet tool page in Carbon g100 (references: Vercel's deployments list, VS Code's Problems panel, Carbon's
data table at sm). Chosen over a dashboard of KPI cards (big numbers say less than a line of facts and push the list
below the fold) and over a timeline (the order of deploys matters less than their state per environment).

```tokens
spacing: 2 4 8 12 16 24 32 48
type: 12 14 20
radius: 0
```

- Colour: the page on `#161616`, panes on `#262626`, hairlines `#393939`. Text `#f4f4f4`, secondary `#c6c6c6`, helper
  `#a8a8a8` (6.4:1 on the pane). The accent `#0f62fe` only on the one primary button. Status is a 16 px icon plus a
  word: running blue, done green, failed red, previews gray.
- Type: the title 20/28, section titles 14/18 semibold, rows 14/18, labels and captions 12/16, hashes 12 mono.
- Spacing: the scale above; one left edge 16 px in; 8 px between items, 24 px between sections, 48 px at the end.
- Density: 32 px buttons, table rows of one line with 8 px padding; nothing under 24×24.
- Radius and elevation: square, flat; panes have a 1 px border, no shadow.
- Tables: status first, the branch truncated with its whole name in a tooltip, durations right-aligned; under 600 px
  only status, branch and when remain.
- Navigation: the page is one scroll; Refresh and Deploy main are the only actions.
- States: deploying shows its step; failed says so in the row; no rollbacks says so in one line with what would show.
