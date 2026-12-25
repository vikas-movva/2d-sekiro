# Decisions

Running log of decisions for the 2D Sekiro rebuild. Newest at the bottom of
each section. If a decision is reversed, note the reversal instead of deleting
the original entry.

## Stack (settled before the rebuild started)

- **Engine: Godot 4.x, GDScript only.** No C#: Godot C# projects cannot be
  exported to the web, and a playable web build is a hard requirement.
- **Renderer: Compatibility (gl_compatibility), from day one and never
  switched.** The web build is WebGL 2 under Compatibility, so every visual
  is designed inside that budget. No ray tracing, SSAO, screen-space
  reflections, real-time GI, TAA, AI upscalers, frame generation, volumetric
  fog, depth of field, motion blur, chromatic aberration, or film grain.
  Occlusion is baked into textures instead of screen-space effects.
- **Presentation: the Hades II method.** Real-time 3D characters with
  hand-painted textures and a two-tone toon shader (one flat base tone, one
  hard shadow tone, plus a Fresnel rim) standing in hand-painted 2D arenas,
  under a fixed orthographic top-down camera tilted roughly 50-60 degrees.
  One directional light with shadows, plus soft ambient. No other dynamic
  lights.
- **Characters** are modeled in Blender (roughly 1,500-4,000 triangles),
  exported as glTF (.glb), with the art carried by the painted texture:
  flat color blocks, baked/painted ambient occlusion, dark painted line work.
- **Combat is Sekiro's**: deflection and posture-breaking over health
  trading. Every tuning number lives in `scripts/combat/combat_config.gd`;
  tuning never requires code edits.
- **The finisher is called Mortal Wound.** (Not "deathblow".)
- **There is no Mikiri counter mechanic.** The enemy's perilous thrust
  cannot be blocked or deflected and has no counter; the only answer is
  movement.
- **Animation** is driven by AnimationTree state machines with Call Method
  tracks for hitbox/deflect-window timing. Combat hitboxes are code-defined
  shapes switched on during active frames, never derived from meshes or
  bones. Movement is code-driven with in-place animations; root motion only
  on the dash and the mortal wound lunge.

## Scaffold choices (2026-12-24)

- **The Godot project lives at the repo root**: `project.godot` is at
  `~/2d-sekiro/project.godot`, so the clone *is* the project. Open it with
  `godot --path ~/2d-sekiro`.
- **Viewport 1152x648, stretch mode `canvas_items`, aspect `expand`.**
  The 3D view renders at native window resolution while the HUD scales;
  `expand` avoids letterboxing the fixed-camera arena on wider screens.
- **Physics pinned to 60 ticks/second** in project.godot, because all combat
  frame data in combat_config.gd is expressed in 60 fps frames.
- **Input map** (created in ProjectSettings so it is data, not code):
  move_left/right/up/down, attack, guard, dash, interact, pause. Keyboard
  first (WASD + arrows, J / left mouse attack, K / right mouse guard,
  Space / L dash, E interact, Esc pause), plus basic gamepad bindings
  (left stick + D-pad, X/RB attack, LB guard, A/B dash, Y interact,
  Start pause).
- **Main scene placeholder** (`scenes/main.tscn`): Node3D root, one
  shadow-casting DirectionalLight3D, a WorldEnvironment with a soft ambient
  color, a 30x30 ground plane with a plain material and a matching static
  collision body, and a locked orthographic Camera3D (size 16) tilted about
  55 degrees. This is the empty arena the painted background will replace.
- **Exports** go to `build/` inside the repo (gitignored): `build/web/` for
  the Web preset, `build/linux/` for Linux/X11. The Web preset is
  single-threaded (`variant/thread_support=false`) so the build runs from
  plain static hosting such as GitHub Pages with no COOP/COEP headers.
- **Tools are user-local on Omarchy** under `~/tools` (Godot 4.8, Blender
  5.3.1, Krita 5.3.5 AppImage); see `~/tools/README-tools.md`. Nothing was
  installed system-wide.

## Pass 1 · Ember Court

Kept the installed official stable 4.8 and matching templates. Locked the
viewport aspect to keep so the whole ring remains visible. The camera
looks 55 degrees from vertical. Four lantern footprints and four rails
bound the arena. A layered vector placeholder uses hand-authored paths
and seeded brush placement for the canopy, tile wear and leaf litter.
Repaint with `python art/court.py | rsvg-convert -w 2304 -h 2304 >assets/textures/court.png`.
This is a digital illustration assembled in code, not a freehand painting.
Ignore site, source art and evidence in Godot to avoid repacking old builds.

