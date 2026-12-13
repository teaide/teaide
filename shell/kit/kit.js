import { css } from "lit";
import "@teaide/facades/telemetry.js";
import "@teaide/facades/copy.js";
import "@teaide/facades/drag.js";
import "@teaide/facades/menus.js";
import "@teaide/facades/press.js";
import "@teaide/facades/since.js";
import "@teaide/facades/presence.js";
import "@ibm/plex-sans/css/ibm-plex-sans-default.min.css";
import "@ibm/plex-mono/css/ibm-plex-mono-default.min.css";
import "@carbon/charts/styles.min.css";
import "@xterm/xterm/css/xterm.css";
import "./theme.css";
import "@carbon/web-components/es/components/accordion/accordion.js";
import "@carbon/web-components/es/components/accordion/accordion-item.js";
import "@carbon/web-components/es/components/big-number/index.js";
import "@carbon/web-components/es/components/breadcrumb/breadcrumb.js";
import "@carbon/web-components/es/components/breadcrumb/breadcrumb-item.js";
import "@carbon/web-components/es/components/breadcrumb/breadcrumb-link.js";
import "@carbon/web-components/es/components/button/button.js";
import "@carbon/web-components/es/components/checkbox/checkbox.js";
import "@carbon/web-components/es/components/checkbox/checkbox-group.js";
import "@carbon/web-components/es/components/code-snippet/code-snippet.js";
import "@carbon/web-components/es/components/copy-button/index.js";
import "@carbon/web-components/es/components/combo-box/index.js";
import "@carbon/web-components/es/components/contained-list/index.js";
import "@carbon/web-components/es/components/content-switcher/index.js";
import "@carbon/web-components/es/components/data-table/table.js";
import "@carbon/web-components/es/components/data-table/table-body.js";
import "@carbon/web-components/es/components/data-table/table-cell.js";
import "@carbon/web-components/es/components/data-table/table-head.js";
import "@carbon/web-components/es/components/data-table/table-header-cell.js";
import "@carbon/web-components/es/components/data-table/table-header-row.js";
import "@carbon/web-components/es/components/data-table/table-row.js";
import "@carbon/web-components/es/components/data-table/table-toolbar.js";
import "@carbon/web-components/es/components/data-table/table-toolbar-content.js";
import "@carbon/web-components/es/components/data-table/table-toolbar-search.js";
import "@carbon/web-components/es/components/data-table/table-header-title.js";
import "@carbon/web-components/es/components/data-table/table-header-description.js";
import "@carbon/web-components/es/components/date-picker/date-picker.js";
import "@carbon/web-components/es/components/date-picker/date-picker-input.js";
import "@carbon/web-components/es/components/dropdown/index.js";
import "@carbon/web-components/es/components/form/index.js";
import "@carbon/web-components/es/components/icon-button/index.js";
import "@carbon/web-components/es/components/ai-label/ai-label.js";
import "@carbon/web-components/es/components/badge-indicator/index.js";
import "@carbon/web-components/es/components/notification-panel/index.js";
import "@carbon/web-components/es/components/resizer/resizer-grid.js";
import "@carbon/web-components/es/components/resizer/resizer-handle.js";
import "@carbon/web-components/es/components/resizer/resizer-panel.js";
import "@carbon/web-components/es/components/icon-indicator/index.js";
import "@carbon/web-components/es/components/inline-loading/index.js";
import "@carbon/web-components/es/components/layer/index.js";
import "@carbon/web-components/es/components/link/index.js";
import "@carbon/web-components/es/components/menu/menu.js";
import "@carbon/web-components/es/components/menu/menu-item.js";
import "@carbon/web-components/es/components/menu/menu-item-divider.js";
import "@carbon/web-components/es/components/menu/menu-item-selectable.js";
import "@carbon/web-components/es/components/menu-button/index.js";
import "@carbon/web-components/es/components/modal/modal.js";
import "@carbon/web-components/es/components/modal/modal-body.js";
import "@carbon/web-components/es/components/modal/modal-close-button.js";
import "@carbon/web-components/es/components/modal/modal-footer.js";
import "@carbon/web-components/es/components/modal/modal-footer-button.js";
import "@carbon/web-components/es/components/modal/modal-header.js";
import "@carbon/web-components/es/components/modal/modal-heading.js";
import "@carbon/web-components/es/components/modal/modal-label.js";
import "@carbon/web-components/es/components/multi-select/index.js";
import "@carbon/web-components/es/components/notification/inline-notification.js";
import "@carbon/web-components/es/components/notification/actionable-notification.js";
import "@carbon/web-components/es/components/notification/actionable-notification-button.js";
import "@carbon/web-components/es/components/notification/toast-notification.js";
import "@carbon/web-components/es/components/number-input/index.js";
import "@carbon/web-components/es/components/overflow-menu/index.js";
import "@carbon/web-components/es/components/pagination/index.js";
import "@carbon/web-components/es/components/password-input/index.js";
import "@carbon/web-components/es/components/progress-bar/index.js";
import "@carbon/web-components/es/components/progress-indicator/progress-indicator.js";
import "@carbon/web-components/es/components/progress-indicator/progress-step.js";
import "@carbon/web-components/es/components/radio-button/radio-button.js";
import "@carbon/web-components/es/components/radio-button/radio-button-group.js";
import "@carbon/web-components/es/components/search/index.js";
import "@carbon/web-components/es/components/select/select.js";
import "@carbon/web-components/es/components/select/select-item.js";
import "@carbon/web-components/es/components/slider/index.js";
import "@carbon/web-components/es/components/structured-list/structured-list.js";
import "@carbon/web-components/es/components/structured-list/structured-list-body.js";
import "@carbon/web-components/es/components/structured-list/structured-list-cell.js";
import "@carbon/web-components/es/components/structured-list/structured-list-row.js";
import "@carbon/web-components/es/components/structured-list/structured-list-head.js";
import "@carbon/web-components/es/components/structured-list/structured-list-header-row.js";
import "@carbon/web-components/es/components/structured-list/structured-list-header-cell.js";
import "@carbon/web-components/es/components/button/button-set.js";
import "@carbon/web-components/es/components/skeleton-text/index.js";
import "@carbon/web-components/es/components/toggle-tip/index.js";
import "@carbon/web-components/es/components/side-panel/index.js";
import "@carbon/web-components/es/components/tearsheet/index.js";
import "@carbon/web-components/es/components/page-header/index.js";
import "@carbon/web-components/es/components/tabs/tabs.js";
import "@carbon/web-components/es/components/tabs/tab.js";
import "@carbon/web-components/es/components/tag/tag.js";
import "@carbon/web-components/es/components/tag/dismissible-tag.js";
import "@carbon/web-components/es/components/tag/operational-tag.js";
import "@carbon/web-components/es/components/text-input/index.js";
import "@carbon/web-components/es/components/textarea/index.js";
import "@carbon/web-components/es/components/tile/tile.js";
import "@carbon/web-components/es/components/tile/clickable-tile.js";
import "@carbon/web-components/es/components/toggle/index.js";
import "@carbon/web-components/es/components/tooltip/definition-tooltip.js";
import "@carbon/web-components/es/components/truncated-text/index.js";
import "@carbon/web-components/es/components/tooltip/tooltip.js";
import "@carbon/web-components/es/components/tooltip/tooltip-content.js";
import "@carbon/web-components/es/components/tree-view/index.js";
import "@carbon/web-components/es/components/ui-shell/header.js";
import "@carbon/web-components/es/components/ui-shell/header-global-action.js";
import "@carbon/web-components/es/components/ui-shell/header-menu.js";
import "@carbon/web-components/es/components/ui-shell/header-menu-button.js";
import "@carbon/web-components/es/components/ui-shell/header-menu-item.js";
import "@carbon/web-components/es/components/ui-shell/header-name.js";
import "@carbon/web-components/es/components/ui-shell/header-nav.js";
import "@carbon/web-components/es/components/ui-shell/header-nav-item.js";
import "@carbon/web-components/es/components/ui-shell/header-side-nav-items.js";
import "@carbon/web-components/es/components/ui-shell/header-panel.js";
import "@carbon/web-components/es/components/ui-shell/side-nav.js";
import "@carbon/web-components/es/components/ui-shell/side-nav-divider.js";
import "@carbon/web-components/es/components/ui-shell/side-nav-items.js";
import "@carbon/web-components/es/components/ui-shell/side-nav-link.js";
import "@carbon/web-components/es/components/ui-shell/side-nav-menu.js";
import "@carbon/web-components/es/components/ui-shell/side-nav-menu-item.js";
import "@carbon/web-components/es/components/ui-shell/switcher.js";
import "@carbon/web-components/es/components/ui-shell/switcher-item.js";
import "@carbon/web-components/es/components/ui-shell/switcher-divider.js";
import "@carbon/web-components/es/components/user-avatar/index.js";
import "../node_modules/@carbon-labs/wc-empty-state/es/components/empty-state/empty-state.js";
import "../../_build/default/elements/out/elements/x_diff.mjs";
import "../../_build/default/elements/out/elements/x_editor.mjs";
import "../../_build/default/elements/out/elements/x_canvas.mjs";
import "../../_build/default/elements/out/elements/x_chart.mjs";
import "../../_build/default/elements/out/elements/x_icon.mjs";
import "../../_build/default/elements/out/elements/x_controlled.mjs";
import "../../_build/default/elements/out/elements/x_lazy.mjs";
import "../../_build/default/elements/out/elements/x_paged.mjs";
import "../../_build/default/elements/out/elements/x_preview.mjs";
import "../../_build/default/elements/out/elements/x_terminal.mjs";
import "../../_build/default/elements/out/elements/x_files.mjs";
import "../../_build/default/elements/out/elements/x_naming.mjs";
import "../../_build/default/elements/out/elements/x_split.mjs";
import "../../_build/default/elements/out/elements/x_review.mjs";
import "../../_build/default/elements/out/elements/collab_people.mjs";
import "../../_build/default/elements/out/elements/collab_watchers.mjs";
import "../../_build/default/elements/out/elements/collab_comments.mjs";

