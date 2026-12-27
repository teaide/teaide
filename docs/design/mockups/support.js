class DCLogic { constructor(props) { this.props = props; this.state = {}; } setState(patch) { Object.assign(this.state, patch); window.__dcRender(); } }
window.DCLogic = DCLogic;
document.addEventListener("DOMContentLoaded", () => {
  const fonts = document.createElement("link"); fonts.rel = "stylesheet"; fonts.href = "fonts.css"; document.head.append(fonts);
  const host = document.querySelector("x-dc");
  const helmet = host.querySelector("helmet");
  if (helmet) { for (const child of [...helmet.childNodes]) if (child.nodeName !== "LINK") document.head.append(child); helmet.remove(); }
  const template = document.createElement("template");
  template.innerHTML = host.innerHTML;
  const code = document.querySelector('script[type="text/x-dc"]').textContent;
  const Component = new Function("DCLogic", code + "\nreturn Component;")(DCLogic);
  const component = new Component({});
  const pick = (expr, scope) => expr.trim().split(".").reduce((value, key) => (value == null ? value : value[key]), scope);
  const fill = (text, scope) => text.replace(/\{\{([^}]+)\}\}/g, (_, expr) => { const v = pick(expr, scope); return v == null ? "" : String(v); });
  const hear = (made, type, fn) => {
    if (!made.__heard) made.__heard = {};
    if (!(type in made.__heard)) made.addEventListener(type, (event) => made.__heard[type]?.(event));
    made.__heard[type] = fn;
  };
  const patch = (parent, next) => {
    next.forEach((made, at) => {
      const live = parent.childNodes[at];
      if (!live) return parent.append(made);
      if (live.nodeName !== made.nodeName) return live.replaceWith(made);
      if (made.nodeType === 3) { if (live.data !== made.data) live.data = made.data; return; }
      for (const { name } of [...live.attributes]) if (!made.hasAttribute(name)) live.removeAttribute(name);
      for (const { name, value } of made.attributes) if (live.getAttribute(name) !== value) live.setAttribute(name, value);
      for (const type in live.__heard) if (!made.__heard?.[type]) live.__heard[type] = null;
      for (const type in made.__heard) hear(live, type, made.__heard[type]);
      patch(live, [...made.childNodes]);
      if ("checked" in live) live.checked = made.hasAttribute("checked");
      if (/^(INPUT|TEXTAREA)$/.test(live.nodeName) && live.type !== "file" && live.value !== made.value) live.value = made.value;
    });
    while (parent.childNodes.length > next.length) parent.lastChild.remove();
  };
  const build = (node, scope) => {
    if (node.nodeType === 3) return [document.createTextNode(fill(node.textContent, scope))];
    if (node.nodeType !== 1) return [];
    const name = node.nodeName.toLowerCase();
    const kids = (s) => [...node.childNodes].flatMap((child) => build(child, s));
    if (name === "sc-if") return pick(node.getAttribute("value").replace(/[{}]/g, ""), scope) ? kids(scope) : [];
    if (name === "sc-for") { const list = pick(node.getAttribute("list").replace(/[{}]/g, ""), scope) || []; const as = node.getAttribute("as"); return list.flatMap((item) => kids({ ...scope, [as]: item })); }
    const made = node.namespaceURI === "http://www.w3.org/2000/svg"
      ? document.createElementNS(node.namespaceURI, node.localName)
      : document.createElement(name);
    for (const attr of node.attributes) {
      if (/^on/i.test(attr.name)) { const fn = pick(attr.value.replace(/[{}]/g, ""), scope); if (typeof fn === "function") hear(made, attr.name.slice(2).toLowerCase(), fn); continue; }
      made.setAttribute(attr.name, fill(attr.value, scope));
    }
    for (const child of kids(scope)) made.append(child);
    return [made];
  };
  window.__dcRender = () => { const vals = component.renderVals(); patch(host, [...template.content.childNodes].flatMap((n) => build(n, vals))); };
  window.__dc = component;
  window.__dcRender();
});
