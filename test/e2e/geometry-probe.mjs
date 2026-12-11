// The geometry of one pane, measured in the page (geometry.mjs passes it to page.evaluate): the invariants of
// docs/design/DESIGN.md §4 "Insets" on the text, icons and boxes a person sees, a spinning glyph (a loading
// indicator) at rest, since its turned box is not where it sits.
//   inset    no text closer than the pane's inset to its frame's left or right edge (a frame is the pane, a card in
//            it, a pane of its grid or split, a column of a built-in screen's grid, whose right side is a gutter
//            unless it ends at the pane's), and the first line at least 8 px
//            under the frame's top (a column flows on from what is above it, and a scrolled list has no top); a band
//            (a row's background, an accordion's hairline) that reaches one side edge reaches the other; a tile that
//            fills one column of a grid row (a master-detail) is measured with its row.
//   edge     the blocks of one column of a page share one left edge within 1 px: the title, its text, rows,
//            accordions, tables, notifications, fields and buttons; and a table's header and the cells under it. A
//            band that hangs one inset past the column, its glyph and text on the edge (a row, a ghost button), may be
//            measured by what it holds, a button on the edge by its box; a column behind a guide (a rule on its
//            left, an agent's thread under its row) is a column of its own; a list keeps its bullets (drawn before
//            its items) on the edge and is left out; a block the scroller's fold cuts is measured whole; a column of a
//            grid of several column tracks (the review room's change and its evidence) is a column of its own.
//   words    no word broken across lines in any text (an identifier set as code or a link may break, and so may a
//            word in a token wider than its box), no text wrapping at fewer than 8 characters a line, and no cut
//            label of a heading, header, tab or button without its whole text as a title.
//   rhythm   the gap between a title and what follows it is a step of the spacing scale.
//   clipped  no line of text cut by an ancestor that hides its overflow (an ellipsis is not a cut, nor a line a clamp
//            or a capped wrapping row hides whole, a line out of sight to the side, a glyph box past a tight line
//            height; a line peeking out under a clamp is), or lying under a sticky or fixed bar it does not belong to
//            (a bar: sticky, or fixed, half the window wide and at most a quarter of it tall; a toast, a side panel, a
//            dialog, a palette, a popup over the page or an editor's own gutter is not one).
//   gaps     siblings stacked in one column are a step of the spacing scale apart, and what they show at most its
//            largest step (48 px, and 4 px for the half-leading of line boxes) apart, unless a spacer stands between them
//            or the last one is pinned to the column's foot.
//   fields   an icon that decorates a field (a search's magnifier) lies inside the field's box, and the field inside
//            its column.
//   sideways a pane (a dock above all) is never scrolled sideways, nor a block directly in it, and nothing in it runs
//            past its edges; what scrolls sideways on purpose (an editor, a table, code) does so inside its own box; and
//            no button runs past the box that holds it.
// Each finding names the element and its offsets in CSS pixels from its frame; its box is in marks, for an overlay.
export const probe = ({ pane: selector, inset, top }) => {
  const scale = [0, 2, 4, 8, 12, 16, 24, 32, 40, 48];
  const internals =
    "x-editor, x-terminal, x-diff, .cm-editor, .xterm, .w-patch, svg, x-chart, .cds--chart-holder, iframe, x-canvas, canvas, cds-modal, cds-tooltip-content, cds-popover-content, .cds--popover-content, cds-toggletip-content, cds-overflow-menu-body, cds-menu, [role=tooltip], .w-preview-frame";
  const controls =
    "input:not([type=hidden]), textarea, select, img, video, button, .cds--btn, cds-button, cds-icon-button, cds-content-switcher, cds-dropdown, cds-select, cds-search, cds-text-input, cds-textarea, cds-number-input, cds-combo-box, cds-multi-select, cds-date-picker, cds-overflow-menu, cds-code-snippet, cds-table-toolbar, cds-checkbox, cds-radio-button, cds-toggle, cds-slider, cds-progress-bar, cds-inline-notification, cds-actionable-notification, cds-file-uploader";
  const frames = ".cds--tile, .w-split-pane, section[role=tabpanel], .wb-document-page .ui-grid > .cds--subgrid > .cds--css-grid-column, .place .ui-grid > .cds--subgrid > .cds--css-grid-column";
  const parentOf = (element) => element.assignedSlot ?? element.parentElement ?? element.getRootNode().host ?? null;
  const describe = (element) => {
    const parts = [];
    for (let at = element; at && parts.length < 3; at = parentOf(at)) {
      const named = [...(at.classList ?? [])].find((name) => !/^(cds--(css-grid|stack|layer)|is-|has-)/.test(name));
      parts.unshift(`${at.localName}${at.id ? `#${at.id}` : ""}${named ? `.${named}` : ""}`);
      if (at.id) break;
    }
    return parts.join(" > ");
  };
  const words = (text) => text.replace(/\s+/g, " ").trim().slice(0, 40);
  const panes = [...document.querySelectorAll(selector)].filter((pane) => pane.checkVisibility() && pane.getBoundingClientRect().width > 40);
  const found = { inset: [], edge: [], words: [], rhythm: [], clipped: [], gaps: [], fields: [], sideways: [], marks: [], panes: panes.length, texts: 0 };
  const mark = (kind, box) => {
    if (found.marks.length < 60) found.marks.push({ kind, x: Math.round(box.left), y: Math.round(box.top), width: Math.round(box.width), height: Math.round(box.height) });
  };
  const spinning = [];
  const spun = (root) => {
    for (const element of root.querySelectorAll("*")) {
      if (/rotate/.test(getComputedStyle(element).animationName)) spinning.push([element, element.style.animation]);
      if (element.shadowRoot) spun(element.shadowRoot);
    }
  };
  for (const pane of panes) spun(pane);
  for (const [element] of spinning) element.style.animation = "none";
  for (const pane of panes) {
    const paneBox = pane.getBoundingClientRect();
    const clippedBefore = (element) => {
      for (let at = parentOf(element); at && at !== pane; at = parentOf(at)) if (at.nodeType === 1 && getComputedStyle(at).overflowX !== "visible") return true;
      return false;
    };
    for (const box of [pane, ...pane.children]) {
      if (box.nodeType !== 1 || !box.checkVisibility() || box.matches(`${internals}, .st-face`)) continue;
      const past =
        box === pane && !pane.matches(".st-face")
          ? [...pane.querySelectorAll("*")]
              .filter((element) => {
                const own = element.getBoundingClientRect();
                return (
                  own.width > 0 &&
                  (own.right > paneBox.right + 1 || own.left < paneBox.left - 1) &&
                  !element.closest(internals) &&
                  getComputedStyle(element).position !== "fixed" &&
                  element.checkVisibility() &&
                  !clippedBefore(element)
                );
              })
              .sort((a, b) => b.getBoundingClientRect().width - a.getBoundingClientRect().width)[0]
          : undefined;
      if (box.scrollLeft !== 0 || past) {
        mark("sideways", (past ?? box).getBoundingClientRect());
        found.sideways.push(
          box.scrollLeft !== 0
            ? `${describe(box)} is scrolled ${Math.round(box.scrollLeft)} px sideways`
            : `${describe(past)} runs ${Math.round(Math.max(past.getBoundingClientRect().right - paneBox.right, paneBox.left - past.getBoundingClientRect().left))} px past the ${describe(pane)}'s edge`,
        );
      }
    }
    const within = (element, stop) => {
      for (let at = element; at; at = parentOf(at)) {
        if (at === stop) return true;
      }
      return false;
    };
    const inside = (element, matching) => {
      for (let at = element; at && at !== pane; at = parentOf(at)) if (at.matches?.(matching)) return at;
      return null;
    };
    const frameOf = (element) => inside(parentOf(element), frames) ?? pane;
    const shown = (element) => element.checkVisibility({ opacityProperty: true, visibilityProperty: true, contentVisibilityAuto: true });
    const clipOf = (element, frame) => {
      let box = { left: -Infinity, right: Infinity, top: -Infinity, bottom: Infinity };
      for (let at = element; at && at !== frame.parentElement; at = parentOf(at)) {
        const style = getComputedStyle(at);
        if (/hidden|clip|auto|scroll/.test(style.overflowX + style.overflowY) || at === pane) {
          const own = at.getBoundingClientRect();
          box = { left: Math.max(box.left, own.left), right: Math.min(box.right, own.right), top: Math.max(box.top, own.top), bottom: Math.min(box.bottom, own.bottom) };
        }
        if (at === frame) break;
      }
      return box;
    };
    const texts = [];
    const icons = [];
    const boxes = [];
    const visit = (root) => {
      for (const node of root.childNodes) {
        if (node.nodeType === 3) {
          if (!node.textContent.trim()) continue;
          const owner = node.parentElement ?? node.getRootNode().host;
          if (!owner || !shown(owner) || inside(owner, internals) || owner.matches(".cds--assistive-text, .cds--visually-hidden")) continue;
          const ownBox = owner.getBoundingClientRect();
          if (ownBox.width <= 1 || ownBox.height <= 1) continue;
          const range = document.createRange();
          range.selectNodeContents(node);
          const rects = [...range.getClientRects()].filter((rect) => rect.width > 0.5 && rect.height > 0.5);
          if (rects.length) texts.push({ node, owner, rects, drawn: node.assignedSlot ?? owner });
          continue;
        }
        if (node.nodeType !== 1) continue;
        if (node.matches(internals)) {
          // Carbon's spinner turns, so its box grows and moves as it turns: an inline loading's glyph stands where its
          // still frame does
          if (node.localName === "svg" && shown(node) && !inside(node, internals.replace("svg, ", ""))) icons.push(node.closest(".cds--inline-loading__animation") ?? node);
          continue;
        }
        if (node.localName === "slot" && node.assignedNodes().length > 0) continue;
        if (node.shadowRoot) visit(node.shadowRoot);
        visit(node);
      }
    };
    visit(pane);
    found.texts += texts.length;
    for (const text of texts) {
      // a line clamp shows its lines and hides the rest behind an ellipsis: a clamped line is not a wrapped one
      const clamp = Number.parseInt(getComputedStyle(text.owner).webkitLineClamp, 10);
      const lines = Math.min(new Set(text.rects.map((rect) => Math.round(rect.top / 3))).size, Number.isNaN(clamp) ? Infinity : clamp);
      const characters = text.node.textContent.replace(/\s+/g, " ").trim().length;
      if (lines > 1 && characters / lines < 8 && !text.owner.closest("code, kbd, samp, pre, .w-break")) {
        mark("words", text.owner.getBoundingClientRect());
        found.words.push(`${describe(text.owner)} "${words(text.node.textContent)}" wraps at ${Math.round(characters / lines)} characters a line (${Math.round(text.owner.getBoundingClientRect().width)} px wide)`);
      }
    }
    for (const button of pane.querySelectorAll("cds-button, cds-icon-button, button, .cds--btn")) {
      if (!shown(button) || inside(button, internals) || button.parentElement?.closest("cds-button, cds-icon-button")) continue;
      let holder = parentOf(button);
      while (holder && holder !== pane && getComputedStyle(holder).display === "contents") holder = parentOf(holder);
      if (!holder || holder.nodeType !== 1) continue;
      const own = button.getBoundingClientRect();
      const room = holder.getBoundingClientRect();
      if (own.width > 0 && (own.right > room.right + 1 || own.left < room.left - 1)) {
        mark("sideways", own);
        found.sideways.push(`${describe(button)} "${words(button.textContent)}" runs ${Math.round(Math.max(own.right - room.right, room.left - own.left))} px past its ${describe(holder)}`);
      }
    }
    const ground = (() => {
      const middle = { x: paneBox.left + paneBox.width / 2, y: paneBox.top + Math.min(paneBox.height / 2, 40) };
      const under = document.elementsFromPoint(middle.x, middle.y).find((element) => !within(element, pane) && !/rgba\(0, 0, 0, 0\)|transparent/.test(getComputedStyle(element).backgroundColor));
      return under ? getComputedStyle(under).backgroundColor : "none";
    })();
    const backgroundOf = (element) => {
      for (let at = element; at; at = parentOf(at)) {
        const colour = getComputedStyle(at).backgroundColor;
        if (colour && !/rgba\(0, 0, 0, 0\)|transparent/.test(colour)) return colour;
        if (at === pane) return ground;
      }
      return ground;
    };
    const everything = [];
    const gather = (root) => {
      for (const element of root.querySelectorAll("*")) {
        everything.push(element);
        if (element.shadowRoot) gather(element.shadowRoot);
      }
    };
    gather(pane);
    for (const element of everything) {
      if (element.matches("slot, style, script") || !shown(element) || inside(element, internals)) continue;
      const style = getComputedStyle(element);
      const painted = !/rgba\(0, 0, 0, 0\)|transparent/.test(style.backgroundColor) && style.backgroundColor !== backgroundOf(parentOf(element));
      const edged = parseFloat(style.borderLeftWidth) > 0 && !/rgba\(0, 0, 0, 0\)|transparent/.test(style.borderLeftColor);
      const lined = (parseFloat(style.borderTopWidth) > 0 && !/rgba\(0, 0, 0, 0\)|transparent/.test(style.borderTopColor)) || (parseFloat(style.borderBottomWidth) > 0 && !/rgba\(0, 0, 0, 0\)|transparent/.test(style.borderBottomColor));
      const field = element.matches(controls);
      if (painted || edged || lined || field) boxes.push({ element, painted, edged, lined, field });
    }
    const off = (value) => !scale.some((step) => Math.abs(value - step) < 0.6);
    const px = (value) => Math.round(value * 10) / 10;

    // inset
    const firstLines = new Map();
    for (const text of texts) {
      const frame = frameOf(text.owner);
      const edges = frame.getBoundingClientRect();
      const clip = clipOf(text.drawn, frame);
      let sideways = false;
      for (let at = text.drawn; at && at !== frame && !sideways; at = parentOf(at)) {
        const style = at.nodeType === 1 ? getComputedStyle(at) : null;
        sideways = !!style && /auto|scroll/.test(style.overflowX) && at.scrollWidth > at.clientWidth + 1;
      }
      const flowing = frame.matches(".place .ui-grid > .cds--subgrid > .cds--css-grid-column");
      const inner = flowing && edges.right < paneBox.right - inset;
      for (const rect of sideways ? [] : text.rects) {
        if (rect.left < clip.left - 1 || rect.right > clip.right + 1) continue;
        const left = rect.left - edges.left;
        const right = edges.right - rect.right;
        if (left < inset - 0.5 || (right < inset - 0.5 && !inner)) {
          mark("inset", rect);
          found.inset.push(`"${words(text.node.textContent)}" in ${describe(text.owner)} is ${px(left)} px from the ${frame === pane ? "pane" : describe(frame)}'s left edge and ${px(right)} px from its right (the inset is ${inset} px)`);
        }
        const first = firstLines.get(frame);
        let scrolled = false;
        for (let at = text.drawn; at && !scrolled; at = at === frame ? null : parentOf(at)) scrolled = at.nodeType === 1 && at.scrollTop > 0;
        if (!flowing && !scrolled && (!first || rect.top < first.rect.top)) firstLines.set(frame, { rect, text });
      }
    }
    for (const [frame, { rect, text }] of firstLines) {
      const edges = frame.getBoundingClientRect();
      const gap = rect.top - edges.top;
      const banded = boxes.some(({ element, painted }) => {
        if (!painted || !within(text.owner, element)) return false;
        const band = element.getBoundingClientRect();
        return band.top <= edges.top + 1 && band.left <= edges.left + 1 && band.right >= edges.right - 1;
      });
      if (gap < top - 0.5 && gap > -rect.height && !banded) {
        mark("inset", rect);
        found.inset.push(`the first line, "${words(text.node.textContent)}" in ${describe(text.owner)}, is ${px(gap)} px under the top of the ${frame === pane ? "pane" : describe(frame)} (at least ${top} px)`);
      }
    }
    for (const { element, painted, lined } of boxes) {
      if (!(painted || lined)) continue;
      const frame = frameOf(element);
      const edges = frame.getBoundingClientRect();
      const own = element.getBoundingClientRect();
      if (own.width < edges.width * 0.6 || own.height > 200 || inside(element, "cds-table, table, .cds--structured-list, .w-table")) continue;
      let right = edges.right;
      for (let at = parentOf(element); at && at !== frame.parentElement; at = parentOf(at))
        if (at.nodeType === 1 && at.clientWidth > 0 && /auto|scroll/.test(getComputedStyle(at).overflowY) && at.offsetWidth - at.clientWidth - at.clientLeft * 2 > 2)
          right = Math.min(right, at.getBoundingClientRect().left + at.clientLeft + at.clientWidth);
      const column = element.closest(".cds--css-grid-column");
      const columnBox = column && frame.contains(column) ? column.getBoundingClientRect() : null;
      const row =
        columnBox && Math.abs(columnBox.left - own.left) <= 1 && Math.abs(columnBox.right - own.right) <= 1
          ? [...column.parentElement.children].map((sibling) => sibling.getBoundingClientRect()).filter((box) => box.width > 0 && box.top < columnBox.bottom && box.bottom > columnBox.top)
          : [own];
      const band = { left: Math.min(...row.map((box) => box.left)), right: Math.max(...row.map((box) => box.right)) };
      const atLeft = band.left <= edges.left + 1;
      const atRight = band.right >= right - 1;
      if (atLeft !== atRight && band.right - band.left < edges.width - 1) {
        mark("inset", own);
        found.inset.push(`${describe(element)} runs from ${px(own.left - edges.left)} px to ${px(edges.right - own.right)} px short of the ${frame === pane ? "pane" : describe(frame)}'s right edge: a band reaches both edges or neither`);
      }
    }

    // edge: the blocks of each column of the page, nested columns flattened
    const flows = ".cds--stack-vertical, .w-keyed";
    const column = (stack) => {
      const style = getComputedStyle(stack);
      return style.display === "grid" || (style.display === "flex" && style.flexDirection === "column");
    };
    const guided = (stack) => {
      const style = getComputedStyle(stack);
      return parseFloat(style.borderLeftWidth) > 0 && !/rgba\(0, 0, 0, 0\)|transparent/.test(style.borderLeftColor);
    };
    const roots = [...pane.querySelectorAll(flows)].filter((stack) => {
      if (!shown(stack) || inside(stack, internals) || !column(stack)) return false;
      const parent = parentOf(stack);
      return (!(parent?.matches?.(flows)) || guided(stack)) && stack.getBoundingClientRect().width >= frameOf(stack).getBoundingClientRect().width * 0.6;
    });
    const blocksOf = (stack) =>
      [...stack.children]
        .filter((child) => shown(child) && child.getBoundingClientRect().height > 0)
        .flatMap((child) => (child.matches(flows) && column(child) ? (guided(child) ? [] : blocksOf(child)) : [child]));
    const startsOf = (block, frame) => {
      const edges = frame.getBoundingClientRect();
      let least = Infinity;
      let hung = Infinity;
      const span = block.getBoundingClientRect();
      const visible = (element, rect) => {
        const clip = clipOf(element, frame);
        const cut = span.top < clip.bottom && span.bottom > clip.top ? span : rect;
        if (rect.right <= clip.left + 1 || rect.left >= clip.right - 1 || cut.bottom <= clip.top || cut.top >= clip.bottom) return null;
        return Math.max(rect.left, clip.left);
      };
      const seen = (element, rect) => {
        const left = visible(element, rect);
        if (left === null) return;
        least = Math.min(least, left);
        hung = Math.min(hung, left);
      };
      for (const text of texts) if (within(text.owner, block)) for (const rect of text.rects) seen(text.drawn, rect);
      for (const icon of icons) if (within(icon, block)) seen(icon, icon.getBoundingClientRect());
      for (const { element, painted, edged, field } of boxes) {
        if (!(painted || edged || field) || !within(element, block) || element.querySelector(frames)) continue;
        const own = element.getBoundingClientRect();
        if (own.left <= edges.left + 1 && (own.right >= edges.right - 1 || painted)) continue;
        if (inside(parentOf(element), "cds-tabs, [role=tablist], cds-content-switcher")) continue;
        const home = frameOf(element).getBoundingClientRect();
        if (own.left <= home.left + 1 && own.right >= home.right - 1) continue;
        if (block.matches("cds-table-header-cell, cds-table-cell, .cds--structured-list-th, .cds--structured-list-td, th, td") && own.width >= block.getBoundingClientRect().width - 1) continue;
        if (own.width < 2 || own.height < 2) continue;
        const scope = element.getRootNode() instanceof ShadowRoot ? element.getRootNode().host : element;
        const inner = Math.min(
          ...texts.filter((text) => within(text.owner, scope)).flatMap((text) => text.rects.map((rect) => rect.left)),
          ...icons.filter((icon) => within(icon, scope)).map((icon) => icon.getBoundingClientRect().left),
          ...boxes.filter((mark) => mark.painted && mark.element !== element && within(mark.element, scope)).map((mark) => mark.element.getBoundingClientRect().left),
        );
        const hangs = (painted || field) && Math.abs(inner - own.left - inset) <= 1 && element.matches(".w-row, button, .cds--btn, cds-button, cds-icon-button, [role=button]");
        const left = visible(element, own);
        if (left === null) continue;
        least = Math.min(least, left);
        if (!hangs) hung = Math.min(hung, left);
      }
      return least === Infinity ? null : { left: least - edges.left, hung: hung - edges.left };
    };
    const leftOf = (block, frame) => startsOf(block, frame)?.left ?? null;
    const tracksOf = (root) => {
      const style = getComputedStyle(root);
      const tracks = style.display === "grid" ? style.gridTemplateColumns.split(" ").filter((track) => track !== "") : [];
      if (tracks.length < 2) return [blocksOf(root)];
      const lefts = [...new Set(blocksOf(root).map((block) => Math.round([...root.children].find((child) => within(block, child))?.getBoundingClientRect().left ?? 0)))];
      return lefts.map((left) => blocksOf(root).filter((block) => Math.abs(([...root.children].find((child) => within(block, child))?.getBoundingClientRect().left ?? 0) - left) <= 1));
    };
    for (const [root, track] of roots.flatMap((root) => tracksOf(root).map((track) => [root, track]))) {
      const frame = frameOf(root);
      const blocks = track
        .filter((block) => !block.matches("ul, ol, dl, blockquote, pre"))
        .map((block) => ({ block, ...(startsOf(block, frame) ?? { left: null, hung: null }) }))
        .filter(({ left }) => left !== null);
      if (blocks.length < 2) continue;
      const near = (value, edge) => Math.abs(value - edge) <= 1;
      const scored = [...new Set(blocks.flatMap(({ left, hung }) => [Math.round(left), Math.round(hung)]))].map((edge) => ({
        edge,
        count: blocks.filter(({ left, hung }) => near(left, edge) || near(hung, edge)).length,
      }));
      const { edge } = scored.sort((a, b) => b.count - a.count || Math.abs(a.edge - inset) - Math.abs(b.edge - inset))[0];
      const reference = blocks.find(({ left, hung }) => near(left, edge) || near(hung, edge));
      const referenceLeft = near(reference.left, edge) ? reference.left : reference.hung;
      for (const { block, left, hung } of blocks) {
        if (near(left, edge) || near(hung, edge)) continue;
        mark("edge", block.getBoundingClientRect());
        found.edge.push(
          `${describe(block)} "${words(block.innerText ?? "")}" starts ${px(left)} px from the ${frame === pane ? "pane" : describe(frame)}'s edge, the column's edge, ${describe(reference.block)} "${words(reference.block.innerText ?? "")}" at ${px(referenceLeft)} px`,
        );
      }
    }
    // edge, within a table: a column's header and its cells start on one edge
    const tables = everything.filter((element) => element.matches("cds-table, .cds--structured-list, table") && shown(element) && !inside(element, internals));
    for (const table of tables) {
      const frame = frameOf(table);
      const rowsOf = (head) =>
        table.matches("cds-table")
          ? [...table.querySelectorAll(head ? "cds-table-header-row" : "cds-table-row")].map((row) => [...row.children].filter((cell) => cell.matches("cds-table-header-cell, cds-table-cell")))
          : table.matches(".cds--structured-list")
            ? [...table.querySelectorAll(head ? ".cds--structured-list-thead .cds--structured-list-row" : ".cds--structured-list-tbody .cds--structured-list-row")].map((row) => [...row.children])
            : [...table.querySelectorAll(head ? "thead tr" : "tbody tr")].map((row) => [...row.cells]);
      const [header] = rowsOf(true).filter((row) => row.some(shown));
      if (!header) continue;
      const body = rowsOf(false).filter((row) => row.length === header.length && row.some(shown)).slice(0, 12);
      header.forEach((head, column) => {
        const start = shown(head) ? leftOf(head, frame) : null;
        if (start === null) return;
        const lefts = body.map((row) => (shown(row[column]) ? leftOf(row[column], frame) : null)).filter((left) => left !== null);
        const worst = lefts.reduce((far, left) => (Math.abs(left - start) > Math.abs(far - start) ? left : far), start);
        if (Math.abs(worst - start) > 1) {
          mark("edge", head.getBoundingClientRect());
          found.edge.push(`${describe(table)} column "${words(head.textContent)}": its header starts ${px(start)} px from the ${frame === pane ? "pane" : describe(frame)}'s edge, a cell under it at ${px(worst)} px`);
        }
      });
    }

    // words
    const labelled = "h1, h2, h3, h4, h5, h6, [role=heading], [class*='cds--type-heading'], [class*='cds--type-productive-heading'], th, cds-table-header-cell, .cds--structured-list-th, cds-tab, [role=tab], cds-content-switcher-item, cds-button, button, .cds--btn";
    const checked = new Set();
    for (const text of texts) {
      const titled = inside(text.owner, labelled) ?? (text.owner.matches(labelled) ? text.owner : null);
      const label = titled ?? text.owner;
      if (text.owner.closest("code, kbd, samp, pre, .w-break, cds-link, a, .cds--link")) continue;
      const content = text.node.textContent;
      const room = label.getBoundingClientRect().width;
      const tokenWidth = (at) => {
        const start = content.lastIndexOf(" ", at) + 1;
        const end = content.indexOf(" ", at) === -1 ? content.length : content.indexOf(" ", at);
        const span = document.createRange();
        span.setStart(text.node, start);
        span.setEnd(text.node, end);
        return [...span.getClientRects()].reduce((sum, rect) => sum + rect.width, 0);
      };
      for (const match of content.matchAll(/[\p{L}\p{N}]+/gu)) {
        if (tokenWidth(match.index) > room + 1) continue;
        const range = document.createRange();
        range.setStart(text.node, match.index);
        range.setEnd(text.node, match.index + match[0].length);
        const tops = new Set([...range.getClientRects()].filter((rect) => rect.width > 0.5).map((rect) => Math.round(rect.top / 3)));
        if (tops.size > 1) {
          mark("words", label.getBoundingClientRect());
          found.words.push(`"${match[0]}" breaks across lines in ${describe(label)} "${words(label.textContent)}" (${px(label.getBoundingClientRect().width)} px wide)`);
        }
      }
      if (!titled || checked.has(label)) continue;
      checked.add(label);
      for (let at = text.owner; at && at !== parentOf(label); at = parentOf(at)) {
        const style = getComputedStyle(at);
        if (style.textOverflow === "ellipsis" && at.scrollWidth > at.clientWidth + 1) {
          const whole = words(at.textContent);
          let titled = false;
          for (let up = at; up && !titled; up = parentOf(up)) titled = (up.getAttribute?.("title") ?? "").includes(whole.slice(0, 20)) || (up.getAttribute?.("aria-label") ?? "").includes(whole.slice(0, 20));
          if (!titled) {
            mark("words", at.getBoundingClientRect());
            found.words.push(`${describe(at)} cuts "${whole}" with an ellipsis and no title`);
          }
        }
      }
    }

    // rhythm: a title, then what follows it, a step of the scale apart
    const titles = "h1, h2, h3, h4, h5, h6, [role=heading], .cds--type-heading-compact-01, .cds--type-heading-compact-02, .cds--type-heading-01, .cds--type-heading-02, .cds--type-heading-03";
    for (const root of roots) {
      const blocks = blocksOf(root);
      for (let at = 0; at + 1 < blocks.length; at++) {
        const block = blocks[at];
        if (!(block.matches(titles) || (block.children.length === 1 && block.firstElementChild.matches(titles)))) continue;
        const gap = blocks[at + 1].getBoundingClientRect().top - block.getBoundingClientRect().bottom;
        if (off(gap)) {
          mark("rhythm", blocks[at + 1].getBoundingClientRect());
          found.rhythm.push(`${describe(blocks[at + 1])} follows the title "${words(block.textContent)}" ${px(gap)} px under it, off the spacing scale`);
        }
      }
    }

    // clipped: no line of text cut by an ancestor that hides its overflow, or covered by a sticky or fixed bar. Text a
    // scroller can scroll back into view, or passing under a bar pinned in the same scroller (a composer), is not cut;
    // text above where the scroller's content starts, or in a sticky block, can never be scrolled to and is
    const pinned = (element) => {
      for (let at = element; at; at = parentOf(at)) if (at.nodeType === 1 && /sticky|fixed/.test(getComputedStyle(at).position)) return at;
      return null;
    };
    const barShaped = (element) => {
      if (getComputedStyle(element).position === "sticky") return true;
      const box = element.getBoundingClientRect();
      return box.width >= innerWidth / 2 && box.height <= innerHeight / 4;
    };
    const scrollersOf = (element) => {
      const found = [];
      for (let at = parentOf(element); at; at = parentOf(at)) {
        if (at.nodeType !== 1) continue;
        const style = getComputedStyle(at);
        const down = /auto|scroll/.test(style.overflowY) && at.scrollHeight > at.clientHeight + 1;
        const across = /auto|scroll/.test(style.overflowX) && at.scrollWidth > at.clientWidth + 1;
        if (down || across) found.push(at);
      }
      return found;
    };
    for (const text of texts) {
      const scrollers = scrollersOf(text.drawn);
      const stuck = pinned(text.drawn);
      const away = (scroller) => {
        const view = scroller.getBoundingClientRect();
        if (stuck && stuck !== scroller && within(stuck, scroller) && getComputedStyle(stuck).position === "sticky") return text.rects.some((rect) => rect.top > view.bottom - 1);
        return text.rects.some(
          (rect) =>
            (rect.top < view.top - 1 && rect.top - view.top + scroller.scrollTop >= -1) ||
            rect.bottom > view.bottom + 1 ||
            (rect.left < view.left - 1 && rect.left - view.left + scroller.scrollLeft >= -1) ||
            rect.right > view.right + 1,
        );
      };
      if (scrollers.some(away)) continue;
      const scroller = scrollers[0] ?? null;
      let cut = null;
      let veiled = false;
      const leading = parseFloat(getComputedStyle(text.drawn).lineHeight);
      let shown = text.rects.map((rect) => ({ rect, lead: 1 + Math.max(0, (rect.height - (Number.isNaN(leading) ? rect.height : leading)) / 2) }));
      for (let at = text.drawn; at && !cut && !veiled; at = parentOf(at)) {
        if (at.nodeType !== 1) continue;
        const style = getComputedStyle(at);
        const clamped = style.webkitLineClamp !== "none" || style.display === "-webkit-box" || (style.flexWrap === "wrap" && style.maxHeight !== "none");
        if (!/hidden|clip/.test(style.overflowY) || (style.textOverflow === "ellipsis" && !clamped)) continue;
        const box = at.getBoundingClientRect();
        veiled = box.width <= 2 || box.height <= 2;
        if (veiled) break;
        const past = ({ rect, lead }) => rect.right > box.left + 1 && rect.left < box.right - 1 && (rect.top < box.top - lead || rect.bottom > box.bottom + lead);
        const hidden = ({ rect, lead }) => rect.bottom <= box.top + lead || rect.top >= box.bottom - lead;
        const line = shown.find((one) => past(one) && !(clamped && hidden(one)));
        if (line) cut = { by: at, line: line.rect };
        if (clamped) shown = shown.filter((one) => !hidden(one));
      }
      if (veiled) continue;
      const rect = text.rects[0];
      if (cut) {
        mark("clipped", cut.line);
        found.clipped.push(`"${words(text.node.textContent)}" in ${describe(text.owner)} is cut by ${describe(cut.by)}, which hides its overflow`);
        continue;
      }
      const middle = { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 };
      if (middle.x < 0 || middle.y < 0 || middle.x > innerWidth || middle.y > innerHeight) continue;
      const over = document.elementFromPoint(middle.x, middle.y);
      if (!over || within(text.owner, over) || within(over, text.owner)) continue;
      const bar = pinned(over);
      const scrolledUnder = !!bar && !!scroller && getComputedStyle(bar).position === "sticky" && within(bar, scroller);
      const popup = !!over.closest?.("[role=listbox], [role=menu], [role=dialog], [role=tooltip], [role=alert], [role=status], [aria-live], [popover], .cds--popover-content, cds-toast-notification, cds-actionable-notification, .cm-editor");
      if (bar && barShaped(bar) && !popup && !scrolledUnder && !within(text.owner, bar) && bar !== pinned(text.owner)) {
        mark("clipped", rect);
        found.clipped.push(`"${words(text.node.textContent)}" in ${describe(text.owner)} lies under ${describe(bar)}, a ${getComputedStyle(bar).position} bar`);
      }
    }

    // gaps: siblings stacked in one column are a step of the scale apart, and what they show (their text, icons, fields
    // and painted boxes; a rule or a guide is not content) at most the scale's largest step apart, so a track or a flex line stretched by its column does not
    // open a hole between them; a spacer between them, or a last one pinned to the column's foot (a composer), is meant
    const largest = scale[scale.length - 1];
    const slack = 4;
    const inkOf = (item) => {
      let least = Infinity;
      let most = -Infinity;
      const take = (rect) => {
        if (rect.width < 1 || rect.height < 1) return;
        least = Math.min(least, rect.top);
        most = Math.max(most, rect.bottom);
      };
      for (const text of texts) if (within(text.owner, item)) text.rects.forEach(take);
      for (const icon of icons) if (within(icon, item)) take(icon.getBoundingClientRect());
      for (const { element, painted, field } of boxes) if ((painted || field) && within(element, item)) take(element.getBoundingClientRect());
      for (const surface of item.querySelectorAll(internals)) if (shown(surface)) take(surface.getBoundingClientRect());
      return least === Infinity ? null : { top: least, bottom: most };
    };
    for (const column of everything) {
      if (!shown(column) || inside(column, internals) || column.getRootNode() !== document) continue;
      const style = getComputedStyle(column);
      const stacked = (style.display === "flex" && style.flexDirection === "column") || (style.display === "grid" && style.gridTemplateColumns.split(" ").length === 1);
      if (!stacked) continue;
      const items = [...column.children].filter((child) => shown(child) && !/absolute|fixed/.test(getComputedStyle(child).position) && child.getBoundingClientRect().height > 0);
      for (let at = 0; at + 1 < items.length; at++) {
        const above = items[at].getBoundingClientRect();
        const below = items[at + 1].getBoundingClientRect();
        if (below.top < above.bottom - 1 || below.left >= above.right || below.right <= above.left) continue;
        const spacer = [items[at], items[at + 1]].some((item) => item.matches(".wb-spacer, [class*='spacer'], [data-spacer]"));
        const foot = column.getBoundingClientRect().bottom - parseFloat(style.paddingBottom || "0");
        const pinnedToFoot = at + 2 === items.length && Math.abs(below.bottom - foot) <= 1 && !/space-/.test(style.justifyContent);
        if (spacer || pinnedToFoot) continue;
        const gap = below.top - above.bottom;
        const first = inkOf(items[at]);
        const second = inkOf(items[at + 1]);
        const hole = first && second ? second.top - first.bottom : gap;
        if (off(gap) || hole > largest + slack) {
          mark("gaps", { left: below.left, top: first ? first.bottom : above.bottom, width: below.width, height: Math.max(hole, gap, 1) });
          found.gaps.push(
            hole > largest + slack
              ? `${px(hole)} px of empty space between ${describe(items[at])} and ${describe(items[at + 1])} in ${describe(column)}, more than the scale's largest step (${largest} px)`
              : `${describe(items[at + 1])} sits ${px(gap)} px under ${describe(items[at])} in ${describe(column)}, off the spacing scale`,
          );
        }
      }
    }

    // fields: an icon that decorates a field (a search's magnifier, an input's glyph) lies inside the field's box
    const fieldsOf = everything.filter((element) => element.matches("input:not([type=hidden]):not([type=checkbox]):not([type=radio]), textarea, [role=searchbox]") && shown(element));
    for (const field of fieldsOf) {
      const box = field.getBoundingClientRect();
      if (box.width < 8 || box.height < 8) continue;
      let column = parentOf(field);
      for (; column && column !== pane; column = parentOf(column)) {
        if (column.nodeType !== 1) continue;
        const style = getComputedStyle(column);
        if ((style.display === "flex" && style.flexDirection === "column") || (style.display === "grid" && style.gridTemplateColumns.split(" ").length === 1)) break;
      }
      if (column && column.nodeType === 1) {
        const room = column.getBoundingClientRect();
        const past = Math.max(room.left - box.left, box.right - room.right);
        if (past > 1) {
          mark("fields", box);
          found.fields.push(`${describe(field)} runs ${px(past)} px past the edge of its column ${describe(column)}`);
        }
      }
      const iconsIn = (root) => [...root.querySelectorAll("svg"), ...(root.shadowRoot ? root.shadowRoot.querySelectorAll("svg") : [])];
      let wrapper = field.parentNode;
      for (let step = 0; step < 3 && wrapper && !iconsIn(wrapper).some(shown); step++) wrapper = wrapper.parentNode ?? wrapper.host ?? null;
      if (!wrapper) continue;
      for (const icon of iconsIn(wrapper)) {
        if (!shown(icon) || inside(icon, "button, cds-button, cds-icon-button, [role=button]")) continue;
        const own = icon.getBoundingClientRect();
        if (own.width === 0) continue;
        if (own.left < box.left - 1 || own.right > box.right + 1 || own.top < box.top - 1 || own.bottom > box.bottom + 1) {
          mark("fields", own);
          found.fields.push(`an icon of ${describe(field)} stands at ${px(own.left - box.left)} px from the field's left edge and ${px(box.right - own.right)} px from its right, outside the field's box`);
        }
      }
    }
  }
  for (const [element, animation] of spinning) element.style.animation = animation;
  for (const key of ["inset", "edge", "words", "rhythm", "clipped", "gaps", "fields"]) found[key] = [...new Set(found[key])];
  return found;
};
