window.SEKIRO_DATA = {
  builds: [
    {
      id: "001-combat-prototype",
      number: "001",
      title: "The first duel",
      milestone: "M1 + M2: combat prototype",
      date: "2026-12-15",
      summary: "A playable combat sandbox built around deflects, posture pressure, and a training dummy that fights back.",
      image: "assets/build-001.png",
      path: "builds/001-combat-prototype/index.html",
      postId: "001-the-first-duel",
      tip: "Tap deflect as an attack lands. A late press still blocks, but costs posture. Red attacks cannot be blocked. Dash toward a thrust to Mikiri.",
      controls: [
        { action: "Move", keys: "WASD / arrow keys" },
        { action: "Attack", keys: "J / left click" },
        { action: "Deflect", keys: "K / right click" },
        { action: "Dash / Mikiri", keys: "L / Shift" },
        { action: "Lock on", keys: "Q / middle click" },
        { action: "Pause / reset", keys: "Esc / R" }
      ],
      tags: ["Deflect", "Posture", "Combo", "Training dummy"],
      changes: [
        "Three-hit light combo with directional input, hit-stop, and cancel rules.",
        "Deflect-first defense with a block fallback, posture damage, and deathblow finishers.",
        "Training dummy with sweeps, thrusts, and clearly telegraphed perilous attacks.",
        "Mikiri counter, dash, lock-on, hit flashes, particles, camera shake, and procedural sound.",
        "Combat HUD, pause menu, quick reset, and gamepad mappings."
      ],
      limitations: [
        "One training arena and one enemy.",
        "Placeholder geometry and sound.",
        "No healing, resurrection, progression, or level flow yet.",
        "Keyboard or gamepad required; there are no touch controls."
      ]
    },
    {
      id: "000-scaffold",
      number: "000",
      title: "First steps",
      milestone: "M0: runnable scaffold",
      date: "2026-12-12",
      summary: "The original Godot scaffold: a rectangular player, a platform, and working run and jump input.",
      image: "assets/build-000.png",
      path: "builds/000-scaffold/index.html",
      postId: "000-first-steps",
      tip: "This is a side-view movement test. Run with A and D or the left and right arrow keys. Jump with Space or the up arrow. Combat was not implemented yet.",
      controls: [
        { action: "Move", keys: "A / D or left / right arrows" },
        { action: "Jump", keys: "Space / up arrow" }
      ],
      tags: ["Run", "Jump", "Input", "Godot scaffold"],
      changes: [
        "Godot project boots directly into a runnable main scene.",
        "Side-view player movement with gravity and a jump.",
        "Keyboard input map and a fixed 60 Hz physics tick.",
        "Initial design, combat, roadmap, and decision documents."
      ],
      limitations: [
        "No combat, enemies, health, or posture.",
        "One rectangular player and one platform.",
        "Placeholder colors and no sound."
      ]
    }
  ],
  posts: [
    {
      id: "001-the-first-duel",
      buildId: "001-combat-prototype",
      date: "2026-12-15",
      label: "Build release",
      title: "The first playable duel",
      summary: "The project moves from a runnable scaffold to a combat prototype with a complete defensive and offensive loop.",
      sections: [
        {
          heading: "A fight instead of a feature list",
          paragraphs: [
            "Build 001 is the first browser release of 2D Sekiro. It is a small arena where the important parts of a duel can be tested together: movement, attack commitment, deflect timing, posture pressure, and finishers.",
            "The training dummy can pressure the player with ordinary attacks and perilous moves. Red attacks demand a different response, and thrusts can be answered with a Mikiri counter. The goal is to make reading the opponent as useful as attacking quickly."
          ]
        },
        {
          heading: "What is in the build",
          paragraphs: [
            "The player has a three-hit light combo, a short dash, lock-on, and a defensive button that rewards a well-timed press with a deflect while still allowing a later block. Hits use brief hit-stop, trails, particles, camera movement, and sound to make contact readable."
          ],
          list: [
            "Player health and posture, plus a posture bar above the enemy.",
            "Posture-break finishers and a mikiri opportunity against thrusts.",
            "Pause and reset controls for repeat practice.",
            "Keyboard and gamepad support."
          ]
        },
        {
          heading: "What comes next",
          paragraphs: [
            "This is still a combat sandbox, not a vertical slice. The next milestones replace the dummy with a live enemy, add death and resurrection, and give the fight a beginning and an end. Later builds will stay in this archive so the changes remain easy to compare."
          ]
        }
      ]
    },
    {
      id: "000-first-steps",
      buildId: "000-scaffold",
      date: "2026-12-12",
      label: "Build release",
      title: "A runnable starting point",
      summary: "Before the duel, the project needed a clean boot, a player, and input that could be exercised in an engine scene.",
      sections: [
        {
          heading: "Prove the project can run",
          paragraphs: [
            "Build 000 is the original M0 scaffold, preserved from commit 2c64fc4. It is intentionally plain: a yellow rectangle, a dark platform, and just enough physics to move and jump.",
            "This snapshot establishes the Godot project, the main scene, the keyboard input map, and the initial design documents. It is a starting line, not a combat demo."
          ]
        },
        {
          heading: "What this snapshot contains",
          paragraphs: [
            "The player moves left and right with A and D or the arrow keys. Space and the up arrow jump. Gravity and collision keep the rectangular player on the platform."
          ],
          list: [
            "A clean project boot into the main scene.",
            "A fixed 60 Hz physics update.",
            "Run and jump input.",
            "The first roadmap and combat design notes."
          ]
        },
        {
          heading: "What changed after this",
          paragraphs: [
            "Build 001 replaces the side-view movement test with a top-down arena and introduces the combat loop. Keeping this earlier export online makes that change easy to see: the project moves from proving basic input to testing how a fight feels."
          ]
        }
      ]
    }
  ]
};
