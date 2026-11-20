const own = (host) => [...host.querySelectorAll(".w-paged-item")].filter((item) => item.parentElement.closest("x-paged") === host);
const control = (host) => [...host.querySelectorAll("cds-pagination")].find((pagination) => pagination.parentElement.closest("x-paged") === host);

export const span = (host) => {
  const pagination = control(host);
  const size = Number(pagination?.pageSize ?? pagination?.getAttribute("page-size") ?? 10) || 10;
  return { start: Number(pagination?.start ?? 0) || 0, size };
};

export const show = (host, start, size) =>
  own(host).forEach((item, index) => {
    const outside = index < start || index >= start + size;
    if (item.hasAttribute("hidden") !== outside) item.toggleAttribute("hidden", outside);
  });

export const watch = (host, changed) => {
  const settle = (event) => {
    if (event.target.parentElement?.closest("x-paged") !== host) return;
    Promise.resolve(event.target.updateComplete).then(changed);
  };
  host.addEventListener("cds-pagination-changed-current", settle);
  host.addEventListener("cds-page-sizes-select-changed", settle);
  const observer = new MutationObserver(() => Promise.resolve(control(host)?.updateComplete).then(changed));
  observer.observe(host, { childList: true, subtree: true });
  return observer;
};

export const stop = (observer) => observer.disconnect();
