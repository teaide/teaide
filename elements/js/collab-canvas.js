import { watch, online, publish, threadsWhere, hex, comment } from "./collab.js";
import { el, openThreads } from "./collab-thread.js";

export const attach = (canvas) => {
  const { graph, host, board } = canvas;
  const layer = el("div", { class: "collab-layer" });
  host.shadowRoot.append(
    el("style", {}, [
      `.collab-layer { position: absolute; inset: 0; pointer-events: none; overflow: hidden; z-index: 2; }
       .collab-pointer { position: absolute; left: 0; top: 0; display: flex; align-items: flex-start; gap: 2px; transition: transform 60ms linear; }
       .collab-note { position: absolute; left: 0; top: 0; pointer-events: auto; }`,
    ]),
    layer,
  );
  const surface = () => host.id || host.parentElement?.closest("[id]")?.id || "canvas";
  const arrow = (colour) => {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("width", "14");
    svg.setAttribute("height", "20");
    svg.setAttribute("viewBox", "0 0 14 20");
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path.setAttribute("d", "M1 1 L1 16 L5 12.5 L8 19 L10.5 18 L7.6 11.6 L13 11.6 Z");
    path.setAttribute("fill", hex(colour));
    path.setAttribute("stroke", "#161616");
    svg.append(path);
    return svg;
  };
  const pointers = new Map();
  const notes = new Map();
  let hovered = null;
  let leaving = 0;
  let frame = 0;
  let sent = 0;

  const schedule = () => {
    if (frame === 0) frame = requestAnimationFrame(render);
  };
  const leave = () => {
    clearTimeout(leaving);
    leaving = setTimeout(() => {
      hovered = null;
      schedule();
    }, 700);
  };
  const render = () => {
    frame = 0;
    const here = surface();
    const others = online().filter((person) => person.who === "other" && person.pointer?.surface === here);
    for (const [id, pointer] of pointers) {
      if (!others.some((person) => person.person === id)) {
        pointer.remove();
        pointers.delete(id);
      }
    }
    for (const person of others) {
      const pointer =
        pointers.get(person.person) ??
        el("div", { class: "collab-pointer", "data-person": person.person }, [
          arrow(person.colour),
          el("cds-tag", { type: person.colour, size: "sm" }, [person.name]),
        ]);
      if (!pointers.has(person.person)) {
        pointers.set(person.person, pointer);
        layer.append(pointer);
      }
      const at = graph.localToGraph(person.pointer.x, person.pointer.y);
      pointer.style.transform = `translate(${at.x}px, ${at.y}px)`;
    }
    const wanted = new Set();
    for (const node of graph.getNodes()) {
      const id = `${here}/${node.id}`;
      const open = threadsWhere((target) => target.tag === "node" && target.node === id).filter((thread) => thread.resolved === null).length;
      if (open === 0 && hovered !== node.id) continue;
      wanted.add(node.id);
      const note = notes.get(node.id) ?? el("cds-button", { size: "sm", kind: "tertiary", class: "collab-note", "data-node": id });
      if (!notes.has(node.id)) {
        notes.set(node.id, note);
        layer.append(note);
        note.addEventListener("pointerenter", () => clearTimeout(leaving));
        note.addEventListener("pointerleave", leave);
        note.addEventListener("click", () =>
          openThreads({
            label: "Comments on the canvas",
            heading: host.querySelector(`:scope > [slot="node-${CSS.escape(node.id)}"]`)?.innerText.trim().split("\n")[0] ?? node.id,
            matches: (thread) => thread.target.tag === "node" && thread.target.node === id,
            compose: { label: "New comment", send: (text) => comment({ tag: "node", node: id }, text) },
          }),
        );
      }
      const label = open === 0 ? "Comment" : `Comments · ${open}`;
      if (note.textContent !== label) note.textContent = label;
      const box = node.getBBox();
      const corner = graph.localToGraph(box.x + box.width, box.y);
      note.style.transform = `translate(calc(${corner.x}px - 100%), ${corner.y - 36}px)`;
    }
    for (const [id, note] of notes) {
      if (!wanted.has(id)) {
        note.remove();
        notes.delete(id);
      }
    }
  };

  board.addEventListener("pointermove", (event) => {
    const at = graph.clientToLocal(event.clientX, event.clientY);
    const over = graph.getNodesFromPoint(at.x, at.y)[0]?.id ?? null;
    if (over !== null) {
      clearTimeout(leaving);
      if (hovered !== over) {
        hovered = over;
        schedule();
      }
    } else if (hovered !== null) leave();
    const now = performance.now();
    if (now - sent < 40) return;
    sent = now;
    publish("pointer", { surface: surface(), x: Math.round(at.x), y: Math.round(at.y) });
  });
  board.addEventListener("pointerleave", () => {
    publish("pointer", null);
    leave();
  });
  for (const name of ["scale", "translate", "resize", "render:done", "model:reseted"]) graph.on(name, schedule);
  watch(schedule);
  schedule();
};
