import { Graph, Shape, MiniMap, NodeView } from "@antv/x6";
import dagre from "@dagrejs/dagre";
import { getAttributes, toSVG } from "@carbon/icon-helpers";
import zoomIn from "@carbon/icons/es/zoom--in/16.js";
import zoomOut from "@carbon/icons/es/zoom--out/16.js";
import fitToScreen from "@carbon/icons/es/fit-to-screen/16.js";
import { attach } from "./collab-canvas.js";

Shape.HTML.register({
  shape: "teaide-slot",
  effect: [],
  html: (cell) => {
    const slot = document.createElement("slot");
    slot.name = `node-${cell.id}`;
    return slot;
  },
});

class Outline extends NodeView {
  renderMarkup() {
    return this.renderJSONMarkup({ tagName: "rect", selector: "body" });
  }
  update() {
    super.update({ body: { refWidth: "100%", refHeight: "100%", fill: "var(--cds-border-strong-01)" } });
  }
}

const look = `
  :host { display: block; position: relative; overflow: hidden; background: var(--cds-background); }
  .board { position: absolute; inset: 0; }
  .map { position: absolute; right: var(--cds-spacing-05); bottom: var(--cds-spacing-05); border: 1px solid var(--cds-border-subtle-01); background: var(--cds-layer-01); }
  :host(:not([minimap])) .map { display: none; }
  .controls { position: absolute; left: var(--cds-spacing-05); bottom: var(--cds-spacing-05); display: flex; border: 1px solid var(--cds-border-subtle-01); background: var(--cds-layer-01); }
  .x6-graph-svg-viewport foreignObject > body, foreignObject > div { overflow: visible; }
  .x6-widget-minimap { position: relative; display: table-cell; box-sizing: border-box; overflow: hidden; text-align: center; vertical-align: middle; background: var(--cds-layer-01); user-select: none; }
  .x6-widget-minimap .x6-graph { display: inline-block; cursor: pointer; }
  .x6-widget-minimap .x6-graph > svg { pointer-events: none; shape-rendering: optimizespeed; }
  .x6-widget-minimap-viewport { position: absolute; box-sizing: content-box !important; margin: -1px 0 0 -1px; border: 1px solid var(--cds-border-interactive); cursor: move; }
  .x6-widget-minimap-viewport-zoom { position: absolute; right: 0; bottom: 0; box-sizing: border-box; width: 8px; height: 8px; margin: 0 -4px -4px 0; background: var(--cds-border-interactive); cursor: nwse-resize; }
`;

const readable = 0.8;

const margins = (host) => ({ top: 48, left: 48, right: 48, bottom: host.hasAttribute("minimap") ? 48 + 128 + 16 : 48 });

const fit = (canvas) => {
  const { graph, board } = canvas;
  if (!canvas.following || graph.getNodes().length === 0 || board.clientWidth === 0 || board.clientHeight === 0) return;
  const box = graph.getContentBBox();
  const padding = margins(canvas.host);
  const scale = Math.min((board.clientWidth - padding.left - padding.right) / box.width, (board.clientHeight - padding.top - padding.bottom) / box.height, 1);
  if (scale >= readable) graph.zoomToFit({ padding, maxScale: 1 });
  else {
    graph.zoomTo(1);
    graph.translate(48 - box.x, 48 - box.y);
  }
};

export const create = (host) => {
  const root = host.attachShadow({ mode: "open" });
  const style = document.createElement("style");
  style.textContent = look;
  const board = document.createElement("div");
  board.className = "board";
  const map = document.createElement("div");
  map.className = "map";
  const controls = document.createElement("div");
  controls.className = "controls";
  controls.setAttribute("role", "toolbar");
  controls.setAttribute("aria-label", "Canvas zoom");
  root.append(style, board, map, controls);
  const token = (name) => getComputedStyle(host).getPropertyValue(name).trim();
  const graph = new Graph({
    container: board,
    width: Math.max(1, host.clientWidth),
    height: Math.max(1, host.clientHeight),
    grid: { visible: true, type: "dot", size: 32 },
    panning: { enabled: true, eventTypes: ["leftMouseDown", "mouseWheel"] },
    mousewheel: { enabled: true, modifiers: ["ctrl", "meta"], factor: 1.08, minScale: 0.1, maxScale: 3 },
    interacting: { nodeMovable: false, edgeMovable: false },
  });
  if (host.hasAttribute("minimap"))
    graph.use(
      new MiniMap({
        container: map,
        width: 192,
        height: 128,
        padding: 8,
        graphOptions: { createCellView: (cell) => (cell.isNode() ? Outline : null) },
      }),
    );
  const canvas = { graph, token, board, host, sizes: new Map(), following: true };
  canvas.measured = new Map();
  canvas.scene = { nodes: [], edges: [] };
  canvas.content = new ResizeObserver(() => settle(canvas));
  let width = host.clientWidth;
  new ResizeObserver(() => {
    const appeared = width === 0 && host.clientWidth > 0;
    width = host.clientWidth;
    graph.resize(Math.max(1, host.clientWidth), Math.max(1, host.clientHeight));
    if (appeared && canvas.scene.nodes.length > 0) render(canvas);
    else fit(canvas);
  }).observe(host);
  for (const [label, glyph, act] of [
    ["Zoom in", zoomIn, () => graph.zoom(0.1, { maxScale: 3 })],
    ["Zoom out", zoomOut, () => graph.zoom(-0.1, { minScale: 0.1 })],
    ["Fit to screen", fitToScreen, () => graph.zoomToFit({ padding: margins(host), maxScale: 1 })],
  ]) {
    const button = document.createElement("cds-button");
    button.setAttribute("kind", "ghost");
    button.setAttribute("size", "sm");
    button.setAttribute("tooltip-text", label);
    button.setAttribute("tooltip-position", "top");
    button.append(toSVG({ ...glyph, attrs: { ...getAttributes(glyph.attrs), slot: "icon" } }));
    button.addEventListener("click", () => {
      canvas.following = false;
      act();
    });
    controls.append(button);
  }
  host.addEventListener(
    "wheel",
    (event) => {
      if (event.ctrlKey || event.metaKey) return;
      const room = (element) => {
        const style = getComputedStyle(element);
        const down = event.deltaY > 0 ? element.scrollHeight - element.clientHeight - element.scrollTop > 1 : element.scrollTop > 0;
        const right = event.deltaX > 0 ? element.scrollWidth - element.clientWidth - element.scrollLeft > 1 : element.scrollLeft > 0;
        return (event.deltaY !== 0 && /auto|scroll/.test(style.overflowY) && down) || (event.deltaX !== 0 && /auto|scroll/.test(style.overflowX) && right);
      };
      const inside = event.composedPath();
      const scroller = inside.slice(0, inside.indexOf(host)).find((element) => element instanceof Element && room(element));
      if (scroller) event.stopPropagation();
    },
    { capture: true },
  );
  board.addEventListener("wheel", () => (canvas.following = false), { passive: true });
  board.addEventListener("mousedown", () => (canvas.following = false));
  attach(canvas);
  return canvas;
};

