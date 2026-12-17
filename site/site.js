(() => {
  const { builds } = window.SEKIRO_DATA;
  const [latest, ...older] = builds;
  const $ = (id) => document.getElementById(id);
  const chip = (key) => `<kbd>${key}</kbd>`;
  const date = (iso) =>
    new Date(iso + "T00:00:00Z").toLocaleDateString("en-US", {
      timeZone: "UTC", month: "long", day: "numeric", year: "numeric"
    });

  // Latest build: poster, label, controls, notes
  $("build-label").textContent = `Build ${latest.number}, ${date(latest.date)}`;
  $("game-poster").src = latest.image;
  $("game-poster").alt = `Screenshot of build ${latest.number}`;
  $("new-tab").href = latest.path;
  $("tip").textContent = latest.tip;
  $("controls-table").innerHTML =
    "<thead><tr><th scope=\"col\">Action</th><th scope=\"col\">Keyboard / mouse</th><th scope=\"col\">Gamepad</th></tr></thead>" +
    `<tbody>${latest.controls
      .map((c) => `<tr><th scope="row">${c.action}</th><td>${c.keys.map(chip).join(" / ")}</td><td>${c.pad}</td></tr>`)
      .join("")}</tbody>`;
  $("changes-title").textContent = `What's new in build ${latest.number}`;
  $("change-list").innerHTML = latest.changes.map((line) => `<li>${line}</li>`).join("");

  // The build is a 32 MB download, so it loads on request rather than on page load.
  $("play").addEventListener("click", () => {
    const frame = document.createElement("iframe");
    frame.src = latest.path;
    frame.title = `2D Sekiro, build ${latest.number}`;
    frame.allow = "autoplay; fullscreen; gamepad";
    frame.allowFullscreen = true;
    $("game-shell").replaceChildren(frame);
    $("fullscreen").disabled = false;
    frame.addEventListener("load", () => frame.contentWindow?.focus());
  });

  $("fullscreen").addEventListener("click", () => {
    if (document.fullscreenElement) document.exitFullscreen();
    else $("game-shell").requestFullscreen?.();
  });
  document.addEventListener("fullscreenchange", () => {
    $("fullscreen").textContent = document.fullscreenElement ? "Exit fullscreen" : "Fullscreen";
  });

  // Earlier builds
  $("build-list").innerHTML = older
    .map((b) => `
      <li>
        <div class="build-head">
          <span class="num">${b.number}</span>
          <a href="${b.path}">${b.title}</a>
          <time datetime="${b.date}">${date(b.date)}</time>
        </div>
        <p>${b.summary}</p>
        <p class="keys">${b.controls.map((c) => `${c.action}: ${c.keys.map(chip).join(" / ")}`).join(" · ")}</p>
      </li>`)
    .join("");
})();
