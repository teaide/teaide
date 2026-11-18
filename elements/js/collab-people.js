import { session, watch, online, publish, follow, invite, initial, threadsWhere, comment } from "./collab.js";
import { el, openThreads, problemText } from "./collab-thread.js";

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

export const people = (host, followed) => {
  const screenName = (here) => {
    if (here === null || here === undefined) return "away";
    const screen = here.screen === "board" ? "Agents" : here.screen === "widgets" ? "Widgets" : here.screen === "code" ? "Code" : here.screen.replace(/^widget:/, "");
    const parts = [screen];
    if (here.file) parts.push(here.file);
    if (here.item) parts.push(`${here.doing === "answering" ? "answering" : "looking at"} ${here.item}`);
    return parts.join(" · ");
  };
  const openInvite = () => {
    const name = el("cds-text-input", { "label-text": "Name", placeholder: "Who is joining?", class: "invite-name" });
    const create = el("cds-button", { size: "sm", class: "invite-create" }, ["Create link"]);
    const result = el("div", { class: "invite-result" });
    const modal = el("cds-modal", { open: true, size: "sm", class: "collab-modal invite-modal" }, [
      el("cds-modal-header", {}, [el("cds-modal-close-button"), el("cds-modal-label", {}, ["Collaboration"]), el("cds-modal-heading", {}, ["Invite a person"])]),
      el("cds-modal-body", {}, [
        el("div", { class: "collab-threads" }, [
          el("div", { class: "collab-actions" }, [name, create]),
          result,
          el("cds-inline-notification", {
            kind: "info",
            "low-contrast": true,
            "hide-close-button": true,
            title: "The link works until the core restarts.",
            subtitle: "The core listens on 127.0.0.1 only: to reach it from another machine, use an SSH tunnel or Tailscale (docs/collaboration.md).",
          }),
        ]),
      ]),
    ]);
    const minted = session.minted;
    const problem = session.problems[0];
    const stop = watch(() => {
      if (session.minted !== minted && session.minted !== null)
        result.replaceChildren(
          el("p", { class: "collab-quote" }, [`Link for ${session.minted.name}:`]),
          el("cds-code-snippet", { type: "single", class: "invite-link" }, [session.minted.link]),
        );
      else if (session.problems[0] !== problem && session.problems[0] !== undefined)
        result.replaceChildren(el("cds-inline-notification", { kind: "error", "low-contrast": true, "hide-close-button": true, title: problemText(session.problems[0]) }));
    });
    const go = () => {
      const value = (name.value ?? "").trim();
      if (value !== "") invite(value);
    };
    create.addEventListener("click", go);
    name.addEventListener("keydown", (event) => event.key === "Enter" && go());
    modal.addEventListener("cds-modal-closed", () => {
      stop();
      modal.remove();
    });
    document.body.append(modal);
  };
  const root = host.attachShadow({ mode: "open" });
  const list = el("div", { class: "people" });
  const stopping = el("cds-button", { kind: "ghost", size: "sm", class: "unfollow", hidden: true }, ["Stop following"]);
  const inviting = el("cds-button", { kind: "ghost", size: "sm", class: "invite", hidden: true }, ["Invite"]);
  root.append(el("style", {}, [look]), list, stopping, inviting);
  inviting.addEventListener("click", openInvite);
  stopping.addEventListener("click", () => follow(session.following));
  const tags = new Map();
  let led = null;
  const render = () => {
    const present = online();
    for (const [id, tag] of tags) {
      if (!present.some((person) => person.person === id)) {
        tag.remove();
        tags.delete(id);
      }
    }
    for (const person of present) {
      const tag =
        tags.get(person.person) ??
        el("cds-operational-tag", { type: person.colour, size: "sm", text: initial(person.name), class: "person", "data-person": person.person });
      if (!tags.has(person.person)) {
        tags.set(person.person, tag);
        list.append(tag);
        if (person.who === "other") tag.addEventListener("click", () => follow(person.person));
      }
      const role = person.who === "me" ? "" : session.following === person.person ? " · following" : " · click to follow";
      const title = `${person.name}${person.who === "me" ? " (you)" : ""} · ${screenName(person.here)}${role}`;
      if (tag.getAttribute("title") !== title) tag.setAttribute("title", title);
      if (tag.getAttribute("aria-label") !== title) tag.setAttribute("aria-label", title);
      tag.toggleAttribute("selected", session.following === person.person);
    }
    inviting.hidden = session.me?.role?.tag !== "owner";
    const leader = present.find((person) => person.person === session.following && person.who === "other");
    stopping.hidden = leader === undefined;
    if (session.following !== null && leader === undefined) follow(session.following);
    const lead = leader?.here ? JSON.stringify({ screen: leader.here.screen, file: leader.here.file ?? null }) : null;
    if (lead !== null && lead !== led) followed(leader.here);
    led = lead;
  };
  return { ...living(render), place: (here) => publish("here", here) };
};

export const place = (handle, here) => handle.place(here);

export const watchers = (host) => {
  const root = host.attachShadow({ mode: "open" });
  root.append(el("style", {}, [look]));
  const list = el("div", { class: "people" });
  root.append(list);
  let item = null;
  const render = () => {
    const others = online().filter((person) => person.who === "other" && item !== null && person.here?.item === item);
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
