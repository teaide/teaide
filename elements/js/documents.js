import { ChangeSet } from "@codemirror/state";

export const registry = (send, { clock = () => Date.now(), later = (act, delay) => setTimeout(act, delay), cancel = (timer) => clearTimeout(timer) } = {}) => {
  let stamped = 0;
  let ticks = 0;
  const views = new Map();
  const paths = new Map();
  const next = () => (stamped = Math.max(clock(), stamped + 1));
  const told = (path) => paths.get(path) ?? paths.set(path, { stamps: new WeakMap(), confirmed: null, latest: 0, flight: null, pending: new Set() }).get(path);
  const stamp = (path, doc) => told(path).stamps.get(doc) ?? told(path).stamps.set(doc, next()).get(doc);
  const restamp = (path, doc) => told(path).stamps.set(doc, next());
  const holds = (path) => [...views.values()].some((held) => held.path === path);
  const reserved = (path, doc) => {
    const found = told(path);
    found.latest = Math.max(found.latest, stamp(path, doc));
    return found;
  };
  const awaited = (found, answer) => {
    const settle = () => found.pending.delete(answer);
    found.pending.add(answer);
    answer.then(settle, settle);
    return answer;
  };
  const sent = (path, doc, tool, args) => {
    const found = reserved(path, doc);
    const answer = awaited(found, send(tool, { ...args, path, text: doc.toString(), revision: stamp(path, doc) }));
    const settle = () => {
      if (found.confirmed === null || stamp(path, found.confirmed) < stamp(path, doc)) found.confirmed = doc;
    };
    answer.then(settle, settle);
    return answer;
  };
  const synced = (path) => {
    let newest = null;
    for (const [view, held] of views) if (held.path === path && (newest === null || held.touched > newest.touched)) newest = { touched: held.touched, doc: view.state.doc };
    const found = told(path);
    const current = (confirmed) => confirmed === newest.doc || (stamp(path, confirmed) === found.latest && confirmed.eq(newest.doc));
    if (newest === null || (found.confirmed !== null && current(found.confirmed))) return Promise.resolve();
    if (found.flight !== null && found.flight.doc === newest.doc) return found.flight.promise;
    const promise = sent(path, newest.doc, "lsp_sync", {}).then(
      () => null,
      () => null,
    );
    found.flight = { doc: newest.doc, promise };
    return promise;
  };
  const left = (path) =>
    later(() => {
      if (path === "" || holds(path)) return;
      Promise.allSettled([...told(path).pending]).then(() => {
        if (holds(path)) return;
        paths.delete(path);
        send("lsp_release", { path, revision: next() }).catch(() => null);
      });
    }, 0);
  const ask = (editor, tool, args, doc) => {
    const path = editor.path;
    const others = [...new Set([...views.values()].map((held) => held.path))].filter((other) => other !== path && other !== "");
    return awaited(
      reserved(path, doc),
      Promise.all(others.map(synced)).then(() => sent(path, doc, tool, args)),
    );
  };
  const since = (view, doc) => {
    if (view.state.doc === doc) return ChangeSet.empty(doc.length);
    const history = views.get(view)?.history ?? [];
    const at = history.findLastIndex((step) => step.doc === doc);
    return at < 0 ? null : history.slice(at).reduce((changes, step) => changes.compose(step.changes), ChangeSet.empty(doc.length));
  };
  const watch = (editor, view) => {
    const held = { path: editor.path, touched: (ticks += 1), history: [], timer: later(() => synced(editor.path), 150) };
    views.set(view, held);
    restamp(editor.path, view.state.doc);
    return {
      update(update) {
        if (editor.path !== held.path) {
          const before = held.path;
          held.path = editor.path;
          held.history = [];
          left(before);
        } else if (update.docChanged) held.history.push({ doc: update.startState.doc, changes: update.changes });
        if (held.history.length > 256) held.history.shift();
        if (!update.docChanged) return;
        restamp(held.path, update.state.doc);
        held.touched = ticks += 1;
        if (held.timer !== null) cancel(held.timer);
        held.timer = later(() => synced(held.path), 150);
      },
      destroy() {
        if (held.timer !== null) cancel(held.timer);
        views.delete(view);
        left(held.path);
      },
    };
  };
  return { ask, since, watch };
};
