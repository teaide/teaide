# TeaIDE on Carbon: mock-up notes

Stack: `@carbon/web-components` 2.66 and `@carbon/styles` 1.119 from `shell/node_modules`, `@carbon-labs/wc-empty-state`, `@carbon/icons` and `@carbon/pictograms` 12.89. Themes: g100, plus g10 for `s1-code-light.html`. The pages follow the surface map in `docs/design/carbon/` (README, surfaces, ibm-products, patterns, components) in the `agent-af122e929191e237e` worktree.

Sources live in `src/`, and `build/build.sh` composes them into the root files. The script runs compose, then the icon and pictogram generator, then sass and esbuild, which produce `assets/carbon.js` and `assets/carbon.css`. `assets/frame.css` holds the only CSS written by hand. It uses tokens only, and each rule carries a one-line comment explaining it.

## References per screen

| Page | Carbon / IBM Products reference |
|---|---|
| `s1-code.html`, `s1-code-light.html` | **UI shell:** header, header menu, header global action, header panel/switcher, side nav in rail mode. **Layout:** 2x Grid (CSS Grid, full width, condensed) with Layer regions. **Pane bar:** Contained list (label + action slot). **Explorer:** Tree view sm. **Editor tabs:** Tabs (contained sm). **Agents pane:** AI chat pattern, built from AI label (with explainability popover), Progress bar, User avatar, Icon indicator, Actionable notification (inline, low contrast), vertical Progress indicator, Text area and Button. **Code region:** C-IDE-1 to 6, with `--cds-syntax-*` tokens. |
| `s1-notifications.html` | IBM Products **Notifications panel** (`cds-notification-panel`, core WC in 2.66), opened from the bell's header global action. |
| `s2-review.html` | **Page header:** breadcrumb bar, title, contextual actions, page actions, content text and tabs. **Body:** Contained list for the file list, Content switcher (icon, low contrast) for the unified/split diff toggle, AI label. **Side panel:** sm, slide-in, used for the agent timeline, with vertical Progress indicator, Icon indicator and Progress bar. |
| `s3-settings.html` | **Side panel:** md (480 px), slide-over with overlay, Tabs (line, sm). **Models:** Radio button group, Password input ("Set, never shown"), Select, tertiary Button, Inline loading. **Keys:** Data table sm with toolbar search, Shape indicator for state, Overflow menu with a danger item, Toggletip for the locked row. **Budgets:** Number input, Progress bar, Select. **Autonomy:** Checkbox group, inline Notification. **Language:** Select, Radio group. |
| `s3-model-setup.html` | IBM Products **Tearsheet, narrow, create flow**. |
| `s3-invite.html` | **Modal** sm, transactional, one-column form. Cancel comes before Invite. |
| `s4-integrations.html` | **Page header**. **Data table sm, radio selectable** for the integration list. Select (mode) and Structured list ("How it connects"). **Tools:** Data table sm with title, description, toolbar search, a filterable Multi-select for the 23 categories, and Pagination. |
| `s4-states.html` | **Tiles** on the condensed grid, each a Layer with a Contained-list bar. **Empty:** Carbon Labs Empty state sm (`noData`). **Loading:** Skeleton text plus Inline loading. **Waiting:** Empty state sm (`notifications`) with Turn on (tertiary) and a Hide link. **Failed:** Actionable notification, error, low contrast. |
| `s5-start.html` | 2x Grid with expressive type (`fluid-display-01`, `fluid-paragraph-01`, `expressive-heading-04`). Pictograms `code--generation` and `marketplace`. Clickable tiles on the condensed grid, Icon indicator, Link. One primary button (Open folder), then tertiary (Clone) and ghost (SSH). |
| `s6-phone-code.html` (390 px) | `s1` itself below md. The rail is hidden, and a Content switcher (lg, 48 px, low contrast) shows one grid region at a time. Use `#code`, `#agents` or `#explorer` to pick the region. |
| `s6-review-queue.html` | IBM Products **Tearsheet, wide, with influencer**. The influencer is the queue (Tree view sm, selected node). The body is the change, and the footer actions are Skip / Request changes / Accept. Below md the influencer becomes a panel, opened by a ghost icon button as in the IBM Products story. |

