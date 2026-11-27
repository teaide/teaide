# TeaIDE design

## First run and empty states

The first screens: TeaIDE with no project (the launcher), a project before its first goal in each preset, and the empty
states the person meets before agents have done anything. Mode: Operate. The job: in a few seconds, open the right
project and give its agents a first goal, knowing what is missing (a repository, a model) and where the result will
come back (the review). Everything is IBM Carbon v11 (g100 and g10) and IBM Plex; nothing here is a new component.

Code: the launcher `shell/src/Home.elm`; the setup before the first goal `shell/src/FirstRun.elm` (drawn in the
Classic IDE's empty editor by `Code.workbench`, and with the goal composer everywhere else); the model's state
`shell/src/ModelSetup.elm`; styles `shell/www/first-run.css`; data from the core's `node` integration (`here`,
`recent`, `folders`, `clone`, `init_repository`, `suggestions`, `core/node/served.ml`).

### Principles

1. **One primary action per screen.** The launcher's is Open a folder (Carbon primary button); the setup's is the
   step in the way (tertiary), then Write a goal. Everything else is tertiary, ghost or a row.
2. **States in words, with an icon.** A step is done (`checkmark--filled`, `$support-success`), in the way
   (`warning--alt--filled`, `$support-warning`) or still to do (`circle-dash`, `$icon-secondary`), and says so in a
   sentence. Yellow means something blocks the person, never "nothing yet".
3. **No zeros as content.** At rest the status bar keeps the branch, No problems, Agents, the model and the core;
   running, waiting, widgets and tokens appear when they are not zero, sync when the branch is ahead or behind. Live
   tiles say No goal yet, Nothing to review yet, No threads yet, No problems, No changes.
4. **Never invent.** A suggested goal quotes the repository: a failing test of the latest run, then a FIXME, TODO,
   HACK or XXX comment in a tracked file (code before tests before docs, one per file, at most three), always with
   its place (`TODO · src/sort.js:1`). No suggestion when the repository has none. Recent projects, branches, times
   and models are read from disk and the daemon; nothing is sample data.
5. **A missing piece is a step, not an error.** No repository, no first commit, no model: the setup says what is
   missing and offers the one action; a goal sent before the model is set waits in the composer with the reason.

### The launcher

`teaide` with no folder starts a core in `$TEAIDE_HOME/launcher` (no integrations) and prints an address with
`launcher=1`; the shell draws `Home.view` as the whole window. Composition, on `$background`:

