// Site content. The first build in the array is the one embedded on the page.
window.SEKIRO_DATA = {
  builds: [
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
