for (const button of document.querySelectorAll("button[data-copy]")) {
  button.hidden = false;
  const label = button.textContent;
  let timer;
  button.addEventListener("click", async () => {
    clearTimeout(timer);
    try {
      await navigator.clipboard.writeText(button.dataset.copy);
      button.textContent = button.dataset.done;
    } catch {
      // Pas de presse-papiers (permission refusée, navigateur ancien) : la commande est
      // sélectionnée, pour que ⌘C suffise.
      getSelection().selectAllChildren(button.parentElement.querySelector("code"));
      button.textContent = button.dataset.fail;
    }
    timer = setTimeout(() => { button.textContent = label; }, 2000);
  });
}
