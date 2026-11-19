const nodeOf = (event) => event.composedPath().find((node) => node.tagName === "CDS-TREE-NODE" && node.dataset?.branch !== undefined);

export const follow = (host, dragged, dropped) => {
  let over = null;
  const mark = (node) => {
    if (over === node) return;
    over?.removeAttribute("data-over");
    over = node;
    over?.setAttribute("data-over", "");
  };
  host.addEventListener("dragstart", (event) => {
    const node = nodeOf(event);
    if (!node) return;
    event.dataTransfer?.setData("text/plain", node.dataset.branch);
    if (event.dataTransfer) event.dataTransfer.effectAllowed = "move";
    dragged(node.dataset.branch);
  });
  host.addEventListener("dragover", (event) => {
    event.preventDefault();
    mark(nodeOf(event) ?? null);
  });
  host.addEventListener("dragleave", (event) => {
    if (!host.contains(event.relatedTarget)) mark(null);
  });
  host.addEventListener("dragend", () => mark(null));
  host.addEventListener("drop", (event) => {
    event.preventDefault();
    const node = nodeOf(event);
    mark(null);
    dropped(node?.dataset.branch ?? "");
  });
};
