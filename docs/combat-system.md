# Combat System Spec (Sekiro-like, top-down 2D)

Status: SETTLED for the combat prototype (M1-2 merged). Numbers are prototype truth and live in one place: the table below, mirrored by game/scripts/combat/combat_config.gd (class Cfg). Retuning changes both together (D4); this table is the current truth. Decision register: docs/decisions.md. Pass-by-pass history lives in git history.

Standing rules:
- Visual truth: every effect draws from the same Cfg constants the logic checks (hit arcs, blades 60/56 px, shake, sparks), so on-screen hitboxes cannot drift from logic.
- Sound is hybrid (D27): the CEO-approved ElevenLabs samples play for deflect, deathblow, stagger, block, hit and the light / heavy whooshes from game/assets/audio/samples/ (free-plan generations, personal playtest use only); every other cue is synthesized at runtime.

## Presentation (D9)

- Top-down projection: combat logic runs on a flat plane in tile units; plane (x, y) renders to screen as (x * T, y * T), square tiles, T = 48 px at prototype zoom; the cursor maps back through the trivial inverse (screen position / T).
- Movement is 8-way on the plane (A/D = plane x, W/S = plane y, normalized diagonals); on a gamepad the left stick moves with full analog magnitude (deadzone 0.2, walk and run by tilt). No gravity, no jump in the prototype; jump defers until sweep attacks exist.
- One arena room with plane-space boundary clamps. Entities y-sort by screen y so overlaps read correctly.

## Facing and aiming (D8)

- Default: cursor-anchored facing. Body and weapon face the cursor, full 360 degrees, plane space. Without lock-on, guard softly tracks the nearest frontal threat.
- Tab / MMB toggles lock-on (range 12.5 tiles, turn rate 12 rad per s): facing lerps to the tracked enemy; deflects against the locked target always count frontal. (Q moved to the healing flask, D18.)
- Gamepad: the right stick replaces the cursor as aim device (deflection past 0.25 sets facing; last-used device wins between stick and cursor; lock-on overrides both). Left stick moves; X attacks, RT deflects, B dashes, RB lock-on (D3).
- Guard checks use a generous frontal arc (75 degrees either side); attacks lunge forward with soft magnetism. Design intent: skill lives in timing, not geometry; aiming misses feel nearly impossible, timing misses are the game.

## Resources

- HP. Player and enemies. Dummy respawns for iteration; player death is a stub reset in the prototype.
- Posture. Second bar on both sides. Fills on blocked hits and on the attacker when its attack is deflected. At max: posture break. Posture decays only after a pause since the last posture event; the player decays faster than enemies.

## The one-button deflect (core rule)

