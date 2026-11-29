// Moving between the changes of a review: the previous and next buttons, F7 and Shift+F7 scroll the review to the
// change before or after the one at the top, across every file, and the position reads "Change n of m". It all
// happens in the page; nothing reaches the shell's program. The files are a tab stop only while they scroll (F7 still
// works once they have the focus), so the keyboard never stops on a list it cannot move.

const changes = (host) =>
  [...host.querySelectorAll(".cm-deletedChunk, .cm-changedLine")].filter((line) => {
    const before = line.previousElementSibling;
    return before === null || !(before.classList.contains("cm-changedLine") || before.classList.contains("cm-deletedChunk"));
  });

const scroller = (host) => host.querySelector("[data-review='files']") ?? host;

const at = (host) => {
  const found = changes(host);
  const top = scroller(host).getBoundingClientRect().top + 48;
  const index = found.findIndex((line) => line.getBoundingClientRect().top >= top - 4);
  return { found, index: index < 0 ? found.length : index };
};

const told = (host) => {
  const { found, index } = at(host);
  const position = host.querySelector("[data-review='position']");
  if (position === null) return;
  const current = Math.min(host.teaideChange ?? index, found.length - 1);
  const text = found.length === 0 ? "No changes" : `Change ${Math.max(0, current) + 1} of ${found.length}`;
  if (position.textContent !== text) position.textContent = text;
};

const go = (host, step) => {
  const { found, index } = at(host);
  if (found.length === 0) return;
  const next = Math.max(0, Math.min(found.length - 1, (host.teaideChange ?? index) + step));
  const target = found[next];
  const files = scroller(host);
  const offset = target.getBoundingClientRect().top - files.getBoundingClientRect().top - 40;
  host.teaideChange = next;
  host.teaideSteering = true;
  files.scrollBy({ top: offset, behavior: "instant" });
  requestAnimationFrame(() => {
    host.teaideSteering = false;
    told(host);
  });
};

export const watch = (host) => {
  let frame = 0;
  const reachable = () => {
    const files = host.querySelector("[data-review='files']");
    if (files === null) return;
    const stop = files.scrollHeight > files.clientHeight + 1 ? "0" : "-1";
    if (files.getAttribute("tabindex") !== stop) files.setAttribute("tabindex", stop);
  };
  const later = () => {
    if (frame) return;
    frame = requestAnimationFrame(() => {
      frame = 0;
      told(host);
      reachable();
    });
  };
  const scrolled = () => {
    if (!host.teaideSteering) host.teaideChange = undefined;
    later();
  };
  const click = (event) => {
    const button = event.target.closest?.("[data-review='next'], [data-review='previous']");
    if (button === null || !host.contains(button)) return;
    go(host, button.dataset.review === "next" ? 1 : -1);
  };
  const key = (event) => {
    if (event.key !== "F7") return;
    event.preventDefault();
    go(host, event.shiftKey ? -1 : 1);
  };
  host.addEventListener("click", click);
  host.addEventListener("keydown", key);
  host.addEventListener("scroll", scrolled, true);
  const observer = new MutationObserver(later);
  observer.observe(host, { childList: true, subtree: true });
  const sized = new ResizeObserver(later);
  sized.observe(host);
  later();
  return { observer, sized, click, key, later: scrolled };
};

export const stop = (host, watching) => {
  watching.observer.disconnect();
  watching.sized.disconnect();
  host.removeEventListener("click", watching.click);
  host.removeEventListener("keydown", watching.key);
  host.removeEventListener("scroll", watching.later, true);
};
