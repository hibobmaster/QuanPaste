const lang = document.querySelector<HTMLDetailsElement>(".lang")!;
for (const el of lang.querySelectorAll<HTMLElement>("[data-lang]"))
  el.onclick = () => {
    try {
      localStorage.setItem("language", el.dataset.lang!);
    } catch {}
  };
document.addEventListener("click", (e) => {
  if (!lang.contains(e.target as Node)) lang.open = false;
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") lang.open = false;
});
