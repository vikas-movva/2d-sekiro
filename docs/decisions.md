# Decision Register

Tags: SETTLED (implementable now), PROPOSAL (awaiting approval), OPEN (under discussion). Only SETTLED items may be implemented. New decisions get appended with a date. Superseded decisions stay in place, marked superseded, with a link to the replacement.

## D1. Engine and renderer. SETTLED 2026-12-12

Godot 4.8, GL Compatibility renderer, 1152x648 window, GDScript only (no C#).

## D2. Project layout. SETTLED 2026-12-12

Repo root holds docs/ and game/; game/ is the Godot project. The decision register lives at docs/decisions.md.

## D3. Input control surface. PROPOSAL

Actions defined in game/tools/setup_input.gd: move_left, move_right, move_up, move_down, jump, attack, deflect, dash, lock_on, interact, heal, resurrect, pause. Keyboard and mouse both bound. Addendum 2026-12-12: move_up / move_down added (W and S plus arrow keys); jump is Space only since Up now moves up. Still awaiting: final keybind comfort pass, gamepad support decision.

Addendum 2026-12-14, gamepad (user request — SETTLED for the pad, keybind comfort pass still open): an Xbox-layout wireless controller joins keyboard and mouse as a first-class surface, via Godot's position-based joypad constants (Xbox and PlayStation pads both map correctly). Left stick = movement with full analog magnitude (deadzone 0.2; the 8-way normalization stays keyboard-only, pads walk and run by tilt). Right stick = 360 degree facing aim, replacing the cursor: deflection past 0.25 sets the facing angle, the most recently used device wins between stick and cursor, and lock-on overrides both. X = attack, RT = deflect (digital threshold 0.5), B = dash, RB = lock-on, A = jump (stub), D-pad up = heal (stub), Start = pause (stub). R3 lock-on was rejected to protect stick aim from accidental clicks; face-button deflect was rejected because attack and deflect share the right thumb and the deflect rhythm needs independent timing.

## D4. Combat numbers. SETTLED 2026-12-12, prototype v1

Deflect window 0.13 s from press; posture fill and decay, damage, stagger and deathblow numbers fixed as the table in combat-system.md, with game/scripts/combat/combat_config.gd (class Cfg) as the single in-code source. Retuning is expected; changes land in the doc table and Cfg together, revisited under D4.

Addendum 2026-12-13, feel pass v1 (user playtest feedback: clunky lunge, missing knockback, clunky parry, hitboxes feel off): deflect window 0.13 to 0.16 s; player attack range 2.2 to 1.6 tiles, enemy strike range 2.5 to 1.7 (both now match visual blade reach; blades lengthened to 60/56 px); lunge becomes eased displacement 0.55/0.55/0.70 tiles per swing; knockback on open hits 0.35/0.45 tiles, deflect shove 0.5, block push 0.12, ease-out decay 22 tiles per s squared; deflect hitstop 0.06 to 0.09 s, hit hitstop 0.03 to 0.05 s; dummy windup drift 1.5 tiles per s and approach slack 1.5 to 0.5; hit arcs drawn from Cfg so visuals cannot drift from logic; procedural runtime-synthesized sound cues. Table and Cfg updated together.

## D5. Art direction. OPEN

Placeholders are colored polygons until M7. Pixel art versus vector undecided.

## D6. Roadmap shape. PROPOSAL

M1 through M7 vertical slices as listed in roadmap.md. Addendum 2026-12-12: user directed the first slice to merge M1 and M2 into one combat prototype (feel plus dummy duel in a single build); roadmap.md reflects the merge.

## D7. Isometric projection and movement plane. SETTLED 2026-12-12, projection SUPERSEDED by D9 (2026-12-13)

2:1 dimetric isometric presentation. Combat logic runs on a flat plane in tile units, projected to screen as ((x - y) * 32, (x + y) * 16); the cursor maps back through the inverse projection. 8-way WASD plane movement, no gravity. Jump defers until sweep attacks exist. Supersedes the side-view presentation in game-design.md. The projection is superseded by D9; the flat-plane combat model, tile units, and movement axes survive unchanged inside D9.

## D8. Facing and aiming. SETTLED 2026-12-12

Cursor-anchored 360 degree facing by default; Q or MMB toggles lock-on which overrides facing toward the target, and deflects against the locked target always count as frontal. Guard arcs are generous (75 degrees either side) and attacks lunge with soft magnetism, so the skill budget stays on timing rather than geometry. Decided from the brainstormed option set (cursor, lock-on, hybrid, 8-way with snap assist); the final scheme is revisited after playtesting the prototype.

## D9. Top-down presentation. SETTLED 2026-12-13

Top-down (bird's-eye) presentation replaces the isometric projection, per user correction 2026-12-13 ("when I said isometric, I actually meant top down"). Combat logic stays on the flat plane in tile units exactly as D7 specified; only the projection changes: plane (x, y) renders to screen as (x * T, y * T), square tiles, T = 48 px at prototype zoom (camera zoom retuned in playtest). The cursor maps back through the trivial inverse (screen position divided by T). 8-way WASD plane movement, no gravity, jump still deferred until sweep attacks exist. Entities y-sort by screen y. Supersedes D7's projection only; D8 facing, D4 numbers, and the rest of the combat spec are unchanged.

## D10. Guard timing, body collision, strike resolution, dummy moveset v1. SETTLED 2026-12-15

User playtest 2026-12-15, five items settled together. (1) Guard becomes a fixed-duration state: 0.34 s per press, deflect window 0.16 s inside it, exit by timer only; the old release-based exit swallowed releases that landed during a deflect's hitstop and left the player stuck in guard. (2) Bodies are solid: circle collision, radii 0.30 (player) / 0.38 (dummy) tiles, overlap split 75/25, so the player cannot stand inside the enemy to dodge its arc. (3) Strikes resolve 45% into the active phase on both sides; damage landing at animation start read as clunky. (4) Dummy moveset v1: stab combo C plus two perilous attacks, sweep (360 degrees, unblockable, dashed out of) and lunge (guard useless, dashed or Mikiri-countered: a deflect-timed guard on the thrust costs the dummy 40 posture and a long recover); red telegraphs distinguish perilous from white normal windups; a 4 s cooldown caps perilous frequency. (5) Deathblow bug fix (not a design change): the strike hitbox wedge could stay highlighted after a deathblow; the fix is a regression check, not a numbers change. All numbers live in the combat-system.md table and Cfg together, per D4.

## D11. Pause and reset. SETTLED 2026-12-15

User request 2026-12-15. Pause toggles with Esc (keyboard) or View / Select (controller, JOY_BUTTON_VIEW); the scene tree pauses with a dim overlay and control hints; the existing pause action gains the View binding (it replaces the earlier Start binding from the D3 gamepad addendum). Reset returns the demo to its exact start state with R (keyboard) or Menu / Start (controller, JOY_BUTTON_START) via a new "reset" action added to the input map through tools/setup_input.gd (never hand-edited into project.godot). Reset works while paused and unpauses. Supersedes the "Start = pause (stub)" clause of the D3 gamepad addendum; everything else in that addendum stands. Engine note 2026-12-15: Godot 4.8 has no JOY_BUTTON_VIEW constant; the View / Select button is exposed as JOY_BUTTON_BACK (4), and setup_input.gd binds it so.

## D12. Feel pass v2. SETTLED 2026-12-15

Autonomous feel-quality loop (user directive 2026-12-15): design passes driven by the game-feel canon (Swink's input/response/polish axes, the juice checklist, combat-impact research on shake, hit-lighting, trails and attacker-side whoosh), implemented by subagents, then rated by a fresh Critic subagent on combat feel out of 10, iterating until the critic scores 9.5 or better. This first pass adds: camera shake per event tier (frozen during hitstop), deathblow zoom punch, victim hit flashes, swing-arc trails (white, perilous red), attacker-side whoosh cues, a 0.18 s input buffer on attack/deflect at recovery tails (feel forgiveness, no new mechanics), tweened posture bars, floor slash decals, and deflect-chain escalation (+15% spark/pitch per step within 1.2 s, cap 5). Numbers live in the combat-system.md table and Cfg together, per D4. The visual-truth rule from feel pass v1 holds: every effect draws from the Cfg constants the logic uses.
