import { session, watch, online, initial, threadsWhere, comment } from "./collab.js";
import { el, openThreads } from "./collab-thread.js";

const look = `
  :host { display: inline-flex; align-items: center; gap: 2px; }
  .people { display: inline-flex; align-items: center; gap: 2px; }
  [hidden] { display: none !important; }
`;

const living = (render) => {
  let stop = null;
  return {
    resume: () => {
      if (stop === null) stop = watch(render);
      render();
    },
    pause: () => {
      if (stop !== null) stop();
      stop = null;
    },
  };
};

export const resume = (handle) => handle.resume();
export const pause = (handle) => handle.pause();

export const watchers = (host) => {
  const root = host.attachShadow({ mode: "open" });
  root.append(el("style", {}, [look]));
  const list = el("div", { class: "people" });
  root.append(list);
  let item = null;
  const render = () => {
    const others = online().filter((person) => person.who === "other" && item !== null && person.here?.item === item);
    host.toggleAttribute("data-alone", others.length === 0);
    const text = (person) => `${initial(person.name)} · ${person.name} · ${person.here.doing === "answering" ? "answering" : "looking"}`;
    if (list.children.length === others.length && others.every((person, at) => list.children[at].textContent === text(person))) return;
    list.replaceChildren(...others.map((person) => el("cds-tag", { type: person.colour, size: "sm", class: "watcher", "data-person": person.person }, [text(person)])));
  };
  return { ...living(render), aim: (value) => ((item = value), render()) };
};

export const notes = (host) => {
  const root = host.attachShadow({ mode: "open" });
  let button = null;
  let target = null;
  const matches = (thread) =>
    target !== null &&
    thread.target.tag === target.tag &&
    (target.tag === "widget" ? thread.target.widget === target.widget : thread.target.node === target.node);
  const opened = () => {
    if (target === null) return;
    openThreads({
      label: "Comments",
      heading: target.tag === "widget" ? target.widget : target.node,
      matches,
      compose: { label: "New comment", send: (text) => comment(target, text) },
    });
  };
  const render = () => {
    if (session.me === null) return;
    if (button === null) {
      button = el("cds-operational-tag", { type: "gray", size: "sm", class: "collab-notes" });
      button.addEventListener("click", opened);
      root.append(button);
    }
    const open = threadsWhere(() => true).filter((thread) => thread.resolved === null && matches(thread)).length;
    const label = open === 0 ? "Comment" : `Comments · ${open}`;
    if (button.getAttribute("text") !== label) button.setAttribute("text", label);
  };
  return { ...living(render), aim: (value) => ((target = value), render()) };
};

export const aim = (handle, value) => handle.aim(value);
