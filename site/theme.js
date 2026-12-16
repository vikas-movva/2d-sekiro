(() => {
  const storageKey = "sekiro-site-theme";
  let savedTheme = null;

  try {
    savedTheme = localStorage.getItem(storageKey);
  } catch (_) {
    // The light theme remains available when storage is blocked.
  }

  const initialTheme = savedTheme === "dark" ? "dark" : "light";
  document.documentElement.dataset.theme = initialTheme;

  const updateButtons = () => {
    const isDark = document.documentElement.dataset.theme === "dark";
    document.querySelectorAll("[data-theme-toggle]").forEach((button) => {
      button.textContent = isDark ? "Light theme" : "Dark theme";
      button.setAttribute("aria-label", isDark ? "Use light theme" : "Use dark theme");
    });
  };

  document.addEventListener("DOMContentLoaded", () => {
    updateButtons();
    document.querySelectorAll("[data-theme-toggle]").forEach((button) => {
      button.addEventListener("click", () => {
        const nextTheme = document.documentElement.dataset.theme === "dark" ? "light" : "dark";
        document.documentElement.dataset.theme = nextTheme;
        try {
          localStorage.setItem(storageKey, nextTheme);
        } catch (_) {
          // Theme switching still works for the current page.
        }
        updateButtons();
      });
    });
  });
})();