const laidOut = (nodes, edges) => {
  const layout = new dagre.graphlib.Graph();
  layout.setGraph({ rankdir: "LR", nodesep: 32, ranksep: 64, marginx: 32, marginy: 32 });
  layout.setDefaultEdgeLabel(() => ({}));
  for (const node of nodes) layout.setNode(node.id, { width: node.width, height: node.height });
  for (const edge of edges) layout.setEdge(edge.source, edge.target);
  dagre.layout(layout);
  return {
    at: (node) => {
      const centre = layout.node(node.id);
      return { x: centre.x - node.width / 2, y: centre.y - node.height / 2 };
    },
    link: (edge, stroke) => ({
      source: { cell: edge.source, anchor: "right" },
      target: { cell: edge.target, anchor: "left" },
      connector: { name: "smooth" },
      attrs: { line: { stroke, strokeWidth: 1.5, targetMarker: null } },
    }),
  };
};

const placed = (canvas) => ({
  at: (node) => ({ x: node.x, y: node.y }),
  link: (edge, stroke) => ({
    source: { cell: edge.source },
    target: { cell: edge.target },
    connector: { name: "smooth" },
    zIndex: 2,
    attrs: { line: { stroke, strokeWidth: 1, targetMarker: { name: "block", width: 8, height: 6 } } },
    labels: edge.label
      ? [
          {
            markup: [
              { tagName: "rect", selector: "body" },
              { tagName: "text", selector: "label" },
            ],
            attrs: {
              label: {
                text: edge.label,
                fill: canvas.token("--cds-text-primary"),
                fontSize: 12,
                fontFamily: "IBM Plex Sans",
                letterSpacing: 0.32,
                textAnchor: "middle",
                textVerticalAnchor: "middle",
              },
              body: {
                ref: "label",
                refX: -8,
                refY: -3,
                refWidth: "100%",
                refHeight: "100%",
                refWidth2: 16,
                refHeight2: 6,
                rx: 9,
                ry: 9,
                fill: canvas.token("--cds-layer-accent-01"),
                stroke: "none",
              },
            },
          },
        ]
      : [],
  }),
});

const explicit = (nodes) => nodes.every((node) => Number.isFinite(node.x) && Number.isFinite(node.y));

const render = (canvas) => {
  const { nodes, edges } = canvas.scene;
  const placing = explicit(nodes);
  const sized = nodes.map((node) => (placing ? node : { ...node, ...(canvas.measured.get(node.id) ?? {}) }));
  const layout = placing ? placed(canvas) : laidOut(sized, edges);
  const stroke = canvas.token("--cds-border-strong-01");
  canvas.graph.drawGrid({ type: "dot", args: { color: canvas.token("--cds-border-subtle-01") || stroke, thickness: 1 } });
  canvas.graph.fromJSON({
    nodes: sized.map((node) => ({ id: node.id, shape: "teaide-slot", zIndex: 1, ...layout.at(node), width: node.width, height: node.height })),
    edges: edges.map((edge) => ({ id: `${edge.source}->${edge.target}`, ...layout.link(edge, stroke) })),
  });
  canvas.sizes = new Map(nodes.map((node) => [`node-${node.id}`, { width: node.width, height: node.height }]));
  canvas.content.disconnect();
  requestAnimationFrame(() => settle(canvas));
};

const settle = (canvas) => {
  const slotted = [...canvas.host.querySelectorAll(":scope > [slot^='node-']")];
  if (explicit(canvas.scene.nodes)) {
    for (const element of slotted) {
      const authored = canvas.sizes.get(element.slot);
      if (authored === undefined) continue;
      element.style.width = `${authored.width}px`;
      element.style.height = `${authored.height}px`;
      element.style.overflow = "auto";
    }
  } else {
    const changed = slotted.filter((element) => {
      const id = element.slot.slice("node-".length);
      const size = { width: element.offsetWidth, height: element.offsetHeight };
      const known = canvas.measured.get(id);
      canvas.content.observe(element);
      if (size.width === 0 || (known && known.width === size.width && known.height === size.height)) return false;
      canvas.measured.set(id, size);
      return true;
    });
    if (changed.length > 0) return render(canvas);
  }
  fit(canvas);
};

export const draw = (canvas, nodes, edges) => {
  canvas.scene = { nodes, edges: edges.map((edge) => ({ source: edge.source ?? edge.from, target: edge.target ?? edge.to, label: edge.label })) };
  render(canvas);
};
