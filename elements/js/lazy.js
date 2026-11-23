const heights = new Map();
const waiting = new Map();
const observing = new WeakMap();
const observers = new WeakMap();
let viewport = null;

const scroller = (host) => {
  for (let at = host.parentElement; at; at = at.parentElement) if (observers.has(at)) return at;
  for (let at = host.parentElement; at; at = at.parentElement)
    if (/auto|scroll/.test(getComputedStyle(at).overflowY) && at.scrollHeight > at.clientHeight) return at;
  return null;
};

const observer = (root) => {
  const known = root ? observers.get(root) : viewport;
  if (known) return known;
  const made = new IntersectionObserver(
    (entries) =>
      entries.forEach((entry) => {
        if (!entry.isIntersecting) return;
        const seen = waiting.get(entry.target);
        made.unobserve(entry.target);
        waiting.delete(entry.target);
        seen?.();
      }),
    { root, rootMargin: "50% 0px" },
  );
  if (root) observers.set(root, made);
  else viewport = made;
  return made;
};

export const watch = (host, seen) => {
  waiting.set(host, seen);
  const frame = requestAnimationFrame(() => {
    if (!waiting.has(host) || !host.isConnected) return;
    const shared = observer(scroller(host));
    observing.set(host, shared);
    shared.observe(host);
  });
  return {
    disconnect: () => {
      cancelAnimationFrame(frame);
      observing.get(host)?.unobserve(host);
      observing.delete(host);
      waiting.delete(host);
    },
  };
};

export const reserve = (host, key) => {
  const known = heights.get(key);
  if (known === undefined) host.style.removeProperty("--w-lazy-size");
  else host.style.setProperty("--w-lazy-size", `${known}px`);
};

const keys = new WeakMap();
const resizing = new ResizeObserver((entries) =>
  entries.forEach((entry) => {
    const size = entry.borderBoxSize?.[0]?.blockSize ?? entry.target.offsetHeight;
    if (size > 0 && keys.has(entry.target)) heights.set(keys.get(entry.target), size);
  }),
);

export const measure = (host, key) => {
  keys.set(host, key);
  resizing.observe(host);
  return {
    disconnect: () => {
      resizing.unobserve(host);
      keys.delete(host);
    },
  };
};

export const stop = (observer) => observer.disconnect();
