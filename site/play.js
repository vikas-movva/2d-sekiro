(() => {
  const { builds } = window.SEKIRO_DATA;
  const requestedId = new URLSearchParams(window.location.search).get("build");
  const build = requestedId ? builds.find((item) => item.id === requestedId) : builds[0];
  const header = document.getElementById("play-header");

  if (!build) {
    document.title = "Build not found: 2D Sekiro";
    header.innerHTML = `
      <div class="play-title-block">
        <p class="eyebrow">Build not found</p>
        <h1>That build is not in the archive.</h1>
        <p><a class="text-link" href="index.html#builds">Browse all playable builds</a></p>
      </div>`;
    document.getElementById("load-game").disabled = true;
    document.getElementById("fullscreen").disabled = true;
    document.getElementById("direct-link").hidden = true;
    document.getElementById("game-status").textContent = "Choose a build from the archive to start playing.";
    return;
  }

  const formatDate = (date) => new Intl.DateTimeFormat("en", {
    year: "numeric",
    month: "long",
    day: "numeric",
    timeZone: "UTC"
  }).format(new Date(`${date}T00:00:00Z`));

  document.title = `Build ${build.number}: ${build.title} | 2D Sekiro`;
  header.innerHTML = `
    <div class="play-title-block">
      <p class="eyebrow">Build ${build.number} <span>/</span> ${formatDate(build.date)}</p>
      <h1>${build.title}</h1>
      <p>${build.summary}</p>
    </div>
    <div class="build-picker">
      <label for="build-select">Archive build</label>
      <select id="build-select">${builds.map((item) => `
        <option value="${item.id}" ${item.id === build.id ? "selected" : ""}>${item.number}: ${item.title}</option>`).join("")}
      </select>
    </div>`;

  document.getElementById("build-select").addEventListener("change", (event) => {
    window.location.href = `play.html?build=${encodeURIComponent(event.target.value)}`;
  });

  document.getElementById("game-image").src = build.image;
  document.getElementById("play-tip").textContent = build.tip;
  document.getElementById("play-controls").innerHTML = build.controls.map((control) => `
    <div><dt>${control.action}</dt><dd>${control.keys}</dd></div>`).join("");
  document.getElementById("direct-link").href = build.path;
  document.getElementById("direct-link").target = "_blank";
  document.getElementById("direct-link").rel = "noopener";
  document.getElementById("load-game").textContent = `Load build ${build.number}`;

  const shell = document.getElementById("game-shell");
  const placeholder = document.getElementById("game-placeholder");
  const status = document.getElementById("game-status");
  const fullscreenButton = document.getElementById("fullscreen");

  document.getElementById("load-game").addEventListener("click", () => {
    const frame = document.createElement("iframe");
    frame.className = "game-frame";
    frame.src = build.path;
    frame.title = `2D Sekiro build ${build.number}: ${build.title}`;
    frame.allow = "autoplay; fullscreen; gamepad";
    frame.allowFullscreen = true;
    frame.addEventListener("load", () => {
      status.textContent = "Game page loaded. Click inside the game to capture keyboard input.";
    });
    placeholder.replaceWith(frame);
    shell.classList.add("is-loaded");
    status.textContent = `Loading build ${build.number}. Large WebAssembly files may take a moment on the first visit.`;
    frame.focus();
  });

  if (!document.fullscreenEnabled) {
    fullscreenButton.hidden = true;
  }

  fullscreenButton.addEventListener("click", async () => {
    try {
      if (document.fullscreenElement) {
        await document.exitFullscreen();
      } else {
        await shell.requestFullscreen();
      }
    } catch (_) {
      status.textContent = "Fullscreen is unavailable here. Use ‘Open in a new tab’ for a larger game view.";
    }
  });

  document.addEventListener("fullscreenchange", () => {
    fullscreenButton.textContent = document.fullscreenElement ? "Exit fullscreen" : "Fullscreen";
  });
})();
