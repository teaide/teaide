// The checkable rules of the Carbon rulebook (docs/design/carbon/) that a DOM measurement decides, run in the page on
// one surface (surfaces.mjs passes `audit` to page.evaluate). Each finding is filed under the rule id it breaks.
// `rules` names each id the sweep files under, with what it measures; `probeRule` files a geometry probe finding
// (geometry-probe.mjs) under its rule. `audit` takes the surface's selector; a dialog's controls stay inside its
// container (in the modal's shadow root), any other surface's inside the surface.
export const rules = {
  "C-SPACE-1": "a computed padding, gap or margin off Carbon's spacing scale",
  "C-SPACE-3": "a measured gap between blocks, or under a title, off the spacing scale",
  "C-SPACE-8": "a control or row whose height is not a Carbon size (24, 32, 40, 48, 64, 80)",
  "C-COMP-1": "a sized Carbon component without an explicit size",
  "C-COMP-2": "controls in one row with different top or bottom edges",
  "C-COMP-4": "a native title tooltip",
  "C-COMP-9": "a focusable target under 24 by 24 px",
  "C-BUTTON-1": "more than one primary button on a surface",
  "C-TABLE-1": "a table whose header and rows differ in column x or row height",
  "C-P-OVERFLOW-1": "text cut where Carbon allows no truncation, or hidden by its container",
  "C-P-OVERFLOW-3": "text cut inside a control or with an ellipsis and no Carbon tooltip",
  "C-GRID-10": "blocks of one column off its left edge",
  "C-GRID-11": "text off the 16 px box inset",
  "C-GRID-21": "anything past its container or the viewport, overlapping, or squeezed instead of stacked",
  "C-COLOR-11": "a focus ring outside its container",
  "C-P-FORM-1": "a field whose label is missing, hidden, not above it, or ends in a colon",
  "C-P-NOTIF-4": "a toast not at the top right",
  "C-P-HEADER-1": "a shell header not 48 px, or a header action not 48 by 48 px",
  "C-AI-GEN-1": "agent-made content without the AI label",
  "C-TYPE-1": "text not set in IBM Plex",
  "C-TYPE-9": "a font weight other than 300, 400 or 600",
  "C-TILE-1": "a tile with a shadow",
  "C-ICON-1": "an icon not square at 16, 20, 24 or 32 px",
  "C-MOTION-2": "a transition or animation duration off Carbon's six",
};

export const probeRule = (kind, finding) =>
  ({
    inset: "C-GRID-11",
    edge: "C-GRID-10",
    words: / with an ellipsis /.test(finding) ? "C-P-OVERFLOW-3" : "C-GRID-21",
    rhythm: "C-SPACE-3",
    gaps: "C-SPACE-3",
    clipped: "C-P-OVERFLOW-1",
    fields: "C-GRID-21",
    sideways: "C-GRID-21",
  })[kind];

