export const watch = (host, revert) => host.addEventListener("cds-toggle-changed", () => queueMicrotask(revert));

export const hold = (host, on) => {
  const toggle = host.querySelector("cds-toggle");
  if (toggle) toggle.toggled = on;
};
