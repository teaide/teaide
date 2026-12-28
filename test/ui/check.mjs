// Renders test/ui/src/UiCheck.elm (every Ui primitive) through Dartea's own runtime over a small DOM, and compares each
// section's outline with what Carbon's markup is (docs/design/carbon/). Usage: node check.mjs main.js expected.txt
import fs from "node:fs";
import vm from "node:vm";

const internal = new Set(["childNodes", "parentNode", "attributes", "style", "tagName", "content", "data"]);

class Node {
  constructor() {
    this.childNodes = [];
    this.parentNode = null;
  }
  get firstChild() {
    return this.childNodes[0] ?? null;
  }
  get nextSibling() {
    if (this.parentNode === null) return null;
    const siblings = this.parentNode.childNodes;
    return siblings[siblings.indexOf(this) + 1] ?? null;
  }
  set textContent(text) {
    this.childNodes = [];
    if (text !== "") this.appendChild(new Text(text));
  }
  append(...nodes) {
    for (const node of nodes) this.appendChild(typeof node === "string" ? new Text(node) : node);
  }
  appendChild(node) {
    return this.insertBefore(node, null);
  }
  insertBefore(node, anchor) {
    if (node instanceof Fragment) {
      for (const child of [...node.childNodes]) this.insertBefore(child, anchor);
      return node;
    }
    if (node.parentNode !== null) node.parentNode.removeChild(node);
    node.parentNode = this;
    const at = anchor === null ? this.childNodes.length : this.childNodes.indexOf(anchor);
    this.childNodes.splice(at, 0, node);
    return node;
  }
  removeChild(node) {
    this.childNodes.splice(this.childNodes.indexOf(node), 1);
    node.parentNode = null;
    return node;
  }
  replaceChildren(...nodes) {
    for (const child of [...this.childNodes]) this.removeChild(child);
    this.append(...nodes);
  }
  replaceWith(node) {
    const parent = this.parentNode;
    parent.insertBefore(node, this);
    parent.removeChild(this);
  }
  addEventListener() {}
  removeEventListener() {}
}

class Text extends Node {
  constructor(data) {
    super();
    this.data = data;
  }
  cloneNode() {
    return new Text(this.data);
  }
}

class Fragment extends Node {
  cloneNode(deep) {
    const copy = new Fragment();
    if (deep) for (const child of this.childNodes) copy.appendChild(child.cloneNode(true));
    return copy;
  }
}

class Element extends Node {
  constructor(tag) {
    super();
    this.tagName = tag;
    this.attributes = new Map();
    const styles = new Map();
    this.style = {
      setProperty: (key, value) => styles.set(key, value),
      removeProperty: (key) => styles.delete(key),
      entries: styles,
    };
    if (tag === "template") this.content = new Fragment();
  }
  setAttribute(key, value) {
    this.attributes.set(key, String(value));
  }
  setAttributeNS(_, key, value) {
    this.setAttribute(key, value);
  }
  removeAttribute(key) {
    this.attributes.delete(key);
  }
  removeAttributeNS(_, key) {
    this.removeAttribute(key);
  }
  cloneNode(deep) {
    const copy = new Element(this.tagName);
    for (const [key, value] of this.attributes) copy.attributes.set(key, value);
    for (const [key, value] of this.style.entries) copy.style.setProperty(key, value);
    for (const key of Object.keys(this)) if (!internal.has(key)) copy[key] = this[key];
    if (deep) for (const child of this.childNodes) copy.appendChild(child.cloneNode(true));
    if (this.content) copy.content = this.content.cloneNode(true);
    return copy;
  }
}

const document = {
  createElement: (tag) => new Element(tag),
  createElementNS: (_, tag) => new Element(tag),
  createTextNode: (text) => new Text(text),
  createDocumentFragment: () => new Fragment(),
  title: "",
};

const outline = (node) => {
  if (node instanceof Text) return JSON.stringify(node.data);
  const classes = (node.className ?? "").split(" ").filter((name) => name !== "");
  const facts = [...node.attributes].map(([key, value]) => (value === "" ? key : `${key}=${value}`));
  for (const key of Object.keys(node).sort())
    if (!internal.has(key) && key !== "className" && !key.startsWith("$$")) facts.push(`.${key}=${JSON.stringify(node[key])}`);
  for (const [key, value] of node.style.entries) facts.push(`style:${key}=${value}`);
  const head = node.tagName + classes.map((name) => "." + name).join("") + (facts.length ? `[${facts.join(" ")}]` : "");
  return node.childNodes.length ? `${head}(${node.childNodes.map(outline).join(" ")})` : head;
};

const [program, expectations] = process.argv.slice(2);
const host = new Element("body");
const context = vm.createContext({
  document,
  performance: { now: () => 0 },
  queueMicrotask,
  setTimeout,
  requestAnimationFrame: () => 0,
  console,
});
vm.runInContext(fs.readFileSync(program, "utf8"), context);
vm.runInContext("globalThis.Dartea.UiCheck.init({ node: host })", Object.assign(context, { host }));

const expected = new Map(
  fs
    .readFileSync(expectations, "utf8")
    .split("\n")
    .filter((line) => line.trim() !== "" && !line.startsWith("#"))
    .map((line) => {
      const at = line.indexOf(" ");
      return [line.slice(0, at), line.slice(at + 1)];
    }),
);
const sections = host.childNodes[0].childNodes;
let failed = 0;
for (const section of sections) {
  const name = section.id ?? section.attributes.get("id");
  const drawn = section.childNodes.map(outline).join(" ");
  if (!expected.has(name)) {
    console.error(`ui: ${name} has no expected outline; it draws\n${name} ${drawn}`);
    failed += 1;
  } else if (expected.get(name) !== drawn) {
    console.error(`ui: ${name} drew\n  ${drawn}\nbut Carbon's markup is\n  ${expected.get(name)}`);
    failed += 1;
  }
  expected.delete(name);
}
for (const name of expected.keys()) {
  console.error(`ui: ${name} is expected but UiCheck.elm draws no such section`);
  failed += 1;
}
process.exit(failed === 0 ? 0 : 1);
