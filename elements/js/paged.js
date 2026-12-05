const own = (host) => [...host.querySelectorAll("[data-paged]")].filter((item) => item.parentElement.closest("x-paged") === host);
const control = (host) => [...host.querySelectorAll("cds-pagination")].find((pagination) => pagination.parentElement.closest("x-paged") === host);

export const span = (host) => {
  const pagination = control(host);
  const size = Number(pagination?.pageSize ?? pagination?.getAttribute("page-size") ?? 10) || 10;
  return { start: Number(pagination?.start ?? 0) || 0, size };
};

export const show = (host, start, size) => {
  const kept = own(host).filter((item) => !item.hasAttribute("filtered"));
  const pagination = control(host);
  if (pagination && Number(pagination.totalItems) !== kept.length) pagination.totalItems = kept.length;
  own(host).forEach((item) => {
    const index = kept.indexOf(item);
    const outside = index >= 0 && (index < start || index >= start + size);
    if (item.hasAttribute("hidden") !== outside) item.toggleAttribute("hidden", outside);
  });
};

export const watch = (host, changed) => {
  const settle = (event) => {
    if (event.target.parentElement?.closest("x-paged") !== host) return;
    Promise.resolve(event.target.updateComplete).then(changed);
  };
  const filtered = (event) => {
    if (event.target.closest("x-paged") !== host) return;
    const pagination = control(host);
    if (pagination) pagination.start = 0;
    Promise.resolve(pagination?.updateComplete).then(changed);
  };
  host.addEventListener("cds-pagination-changed-current", settle);
  host.addEventListener("cds-page-sizes-select-changed", settle);
  host.addEventListener("cds-table-filtered", filtered);
  const observer = new MutationObserver(() => Promise.resolve(control(host)?.updateComplete).then(changed));
  observer.observe(host, { childList: true, subtree: true });
  return observer;
};

export const stop = (observer) => observer.disconnect();