export const audit = (selector) => {
  const found = {};
  const file = (rule, finding) => (found[rule] ??= new Set()).add(finding);
  const surface = [...document.querySelectorAll(selector)].find((element) => element.checkVisibility());
  if (!surface) return {};
  const px = (value) => Math.round(value * 10) / 10;
  const shown = (element) => element.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && element.getBoundingClientRect().width > 0 && element.getBoundingClientRect().height > 0;
  const describe = (element) => `${element.localName}${element.id ? "#" + element.id : ""}${[...element.classList].filter((name) => !/^cds--(css-grid|stack|layer)/.test(name)).slice(0, 2).map((name) => "." + name).join("")} "${(element.getAttribute("label-text") ?? element.getAttribute("label") ?? element.textContent ?? "").replace(/\s+/g, " ").trim().slice(0, 30)}"`;
  const internals = "x-editor, x-terminal, x-diff, .cm-editor, .xterm, svg, x-chart, .cds--chart-holder, canvas, iframe, x-canvas, x-drawing, x-tail, .w-preview-frame";
  const modal = surface.closest("cds-modal") ?? (surface.localName === "cds-modal" ? surface : null);
  const container = modal?.shadowRoot?.querySelector(".cds--modal-container") ?? surface;
  const room = container.getBoundingClientRect();
  const everything = [surface, ...surface.querySelectorAll("*")].filter((element) => !element.parentElement?.closest(internals) && !element.matches("svg *") && shown(element)).slice(0, 6000);
  const fields = "cds-text-input, cds-textarea, cds-select, cds-dropdown, cds-combo-box, cds-multi-select, cds-number-input, cds-search";
  const inner = (element) => element.shadowRoot?.querySelector("input:not([type=hidden]), textarea, select, .cds--list-box, [role=combobox], button, a") ?? element;
  const scale = new Set([0, 1, 2, 4, 8, 12, 16, 24, 32, 40, 48, 64, 80, 96, 160]);
  const sizes = [24, 32, 40, 48, 64, 80];

  for (const element of everything) {
    const style = getComputedStyle(element);
    const off = [];
    // Carbon's data table pads a sm or md row's cells 7 px over and 6 px under (16 px less the row's 1 px rule): Carbon's
    // own measure for its own component, not a spacing the shell chose
    const carbonRow = element.matches("cds-table-cell, cds-table-header-cell") ? { top: 7, bottom: 6 } : {};
    for (const side of element.matches("cds-modal-heading, cds-modal-label") ? ["top", "bottom"] : ["top", "right", "bottom", "left"]) {
      const value = Math.abs(parseFloat(style[`padding-${side}`]));
      if (!scale.has(Math.round(value)) && carbonRow[side] !== Math.round(value)) off.push(`padding-${side} ${px(value)}`);
    }
    if (/flex|grid/.test(style.display))
      for (const property of ["row-gap", "column-gap"]) {
        const value = parseFloat(style[property]);
        if (!Number.isNaN(value) && !scale.has(Math.round(value))) off.push(`${property} ${px(value)}`);
      }
    const [left, right] = [parseFloat(style.marginLeft), parseFloat(style.marginRight)];
    for (const [side, value] of [["top", parseFloat(style.marginTop)], ["bottom", parseFloat(style.marginBottom)], ...(Math.abs(left - right) > 0.5 ? [["left", left], ["right", right]] : [])])
      if (Math.abs(value) <= 64 && !scale.has(Math.round(Math.abs(value)))) off.push(`margin-${side} ${px(value)}`);
    if (off.length) file("C-SPACE-1", `${describe(element)}: ${off.join(", ")} px`);

    const durations = [...style.transitionDuration.split(","), ...(style.animationName === "none" ? [] : style.animationDuration.split(","))].map((value) => Math.round(parseFloat(value) * (/ms/.test(value) ? 1 : 1000)));
    const odd = durations.filter((value) => value > 0 && ![70, 110, 150, 240, 400, 700].includes(value));
    if (odd.length) file("C-MOTION-2", `${describe(element)} moves for ${[...new Set(odd)].join(", ")} ms`);

    if (element.getAttribute("title") !== null && element.localName !== "iframe") file("C-COMP-4", `${describe(element)} has a native title "${element.getAttribute("title").slice(0, 40)}"`);

    if (element.matches(".cds--tile, cds-tile, cds-clickable-tile, cds-selectable-tile, cds-expandable-tile") && style.boxShadow !== "none") file("C-TILE-1", `${describe(element)} casts a shadow`);

    const texts = [...element.childNodes].filter((node) => node.nodeType === 3 && node.textContent.trim() !== "");
    if (texts.length && !element.closest(internals)) {
      if (!/^["']?IBM Plex/.test(style.fontFamily.trim())) file("C-TYPE-1", `${describe(element)} is set in ${style.fontFamily.split(",")[0]}`);
      if (![300, 400, 600].includes(Number(style.fontWeight))) file("C-TYPE-9", `${describe(element)} is set at weight ${style.fontWeight}`);
    }

    if (style.textOverflow === "ellipsis" && element.scrollWidth > element.clientWidth + 1) {
      if (element.closest("h1, h2, h3, h4, h5, h6, label, cds-inline-notification, cds-toast-notification, cds-actionable-notification, [slot=invalid-text], [slot=warn-text]")) file("C-P-OVERFLOW-1", `${describe(element)} truncates where Carbon allows no truncation`);
      else if (!element.closest("cds-tooltip, cds-definition-tooltip, cds-truncated-text, cds-toggletip")) file("C-P-OVERFLOW-3", `${describe(element)} cuts its text with an ellipsis and no Carbon tooltip`);
    }
  }

  for (const icon of surface.querySelectorAll("svg")) {
    if (!shown(icon) || icon.parentElement?.closest(internals.replace("svg, ", "")) || icon.parentElement?.closest("svg")) continue;
    const box = icon.getBoundingClientRect();
    if (Math.abs(box.width - box.height) > 0.5 || (box.width < 47.5 && ![16, 20, 24, 32].some((size) => Math.abs(box.width - size) <= 0.5)))
      file("C-ICON-1", `an icon in ${describe(icon.parentElement)} is ${px(box.width)} × ${px(box.height)} px`);
  }

  const sized = "cds-button, cds-icon-button, cds-text-input, cds-select, cds-dropdown, cds-combo-box, cds-multi-select, cds-number-input, cds-search, cds-table, cds-tag, cds-content-switcher, cds-overflow-menu, cds-menu-button, cds-combo-button, cds-copy-button, cds-tree-view, cds-pagination, cds-date-picker-input, cds-ai-label, cds-modal";
  for (const element of surface.querySelectorAll(sized)) if (shown(element) && !element.hasAttribute("size")) file("C-COMP-1", `${describe(element)} has no size`);

  const controls = "cds-button, cds-icon-button, cds-modal-footer-button, cds-text-input, cds-select, cds-dropdown, cds-combo-box, cds-multi-select, cds-number-input, cds-search, cds-date-picker-input, cds-overflow-menu, cds-menu-button, cds-content-switcher, cds-header-global-action, cds-header-menu-button, cds-table-row, cds-table-header-row, button, select, input:not([type=hidden]):not([type=checkbox]):not([type=radio]):not([type=range]):not([type=file])";
  for (const control of surface.querySelectorAll(controls)) {
    if (!shown(control) || control.parentElement?.closest(`cds-button, cds-icon-button, cds-modal-footer-button, ${fields}, cds-overflow-menu, cds-menu-button, ${internals}`)) continue;
    // a date picker's input is a field with its label above it, as the others: its height is its input's
    const box = (control.matches(`${fields}, cds-date-picker-input`) ? inner(control) : control).getBoundingClientRect();
    if (box.height <= 96 && !sizes.some((size) => Math.abs(box.height - size) <= 0.5)) file("C-SPACE-8", `${describe(control)} is ${px(box.height)} px tall`);
  }

  const focusables = "a[href], button, input:not([type=hidden]):not([type=checkbox]):not([type=radio]), select, textarea, [tabindex='0'], cds-button, cds-icon-button, cds-tab, cds-content-switcher-item, cds-toggle, cds-overflow-menu, cds-header-global-action, cds-header-menu-item, cds-menu-item, cds-tree-node";
  for (const target of surface.querySelectorAll(focusables)) {
    if (!shown(target) || target.parentElement?.closest(`cds-button, cds-icon-button, cds-overflow-menu, cds-checkbox, cds-radio-button, cds-toggle, ${fields}, ${internals}`)) continue;
    if (target.localName === "a" && getComputedStyle(target).display === "inline") continue;
    const box = target.getBoundingClientRect();
    if (box.width < 23.5 || box.height < 23.5) file("C-COMP-9", `${describe(target)} is a ${px(box.width)} × ${px(box.height)} px target`);
  }

  const primaries = [...surface.querySelectorAll("cds-button, cds-modal-footer-button")].filter((button) => shown(button) && !button.closest("cds-header") && (button.kind ?? button.getAttribute("kind") ?? "primary") === "primary");
  for (const extra of primaries.slice(1)) file("C-BUTTON-1", `${describe(extra)} is a primary button beside ${describe(primaries[0])}`);

  const tables = [
    ...[...surface.querySelectorAll("cds-table")].map((table) => ({ table, head: table.querySelector("cds-table-header-row"), rows: [...table.querySelectorAll("cds-table-row")], cells: (row) => [...row.children].filter((cell) => /^cds-table-(header-)?cell$/.test(cell.localName)) })),
    ...[...surface.querySelectorAll("table")].map((table) => ({ table, head: table.querySelector("thead tr") ?? table.querySelector("tr:has(th)"), rows: [...table.querySelectorAll("tbody tr")].filter((row) => !row.querySelector("th")), cells: (row) => [...row.children] })),
    ...[...surface.querySelectorAll("cds-structured-list, .cds--structured-list")].map((table) => ({
      table,
      head: table.querySelector("cds-structured-list-header-row, .cds--structured-list-thead .cds--structured-list-row"),
      rows: [...table.querySelectorAll("cds-structured-list-row, .cds--structured-list-tbody .cds--structured-list-row")],
      cells: (row) => [...row.children].filter((cell) => cell.matches("cds-structured-list-cell, cds-structured-list-header-cell, .cds--structured-list-td, .cds--structured-list-th, [class*=structured-list]")),
    })),
  ];
  for (const { table, head, rows, cells } of tables) {
    if (!head || !shown(table) || !shown(head)) continue;
    const heads = cells(head).filter(shown);
    const shownRows = rows.filter(shown).slice(0, 30);
    heads.forEach((cell, at) => {
      const worst = Math.max(0, ...shownRows.map((row) => cells(row).filter(shown)[at]).filter(Boolean).map((under) => Math.abs(under.getBoundingClientRect().left - cell.getBoundingClientRect().left)));
      if (worst > 1) file("C-TABLE-1", `${describe(table)} column "${cell.textContent.trim().slice(0, 20)}": its header and a row under it start ${px(worst)} px apart`);
    });
    const tall = head.getBoundingClientRect().height;
    const other = shownRows.find((row) => Math.abs(row.getBoundingClientRect().height - tall) > 0.5 && !row.querySelector("cds-table-expanded-row"));
    if (other) file("C-TABLE-1", `${describe(table)}: its header row is ${px(tall)} px tall, a row ${px(other.getBoundingClientRect().height)} px`);
  }

  const agentMade = '.wb-view[data-view="agent"] .w-spotlight, .wb-view[data-view="agent"] .w-turn, .wb-view[data-view="agent"] .w-callout, .wb-review-file, #queue cds-modal-body:not(:has(.consent-rights)), #notices [data-toast^="decision:"], .w-thoughts';
  const agentAsked = [...surface.querySelectorAll('#notices [data-toast^="consent:"]')].filter((toast) => /^(Agent |An agent )/.test(toast.querySelector('[slot="title"]')?.textContent.trim() ?? ""));
  for (const content of [...(surface.matches(agentMade) ? [surface] : []), ...surface.querySelectorAll(agentMade), ...agentAsked])
    if (shown(content) && !content.querySelector("cds-ai-label") && !content.closest("[ai-label]")?.querySelector(":scope > cds-ai-label")) file("C-AI-GEN-1", `${describe(content)} is agent-made and carries no AI label`);

  for (const header of [...(surface.matches("cds-header") ? [surface] : []), ...surface.querySelectorAll("cds-header")])
    if (shown(header) && Math.abs(header.getBoundingClientRect().height - 48) > 0.5) file("C-P-HEADER-1", `the shell header is ${px(header.getBoundingClientRect().height)} px tall`);
  for (const action of surface.querySelectorAll("cds-header-global-action, cds-header-menu-button")) {
    const box = action.getBoundingClientRect();
    if (shown(action) && (Math.abs(box.width - 48) > 0.5 || Math.abs(box.height - 48) > 0.5)) file("C-P-HEADER-1", `${describe(action)} is ${px(box.width)} × ${px(box.height)} px`);
  }

  for (const toast of surface.querySelectorAll("cds-toast-notification, #notices > cds-actionable-notification, #notices > cds-inline-notification, :scope > cds-actionable-notification")) {
    if (!shown(toast)) continue;
    const box = toast.getBoundingClientRect();
    if (box.right < innerWidth - 33 || box.top > 48 + 16 + 240) file("C-P-NOTIF-4", `the toast ${describe(toast)} stands at ${px(box.left)}, ${px(box.top)}, ${px(innerWidth - box.right)} px from the right edge`);
  }

  if (document.documentElement.scrollWidth > innerWidth + 1) file("C-GRID-21", `the page scrolls sideways: ${document.documentElement.scrollWidth} px in a ${innerWidth} px window`);
  const clips = (element) => {
    for (let at = element.parentElement; at && at !== document.body; at = at.parentElement) if (getComputedStyle(at).overflowX !== "visible") return true;
    return false;
  };
  const past = everything.filter((element) => {
    const box = element.getBoundingClientRect();
    return (box.right > innerWidth + 1 || box.left < -1) && !clips(element);
  });
  for (const element of past.filter((element) => !past.includes(element.parentElement))) {
    const box = element.getBoundingClientRect();
    file("C-GRID-21", `${describe(element)} reaches ${px(Math.max(box.right - innerWidth, -box.left))} px past the window`);
  }

  const all = [...surface.querySelectorAll(`${fields}, cds-button, cds-icon-button, cds-modal-footer-button`)].filter(shown).filter((element) => !element.parentElement?.closest("cds-button, cds-icon-button, x-editor, x-terminal, .cm-editor"));
  for (const control of all) {
    const field = control.matches(fields);
    const box = inner(control);
    const rect = box.getBoundingClientRect();
    // Carbon's inline dropdown and multiselect (`type="inline"`, a toolbar's choice) are as wide as their value, with
    // their label on their left: neither a field squeezed by its row nor a label off its top
    const inline = control.getAttribute("type") === "inline";
    if (field && !inline && rect.width < 128) file("C-GRID-21", `${describe(control)} is ${px(rect.width)} px wide, under 8 rem: the row should stack`);
    if (!field && box.scrollWidth > box.clientWidth + 1) file("C-P-OVERFLOW-3", `${describe(control)} cuts its label (${box.scrollWidth} px of text in ${box.clientWidth})`);
    if (box.localName === "select" && box.selectedOptions[0]) {
      const style = getComputedStyle(box);
      const canvas = document.createElement("canvas").getContext("2d");
      canvas.font = `${style.fontWeight} ${style.fontSize} ${style.fontFamily}`;
      const text = canvas.measureText(box.selectedOptions[0].textContent.trim()).width;
      const space = box.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
      if (text > space + 1) file("C-P-OVERFLOW-3", `${describe(control)} cuts its value "${box.selectedOptions[0].textContent.trim().slice(0, 30)}" (${px(text)} px in ${px(space)})`);
    }
    const shownLabel = control.shadowRoot?.querySelector(".cds--list-box__label");
    if (shownLabel && shownLabel.scrollWidth > shownLabel.clientWidth + 1) file("C-P-OVERFLOW-3", `${describe(control)} cuts its value "${shownLabel.textContent.trim().slice(0, 30)}"`);
    if (field && !control.matches("cds-search")) {
      const name = (control.getAttribute("label-text") ?? control.getAttribute("label") ?? control.getAttribute("title-text") ?? "").trim();
      const label = [...(control.shadowRoot?.querySelectorAll("label, .cds--label") ?? [])].find((each) => each.textContent.trim() !== "" && shown(each));
      if (name === "" && !control.getAttribute("aria-label")) file("C-P-FORM-1", `${describe(control)} has no label`);
      if (name !== "" && !label && !control.hasAttribute("hide-label")) file("C-P-FORM-1", `${describe(control)} has a label that is not shown`);
      if (/:\s*$/.test(name)) file("C-P-FORM-1", `the label of ${describe(control)} ends in a colon`);
      if (label) {
        const own = label.getBoundingClientRect();
        if (inline) {
          if (own.right > rect.left + 1) file("C-P-FORM-1", `the label of the inline ${describe(control)} runs into its field (its right edge at ${px(own.right)}, the field's left at ${px(rect.left)})`);
        } else if (own.bottom > rect.top + 1) file("C-P-FORM-1", `the label of ${describe(control)} is not above its field (its foot at ${px(own.bottom)}, the field's top at ${px(rect.top)})`);
        else if (Math.abs(own.left - rect.left) > 1) file("C-P-FORM-1", `the label of ${describe(control)} starts ${px(own.left - rect.left)} px off its field's left edge`);
      }
    }
    if (rect.left < room.left - 1 || rect.right > room.right + 1 || rect.top < room.top - 1 || rect.bottom > room.bottom + 1)
      if (getComputedStyle(container).overflowY === "visible" || rect.right > room.right + 1 || rect.left < room.left - 1)
        file("C-GRID-21", `${describe(control)} runs past ${modal ? "the dialog" : describe(container)} (${px(rect.left - room.left)} px from its left, ${px(room.right - rect.right)} px from its right)`);
  }
  const boxes = all.map((control) => ({ control, rect: inner(control).getBoundingClientRect(), host: control.getBoundingClientRect() }));
  for (let at = 0; at < boxes.length; at++)
    for (let next = at + 1; next < boxes.length; next++) {
      const [a, b] = [boxes[at], boxes[next]];
      if (a.control.contains(b.control) || b.control.contains(a.control)) continue;
      const across = Math.min(a.host.right, b.host.right) - Math.max(a.host.left, b.host.left);
      const down = Math.min(a.host.bottom, b.host.bottom) - Math.max(a.host.top, b.host.top);
      if (across > 1 && down > 1) file("C-GRID-21", `${describe(a.control)} and ${describe(b.control)} overlap by ${px(across)} × ${px(down)} px`);
      const shared = Math.min(a.rect.bottom, b.rect.bottom) - Math.max(a.rect.top, b.rect.top);
      const sideBySide = across <= 1 && shared > 0.5 * Math.min(a.rect.height, b.rect.height);
      if (sideBySide && a.control.parentElement === b.control.parentElement && (Math.abs(a.rect.top - b.rect.top) > 1 || Math.abs(a.rect.bottom - b.rect.bottom) > 1))
        file("C-COMP-2", `${describe(a.control)} (${px(a.rect.top)}..${px(a.rect.bottom)}) and ${describe(b.control)} (${px(b.rect.top)}..${px(b.rect.bottom)}) stand in one row with different edges`);
    }

  const deepest = () => {
    let at = document.activeElement;
    while (at?.shadowRoot?.activeElement) at = at.shadowRoot.activeElement;
    return at;
  };
  const focusable = [...surface.querySelectorAll(`${fields}, cds-button, cds-icon-button, cds-modal-footer-button, cds-modal-close-button, cds-content-switcher-item, cds-tab, cds-overflow-menu, a[href], button, input, select, textarea, [tabindex="0"]`)]
    .filter(shown)
    .filter((element) => !element.closest("x-editor, x-terminal, .cm-editor") && !element.parentElement?.closest("cds-button, cds-icon-button"))
    .slice(0, 16);
  if (modal) focusable.unshift(...[...modal.querySelectorAll("cds-modal-close-button")].filter(shown));
  const ringOf = (element) => {
    const style = getComputedStyle(element);
    const rect = element.getBoundingClientRect();
    let grow = 0;
    if (style.outlineStyle !== "none" && parseFloat(style.outlineWidth) > 0) grow = Math.max(grow, parseFloat(style.outlineWidth) + parseFloat(style.outlineOffset));
    for (const shadow of style.boxShadow === "none" ? [] : style.boxShadow.split(/,(?![^(]*\))/)) {
      if (/inset/.test(shadow)) continue;
      const lengths = shadow.replace(/rgba?\([^)]*\)|#[0-9a-f]+/gi, "").trim().split(/\s+/).map(parseFloat).filter((value) => !Number.isNaN(value));
      grow = Math.max(grow, (lengths[3] ?? 0) + Math.max(Math.abs(lengths[0] ?? 0), Math.abs(lengths[1] ?? 0)));
    }
    return { left: rect.left - grow, right: rect.right + grow, top: rect.top - grow, bottom: rect.bottom + grow, grow };
  };
  const holder = (element) => {
    for (let at = element; at; at = at.parentNode ?? at.host) {
      if (at.nodeType !== 1) continue;
      if (at === container) return room;
      const style = getComputedStyle(at);
      if (at !== element && (style.overflowX !== "visible" || style.overflowY !== "visible") && at.scrollHeight <= at.clientHeight + 1 && at.scrollWidth <= at.clientWidth + 1) return at.getBoundingClientRect();
    }
    return room;
  };
  for (const element of focusable) {
    element.focus();
    const focused = deepest();
    if (!focused || focused === document.body || !(element === focused || element.contains(focused) || element.shadowRoot?.contains(focused))) continue;
    const ring = ringOf(focused);
    const edge = holder(focused);
    const beyond = Math.max(edge.left - ring.left, ring.right - edge.right, edge.top - ring.top, ring.bottom - edge.bottom);
    if (ring.grow > 0 && beyond > 0.5) file("C-COLOR-11", `the focus ring of ${describe(element)} runs ${px(beyond)} px past ${edge === room && modal ? "the dialog" : "its container"}`);
  }
  document.activeElement?.blur?.();
  return Object.fromEntries(Object.entries(found).map(([rule, findings]) => [rule, [...findings]]));
};
