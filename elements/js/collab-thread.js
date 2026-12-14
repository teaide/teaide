import { session, watch, personOf, initial, reply, resolve, constructorOf } from "./collab.js";

if (!document.getElementById("collab-thread-look")) {
  const style = document.createElement("style");
  style.id = "collab-thread-look";
  style.textContent = `
    .collab-threads { display: flex; flex-direction: column; gap: var(--cds-spacing-05, 1rem); }
    .collab-thread { display: flex; flex-direction: column; gap: var(--cds-spacing-03, 0.5rem); }
    .collab-comment { display: flex; flex-direction: column; gap: var(--cds-spacing-02, 0.25rem); }
    .collab-comment p, .collab-quote { margin: 0; white-space: pre-wrap; color: var(--cds-text-primary); font: inherit; }
    .collab-quote { color: var(--cds-text-secondary); font-family: "IBM Plex Mono", monospace; font-size: 12px; }
    .collab-actions { display: flex; gap: var(--cds-spacing-03, 0.5rem); align-items: flex-end; }
    .collab-actions > cds-text-input, .collab-actions > cds-textarea { flex: 1; }
    .collab-threads > :empty { display: none; }
    .collab-threads > cds-inline-notification { max-inline-size: none; inline-size: 100%; margin: 0; }
    .invite-modal cds-modal-body { container: invite / inline-size; }
    .invite-form { display: grid; grid-template-columns: minmax(8rem, 1fr) minmax(7rem, 10rem) auto; align-items: end; gap: var(--cds-spacing-05, 1rem) var(--cds-spacing-03, 0.5rem); }
    .invite-form > .invite-name { grid-column: 1 / -1; min-inline-size: 12rem; }
    .invite-form > .invite-role-says { grid-column: 1 / -1; margin: calc(-1 * var(--cds-spacing-03, 0.5rem)) 0 0; color: var(--cds-text-secondary); font-size: var(--cds-helper-text-01-font-size, 0.75rem); line-height: var(--cds-helper-text-01-line-height, 1.33333); letter-spacing: var(--cds-helper-text-01-letter-spacing, 0.32px); }
    @container invite (max-width: 30rem) {
      .invite-form { grid-template-columns: minmax(0, 1fr); }
      .invite-form > .invite-name { min-inline-size: 0; }
      .invite-form > .invite-create { justify-self: start; }
    }
  `;
  document.head.append(style);
}

export const el = (tag, attributes = {}, children = []) => {
  const node = document.createElement(tag);
  for (const [name, value] of Object.entries(attributes)) {
    if (value === true) node.setAttribute(name, "");
    else if (value !== false && value !== null && value !== undefined) node.setAttribute(name, String(value));
  }
  node.append(...children);
  return node;
};

export const problemText = (problem) =>
  ({
    comment_empty: "The comment is empty.",
    comment_too_long: "The comment is too long.",
    thread_not_found: "This thread is gone.",
    thread_closed: "This thread was resolved meanwhile.",
    room_invalid: "This file version is no longer shared; open the file again.",
    target_invalid: "There is nothing to comment on here.",
    name_empty: "Type a name.",
    name_too_long: "The name is too long.",
    name_not_text: "The name has characters that cannot be shown.",
    owner_only: "Only the owner of the session can invite.",
  })[constructorOf(problem)] ?? `The core refused the command (${constructorOf(problem)}).`;

const submitting = (input, button, send) => {
  const go = () => {
    const text = (input.value ?? "").trim();
    if (text === "") return;
    send(text);
    input.value = "";
  };
  button.addEventListener("click", go);
  input.addEventListener("keydown", (event) => {
    if (event.key === "Enter" && (input.tagName !== "CDS-TEXTAREA" || event.metaKey || event.ctrlKey)) {
      event.preventDefault();
      go();
    }
  });
};

export const threadsView = ({ matches, compose, quote }) => {
  const dom = el("div", { class: "collab-threads" });
  const list = el("div", { class: "collab-threads" });
  const problems = el("div");
  const shown = new Map();
  const seenProblem = session.problems[0];
  const tagOf = (id, suffix) => {
    const person = personOf(id);
    return el("cds-tag", { type: person.colour, size: "sm", class: "collab-person", "data-person": id }, [`${initial(person.name)} · ${person.name}${suffix}`]);
  };
  if (quote) dom.append(el("pre", { class: "collab-quote" }, [quote]));
  dom.append(list);
  if (compose) {
    const input = el("cds-textarea", { size: "sm", "label-text": compose.label, rows: 2, class: "collab-compose", placeholder: "⌘Enter to send" });
    const button = el("cds-button", { size: "sm", class: "collab-send" }, ["Comment"]);
    submitting(input, button, compose.send);
    dom.append(el("div", { class: "collab-actions" }, [input, button]));
  }
  dom.append(problems);

  const section = (thread) => {
    const comments = el("div", { class: "collab-thread-comments" });
    const status = el("div");
    const input = el("cds-text-input", { size: "sm", placeholder: "Reply", class: "collab-reply", "hide-label": true, "label-text": "Reply" });
    const send = el("cds-button", { size: "sm", kind: "secondary" }, ["Reply"]);
    const close = el("cds-button", { size: "sm", kind: "ghost", class: "collab-resolve" }, ["Resolve"]);
    submitting(input, send, (text) => reply(thread.id, text));
    close.addEventListener("click", () => resolve(thread.id));
    const actions = el("div", { class: "collab-actions" }, [input, send, close]);
    return { root: el("cds-tile", { class: "collab-thread", "data-thread": thread.id }, [comments, status, actions]), comments, status, actions, count: 0, resolved: undefined };
  };

  const render = () => {
    const threads = [...session.threads.values()].filter(matches);
    for (const [id, known] of shown) {
      if (!threads.some((thread) => thread.id === id)) {
        known.root.remove();
        shown.delete(id);
      }
    }
    for (const thread of threads) {
      const known = shown.get(thread.id) ?? section(thread);
      if (!shown.has(thread.id)) {
        shown.set(thread.id, known);
        list.append(known.root);
      }
      if (known.count !== thread.comments.length) {
        known.comments.replaceChildren(...thread.comments.map((c) => el("div", { class: "collab-comment" }, [tagOf(c.author, ""), el("p", {}, [c.text])])));
        known.count = thread.comments.length;
      }
      if (known.resolved !== thread.resolved) {
        known.resolved = thread.resolved;
        known.status.replaceChildren(...(thread.resolved === null ? [] : [tagOf(thread.resolved, " resolved it")]));
        known.actions.hidden = thread.resolved !== null;
      }
    }
    const latest = session.problems[0];
    problems.replaceChildren(
      ...(latest !== undefined && latest !== seenProblem
        ? [el("cds-inline-notification", { kind: "error", "low-contrast": true, "hide-close-button": true, title: problemText(latest) })]
        : []),
    );
  };
  render();
  return { dom, destroy: watch(render) };
};

export const openThreads = ({ label, heading, matches, compose }) => {
  const view = threadsView({ matches, compose });
  const modal = el("cds-modal", { open: true, size: "sm", class: "collab-modal" }, [
    el("cds-modal-header", {}, [el("cds-modal-close-button"), el("cds-modal-label", {}, [label]), el("cds-modal-heading", {}, [heading])]),
    el("cds-modal-body", {}, [view.dom]),
  ]);
  modal.addEventListener("cds-modal-closed", () => {
    view.destroy();
    modal.remove();
  });
  document.body.append(modal);
};
