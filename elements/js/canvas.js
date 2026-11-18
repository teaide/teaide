import { Graph, Shape, MiniMap } from "@antv/x6";
import dagre from "@dagrejs/dagre";

Shape.HTML.register({
  shape: "teaide-slot",
  effect: [],
  html: (cell) => {
    const slot = document.createElement("slot");
    slot.name = `node-${cell.id}`;
    return slot;
  },
});

const look = `
  :host { display: block; position: relative; overflow: hidden; }
  .board { position: absolute; inset: 0; }
  .map { position: absolute; right: 16px; bottom: 16px; border: 1px solid var(--cds-border-subtle-01); background: var(--cds-layer-01); }
  :host(:not([minimap])) .map { display: none; }
  .x6-graph-svg-viewport foreignObject > body, foreignObject > div { overflow: visible; }
`;

const readable = 0.8;

const fit = (canvas) => {
  const { graph, board } = canvas;
  if (!canvas.following || graph.getNodes().length === 0 || board.clientWidth === 0 || board.clientHeight === 0) return;
  const box = graph.getContentBBox();
  const scale = Math.min((board.clientWidth - 96) / box.width, (board.clientHeight - 96) / box.height, 1);
  if (scale >= readable) graph.zoomToFit({ padding: 48, maxScale: 1 });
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
  root.append(style, board, map);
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
  if (host.hasAttribute("minimap")) graph.use(new MiniMap({ container: map, width: 200, height: 130, padding: 8 }));
  const canvas = { graph, token, board, host, sizes: new Map(), following: true };
  canvas.measured = new Map();
  canvas.scene = { nodes: [], edges: [] };
  canvas.content = new ResizeObserver(() => settle(canvas));
  new ResizeObserver(() => {
    graph.resize(Math.max(1, host.clientWidth), Math.max(1, host.clientHeight));
    fit(canvas);
  }).observe(host);
  board.addEventListener("wheel", () => (canvas.following = false), { passive: true });
  board.addEventListener("mousedown", () => (canvas.following = false));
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
    attrs: { line: { stroke, strokeWidth: 1.5, targetMarker: { name: "block", width: 8, height: 6 } } },
    labels: edge.label
      ? [
          {
            attrs: {
              label: { text: edge.label, fill: canvas.token("--cds-text-secondary"), fontSize: 12, fontFamily: "IBM Plex Sans" },
              body: { fill: canvas.token("--cds-background"), stroke: "none" },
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
    nodes: sized.map((node) => ({ id: node.id, shape: "teaide-slot", ...layout.at(node), width: node.width, height: node.height })),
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