Pressing deflect raises guard for a FIXED duration: 0.34 s total, never dependent on how long the button or trigger is held. The first 0.16 s of that state is the deflect window; a strike landing inside it deflects (no HP loss, no self posture, attacker's posture spikes, attacker shoved). A strike landing after the window but within the 0.34 s is a block: no HP loss, self posture fills. No guard: hit. The state ends on its own timer and returns to idle; releasing early changes nothing. A press while a guard is already up is ignored (no window re-arm): the guard runs its full 0.34 s and expires, and only a press after expiry re-arms the window, so mashing cannot auto-deflect - at best 0.16 s of every 0.34 s press is a window, and every strike that lands in the rest is a block that costs self posture. Past the window an attack or dash press cancels the guard at once (D14). Deflect does not interrupt an enemy combo; only posture break does. Blocking the heavy finisher costs more than deflecting it.

## Numbers (prototype v1)

| Value | Number |
|---|---|
| Deflect window | 0.16 s from press |
| Guard total duration | 0.34 s fixed per press (window + follow-through block); a press during a live guard is ignored, the next press after expiry re-arms; an attack or dash press past the 0.16 s window cancels the guard at once (the dash needs its cooldown ready); a guard press in the final 0.06 s of a live guard buffers a renewal that fires at expiry, without re-arming the live window (D15) |
| Guard arc | 75 degrees either side of facing (auto vs locked target) |
| Player HP / posture | 100 / 100 |
| Player posture decay | 12 per s after 1.1 s pause |
| Player move speed | 8 tiles per s (40% while guarding) |
| Player attack damage (combo 1, 2, 3) | 12, 12, 20 (third is heavy) |
| Player attack vs guard: posture per hit | 8, 8, 12 |
| Player attack timings (windup / active / recover) | 0.16 / 0.08 / 0.22; 0.16 / 0.08 / 0.22; 0.22 / 0.10 / 0.30 |
| Player attack range / arc / lunge | 1.6 tiles / 55 degrees / lunge 0.55, 0.55, 0.70 tiles per swing, eased (fast start, still by end of active) |
| Combo input buffer | 0.35 s |
| Deflect: attacker posture spike | 26 light, 34 heavy |
| Block: self posture | 14 light, 20 heavy |
| Posture damage scaling (D20) | every posture charge from a strike (block cost, deflect charge, Mikiri charge) is multiplied by 1.0 + the receiver's missing HP fraction (1.0x at full HP, 1.5x at half, 2.0x at zero), computed from whoever receives the posture, both sides alike; the prices in this table are the full-HP bases |
| Enemy strike damage | 18 light, 28 heavy |
| Enemy strike range / arc | 1.7 tiles / 60 degrees |
| Dash | 0.18 s, 0.15 s i-frames, speed 16 tiles per s, cooldown 0.8; ease-out over the final 0.06 s (total 2.88 tiles preserved); buffered 0.18 s from guard, an attack's recovery tail or hitstun; 3 body afterimages at 0.03 s intervals fading over 0.15 s; whoosh_dash cue |
| Hitstun on unblocked hit | 0.25 s |
| Strike resolve point | 45% into the active phase, both player and dummy (damage lands mid-swing, never at animation start) |
| Body collision | solid circles, radii player 0.30 / dummy 0.38 tiles; overlap split 75% player / 25% dummy; skipped for dead bodies; applies during dash and lunges (bodies never overlap) |
| Knockback on open hit | victim 0.35 tiles light, 0.45 heavy, ease-out |
| Deflect shove | attacker 0.5 tiles, applies even mid-swing (the one thing that moves a guarding dummy) |
| Block push | blocker 0.12 tiles |
| Knockback decay | 22 tiles per s squared; frozen while hitstop is active; no hit knockback on guarding dummy states |
| Posture break stagger | player 1.0 s (posture resets to 40%); the dummy's stagger is the deathblow window below |
| Deathblow | range 2.5 tiles; a posture break opens a 3.0 s stunned window (D17): an attack resolving inside it executes, outside it nothing auto-converts; window expiry recovers the dummy at 50% posture; the posture break is the ONLY path (D20: the former HP-at-or-below-30% path is removed, and execute_deathblow itself refuses outside the window); an enemy otherwise dies only at 0 HP |
| Pressure (D17, proof tightened by D18) | while the player stays outside strike range with no strike resolving, a clock runs; at 2.5 s the dummy enters pressure: its posture decay pauses and its advance bursts to 9.0 tiles per s, until the next CONTACT resolution on either side (hit, block, deflect, Mikiri, or a dash i-frame miss; a swing resolving into air resets nothing); the dummy's posture decay pauses from the moment the clock starts counting, not only once pressure flips; the guard ring kindles at the clock's halfway point and blends toward warm orange across the remaining fraction while it gathers, and holds warm orange while pressure is active; a "pressure_sting" cue sounds once as pressure engages (D19) |
| Enemy deflect and riposte (D18, margin and second form D19) | phase 5 only, and only while the dummy stands in guard (advance / idle guard): player attacks it blocks count inside a sliding 2.5 s window (each counted block refreshes it); at 3 counted blocks the dummy is armed and the NEXT player swing into its guard is deflected (the player pays the standard deflect posture charge, 26 / 34 heavy (scaled per D20 like every charge), and recoils open for 0.42 s); the dummy ripostes at once on a 0.45 s windup: a light slash inside 1.25 tiles of the deflect, a light stab (the combo C silhouette, a normal deflectable strike, never perilous) at or beyond it; while counted blocks stand the guard ring holds pale gold, brightening per block; blocks taken mid-swing and hits on an open dummy never count |
| Healing flask (D18) | the "heal" action (Q on keyboard, D-pad up on a pad): 3 charges; a drink takes 0.9 s standing still and heals 40 HP evenly across the drink; the charge is spent when the drink starts, and a hit interrupts the drink keeping only the heal already drunk; charges refill on the player's death and on a fresh start, and on nothing else (a dummy kill does not refill); the press is polled and buffered like the combat presses and consumes last in the buffer priority; a "flask_raise" cue sounds as the drink starts and a "flask_done" tick when a drink completes uninterrupted (D19) |
| Kill streak (D18) | consecutive enemy defeats (deathblows and HP kills both count) without a player death, shown on the HUD as "STREAK xN" (with the run's "BEST xM" once a death has left the best ahead); run state that survives the dummy's respawn and the death-retry reload; the player's death resets the live streak to 0 |
| Dummy HP / posture / decay | 120 / 100 / 6 per s after 1.4 s pause |
| Dummy move speed | 5.0 tiles per s while advancing |
| Dummy windup drift | 1.5 tiles per s toward the player during windup, stopping at 1.2 tiles separation |
| Dummy windup facing rate | 9 rad per s while winding up (locks at STRIKE), so circling the arc is not free |
| Approach slack | 0.5 tiles beyond strike range |
| Dummy combos | A: 3 slashes (windup 0.55, 0.48, 0.62; gaps 0.25, 0.22; third heavy). B: 2 slashes (0.58, 0.68; gap 0.30; second heavy). C: stab, stab, heavy slash (windup 0.62, 0.65, 0.62; gaps 0.20, 0.24; D20 fairness floor: no combo thrust windup below the taught lunge windup 0.62). D (D17): slash, delayed slash, heavy slash (windup 0.55, 0.95, 0.62; gaps 0.25, 0.22); the delayed swing's cocked pose holds far past the learned beat and its blade reads gold through the windup, and a low "delayed_hold" cue sounds once as the cocked pose settles into the hold (D18). E (D18): slash, quickened slash, heavy slash (windup 0.55, 0.40, 0.62; gaps 0.25, 0.22); the quickened swing is the shortest windup in the moveset, arriving ahead of the learned beat, and carries its own "whoosh_quickened" cue (D19) |
| Stab swing | windup 0.55 / active 0.10 / range 1.9 tiles / arc 12 degrees; light damage; telegraph is the sword pointing at the player through the draw-back hold |
| Sweep (perilous) | windup 0.65 (red ring telegraph at the 1.45 tile radius), active 0.16, resolves at 45%; hits everything within 1.45 tiles in 360 degrees; damage 22; unblockable and undeflectable (guard does nothing; dash out or eat it) |
| Lunge (perilous) | chosen from 1.8 to 3.4 tiles separation; windup 0.62 with a red line telegraph, facing locks at windup end; through the windup the dummy coils (body pulled back 10 px, sword 16 px along the facing, on the windup's cock shape, D28); dash 2.2 tiles over 0.22 s, presenting a thrust lance along the locked direction instead of a slash crescent (D28, interim code-drawn until Art's thrust sheet); hit at dash end if within 0.9 tiles and 30 degrees of the lunge direction (a player dashing into it resolves at first contact inside the same test, D25); damage 30; guard does nothing at all (a raised guard, timed or not, eats it whole, D25); the answers are dashing into it (the Mikiri counter), dash i-frames, or staying out of its line |
| Mikiri counter | a lunge thrust resolving while the player is dashing toward the attacker (D25: in the DASH state, dash direction within 60 degrees of the direction to the attacker, dot > 0.5): no damage or posture to the player; dummy takes 40 posture, is shoved 0.3 tiles and forced into recover for RECOVER + 0.4 s; 0.12 s hitstop; white stomp flash and its own sound cue |
| Perilous cooldown | at least 3.5 s between perilous attacks; sweep picked 35% of the time when separation is under 1.2 tiles; lunge picked 45% of the time in its band; otherwise normal combos |
| Teaching phases (D16) | the encounter runs phases 1 to 5 gating move SELECTION only (execution, damage, posture and timings never change): 1 = the single teach slash only; 2 = combo A only; 3 = sweep only; 4 = lunge only; 5 = the full mixed moveset (the rows above). Advancement is by demonstrated answer only, no timers or fail states; counters persist across respawns inside a phase, a respawn respects the live phase, and reset returns to phase 1, except that a reset after a player death restores the phase the player died in (D17) |
| Teach slash (phase 1) | one light slash, windup 0.55 (combo A swing 1 alone, no follow-up swings) |
| Phase advances (D16, phase 3 amended by D17) | phase 1: 3 player deflects; phase 2: a posture break followed by a deathblow inside its window; phase 3: 2 sweeps resolved with no player damage (dashed through, dashed away, or out of the ring; a sweep the player eats does not count, and a killing sweep does not count); phase 4: 1 Mikiri counter |
| Teaching prompt (D16, phase 5 lessons D19) | one HUD label whose text is the dummy's phase prompt for the live phase (the deflect count in phase 1, the survived count in phase 3); retires on the phase advance, never on a timer; phase 5 first teaches its own systems with two one-time lessons through the same prompt: the guard lesson on first entry (the gold ring arms the dummy's deflect), then the flask lesson the first time the player is hurt in phase 5 with charges remaining; each holds for 3.0 s and shows once per run, and the completion line follows and fades after 3.0 s |
| Blade anticipation easing | windup eases out to the cocked angle over its first 70% and holds the last 30% (the draw-back read); strike eases out; recover eases in-out; both fighters, endpoints and resolve point unchanged; the dummy's heavy swings cock to -75 degrees (light slashes keep -50, the player's own cock stays -40) |
| Attack indicators | hitbox fill telegraph (D28): every enemy windup displays the attack's actual hitbox (the resolve geometry: the swing's range x arc sector, the sweep's disc, the lunge's hit sector at the dash-end point) as a faint full-shape ghost with a fill whose outer radius grows 0 to 100 percent with windup progress, driven by the state machine's own progress so it cannot desync; in a combo only the first swing shows it, follow-ups omit it; it hides on the resolve tick, where the strike flash confirms. Perilous attacks add on top: warn sting at windup entry; telegraph alpha fills 0.4 to 0.9 with windup progress (state_time / windup time) and holds 0.9 through the strike; the perilous indicator above the dummy during a perilous windup/strike (D26: the authored indicator sprite in the danger mark container - it draws itself in on windup entry and holds its final frame; the container still swells 0.9 + 0.35 x progress) |
| Strike flash (D28) | at the resolve, a brief flash of the real hitbox wedge (red, 0.3 peak alpha, 0.12 s): the resolve confirmation. It used to fade over 0.25 s and lingered on the sprite trail as a drawn arc; the geometry and the resolve instant are unchanged |
| Hitstop | deflect 0.09 s, hit 0.05 s, mikiri 0.12 s, block 0.03 s, deathblow 0.45 s |
| Camera shake (amplitude / duration) | light hit 3 px / 0.12 s; heavy hit 5 px / 0.16 s; deflect 4 px / 0.14 s with a 3 px directional kick along attacker-to-defender; mikiri 6 px / 0.18 s; block 2 px / 0.10 s; posture break 8 px / 0.25 s; deathblow 10 px / 0.40 s with a +/-1.5 degree rotation; player death 9 px / 0.30 s; px are screen px (offset applied divided by the camera zoom); frozen while hitstop is active. Trauma model (D19): each event adds sqrt(px / 10) trauma, trauma decays linearly at 2.5 per s, and the output amplitude is 10 px times trauma squared, so a lone event peaks at its tier's px and stacked events escalate toward the 10 px ceiling; the tiers keep their nominal life, kick and rotation under the stronger-replaces envelope |
| Camera zoom | deathblow punch 1.5 to 1.62 across the beat; deflect kick 1.5 to 1.56 (rise 0.05 s, ease back 0.12 s) |
| Block feedback | 0.03 s hitstop, 2 px / 0.10 s shake, block spark sprite at the blade midpoint (D26: the authored block sheet, the deflect burst's smaller duller sibling), floating-bar flash on any posture rise >= 4 (orange 1.0/0.6/0.2, 0.06 s; a deflect-tier rise >= 26 flashes white 0.10 s and scales the bar x1.3 for the flash) |
| Hit flash | victim white tint 0.15 s on HP damage (D24, was 0.08: the anchored body flash carries the open-hit landing read now that the floor decals are removed); guarding dummy's arc red 0.10 s on posture landing; plus the hit flash sprite on the victim on every open hit (D26, 250 ms, a child of the victim) |
| Swing trail | the authored crescent sprite (player and dummy sheets, white / perilous red), rotated to the swing's centre angle, scaled per swing so the crescent's outer edge lands on the swing's real reach (D28: the sheets' crescents measure 45.7 / 48.6 px against 76.8 / 81.6 px hitbox reaches), its frame derived from the blade's eased active-phase progress each tick, consecutive swings alternating the crescent's mirror (D28), 0.15 s fade after the phase (D26; the polygon ribbon drew the literal hitbox arc - that visual-truth role belongs to the hitbox telegraph and the strike flash now). The lunge shows no crescent: a code-drawn thrust lance (D28) until Art's thrust sheet lands |
| Posture-break burst | the burst sprite on the broken combatant (D26, 600 ms, a child of the victim), on top of the bar flash and the break shake |
| Swing whoosh | attacker-side cue at active entry, pitch and duration by weight (light, heavy, stab, perilous); dash has its own whoosh_dash at dash start; D27: light and heavy play the approved samples, stab and perilous stay synthesized |
| Sampled cues (D27) | deflect = the three approved takes dealt round-robin (the chain pitch-stepping is unchanged); deathblow = the approved take, with a deflect pool variant layered at pitch 0.7 under it; stagger (posture break) = the batch 2 perilous-warning take, reassigned by the CEO; block = batch 2 posture-break take B, reassigned by the CEO; hit = the batch 2 block take (primary) alternating round-robin with the batch 2 hit take; whoosh_light / whoosh_heavy = the approved batch 2 takes. Mikiri and perilous_warn keep their synthesized cues (both Mikiri takes rejected; the warning take reassigned; batch 3 pending either way). Sampled cues play through a deeper voice pool (deflect 6, others 4) so chains never steal a ringing voice |
| Deathblow impact frame | 2-frame over-bright white silhouette before the corpse hides (the dummy's HP death holds the same silhouette); the deathblow burst sprite plays its authored 800 ms at the death spot on the physics clock (D26, replacing the code-drawn slash line and its wall-clock tween); 2-frame 0.6-alpha screen flash; a deflect pool variant layered at pitch 0.7 under the sampled deathblow (D27) |
| Player death beat | "DEFEAT" callout in red at top priority (fades over 0.3 s), naming the missed answer for the killing strike (D17: a normal strike reads as a late deflect, a sweep names the dash, a lunge names the Mikiri; D19: a stab names its own straight-on deflect lesson); death shake tier 9 px / 0.30 s; "player_death" cue (0.6 s, 220 to 55 Hz falling tone under soft noise); red screen flash 1.0/0.1/0.1 at 0.35 alpha fading over 0.30 s |
| Input buffer | 0.18 s at the tail of attack, guard and dash recovery (attack and deflect presses buffer); an attack press inside the guard's 0.16 s window lands through the rest of the guard (buffer = max(0.18, remaining guard)), past it the press cancels the guard (D14); attack / guard / dash presses during hitstun buffer at the remaining time; input is polled during hitstop too, so a press landing inside a freeze is captured and fires through the same buffer priority instead of being dropped (D15); a guard press in the final 0.06 s of a live guard buffers a renewal (D15) |
| Posture bar tween | 0.12 s ease-out on fill and drain; posture break flashes the bar |
| Deflect chain | within 1.2 s: spark scale and cue pitch +15% per step, cap 5 steps |
| Contact spark (D20, D26) | the deflect burst sprite tracks the live blade midpoint between the two combatants every physics tick (the Mikiri sprite tracks the player) and lives 0.5 s on a physics-ticked age that honors hitstop (D26: the code-drawn spark aged through the freeze, burning 18-24% of its life inside it) |
| HP damage ghost | dark-red trailing bar on the HUD holds 0.15 s then eases to the true HP over 0.35 s; the bar's back panel is opaque near-black with a 1 px light border |
| Lock-on | range 12.5 tiles, turn rate 12 rad per s |
| Arena | 16 x 16 tiles, playable plane 1..15, camera follows the player |

## Training dummy pattern

States: advance, guard, attack combo, recover, posture-broken (the deathblow window), dead. Guard is the default: player attacks into guard cost the dummy posture, no HP. Hyper-armor during its swings. After each combo it is open for 1.1 s: attacks land full damage. Respawns 2 s after death. Normal windups telegraph white and perilous attacks telegraph red from windup start, so the two read differently at a glance: the sweep (360-degree ring, guard useless, dash out) and the lunge (committed thrust from range, answered only by dashing into it (Mikiri) or out of its line). The AI picks by separation under the perilous cooldown: under 1.2 tiles it mixes in sweeps to punish crowding, in the 1.8 to 3.4 band it lunges, otherwise it plays combos. In phase 3 the dummy closes to sweep-pick range before sweeping.

Teaching phases (D16): the full pattern is phase 5 of a staged encounter that gates move SELECTION only (execution numbers never change). 1: single teach slash, learn the timed deflect (3 deflects). 2: combo A only, the block-vs-deflect posture economy (a posture break, then a deathblow inside its window). 3: sweep only, the dash escape (2 sweeps with no player damage; an eaten sweep never counts). 4: lunge only, the Mikiri answer (1 counter). 5: the full mixed moveset, which then teaches its own systems once per run (the gold-ring guard lesson, then the flask lesson). The HUD prompt (one label fed by the dummy's phase prompt, one source for screen and suite) retires on demonstrated success, never on a timer. Advancement is demonstration only: no timers, no fail states, counters persist across respawns, a deathblow respawn keeps the live phase, a player-death retry restores the phase died in, and a reset pressed alive returns to phase 1.

## Deterministic test harness (D14 onward)

All presentation the suite asserts on ticks in _physics_process (camera shake, floating-bar flash, HUD ghost / feedback / screen flash, the SpriteFx sprite effects), and so does the hitstop countdown (D22), so --fixed-fps drives them on the same clock as the logic. The simulation runs on a fixed 60 Hz physics clock with physics interpolation on and camera position smoothing off (D22): rendering interpolates between ticks, so combat timing is identical at any display refresh rate. The harness pins the global RNG (the dummy's idle AI rolls on it); the game itself keeps its variety. Regression checks inject real input events (Input.parse_input_event), including presses during live hitstops. Gate: the suite runs green 5 consecutive times with identical output; new audible events are proven once-per-event by cue counts against a neighbor event.

## Deferred

Resurrection, enemy archetypes beyond the dummy, damage baseline tuning for grunts and the mini-boss. Jump stays deferred (the prototype's sweep answer is the dash).

## Pause and reset (D11)

Pause toggles with Esc / View: dim overlay with control hints, scene tree paused. Reset (R / Menu) reloads the scene so nothing can drift from the start state; works while paused and unpauses. One exception (D17): if the player died, the reload restores the teaching phase died in.

## Rules kept open for later milestones

3. Deathblow conditions beyond the prototype (the prototype is posture break only since D20).
4. Resurrection: charges per life, cost, enemy repositioning on revive.
5. Enemy archetypes v1: sword grunt (deflect tutorial), spear user (anti block), shield brute (posture sponge), one named mini-boss duel.
6. Damage baseline: 2 to 3 hits to kill a grunt; a mini-boss takes 2 to 3 deathblows.
