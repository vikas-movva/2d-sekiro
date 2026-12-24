# Technique Checklist for the From-Scratch Hades-Style Build

Derived from "How Games Look and Play" (the graphics and design guide) mapped onto the stack chosen in hades-style-engine-tech-evaluation.md: Godot 4, GDScript, Compatibility renderer (WebGL 2), real-time 3D toon characters over hand-painted 2D backgrounds, fixed top-down camera, Sekiro-style deflect and posture combat, web builds on GitHub Pages plus desktop.

Terms are grouped NEED (the project does not work without them), SHOULD (planned, second wave), and SKIP (in the guide, deliberately not used, with the reason). Renderer limits cited are the Compatibility renderer's, per the evaluation.

## Graphics: NEED

- **Cel shading / toon shading, two-tone.** The art language itself. Banded light() shader or StandardMaterial3D toon mode: one flat base tone, one hard shadow tone per material.
- **Hand-painted textures (albedo / base color).** Flat color blocks painted in the texture, matched to the character's concept art. This, not the shader, is where the Hades look lives.
- **Baked ambient occlusion.** AO painted or baked into textures and backgrounds. It is also the project's substitute for SSAO, which Compatibility does not have.
- **Specular occlusion.** Occlusion data darkening reflections and specular on sheltered surfaces, so characters sit grounded in painted rooms instead of glowing evenly. In this pipeline it is mostly baked into the texture work.
- **Normal mapping.** Surface detail on character textures, and 2D normal maps on painted backgrounds so Godot 2D lights can rake across them.
- **Fresnel effect, as rim lighting.** A rim term in the character shader so silhouettes separate from busy painted backgrounds at the fixed camera angle.
- **UV mapping, mipmaps, texture filtering (trilinear), texture compression.** The unglamorous four. Compression is a web build-size issue, not just performance.
- **Gamma correction and sRGB discipline.** Textures authored and imported in the right color space, or every painted color shifts.
- **Emissive materials.** Chakra and Prana glow, perilous glyphs, shrine light, boss phase accents.
- **Shadow mapping (single directional light).** Grounding shadows under characters. Cascaded shadow maps are NOT needed: fixed camera, room-sized scenes.
- **Transparency, alpha blending and alpha testing.** VFX sheets, glyphs, foliage, dust.
- **Particles (GPU particles).** Deflect sparks, hit bursts, dust, splashes, embers. The project's entire moment-to-moment VFX layer.
- **Sprites and billboards.** Backgrounds are sprites; some VFX billboard toward the camera.
- **Draw call and batching awareness, frustum culling.** Small scenes, but web performance discipline is what keeps the web and desktop builds the same game.
- **Subtle glow (bloom).** Only on emissives and the deflect flash. Tested on the web build early, since Compatibility glow is limited.
- **Color grading.** One light final grade to unify rooms painted at different times.

## Graphics: SHOULD (second wave)

- **Decals or drawn ground meshes** for attack telegraphs and floor wear.
- **Dynamic resolution scaling** as a safety valve for weak devices on web.
- **Fake volumetric shafts**: transparent gradient meshes or sprites for light shafts and dust in doorways. Real volumetric fog does not exist in Compatibility.
- **Level of detail** only if a later area grows large; room scenes do not need it.

## Graphics: SKIP (in the guide, wrong for this project)

- **Ray tracing and path tracing.** No role in a fixed-camera stylized web game.
- **SSAO and screen-space reflections.** Not available in Compatibility. Baked AO and specular occlusion are the substitutes, which is why they are NEED items.
- **Real-time global illumination (SDFGI, voxel GI).** Not in Compatibility, and unnecessary: background lighting is painted in, characters take one or two controlled lights.
- **TAA, AI upscaling (DLSS, FSR), frame generation, checkerboard rendering, variable rate shading, virtualized geometry.** Desktop-class or vendor tech with no web path here. Anti-aliasing is MSAA where it holds, FXAA as the fallback.
- **Depth of field and motion blur.** They fight combat readability, the project's core asset. Not used in gameplay.
- **Chromatic aberration, film grain, lens dirt and flare.** Same readability problem, no payoff for this look.
- **Parallax occlusion mapping and displacement mapping.** Painted backgrounds and toon characters do not need them; normal maps carry the detail.
- **Subsurface scattering.** Faked, if wanted at all, by a warm painted rim on skin in the texture.
- **HDR rendering and filmic tone mapping as a pipeline.** The flat toon look is authored at display range; the guide's tone mapping lesson applies as consistency of the output transform, not an HDR pipeline.

