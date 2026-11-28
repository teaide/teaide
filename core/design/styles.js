(() => {
  const limit = 1500;
  const properties = [
    "color",
    "background-color",
    "font-size",
    "font-weight",
    "line-height",
    "padding-top",
    "padding-right",
    "padding-bottom",
    "padding-left",
    "margin-top",
    "margin-right",
    "margin-bottom",
    "margin-left",
    "border-top-width",
    "border-bottom-width",
    "border-left-width",
    "border-right-width",
    "border-color",
    "gap",
    "display",
    "opacity",
    "text-align",
  ];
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
  const key = (element) => {
    const parts = [];
    for (let node = element; node && node.nodeType === 1 && node !== document.documentElement; node = node.parentElement) {
      let index = 1;
      for (let sibling = node.previousElementSibling; sibling; sibling = sibling.previousElementSibling) if (sibling.localName === node.localName) index++;
      parts.unshift(`${node.localName}:${index}`);
    }
    return parts.join("/");
  };
  const elements = [];
  const walk = (root) => {
    for (const element of root.querySelectorAll("*")) {
      if (elements.length >= limit) return;
      const box = element.getBoundingClientRect();
      if (box.width === 0 || box.height === 0) continue;
      const style = getComputedStyle(element);
      if (style.display === "none" || style.visibility === "hidden") continue;
      const own = [...element.childNodes].filter((node) => node.nodeType === 3).map((node) => node.textContent).join(" ").replace(/\s+/g, " ").trim();
      elements.push({
        key: key(element),
        where: where(element),
        text: own.slice(0, 60),
        box: { x: Math.round(box.x * 10) / 10, y: Math.round((box.y + scrollY) * 10) / 10, width: Math.round(box.width * 10) / 10, height: Math.round(box.height * 10) / 10 },
        styles: Object.fromEntries(properties.map((property) => [property, style.getPropertyValue(property)])),
      });
    }
  };
  walk(document);
  return { elements };
})()