## Pass 2 · Heron

The first desktop capture revealed the scaffold camera and sun pointed
up. Corrected the basis signs and rechecked the view. Use 2x MSAA and
mipmaps. Seven rigid bone groups keep silhouettes crisp. The ivory hat,
teal coat and scarlet sash distinguish Heron. Blender Python paints a
1024 square panel atlas procedurally with hems, folds and ink motifs,
then saves it in texture paint mode. Rebuild with
`blender -b -noaudio --python art/forge.py -- heron`.
Use the same atlas for both rigs. Blender scripts are offline art tools.
Godot advances the AnimationTree on physics ticks and eases yaw and bank.

## Pass 3 · Training

Hold attack to chain or tap with an input buffer. Auto-face the nearest
target in reach. Guard opens for ticks 1–12 inclusive, with no automatic
retrigger after recoil. A guard pressed after contact cannot undo damage.
Manual AnimationTree advancement lets hitstop suspend both motion and
events. A zero-time evaluation on state entry removes a one-tick delay
found by the tests. Dash and execution extract the authored Root motion
and scale it to the distance allowed by collision. A stationary straw post
uses primitive meshes. E rebuilds the room. Eight original transient effects
were synthesized offline with `godot --headless -s art/foley.gd`.

## Pass 4 · Warden

The Warden waits until Heron gets within 4.5 units, leaving practice safe.
Once engaged it pursues without a leash. The right side is the invitation
to duel. The cycle is cut, return cut, heavy, thrust. Windup and active
attacks guard light strikes for reduced posture pressure. Recovery leaves
the Warden exposed. The sword flashes seven ticks before impact. A red
diamond, painted line and metallic squeal announce a locked thrust.
Posture damage for clean pokes is smaller against armor than straw.
A separate win condition lets players skip practice. The test bot reacts
only to visible cues. The faster headless tests skip audiovisual playback.
Run the Blender command from pass 2 with warden to export the second rig.

## Pass 5 · Distribution

Use the existing Linux x86-64 preset and single-thread Web preset with
tests excluded. Keep ZIPs local and place the exact static files in
site/builds/004-ember-court for the existing Pages workflow. Preserve
older builds. No push or deployment. The input map in the original
project binds RB or RT for guard, X for attack, A for dash, and Start
for pause. Those bindings supersede the earlier notes. Use Chromium
with SwiftShader to test WebGL 2 on a plain local HTTP server. Browser
automation is test tooling only. Desktop captures use Wayland. An
absolute capture path is needed for the exported Linux executable.

## Controller playtest

Keep existing guard and dash bindings. Add left shoulder and east face button as alternatives. Use a 22% radial stick deadzone for analog movement. Use the last active device for prompts and pause on its disconnection. Use the existing private Tailscale network and Serve over HTTPS on Linux, restricted to the static game directory. The Mac plays through a browser. No public hosting or firewall change. Stop the playtest on the host with `sudo tailscale serve --https=443 off`.

## Target lock

Keep the fixed camera and screen-relative movement. Lock prioritizes the
engaged Warden, otherwise the nearest living target. Cycling wraps in
screen order across the living target list, including the practice post.
One horizontal flick selects one target, rearming near neutral. Committed
attacks keep their original trajectory. Death clears selection.

## Combat-first revision

The current scope supersedes the earlier visual direction. The room is a
plain one-unit grid. Remove the four prop colliders with the painted art,
keep the perimeter and camera, and leave the existing action timing intact.
Blue, red and white distinguish player, enemy and dummy. Keep the sword
flash, lock indicator, posture meters, impact cues and warning markers for
timing feedback. No theme, story or final character designs are implied.
Keep the existing static directory name for compatibility with the private
playtest server. Older builds remain archived.

