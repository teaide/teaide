document.addEventListener("click", (event) => {
  const button = event.target?.closest?.("cds-copy-button[data-copy], cds-menu-item[data-copy], button[data-copy]");
  if (!button) return;
  navigator.clipboard?.writeText(button.dataset.copy).catch(() => {});
  if (button.localName !== "button") return;
  button.dataset.copied = "";
  clearTimeout(button.copiedTimer);
  button.copiedTimer = setTimeout(() => delete button.dataset.copied, 2000);
});
