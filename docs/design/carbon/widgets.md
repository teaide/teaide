# Carbon: the widget library

Each constructor of `Widget` (the authoring library, `core/widgets/lib/Widget.elm`, and the shell's renderer of the same
type, `shell/src/Widget.elm`) mapped to exactly one Carbon component or pattern of this rulebook. When the renderer is
rewritten (after the maintainer approves the mock-ups), each constructor renders that one thing through `shell/src/Ui*.elm`,
and its renderer function is listed in `shell/law0/allowed`. A constructor with no Carbon component is either an IDE
surface (embedded by C-IDE in `surfaces.md`), a part of agents and collaboration (C-AI in `ai.md` applies), or has no
markup of its own.

IBM Products pieces are named with their tag when `@carbon/web-components` 2.66 ships them (see `ibm-products.md`).

## Mapped

| Constructor | Carbon component or pattern | Rules |
| --- | --- | --- |
| `Stack` | Stack (`Ui.stack`, a Carbon spacing step); a run of two or more fields in a column is one field group in one grid column (`Ui.nestedGrid`, 8 of 16 columns on lg, all 8 on md, all 4 on sm), a row holding a field is grid columns that stack below 30 rem, a row of anything else wraps | C-SPACE, C-GRID, C-GRID-21 |
| `Grid` | 2x Grid, columns (`Ui.grid`, `Ui.column`) | C-GRID |
| `Keyed` | Stack whose items keep their keys | C-SPACE |
| `Text` | Type token `body-compact-01` with a text token per tone | C-TYPE, C-COLOR |
| `Label` | Type token `label-01` | C-TYPE |
| `Heading` | Type token `heading-compact-01` / `-02` | C-TYPE |
| `Ago` | Type token `helper-text-01` (a time beside a fact) | C-TYPE |
| `Markdown` | Carbon type set for running text (`body-01`, headings, lists, code snippet) | C-TYPE, C-SNIPPET |
| `Glyph` | Icon (`@carbon/icons`, 16 px) | C-ICON |
| `Status`, `Indicator` | Status indicator (`cds-icon-indicator`, icon + label) | C-P-STATUS |
| `Table`, `KeyedTable` | Data table (`cds-table`) | C-TABLE |
| `DataTable` (`dataTable`, `choiceTable`), `TableSearch` | Data table with its title, description and toolbar; `choiceTable` is the radio-selectable table whose pick goes under a host key (`Action.Choose`); `tableSearch` is the toolbar's search, which filters the rows itself; words and code in a cell stay on one line, cut with truncated text and its tooltip | C-TABLE, C-P-OVERFLOW |
| `StructuredList` | Structured list (`cds-structured-list`) | C-SLIST |
| `ContainedList`, `ListRow`, `Chat` | Contained list and its items (`cds-contained-list`) | C-CLIST |
| `Bullets`, `Numbered` | Unordered and ordered list (`cds-unordered-list`, `cds-ordered-list`) | C-TYPE |
| `Tree`, `Files` | Tree view (`cds-tree-view`, `xs`) | C-TREE |
| `Button`, `Act` | Button | C-BUTTON |
| `IconButton` | Icon button with its tooltip | C-ICONBTN |
| `Link`, `ExternalLink` | Link (with the launch icon when it leaves TeaIDE) | C-LINK |
| `Tag` | Tag | C-TAG |
| `Notification` | Inline notification | C-NOTIF, C-P-NOTIF |
| `Callout`, `Sticky` | Callout notification (`cds-callout-notification`) | C-NOTIF, C-P-NOTIF-7 |
| `Tooltip` | Definition tooltip | C-TOOLTIP |
| `Code` | Code snippet | C-SNIPPET |
| `Copy` | Copy button (`cds-copy-button`) | C-SNIPPET |
| `Avatar`, `Faces` | User avatar (`cds-user-avatar`) | C-X-USERAVATAR |
| `Steps` | Progress indicator | C-PROGRESS |
| `InlineLoading`, `Since` | Inline loading with what it waits for | C-LOADING, C-P-LOADING |
| `Skeleton` | Skeleton text | C-SKELETON, C-P-LOADING-1 |
| `Pagination` | Pagination | C-PAGER |
| `Breadcrumb` | Breadcrumb | C-CRUMB |
| `Field`, `TextInput`, `ReplaceInFiles` | Text input | C-INPUT, C-P-FORM |
| `Secret` | Password input (`cds-password-input`) | C-INPUT |
| `TextArea` | Text area | C-TEXTAREA |
| `Search`, `FindInFiles` | Search | C-SEARCH, C-P-SEARCH |
| `Toggle`, `ControlledToggle` | Toggle | C-TOGGLE |
| `Checkbox` | Checkbox | C-CHECK |
| `Radio` | Radio button group | C-RADIO |
| `Select` (`select`, `helpedSelect` with helper text) | Select | C-SELECT |
| `Dropdown`, `ComboBox`, `MultiSelect` | Dropdown, combo box, multiselect | C-DROPDOWN |
| `NumberInput` | Number input | C-NUMBER |
| `Slider` | Slider (`cds-slider`) | C-FORM |
| `DatePicker` | Date picker (`cds-date-picker`) | C-FORM |
| `OverflowMenu` | Overflow menu | C-OVERFLOW |
| `MenuButton` | Menu button | C-OVERFLOW |
| `Tabs`, `TabNav` | Tabs; a label over 18 characters is a short name cut at a word with the whole label in a Carbon tooltip, so a tab stays inside Carbon's 10 rem | C-TABS, C-P-OVERFLOW-3 |
| `Switcher` | Content switcher, low contrast | C-SWITCH |
| `Accordion` | Accordion | C-ACCORDION, C-P-DISCLOSE |
| `Thinking`, `Thought` | Accordion (a disclosure) marked as agent content | C-P-DISCLOSE, C-AI-GEN-1 |
| `Tile`, `LiveTile` | Tile | C-TILE |
| `ClickableTile` | Clickable tile | C-TILE |
| `Card`, `EvidenceCard` | Card (`cds-card`, IBM Products productive card) | C-X-CARD |
| `BigNumber`, `Stat` | Big number (`cds-big-number`) | C-X-BIGNUMBER |
| `Gauge`, `Plot` | Carbon Charts (`x-chart` over `@carbon/charts`) | C-P-DATAVIZ |
| `Form` | Form pattern (`cds-form`) in one grid column (as a field group), its fields 24 px apart | C-FORM, C-P-FORM, C-GRID |
| `Modal` | Modal: transactional or danger dialog | C-MODAL, C-P-DIALOG |
| `EmptyState` | Empty state (`clabs-empty-state`, IBM Products EmptyState) | C-P-EMPTY, C-X-EMPTYSTATE |
| `PageHeader` | Page header (`cds-page-header`, the current one, never the deprecated) | C-X-PAGEHEADER |
| `Screen` | Page: page header over a 2x Grid | C-X-PAGEHEADER, C-GRID |
| `Toolbar` | Table toolbar (`cds-table-toolbar`, sm, named by what it holds) seating only what a Carbon toolbar holds: a `select`, `dropdown` or `comboBox` as an inline dropdown (its label on its left), a `multiSelect` as an inline multiselect, a `search` or `tableSearch` as the toolbar's search, buttons at its size (ghost; the accent tone primary), icon buttons, menus and copy; anything else (a field, a text) stands above the toolbar in a column, never in it | C-TABLE, C-ICONBTN, C-DROPDOWN, C-GRID-21 |
| `PaneBar` | A pane of actions alone: on a page, the page bar takes the pane's title with them; elsewhere a table toolbar of them | C-TABLE, C-ICONBTN |
| `Split` | Resizer (`cds-resizer-grid`, `cds-resizer-panel`, `cds-resizer-handle`) | C-X-RESIZER |
| `Rail` | UI shell side nav, rail mode | C-SHELL |
| `Terminal` | WebTerminal pattern (React-only; composed as `ibm-products.md` says), embedded by C-IDE | C-X-WEBTERMINAL, C-IDE-5 |
| `Composer`, `Prompt`, `Turn` | AI chat, on Carbon components until `@carbon/ai-chat` is installed | C-AI-CHAT |
| `Sheet` | The OS layer's system sheet (`Ui.Os.widgetSheet` over Home, `Ui.Os.blocks` elsewhere); its opener is the account button in Home's top line (`Ui.Os.account`). Board L | DESIGN.md §7 Home screen |
| `Lede`, `Section`, `Listing`, `Fact`, `Obstacle`, `Flagged`, `Scan`, `Presses`, `EntryField` | A sheet's blocks, drawn by `Ui.Os` (`lede`, `section`, `listing`, `fact`, `obstacle`, `flagged`, `scan`, `presses`, `entry`) in `home.css`: running text, a titled block, rows between hairlines with an inline confirm, an icon and its fact, a warning notice, a line of small words after a warning mark with links at its end (the secrets check), a QR beside its code, a button row, a text input with its helper. Board L | DESIGN.md §7 Home screen, C-NOTIF, C-BTN, C-INPUT |
| `Paragraph` (`Prose`, `Mono`), `Asking`, `Fact`'s presses, `LeadNone` | Running text with mono addresses in it (`Ui.Os.paragraph`); a system sheet that asks before the widget acts (`Ui.Os.sheet` with the label "Needs you · system", its answers as whole-width presses), above the widget's own sheet; a fact's own presses on its right (Change, Done); a row with no leading icon. Board L, Wi-Fi states | DESIGN.md §7 Home screen, C-BTN, C-NOTIF |
| `OneOf` (`AsSwitcher`, `AsDropdown`, `AsRadios`; `Choosable`, `Unavailable`), `Pair`, `LinkField`, `Helper`, `HereNow`, `LeadPerson`, `OpenedByShare` | A sheet's choice of exactly one as a content switcher, a dropdown or radios, an unavailable option disabled (`Ui.Os.choice`); two blocks side by side (`Ui.Os.pair`); a link with Copy (`Ui.Os.linkField`); a helper line (`Ui.Os.helper`); who is here as faces on their ink (`Ui.Os.hereNow`, `Ui.Os.person`); a row led by a coloured face; a sheet opened by Share in the Chats app's bar. Board L, People | DESIGN.md §7 Home screen, C-CONTENT-SWITCHER, C-DROPDOWN, C-RADIO, C-INPUT |

## No Carbon component or pattern

These are listed so the maintainer can decide; none is drawn with a TeaIDE pattern of its own without a decision.

- **IDE surfaces, embedded by C-IDE (`surfaces.md`):** `Source`, `Editable` (code editor), `Diff`, `ReviewDiff` (diff),
  `Canvas` (node canvas), `Drawing` (WebGL), `Preview` (a served page).
- **Agents and collaboration, with C-AI's marking rules:** `Spoken`, `Note` (entries of a conversation), `Presenting`,
  `Spotlight`, `Byline`, `SharedWheel`, `Ruling`.
- **Lists of moments:** `Timeline`, `Journal`. Carbon has no timeline; the closest is a vertical progress indicator
  (C-PROGRESS), which says steps, not times.
- **Others:** `Labelled` (a ruler of labels beside a body), `Excerpt` (a search hit with its match marked).
- **No markup of their own (composition only):** `Keys` (keyboard focus), `Embed`, `Choice`, `Projects`, `Setup`.
