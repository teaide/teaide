document.addEventListener("click", (event) => {
  const button = event.target?.closest?.("cds-copy-button[data-copy]");
  if (button) navigator.clipboard?.writeText(button.dataset.copy).catch(() => {});
});