// A tree node's label keeps the pane's inset at its end too (Carbon's xs leaves have none), so a deep label that wraps
// stays 16 px off its column's edge; and a folder's label, hovered or picked, spans the row like a file's (Carbon gives
// only the React tree's parents an auto width, so the web component's run short by their depth) (DESIGN.md §4)
customElements
  .get("cds-tree-node")
  .elementStyles.push(css`.cds--tree-node__label { padding-inline-end: var(--cds-spacing-05, 1rem) !important; inline-size: auto !important; }`);

// The table toolbar's search widens over Carbon's moderate-01 (150 ms), not the 175 ms its stylesheet still says
customElements
  .get("cds-table-toolbar-search")
  .elementStyles.push(css`:host(cds-table-toolbar-search) { transition: flex 150ms cubic-bezier(0.5, 0, 0.1, 1); }`);

// The patches below hook Lit's update and updated, which run on every render: a custom element's connectedCallback is
// read once, when the element is defined, so a patch of it would never run.

// A content switcher is the tablist its items' tabs belong to (Carbon gives the items' buttons role=tab, the host none)
const switcher = customElements.get("cds-content-switcher").prototype;
const switcherUpdate = switcher.update;
switcher.update = function (changed) {
  if (!this.hasAttribute("role")) this.setAttribute("role", "tablist");
  switcherUpdate.call(this, changed);
};

