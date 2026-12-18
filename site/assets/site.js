for (const button of document.querySelectorAll("[data-copy]")) {
  const source = document.getElementById(button.dataset.copy);
  button.addEventListener("click", () =>
    navigator.clipboard.writeText(source.textContent.trim()).then(
      () => { button.textContent = "Copied"; setTimeout(() => { button.textContent = "Copy"; }, 2000); },
      () => { getSelection().selectAllChildren(source); button.textContent = "Selected"; },
    ),
  );
}