## React-only patterns composed from web components

- **AI chat (Agents pane):** IBM Products / Carbon for AI ships a chat only in React. The pane here composes it from a Tile with `cds-ai-label` (aura plus explainability popover), a Text area, Buttons, a Progress indicator for the steps and an Actionable notification for the agent's question.
- **Empty state:** the IBM Products `EmptyState` is React. I used the Carbon Labs web component `clabs-empty-state`, whose kinds are fixed (`noData`, `notifications`, …). A "waiting for an integration" illustration does not exist, so the waiting state reuses `notifications`.
- **Datagrid:** the IBM Products Datagrid (filter panel, column customisation, row actions) is React. It is replaced by `cds-table` sm with a toolbar search and a filterable `cds-multi-select` as the category filter. A filter flyout or panel was not built.
- **Create flow:** the IBM Products `CreateTearsheetNarrow` and `CreateTearsheet` are React. Here they are composed from `cds-tearsheet variant="narrow"` with a form, and the footer actions are passed as the `actions` property, as in the WC story.
- **Review queue:** there is no "queue" pattern. It is composed from the wide `cds-tearsheet` with `cds-tearsheet-influencer`, following the tearsheet guideline (an influencer for navigation, the body for the work).
- **Notifications panel, page header, side panel, tearsheet and user avatar** exist as core web components in 2.66, so no composition was needed.

## Deviations, and why

1. **Pane bar = Contained list header.** The rulebook asks for a table toolbar, but `cds-table-toolbar` has no title slot. The contained list gives a 48 px label plus action slot and is a real component.
2. **Agent status uses an Icon indicator, not a Tag.** Carbon's tag guidance says tags are not status.
3. **Project and layout switchers are header menus.** The rulebook prefers a header panel for layouts. A header panel with a selectable list is an easy swap.
4. **IDE grid margin is 0** (`--cds-grid-margin: 0`), so the regions run edge to edge, per C-IDE-1. Pages with a page header keep the grid margin.
5. **Viewport-high regions need `frame.css`.** The Carbon grid has no "fill the viewport" mode, so `main.mk-ide` gets the remaining height and each region scrolls on its own.
6. **The code and diff regions are styled by hand** (a `pre` with `cds--type-code-02` and `--cds-syntax-*` tokens). Carbon has no editor, diff or terminal component, and the C-IDE rules cover them.
7. **md uses two halves:** editor 4 and agents 4. At md the inline actionable notification's 288 px minimum does not fit a 3-column pane.
8. **The review timeline is a side panel only at lg.** `slide-in` does not respond to width and squeezes the page at 768. Below lg the timeline becomes a "Timeline" tab.
9. **Settings is a Side panel md with line tabs**, as the rulebook asks, not a Tearsheet. The first-run setup is the narrow tearsheet (`s3-model-setup.html`).
10. **Widget failed state uses the block (non-inline) actionable notification.** The inline variant puts its action beside the text. In a 4-column tile (about 340 px) that squeezes the text to one word per line.
11. **Data table control cells get `padding-block: 0`** (`.mk-control-cell`). The 2.66 WC keeps text padding around a 32 px control, so an sm row grew to 46 px. React zeroes this padding for menu cells.
12. **Phone hides the rail below md.** The rail stays visible at every width in 2.66 and covered the content at 390 px. Below md the header menu button opens the full side nav.
13. **Spacing tokens need `theme.theme()` on `:root`.** Without that include, `--cds-spacing-*` is undefined outside the components, so rulebook rule C-SPACE-2 needs this caveat.
14. **Mock-only scripts in `build/glyphs.js`:**
    - icon and pictogram injection;
    - `hasFocus = false` on actionable notifications, which otherwise steal focus and scroll the pane;
    - the selected radio row in a radio table (2.66 does not check it);
    - Date timestamps for notifications;
    - the phone region switcher;
    - the tearsheet influencer toggle.