// A button's toggle state belongs on the button inside its shadow root, where a screen reader meets it: the host's
// data-aria-pressed and data-aria-expanded become that button's aria-pressed and aria-expanded (on the host, which has
// no role, an aria-* state is invalid)
const forwarded = [
  ["data-aria-pressed", "aria-pressed"],
  ["data-aria-expanded", "aria-expanded"],
];
const forward = (host) => {
  const inner = host.shadowRoot?.querySelector("button, a");
  if (!inner) return;
  for (const [from, to] of forwarded) {
    const value = host.getAttribute(from);
    if (value !== null && inner.getAttribute(to) !== value) inner.setAttribute(to, value);
  }
};
const button = customElements.get("cds-button").prototype;
const buttonUpdate = button.update;
button.update = function (changed) {
  buttonUpdate.call(this, changed);
  if (this.toggleWatcher === undefined) {
    this.toggleWatcher = new MutationObserver(() => forward(this));
    this.toggleWatcher.observe(this, { attributes: true, attributeFilter: forwarded.map(([from]) => from) });
  }
  forward(this);
};

// An actionable notification's close button takes its name from close-button-label (Carbon names it by the host's
// aria-label, which would give the whole alert dialog that name too)
const notification = customElements.get("cds-actionable-notification").prototype;
const notificationUpdated = notification.updated;
notification.updated = function (changed) {
  notificationUpdated.call(this, changed);
  const label = this.getAttribute("close-button-label") ?? "Close";
  const close = this.shadowRoot?.querySelector("[class$='notification__close-button']");
  if (close && close.getAttribute("aria-label") !== label) {
    close.setAttribute("aria-label", label);
    close.setAttribute("title", label);
  }
};

