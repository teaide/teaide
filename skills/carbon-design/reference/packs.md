# Workspace packs and layers

A workspace pack (`packs/<name>/`, such as `packs/classic-ide`) is a program whose view is a `Desktop`
(`core/widgets/lib/Desktop.elm`): the views it offers, named layouts that place them (the first is the default), the
status bar, the header, the palette's commands, key bindings, and rules that place views when something happens.
The shell draws it in Carbon, keeps the person's arrangement on top, and runs every resize, switch and drag itself.
Layers (`core/layers/lib/Layer.elm`) change a desktop from the organization, a team, a role, the project or the person
(`Layer.make`, `addStatus`, `withLayout`, `addCommand`, `bind`, `addRule`); an agent proposes one with
`Os.proposeLayer`.

## What a good desktop looks like

- **Rail**: a 48 px column of 16 px icons for the built-in views (Explorer, Search, Source control, Agents, Run and
  debug, Tests, Widgets), Settings at the bottom. The current one gets Carbon's 3 px `$border-interactive` bar. "Needs
  you" is a dot, not a count.
- **Panels**: a 32 px header (title in `heading-compact-01` 16 px from the edge, up to four ghost `xs` icon buttons)
  over one scroller. Side panels 17 rem, the agent pane 25 rem.
- **Editor area**: the one `$layer-01` surface. Line tabs `sm` (32 px) flush with its top edge, a 24 px breadcrumb,
  then the document. Screens and reviews open here as tabs.
- **Bottom panel**: Problems, Terminal, Tests, Output as the same tabs with a gray count.
- **Status bar**: 24 px on `$background` with a hairline on top. Leading: branch, sync, problems (icon and count),
  running agents, "N need you". Trailing: cursor, language, language server, tokens, connection, notifications.
  `label-01`, 8 px per item.
- **Header**: Carbon's 48 px UI shell header: the name, project and branch menus, a command centre (`sm` search that
  opens the palette), the review queue (the only badge), notifications, people.

## Views

A view is a widget (`Widget`), a system view the shell draws (Explorer, Agent, Evidence, the review), or a native
surface. Give each view an icon, a short title, and a place in at least one layout. A view placed in a dock must read
at 17 rem (see `widgets.md`, density and docks).

## Commands, keys and rules

Commands have sentence-case titles that start with a verb ("Show the Explorer", "Run the tests"); a key binding uses
the platform's modifiers (`Desktop.Mod`); rules place views when something happens (`Entered "Review"` shows the
evidence). Do not bind keys the editor or the browser needs.

## Live tiles start screen

`packs/tiles` draws a start screen of live tiles: groups of tiles in four sizes, each a widget's `liveTile` faces. A
tile opens its widget full screen under a thin bar. Group tiles by what the person does (Code, Review, Run), not by
integration.

## Checks

`test/e2e/layout.mjs` checks the measurable rules (spacing on the scale, one left edge, no sideways overflow, one
scroll owner per region) on every state at four viewports; `TEAIDE_WORKSPACE=<pack> node layout.mjs` runs them on a
pack. Run it after changing a pack, and shoot the pack's layouts with `Design.screenshot`.
