# 2D Sekiro (Rebuild)

A top-down action game in the style of Hades II, with Sekiro's combat:
deflection and posture-breaking instead of health trading. One room, one
player, a training dummy, and one real enemy, built as a small, polished
combat prototype.

## Stack

- **Godot 4.8**, GDScript only (C# cannot export to web; web is a target)
- **Compatibility renderer** (WebGL 2 budget, designed for from day one)
- **Blender** for characters (glTF export), **Krita** for painted textures
- Real-time 3D toon-shaded characters over hand-painted 2D arenas,
  fixed orthographic top-down camera

See `DECISIONS.md` for the full reasoning, and
`docs/gemini-hades2-prototype-prompt.md` for the prototype brief.

## Open and run

Tools on Omarchy are user-local under `~/tools` (see
`~/tools/README-tools.md`); `~/tools/bin` holds `godot`, `blender`, and
`krita` symlinks.

```sh
cd ~/2d-sekiro
~/tools/bin/godot --path .            # open the editor
~/tools/bin/godot --path . --quit-after 60   # headless smoke run
```

The Godot project is the repo root: `project.godot` sits next to this file.

## Controls

| Action | Keyboard / mouse | Gamepad |
| --- | --- | --- |
| Move | WASD or arrow keys | Left stick or D-pad |
| Attack | J or left mouse button | X or RB |
| Guard (hold; tap just before impact to deflect) | K or right mouse button | LB |
| Dash (has i-frames) | Space or L | A or B |
| Interact | E | Y |
| Pause | Esc | Start |

## Combat in one paragraph

Blocking costs posture and deals no chip damage. Pressing guard within
12 frames before an enemy hit lands is a **deflect**: no posture cost to
you, heavy posture damage to the attacker. Fill an enemy's posture meter
and it breaks, opening it to the **Mortal Wound**, a lunging finisher.
The enemy's perilous thrust (red glyph) cannot be blocked or deflected;
move out of its line. Every tuning number lives in
`scripts/combat/combat_config.gd`.

## Folder layout

| Folder | Contents |
| --- | --- |
| `scenes/` | Godot scenes (`main.tscn` is the arena placeholder) |
| `scripts/` | GDScript code |
| `scripts/combat/` | Combat code and `combat_config.gd` (all tuning numbers) |
| `assets/models/` | Imported .glb character models |
| `assets/textures/` | Game-ready textures |
| `assets/audio/` | Game-ready sound and music |
| `art/` | Source art: .blend files and painted texture sources |
| `tests/` | Test scenes and scripts |
| `docs/` | Design and research documents |
| `build/` | Export outputs (gitignored) |

## Exports

Two presets in `export_presets.cfg`: **Web** (single-threaded, runs on
plain static hosting) and **Linux/X11**. Export templates for Godot 4.8
are installed under `~/.local/share/godot/export_templates/4.8.stable/`.