// A radio table's row draws its radio unchecked whatever the row's selected says (2.66): the row checks it, names its
// group and labels it by the row's selection label; a row drawn after its table set radio (2.66 tells only the rows
// it had) takes the table's radio before it renders
const tableRow = customElements.get("cds-table-row").prototype;
const tableRowWillUpdate = tableRow.willUpdate;
tableRow.willUpdate = function (changed) {
  tableRowWillUpdate?.call(this, changed);
  const table = this.closest("cds-table");
  if (table && this.radio !== table.radio) this.radio = table.radio;
};
const tableRowUpdated = tableRow.updated;
tableRow.updated = function (changed) {
  tableRowUpdated?.call(this, changed);
  const radio = this.shadowRoot?.querySelector("cds-radio-button[data-table]");
  if (radio) {
    radio.checked = !!this.selected;
    radio.name = this.selectionName ?? "";
    radio.labelText = this.selectionLabel ?? "";
    radio.hideLabel = true;
  }
};

// An empty state's title is a property only: reflected (Carbon Labs reflects it), it would be the host's native tooltip
// (C-COMP-4), so a title attribute sets the property instead; its illustration follows the theme the shell set
const emptyState = customElements.get("clabs-empty-state");
// the tearsheet's header reflects its title the same way
for (const reflecting of [emptyState, customElements.get("cds-tearsheet-header-content")].filter(Boolean))
  reflecting.prototype.setAttribute = function (name, value) {
    if (name !== "title") HTMLElement.prototype.setAttribute.call(this, name, value);
    else if (this.title !== value) this.title = value;
  };
const emptyWillUpdate = emptyState.prototype.willUpdate;
emptyState.prototype.willUpdate = function (changed) {
  emptyWillUpdate?.call(this, changed);
  this.illustrationTheme = document.documentElement.dataset.theme === "g10" ? "light" : "dark";
};

// An inline loading's spinner and status icon are decoration: the words beside them say what it waits for, so its
// SVGs are hidden from assistive technology (Carbon leaves them unnamed, which reads as an unlabelled graphic)
const inlineLoading = customElements.get("cds-inline-loading").prototype;
const inlineLoadingUpdated = inlineLoading.updated;
inlineLoading.updated = function (changed) {
  inlineLoadingUpdated?.call(this, changed);
  for (const icon of this.shadowRoot?.querySelectorAll("svg") ?? []) if (icon.getAttribute("aria-hidden") !== "true") icon.setAttribute("aria-hidden", "true");
};

// The shell's program may draw before this module runs: the elements it already made render once more, patched
for (const element of document.querySelectorAll("cds-content-switcher, cds-button, cds-icon-button, cds-header-global-action, cds-actionable-notification, cds-table-row, cds-inline-loading")) element.requestUpdate?.();
// an empty state that holds its title as the native attribute (drawn before its definition) gives it to the property
const untitled = (element) => {
  const title = element.getAttribute("title");
  if (title === null) return;
  HTMLElement.prototype.removeAttribute.call(element, "title");
  element.title = title;
};
for (const element of document.querySelectorAll("clabs-empty-state")) {
  untitled(element);
  element.requestUpdate?.();
}
new MutationObserver((records) => {
  for (const record of records) {
    if (record.target.localName === "clabs-empty-state") untitled(record.target);
    for (const added of record.addedNodes)
      if (added.nodeType === Node.ELEMENT_NODE) for (const element of [added, ...added.querySelectorAll("clabs-empty-state")]) if (element.localName === "clabs-empty-state") untitled(element);
  }
}).observe(document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ["title"] });
