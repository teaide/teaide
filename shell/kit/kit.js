import { css } from "lit";
import "@teaide/facades/telemetry.js";
import "@teaide/facades/copy.js";
import "@teaide/facades/drag.js";
import "@teaide/facades/menus.js";
import "@teaide/facades/press.js";
import "@teaide/facades/since.js";
import "@ibm/plex-sans/css/ibm-plex-sans-default.min.css";
import "@ibm/plex-mono/css/ibm-plex-mono-default.min.css";
import "@carbon/charts/styles.min.css";
import "@xterm/xterm/css/xterm.css";
import "./theme.css";
import "@carbon/web-components/es/components/accordion/index.js";
import "@carbon/web-components/es/components/big-number/index.js";
import "@carbon/web-components/es/components/breadcrumb/index.js";
import "@carbon/web-components/es/components/button/index.js";
import "@carbon/web-components/es/components/checkbox/index.js";
import "@carbon/web-components/es/components/code-snippet/index.js";
import "@carbon/web-components/es/components/copy-button/index.js";
import "@carbon/web-components/es/components/combo-box/index.js";
import "@carbon/web-components/es/components/contained-list/index.js";
import "@carbon/web-components/es/components/content-switcher/index.js";
import "@carbon/web-components/es/components/data-table/index.js";
import "@carbon/web-components/es/components/date-picker/index.js";
import "@carbon/web-components/es/components/dropdown/index.js";
import "@carbon/web-components/es/components/form/index.js";
import "@carbon/web-components/es/components/icon-button/index.js";
import "@carbon/web-components/es/components/ai-label/index.js";
import "@carbon/web-components/es/components/icon-indicator/index.js";
import "@carbon/web-components/es/components/inline-loading/index.js";
import "@carbon/web-components/es/components/layer/index.js";
import "@carbon/web-components/es/components/link/index.js";
import "@carbon/web-components/es/components/list/index.js";
import "@carbon/web-components/es/components/menu/index.js";
import "@carbon/web-components/es/components/menu-button/index.js";
import "@carbon/web-components/es/components/modal/index.js";
import "@carbon/web-components/es/components/multi-select/index.js";
import "@carbon/web-components/es/components/notification/index.js";
import "@carbon/web-components/es/components/number-input/index.js";
import "@carbon/web-components/es/components/overflow-menu/index.js";
import "@carbon/web-components/es/components/pagination/index.js";
import "@carbon/web-components/es/components/progress-bar/index.js";
import "@carbon/web-components/es/components/progress-indicator/index.js";
import "@carbon/web-components/es/components/radio-button/index.js";
import "@carbon/web-components/es/components/search/index.js";
import "@carbon/web-components/es/components/select/index.js";
import "@carbon/web-components/es/components/skeleton-text/index.js";
import "@carbon/web-components/es/components/slider/index.js";
import "@carbon/web-components/es/components/structured-list/index.js";
import "@carbon/web-components/es/components/tabs/index.js";
import "@carbon/web-components/es/components/tag/index.js";
import "@carbon/web-components/es/components/text-input/index.js";
import "@carbon/web-components/es/components/textarea/index.js";
import "@carbon/web-components/es/components/tile/index.js";
import "@carbon/web-components/es/components/toggle/index.js";
import "@carbon/web-components/es/components/tooltip/index.js";
import "@carbon/web-components/es/components/tree-view/index.js";
import "@carbon/web-components/es/components/ui-shell/index.js";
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

// The shell's program may draw before this module runs: the elements it already made render once more, patched
for (const element of document.querySelectorAll("cds-content-switcher, cds-button, cds-icon-button, cds-header-global-action, cds-actionable-notification")) element.requestUpdate?.();
