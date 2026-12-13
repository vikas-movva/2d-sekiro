# game/

The Godot 4.8 project for 2D Sekiro. project.godot here is the res:// root.

## Folder map

- scenes/main/ — the runnable main scene (level holder)
- scenes/player/ — player scene; scripts/player/ holds its controller
- scenes/enemies/ — enemy scenes
- scenes/combat/ — combat prefabs: hitboxes, hurtboxes, deathblow markers
- scenes/levels/ — level scenes
- scenes/ui/ — HUD: health, posture bars, resurrection prompt
- scripts/enemies/ — enemy behavior
- scripts/combat/ — shared combat logic: damage, posture, deflect resolution
- scripts/state/ — state machine shared by player and enemies
- scripts/ui/ — HUD logic
- assets/sprites/, assets/audio/, assets/fonts/ — imported resources
- shaders/ — visual effects
- tools/ — one-shot dev scripts, run via `godot --headless --path . --script res://tools/<name>.gd`

## Key rules

- GDScript uses tab indentation, no exceptions (mixed indentation is a parse error).
- Write .tscn files directly for anything with scripts, colors, or polygon points; the MCP create_scene and add_node tools only handle skeletons and plain properties (see godot-mcp skill).
- Gameplay code reads input actions only (move_left, move_right, jump, attack, deflect, dash, lock_on, interact, heal, resurrect, pause). Never poll raw keycodes. To add or rebind actions, edit tools/setup_input.gd and re-run it.
- Verify every change: `godot --headless --path . --quit-after 60` — clean exit, no errors, the "2D Sekiro player ready" line printed.

## Anti-patterns

- The .godot/ cache directory is gitignored; *.uid files are committed (stable resource IDs).
- No behavior in main.tscn beyond composition; logic lives in scripts.
- No assets copied from outside assets/; imported resources keep their import files in git.
