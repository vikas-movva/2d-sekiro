# Decision Register

Tags: SETTLED (implementable now), PROPOSAL (awaiting approval), OPEN (under discussion). Only SETTLED items may be implemented. New decisions are appended with a date; superseded decisions stay as tombstones pointing at the replacement. Combat numbers live in exactly one place: the combat-system.md table, mirrored by game/scripts/combat/combat_config.gd (Cfg) - this register records rules and verdicts, never numbers (D4). Full prose of entries below lives in git history (compressed 2026-12-17).

## D1. Engine. SETTLED 2026-12-12

Godot 4.8, GL Compatibility renderer, 1152x648 window, GDScript only (no C#).

## D2. Project layout. SETTLED 2026-12-12

Repo root holds docs/ and game/; game/ is the Godot project. This register lives at docs/decisions.md.

## D3. Input control surface. PROPOSAL (gamepad settled; keybind comfort pass open)

Keyboard + mouse + Xbox-layout gamepad, all first-class via tools/setup_input.gd (never hand-edited into project.godot). Left stick moves (full analog magnitude, deadzone 0.2; 8-way normalization stays keyboard-only). Right stick is 360-degree aim replacing the cursor: deflection past 0.25 sets facing, last-used device wins between stick and cursor, lock-on overrides both. X attack, RT deflect (threshold 0.5), B dash, RB lock-on, A jump (stub), D-pad up heal (D18), pause on Esc / View (D11). Rejected: R3 lock-on (stick-aim accidents), face-button deflect (shares the right thumb with attack).

## D4. Combat numbers. SETTLED 2026-12-12

One-truth rule: the combat-system.md table and Cfg change together on every retune; the table is current truth. Standing corollary (visual truth): every effect draws from the Cfg constants the logic uses, so on-screen hitboxes cannot drift from logic.

## D5. Art direction. SUPERSEDED 2026-12-17

Locked by docs/art-style.md: hand-drawn Nine Sols register, Dharmic theme. Pixel art and painterly rejected.

## D6. Roadmap shape. PROPOSAL

M1-M7 vertical slices per roadmap.md; M1+M2 merged into one combat prototype.

## D7. SUPERSEDED 2026-12-13 by D9

Isometric projection abandoned. Its flat-plane tile-unit combat model survives unchanged inside D9.

## D8. Facing and aiming. SETTLED 2026-12-12

Cursor-anchored 360 facing; lock-on overrides toward the target; deflects against the locked target always count frontal. Generous 75-degree guard arcs and soft lunge magnetism: skill lives in timing, not geometry.

## D9. Top-down presentation. SETTLED 2026-12-13

Plane (x, y) renders as (x * T, y * T), T = 48 px at prototype zoom; cursor inverse is screen / T. Y-sort by screen y. 8-way movement, no gravity, jump deferred until sweeps exist. Supersedes D7's projection only.

## D10. Guard timing, body collision, strike resolution. SETTLED 2026-12-15

Guard is a fixed-duration state (0.34 s, window 0.16 s, timer-only exit). Bodies are solid circles (0.30 / 0.38 radii, 75/25 overlap split). Strikes resolve 45% into the active phase, both sides. Dummy moveset v1 = combos A/B/C plus sweep and lunge perilous attacks (red telegraphs). All numbers in the table.

## D11. Pause and reset. SETTLED 2026-12-15

Pause: Esc / View (Godot 4.8 exposes it as JOY_BUTTON_BACK = 4), dim overlay, scene tree paused. Reset: R / Menu via scene reload through a "reset" action added only via tools/setup_input.gd; works while paused and unpauses.

## D12-D19. Feel passes v2-v9. ALL SETTLED 2026-12-15/16

Every rule and number from these passes lives in the combat-system.md table (and Cfg); full prose per pass in git history. Verdict trajectory (fresh critic each pass, gate 9.5):

| Pass | Critic on prior build | Theme |
|---|---|---|
| v2 D12 | - | juice: shake tiers, hit flashes, trails, whoosh, input buffers, tweened bars, deflect chain |
| v3 D13 | 7.5 | readable windups + draw-back hold, perilous indicators, anti-kite pressure, block impact tier |
| v4 D14 | 7.6 | mash-proof deflect, guard cancel, death beat, phase-locked telegraphs, deterministic harness |
| v5 D15 | 7.3 | input trust (hitstop polling, renewal buffer), deathblow color language, floor-mark fix |
| v6 D16 | 7.8 | teaching phases 1-5, HUD prompt, presentation on the physics clock |
| v7 D17 | 8.3 | pressure system, combo D delayed beat, deathblow window, defeat lessons, retry-to-lesson |
| v8 D18 | 8.9 | enemy deflect + riposte, combo E quickened beat, contact-only pressure proof, kill streak, healing flask |
| v9 D19 | 9.4 | proven riposte answer (recoil 0.42), trauma shake, event voices, phase-5 self-teaching, stab riposte |

Register-level invariants the table does not carry:

- Phases gate move SELECTION only; execution, damage, posture and timings never change per phase. Advancement is demonstrated answers only: no timers, no fail states; per-phase counters persist across respawns (D16).
- Retry phase survives exactly one scene reload via a run-scoped class static: a player death records the live phase and the reload restores it; a reset pressed alive records nothing and returns to phase 1; a cold start begins at phase 1 (D17).
- Mash-proof: a press during a live guard never re-arms the window. The renewal buffer (final 0.06 s) queues the NEXT guard only (D14/D15).
- Input trust: input is polled every physics frame, frozen or not; a press inside a hitstop takes the normal buffered path, never dropped (D15).
- Enemy deflect counts only standing-guard blocks in phase 5; mid-swing blocks and hits on an open dummy never count (D18).
- Flask refills on the player's death and fresh starts ONLY; a dummy kill never refills (D18).
- Color language: red = enemy danger, hitboxes, and the DEFEAT callout; white-hot = the player's deathblow payoff, pinned from code constants so scene files cannot drift (D15/D16).

Rejected, not to be relitigated: riposte windup 0.52 or guard-cancel-of-recoil both destroy the deflect answer window (D19 arithmetic in git history); pressure closes with an advance burst, not a lunge, to stay phase-safe (D17).

Suite conventions: the harness contract is green 5 consecutive identical runs; new audible events are proven once-per-event by cue counts against a neighbor event (D18/D19); a decision may amend one suite check in place for a number it changes, never weaken another.

## D20. Feel pass v10. SETTLED 2026-12-17

- Deathblow is posture-break only: the HP-threshold path is removed (supersedes the HP half of D17's deathblow rule). Readiness is exactly the STAGGERED window, and execute_deathblow itself refuses outside it; an enemy otherwise dies only at 0 HP.
- Posture damage scales with the receiver's missing health (scale = 1.0 + missing HP fraction), applied to every strike posture charge (block cost, deflect charge, Mikiri charge), computed from whoever receives the posture. Symmetric by construction: a wounded player pays the same scaled prices as a wounded dummy. Settled over scaling only the block branch: one receiver-side rule has no special cases, and the fight accelerates toward a finish from both directions; the flask is the player's counterweight the dummy lacks.
- Hit effects: the contact spark tracks the live blade midpoint between the two combatants and lives 0.5 s; the floor slash decal fades in 0.5 s and stays floor scenery (it never tracks; a victim-parented mark would recreate the v4 floating-bar read).
- Combo fairness floor: no combo thrust windup may sit below the taught lunge windup; combo C's stabs rise to meet and pass it.
- QA defect fixed in this pass: the deathblow marker pulsed about the dummy's ground-level origin, so its scale pulse became vertical travel (16.8 world px on the diamond). The marker is re-pivoted to its visual center in the scene; _update_marker is unchanged, and the pulse swing and alpha floor are deliberately NOT softened here (a later presentation decision).

## D21. Strike wedge cleared on posture break. SETTLED 2026-12-17

- Bug fix: _on_posture_break clears the StrikeFlash of the dummy (visible off, fade timer 0), mirroring _enter_dead. The break-causing strike raises the wedge in the same resolve that breaks the posture, and nothing cleared it, so the red hitbox wedge burned across the break beat into the deathblow window (the recurring red-hitbox-at-the-deathblow report; the v5 restyle removed a different red shape). Non-breaking strikes keep the wedge and its hitstop hold unchanged. Source: QA deathblow red slash investigation, 2026-12-17; regression is suite block P12.

## D22. Frame-rate decoupling: simulation on the physics clock, rendering interpolated. SETTLED 2026-12-17

- Audit: combat state was already physics-ticked (movement and knockback integration, posture decay, both state machines, input polling, spark and decal lifetimes, marker pulse, camera shake decay, HUD). One simulation timer still ran on the render clock: the hitstop countdown, ticked in ArenaFloor._process, so a freeze burned twice as fast in physics ticks at 120 Hz as at 60 Hz and half as fast at 30 Hz. Hitstop.tick now runs on the physics clock, deferred to the end of the physics step (the slot BodyCollision already uses): every combatant reads Hitstop.active() for the tick before the countdown moves, which reproduces the old freeze lengths tick for tick. Nothing simulation-affecting runs in _process anywhere in game code; the remaining _input handlers only record which aim device moved last, and Sfx playback is wall-clock by nature and carries no timing.
- Fixed timestep stated in project.godot: physics at 60 ticks per second with physics interpolation ON. Rendering interpolates between physics ticks, so motion stays smooth at any refresh rate while combat timing is identical. Teleports reset the interpolation (the dummy's respawn), so they land instead of gliding.
- Camera: the Camera2D's engine position smoothing is OFF. Its process callback is set to physics explicitly (the engine forces that under interpolation; the scene states it instead of warning about it). That render-cadence spring, stacked on a physics-driven parent, was the judder QA assigned to this pass; the camera is a child of the player, so with interpolation it follows the interpolated player transform exactly. The shake offset, written in physics, is unchanged.
- Pixel snapping evaluated and rejected: the rendering/2d snap settings stay off. The game's visuals are code-drawn vector shapes, not pixel textures, and transform snapping rounds the final draw position, which would fight interpolation and reintroduce step judder at high refresh rates.
- Harness limit, stated plainly: the suite runs --fixed-fps 60, which locks idle and physics frames to one rate, so a true render/physics cadence split cannot be simulated inside it. Coverage is therefore structural plus clock-scaling (suite block D22): the suite pins Hitstop.tick inside _physics_process with no _process left in ArenaFloor, pins the project settings and the camera's smoothing flag, and re-runs the hitstop (0.09 s) and guard (0.34 s) durations at 30 and 120 physics ticks per second, asserting the tick counts scale with the tick rate while the seconds stay constant. That catches frame-counted and wall-clock durations, which are the regressions this pass exists to prevent. The smoothing change also exposed a latent camera dependency in the older D14 scenario: its stub had died to an earlier drill, so guard threat tracking skipped it and the facing rode the cursor rule through the camera glide; the setup revives the stub, and the checks assert the same outcomes as before.

## D23. Sweep radius enlarged. SETTLED 2026-12-17

- CEO direction: the sweep was too easy to dodge. SWEEP_RADIUS 1.1 to 1.45 tiles (about a third wider). The radius is the dimension that governs the dodge: the sweep is a 360-degree ring resolved at a point, so escape is radial, and the old ring left the 1.1 to 1.45 band safe to stand in or walk out of late. That band is now caught. The dash stays the answer (i-frames through the resolve, or distance before it), and the 0.65 s windup is unchanged, so the read and the reaction window do not move.
- SWEEP_PICK_RANGE stays 1.2: it is an AI selection parameter (how close the dummy must be to choose the sweep), not hitbox geometry, so the sweep is chosen no more often, only harder to walk out of.
- Fairness boundary pinned on both sides in suite block P13: a player placed at 1.30 tiles (safe under the old ring; the windup drift settles the separation at 1.2, still outside 1.1) is caught for SWEEP_DAMAGE, and a player placed at 2.60 tiles is still outside the ring at the resolve (about 1.63 after the drift) and takes nothing.

## D24. Floor decals removed; deathblow flash dies with the corpse. SETTLED 2026-12-17

- Bug fix (CEO report, the third on this mechanism): the floor slash decals are removed whole. They spawned on every open hit and persisted by cadence, reading as horizontal lines spawning and fading at the victim's feet; v5 and v10 adjusted the placement, alpha, and fade but never the spawn-on-every-open-hit mechanism itself. This supersedes D12's decal and the floor-decal half of D20 ("the floor slash decal fades in 0.5 s and stays floor scenery"). Removed: the FloorMarks.spawn call in Combatant.take_strike's open branch, the FloorMarks node the arena floor owned, floor_marks.gd, and the FLOOR_MARK_CAP / FLOOR_MARK_FADE constants. Nothing in gameplay logic read the marks. Source: QA playtest bugs investigation, 2026-12-17; regression is the rewritten suite block F9 plus the D15 scenario check (an open hit in either direction leaves no mark node anywhere).
- Replacement read: HIT_FLASH_TIME 0.08 to 0.15. The victim's white body flash is anchored to the body by construction and already fires on every HP-damage hit; at 0.15 s it carries the landing read the decal duplicated at the resolve instant, without the persistence that read as ghosting. Recorded as its own line so it can be reverted independently of the removal.
- Bug fix (CEO report): the deathblow slash line no longer outlives the corpse. DeathblowFlash is a runtime Line2D parented to the arena host on its own wipe-hold-fade tween (about 0.9 s); the dummy's body and both of its swords hide with the dummy node, so for most of a second the only thing at the death spot was that line, fading, reading as a sword left behind. The dummy now keeps a death_flash reference and queue_frees it in the DEAD-branch hide beside the body and sword hides, so the flash goes when the enemy goes. Trade accepted: the D13 slash payoff's visible life is cut to the silhouette beat; a shortened fade was rejected because any line still fading after the enemy is gone is the report itself. Regression is suite block P14 (control: the flash spawns on the execute tick; assertion: no DeathblowFlash among the host's children on the first tick the corpse is invisible, nor on any tick through the respawn; the dropped sword stays hidden throughout).

## Open and proposed (not settled)

Mikiri facing question (Vikas's open call; the thrust branch is untouched), FFXIV ground AoE kit, Nine Sols mechanics, theme and art work beyond the locked style, new enemies, session and meta loops.
