# Combat System Spec (Sekiro-like, top-down 2D)

Status: SETTLED for the combat prototype (M1-2 merged) 2026-12-12 via decisions D4, D8, D9. D7's projection was superseded by D9 (top-down) on 2026-12-13; its flat-plane combat model is retained. Numbers are prototype v1 and live in one place: the table below, mirrored as game/scripts/combat/combat_config.gd (class Cfg). Retuning changes both together. Feel pass v1 (2026-12-13, user playtest feedback) retuned ranges, knockback and deflect feel under D4; the table below is the current truth.

## Presentation (D9)

- Top-down (bird's-eye) projection. Combat logic runs on a flat plane in tile units; plane (x, y) renders to screen as (x * T, y * T), square tiles with T = 48 px at prototype zoom. The cursor maps back through the trivial inverse (screen position divided by T).
- Movement is 8-way on the plane (A/D = plane x, W/S = plane y, normalized diagonals); on a gamepad the left stick moves with full analog magnitude (deadzone 0.2, walk and run by tilt). No gravity, no jump in the prototype; jump defers until sweep attacks exist.
- One arena room with plane-space boundary clamps. Entities y-sort by screen y so overlaps read correctly.

## Facing and aiming (D8)

- Default: cursor-anchored facing. Body and weapon face the cursor, full 360 degrees, in plane space.
- Tab / MMB toggles lock-on: facing lerps to the tracked enemy instead. Deflects against the locked target always count as frontal. (D18: Q moved to the healing flask, Vikas's settled binding; Tab takes lock-on's keyboard slot.)
- Gamepad: the right stick replaces the cursor as the aim device (deflection past 0.25 sets the facing angle; the most recently used device wins between stick and cursor; lock-on overrides both). Left stick moves with full analog magnitude; X attacks, RT deflects, B dashes, RB toggles lock-on (D3 gamepad addendum, 2026-12-14).
- Guard checks use a generous frontal arc (75 degrees either side of facing); attacks lunge forward with the facing. Design intent: the skill lives in timing, not geometry. Aiming misses should feel nearly impossible; timing misses are the game.

## Resources

- HP. Player and enemies. Dummy respawns for iteration; player death is a stub reset in the prototype.
- Posture. Second bar on both sides. Fills on blocked hits and on the attacker when its attack is deflected. At max: posture break. Posture decays only after a pause since the last posture event; the player decays faster than enemies.

## The one-button deflect (core rule)

Pressing deflect raises guard for a FIXED duration: 0.34 s total, never dependent on how long the button or trigger is held. The first 0.16 s of that state is the deflect window; a strike landing inside it deflects (no HP loss, no self posture, attacker's posture spikes, attacker shoved). A strike landing after the window but within the 0.34 s is a block: no HP loss, self posture fills. No guard: hit. The state ends on its own timer and returns to idle; releasing early changes nothing. A press while a guard is already up is ignored (no window re-arm): the guard runs its full 0.34 s and expires, and only a press after expiry re-arms the window, so mashing cannot auto-deflect - at best 0.16 s of every 0.34 s press is a window, and every strike that lands in the rest is a block that costs self posture. Past the window an attack or dash press cancels the guard at once (D14). Deflect does not interrupt an enemy combo; only posture break does. Blocking the heavy finisher costs more than deflecting it.

Guard-timing rule (2026-12-15, replaces hold-based guard): the old design exited guard on button release, but a release that lands during a deflect's hitstop is swallowed (combatants skip input polling while frozen), leaving the player stuck in guard with no timeout. The fixed-duration state removes the release edge entirely; the timer always ends the guard.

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
| Deathblow | range 2.5 tiles; a posture break opens a 3.0 s stunned window (D17): an attack resolving inside it executes, outside it nothing auto-converts; window expiry recovers the dummy at 50% posture; also available while enemy HP is at or below 30% (no window on that path) |
| Pressure (D17, proof tightened by D18) | while the player stays outside strike range with no strike resolving, a clock runs; at 2.5 s the dummy enters pressure: its posture decay pauses and its advance bursts to 9.0 tiles per s, until the next CONTACT resolution on either side (hit, block, deflect, Mikiri, or a dash i-frame miss; a swing resolving into air resets nothing); the dummy's posture decay pauses from the moment the clock starts counting, not only once pressure flips; the guard ring kindles at the clock's halfway point and blends toward warm orange across the remaining fraction while it gathers, and holds warm orange while pressure is active; a "pressure_sting" cue sounds once as pressure engages (D19) |
| Enemy deflect and riposte (D18, margin and second form D19) | phase 5 only, and only while the dummy stands in guard (advance / idle guard): player attacks it blocks count inside a sliding 2.5 s window (each counted block refreshes it); at 3 counted blocks the dummy is armed and the NEXT player swing into its guard is deflected (the player pays the standard deflect posture charge, 26 / 34 heavy, and recoils open for 0.42 s); the dummy ripostes at once on a 0.45 s windup: a light slash inside 1.25 tiles of the deflect, a light stab (the combo C silhouette, a normal deflectable strike, never perilous) at or beyond it; while counted blocks stand the guard ring holds pale gold, brightening per block; blocks taken mid-swing and hits on an open dummy never count |
| Healing flask (D18) | the "heal" action (Q on keyboard, D-pad up on a pad): 3 charges; a drink takes 0.9 s standing still and heals 40 HP evenly across the drink; the charge is spent when the drink starts, and a hit interrupts the drink keeping only the heal already drunk; charges refill on the player's death and on a fresh start, and on nothing else (a dummy kill does not refill); the press is polled and buffered like the combat presses and consumes last in the buffer priority; a "flask_raise" cue sounds as the drink starts and a "flask_done" tick when a drink completes uninterrupted (D19) |
| Kill streak (D18) | consecutive enemy defeats (deathblows and HP kills both count) without a player death, shown on the HUD as "STREAK xN" (with the run's "BEST xM" once a death has left the best ahead); run state that survives the dummy's respawn and the death-retry reload; the player's death resets the live streak to 0 |
| Dummy HP / posture / decay | 120 / 100 / 6 per s after 1.4 s pause |
| Dummy move speed | 5.0 tiles per s while advancing |
| Dummy windup drift | 1.5 tiles per s toward the player during windup, stopping at 1.2 tiles separation |
| Dummy windup facing rate | 9 rad per s while winding up (locks at STRIKE), so circling the arc is not free |
| Approach slack | 0.5 tiles beyond strike range |
| Dummy combos | A: 3 slashes (windup 0.55, 0.48, 0.62; gaps 0.25, 0.22; third heavy). B: 2 slashes (0.58, 0.68; gap 0.30; second heavy). C: stab, stab, heavy slash (windup 0.55, 0.60, 0.62; gaps 0.20, 0.24). D (D17): slash, delayed slash, heavy slash (windup 0.55, 0.95, 0.62; gaps 0.25, 0.22); the delayed swing's cocked pose holds far past the learned beat and its blade reads gold through the windup, and a low "delayed_hold" cue sounds once as the cocked pose settles into the hold (D18). E (D18): slash, quickened slash, heavy slash (windup 0.55, 0.40, 0.62; gaps 0.25, 0.22); the quickened swing is the shortest windup in the moveset, arriving ahead of the learned beat, and carries its own "whoosh_quickened" cue (D19) |
| Stab swing | windup 0.55 / active 0.10 / range 1.9 tiles / arc 12 degrees; light damage; telegraph is the sword pointing at the player through the draw-back hold |
| Sweep (perilous) | windup 0.65 (red ring telegraph at the 1.1 tile radius), active 0.16, resolves at 45%; hits everything within 1.1 tiles in 360 degrees; damage 22; unblockable and undeflectable (guard does nothing; dash out or eat it) |
| Lunge (perilous) | chosen from 1.8 to 3.4 tiles separation; windup 0.62 with a red line telegraph, facing locks at windup end; dash 2.2 tiles over 0.22 s; hit at dash end if within 0.9 tiles and 30 degrees of the lunge direction; damage 30; guard does nothing (Mikiri or dash only) |
| Mikiri counter | a lunge thrust landing while the player is inside the deflect window: no damage or posture to the player; dummy takes 40 posture, is shoved 0.3 tiles and forced into recover for RECOVER + 0.4 s; 0.12 s hitstop; white stomp flash and its own sound cue |
| Perilous cooldown | at least 3.5 s between perilous attacks; sweep picked 35% of the time when separation is under 1.2 tiles; lunge picked 45% of the time in its band; otherwise normal combos |
| Teaching phases (D16) | the encounter runs phases 1 to 5 gating move SELECTION only (execution, damage, posture and timings never change): 1 = the single teach slash only; 2 = combo A only; 3 = sweep only; 4 = lunge only; 5 = the full mixed moveset (the rows above). Advancement is by demonstrated answer only, no timers or fail states; counters persist across respawns inside a phase, a respawn respects the live phase, and reset returns to phase 1, except that a reset after a player death restores the phase the player died in (D17) |
| Teach slash (phase 1) | one light slash, windup 0.55 (combo A swing 1 alone, no follow-up swings) |
| Phase advances (D16, phase 3 amended by D17) | phase 1: 3 player deflects; phase 2: a posture break followed by a deathblow inside its window; phase 3: 2 sweeps resolved with no player damage (dashed through, dashed away, or out of the ring; a sweep the player eats does not count, and a killing sweep does not count); phase 4: 1 Mikiri counter |
| Teaching prompt (D16, phase 5 lessons D19) | one HUD label whose text is the dummy's phase prompt for the live phase (the deflect count in phase 1, the survived count in phase 3); retires on the phase advance, never on a timer; phase 5 first teaches its own systems with two one-time lessons through the same prompt: the guard lesson on first entry (the gold ring arms the dummy's deflect), then the flask lesson the first time the player is hurt in phase 5 with charges remaining; each holds for 3.0 s and shows once per run, and the completion line follows and fades after 3.0 s |
| Blade anticipation easing | windup eases out to the cocked angle over its first 70% and holds the last 30% (the draw-back read); strike eases out; recover eases in-out; both fighters, endpoints and resolve point unchanged; the dummy's heavy swings cock to -75 degrees (light slashes keep -50, the player's own cock stays -40) |
| Attack indicators | perilous warn sting at windup entry; telegraph alpha fills 0.4 to 0.9 with windup progress (state_time / windup time) and holds 0.9 through the strike; red danger mark above the dummy during a perilous windup/strike, scale 0.9 + 0.35 x progress |
| Hitstop | deflect 0.09 s, hit 0.05 s, mikiri 0.12 s, block 0.03 s, deathblow 0.45 s |
| Camera shake (amplitude / duration) | light hit 3 px / 0.12 s; heavy hit 5 px / 0.16 s; deflect 4 px / 0.14 s with a 3 px directional kick along attacker-to-defender; mikiri 6 px / 0.18 s; block 2 px / 0.10 s; posture break 8 px / 0.25 s; deathblow 10 px / 0.40 s with a +/-1.5 degree rotation; player death 9 px / 0.30 s; px are screen px (offset applied divided by the camera zoom); frozen while hitstop is active. Trauma model (D19): each event adds sqrt(px / 10) trauma, trauma decays linearly at 2.5 per s, and the output amplitude is 10 px times trauma squared, so a lone event peaks at its tier's px and stacked events escalate toward the 10 px ceiling; the tiers keep their nominal life, kick and rotation under the stronger-replaces envelope |
| Camera zoom | deathblow punch 1.5 to 1.62 across the beat; deflect kick 1.5 to 1.56 (rise 0.05 s, ease back 0.12 s) |
| Block feedback | 0.03 s hitstop, 2 px / 0.10 s shake, 0.6-scale warm-white spark at the blade midpoint, floating-bar flash on any posture rise >= 4 (orange 1.0/0.6/0.2, 0.06 s; a deflect-tier rise >= 26 flashes white 0.10 s and scales the bar x1.3 for the flash) |
| Hit flash | victim white tint 0.08 s on HP damage; guarding dummy's arc red 0.10 s on posture landing |
| Swing trail | ribbon along the swing arc for the active phase, 0.15 s fade; white, perilous red |
| Swing whoosh | attacker-side cue at active entry, pitch and duration by weight (light, heavy, stab, perilous); dash has its own whoosh_dash at dash start |
| Deathblow impact frame | 2-frame over-bright white silhouette before the corpse hides (the dummy's HP death holds the same silhouette); slash line wipes in over 0.08 s; 2-frame 0.6-alpha screen flash; deflect ping layered at pitch 0.7 under the boom |
| Player death beat | "DEFEAT" callout in red at top priority (fades over 0.3 s), naming the missed answer for the killing strike (D17: a normal strike reads as a late deflect, a sweep names the dash, a lunge names the Mikiri; D19: a stab names its own straight-on deflect lesson); death shake tier 9 px / 0.30 s; "player_death" cue (0.6 s, 220 to 55 Hz falling tone under soft noise); red screen flash 1.0/0.1/0.1 at 0.35 alpha fading over 0.30 s |
| Input buffer | 0.18 s at the tail of attack, guard and dash recovery (attack and deflect presses buffer); an attack press inside the guard's 0.16 s window lands through the rest of the guard (buffer = max(0.18, remaining guard)), past it the press cancels the guard (D14); attack / guard / dash presses during hitstun buffer at the remaining time; input is polled during hitstop too, so a press landing inside a freeze is captured and fires through the same buffer priority instead of being dropped (D15); a guard press in the final 0.06 s of a live guard buffers a renewal (D15) |
| Posture bar tween | 0.12 s ease-out on fill and drain; posture break flashes the bar |
| Floor marks | slash decal at the blade contact point of each open hit (the victim's edge toward the attacker), cap 32, 2 s fade, drawn at 0.35 alpha |
| Deflect chain | within 1.2 s: spark scale and cue pitch +15% per step, cap 5 steps |
| HP damage ghost | dark-red trailing bar on the HUD holds 0.15 s then eases to the true HP over 0.35 s; the bar's back panel is opaque near-black with a 1 px light border |
| Lock-on | range 12.5 tiles, turn rate 12 rad per s |
| Arena | 16 x 16 tiles, playable plane 1..15, camera follows the player |

## Training dummy pattern

States: advance, guard, attack combo, recover, posture-broken, dead. Guard is the default: player attacks into guard cost the dummy posture, no HP. Combos are telegraphed (weapon white on windup, red on the active swing) with distinct beat timings so the deflect rhythm is learnable. The dummy has hyper-armor during its swings. After each combo it is open for 1.1 s: attacks land full damage. The dummy respawns 2 s after death.

Moveset v1 (2026-12-15): the bread and butter is combos A/B (slashes) and C (stabs, longer reach, faster windup, narrow arc). Two Sekiro-style perilous attacks join the rotation, both telegraphed with red from windup start (the normal windup telegraph stays white so the two read differently at a glance): the sweep (360 degrees around the dummy; guard is useless, the answer is dashing out of the ring) and the lunge (a committed forward thrust from range; the answer is dashing it or Mikiri-countering it: deflect-timed guard turns the thrust into a stomp that costs the dummy 40 posture and a long recover). The AI picks from separation and the 3.5 s perilous cooldown: under 1.2 tiles it mixes in sweeps to punish crowding, in the 1.8 to 3.4 band it lunges, otherwise it plays combos. Solid body collision (radii above) means standing inside the dummy to dodge its arc is no longer possible.

Teaching phases (D16, 2026-12-16): that full pattern is phase 5 of a staged encounter. The encounter starts at phase 1 and gates which moves the AI may select (never how a move executes): phase 1 throws only a single light slash while the HUD teaches the timed deflect, and 3 deflects open phase 2, which runs only combo A while the prompt names the posture cost difference between blocking and deflecting, until a posture break followed by a deathblow opens phase 3. Phase 3 throws only the sweep (the dummy closes to pick range first) while the prompt teaches the dash escape; 2 sweeps resolved with no player damage open phase 4 (D17: a sweep the player eats no longer counts), which throws only the lunge while the prompt teaches the Mikiri answer, and 1 Mikiri opens phase 5. Advancement is demonstration only: no timers, no fail states, counters persist across respawns, and a deathblow respawn keeps the live phase. A player death is the one reset exception (D17): the retry reload restores the phase the player died in, while a reset pressed alive still returns to phase 1.

Pressure and the delayed rhythm (D17, 2026-12-16): phase 5's duel no longer lets retreat erase it. While the player stays outside strike range with no strike resolving, the dummy's pressure clock runs; at 2.5 s its posture decay pauses and its advance bursts to 9.0 tiles per s (the guard ring holds warm orange) until the next strike resolution. Combo D joins the rotation with a delayed second swing: a 0.95 s windup whose cocked pose holds far past the learned beat, its blade gold through the windup, so the rhythm itself becomes a read.

## Feel pass v1 (D4 addendum, 2026-12-13)

Visual truth: every resolution draws its actual hit area. The player's swing trail, the dummy's strike flash and the guard arc are drawn from the same Cfg range/arc constants the logic checks use, so on-screen hitboxes cannot drift from logic. Blades are lengthened (player 60 px, dummy 56 px) and ranges tightened to match blade reach. Open hits knock the victim back; a deflected attacker is shoved even mid-swing; blocks push slightly. Deflects get a contact spark, 0.09 s hitstop and a 0.16 s window; guarding without lock-on softly tracks the nearest frontal threat. The player body flashes on hits like the dummy does, and procedural sound cues (synthesized at runtime, no assets) cover swing, deflect, hit, block, stagger and deathblow.

## Feel pass v2 (D12, 2026-12-15)

Grounded in Swink's game-feel model (fix input and response, then amplify with polish) and the combat-impact canon (shake and hit-lighting sell weight; trails show where the blade went; whoosh on the attacker side is half of feel). Every item below keeps the visual-truth rule of v1: effects draw from the same Cfg constants the logic uses.

- Camera shake: screen-space offset noise on the camera, exponential decay, per event tier (amplitudes in the table). Shake is frozen while hitstop is active so the shake lands as the freeze releases, stacking the two into one readable impact. (Superseded by D19: the decay is the trauma model in the table - linear trauma decay, squared response; the tiers are trauma inputs now.)
- Hit flash: the victim's body tint flashes white on HP damage; a guarding dummy flashes its guard arc red when posture lands through it. Distinct from the deflect spark, which stays a separate event.
- Swing trails: a fading ribbon drawn along the actual swing arc for the active phase (player and dummy white, perilous swings red), so the eye can track every blade.
- Swing whoosh: attacker-side whoosh cue at active-phase entry, pitched and sized by weight (light, heavy, stab, perilous). Impact cues stay on the defender side.
- Input buffer: attack and deflect presses landing inside the final 0.18 s of an action's recovery buffer into the next action (attack chains, guard raises, dash cancels). Feel forgiveness only, no new mechanics.
- Posture bars tween: fill and drain animate over 0.12 s ease-out instead of snapping; a posture break flashes its bar.
- Floor marks: a slash decal at each open-hit resolve point (cap 32, fades over 6 s), so consequence stays perceivable on the arena.
- Deflect chain escalation: consecutive deflects within 1.2 s escalate the spark scale and cue pitch by +15% per chain step (cap 5), rewarding the Sekiro deflect rhythm.
- Deathblow camera: zoom punch 1.5 to 1.62 across the deathblow beat, easing back after, on top of the existing 0.45 s freeze.

## Feel pass v3 (D13, 2026-12-15)

Driven by a user-relayed playtest plus the pass v2 Critic verdict. The playtest found the duel readable-but-unfair the other way: enemy attacks arrive too fast to react to (stabs and thrusts worst), attacks lack a legible "about to strike" beat, and circling plus poke-spacing is risk-free, so the deflect loop never engages. Fixes, all under the visual-truth rule:

- Readable windups: every dummy windup lengthened (table), and every blade (both fighters) now eases out to its cocked angle over the first 70% of the windup and HOLDS it for the rest. The hold is the draw-back beat the playtester asked for: the stab visibly points at you before it shoots, the slash visibly coils before it sweeps. Strike eases out, recover eases in-out; hitbox timings and endpoints are untouched.
- Attack indicators: a short metallic warn sting plays at the windup entry of each perilous attack, the red ring / line telegraph pulses its alpha 0.4 to 0.9 at 6 Hz instead of sitting static, and a red danger mark appears above the dummy's head for the whole perilous windup + strike (the screen-symbol read).
- Anti-kite pressure: the dummy advances at 5.0 tiles per s, tracks the player at 9 rad per s through its windup (the old 6 let a running orbit out-turn the arc), the perilous cooldown drops to 3.5 s, the sweep roll widens to under 1.2 tiles, and the lunge band widens to 1.8-3.4 tiles at 45% - the comfortable orbit ring now sits inside lunge range, and the crowding ring inside sweep range. Circle-and-poke now feeds the exact mechanics (dash, Mikiri, deflect) the loop was skipping.
- Blocks hit back: a blocked strike costs the blocker 0.03 s hitstop, a 2 px shake tier, a 0.6-scale warm-white spark at the blade midpoint and a floating-bar flash on any posture rise >= 4, so steel-on-steel reads as contact instead of the sword passing through.
- Dash: buffered 0.18 s from guard / attack tail / hitstun, an ease-out over the final 0.06 s (total displacement preserved), three fading body afterimages, and its own whoosh.
- Buffer completeness: attack presses accepted through the whole guard (a press right after a successful deflect is no longer dropped), and attack / guard presses during hitstun buffer at the remaining time.
- Deathblow impact frame: the victim holds a 2-frame white silhouette, the slash line wipes in over 0.08 s, a 2-frame screen flash fires at 0.6 alpha, and a deflect ping layered at pitch 0.7 sits under the boom - the climax lands instead of the enemy popping out of existence.
- Camera answers the core verb: a deflect zoom kick (1.5 to 1.515, rise 0.05 s, ease back 0.12 s) and a 3 px directional kick along attacker-to-defender that lands as the freeze releases; the deathblow shake tier rotates up to +/-1.5 degrees; shake offsets are applied divided by the camera zoom so the table's px are true screen px.
- HUD: the HP bar gains a dark-red damage-lag ghost (holds 0.15 s, eases to the true value over 0.35 s) so hit sizes read during a flurry.

## Feel pass v4 (D14, 2026-12-16)

Driven by the pass v3 Critic's 7.6/10 verdict. The deflect loop was exploitable (a guard mash re-armed the window at up to ~3 Hz and auto-deflected most strikes), the perfect deflect had the longest dead time, player death was a silent stop, and the polish layer was illegible in three places. Fixes, all under the visual-truth rule:

- Mash-proof deflect: a press during a live guard is ignored; the guard runs its full 0.34 s and only a press after expiry re-arms the window. Deflect coverage is at most 0.16 s per 0.34 s press, and every strike met by the rest of the guard is a block that costs the blocker self posture (14 / 20).
- Guard cancel: an attack or dash press past the 0.16 s window cancels the guard at once, so a deflect is never punished by the guard's own follow-through. Presses inside the window keep the buffered path.
- Player death beat: a "DEFEAT" callout, a death shake tier, its own low cue and a red screen flash (table). The screen flash takes a tint now; the deathblow's white flash is unchanged.
- Deflect zoom kick 1.5 to 1.56 so the core verb visibly moves the camera.
- Phase-locked perilous telegraph: the ring / line alpha fills with windup progress and holds at full through the strike; the danger mark swells with the same progress. The free-running 6 Hz pulse is gone, so the telegraph reads time-to-resolve, not just category.
- Bar flash tiers by color: block-tier rises flash orange, deflect-tier rises flash white and pop the bar x1.3. Same 0.06 / 0.10 s split.
- Heavy anticipation: the dummy cocks heavy swings to -75 degrees so the finisher reads from the windup alone.
- Deterministic harness: shake decay, the floating-bar flash decay, the HUD ghost / feedback / flash ticks and the floor-mark fade tick in _physics_process, and the test harness pins the global RNG (the dummy's idle AI rolls on it), so the fixed-fps test suite runs the same every time.
- Small fixes: the dummy's HP death holds the 2-frame white silhouette before hiding; the HUD HP back panel is opaque near-black with a light border; swing_trail.gd no longer shadows Polygon2D.color.

## Feel pass v5 (D15, 2026-12-16)

Driven by the pass v4 Critic's 7.3/10 verdict and two user playtest reports from the same day. The theme is input trust and visual truth: nothing new is added; three places where the game broke its own promises are closed.

- Hitstop input capture: the player polls input on every physics frame, frozen or not. A press that lands inside a hitstop (0.03 to 0.12 s) used to be dropped whole because polling sat behind the hitstop early-return; now it takes the normal press path and fires through the existing buffer priority (attack over guard over dash) with the standard 0.18 s semantics. The regression checks inject real input events during a live freeze, the path the old suite never exercised.
- Guard renewal buffer: a guard press in the final 0.06 s of a live guard buffers a renewal that fires the tick the guard expires. The mash-proof rule is untouched: the press does not re-arm the live guard's deflect window.
- Deathblow color language: red means enemy danger and hitboxes only (perilous telegraphs, the dummy's strike flash, its guard ring). The player's deathblow is white-hot: the DeathblowArc renders in the bright slash tone instead of its old red scene color, and the dummy's death flash drops its filled red sector, keeping the wiping warm-white slash line and the silhouette beat. Timing, zoom, shake, screen flash and silhouette are unchanged.
- Floor marks render as floor decals: the playtest's ghosting bars were the floor slash decals spawning at the victim's body center at near-white 0.55 alpha for 6 s, so knockback left bright bars floating between the fighters, stacking up to 32. They now spawn at the blade contact point (the victim's edge toward the attacker), draw at 0.35 alpha and fade over 2 s.
- Doc truth: the Training dummy pattern prose above now matches the table and Cfg on the perilous numbers (3.5 s cooldown, sweep under 1.2 tiles, lunge band 1.8 to 3.4).

## Feel pass v6 (D16, 2026-12-16)

Driven by the pass v5 Critic's 7.8/10 verdict: the duel's rules were trustworthy and its colors honest, but the room taught nothing, so a new player met the whole moveset at once with no staged lesson. The theme is teaching in the room, plus three small leftovers closed.

- Staged teaching phases: the encounter carries a phase state (table) that gates move selection only. One lesson at a time, in dependency order: deflect the single slash, learn the block-versus-deflect posture economy against combo A and finish a break with a deathblow, dash the sweep, Mikiri the lunge, then the full mixed moveset. Advancement is by demonstrated answer only, with no timers and no fail states, so a player who already knows the game is never trapped and a player still learning is never rushed.
- The HUD teaching prompt: one label at the top center of the screen, clear of the bars and the center feedback flash, whose text is the dummy's own phase prompt (one source for screen and suite). It names the current lesson and shows live progress where the phase counts answers (deflects in phase 1, sweeps in phase 3), and it retires when the phase advances. Phase 5 shows a short completion line that fades after 3.0 s.
- DeflectSpark on the physics clock: its aging and fading move from _process to _physics_process, completing the D14 determinism pattern for presentation the suite asserts on.
- The deathblow color language completed: the HUD DEATHBLOW callout and the dummy's deathblow-ready marker (diamond and label) move from red to the white-hot payoff tone (1.0, 0.98, 0.95), pinned at ready like the player's arc. Red now means enemy danger and hitboxes everywhere it appears, with no payoff element borrowing it.
- Input trust, last permutation: a real dash press injected during an active hitstop is asserted captured and fired, joining the attack and guard presses D15 covered.

## Feel pass v7 (D17, 2026-12-16)

Driven by the pass v6 Critic's 8.3/10 verdict: the room teaches, input is trusted, and the colors are honest, but the phase 5 duel still leaks - the player outruns the dummy and its posture decay, the deathblow fires itself, and death plus reset teach nothing and keep nothing. The theme is making the real duel honest.

- Anti-stalemate pressure: a no-resolution clock runs while the player camps outside strike range; at 2.5 s the dummy enters pressure (posture decay paused, advance burst to 9.0 tiles per s, guard ring holding warm orange) until the next strike resolution. A scripted kiting regression proves pressure engages, posture survives the retreat, and a resolution is forced.
- A delayed rhythm variant: combo D's second swing holds its cocked pose for a 0.95 s windup with a gold blade read, so the three learned rhythms stop being the whole book.
- The deathblow window: Vikas's Sekiro model. A posture break opens a 3.0 s stunned window; an attack inside it executes with the existing beat, the marker pulses faster and drains as the window runs out, and expiry recovers the dummy at 50% posture instead of killing the payoff or resetting the duel.
- Failure teaches: the DEFEAT callout names the missed answer for the killing strike's kind (late deflect, dash for the sweep, Mikiri for the lunge).
- Retry returns to the lesson: a death records the live teaching phase and the reload restores it; a reset pressed alive still returns to phase 1.
- Phase 3 correction: a sweep the player eats no longer counts as the dash lesson's answer; only a no-damage resolution advances, and the prompt says so.

## Feel pass v8 (D18, 2026-12-16)

Driven by the pass v7 Critic's 8.9/10 verdict plus two features Vikas directed personally. The theme is the partner answering back: the duel's last free strategy (spam into the guard) gets a price, the rhythm gets a tempo system with sound, the pressure proof is made to match its claim, and the run gains stakes (a streak to protect, a flask to spend).

- The dummy answers overcommit: in phase 5 its standing guard counts blocked player attacks inside a sliding 2.5 s window; at 3 counted blocks it is armed, the next swing into the guard is deflected back at the player (standard deflect posture charge, a 0.35 s recoil), and a 0.45 s-windup riposte slash follows into the opening. The guard ring shows the count building in pale gold, so the arm is a read, not a trap. Mid-swing blocks and hits on an open dummy never count, and the teaching phases are untouched.
- Tempo in both directions, with sound: combo E's quickened second swing (0.40 s windup) joins combo D's delayed hold (0.95 s) in the phase 5 rotation, combo D's hold gets a low "delayed_hold" accent at the moment the cock settles, and the guard ring blends toward the pressure orange across the pressure clock so the flip gathers visibly.
- Pressure proof: the clock resets only on contact resolutions (a whiff changes nothing), and posture decay pauses from the moment the clock starts counting. The kiting regression now asserts a real contact after pressure, plus a low-posture case that must not drain across a retreat.
- The kill streak: consecutive defeats (deathblows and HP kills) without a player death, kept as run state across respawns and death-retry reloads, shown on the HUD with the run's best.
- The healing flask: Q / D-pad up (Q was lock-on's key; lock-on's keyboard binding moves to Tab), 3 charges, 40 HP over a committed 0.9 s drink standing still, the charge spent as the flask is raised and a hit keeping only what was drunk. Refills on death and fresh starts only. Its press rides the same polled, buffered input path as the combat presses.

## Feel pass v9 (D19, 2026-12-16)

Driven by the pass v8 Critic's 9.4/10 verdict. The theme is finish: the riposte's answer is proven instead of asserted, the shake becomes the trauma model, the silent events get voices, and phase 5 teaches the systems it added.

- The riposte answer, proven both ways: the player's recoil after being deflected rises to 0.42 s (the riposte's 0.45 s windup is untouched), which puts the answering guard's deflect window at [0.42, 0.58] against the riposte's resolve at 0.504 s: a guard press buffered during the recoil now deflects deterministically instead of depending on tick alignment, a fresh press after the recoil deflects, and a player who does nothing still eats the riposte. The suite asserts all three.
- Trauma shake: events add trauma (sqrt of the tier's share of the 10 px ceiling), trauma decays linearly at 2.5 per s, and the output is 10 px times trauma squared, so stacked hits escalate and the shake is a deterministic function of the accumulated trauma (the suite replays an identical sequence and compares the trajectory exactly). The tiers keep their lives, kicks, and rotation.
- New voices, each once per event: a rising "pressure_sting" as pressure engages, a short high "whoosh_quickened" for combo E's quickened swing, and "flask_raise" / "flask_done" bracketing an uninterrupted drink. Cue counts against neighbor events prove the once-only firing.
- Phase 5 teaches itself: the prompt carries the gold-ring guard lesson on first entry into phase 5 and the flask lesson the first time the player is hurt there with charges remaining, each once per run, before the completion line returns.
- The riposte's second voice: a deflect at or beyond 1.25 tiles is answered with a stab riposte (the combo C silhouette, deflectable, never perilous) instead of the slash, and a death to a stab names the stab in the DEFEAT lesson.

## Deferred (unchanged proposals)

- Resurrection, healing, enemy archetypes beyond the dummy, damage baseline tuning for grunts and the mini-boss. Perilous attacks and the Mikiri counter are no longer deferred: moveset v1 (2026-12-15) implements sweep and lunge for the dummy. Jump (the sweep counter in Sekiro proper) stays deferred; the prototype's sweep answer is the dash.

## Pause and reset (D11, 2026-12-15)

Pause toggles with Esc on keyboard or View (Select) on the controller; a dim overlay with "PAUSED" and the control hints covers the arena, the scene tree pauses, and gameplay input stops. Reset returns the whole demo to its start state (positions, HP, posture, bars, cooldowns) with R on keyboard or Menu (Start) on the controller, and also works while paused (it unpauses). Reset re-uses the scene reload path so nothing can drift from the initial state. One D17 exception: if the player died, the reload restores the teaching phase the player died in, so the retry returns to the lesson; every other value still resets.

## Rules kept open for later milestones

3. Deathblow conditions beyond the prototype (posture break only, or HP execute threshold; the prototype uses both).
4. Resurrection: charges per life, cost, enemy repositioning on revive.
5. Enemy archetypes v1: sword grunt (deflect tutorial), spear user (anti block), shield brute (posture sponge), one named mini-boss duel.
6. Damage baseline: 2 to 3 hits to kill a grunt; a mini-boss takes 2 to 3 deathblows.
