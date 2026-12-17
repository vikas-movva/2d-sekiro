# Art research reference

Compiled 2026-12-17 by the Art department. This is the standing art reference for production: the camera, the pass 3 production spec, the indie style findings, and the sprite tool findings, distilled into one document. Full research is archived in the goal files: `topdown-art-research.md` (camera study, indie style study, pass 3 spec, LibreSprite workflow) and `sfx-and-sprite-tools-research.md` (sprite tool survey). Where this document and an archived source disagree, this document is the later word.

Character designs, dress, palette identity, and theme rules live in docs/art-style.md and are not repeated here except where the production spec depends on them.

## Superseded directions (do not resurrect)

- **Hand-drawn Nine Sols style lock (D5, docs/art-style.md).** Superseded 2026-12-17 by the CEO. The current direction is detailed pixel art, toned down a notch, authored in LibreSprite. The character designs recorded in art-style.md still stand; only the rendering style changed.
- **AI-generated sprite sheets (art passes 1 and 2).** Rejected by the CEO and closed as a method. Pass 1 used side-view grammar; pass 2 was pixel art but too detailed, three-quarter rather than top-down, with effects baked into frames. Production frames are hand-authored pixel data in LibreSprite. No image-generated production frames.
- **HD-2D direction.** Rejected earlier; tombstoned here so it is not revived.
- **Krita plus TexturePacker toolchain.** The sprite tool survey recommended Krita (drawing) into TexturePacker (packing) for the hand-drawn style. That recommendation died with the style. LibreSprite replaces both for pixel production; TexturePacker's Godot importer is unnecessary because LibreSprite exports sheets and JSON directly.
- **Aseprite.** The CEO declined to buy it (US$19.99) and chose the free fork LibreSprite instead. Aseprite Lua scripts do not run in LibreSprite; do not write them.

## The camera

Three projections get called top-down. They are different tools:

