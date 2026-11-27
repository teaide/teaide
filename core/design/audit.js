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
      if (value !== null && value !== 0) spacing.push({ where: where(element), property, value: Math.abs(value) });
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
    states: {
      loading: count("[aria-busy=true], [role=progressbar], .cds--skeleton, [class*=skeleton], cds-loading, cds-inline-loading, .cds--loading"),
      errors: count("[role=alert], cds-inline-notification[kind=error], .cds--inline-notification--error, [aria-invalid=true]") + said(/^(error|failed|something went wrong|could not)/i),
      empty: count(".cds--empty-state, clabs-empty-state, [class*=empty-state], [class*=empty]") + said(/^(no |nothing|empty|none yet)/i),
      emptied,
    },
  };
})()