Use a single shared 65-bone CC0 training mannequin. Quaternius distributes
the [Universal Animation Library](https://quaternius.com/packs/universalanimationlibrary.html)
and the [standard pack mirror](https://github.com/WaviestSun/atelier-packs/releases/tag/characters-1)
provided the exact GLB and license checked into art/source. Both files
matched the published checksums. The Blender script strips materials,
binds an untextured blade to the right hand and adapts locomotion,
reactions and body poses. It bakes new guard, parry, slash, thrust, dash,
break and finisher keys. Rebuild from the project root with
`blender -b -noaudio --python-exit-code 1 --python art/rig.py`.

Select clips per actor. The dummy stands still and reacts, with its blade
hidden. The enemy's second cut uses the reverse stroke. Four directional
cycles blend under lock. Guard filters movement into the lower body.
At each transition we capture the currently displayed skeleton, including
interrupted blends, and fade it into the incoming pose. Exclude root motion
and events so blending never delays guard, dash distance or attack timing.

## Sword motion

Keep the three 6/4/12 player attacks and the existing enemy timings. Bake
a descending cut, rising return and overhead finish with matching end and
start poses. Use smooth curves through contact, constrain the grip relative
to the cutting plane and let the pelvis lead the shoulders. Plant the lead
ankle and the ball of the rear foot with two-bone leg IK in Blender. This
keeps the footwork inexpensive on WebGL. The target still takes damage
from the existing arc test.

For immediate chains, fade out the remaining difference between poses.
For delayed taps that enter a cut with the hand turned more than 35 degrees
from its starting orientation, use the whole player startup to reposition.
As the gap grows from 65 to 155 degrees, reduce easing to avoid cramming
most of a large turn into the middle frames. Face the dummy at spawn to
avoid a turn during the first strike. The dash distance test now supplies
a direction clear of the dummy.

## Practice sword proportions

Give both fighters the same 90 cm blade, 23 cm handle and 20 cm guard.
The previous 1.72 m weapon was nearly the height of the 1.83 m mannequin.
The 1.13 m replacement stays centered in the fist. Move the training dummy
along its original approach line from 2.24 m to 1.68 m away so a stationary
opening cut reaches the dummy. Keep the existing hitboxes and timings.
Test the weapon span and the direction of the extended hand separately so
the contact test no longer assumes a particular blade length.

## White brush trails

Record world-space sword positions after animation blending and root motion.
Each armed fighter draws one translucent strip with a tapered white core
and uneven bristles. Keep the grain fixed to the stroke and use combat
ticks for fading so pause and hitstop hold the image. Keep the trail for
eight ticks with 82% maximum alpha. Use a narrower line from release to
impact for the thrust and finisher to avoid a hook from the wrist turn.
Leave the training dummy, locomotion and defensive actions clear. The
effect has no influence on hit detection, timing, reach or damage.

## Duel pacing

Choose attacks from distance, flanking, guard duration, recent pressure,
posture and the last exchange. Keep commitment and active frames protected.
Allow early interruptions, show OPEN during longer punish windows and
stagger for 18 ticks on a clean hit. Two consecutive staggers force a
guard until the enemy completes a strike. A posture break supersedes guard.
Give posture 2.25 seconds before recovery at 1.5–5 per second on both sides.
Show enemy health in red above gold posture. Normalize the blended joint
rotations to prevent drift on repeated interruptions.

## Sword handling and directional step

The [front and side stance photographs](https://kenshi247.net/blog/2016/03/15/march-book-project-5/)
informed the centered weapon, bent elbows and level head. I sampled
[Clément Bucco-Lechat’s 2013 Kasahara Cup footage](https://commons.wikimedia.org/wiki/File:Kasahara_Cup_2013_-_20130929_-_Combat_Kendo_9.webm)
at four frames per second around 00:25–00:31 to study the shift from
close guard to rapid separation. I also consulted the [Chiba demonstration
notes](https://industrykendo.com/Articles/Chiba_Sensei_Perfect_Master.pdf)
for hand placement and recovery. The animation adapts these references to a
fast game. No reference footage or photographs are game assets.

Both fighters take a two-handed middle guard with the right foot leading.
Keep the overall 1.13 m weapon by giving 26 cm to the grip and 87 cm to the
blade. Space the hands 13.4 cm apart. Solve both arms toward the hilt when
baking, then correct the rear palm after blending in Godot. Plant the
right foot and pivot on the rear toes during cuts. Dash in four directions
relative to facing over 22 ticks with a push, passing step and catch. The
first ten ticks retain protection. Distance drops from 3.1 to 2.55 units.

Remember the previous opener on room restart. If the same approach would
produce the same opener, change the first move. The enemy still decides
before the warning begins. Refreshing the page clears this memory.