## Game design: NEED

- **Telegraphing and combat readability.** The whole game. Every enemy attack readable at the fixed angle: windup, flash, glyph, sound.
- **Startup, active, and recovery frames; cancel windows.** The anatomy every move is built and tuned in.
- **Hitstop and freeze frames; small screen shake.** The impact language. Shake stays small: it spends readability.
- **Input buffering and input responsiveness.** Deflect is a buffered, generous-window input or the game feels broken. Input lag discipline is a design requirement, not an engineering detail.
- **I-frames and invulnerability windows.** Dash and deathblow states, defined in data.
- **Boss design patterns: phases, tells, punish windows.** The ladder's top two rungs are built from these.
- **Feedback loops.** Posture is a visible negative feedback loop on the enemy; Prana is the positive loop on the player.
- **Risk versus reward and meaningful choices.** Deflect versus block versus dodge, priced differently. This is the Sekiro core.
- **Flow channel and difficulty curves.** Applied per rung of the ladder: dummy, trash mob, mid-boss, boss.
- **Encounter design and pacing of encounters.** Room composition, rests between peaks (the sawtooth from the guide's difficulty diagram).
- **Onboarding: show, don't tell, and tutorialization through level design.** The training dummy teaches deflect before the trash mob tests it.
- **Affordances and signposting.** The perilous glyph, the deflect flash, the posture bar language: one sign, one meaning, everywhere.
- **Checkpoints and failure design.** Shrine respawn, enemies reset, no progress loss beyond the fight. Sekiro's contract.
- **Fairness and perceived fairness.** Hitboxes favor the player slightly; the game must feel fair at the moment of death or the loop dies.
- **Environmental storytelling.** Already the project's story method: items, scrolls, rooms.
- **MDA and the core gameplay loop** as the working design lens: every system justified by the dynamic it produces in the dance.

## Game design: SKIP or NOT THIS GAME

- **Dark patterns, compulsion loops, grinding, variable-ratio reward schedules.** Tools for retention economies. A single-player skill game earns replay through mastery instead.
- **Permadeath and roguelike structure.** A decision point, not a default: the current design is a fixed gauntlet ladder, not a run-based roguelite. If the from-scratch project ever adopts Hades' run structure, this moves to NEED and the ladder design changes with it.
- **Dynamic difficulty adjustment (hidden).** Conflicts with perceived fairness in a mastery game; difficulty lives in the ladder, openly.

## Art, animation, audio, interface: NEED

- **Art direction and style coherence; concept art first.** Already studio law: no character is built before its design is signed off.
- **Silhouette, value structure, shape language, limited palettes.** Characters must separate from painted backgrounds by value first, color second. One palette discipline per area.
- **Key art** for the boss and mid-boss: the canonical reference every other asset is judged against.
- **The twelve principles, applied selectively:** anticipation, follow-through and overlapping action (hair, sash, talismans), arcs, easing, smear frames for weapon trails, pose-to-pose for attacks.
- **Animation cycles and blend trees / state machines (AnimationTree).** Continuous turning and leaning blends are the Hades II lesson: no tank turns.
- **In-place animation with code-driven movement** for combat spacing precision; root motion reserved for lunges and committed attacks where the motion IS the move.
- **The VFX vocabulary as a system:** anticipation flash, impact frames, impact effects, lingering effects. One language across every enemy.
- **Audio: foley-first combat sounds, stingers, mixing and ducking.** The deflect ring cuts through the mix; posture break and deathblow get stingers; ambience beds per area; adaptive music by vertical layering for boss phases; a leitmotif for the boss.
- **HUD and icon readability.** Health, posture, Prana pips: readable at a glance, mid-fight, at the fixed angle.
- **Accessibility options.** Input remapping, hold-versus-toggle choices, subtitle support for boss lines.
- **Playtesting and light telemetry.** The studio's QA practice: free-running verification, not just unit tests.

## The one-line version

Painted textures with baked AO and specular occlusion, a two-tone toon shader with a Fresnel rim, one shadow-casting light, particles for everything that moves, and the full Sekiro design kit (telegraphs, frame anatomy, hitstop, buffering, posture loops) — while the entire desktop-graphics chapter (ray tracing, SSAO, SSR, GI, TAA, upscalers) is deliberately left out, because the web renderer cannot run it and the look does not need it.
