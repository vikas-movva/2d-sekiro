(() => {
  const { builds, posts } = window.SEKIRO_DATA;

  const formatDate = (date) => new Intl.DateTimeFormat("en", {
    year: "numeric",
    month: "long",
    day: "numeric",
    timeZone: "UTC"
  }).format(new Date(`${date}T00:00:00Z`));

  const playUrl = (build) => `play.html?build=${encodeURIComponent(build.id)}`;
  const latest = builds[0];

  document.getElementById("latest-build").innerHTML = `
    <article class="latest-card">
      <div class="latest-copy">
        <div class="latest-label"><span class="status-dot"></span> Latest playable build</div>
        <p class="build-number">Build ${latest.number} <span>/</span> ${formatDate(latest.date)}</p>
        <h2>${latest.title}</h2>
        <p class="latest-summary">${latest.summary}</p>
        <div class="tag-list">${latest.tags.map((tag) => `<span>${tag}</span>`).join("")}</div>
        <div class="button-row">
          <a class="button button-primary" href="${playUrl(latest)}">Play build ${latest.number} <span aria-hidden="true">&rarr;</span></a>
          <a class="button button-secondary" href="#post-${latest.postId}">Read the dev log</a>
        </div>
      </div>
      <a class="latest-image" href="${playUrl(latest)}" aria-label="Play build ${latest.number}: ${latest.title}">
        <img src="${latest.image}" alt="The player faces the training dummy in a grid-lined combat arena" width="1152" height="648">
        <span class="image-play">Play in browser <span aria-hidden="true">&nearr;</span></span>
      </a>
    </article>`;

  document.getElementById("build-count").textContent = `${builds.length} playable ${builds.length === 1 ? "build" : "builds"}`;
  document.getElementById("build-list").innerHTML = builds.map((build, index) => `
    <article class="build-row">
      <div class="build-index">${build.number}</div>
      <div class="build-row-copy">
        <div class="build-row-meta">
          <time datetime="${build.date}">${formatDate(build.date)}</time>
          <span>${build.milestone}</span>
          ${index === 0 ? '<span class="latest-badge">Latest</span>' : ""}
        </div>
        <h3>${build.title}</h3>
        <p>${build.summary}</p>
      </div>
      <div class="build-actions">
        <a class="button button-secondary" href="${playUrl(build)}">Play build</a>
        <a class="text-link" href="#post-${build.postId}">Build notes <span aria-hidden="true">&rarr;</span></a>
      </div>
    </article>`).join("");

  document.getElementById("post-list").innerHTML = posts.map((post, index) => {
    const build = builds.find((item) => item.id === post.buildId);
    return `
      <details class="post" id="post-${post.id}" ${index === 0 ? "open" : ""}>
        <summary>
          <span class="post-date"><time datetime="${post.date}">${formatDate(post.date)}</time><span>${post.label}</span></span>
          <span class="post-title"><strong>${post.title}</strong><span>${post.summary}</span></span>
        </summary>
        <div class="post-body">
          ${post.sections.map((section) => `
            <section>
              <h3>${section.heading}</h3>
              ${section.paragraphs.map((paragraph) => `<p>${paragraph}</p>`).join("")}
              ${section.list ? `<ul>${section.list.map((item) => `<li>${item}</li>`).join("")}</ul>` : ""}
            </section>`).join("")}
          ${build ? `<p class="post-play"><a class="button button-primary" href="${playUrl(build)}">Play build ${build.number}</a></p>` : ""}
        </div>
      </details>`;
  }).join("");

  if (window.location.hash.startsWith("#post-")) {
    const target = document.querySelector(window.location.hash);
    if (target?.tagName === "DETAILS") target.open = true;
  }
})();
