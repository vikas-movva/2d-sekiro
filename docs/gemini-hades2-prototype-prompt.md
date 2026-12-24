# Prompt for Gemini: Hades II-Feel Combat Prototype

Copy everything below the line into the Gemini agent.

---

You are building a game prototype for me. Build it in passes, verify each pass by actually running the game, and report what you verified with real output (logs, test results, screenshots), never claims alone. If a step fails, fix it before moving on. Work only with free and open-source tools. Do not buy assets, do not use paid services, and do not ask me questions mid-build: make reasonable choices, record them in a DECISIONS.md file in the project root, and keep going.

## The goal

A playable combat prototype with the feel of Hades II crossed with Sekiro: a fixed top-down camera, real-time 3D characters with a hand-painted look standing in a painted 2D arena, and fast melee combat built on deflection and posture-breaking rather than health trading. One room, one player character, one training dummy, one real enemy. Small, polished, and fun to fight in. That is the whole scope.

## The stack (non-negotiable)

- Godot 4 (latest stable 4.x) with GDScript only. No C#: Godot C# projects cannot export to the web, and web is a required target.
- Compatibility renderer, chosen on day one and never switched. The web build is WebGL 2 under Compatibility, so design every visual inside that budget.
- Blender for the 3D characters, exported as glTF (.glb) into Godot.
- Targets: desktop (run in the editor and as an exported build) and Web (single-threaded export, no custom server headers needed, must work when hosted on GitHub Pages).
- Version control: git, one commit per working pass, commit messages that say what changed and what was verified.

## The look (Hades II method, not Hades I)

Hades II uses real-time 3D characters over hand-painted 2D environments. Reproduce that method:

- Characters: low-poly Blender models (roughly 1,500 to 4,000 triangles each) with hand-painted textures. The texture does the artistic work: flat color blocks, ambient occlusion baked or painted into the texture, and dark painted line work on the texture to suggest ink outlines. Build one character texture at 1024x1024 in a paint program or in Blender's texture paint mode.
- Shading: a toon shader with exactly two tones per material (one flat base tone, one hard-edged shadow tone) plus a Fresnel rim term so silhouettes separate from the background. In Godot, write a custom spatial shader with a banded light() function, or use StandardMaterial3D's toon diffuse/specular modes if they hold the two-tone look. One directional light with shadows turned on, plus a soft ambient. No other dynamic lights.
- The arena: a single hand-painted background (one large painted image on a ground plane, painted digitally at 2048x2048 or larger; a well-composed placeholder painting in the same style is acceptable for the prototype) with invisible 3D collision for walls and props. Paint its lighting and contact shadows into the image itself.
- Camera: orthographic, fixed position and angle (tilted roughly 50 to 60 degrees from vertical, looking down at the arena), no rotation, slight follow of the player within the room if the room is larger than the screen, otherwise locked.
- Effects discipline: GPU particles for deflect sparks, hit bursts, and dust. A short glow (bloom) on emissive accents and the deflect flash only. MSAA if it holds on the web export, otherwise FXAA.
- Explicitly forbidden, do not use or add: ray tracing, SSAO, screen-space reflections, real-time global illumination, TAA, AI upscalers, frame generation, volumetric fog, depth of field, motion blur, chromatic aberration, film grain. The renderer cannot do most of these on web and the look does not need them. Bake occlusion into textures instead of reaching for screen-space effects.

## Combat design (Sekiro rules)

The fight is a rhythm duel. Implement exactly these systems, with every number in one config file (combat_config.gd or a config resource) so tuning never requires code edits:

