(async () => {
  const quiet = () =>
    new Promise((settled) => {
      let timer = setTimeout(done, 600);
      const deadline = setTimeout(done, 8000);
      const watcher = new MutationObserver(() => {
        clearTimeout(timer);
        timer = setTimeout(done, 600);
      });
      watcher.observe(document, { subtree: true, childList: true, attributes: true, characterData: true });
      function done() {
        watcher.disconnect();
        clearTimeout(timer);
        clearTimeout(deadline);
        settled();
      }
    });
  await quiet();
  if (document.fonts && document.fonts.ready) await Promise.race([document.fonts.ready, new Promise((r) => setTimeout(r, 2000))]);
  const limit = 1500;
  const where = (element) => {
    const parts = [];
    for (let node = element; node && node.nodeType === 1 && parts.length < 3; node = node.parentElement) {
      let part = node.localName;
      if (node.id) {
        parts.unshift(`${part}#${node.id}`);
        break;
      }
      const named = [...node.classList].find((name) => !/^(cds--|is-|has-)/.test(name)) ?? node.classList[0];
      if (named) part += `.${named}`;
      parts.unshift(part);
    }
    return parts.join(" > ");
  };
  const shown = (element) => {
    const box = element.getBoundingClientRect();
    if (box.width === 0 || box.height === 0) return false;
    const style = getComputedStyle(element);
    return style.visibility !== "hidden" && style.display !== "none" && Number(style.opacity) > 0;
  };
  const px = (element, property) => {
    try {
      const value = element.computedStyleMap().get(property);
      return value && value.unit === "px" ? value.value : null;
    } catch {
      return null;
    }
  };
  const backgrounds = (element) => {
    const layers = [];
    for (let node = element; node && node.nodeType === 1; node = node.parentElement) {
      const style = getComputedStyle(node);
      if (style.backgroundImage && style.backgroundImage !== "none") layers.push("image");
      layers.push(style.backgroundColor);
      if (/^rgb\(/.test(style.backgroundColor)) break;
    }
    return layers;
  };
  const unscaled = [
    { selector: ".cm-editor .cm-line, .cm-editor .cm-gutterElement", properties: ["padding-left", "padding-right"] },
    { selector: "cds-table-cell, cds-table-header-cell, .cds--data-table td, .cds--data-table th", properties: ["padding-top", "padding-bottom"] },
  ];
  const scaled = (element, property) => !unscaled.some((entry) => entry.properties.includes(property) && element.matches(entry.selector));
  const elements = [...document.querySelectorAll("body *")].filter((element) => !["script", "style", "noscript", "template", "svg", "path"].includes(element.localName)).slice(0, limit * 4);
  const visible = elements.filter(shown).slice(0, limit);
  const texts = [];
  const spacing = [];
  const overflows = [];
  const targets = [];
  for (const element of visible) {
    const style = getComputedStyle(element);
    const own = [...element.childNodes].filter((node) => node.nodeType === 3).map((node) => node.textContent.trim()).join(" ").trim();
    if (own.length > 0)
      texts.push({
        where: where(element),
        text: own.slice(0, 60),
        chars: own.length,
        size: parseFloat(style.fontSize),
        weight: Number(style.fontWeight) || 400,
        line: parseFloat(style.lineHeight) || 0,
        color: style.color,
        backgrounds: backgrounds(element),
        heading: /^h[1-6]$/.test(element.localName) || element.getAttribute("role") === "heading",
      });
    for (const property of ["margin-top", "margin-right", "margin-bottom", "margin-left", "padding-top", "padding-right", "padding-bottom", "padding-left", "row-gap", "column-gap"]) {
      const value = px(element, property);
      if (value !== null && value !== 0 && scaled(element, property)) spacing.push({ where: where(element), property, value: Math.abs(value) });
    }
    const clips = ["hidden", "clip"].includes(style.overflowX) || ["hidden", "clip"].includes(style.overflow);
    if (clips && element.scrollWidth > element.clientWidth + 1 && element.clientWidth > 0)
      overflows.push({
        where: where(element),
        kind: style.textOverflow === "ellipsis" ? "ellipsis" : "clipped",
        scroll: element.scrollWidth,
        client: element.clientWidth,
        titled: !!element.closest("[title], [aria-label]"),
      });
    if (element.matches("a[href], button, input:not([type=hidden]), select, textarea, [role=button], [role=link], [role=tab], [role=checkbox], [tabindex]:not([tabindex='-1'])")) {
      const box = element.getBoundingClientRect();
      targets.push({ where: where(element), width: box.width, height: box.height });
    }
  }
  const parentOf = (element) => element.assignedSlot ?? element.parentElement ?? element.getRootNode().host ?? null;
  const transparent = (colour) => !colour || /rgba\(0, 0, 0, 0\)|transparent/.test(colour);
  const ground = (element) => {
    for (let at = element; at; at = parentOf(at)) {
      const colour = getComputedStyle(at).backgroundColor;
      if (!transparent(colour)) return colour;
    }
    return "none";
  };
  const plain = "td, th, tr, li, button, a, label, input, select, textarea, summary, [role=button], [role=tab], [role=row], [role=cell], [role=gridcell], [role=columnheader], [role=option], [role=menuitem], code, pre, kbd";
  const regionOf = (element) => {
    for (let at = parentOf(element); at; at = parentOf(at)) {
      if (at === document.body || at === document.documentElement) return document.body;
      if (at.nodeType !== 1 || at.matches(plain)) continue;
      const box = at.getBoundingClientRect();
      if (box.width < 160 || box.height < 40) continue;
      const style = getComputedStyle(at);
      const painted = !transparent(style.backgroundColor) && style.backgroundColor !== ground(parentOf(at));
      const framed = ["Left", "Right"].every((side) => parseFloat(style[`border${side}Width`]) > 0 && !transparent(style[`border${side}Color`]));
      const scrolls = /auto|scroll/.test(style.overflowY) && at.scrollHeight > at.clientHeight + 1;
      if (painted || framed || scrolls || at.matches("[role=region], [role=dialog], dialog, main, aside, .cds--tile, .wb-view, .wb-document")) return at;
    }
    return document.body;
  };
  const lines = [];
  const walk = (root) => {
    for (const node of root.childNodes) {
      if (node.nodeType === 3) {
        if (!node.textContent.trim()) continue;
        const owner = node.parentElement ?? node.getRootNode().host;
        if (!owner || !shown(owner) || owner.closest("svg, script, style, [aria-hidden=true]")) continue;
        const own = owner.getBoundingClientRect();
        if (own.width <= 1 || own.height <= 1) continue;
        const range = document.createRange();
        range.selectNodeContents(node);
        const rects = [...range.getClientRects()].filter((rect) => rect.width > 0.5 && rect.height > 0.5);
        if (rects.length) lines.push({ node, owner, rects });
      } else if (node.nodeType === 1 && !["script", "style", "noscript", "template"].includes(node.localName)) {
        if (node.localName === "slot" && node.assignedNodes().length > 0) continue;
        if (node.shadowRoot) walk(node.shadowRoot);
        walk(node);
      }
    }
  };
  walk(document.body);
  const insets = [];
  for (const line of lines.slice(0, limit)) {
    const region = regionOf(line.owner);
    const edges = region === document.body ? { left: 0, right: innerWidth } : region.getBoundingClientRect();
    let clipped = false;
    for (let at = line.owner; at && at !== region; at = parentOf(at)) {
      if (at.nodeType === 1 && /hidden|clip|auto|scroll/.test(getComputedStyle(at).overflowX)) {
        const box = at.getBoundingClientRect();
        clipped = clipped || line.rects.some((rect) => rect.left < box.left - 1 || rect.right > box.right + 1);
      }
    }
    if (clipped) continue;
    const left = Math.min(...line.rects.map((rect) => rect.left)) - edges.left;
    const right = edges.right - Math.max(...line.rects.map((rect) => rect.right));
    if (Math.min(left, right) < 24) insets.push({ where: where(line.owner), text: line.node.textContent.trim().slice(0, 60), left, right, region: region === document.body ? "the page" : where(region) });
  }
  const headings = "h1, h2, h3, h4, h5, h6, [role=heading]";
  const leftOf = (element, edges) => {
    let least = Infinity;
    for (const line of lines) if (element.contains(line.owner) || element === line.owner) for (const rect of line.rects) least = Math.min(least, rect.left);
    for (const control of element.querySelectorAll("button, input, select, textarea, img, svg, [role=button], table")) if (shown(control)) least = Math.min(least, control.getBoundingClientRect().left);
    for (const box of [element, ...element.querySelectorAll("*")].slice(0, 150)) {
      if (!shown(box)) continue;
      const style = getComputedStyle(box);
      const painted = !transparent(style.backgroundColor) && style.backgroundColor !== ground(parentOf(box));
      const edged = parseFloat(style.borderLeftWidth) > 0 && !transparent(style.borderLeftColor);
      const own = box.getBoundingClientRect();
      if ((painted || edged) && !(own.left <= edges.left + 1 && own.right >= edges.right - 1)) least = Math.min(least, own.left);
    }
    return least;
  };
  const edges = [];
  for (const heading of [...document.querySelectorAll(headings)].filter(shown).slice(0, 200)) {
    const region = regionOf(heading);
    const edges = region === document.body ? { left: 0, right: innerWidth } : region.getBoundingClientRect();
    const start = leftOf(heading, edges);
    if (start === Infinity) continue;
    for (let sibling = heading.nextElementSibling; sibling && !sibling.matches(headings) && edges.length < 400; sibling = sibling.nextElementSibling) {
      if (!shown(sibling) || sibling.matches("ul, ol, dl, blockquote, pre, figure, hr")) continue;
      const own = leftOf(sibling, edges);
      if (own !== Infinity && Math.abs(own - start) > 1) edges.push({ where: where(sibling), heading: heading.textContent.trim().slice(0, 60), offset: own - start });
    }
  }
  const labels = "h1, h2, h3, h4, h5, h6, [role=heading], th, [role=columnheader], [role=tab], button, [role=button], cds-table-header-cell, cds-tab, cds-button";
  const breaks = [];
  for (const line of lines) {
    let label = null;
    for (let at = line.owner; at && !label; at = parentOf(at)) if (at.nodeType === 1 && at.matches(labels)) label = at;
    if (!label || breaks.length >= 200 || line.owner.closest("code, kbd, samp, pre, .w-break")) continue;
    const content = line.node.textContent;
    const room = label.getBoundingClientRect().width;
    const tokenWidth = (at) => {
      const end = content.indexOf(" ", at);
      const span = document.createRange();
      span.setStart(line.node, content.lastIndexOf(" ", at) + 1);
      span.setEnd(line.node, end === -1 ? content.length : end);
      return [...span.getClientRects()].reduce((sum, rect) => sum + rect.width, 0);
    };
    for (const match of content.matchAll(/[\p{L}\p{N}]+/gu)) {
      if (tokenWidth(match.index) > room + 1) continue;
      const range = document.createRange();
      range.setStart(line.node, match.index);
      range.setEnd(line.node, match.index + match[0].length);
      const tops = new Set([...range.getClientRects()].filter((rect) => rect.width > 0.5).map((rect) => Math.round(rect.top / 3)));
      if (tops.size > 1) breaks.push({ where: where(label), word: match[0], label: label.textContent.trim().slice(0, 60) });
    }
  }
  const clipped = [];
  const pinned = (element) => {
    for (let at = element; at; at = parentOf(at)) if (at.nodeType === 1 && /sticky|fixed/.test(getComputedStyle(at).position)) return at;
    return null;
  };
  const contains = (outer, inner) => {
    for (let at = inner; at; at = parentOf(at)) if (at === outer) return true;
    return false;
  };
  const scrollerOf = (element) => {
    for (let at = parentOf(element); at; at = parentOf(at))
      if (at.nodeType === 1 && /auto|scroll/.test(getComputedStyle(at).overflowY) && at.scrollHeight > at.clientHeight + 1) return at;
    return null;
  };
  for (const line of lines.slice(0, limit)) {
    if (clipped.length >= 200) break;
    const scroller = scrollerOf(line.node.assignedSlot ?? line.owner);
    const view = scroller?.getBoundingClientRect();
    const stuck = pinned(line.owner);
    if (
      view &&
      !(stuck && stuck !== scroller && contains(scroller, stuck) && getComputedStyle(stuck).position === "sticky") &&
      line.rects.some((rect) => (rect.top < view.top - 1 && rect.top - view.top + scroller.scrollTop >= -1) || rect.bottom > view.bottom + 1)
    )
      continue;
    let cut = null;
    const leading = parseFloat(getComputedStyle(line.owner).lineHeight);
    let shown = line.rects.map((rect) => ({ rect, lead: 1 + Math.max(0, (rect.height - (Number.isNaN(leading) ? rect.height : leading)) / 2) }));
    for (let at = line.node.assignedSlot ?? line.owner; at && !cut; at = parentOf(at)) {
      if (at.nodeType !== 1) continue;
      const style = getComputedStyle(at);
      const clamped = style.webkitLineClamp !== "none" || style.display === "-webkit-box" || (style.flexWrap === "wrap" && style.maxHeight !== "none");
      if (!/hidden|clip/.test(style.overflowY) || (style.textOverflow === "ellipsis" && !clamped)) continue;
      const box = at.getBoundingClientRect();
      if (box.width <= 2 || box.height <= 2) break;
      const past = ({ rect, lead }) => rect.right > box.left + 1 && rect.left < box.right - 1 && (rect.top < box.top - lead || rect.bottom > box.bottom + lead);
      const hidden = ({ rect, lead }) => rect.bottom <= box.top + lead || rect.top >= box.bottom - lead;
      if (shown.some((one) => past(one) && !(clamped && hidden(one)))) cut = at;
      if (clamped) shown = shown.filter((one) => !hidden(one));
    }
    if (cut) {
      clipped.push({ where: where(line.owner), text: line.node.textContent.trim().slice(0, 60), by: where(cut), kind: "cut" });
      continue;
    }
    const rect = line.rects[0];
    const middle = { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 };
    if (middle.x < 0 || middle.y < 0 || middle.x > innerWidth || middle.y > innerHeight) continue;
    const over = document.elementFromPoint(middle.x, middle.y);
    if (!over || contains(line.owner, over) || contains(over, line.owner)) continue;
    const bar = pinned(over);
    const scrolledUnder = !!bar && !!scroller && getComputedStyle(bar).position === "sticky" && contains(scroller, bar);
    const popup = !!over.closest?.("[role=listbox], [role=menu], [role=dialog], [role=tooltip], [role=alert], [role=status], [aria-live], [popover], .cds--popover-content, cds-toast-notification, cds-actionable-notification, .cm-editor");
    const shaped = !!bar && (getComputedStyle(bar).position === "sticky" || (bar.getBoundingClientRect().width >= innerWidth / 2 && bar.getBoundingClientRect().height <= innerHeight / 4));
    if (bar && shaped && !popup && !scrolledUnder && !contains(bar, line.owner)) clipped.push({ where: where(line.owner), text: line.node.textContent.trim().slice(0, 60), by: where(bar), kind: "covered" });
  }
  const gaps = [];
  const inkOf = (item) => {
    let least = Infinity;
    let most = -Infinity;
    const take = (rect) => {
      if (rect.width < 1 || rect.height < 1) return;
      least = Math.min(least, rect.top);
      most = Math.max(most, rect.bottom);
    };
    for (const line of lines) if (contains(item, line.owner)) line.rects.forEach(take);
    for (const mark of item.querySelectorAll("svg, img, input, textarea, select, button")) if (shown(mark)) take(mark.getBoundingClientRect());
    return least === Infinity ? null : { top: least, bottom: most };
  };
  for (const column of [...document.querySelectorAll("body *")].slice(0, limit * 4)) {
    if (gaps.length >= 200) break;
    const style = getComputedStyle(column);
    const stacked = (style.display === "flex" && style.flexDirection === "column") || (style.display === "grid" && style.gridTemplateColumns.split(" ").length === 1);
    if (!stacked || !shown(column)) continue;
    const items = [...column.children].filter((child) => shown(child) && !/absolute|fixed/.test(getComputedStyle(child).position));
    const foot = column.getBoundingClientRect().bottom - parseFloat(style.paddingBottom || "0");
    for (let at = 0; at + 1 < items.length; at++) {
      if ([items[at], items[at + 1]].some((item) => item.matches(".wb-spacer, [class*='spacer'], [data-spacer]"))) continue;
      const below = items[at + 1].getBoundingClientRect();
      if (at + 2 === items.length && Math.abs(below.bottom - foot) <= 1 && !/space-/.test(style.justifyContent)) continue;
      const first = inkOf(items[at]);
      const second = inkOf(items[at + 1]);
      if (first && second && second.top >= first.bottom) gaps.push({ where: where(items[at + 1]), after: where(items[at]), hole: second.top - first.bottom });
    }
  }
  const fields = [];
  for (const field of document.querySelectorAll("input:not([type=hidden]):not([type=checkbox]):not([type=radio]), textarea, [role=searchbox]")) {
    if (!shown(field) || fields.length >= 100) continue;
    const box = field.getBoundingClientRect();
    for (let column = parentOf(field); column && column !== document.body; column = parentOf(column)) {
      if (column.nodeType !== 1) continue;
      const style = getComputedStyle(column);
      if (!((style.display === "flex" && style.flexDirection === "column") || (style.display === "grid" && style.gridTemplateColumns.split(" ").length === 1))) continue;
      const room = column.getBoundingClientRect();
      const past = Math.max(room.left - box.left, box.right - room.right);
      if (past > 1) fields.push({ where: where(field), past, kind: "column" });
      break;
    }
    let wrapper = field.parentNode;
    const iconsIn = (root) => [...root.querySelectorAll("svg"), ...(root.shadowRoot ? root.shadowRoot.querySelectorAll("svg") : [])];
    for (let step = 0; step < 3 && wrapper && !iconsIn(wrapper).some(shown); step++) wrapper = wrapper.parentNode ?? wrapper.host ?? null;
    if (!wrapper) continue;
    for (const icon of iconsIn(wrapper)) {
      if (!shown(icon) || icon.closest("button, [role=button]")) continue;
      const own = icon.getBoundingClientRect();
      if (own.left < box.left - 1 || own.right > box.right + 1 || own.top < box.top - 1 || own.bottom > box.bottom + 1)
        fields.push({ where: where(field), past: Math.max(box.left - own.left, own.right - box.right, box.top - own.top, own.bottom - box.bottom), kind: "icon" });
    }
  }
  const count = (selector) => document.querySelectorAll(selector).length;
  const laid = (element) => !!element.parentElement && shown(element.parentElement) && getComputedStyle(element).display !== "none";
  const emptied = [...document.querySelectorAll("tbody, ul, ol, [role=list], [role=grid]")].filter((list) => laid(list) && list.children.length === 0).map(where);
  const said = (pattern) => visible.filter((element) => pattern.test([...element.childNodes].filter((node) => node.nodeType === 3).map((node) => node.textContent).join(" ").trim())).length;
  return {
    viewport: { width: innerWidth, height: innerHeight },
    page: { width: document.documentElement.scrollWidth, height: document.documentElement.scrollHeight },
    texts,
    spacing,
    overflows,
    targets,
    insets,
    edges,
    breaks,
    clipped,
    gaps,
    fields,
    states: {
      loading: count("[aria-busy=true], [role=progressbar], .cds--skeleton, [class*=skeleton], cds-loading, cds-inline-loading, .cds--loading"),
      errors: count("[role=alert], cds-inline-notification[kind=error], .cds--inline-notification--error, [aria-invalid=true]") + said(/^(error|failed|something went wrong|could not)/i),
      empty: count(".cds--empty-state, clabs-empty-state, [class*=empty-state], [class*=empty]") + said(/^(no |nothing|empty|none yet)/i),
      emptied,
    },
  };
})()
