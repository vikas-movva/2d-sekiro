# 2D Sekiro

A top-down 2D action game built in Godot 4.8, with Sekiro-style deflects, posture pressure, Mikiri counters, and deathblows.

## Play the current build

The development archive is hosted at **https://vikas-movva.github.io/2d-sekiro/**.

It contains the latest playable browser build, previous builds, and dev-log entries. Each build stays in its own directory so older versions remain available as the game changes.

## Run locally

1. Open `game/project.godot` in Godot 4.8 or newer.
2. Import the project and press F6 or F5 to run `scenes/main/main.tscn`.
3. For a headless smoke run:

   ```sh
   godot --headless --path game --quit-after 60
   ```

Run the combat checks with:

```sh
godot --headless --fixed-fps 60 --path game --script res://tests/test_combat.gd
```

## Controls

| Action | Keyboard and mouse |
| --- | --- |
| Move | WASD or arrow keys |
| Aim | Mouse |
| Attack / deathblow | J or left click |
| Deflect / block | K or right click |
| Dash | L or Shift |
| Mikiri | Shift toward a thrust |
| Lock on | Q or middle click |
| Pause | Esc |
| Reset | R |

Gamepad mappings are included in `game/project.godot`.

## Repository layout

- `game/`: Godot project, scenes, scripts, assets, and tests.
- `docs/`: design, combat specification, roadmap, and decision register.
- `site/`: static GitHub Pages site and playable Web exports.
- `.github/workflows/pages.yml`: Pages deployment workflow.

## Publish a new development build

Install the export templates that match your Godot version, then choose a new build ID such as `002-live-enemy`.

```sh
BUILD=002-live-enemy
mkdir -p "site/builds/$BUILD"
godot --headless --path game --import
godot --headless --path game --export-release Web "$PWD/site/builds/$BUILD/index.html"
```

Then:

1. Add the new build to the top of the `builds` array in `site/content.js`. The first entry is featured as the latest build. Include its own `controls` and `tip` so older builds keep the correct instructions.
2. Add a matching post to the `posts` array. Posts can also exist without a build for general development notes.
3. Add a 1152 by 648 screenshot under `site/assets/` and reference it from the build entry.
4. Test `site/index.html` and `site/play.html` through a local HTTP server:

   ```sh
   python3 -m http.server 8000 --directory site
   ```

   Open `http://localhost:8000/` and play the new build. Godot Web exports do not run correctly by double-clicking their HTML file.
5. Commit and push to `main`. GitHub Actions publishes the `site/` directory to GitHub Pages.

Do not overwrite an older build directory when publishing a new version. Keeping each export intact makes the archive useful for comparing game feel and design changes over time.

## Deployment

The repository is connected to GitHub Pages with **GitHub Actions** as its source. The workflow uses the official Pages actions and publishes the static contents of `site/`. There is no JavaScript package install or site build step.
