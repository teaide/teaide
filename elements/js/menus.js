// A header menu closes once one of its items is picked, as a menu does; Carbon's closes only when focus leaves it.
document.addEventListener("click", (event) => {
  const item = event.target.closest?.("cds-header-menu-item");
  const menu = item?.closest("cds-header-menu");
  if (menu) menu.expanded = false;
});
