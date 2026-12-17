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

## D13. Feel pass v3: readable attacks, real impacts, anti-kite pressure. SETTLED 2026-12-15

Autonomous loop pass v3, driven by two sources: a user-relayed playtest ("enemy attack timings are way too short; stabs and thrusts were terrible to fight; circling + 3 quick attacks + spacing is risk-free; needs Sekiro-style indicators, a longer windup, seeing the sword draw back") and the fresh Critic's 7.5/10 verdict on pass v2 (blocked attacks have no impact; dash is silent and unbuffered; blade motion is linear with no anticipation hold; buffer gaps after a deflect and during hitstun; deathblow has no impact frame; camera does not answer the deflect; perilous attacks are silent until the strike; no HP damage ghost). Settled together:

1. Readable enemy attacks (longer windups, all mirrored in the table): combo A windups 0.42/0.36/0.50 to 0.55/0.48/0.62; combo B 0.45/0.55 to 0.58/0.68; combo C stabs 0.30/0.34 and heavy 0.50 to 0.55/0.60/0.62; sweep 0.55 to 0.65; lunge 0.50 to 0.62. Gaps unchanged.
2. Blade anticipation easing, both fighters: the windup eases out to the cocked angle over the first 70% (Cfg.WINDUP_HOLD_FRAC) and HOLDS it for the rest (the draw-back the playtester asked for), the strike eases out, the recover eases in-out. Endpoints unchanged; resolve point unchanged.
3. Attack indicators: a perilous warn sting (new "perilous_warn" cue) at windup entry of sweep/lunge; telegraph alpha pulses 0.4 to 0.9 at 6 Hz; a red danger mark above the dummy's head during a perilous windup/strike (Sekiro's screen-symbol read).
4. Anti-kite pressure so circling and poke-spacing stop being risk-free: dummy advance speed 3.75 to 5.0; windup facing rate 6 to 9 rad per s; peril cooldown 4.0 to 3.5; sweep pick 0.30 under 1.0 to 0.35 under 1.2 tiles; lunge pick 0.35 to 0.45 in a band widened 2.4-3.4 to 1.8-3.4 tiles (the orbit ring sits inside it).
5. Block impact tier: a blocked strike now hits with 0.03 s hitstop, a 2 px / 0.10 s shake tier, a 0.6-scale warm-white spark at the blade midpoint, and a floating-bar flash on any posture rise >= 4 (0.06 s; deflect-tier rises >= 26 keep the 0.10 s flash).
6. Dash feel: a 0.18 s dash buffer (accepted through guard, an attack's recovery tail, and hitstun; consumed when the state ends, below attack and guard buffers); an ease-out over the final 0.06 s with the total 2.88 tiles preserved; 3 body afterimages at 0.03 s intervals fading over 0.15 s; a "whoosh_dash" cue.
7. Buffer completeness: an attack press lands through the whole guard (buffer = max(0.18, remaining guard)), and attack/guard presses during hitstun buffer at the remaining time; hitstun exits through the same consume path.
8. Deathblow impact frame: the victim holds a 2-frame over-bright white silhouette before hiding; the slash line wipes in over 0.08 s; a 2-frame 0.6-alpha screen flash; the deflect ping layered at pitch 0.7 under the boom.
9. Camera answers the core verb: a deflect zoom kick (rest 1.5 to 1.515 over 0.05 s, ease back 0.12 s) and a 3 px directional kick along attacker-to-defender applied as the first offset when the freeze releases; the deathblow tier gains a +/-1.5 degree rotation; shake offsets are applied divided by the camera zoom so table px are screen px.
10. HUD: an HP damage-lag ghost (dark-red trailing bar, holds 0.15 s, eases to the true HP over 0.35 s).

Numbers live in the combat-system.md table and Cfg together, per D4; the visual-truth rule holds.

## D12. Feel pass v2. SETTLED 2026-12-15

Autonomous feel-quality loop (user directive 2026-12-15): design passes driven by the game-feel canon (Swink's input/response/polish axes, the juice checklist, combat-impact research on shake, hit-lighting, trails and attacker-side whoosh), implemented by subagents, then rated by a fresh Critic subagent on combat feel out of 10, iterating until the critic scores 9.5 or better. This first pass adds: camera shake per event tier (frozen during hitstop), deathblow zoom punch, victim hit flashes, swing-arc trails (white, perilous red), attacker-side whoosh cues, a 0.18 s input buffer on attack/deflect at recovery tails (feel forgiveness, no new mechanics), tweened posture bars, floor slash decals, and deflect-chain escalation (+15% spark/pitch per step within 1.2 s, cap 5). Numbers live in the combat-system.md table and Cfg together, per D4. The visual-truth rule from feel pass v1 holds: every effect draws from the Cfg constants the logic uses.

## D14. Feel pass v4: mash-proof deflect, a death beat, a deterministic harness. SETTLED 2026-12-16

Autonomous loop pass v4, driven by the pass v3 Critic's 7.6/10 verdict: a ~6 Hz guard mash auto-deflects 88% of strikes (a press re-armed the window the moment the previous one had expired, D10's re-press clause); the test suite is non-deterministic across runs (presentation ticking in _process on wall-clock deltas while the logic is _physics_process under --fixed-fps); player death has no impact treatment; the deflect zoom kick 1.5 to 1.515 is invisible (~1%); the perilous telegraph pulses on its own clock and says category but not time-to-resolve; the bar-flash "tiers" differ only by 0.06 vs 0.10 s of the same white. Settled together:

1. Mash-proof deflect (supersedes D10's re-press clause): a press_guard while a guard is already up is IGNORED - no window re-arm. The guard runs its full 0.34 s GUARD_TOTAL and expires on its timer; only a press after expiry re-arms the window. Best case is 0.16 s of window per 0.34 s press, so a mash covers under half the time and timing is the skill again. The punish that makes the reduced coverage matter already exists in code and the table: a block costs the blocker self posture, 14 light / 20 heavy (BLOCK_POSTURE / BLOCK_POSTURE_HEAVY), plus the block hitstop and shake tier.
2. Guard cancel after the window: press_attack or press_dash while in GUARD with guard_age past the 0.16 s DEFLECT_WINDOW cancels the guard at once into the attack / dash (the dash only if its cooldown is ready; otherwise the press is refused and the guard runs on). Presses INSIDE the window keep the feel-pass-v3 buffered-through-guard paths, so a deflect-timed press is never dropped. The perfect deflect no longer has the longest dead time.
3. Player death beat: the HUD connects player.died to a "DEFEAT" feedback callout (red, top priority), a new "death" camera shake tier (9 px / 0.30 s), a new "player_death" cue (0.6 s, a 220 -> 55 Hz falling tone under soft noise, synthesized like every other cue) and a red screen flash (0.35 alpha fading over 0.30 s). flash_screen gains an optional tint, default white, so the deathblow flash is unchanged.
4. Deflect zoom kick: 1.5 to 1.56 (was 1.515); rise 0.05 s and ease-back 0.12 s unchanged.
5. Phase-locked perilous telegraph (supersedes D13 item 3's pulse): during WINDUP the telegraph alpha is driven by windup progress = state_time / windup_time: alpha = lerp(0.4, 0.9, progress), held at 0.9 through STRIKE; the danger mark scales 0.9 + 0.35 * progress with the same progress. The free-running 6 Hz pulse is removed (TELEGRAPH_PULSE_HZ and DANGER_MARK_HZ deleted); the ring and line now read time-to-resolve.
6. Bar flash tiers by color: a block-tier rise (>= 4 posture) flashes the floating posture bar orange (Color(1.0, 0.6, 0.2)) for 0.06 s; a deflect-tier rise (>= 26) flashes white for 0.10 s and scales the bar x1.3 for the flash's length. The timing split is unchanged; the color and the scale are the new read.
7. Heavy anticipation: the dummy cocks heavy swings to -75 degrees over the same draw-back hold (light slashes keep -50; the player's own -40 cock is unchanged), so the heavy finisher reads from the windup alone.
8. Deterministic harness: the presentation ticks the tests assert on - camera shake decay and kick, the floating-bar flash decay, the HUD ghost / feedback / screen-flash ticks, the floor-mark fade - move from _process to _physics_process, so --fixed-fps drives them on the same clock as the logic. The test harness also pins the global RNG for the run (the dummy's idle AI rolls its combos and perilous picks on the engine-randomized global generator, so hit timings and every frame-counted read downstream drifted run to run); the game itself keeps its variety. The suite must run green 5 consecutive times with an identical count (and, with the seed, identical output).
9. Small fixes from the Critic: the dummy's HP death (non-deathblow) holds the same 2-frame over-bright white silhouette as the deathblow before the corpse hides (it popped instantly); the HUD HP bar back panel goes opaque near-black with a 1 px light border (was dark-on-dark and read as a hole); swing_trail.gd renames its `color` parameters, which shadowed Polygon2D.color.

Numbers live in the combat-system.md table and Cfg together, per D4; the visual-truth rule holds.

## D15. Feel pass v5: input trust and visual truth. SETTLED 2026-12-16

Autonomous loop pass v5, driven by the pass v4 Critic's 7.3/10 verdict (its top fix: a press whose just-pressed frame lands inside a hitstop is dropped whole, because Player._physics_process returns on Hitstop.active() before _poll_input() runs, and the suite cannot see it because its checks call the press methods directly) and two user playtest reports from 2026-12-16 (a red hitbox-like wedge shows at the deathblow, and ghosting horizontal bars appear after a landed attack). Settled together:

1. Hitstop input capture. The player polls input on every physics frame, frozen or not. A press during a hitstop takes the same press path as on any other frame: every combat timer is frozen, so a press that starts an action at once is indistinguishable from one fired on the first unfrozen tick, and a buffered press consumes through the existing priority (attack over guard over dash) with the standard 0.18 s buffer semantics. No press is dropped for landing inside a freeze again. The regression checks inject real input events (Input.parse_input_event, the gamepad suite's path) during a live freeze instead of calling the press methods.
2. Guard renewal buffer. A guard press arriving in the final 0.06 s of a live guard (new Cfg.GUARD_RENEWAL_BUFFER) buffers a renewal that fires the tick the guard expires. D14 stands unchanged: the press does not re-arm the live guard's deflect window; it only queues the next guard, so a mash still cannot widen the window. Measured in the suite's 6 Hz mash scenario, chained renewals remove the idle gaps between guards, so deflects rise from 4 of 12 strikes to 6 of 12, which is the per-guard coverage bound (0.16 s of window per 0.34 s guard) and no further; the other 6 strikes remain posture-costing blocks.
3. Deathblow color language. Red is reserved for enemy danger and hitboxes: the perilous telegraphs, the dummy's strike flash, its guard ring. The player's deathblow is white-hot. The DeathblowArc's scene color was red (1, 0.15, 0.15) under a white alpha-only modulate, so the player's own payoff drew in the enemy's hitbox color; it now renders in the bright slash tone, pinned by a Player constant applied at ready so the scene file cannot drift from it. The dummy's death flash drops its filled red sector (built from the same arc-points shape as the strike hitbox wedge); the wiping warm-white slash line and the white silhouette beat carry the deathblow. Deathblow timing, zoom, shake, screen flash and silhouette are unchanged.
4. Floor marks are floor decals (the ghosting bars fix). The bars in the playtest report are the D12 floor slash decals: an intended effect rendering wrong in three compounding ways. Each mark spawned at the victim's body center, so the open hit's knockback left it floating in the open space between the fighters; it drew near-white at 0.55 alpha, brighter than any floor tile, so it read as a UI bar rather than a floor score; and it lived 6.0 s, stacking up to 32 bright bars around the player. The decal stays; the rendering is fixed: marks spawn at the blade contact point (the victim's edge toward the attacker: center plus the toward-attacker direction times the victim's body radius), draw at 0.35 alpha, and fade over 2.0 s (Cfg.FLOOR_MARK_FADE 6.0 to 2.0; table and Cfg updated together per D4).
5. Doc truth. The Training dummy pattern prose in combat-system.md still carried pre-D13 numbers (4 s perilous cooldown, sweep pick under 1.0 tiles, lunge band 2.4 to 3.4); it now matches the table and Cfg (3.5 s, under 1.2 tiles, 1.8 to 3.4), per D4's one-truth rule.

Numbers live in the combat-system.md table and Cfg together, per D4; the visual-truth rule holds.
