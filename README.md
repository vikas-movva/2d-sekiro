# Combat Prototype

You control the blue mannequin. Hold **J** or **X** near the white training dummy to practice breaking posture and finishing. Walk right to fight the red enemy. Press **E** or **Y** to reset.

![Combat prototype](evidence/web.png)

## Play

Open [project.godot](project.godot) in the standard Godot editor and press F5. For Linux x86-64 run `./build/linux/2d-sekiro.x86_64` with the matching PCK beside it. Locally built ZIPs are in `build/`. The tracked browser build runs on any static server. From the repository root run the following and open [the local game](http://localhost:8000/builds/004-ember-court/).

```sh
python3 -m http.server 8000 --bind 127.0.0.1 --directory site
```

Click inside the game to focus it and enable sound. The game uses the Compatibility renderer and requires WebGL 2 in a browser.

| Action | Keyboard or mouse | Xbox layout |
|---|---|---|
| Move | WASD or arrows | Left stick or D-pad |
| Attack, chain, finish | J or left click | X |
| Guard or deflect | K or right click | LB, RB or RT |
| Dash | Space or L | A or B |
| Toggle lock | Q or middle click | Right stick click (R3) |
| Cycle while locked | Z / C or mouse wheel | Flick right stick left / right |
| Restart room | E | Y |
| Pause or resume | Escape | Start |

A turquoise ring marks the locked target. Lock selects the nearest target during practice and prioritizes the enemy after engagement. Movement stays screen-relative so you can strafe and dash sideways. Return the stick to center between flicks. Tune the stick thresholds with `CYCLE_FLICK` and `CYCLE_RELEASE`.

The red bar is your health. Gold tracks posture. Hold guard for zero chip damage. Release and tap guard again at each white flash to deflect. Expect two quick cuts and a slower heavy blow. When a **red diamond** appears, step or dash sideways out of the thrust line. The enemy guards through windup and impact. Punish recovery with a light strike. At full posture a **red circle** marks the opening. Attack within reach to lunge and finish.

## Tune

Edit [combat_config.gd](scripts/combat/combat_config.gd). Frame counts use 60 physics ticks per second. Positions, ranges and speeds use Godot world units. All directions are relative to the screen. When unlocked, attack automatically faces the nearest living target in reach.

| System | Constants and defaults |
|---|---|
| Position and movement | `PLAYER_START`, `DUMMY_START`, `ENEMY_START`, `SPEED` 5.8, `BODY_RADIUS` 0.42, `TURN_RATE` 18, `GUARD_SPEED` 0.42 multiplier |
| Light attacks | `ATTACK_*` gives 3 swings of 6 startup, 4 active, 12 recovery. Each deals 8 HP within 2.45 and 69° either side. `INPUT_BUFFER` 9 and `COMBO_GRACE` 16 support taps. Holding repeats. |
| Defense | `DEFLECT_WINDOW_FRAMES` 12, `DEFLECT_POSTURE_DAMAGE_TO_ATTACKER` 30, `BLOCK_POSTURE_COST` 18, `PARRY_ANIM_FRAMES` 8. A block bypasses health damage entirely. |
| Dash | `DASH_*` gives 3.1 units over 15 ticks, protected for 10, then 20 cooldown after the dash. |
| Posture | `POSTURE_MAX` 100. `HIT_POSTURE_COST` 25 against the player or dummy. `ENEMY_HIT_COST` 10, `ENEMY_GUARD_COST` 4. `POSTURE_RECOVERY_*` gives 5–12 per second after 1 second without pressure. |
| Health and stun | `*_MAX_HEALTH` 100 each, `HURT_FRAMES` 13, `PLAYER_BREAK_FRAMES` 60, `BREAK_FRAMES` 150 for targets. |
| Enemy | `WAKE_DISTANCE` 4.5, `ENEMY_SPEED` 3.35, `STRIKE_DISTANCE` 1.88, `BACKSTEP_DISTANCE` 1.22. `ENEMY_PATTERN` and `ENEMY_RECOVERY` pair each beat with 5, 31, 39, 44 recovery ticks. `ENEMY_*_STARTUP_FRAMES` gives 18, 18, 28, 30. `FLASH_LEAD` 7, `ENEMY_ACTIVE` 5. |
| Enemy hits | `ENEMY_RANGE` 2.64, `ENEMY_HALF_ANGLE` 65°, `THRUST_LENGTH` 3.48, `THRUST_RADIUS` 0.55. `ENEMY_ATTACK_DAMAGE`, `HEAVY_DAMAGE`, `THRUST_DAMAGE` deal 10, 23 and 28. |
| White sword trails | `TRAIL_FRAMES` 8 ticks of history and `TRAIL_OPACITY` 0.82 maximum alpha. [Watch the combo](evidence/trails.mp4). |
| Impact and finish | `HITSTOP_*` 2 normal, 3 deflect, 10 finish. `MORTAL_RANGE` 3.65, `MORTAL_STARTUP` 9, `MORTAL_RECOVERY` 12, `MORTAL_WOUND_DAMAGE` 9999, `MORTAL_SHAKE` 0.12. |

## Rebuild and test

Use the matching standard 4.8 templates. On this machine add `~/tools/bin` to PATH. The shared [mannequin](assets/models/mannequin.glb) is ready to import. It uses the [Quaternius Universal Animation Library](https://quaternius.com/packs/universalanimationlibrary.html) under [CC0](art/source/License.txt). To rebake the rig, run `blender -b -noaudio --python-exit-code 1 --python art/rig.py` before importing in Godot. The Blender script is an offline build tool. All runtime code uses GDScript and Godot shaders.

`BLEND_FRAMES` and `STRIKE_BLEND_FRAMES` control the time spent blending from the previous pose. For delayed attacks, `CUT_EXTEND_ANGLE` sets when the blend can use the whole startup. `CUT_LINEAR_START` and `CUT_LINEAR_END` control how much easing is removed for larger wrist turns. All three thresholds use degrees. The combat frame data above controls contact timing independently. [Compare the sword sizes](evidence/sword-size.mp4). [Watch the scripted duel](evidence/duel.mp4).

```sh
export PATH="$HOME/tools/bin:$PATH"
godot --headless --import
godot --headless --quit-after 60
godot --headless --fixed-fps 60 -s tests/animation.gd
godot --headless --fixed-fps 60 -s tests/swing.gd
godot --headless --fixed-fps 60 -s tests/trail.gd
godot --headless -s tests/move.gd
godot --headless --fixed-fps 60 -s tests/lock.gd
godot --headless -s tests/core.gd
godot --headless --fixed-fps 60 -s tests/duel.gd
godot -s tests/live.gd
godot --fixed-fps 60 --write-movie /tmp/combo.avi -s tests/combo.gd
mkdir -p build/web build/linux
touch build/.gdignore
godot --headless --export-release Web
godot --headless --export-release Linux/X11
```

For the browser smoke test serve the repo root on loopback port 8765 and run `node tests/web.cjs site/builds/004-ember-court/` with playwright-core and Chromium installed. The test records screenshots for inspection. See the [verification report](REPORT.md).

## Controller playtest

Open the HTTPS playtest in a focused browser tab, click inside the game and press a pad button. Left stick tilt controls speed. D-pad movement stays at full speed. On PlayStation use Square to attack, L1 to deflect, Cross to dash, Triangle to reset and Options to pause. The HUD detects common PlayStation names and defaults to Xbox labels for other pads. If your active controller disconnects the room pauses. Reconnect and press Start or Options to resume.

Run `godot --headless --fixed-fps 60 -s tests/controller.gd` for simulated input checks. Use `node tests/gamepad-web.cjs <game-url>` with playwright-core and Chromium to capture the controller HUD and pause overlay.