- Player moves in 8 directions relative to the screen, code-driven movement with in-place animations (root motion only on the dash and the mortal wound lunge).
- Light attack: a 3-hit combo, each swing defined by startup, active, and recovery frames. Suggested starting values at 60 fps: startup 6, active 4, recovery 12.
- Guard: hold to block. Blocking a hit costs the player posture and a little chip damage is NOT allowed: blocked hits deal zero health damage but posture damage.
- Deflect: pressing guard within a short window just before an enemy hit lands (starting value: 12 frames, 0.2 seconds) is a deflect instead: zero posture cost to the player, large posture damage to the attacker, a bright steel ring sound, a spark burst, and 3 frames of hitstop. Deflecting is the core skill; make it feel excellent.
- Posture: every combatant has a posture meter. Blocking and getting hit raise it; it recovers over time, faster at high health. At 100 percent posture, the combatant is posture-broken: stunned and open.
- Mortal Wound: attacking a posture-broken enemy performs a mortal wound: a lunging finisher that kills it, with a red marker shown over a broken enemy to signal the opening.
- Perilous attack: the enemy has one unblockable thrust, signaled by a red glyph and a distinct sound before it strikes. It cannot be blocked or deflected. There is no counter for it: the only answer is movement, dashing or stepping out of its line before it lands.
- Dash: quick step with invulnerability frames (starting value: 10 frames of i-frames inside a 15-frame dash), small cooldown, usable to reposition and to get clear of attacks that cannot be blocked or deflected.
- Enemy AI: one enemy with a small moveset (a 2-hit combo, a single heavy slash, the perilous thrust), clear telegraphs on every attack (a visible windup pose, a brief white flash on the weapon at the moment of commitment, and the red glyph for the perilous attack), and punish windows after its combos where it recovers and can be hit freely. It should approach, keep its spacing, and attack on a readable rhythm, not randomly.
- Training dummy: does not move or attack; it has posture and can be posture-broken and finished with a mortal wound, so the player learns the loop safely.
- Player health and enemy health exist, but posture is the primary kill path against the real enemy: tune it so a player who only blocks and pokes wins slowly, and a player who deflects wins fast.
- Game feel: hitstop on hits and deflects, a small screen shake on the mortal wound only, impact spark particles, and sound: a whoosh for swings, a dull thud for blocks, a bright steel-on-steel ring for deflects, a heavy stinger for the posture break and the mortal wound. Synthesize these sounds with free tools or generate them in code; do not ship silence and do not use copyrighted audio.
- HUD: player health bar, player posture bar, enemy posture bar over the enemy, and the mortal wound marker. Minimal, readable at a glance.

## Animation

- Build the player and enemy in Blender with a simple armature and these clips: idle, run, attack 1, attack 2, attack 3, guard idle, guard hit, deflect, dash, hurt, posture-broken idle, mortal wound, death. The enemy needs: idle, walk, combo attack, heavy attack, perilous thrust, hurt, posture-broken idle, death.
- In Godot, drive them with AnimationTree state machines (no hand-rolled frame sequencers). Use Call Method tracks in AnimationPlayer clips to fire hitbox on/off and deflect-window events at exact frames.
- Combat hitboxes are code-defined shapes (an arc or capsule in front of the attacker) switched on only during active frames. Never derive gameplay hitboxes from mesh or bone positions.
- Turning must blend: use blend spaces or directional blending so characters lean and turn smoothly. No instant snapping between facings.

## Build order

1. Project scaffold: Godot project, Compatibility renderer, input map, config file, arena with painted background and collision, camera. Verify: the game boots headless with no errors.
2. Player: model, painted texture, toon shader, movement, AnimationTree. Verify: the character reads clearly against the background in a screenshot.
3. Combat core: attacks, guard, deflect, posture, hitstop, particles, sounds, HUD, against the training dummy. Verify with an automated test scene or scripted checks that a deflect inside the window deals posture damage to the attacker and a late guard deals posture damage to the player.
4. The enemy: full moveset, telegraphs, perilous thrust, mortal wound finish. Verify: a scripted playthrough or recorded manual test where the enemy is posture-broken and finished with a mortal wound.
5. Exports: desktop build runs; web build exports single-threaded and plays from a local static server. Verify both, and report file sizes.

## Definition of done

The game boots clean, the dummy teaches the loop, the enemy fight is winnable by deflecting and effectively unlosable to ignore, the web build runs, and you hand me: the project, a README with controls and how the systems map to the numbers in the config file, DECISIONS.md with every choice you made for me, and a short report of what you verified and how. If any requirement above proves impossible in this stack, say so in the report with the evidence, and ship the closest working alternative rather than silently dropping it.