- **True plan view (bird's-eye).** The camera looks straight down. A person becomes the top of the head, a ring of shoulders, and hands and feet at the edges. Hotline Miami is the reference. Ground position is unmistakable and the figure can rotate continuously, but faces, costume fronts, guard poses, and sword grips mostly disappear. Not used for the player or the dummy.
- **Three-quarter top-down.** The camera is conceptually around 45 degrees, but the floor stays a square grid and standing figures keep enough height to read. The top of the head shows, shoulders sit directly under the head, the torso is broad and vertically compressed, legs are partly hidden behind the torso, and feet are short ground markers. The north view shows hair, nape, shoulders, and back equipment, never a face. This is the convention in A Link to the Past, The Minish Cap, CrossCode, Hyper Light Drifter, and Enter the Gungeon. **This is our camera.**
- **Isometric.** A diamond ground grid with figures that keep most of their frontal height. Hades and Children of Morta are isometric. They are references for silhouettes, effects separation, and attack staging only. Copying their figure height pushes our sprites back toward the rejected side-facing look.

A side view (Metroidvania grammar: profile head, vertical torso, long lateral stride) has no north or south solution and was the core defect of the rejected passes.

### Drawing rules that follow from the camera

1. **One canvas, one height, one foot baseline for every facing and frame.** The ground origin sits at the feet, which is also the Godot Y-sort origin. A character that changes height between facings appears to bob when it turns.
2. **The head and shoulders carry identity.** At our scale the head is one third or more of the visible figure. The topknot and hair shape read from above in every facing. The tilak is a small accent in south and south-diagonal views only; it cannot be the main identifier.
3. **The torso is broad, not tall.** Shoulders sit immediately below the head. The chest front shows in south views but compressed. A small torso reads as a head on legs; a side-view-length torso reads as upright and frontal. Both errors appeared in the rejected passes.
4. **Feet are ground markers.** Short, separated, pointing in the facing direction, darker and less detailed than the head and weapon. Long boots and full shin length pull the sprite toward platformer grammar.
5. **Every facing is redrawn.** A diagonal is not a rotated east sprite: the torso twists toward the turn, the face block shifts, the far arm is partly hidden, one foot leads. The north view is its own drawing (hair, nape, back straps), not the south view with the face erased.
6. **One light, one top-surface ratio.** Tops are brightest, fronts one step darker, far-side forms darker again. If two sprites show different amounts of top plane, they read as different cameras.

## Pass 3 production spec

This is the contract for the next sprite pass. Numbers here are production numbers for art only; gameplay timing stays in combat-system.md and Cfg.

### Canvas, origin, scale

- Body cell: 64 by 64 px for both characters. The visible figure occupies the middle and lower part of the cell, leaving headroom for a raised blade in the body layer.
- Pixel grid: the game's 48 px tile. Art is authored at native pixel size. Authoring large and downscaling is forbidden: it creates mixed pixel sizes and grey edge colours that correspond to no decision.
- Player: visible 36 to 40 px wide, 46 to 50 px tall. Ground origin x 32, y 56. Foot baseline y 56. Ground footprint guide 28 px wide by 12 px deep, centred on the origin.
- Dummy: visible 40 to 46 px wide, 42 to 48 px tall, wider and shorter than the player. Ground origin x 32, y 56.
- Weapon and swing overlay: separate 96 by 96 px cell, registered so its ground origin aligns with the body origin.
- Effects live in separate files and cells, never inside character frames: deflect burst, block spark, hit flash, swing trail, posture-break burst, deathblow marker.
- All frames of an action use the same cell and origin. Do not trim frames before the animation is approved; trimming destroys registration.

### Proportions

- Player: about 2.7 to 3 heads tall. Head and hair take the top 16 to 18 px of the visible figure. Shoulders 24 to 30 px wide. Torso broad with compressed vertical length. Legs partly hidden; feet short and separated. The talwar grip and the one talisman stay on the weapon layer. The tilak is small.
- Dummy: not a human body with a straw texture. Its overhead read is a compact head or top peg, broad shoulder crossbar, shorter body mass, a clear central post, a ground base that reads as an ellipse or cross footprint from above, and one weapon arm whose position changes the silhouette between idle, wind-up, strike, block, and stagger.

### Facings

Eight logical facings. Draw five bodies: south, south-east, east, north-east, north. Mirror the body for south-west, west, north-west.

Mirroring flips the sword hand and moves the talisman, so the weapon is never blindly mirrored. The weapon sits on separate back and front layers, authored or corrected for all eight facings, with the talisman redrawn as an abstract mark after any flip. North-facing swings need both layers: part of the blade passes behind the head and must emerge beyond the shoulders.

Attack readability per facing: south foreshortens the blade toward the viewer and enlarges the ground arc; diagonals twist the torso and are often the clearest view; east and west give the blade its greatest screen length with the front foot planted ahead; north hides much of the arm, so the wind-up must raise or offset the blade to keep it visible.

### Animation set and frame counts

Per character, in all eight logical facings unless noted:

- Idle: 4 frames. Durations about 240, 240, 400, 240 ms. Only hair, sash, shoulders, or a one-pixel breath shift moves. Feet and origin never move.
- Walk: 6 frames at about 100 ms per frame (600 ms cycle): lead contact, passing, opposite contact, passing, second contact variation, return passing. Step frames lower head and torso about 1 px; one foot lifts about 1 px; hands move opposite the legs. Cycle timing must match ground speed so the feet do not skate. Fallback if production time tightens: the classic four-step cycle from three drawings (step A, stand, step B, stand). A distinct run is not authored for the prototype; the walk plays faster.
- Attack: 6 poses: ready or coil, wind-up extreme, first strike, full extension or arc peak, follow-through, recovery. Wind-up poses 120 to 160 ms each, strike 60 to 80 ms, arc peak 50 to 70 ms, follow-through 100 to 140 ms. Combat configuration remains the authority for total move duration; code maps the pose sequence onto the configured wind-up, active, and recovery windows.
- Guard hold: 2 frames, mostly still.
- Deflect or block reaction: 3 frames; the middle frame carries the strongest blade angle.
- Hurt: 3 frames.
- Stagger: 4 frames, ending in a held slump that can loop subtly.
- Defeat: 6 frames for the player; 4 frames plus a held broken pose for the dummy.
- Dash: 4 frames, body stretched along the movement direction, never a rotated bitmap.

Frame counts are not a quality score. Timing and silhouette change are. The strongest attack frame must pass a black silhouette test without its trail; if the pose only reads after the effect is added, the pose is wrong.

### Weapon readability

- Blade length is constant in world terms; screen length changes by facing through foreshortening.
- The blade carries a bright value distinct from skin, cloth, and floor, with a one-pixel dark edge only where separation needs it.
- The swing smear is one stable arc shape on the effects layer that fades; it does not change shape per frame and is never drawn into the character frame.
- The sword hand stays consistent across facings; if the body is mirrored, correct the weapon layer rather than accept a hand swap.

### Shadow and ground contact

- One shared blob shadow per character, on its own layer or node, never baked into frames: a squashed ellipse about 3:1, 30 to 36 px wide and 8 to 11 px high for the player, one dark blue-grey or a multiply darkening of the floor, about 30 to 40 percent opacity if drawn as a transparent sprite.
- The shadow centres under the feet, moves with the character's ground position inside its Y-sort unit, and never rotates with facing. A small darker contact core sits under the planted foot or the dummy base on bright floors. The dummy's shadow describes its base footprint and is wider and more stable than the player's.

### Palette, outline, shading

- One indexed master palette, built before drawing. Maximum 32 colours in the project palette, including shared outline, shadow, weapon, and effect colours.
- Per character: 18 to 22 colours including transparency.
- Each material is a ramp of three working colours: tinted outline or deep shadow, base, highlight. A fourth step only for skin, the hero garment, or metal.
- Outlines are selective and tinted: the darkest shade of the local material, or a shared deep plum-brown. Never uniform pure black. Keep the outline on ground-facing and far edges; break or lighten it on the top-lit edge.
- Shading is flat, banded cel shading: large clean clusters, two or three visible steps per material, no blended gradients, no pillow shading.
- No dithering on characters. Dithering is allowed only on large static arena surfaces if a later environment pass proves it does not shimmer or compete with actors.
- No colours outside the palette, no anti-aliased edge colours, no one-pixel colour speckles. A costume mark is at least 2 px in its smallest dimension; a repeated pattern at least 3 px across.
- Player identity: teal dominant, red cord secondary. Skin, hair, and the talwar support those two. Dummy identity: weathered wood, straw, dark iron; it never shares the player's teal block.
- The brightest warm white is reserved for the blade edge, the deflect effect, and deathblow language. Saturated danger red is reserved for perilous and enemy hitbox language, never ordinary costume decoration.
- The arena floor sits one value step calmer than the actors. Atmosphere and detail belong to the floor and the effects, not to extra tones inside the body.
- The face in south views is two or three stable marks. Cloth patterns stay out unless at least 3 px across and stable in every frame.

### Layer structure

Each character source file carries, in order: `guide_grid` (48 px tile reference, origin, footprint, baseline; hidden on export), `guide_silhouette` (approved key silhouettes; hidden on export), `shadow_blob` (separate export), `body_back`, `legs_feet`, `torso`, `head`, `weapon_back`, `weapon_front`, `costume_details`. Frame tags name every action and facing. Durations in the source are guides; Godot combat timing is authoritative for attacks.

### Acceptance tests

A pass is reviewed as motion, not as still poses. Required before review:

- Contact sheet for all facings.
- Looping walk preview for south, east, north, south-east.
- Attack for south, east, north, south-east, without effects and again with the trail effect.
- Player and dummy at native size on the prototype arena floor, including overlapping at several Y positions.
- Black silhouette sheet.
- Flat silhouette at native size, grayscale value separation, and a one-frame glance test for facing direction.
- Confirmation that no frame changes pixel size, origin, or baseline.

Build south, east, north, and south-east first and review them in Godot before completing the set. A pass of six unrelated poses in one facing is rejected without a costume review.

## Indie style findings: what we adopt, what we reject

Exact palettes and sprite dimensions are rarely published by these studios; the findings below rest on developer statements where they exist and on visual analysis otherwise. Sizes quoted from community measurement are estimates, not production facts.

**The adopted model is Unsighted.** It is the closest single reference on the points that matter: true top-down action built on fast melee and parrying, compact fluid actors, dark selective contours, flat banded shading, saturated but controlled colour, and texture pushed into the environment instead of the moving combat sprite. The adopted formula, in one line: **compact Unsighted-style combat sprites, built with CrossCode banding, in a Dharmic teal and red palette.**

- **Unsighted: adopt** actor scale, combat readability, selective dark contours, flat banded character shading, texture in the world rather than the sprite.
- **CrossCode: adopt** sprite construction. Selective dark outlines, two or three shade bands per material, strong hair and clothing colour blocks, modern lighting layered over disciplined sprites. Lea is commonly measured around 32 by 48 px on a 16 by 16 grid. Do not copy its total detail volume; it is a long RPG with a much larger art budget.
- **Hyper Light Drifter: adopt** restraint. Very few colours in the base sprite, flat colour blocks, little or no conventional outline, identity carried by one silhouette feature, spectacle supplied by lighting, particles, and environment. CrossCode's developer noted on record that its base sprites are minimal in colour under fancy grading. Do not copy wholesale: our player carries more costume information (sash, bandages, talisman) and needs visible guard and sword states.
- **Wizard of Legend: adopt** the body-versus-effect hierarchy. Simple clearly outlined bodies, flat banded shading, and the separate effect carries the spectacle. This is the standing justification for keeping all effects out of character frames.
- **Eastward: reject for combat sprites, adopt for the arena only.** Warm saturated painterly detail, colour zoning by location, characters calmer than their rooms. Its detail density and custom lighting pipeline are too expensive and too noisy for combat sprites. Its colour zoning (warm practical light against cool shadow) is adopted for arena dressing.
- **Archvale: adopt one lesson only.** Danger colour discipline: a colour that means perilous is never spent on decoration. Its chibi proportions and toy flatness are rejected.
- **Anodyne: adopt** per-area palette discipline and economical dark outlines. Its low animation and detail ceiling is rejected; our combat needs more pose information.
- **Lenna's Inception: adopt the meta-lesson.** Its switchable 8-bit and 32-bit modes prove detail band and camera are separate decisions. Pass 3 locks one detail band; frames must not drift between low and high detail.
- **Children of Morta: adopt the process, reject the look.** Key poses first, playtested, in-betweens added only where they improve the read. Its painterly texture, soft broken outlines, and isometric proportions are rejected for this game.
- **Hotline Miami: not a model.** It works because its figures are designed as rotating overhead tokens. That approach would weaken guard, deflect, stagger, and sword-grip reads here. Borrow only its ground clarity and weapon-direction clarity.
- **Hades: not a model.** Isometric, not square-grid top-down. Useful for attack staging and effects separation only.

The patterns that recur across every successful reference: one pixel scale per game; the actor calmer than the world or the effect; outlines used selectively, not by default; shading banded in two or three steps, never blended; one dominant colour identifying the actor; animation and separate effects supplying the richness; detail concentrated in silhouette, pose, weapon shape, and timing rather than surface texture. A style that needs a paragraph of tiny details to explain will not survive gameplay scale.

Reference sizes worth remembering: A Link to the Past runs Link at about 16 by 24 px on a 16 px grid with roughly 15 colours, four facings, eight walk frames, and a three-frame slash, and it reads because the blade changes the silhouette decisively. The Minish Cap's family sits in 32 by 32 cells at about 1.8 heads tall, with tiny face marks and economical animation; it is the lower-detail guardrail.

## Sprite tools

**Chosen: LibreSprite 1.3** (free Aseprite fork), installed on the CEO's Mac at /Applications/libresprite.app. It fits the work because pass 3 production is deterministic pixel placement, palette control, frame registration, and export.

### LibreSprite workflow

- Author `.ase` sources at native pixel size, with the layer structure above and frame tags for every action and facing.
- Scripting is **JavaScript on QuickJS, not Aseprite Lua**. Aseprite scripts do not run unchanged; the API is smaller and less stable than Aseprite's.
- Batch mode trap: `app.activeImage` is null in batch mode. Batch-safe scripts reach pixels through `app.activeSprite.layer(i).cel(frame).image`. Dialogs are unavailable in batch, and at least one documented colour conversion command crashes LibreSprite 1.3 in batch use.
- Typical sheet export shape (confirm exact flags against the installed build's `--help` before a production run):

```text
libresprite --batch player.ase --sheet player-sheet.png --data player-sheet.json --format json-array --sheet-type rows
```

- Recommended order of work: create the source contract first (64 by 64 file, master palette, guide layers, origin, empty tagged frame ranges). Encode key silhouettes as explicit pixel data in JavaScript; the script places pixels, which is slower than image generation but exact and reproducible. Use scripts for copying frames, one-pixel pose shifts, palette swaps, outline passes, mirroring body layers, and validation (canvas size, frame counts, tag names, palette membership, identical foot baseline, silhouette sheet export). Export sheets, JSON, and preview GIFs through the CLI, and keep the `.ase` source, build scripts, palette, and exports together in version control.
- Honest limits: scripting can place and validate pixels; it cannot invent strong poses, judge a walk cycle, preserve anatomy across eight facings, or solve the mirrored sword hand. Those need iterative rendered review at native size and in the game. Pixel coordinate scripts are verbose; a 64 by 64 character with eight facings and several actions is a real production asset, not a quick sheet.

### Alternatives considered

Prices as checked 2026-12-17; re-check before any purchase.

- **Aseprite, US$19.99 one-time.** The pixel editor LibreSprite forks, with a full CLI and Lua API. Not bought, by the CEO's choice; LibreSprite covers the need for free.
- **Krita, free (GPL-3.0).** A full painting program with frame animation and a Python API (libkis). The right tool for smooth hand-drawn art, which is no longer the direction. Not used for pixel production.
- **TexturePacker, US$49.99 one-time (US$24.99 indie).** Sheet packing with a full CLI and a free official Godot importer plugin (MIT). Unnecessary while LibreSprite exports sheets directly; revisit only if packing needs outgrow LibreSprite's exporter.
- **Spine Professional, US$379 one-time (Essential US$69 lacks meshes and IK).** Skeletal animation with the only official, actively maintained Godot 4 runtime (spine-godot, GDExtension). The documented alternative if the game ever moves from drawn frames to rigged characters. Not the starting point: it still needs a drawing tool upstream and is off-brief for frame-drawn pixel art.
- **DragonBones, free.** Discontinued editor (last releases circa 2018); its successor LoongBones is a paid cloud service. Only an unmaintained Godot 3 era community module exists. Dead end for Godot 4.8. Do not adopt.
- **Spriter Pro, US$59.99 one-time.** Modular skeletal animation. No official Godot runtime, stale community plugins, slow vendor. Not recommended.
- **Godot's built-in Skeleton2D/Bone2D with Polygon2D.** Free and native, experimental modification stack, basic weight painting. A zero-cost fallback for light skeletal needs only.
- **Pixelorama, free.** Godot-built pixel editor with tags and sheet export. A viable LibreSprite alternative if LibreSprite blocks production; not adopted.
- **Rive, US$9 to 120 per seat per month.** Interactive UI and motion graphics; no official Godot runtime as of late 2026. Not a game-character solution here.

## Locked summary

Steep three-quarter top-down on a square grid. 64 by 64 body cells on the 48 px grid. Eight logical facings from five drawn bodies, weapon layers corrected per facing. Six-frame walk, six-pose attack. Maximum 32-colour project palette, selective tinted outlines, flat banded shading, no dithering on characters. Unsighted as the model, CrossCode construction, Hyper Light Drifter restraint. LibreSprite `.ase` sources with JavaScript build and validation scripts. No image-generated production frames. No baked effects. In-engine motion review after four facings, before the full set.