| Part | What | Carbon |
| --- | --- | --- |
| Top line, 48 px | TeaIDE | `heading-compact-01`, `$text-primary` |
| Main column, `1fr` | the field; then This folder (when teaide started inside a repository), Recent | `cds-search` `lg` on `$field-01` |
| Aside, 19 rem (below the main column under 64 rem) | Start: Open a folder (primary), Clone a repository, Connect over SSH (tertiary), their keys; Model · the active project; Machines | `cds-button` `md`, full width |
| A recent project row, 48 px | folder icon, name over its path (front-truncated) or what waits there (`task` icon, "1 question · 2 changes to review", then the first one's title); right: agents running (`in-progress`, `$support-info`), branch (`code-01`), when (`label-01`) in fixed tracks so they align down the list | `body-compact-01`, `label-01` |
| First ever (no projects) | No projects yet (`heading-03`), one sentence, then How a project works here: You give a goal, They ask when the choice is yours, You review what changed | rows with 16 px icons, no tiles |

The field understands what is typed: a project's name filters the list; a path (`/`, `~`, `./`) completes folders
(Tab completes, Enter opens); a repository URL (`https://`, `git@`, `ssh://`, `file://`, `….git`) offers to clone
it beside the latest project (the name gets -2, -3… when taken); `user@host` offers to connect over SSH. Keys:
⌘K and ⌘P focus the field, ⌘O folder, ⇧⌘G clone, ⇧⌘S SSH, ↑↓ choose, Enter open here, ⌘Enter open in a new tab, Esc
back. A project opened from the launcher replaces it in the same tab.

### Before the first goal

| Preset | Where | What |
| --- | --- | --- |
| Classic IDE | the empty editor area | Set up *name* for agents (`heading-03`), three steps between hairlines (Repository, Model, First goal), Suggested goals from this repository, three key hints |
| Classic IDE | the agent pane | Give the agents a goal, one sentence, the composer; beside Send, No model yet · Set up a model when that is so |
| Tiling WM, Live tiles, built-in screens | the goal composer | the repository step above the field, the model beside Send, the suggestions under it |
| Tiling WM | the first workspace's keys tile | Find a file, Run a command, Give the agents a goal, then the leader once and the keys after it |
| Live tiles | the start screen | faces in words for an empty project |
| Phone (Mobile arrangement) | the inbox | Give the agents a goal, with Start a goal as the primary button |

Keys: ⌘I gives the agent pane's composer the keyboard from anywhere (VS Code's and Cursor's chat key); the empty
editor lists ⌘I, ⌘P, ⇧⌘P, ⇧⌘F, ⌘T. The review panel before anything waits says what will: each change as a diff,
file by file, with what was checked, accepted or returned with a note.

### Tokens and type

| Surface | Type | Colour |
| --- | --- | --- |
| Launcher rows | name `body-compact-01`, path and facts `label-01`, branch `code-01` | `$text-primary`, `$text-secondary`; hover `$background-hover`, active `$background-selected` |
| Group labels | `label-01` | `$text-helper` |
| Setup title | `heading-03` (20/28) | `$text-primary` on `$layer-01` |
| Setup steps | title `heading-compact-01`, detail `body-compact-01` | detail `$text-secondary`; hairlines `$border-subtle-01` |
| Suggestions | goal `body-compact-01`, place `code-01` | `$text-primary`, `$text-secondary` |
| Model explanation, repository block | `body-compact-01`, JSON `code-01` on `$layer-02` | block on `$layer-01`, no border |
| Inline reasons | `label-01` | `$text-secondary`; a refused git step `$text-error` |

Focus is Carbon's 2 px `$focus` inside the element (rows, suggestions, buttons, the field). Contrast: every text
token above is Carbon's and passes AA on its layer in g100 and g10; placeholders carry no instructions.

### Spacing

Carbon's scale only. The launcher keeps one left edge: icons on the field's magnifier (16 px), text on the field's
text (48 px). Rows 48 px (`spacing-08`) with 8/16 px padding; 24 px (`spacing-06`) between the field and the list,
16 px between groups, 48 px (`spacing-09`) between the columns, 32 px between the aside's sections; the body starts
`clamp(24px, 12vh, 144px)` from the top. The setup column is 38 rem, 24 px between its parts, 16 px row padding.

### Motion

| Moment | Duration | Easing | Reduced motion |
| --- | --- | --- | --- |
| The launcher's body appears | 240 ms (`moderate-02`), opacity and a 4 px rise | entrance `cubic-bezier(0, 0, 0.38, 0.9)` | opacity only |
| The setup appears in the empty editor | 240 ms, the same | entrance | opacity only |
| How to set up a model unfolds | 150 ms (`moderate-01`) | entrance | opacity only |
| Row and suggestion hover | 70 ms (`fast-01`) background | standard `cubic-bezier(0.2, 0, 0.38, 0.9)` | none |

Nothing loops; loading is Carbon's skeleton (the recent list) or inline loading (Opening…, Cloning…).

### Copy

- Name the action, sentence case: Open a folder, Clone a repository, Connect over SSH, Make it a repository, Make the
  first commit, Set up a model, Write a goal. No slogans, no "AI", no exclamation marks.
- Say what will come before it comes: "When agents finish a change, it waits here as a diff…".
- A wait is a reason, not an error: "Your goal waits here until a model is set up."
- Numbers only when they are not zero; counts carry their noun ("1 question · 2 changes to review").

### The model hook

`ModelSetup.decoder` reads the model as `node.here` and `node.recent` give it today (`state`, `provider`, `model`,
`command`, `script`, `key`: `not_needed`, `present` with its `variable`, `missing`), the shape `model.status` is
expected to answer. `setUpModel` in `shell/src/Main.elm` is the one function the key entry hangs on: today it
unfolds how to name a model in `.teaide/model.json`; wired to `model.configure`, it opens the provider, model and key
form. The setup's Model step and the composer's Set up a model both call it; the status bar's No model item shows
the agent pane, where they are.
