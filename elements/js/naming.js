const field = (host) => host.querySelector("cds-text-input");

export const watch = (host, done, cancel) => {
  host.addEventListener("keydown", (event) => {
    event.stopPropagation();
    if (event.key === "Enter") {
      event.preventDefault();
      done(field(host)?.value ?? "");
    } else if (event.key === "Escape") {
      event.preventDefault();
      cancel();
    }
  });
  host.addEventListener("click", (event) => event.stopPropagation());
  host.addEventListener("focusout", (event) => {
    if (!host.contains(event.relatedTarget)) done(field(host)?.value ?? "");
  });
};

export const focus = (host) =>
  customElements
    .whenDefined("cds-text-input")
    .then(() => field(host)?.updateComplete)
    .then(() => {
      const input = field(host)?.shadowRoot?.querySelector("input");
      if (!input) return;
      input.focus();
      const dot = input.value.lastIndexOf(".");
      input.setSelectionRange(0, dot > 0 ? dot : input.value.length);
    });
