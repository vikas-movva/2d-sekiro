// Site content. The first build in the array is the one embedded on the page.
window.SEKIRO_DATA = {
  builds: [
    {
      id: "004-rebuild-scaffold",
      number: "004",
      title: "Rebuild scaffold",
      date: "2026-12-24",
      summary: "The from-scratch rebuild begins: a new Godot 4.8 project, real-time 3D characters over painted backgrounds in the Hades II approach. This build is the scaffold only, an empty arena scene running in the browser.",
      image: "assets/build-004.png",
      path: "builds/004-rebuild-scaffold/index.html",
      tip: "Nothing to fight yet: this is the empty arena scaffold of the rebuild. The controls below are the input map registered in the project; the combat prototype is the next step.",
      controls: [
        { action: "Move", keys: ["WASD", "arrows"], pad: "left stick / D-pad" },
        { action: "Attack", keys: ["J", "left click"], pad: "X" },
        { action: "Guard", keys: ["K", "right click"], pad: "RT" },
        { action: "Dash", keys: ["Space", "L"], pad: "A" },
        { action: "Interact", keys: ["E"], pad: "Y" },
        { action: "Pause", keys: ["Esc"], pad: "Start" }
      ],
      changes: [
        "New project from scratch: Godot 4.8, GDScript, Compatibility renderer, real-time 3D characters over painted 2D backgrounds in the Hades II approach.",
        "Combat design carried over in one config file: 3-hit combo frame data, a 12-frame deflect window, posture as the primary kill path, the finisher renamed Mortal Wound, and no Mikiri counter.",
        "This build is the scaffold: one empty arena room with a shadow-casting directional light and a tilted orthographic camera, exported single-threaded so it runs on GitHub Pages."
      ]
    },
    {
      id: "003-telegraph-guard",
      number: "003",
      title: "Telegraphs and the held guard",
      date: "2026-12-17",
      summary: "The playtest round: every enemy windup shows its real hitbox filling up, guard is now hold-to-block, perilous attacks cannot be blocked at all, and the Mikiri is a dash into the thrust.",
      image: "assets/build-003.png",
      path: "builds/003-telegraph-guard/index.html",
      tip: "Watch the red shape on the floor during a windup: it is the attack's real hitbox, and the hit lands when it fills. Perilous attacks cannot be deflected or blocked; dash INTO the thrust to Mikiri it, dash through the sweep. Hold K to keep blocking after the deflect window; turtling makes the dummy faster and meaner.",
      controls: [
        { action: "Move", keys: ["WASD", "arrows"], pad: "left stick" },
        { action: "Aim", keys: ["mouse"], pad: "right stick" },
        { action: "Attack / deathblow", keys: ["J", "left click"], pad: "X" },
        { action: "Deflect / hold to block", keys: ["K", "right click"], pad: "RT" },
        { action: "Dash / Mikiri", keys: ["L", "Shift"], pad: "B" },
        { action: "Lock on", keys: ["Tab", "middle click"], pad: "RB" },
        { action: "Flask", keys: ["Q"], pad: "D-pad up" },
        { action: "Pause", keys: ["Esc"], pad: "View" },
        { action: "Reset", keys: ["R"], pad: "Start" }
      ],
      changes: [
        "Hitbox telegraph: during an enemy windup the attack's actual hitbox fills from 0 to 100 percent on the floor, and the hit resolves when the fill completes. In a combo, only the first swing shows it; learn the rhythm for the rest.",
        "Hold to block: a press opens the 0.16 second deflect window, and holding past it blocks continuously with no posture decay. Blocking a full combo in one hold works now.",
        "Block-punish: hold block and wait in front of the phase 5 dummy and it speeds up, shortens its recoveries, and reaches for its perilous attacks. Turtling is the most punished way to play.",
        "Perilous attacks are truly unblockable: guarding a thrust is an open hit. The Mikiri counter only fires when you dash toward the incoming thrust; dashing away or sideways does not count.",
        "The enemy deflect works in real play now: land three hits on the dummy's guard and the fourth is deflected, with a riposte behind it, even under attack spam.",
        "Presentation: sprite effects for deflects, blocks, swings, the posture break and the deathblow; sampled sound effects for the deflect family, blocks, hits, whooshes and the deathblow; the staggered diamond marker is gone; physics runs on a fixed clock so timing is identical at any refresh rate."
      ]
    },
    {
      id: "002-combat-feel",
      number: "002",
      title: "Combat feel",
      date: "2026-12-17",
      summary: "Nine feel passes on the duel: the dummy teaches in five phases, deflects and ripostes, and punishes hanging back.",
      image: "assets/build-002.png",
      path: "builds/002-combat-feel/index.html",
      tip: "Press K as the blade lands: a late press still blocks, but costs posture. Red attacks can't be blocked. Dash through a sweep; deflect a lunge for a Mikiri.",
      controls: [
        { action: "Move", keys: ["WASD", "arrows"], pad: "left stick" },
        { action: "Aim", keys: ["mouse"], pad: "right stick" },
        { action: "Attack / deathblow", keys: ["J", "left click"], pad: "X" },
        { action: "Deflect / block", keys: ["K", "right click"], pad: "RT" },
        { action: "Dash", keys: ["L", "Shift"], pad: "B" },
        { action: "Lock on", keys: ["Tab", "middle click"], pad: "RB" },
        { action: "Flask", keys: ["Q"], pad: "D-pad up" },
        { action: "Pause", keys: ["Esc"], pad: "View" },
        { action: "Reset", keys: ["R"], pad: "Start" }
      ],
      changes: [
        "Teaching phases 1 to 5: the dummy adds moves only after you show the answer. R restarts at phase 1; dying and retrying keeps your phase.",
        "Pressure: stay out of range for 2.5 seconds and the dummy's posture stops recovering while it closes in. Only contact ends it.",
        "Phase 5: after you land three hits on its guard, the dummy deflects the next swing and ripostes.",
        "Delayed and quickened combo beats that punish rhythm-mashing deflects.",
        "Healing flask on Q (D-pad up on a pad): three charges, refilled only when you die.",
        "A 3 second deathblow window after a posture break, defeat callouts that name the missed answer, a kill streak counter, trauma shake, and sound cues per event."
      ]
    },
    {
      id: "001-combat-prototype",
      number: "001",
      title: "Combat prototype",
      date: "2026-12-15",
      summary: "Deflects, posture, a three-hit combo, dash, lock-on, and a training dummy that fights back.",
      path: "builds/001-combat-prototype/index.html",
      controls: [
        { action: "Move", keys: ["WASD", "arrows"] },
        { action: "Attack", keys: ["J", "left click"] },
        { action: "Deflect", keys: ["K", "right click"] },
        { action: "Dash / Mikiri", keys: ["L", "Shift"] },
        { action: "Lock on", keys: ["Q", "middle click"] },
        { action: "Pause", keys: ["Esc"] },
        { action: "Reset", keys: ["R"] }
      ]
    },
    {
      id: "000-scaffold",
      number: "000",
      title: "Scaffold",
      date: "2026-12-12",
      summary: "The first runnable scene: a rectangle that runs and jumps.",
      path: "builds/000-scaffold/index.html",
      controls: [
        { action: "Move", keys: ["A / D", "left / right arrows"] },
        { action: "Jump", keys: ["Space", "up arrow"] }
      ]
    }
  ]
};
