---
name: design-workflow
description: "The order of work for any change a person will see: state the product and context, propose two or three visual directions and pick one, write DESIGN.md before code, implement, then shoot the real UI, critique it and iterate. TeaIDE gives it to every agent whose work touches UI."
---

# Design workflow

Generic UI comes from skipping steps. Do these in order, and say what you did at each step in your messages, so the
person reviewing your diff sees the reasoning next to the screenshots.

## 1. State the product and the context

Two or three sentences before anything else: what the product is, who uses this surface, where (a 17 rem dock in an
IDE, a phone on the move, a marketing page read once), and what success looks like for them on it (Impeccable's
modes: operate, read, persuade, experience). Read what exists first: `PRODUCT.md`, `DESIGN.md`, the screens around
the one you change, the project's `AGENTS.md` and rules. If a `DESIGN.md` exists, it wins over your taste.

## 2. Propose two or three visual directions, then pick one

For a new surface or a redesign, write two or three directions, each in a few lines: its references (named products
or patterns, such as "VS Code's Problems panel", "Linear's issue list", "Carbon's data table, xs"), its density, its
type and colour stance, and what it gives up. Then pick one and say why it fits the product and context of step 1.
Use `Design.search` to ground the choice (`product`, then `style`, `palette`, `typography`; `ux` and `chart` for
specific questions). For a small refinement of an existing surface, say which direction it already has and keep it.
In TeaIDE widgets and packs the world is fixed (the `carbon-design` skill); the directions are about layout, density
and what comes first, not about leaving Carbon.

## 3. Write or update DESIGN.md before code

`DESIGN.md` at the root of what you design (the project, or the folder of a sub-app) records the decision, so the next
agent and the person build on it instead of guessing. Keep it short and concrete:

~~~markdown
# Design

Product and context: …
Direction: … (references: …; chosen over …, because …)

```tokens
spacing: 2 4 8 12 16 24 32 48
type: 12 14 16 20 28
radius: 0
```

- Colour: surfaces and their tokens, the accent and the only places it appears, status colours, text on each surface
  with its contrast.
- Type: the sizes above by role (titles, body, meta, code), weights, the fonts.
- Spacing: the scale above, the left edge, gaps between items, groups and sections.
- Density: row heights, control sizes, where it is dense and where it is roomy.
- Radius and elevation.
- Tables: row height, alignment of numbers, what truncates, paging.
- Navigation: where the person starts, how they move, what is one click away.
- States: loading, empty, error, partial, long text; the copy for each.
~~~

The `tokens` block is read by `Design.critique`: `spacing` and `type` (pixels) replace Carbon's scales when it judges
your screenshots. Leave it out to be judged against Carbon.

## 4. Implement

Build exactly what DESIGN.md says. In TeaIDE widgets use only the Widget library; elsewhere, tokens as CSS variables,
never raw values in components. Design every state you listed, with its copy.

## 5. Look at the real UI, critique, iterate

1. `Design.screenshot` the real result at the sizes it ships at: `url` for a dev server on this machine
   (`http://localhost:3000/…`; the person is asked first, since its scripts run), `file` for a page you wrote (drawn
   from your staged changes; its other files load beside it, nothing else does), or `widget` for a widget TeaIDE runs;
   `viewports` (`"1440x900,390x844"`, and `"400x800"` for a dock). Label them (`"before"`, `"after"`). The shots come
   back to you as images, once.
2. `Design.critique` the same target, one viewport per call. It measures contrast, hierarchy, spacing against the
   scale, type against the type scale, overflow and truncation, visible states, density and target sizes, the inset
   (text kept 16 px, or the `inset:` of DESIGN.md's tokens, off the side edges of its pane), alignment (blocks on their
   heading's left edge), word breaks (no heading, table header, tab or button broken inside a word), clipped text (cut by
   a box or under a sticky bar), gaps (no hole over 48 px between stacked siblings) and field icons (a search's icon
   inside its field, the field inside its column), and the WCAG 2 violations axe-core and IBM Equal Access find
   (`accessibility`), and returns findings with where they are; each critique also keeps its shot.

   ```elm
   let
       checks =
           Design.critiqueOptions

       look viewport =
           Design.critique { checks | file = Just "status/index.html", viewport = Just viewport, label = Just "before" }
               |> mapErr (\_ -> "the critique did not run")
   in
   look "1280x800" |> andThen (\wide -> look "400x800" |> map (\narrow -> wide ++ "\n\n" ++ narrow))
   ```

   Each integration module has its own `ApiErr`: map every call's error to a `String` before chaining calls of
   different modules (`Agents`, `Design`, `read`/`write`).
3. Look closer before you judge by eye: `Design.zoom` one element (`element = Just ".w-table"`) or region at twice the
   pixels, with each finding drawn as a numbered box; ask one question of one crop, and never call something aligned
   or spaced right without the numbers the critique gave.
4. Ask a critic apart from you: `Design.review` a shot the critique took. It answers each finding defect or no defect
   and points at what else it sees; what it sees without a measurement comes back as `verify`, checked at its point.
   Then look at the shots yourself against the skills (`carbon-design` reference/review.md, Impeccable's critique) for
   what no measurement sees: is the hierarchy right, does it look like the direction you chose, is anything generic.
5. Fix what stands, then shoot and critique again, and `Design.diff` the two shots: it says which pixels and which
   elements' boxes and styles changed, so you see what moved instead of guessing. `Design.review` the new shot with
   `against` the old one: the critic picks the better one in both orders. Two or three rounds at most; keep the best
   version, not the last, and stop when the critique has no must-fix or should-fix findings and the shots match
   DESIGN.md, or say plainly what is left and why.

The shots and the critique are attached to your work in the review queue, before and after, so the person sees what
you saw.
