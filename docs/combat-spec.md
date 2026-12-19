# Combat Specification (Formal)

Status: living specification, initial formalization 2026-12-17, brought current with pass v10 (decision D20) the same day. This document describes the combat system as the code implements it today. It is the formal companion to docs/combat-system.md: that document is the design intent and the numbers table, this one is the state machines, the timers, and the invariants a verifier (human, test suite, or model checker) can check. Sources, in the order this document trusts them when they disagree: game/scripts/combat/combat_config.gd (class Cfg), game/scripts/combat/combatant.gd, game/scripts/player/player.gd, game/scripts/enemies/training_dummy.gd. Where the code and the design table disagree, this spec describes the code and flags the disagreement as a gap.

## Terms

- Combatant: any fighter in the arena. In the prototype there are exactly two, the player and the training dummy. Both share the base class Combatant.
- Plane: the authoritative 2D position of a combatant, in tile units. The screen position is a projection of the plane and never feeds back into logic.
- Physics tick: one step of the physics clock. The project runs 60 ticks per second, set explicitly in the project settings (D22), so one tick is 1/60 second, about 0.0167 s. Timers in this spec are given in seconds with the nominal tick count in parentheses. A timer exits on the first tick where its accumulated time reaches or passes its duration, so a 0.34 s timer (20.4 ticks) exits on tick 21.
- State time: the seconds a combatant has spent in its current state, accumulated once per physics tick. Entering a state resets it to zero.
- Strike: one swing's attempt to affect a target. A strike has a kind: slash, stab, sweep, or thrust. It resolves exactly once, at its resolve point.
- Resolution: the outcome of a strike against one defender, computed by Combatant.take_strike. The possible outcomes are deflect, block, mikiri, hit, sweep (a landed unblockable hit), and miss.
- Guard: the held defensive state entered by a deflect press (D29). Its first 0.16 s is the deflect window; past the window it blocks for as long as the deflect input stays held, with no maximum duration.
- Posture: the second resource bar. It fills through guard interactions and empties by decay. At maximum it breaks.
- Posture break: the transition into the broken condition when posture reaches maximum. For the player it means the STAGGERED state. For the dummy it opens the deathblow window.
- Deathblow: the execution attack that kills a deathblow-ready dummy outright, regardless of its remaining HP.
- Hitstop: a global freeze timer. While it runs, combatants do not advance any state timer, posture timer, or knockback. Input is still polled.
- Contact resolution: a strike resolution that reached a body or a guard: hit, block, deflect, mikiri, or a miss caused by dash invulnerability. A swing that resolves into empty air is not a contact resolution.
- Phase: the teaching stage of the encounter, 1 to 5, owned by the dummy. It gates which moves the dummy may select and nothing else.

## 1. The shared clock and freeze rules

Every combat timer in the game advances inside _physics_process, once per physics tick, by that tick's delta. No combat logic runs on the render clock.

Hitstop is a single global value (Hitstop.remaining). Triggering it sets it to the larger of its current value and the new duration, so a trigger never shortens a running freeze. It ticks down once per physics tick: the arena floor calls its tick deferred from the floor's own physics step, so the freeze runs on the physics clock like every other combat timer (D22). It floors at zero. While it is positive:

- The player polls input first, then returns without ticking state. Presses captured during a freeze enter the normal input buffers and are never dropped.
- The dummy returns without ticking state.
- The shared Combatant step (knockback integration, posture decay) is skipped for both fighters.

The deathblow is the one beat that does not use hitstop. Its 0.45 s length is the player's DEATHBLOW_EXEC state timer (Section 3), because a global freeze would stall that very timer and double the beat.

## 2. Strike resolution (shared by both combatants)

Combatant.take_strike is the single place a strike resolves. Its inputs are the damage, the posture charge the defender pays on a block (zero means the generic block cost), the attacker, whether the swing is heavy, and the strike kind. It proceeds in a fixed order:

1. The defender's dash answer is computed (player only, Section 3.4): a thrust resolving while the player dashes toward its attacker is the Mikiri counter. This step runs first, because a qualifying dash is inside its i-frames at the resolve and must produce the counter, not the miss below.
2. If the defender is invulnerable (dash i-frames), the outcome is miss. Nothing else happens to either fighter.
3. The defender's guard answer is computed (Section 3.3 for the player, Section 4.3 for the dummy).
4. If the strike kind is sweep, the guard answer is discarded and replaced with none. A sweep can never be deflected, blocked, or countered, whatever the guard says.
5. The outcome branch runs, exactly one per strike per defender:

- Deflect: the attacker pays posture (26, or 34 if the deflected swing is heavy). The attacker is shoved 0.5 tiles away from the defender. Hitstop 0.09 s (about 5 ticks). The deflect camera tier fires. The strike_resolved signal emits deflect on the defender. The attacker's deflected hook runs (the player recoils, the dummy does nothing).
- Mikiri: only a thrust can produce this, and only against a player dashing into it (Section 3.4). The attacker pays 40 posture, is shoved 0.3 tiles, and is committed to its extended recover. Hitstop 0.12 s (about 7 ticks). No damage or posture reaches the defender.
- Block: the defender pays posture: the strike's own charge if it carries one (the player's swings charge the dummy 8, 8, or 12 by swing), otherwise 14, or 20 if heavy. The defender is pushed 0.12 tiles. Hitstop 0.03 s (about 2 ticks).
- Hit (guard answer none): the defender loses HP, clamped so HP never reports below zero. Death is decided here (Section 2.1). The victim enters its hit reaction. Knockback is 0.35 tiles, or 0.45 if heavy. Hitstop 0.05 s (3 ticks). No floor decal spawns (D24). A landed sweep reports its outcome under the kind sweep and takes the heavy shake tier, but is otherwise this branch.
- Miss: no resource, position, or timer changes on either side. It still counts as a contact resolution for the pressure rules (Section 4.5), because the strike reached the defender's space and was answered by invulnerability.

The posture charges named in this section are full-HP bases. Every charge is multiplied by the receiver's posture_scale (Combatant.posture_scale): 1.0 plus the receiver's missing HP fraction, with HP clamped into the range 0 to max, so 1.0x at full HP, 1.5x at half HP, and 2.0x at zero HP. The receiver is whoever gains the posture: the defender on a block, the attacker on a deflect or a Mikiri. The rule is symmetric by construction: the player's charges scale by the player's missing HP exactly as the dummy's do (D20). HP damage itself never scales.

### 2.1 Death inside resolution

If a hit brings HP to zero and the combatant was not already dead, the dead flag is set first, the killing strike's kind is recorded, HP is stored, and only then do the hp_changed and died signals fire, each exactly once for that change. A corpse takes no further posture (apply_posture returns at once), no knockback, and no body collision.

### 2.2 Posture application

apply_posture is the single entry for posture gains. It clamps the result into the range 0 to max posture, restarts the decay pause timer, emits posture_changed, and, if posture reached maximum while not already broken, sets broken and fires posture_broken exactly once, then runs the fighter's break reaction. Posture gains on a corpse are refused.

### 2.3 Posture decay

Once per tick, if the decay pause has elapsed, the fighter is not broken, and the fighter is not guarding, posture falls by its decay rate times delta, floored at zero. The decay pause restarts on every posture gain: 1.1 s (66 ticks) for the player, 1.4 s (84 ticks) for the dummy. Decay rates: player 12 per second, dummy 6 per second. The dummy's rate is forced to zero under the pressure conditions of Section 4.5. Guarding here means the shared is_guarding test: the player in GUARD, the dummy in any of its guarding states.

### 2.4 Knockback

A knockback request of distance d sets a slide velocity of sqrt(2 x 22 x d) tiles per second away from the source, which the linear decay of 22 tiles per second squared stops after exactly d tiles. Integration is trapezoidal, so the realized displacement equals the request at any tick rate. Integration clamps the plane to the arena bounds on every step that starts inside the arena (D31), so a slide into a wall stops at the wall instead of carrying the fighter outside the arena; a position placed outside the arena by fiat is not the slide's to correct (GAP-2, closed by D31). Knockback does not integrate while hitstop is active and is refused for corpses.

### 2.5 Body collision

After each physics frame's movement, living combatants with a body radius (player 0.30 tiles, dummy 0.38 tiles) are separated if they overlap. The correction splits along the center line by body share: the player absorbs 75 percent, the dummy 25 percent, with a residual pass so the pair always ends separated, including against the arena walls. Corpses are skipped.

## 3. The player state machine

The player has ten states: IDLE, ATTACK, GUARD, DASH, HITSTUN, STAGGERED, DEATHBLOW_EXEC, DEAD, RECOIL, DRINK. Movement speed is 8 tiles per second in IDLE and in DRINK (D41), and 40 percent of that (3.2) in GUARD. In every other state the player does not move voluntarily. Facing updates in IDLE, GUARD, and ATTACK only.

### 3.1 IDLE

The resting state, entered from spawn, from the end of any committed state, from stagger recovery, and from the end of the deathblow beat. Exits:

- Attack press: start swing 0 of the combo, enter ATTACK.
- Guard press: enter GUARD with guard age zero.
- Dash press, if the dash cooldown has expired: enter DASH.
- Heal press, if flask charges remain: enter DRINK.
- Posture break (from any state): enter STAGGERED.
- Open hit: enter HITSTUN, or DEAD if the hit killed.

### 3.2 ATTACK

One state covers all three combo swings. Swing data by index (windup, active, recover, damage, block posture charge, lunge distance):

- Swing 0: 0.16, 0.08, 0.22 s. Damage 12, charge 8, lunge 0.55 tiles. Total 0.46 s (about 28 ticks).
- Swing 1: 0.16, 0.08, 0.22 s. Damage 12, charge 8, lunge 0.55 tiles. Total 0.46 s.
- Swing 2 (heavy): 0.22, 0.10, 0.30 s. Damage 20, charge 12, lunge 0.70 tiles. Total 0.62 s (about 37 ticks).

The swing resolves once, when the active phase reaches 45 percent (0.036 s into swing 0 and 1's active, 0.045 s into swing 2's). At the resolve, the first living enemy inside 1.6 tiles and a 55 degree half-arc of facing is struck. If that enemy is deathblow-ready and inside 2.5 tiles, the strike becomes a deathblow instead (Section 3.8). The attacker-side whoosh cue fires once at active phase entry. During the active phase the player lunges forward along facing by the swing's lunge distance, eased so the speed reaches zero at the end of the active phase.

Chaining: an attack press during ATTACK sets the combo buffer (0.35 s, 21 ticks). If the buffer is alive when a swing's active phase ends and the swing is not the heavy, the next swing starts at once, skipping the rest of recovery. If no chain is buffered, the state ends when windup plus active plus recover has elapsed, through the buffer consumption of Section 3.10.

Early exits: the player's own swing being deflected enters RECOIL (only from ATTACK, and not if broken or dead). A posture break enters STAGGERED. An open hit enters HITSTUN or DEAD.

### 3.3 GUARD and the guard answer

GUARD is a held state with no duration (D29). It is entered on a deflect press edge from IDLE (or by a buffered guard, Section 3.10) and its age, guard_age, decides the guard answer for any strike that reaches the player:

- Strike kind thrust: none, always (D25). A thrust is never deflected, blocked, or countered by a guard, whatever the guard age; the Mikiri counter belongs to the dash (Section 3.4).
- Strike kind sweep: none, always (also forced in take_strike).
- Any other kind: the strike must be frontal, meaning the attacker's bearing is within 75 degrees of facing, or the attacker is the lock-on target. If not frontal, none. If frontal: deflect if guard_age is at most 0.16 s, block if it is past 0.16 s. guard_age is unbounded: a guard held for any length of time still blocks, and never deflects again.

Exits: the guard ends when the deflect input is released (the input level is polled inside the GUARD tick, so a release during hitstop takes effect on the first unfrozen tick), on a posture break, on an open hit, on an attack / dash / heal cancel, or on death. After any forced exit, a still-held input does not re-raise the guard; re-entry needs a fresh press edge. A blocked or deflected strike does not end the guard. Movement in GUARD is 40 percent of move speed and facing stays live for the whole hold, exactly as before.

A guard press during a live guard is ignored and never re-arms the window (D14 restated: windows open only on press edges; there is no re-press lockout). One exception narrows coverage: the re-grip grace. When a guard ends BY RELEASE at an age past the window, that age is remembered for 0.06 s (GUARD_RENEWAL_BUFFER, about 4 ticks); a press edge inside that span resumes the guard at the remembered age, in the block phase, opening no window. A release inside the window leaves no memory. An attack or dash press after the deflect window cancels the guard immediately and starts that action, clearing all input buffers; a dash press in the block phase whose cooldown is still running instead buffers at the standard dash buffer and fires if the cooldown ends inside it (the guard does not end for a dash that never fires). An attack, dash or heal press inside the window is buffered with buffer equal to max(0.18 s, the remaining window) and fires the tick the window ends; the guard ends then even if the input is still held.

### 3.4 DASH

Duration 0.18 s (exits on tick 11). Speed 16 tiles per second for a total of 2.88 tiles, eased out over the final 0.06 s so the stop is not a wall. Direction is the movement input, or facing if no input. Invulnerability (i-frames) holds while state time is under 0.15 s (9 ticks). The dash cooldown is 0.8 s (48 ticks) from dash start. Three body afterimages spawn at 0.03 s intervals, each fading over 0.15 s. Entering any state other than DASH clears invulnerability, so i-frames can never leak into another state.

The dash is also the Mikiri instrument (D25). At a thrust's resolve, if the player is in DASH and the dot product of dash_dir with the direction to the attacker exceeds 0.5 (MIKIRI_DASH_DOT: the dash runs within 60 degrees of straight at the attacker; a straight dash scores 1.0, a 45 degree diagonal 0.71, a perpendicular dash 0.0, a dash away negative), the strike resolves mikiri instead of miss or hit. The counter window is the whole DASH state, not only the i-frames: past 0.15 s a non-qualifying dash no longer dodges and the thrust lands, while a qualifying dash still counters. The dash answer is thrust-only: a sweep met mid-dash is an i-frame miss or a landed sweep, never a counter. A Mikiri delivered by the dash ends the dash on the spot (the player enters IDLE), so the dash's leftover travel cannot body-shove the attacker past the Mikiri shove.

### 3.5 HITSTUN

Duration 0.25 s (15 ticks), entered on any open hit that does not kill. Presses during hitstun buffer at max(0.18 s, the state's remaining time) and fire when it ends. Exit is through the buffer consumption of Section 3.10.

### 3.6 RECOIL

Duration 0.42 s (exits on tick 26), entered when the dummy deflects the player's swing (Section 4.6). It is an open state: strikes land on the player normally during it. Presses buffer exactly as in hitstun and fire at its end. The 0.42 s length is load bearing: the riposte that follows a dummy deflect resolves 0.504 s after the deflect, and a guard started the tick recoil ends has its deflect window covering that moment with slack.

### 3.7 STAGGERED (player posture break)

Entered from any state the tick posture reaches maximum. Duration 1.0 s (60 ticks). Hits during stagger do not change the state (a killing hit still enters DEAD). Presses during stagger buffer exactly as in hitstun (Section 3.5): each press handler sets its buffer to max(0.18 s, the remaining stagger), and the exit runs through the buffer consumption of Section 3.10, so a press made during the stagger fires on the exit tick and never earlier (D31; before D31 the presses were discarded). On expiry, posture is set to 40 percent of maximum, broken clears, the unbroken signal fires, and the player exits through that same buffer consumption (entering IDLE if no buffer is live).

### 3.8 DEATHBLOW_EXEC

Duration 0.45 s (27 ticks), entered from ATTACK at the resolve point when the struck enemy is deathblow-ready within 2.5 tiles. Entering it calls the enemy's execute_deathblow. This state is the only timer for the deathblow beat: no global hitstop is triggered. The camera zoom punch rides this state. Exit to IDLE on the timer.

### 3.9 DRINK (healing flask)

The flask holds at most 3 charges. DRINK lasts 0.9 s (54 ticks), and the player moves at full speed through the whole drink (D41); facing does not update in DRINK. From a held guard (D29, approved by the CEO in D41): a heal press in the guard's block phase cancels the guard into the drink at once, and a heal press inside the deflect window buffers and fires the tick the window ends. The charge is spent at drink start, not at completion, and a heal press at full HP spends it the same way. Healing delivers 40 HP evenly across the drink (44.4 HP per second), clamped at maximum HP. The flask_raise cue fires once at start. If the drink completes uninterrupted, the flask_done cue fires once and the state ends. An attack, guard or dash press during the drink cuts it short on that press: the drink ends and the press resolves exactly as a press from IDLE (the attack starts, the guard raises with a fresh window, the dash starts if its cooldown allows; a dash pressed during its cooldown ends the drink and is refused). A cut-short drink keeps only the healing already delivered, does not fire flask_done, and does not refund the charge. Movement alone never interrupts the drink. A hit interrupts the drink into HITSTUN or DEAD and keeps only the healing already delivered. Charges refill only on the player's death and on a fresh start, never on an enemy kill.

### 3.10 Input buffers and their priority

Four buffers exist: attack, guard, dash, heal. Each is a countdown timer. A press that cannot act at once sets its buffer, typically to 0.18 s (about 11 ticks) or to the remaining time of the current committed state when that is longer (in GUARD, the remaining deflect window, Section 3.3). Buffers decay after the state logic each tick, so a press made on a state's final tick is still live when the state ends. When a committed state ends, buffers consume in a fixed priority: attack first, then guard, then dash (only if its cooldown allows), then heal last (only if charges remain). Consuming any buffer clears all the others. A guard cancel (Section 3.3) also clears all buffers. One D29 condition on the guard buffer: it is consumed only if the deflect input is still held at the consumption tick; otherwise it is dropped before priority runs, so the dash and heal buffers keep their chances.

Auxiliary player timers: dash cooldown 0.8 s (Section 3.4). Deflect chain: consecutive deflects or Mikiri counters within 1.2 s (72 ticks) of each other raise a chain step, at most 5 steps; the spark scale and cue pitch multiplier is 1 plus 0.15 per step past the first. The chain resets when the gap exceeds 1.2 s.

### 3.11 DEAD (player)

Entered from the hit reaction when HP reached zero. The died signal has already fired inside take_strike. On death, the kill streak resets to zero and the flask refills (both happen on the died signal). DEAD has no timer exit in-scene; recovery is the scene reload performed by the reset flow, which also restores the teaching phase the player died in (Section 4.7).

## 4. The training dummy state machine

The dummy has eight states: IDLE_GUARD, ADVANCE, WINDUP, STRIKE, RECOVER, STAGGERED, DEAD, DASH (the closing dash of the dash-attack, Section 4.6b). It respawns after death and the encounter continues.

### 4.1 IDLE_GUARD

The resting state, and a guarding state (Section 4.3). The dummy faces the player at 9 radians per second. It makes no decision until 0.8 s (48 ticks, DUMMY_PATTERN_GAP) have passed in the state, and none at all while the player is dead or beyond the 14 tile aggro range. Its decision depends on the phase (Section 4.7): advance if out of reach, otherwise start its phase's attack. From phase 5 it first rolls for a perilous attack (Section 4.4), and then, if separation is inside the dash band, may choose the dash-attack instead of advancing (Section 4.6b); while a deflect count is live the decision starts nothing at all (Section 4.7, D30).

### 4.2 ADVANCE

A guarding state. The dummy moves toward the player at 5.0 tiles per second; under pressure (Section 4.6) that becomes 9.0 only for an enemy whose dash-attack is disabled by its parameter - a dash-enabled enemy advances at 5.0 under pressure, because the dash does its closing (Section 4.6b). It stops and returns to IDLE_GUARD at strike range plus 0.5 tiles of slack (2.2 tiles), at 1.2 tiles in phase 3 (sweep pick range), or if the player leaves the aggro range. Crossing into the lunge band during an advance grants one lunge roll per advance entry (phase 5 only), and crossing into the dash band grants one dash roll per advance entry on the same idiom (phase 5 only, Section 4.6b).

### 4.3 The dummy guard answer

The dummy guards in IDLE_GUARD, ADVANCE, WINDUP, STRIKE, and DASH (the closing dash, Section 4.6b). Its guard is omnidirectional hyper-armor: any player strike in those states resolves as block (or deflect under Section 4.7), costs posture, deals no HP damage, and never interrupts a swing in progress. In RECOVER, STAGGERED, and DEAD it is open: strikes resolve as hits. Windup and strike states take no hit knockback; only the 0.12 tile block push moves a guarding dummy, plus the 0.5 tile deflect shove.

### 4.4 WINDUP and STRIKE

WINDUP duration is per swing (table below). During windup the dummy drifts toward the player at 1.5 tiles per second, stopping at 1.2 tiles of separation, and turns toward the player at 9 radians per second. Facing locks when STRIKE begins. Entering WINDUP with a perilous attack fires the perilous_warn cue once. A delayed swing fires the delayed_hold cue once, at 70 percent of its windup.

STRIKE duration (the active phase) is 0.12 s for a slash, 0.10 s for a stab, 0.16 s for a sweep, and 0.22 s for a lunge (its dash). The strike resolves once, at 45 percent of the active phase (slash 0.054 s, stab 0.045 s, sweep 0.072 s), except the lunge, which resolves at dash end. Hit tests at the resolve:

- Slash: player within 1.7 tiles and a 60 degree half-arc of facing. Damage 18, or 28 if heavy.
- Stab: player within 1.9 tiles and a 12 degree half-arc. Damage 18.
- Sweep: every living combatant within 1.45 tiles (Cfg.SWEEP_RADIUS; D23 enlarged it from 1.1), all directions. Damage 22, kind sweep.
- Lunge: the dummy dashes 2.2 tiles over the 0.22 s along the locked facing. The hit test is a rectangle (D42): anchored at the lunge start (the dummy's position when the facing locks at windup end), running 3.1 tiles along the locked direction (the 2.2 dash plus the 0.9 reach) and 0.6 tiles to either side. At dash end, the player is hit if inside the rectangle. Damage 30, kind thrust. One exception (D25): a player dashing into the thrust (the Section 3.4 direction test) who is inside the rectangle and within 0.9 tiles of the dummy's live position resolves the strike at first contact instead of dash end, because the body collision between the two dashing fighters can otherwise carry the player out of the test before dash end and whiff a correct Mikiri.

After a slash or stab resolves, the dummy waits out the rest of the active phase plus the swing's gap, then either starts the next swing's WINDUP or, after the last swing, enters RECOVER. After a sweep or lunge it enters RECOVER at the end of the active phase.

Combo table (windup, gap after the swing, heavy flag). The last swing of each combo has gap zero because RECOVER follows it:

- Combo A: slash 0.55, gap 0.25. Slash 0.48, gap 0.22. Slash 0.62, heavy.
- Combo B: slash 0.58, gap 0.30. Slash 0.68, heavy.
- Combo C: stab 0.62, gap 0.20. Stab 0.65, gap 0.24. Slash 0.62, heavy.
- Combo D: slash 0.55, gap 0.25. Slash 0.95, delayed flag, gap 0.22. Slash 0.62, heavy.
- Combo E: slash 0.55, gap 0.25. Slash 0.40, quickened flag, gap 0.22. Slash 0.62, heavy.
- Teach slash (phase 1 only): slash 0.55, alone.
- Riposte (Section 4.6): one slash or stab, windup 0.45, alone.
- Sweep: windup 0.65. Lunge: windup 0.62.

The AI never selects the same combo twice in a row. Forced starters used by tests (start_combo, start_sweep, start_lunge) bypass phase gating but refuse while the dummy is dead or staggered, and the perilous starters also refuse while the perilous cooldown runs.

### 4.5 Perilous attacks and their cooldown

Sweep and lunge share one cooldown: at least 3.5 s (210 ticks) between perilous attacks, started the moment one begins. In phase 5 the AI rolls for them only in their zones: the sweep when the player is inside 1.2 tiles (35 percent chance per decision), the lunge when separation is between 1.8 and 3.4 tiles (45 percent chance per decision, and one roll per advance entry into the band). Phases 3 and 4 start their one perilous attack directly and never roll for the other.

### 4.6 Pressure

The pressure system punishes camping outside strike range. Its clock, no_resolution_time, advances once per tick while all of these hold: a living player exists, the dummy is not STAGGERED and not DEAD, and the separation is greater than strike range (1.7 tiles). Note that the clock runs in every other dummy state, including WINDUP, STRIKE, and RECOVER. Stepping into range pauses the clock but does not clear it.

At 2.5 s (150 ticks) pressure engages: the pressure_sting cue fires once per engagement, the dummy's posture decay is paused (it is already paused while the clock counts, below), and closure speeds up. For an enemy whose dash-attack is disabled by its dash_attack_aggression parameter, ADVANCE speed becomes 9.0 tiles per second (the burst). For a dash-enabled enemy (the dummy at its default), ADVANCE stays at 5.0 while pressure is engaged and the closing dash does the closing instead (Section 4.6b): the clock keeps counting during the dash travel (separation is still beyond strike range until arrival), and the follow-up's resolution is a contact resolution like any other. Pressure and the clock both reset to zero only on a contact resolution on either side, or on respawn. A swing that resolves into air resets neither.

Decay interaction: while a living player is beyond strike range and the dummy can fight, the dummy's posture decay rate is zero, whether or not pressure has engaged yet. While pressure is engaged the rate is zero unconditionally.

### 4.5b Block-punish (D29)

Pressure's in-range mirror. Each enemy carries a punish clock and an exported temperament, block_punish_aggression (default 1.0; 0 disables the punish for that enemy). The clock accumulates on a tick only while ALL of these hold: the player is alive and in GUARD; the player's guard_age is past the deflect window (the block phase - window taps never count); the deflect input is down; the enemy is alive and not STAGGERED or DEAD; the player is within the enemy's aggro range (14 tiles). Any tick where a condition fails resets the clock to zero; there is no grace on the clock. At BLOCK_PUNISH_DELAY / block_punish_aggression seconds of continuous block phase (0.75 s at aggression 1.0) the enemy is PUNISHING.

While punishing, and only at the enemy's normal decision points (the IDLE_GUARD pattern-gap decision and RECOVER entry; a combo, windup or strike in flight is never interrupted): the pattern gap is BLOCK_PUNISH_GAP (0.25 s instead of 0.8 s), a recover entered runs BLOCK_PUNISH_RECOVER (0.55 s instead of 1.1 s, with the Mikiri extension added on top as usual), and in phase 5 the selection is biased - a perilous attack is preferred when its cooldown allows and the range is legal (sweep inside SWEEP_PICK_RANGE, lunge from its band), otherwise a full combo. The bias never shortens the perilous cooldown, never breaks a fairness floor, and never unlocks a phase-gated move; phases 1 to 4 receive tempo only. Closure speed is untouched by punish: ADVANCE runs at the normal speed, or pressure's 9.0 while pressure is engaged and the enemy's dash-attack is disabled (D33); the two never stack. Composition with the dash-attack (Section 4.6b): the systems are range-separated (punish is the in-range turtle, the dash band starts outside strike range), and in the overlap (a held block at mid distance) the punish tempo applies to the dash-attack's recover through the standing RECOVER entry rule, a punishing enemy may reach the dash choice sooner through its compressed pattern gap, the perilous bias never converts the follow-up (it stays a light slash), and the dash clears neither the punish clock nor the PUNISHING state; a blocked follow-up does not clear it either.

Composition with pressure: pressure's clock needs separation beyond strike range, so it is blind to the in-range turtle, which is exactly the punish's case; where both run, pressure owns speed and the dummy decay pause, punish owns tempo and selection. A blocked strike is a contact resolution, so it resets pressure as always, but it never clears punish. Punish clears after BLOCK_PUNISH_GRACE (0.25 s) of continuous time out of the block phase, and on enemy respawn, player death, or the enemy's STAGGERED / DEAD entry.

### 4.6b The closing dash: the dash-attack (D33)

The dash-attack replaces the fast run as the enemy's mid-distance closure: a closing dash (movement only) followed immediately by one quick attack, then a normal recover. It is a behavior of the enemy state machine, not a move-kit record: it has no floor shape, no snapshot, and no payload of its own.

The dash lives in the DASH state, a guarding state (Section 4.3). Its trigger conditions, all read at the moment of choice: the enemy is in phase 5; separation is inside the band, 3.4 to 8.0 tiles (DASH_ATTACK_MIN_RANGE to DASH_ATTACK_MAX_RANGE; the lower edge is the lunge band's upper edge, so the two never compete); its cooldown is ready; and a selection roll passes at 0.6 (DASH_ATTACK_ROLL), scaled per enemy below. It is chosen at the AI's decision points: the idle-guard pattern-gap decision (Section 4.1), behind the phase 5 perilous roll (at exactly 3.4 tiles the lunge keeps priority), and, on the lunge's approach idiom, once per ADVANCE entry into the band (Section 4.2). While a deflect count is live, the idle-guard decision starts nothing, the dash included (Section 4.7). A forced starter, start_dash_attack(), enters the maneuver directly for tests, bypassing phase and band gating like the other forced starters, and refuses while the dummy is dead or staggered, while the cooldown runs, or when the parameter disables the dash.

The dash itself: a gather of 0.12 s (DASH_ATTACK_GATHER) in which the enemy coils in place (presentation, below), then travel at 14.0 tiles per second (DASH_ATTACK_SPEED) along a straight line locked at dash start, toward the player's position at dash start, stopping at strike range plus the approach slack (2.2 tiles of separation from that position). The direction does not track or curve after the lock. The travel has no hitbox and makes no contact resolution of its own; body collision (Section 2.5) still applies, as it does during every dash and lunge. The dash's cooldown is 4.0 s (DASH_ATTACK_COOLDOWN) from dash start. On arrival the dummy enters WINDUP for the follow-up.

The follow-up is one light slash: combo A swing 1's silhouette and numbers (18 damage, 1.7 tiles, 60 degree half-arc, resolve at 45 percent of its 0.12 s active phase, the standard windup drift and 9 radian per second windup facing) with a shortened windup of 0.40 s (DASH_ATTACK_WINDUP). It is a normal strike in every other respect: deflectable and blockable at the standard prices, never perilous, with no warn sting and no danger mark. It shows the hitbox fill telegraph (Section 5) because it is the first swing of a new attack sequence; the dash itself shows no floor telegraph. After the follow-up resolves, the dummy enters RECOVER at the standing duration (the punish tempo while punishing, Section 4.5b); the maneuver never chains into a combo.

Per-enemy parameter: each enemy carries the exported dash_attack_aggression (default 1.0). The effective cooldown is DASH_ATTACK_COOLDOWN divided by it, and the effective selection roll is DASH_ATTACK_ROLL times it, clamped to 1.0. At 0 the dash-attack is disabled for that enemy: it approaches exactly as enemies did before D33, and its pressure burst (Section 4.6) is intact, because the burst retirement applies only to enemies that have the dash. At 2.0 the cooldown halves to 2.0 s. The dummy ships at 1.0.

Fairness: the dash itself is the tell. From the gather's first tick to the follow-up's resolve takes about 0.65 s at the band's lower edge (0.12 gather, about 0.09 travel, 0.40 windup, about 0.04 to the resolve point) and about 0.97 s at the upper edge, never less than the sweep's 0.65 s read. The shortened windup is fair on the announced-sequence rule (the same rule that admits combo E's 0.40 s quickened swing): it arrives inside a sequence the player has already seen begin.

### 4.7 The dummy deflect and riposte (phase 5 only)

While in IDLE_GUARD, ADVANCE, or DASH (the closing dash, Section 4.6b) in phase 5, each player strike the dummy blocks increments a counter and refreshes a sliding 2.5 s (150 tick) window. Blocks taken in WINDUP or STRIKE never count, hits on an open dummy never count, and phases 1 to 4 never count. If the window lapses, the counter and the arm both clear. While the counter is live (above zero) in phase 5, the dummy's idle-guard decision point starts no combo, no perilous move, and no dash-attack: it holds its guard until the arm fires or the window lapses (D30); the forced starters bypass the hold. At 3 counted blocks the dummy is armed. The next player swing the dummy blocks in any guarding state (IDLE_GUARD, ADVANCE, WINDUP, STRIKE, or DASH) then resolves as deflect instead of block (D30: the firing condition covers every guarding state; only counting is standing-guard only): the arm is consumed, the counter and window clear, the player pays the standard deflect posture charge and recoils (Section 3.6), and the dummy immediately starts a riposte from WINDUP: one light swing with a 0.45 s (27 tick) windup, a slash if the deflect happened inside 1.25 tiles of separation, a stab at or beyond 1.25 tiles. The stab is a normal deflectable strike, never perilous. The form is chosen from the separation at the deflect moment, before the deflect shove moves anyone.

### 4.8 STAGGERED (the deathblow window) and deathblow readiness

A posture break enters STAGGERED for exactly 3.0 s (180 ticks, DEATHBLOW_WINDOW). The dummy is open in this state. If the window expires, posture is set to 50 percent of maximum, broken clears, the unbroken signal fires, and the dummy returns to IDLE_GUARD.

The dummy is deathblow-ready exactly when it is not dead and in STAGGERED: the posture break is the only readiness (D20). No HP level makes a dummy ready; HP damage alone never opens a deathblow, and a dummy dies by HP only when a strike takes it to zero. Readiness therefore lasts exactly the 3.0 s window above.

execute_deathblow refuses unless the dummy is in STAGGERED and not already dead, so readiness is enforced inside the executor itself, not only by its caller, the player's swing resolution (Section 3.2). When it runs, it sets HP to zero, marks the dummy dead, fires hp_changed and died, and enters DEAD with the deathblow impact treatment.

### 4.9 RECOVER

Duration 1.1 s (66 ticks), an open state. A Mikiri counter replaces it with an extended recover of 1.1 plus 0.4, total 1.5 s (90 ticks). Exit to IDLE_GUARD on the timer.

### 4.10 DEAD and respawn

DEAD is entered exactly once per death; re-entry is refused so the respawn timer never restarts. The corpse holds as a white silhouette for 2 frames (about 0.033 s) and then hides. At 2.0 s (120 ticks) the dummy respawns at its spawn point with full HP, zero posture, broken cleared, and all transient combat state reset: combo, peril cooldown, the dash cooldown, pressure and its clock, the deflect counter, window and arm, knockback velocity, and every presentation node. The teaching phase and its counters deliberately survive respawn. Respawn enters IDLE_GUARD.

An HP death and a deathblow death take the same DEAD path. The only difference is the impact treatment on entry.

### 4.11 Teaching phases

Phases advance exactly one step at a time, only through _advance_phase, and only on demonstrated answers. There are no timers and no fail states. Counters reset on each advance and persist across respawns within a phase.

- Phase 1: the dummy throws only the teach slash. Advance: 3 player deflects of the dummy's strikes.
- Phase 2: the dummy runs only combo A. Advance: a posture break on the dummy, followed by a deathblow while that break's lesson is owed. A deathblow is only possible inside a break window (Section 4.8), so the break always comes first.
- Phase 3: the dummy throws only the sweep, closing to sweep range first. Advance: 2 sweeps that resolved with no damage to the player while the player lived. A sweep the player eats never counts, and a killing sweep never counts. A sweep answered by dash i-frames counts as contact for pressure but still counts as a survived sweep here, because the player took no damage.
- Phase 4: the dummy throws only the lunge, and only from its band; inside the band minimum it holds its guard. Advance: 1 Mikiri counter.
- Phase 5: the full moveset, plus the deflect and riposte system of Section 4.7, plus the dash-attack of Section 4.6b, plus three one-time lessons delivered through the HUD prompt: the guard lesson on first entry, the flask lesson armed by the first hit or sweep that hurts the player in phase 5 while flask charges remain, and the dash lesson armed by the first dash-attack trigger. Each lesson shows once per run.

Retry rule: when the player dies in a phase above 1, that phase is recorded in a run-scoped static. The scene reload that follows restores it and consumes the record. A reset pressed while alive records nothing and returns to phase 1. A cold start begins at phase 1.

Phases gate move selection only. No damage, posture, timing, or range number changes with phase.

### 4.12 The move kit (D38)

Beyond the dummy's own moveset, the game carries a modular kit of ground moves (the FFXIV adoption, decision D38). A move is a MoveSpec record loaded from game/data/move_kit.json by MoveKit: id, name, shape (a type - circle, donut, cone, line, cross, pillar - plus its dimensions in tiles), anchor, motion, cast_time, resolve_mode, parry_class (unparryable, parryable, hybrid), payload (a tier, light or heavy; hp_damage; posture_on_caught; posture_on_deflect; knockback_tiles), telegraph (fill mode, color family), and usage (cooldown, weight, min_range, max_range). Records are immutable at runtime; an unknown id or a malformed record is no move, never a partial one. An owner owns a move by listing its id in a kit list; a player skill is the same record with the owner flipped (the flip itself is later work; only the seam exists). The usage weight is carried in the schema but not consumed: the scheduler below is a cycle, not a weighted roll.

A cast is run by the owner's KitCaster component on the physics clock, inside the owner's tick, so hitstop freezes cast timers like every other combat timer (Section 1). At cast start the telegraph (GroundTelegraph) appears, anchored per the record: caster (the shape rides the caster) or caster_facing (the shape rides the caster and its direction is the caster's facing, locked at cast start). The other anchors, the repeat and lingering motions, and the contact and presence resolve modes are schema-legal values the foundation caster refuses at cast time with a logged error. The fill fraction is the cast's elapsed time over cast_time, clamped to 1. On the first tick the fraction reaches 1 the move resolves and the telegraph hides, on that same tick. A snapshot resolution (the only resolve mode the foundation implements) judges the target's plane at that tick only: inside the shape is caught, outside is untouched, and no position held earlier in the cast matters. The drawn shape is the tested shape: the telegraph is built from the same record, and its fill grows radially from the shape's inner radius (0 for a circle or cone, the inner radius for a donut, whose safe disc is therefore never filled). Unparryable shapes draw flat in the danger red family with no rim and no origin mark; parryable shapes add a white-hot rim on the boundary and an origin mark at the caster. A color shift in the fill's last quarter (deepening red, brightening rim) is emphasis only.

Resolutions: an unparryable catch resolves through Combatant.take_kit_hit. The defender's guard is never consulted: a raised guard changes nothing. The defender pays the record's posture_on_caught (scaled by the receiver's posture_scale, Section 2) and takes hp_damage as an open hit (the hit branch's economics: hitstop, the tier's shake and knockback, the hit reaction), both prices computed from the state at the snapshot, the posture landing first (a killing catch has already paid it; a corpse gains no posture after death, INV-4). Dash i-frames answer "miss", as they answer a strike, and a target already dead resolves nothing. A parryable catch resolves through Combatant.take_strike as a strike of the record's tier whose block charge is the record's posture_on_caught: a deflect pays the owner the tier's deflect charge through the standing path, a block costs the defender the record's price, an undefended catch costs only the HP damage. A shape that catches nobody resolves nothing and emits nothing.

The scheduler: each KitCaster fires its owner's kit as a cycle. A cast may start only when no cast is active, the move's cooldown is ready (cooldowns run from cast start, the D33 idiom), the target stands inside the record's range band, and at least KIT_CYCLE_GAP (8.0 s) has passed since the previous cast's resolution. Starts follow the kit list's cyclic order: the scan for an eligible move begins after the last started move's position and wraps, taking the first eligible move it meets, so with every move eligible the firing order is the list order repeating exactly, never a random pick. The forced starter start_cast is the encounter's override on the dummy's forced-starter idiom: it bypasses the cycle, the gap and the band, but never the cooldown, an active cast, a dead owner or target, or an unsupported record, and it advances the cycle position to the move it fired. If the owner dies mid-cast the cast cancels: the telegraph hides and nothing resolves. The foundation's owner is the kit-lab rig (KitLabOwner): it stands at its spawn, faces the player at 9 radians per second, has no body, no melee, no guard answer and no respawn, exists only in the test harness, and is not part of the shipped scene. The training dummy has no kit.

## 5. Presentation timers that carry rules

These are visual, but the suite asserts several of them, so they are specified here.

- DeflectSpark: the contact spark lives 0.5 s (30 ticks) on the physics clock. It spawns at the screen midpoint between the two fighters at the resolution moment and re-seats every physics tick on their live midpoint, so the deflect shove and knockback carry it with the contact. With only one tracked combatant it rides that one (the Mikiri stomp ring at the player's feet). A tracked combatant freed mid-life simply stops being tracked.
- Floor marks: none. Open hits spawn no floor decal (D24 removed the D12 decals whole; the anchored hit flash below carries the landing read).
- Swing trail: the authored crescent sprite along the swing arc during the active phase, fading over 0.15 s (9 ticks). The node scales per swing so the crescent's outer edge lands on the swing's outer radius, the frame follows the blade's eased (ease-out) active-phase progress, and consecutive swings alternate the crescent's mirror (D28). The lunge draws no crescent: a code-drawn thrust lance along the locked direction, extending ease-out over the dash and fading over the same 0.15 s (D28).
- Hit flash: the victim's body flashes white for 0.15 s on HP damage (D24, was 0.08). The guarding dummy's ring flashes red for 0.10 s when posture lands through a block.
- Hitbox telegraph (D28): on every enemy windup, the attack's resolve geometry (the swing's range x arc sector, the sweep's disc at Cfg.SWEEP_RADIUS, the lunge's hit rectangle anchored at the lunge start (D42)) is drawn as a faint full-shape ghost plus a fill whose outer radius is the inner radius plus the windup-progress fraction of the remaining span, where the progress is the state machine's own windup progress (state_time / windup time, 1 through the strike). Only a combo's first swing (swing_index 0) shows it. It hides on the resolve tick. Player attacks have none.
- The closing dash (D33): the gather coils the body and sword back along the facing on the lunge coil's pattern over its 0.12 s; the travel spawns 3 body afterimages at 0.03 s intervals fading over 0.15 s (the player's DASH_GHOSTS pattern), leans the body into the run, and fires the whoosh_dash cue once at dash start. No floor telegraph is drawn during the travel (the dash has no hitbox); the follow-up's windup shows the hitbox fill telegraph above, as a first swing.
- Strike flash: at the resolve, the real hitbox wedge flashes red at 0.3 peak alpha and fades over 0.12 s (D28; it faded over 0.25 s before, lingering as a drawn arc over the trail).
- Telegraphs: a perilous telegraph's alpha is a pure function of windup progress, filling from 0.4 to 0.9 and holding 0.9 through the strike. The danger mark's scale is 0.9 plus 0.35 times the same progress.
- Deathblow marker: none (D28). No overhead indicator marks a staggered combatant on either side; the stagger read is the posture bar and the HUD until the art pass designs its replacement.
- Camera shake (trauma model): each event adds trauma equal to the square root of its tier's pixels over 10, clamped so trauma never exceeds 1. Trauma decays linearly at 2.5 per second. The output amplitude is 10 times trauma squared pixels. The shake is frozen while hitstop is active. Event tiers in pixels: light hit 3, heavy hit 5, deflect 4 (plus a 3 px directional kick), mikiri 6, block 2, posture break 8, deathblow 10 (plus rotation up to 1.5 degrees), player death 9.
- Posture bars tween over 0.12 s. A posture rise of at least 4 flashes the floating bar orange for 0.06 s; a rise of at least 26 (a deflect-tier charge) flashes it white for 0.10 s at 1.3 times scale.

## 6. Invariants

Each invariant is a property that must hold on every tick, not only at the moments a scenario test happens to look. The coverage note says how the current deterministic suite (game/tests/test_combat.gd, 821 checks) relates to it. Swept per tick means the InvariantMonitor (D32) asserts the property at the end of every physics tick in debug builds and across the suite's free-running soak. Scenario checked means the suite drives the situation and asserts the outcome at specific points. Point checked means values are asserted at chosen moments but not swept. Not checked means no suite coverage was found.

### Resources

- INV-1. Posture always stays within 0 and max posture, for both combatants. (apply_posture clamps, decay floors at zero, stagger exits set explicit fractions.) Coverage: point checked throughout the suites, and swept per tick (D32).
- INV-2. HP always stays within 0 and max HP. Damage clamps at zero; the flask heal clamps at maximum. Coverage: point checked, and swept per tick (D32).
- INV-3. The died signal fires at most once per life, and hp_changed fires exactly once per actual HP change. Coverage: scenario checked for ordinary deaths, and the simultaneous-event cases are exercised by D36 (GAP-4, closed): two resolutions due on one tick serialize by tree order and hitstop (at most one contact resolution lands per tick; the second slips by the first's freeze, or is cancelled by the state change the first causes), a mutual kill by two in-flight swings is unreachable (the dummy's in-flight states are all guarding, so a strike into them is never lethal), and both lethal paths on one fighter (the deathblow preempting a lethal strike; an HP death refusing a same-tick deathblow and a repeated lethal strike on the corpse) fire died and hp_changed exactly once, the streak incrementing once per death.
- INV-4. A corpse gains no posture, takes no knockback, is skipped by body collision, and cannot be struck for effect. Coverage: partially scenario checked (respawn and death checks). No check strikes a corpse directly through take_strike.

### Guard and deflect

- INV-5 (D29, rewritten). The player's guard is held: it lasts exactly as long as the deflect input stays down, with no maximum duration, and ends on the first unfrozen tick the input level reads released (a release during hitstop takes effect on the first unfrozen tick). It also ends on posture break, open hit, an attack / dash / heal cancel, or death, and after any forced exit a still-held input does not re-raise it. release_guard (the API) changes nothing; the input level is the only release signal. Coverage: scenario checked (the D29 suite drives holds by the input level; the player suite's hold checks).
- INV-6 (D29, rewritten). A guard press during a live guard never re-arms the deflect window; windows open only on press edges into a guard that is not already up. The one exception is the re-grip grace: a press edge within 0.06 s of a release that ended a guard past its window resumes at that guard's age, in the block phase, opening no window; a release inside the window leaves no memory. Coverage: scenario checked (the D29 re-grip checks and the scripted mash, which asserts per strike that nothing deflects more than 0.16 s after the latest press edge).
- INV-7. A strike against the guarding player resolves deflect only if guard age is at most 0.16 s and the strike is frontal (75 degree arc or the lock-on target); block only if past the window and frontal; otherwise hit. D29: guard age is unbounded over a hold - the answer table is unchanged, it simply runs over any age a hold can reach. Coverage: scenario checked for slash kinds, including behind-arc cases, and for aged guards over a hold (D29).
- INV-8. A sweep never resolves as deflect, block, or mikiri against any defender, whatever the guard state. Coverage: scenario checked (phase 3 and sweep checks).
- INV-9. A thrust against the player resolves mikiri if and only if at the resolve the player is in DASH and the dash direction points toward the attacker (the dot of the dash direction with the direction to the attacker is greater than 0.5); against a guarding player it resolves as an open hit at any guard age, never deflect, block, or mikiri. Coverage: point checked (P15) and scenario checked (P10, D16 phase 4). The late-dash case (a dash begun during the STRIKE itself, up to the last tick before the resolve, at the band's far edge) is scenario checked (D31). The direction condition is inherent to the counter, so the old guard-branch facing hole (GAP-6) no longer exists.
- INV-10. Each swing resolves at most once per defender. Coverage: scenario checked implicitly by event counts in the resolution-waiting helpers.

### Posture and breaks

- INV-11. posture_broken fires exactly once per break, on the transition into broken only. Coverage: scenario checked (break and window checks).
- INV-12. While broken, posture does not decay. The player's stagger exit sets posture to exactly 40 percent of maximum; the dummy's window expiry sets exactly 50 percent. Coverage: scenario checked for both exits.
- INV-13. Posture decays only after the decay pause since the last posture gain (1.1 s player, 1.4 s dummy), only while not broken and not guarding, and for the dummy only when the pressure decay pause of INV-21 does not apply. D29: the not-guarding clause now does real work for the player - a held guard suppresses decay for the whole hold, and the decay pause keeps counting during the hold, so after a long quiet hold decay resumes the tick the guard drops, while after a recent block the pause remainder runs out first. Coverage: point checked, plus both hold branches scenario checked (D29).
- INV-14. An open hit adds no posture to its victim. Posture moves only through block charges, deflect charges, and the Mikiri charge. Coverage: point checked (hit checks assert HP and posture separately in several places, not universally).

### Deathblow

- INV-15. A deathblow executes only when the dummy is deathblow-ready at the resolving attack (not dead, in STAGGERED) and within 2.5 tiles. No HP level makes a dummy ready. Coverage: scenario checked, including the phase 2 gate, an HP sweep from full to 1 at zero posture never becoming ready, a real attack at HP 20 landing as a normal hit, and a direct execute_deathblow call on a non-staggered dummy doing nothing: the executor re-checks readiness itself.
- INV-16. The deathblow beat has exactly one timer, the player's 0.45 s DEATHBLOW_EXEC state. No global hitstop is triggered by a deathblow. Coverage: scenario checked (the deathblow-freeze contract block).
- INV-17. The dummy's STAGGERED lasts exactly 3.0 s unless death intervenes, and its expiry restores exactly 50 percent posture and clears broken. Coverage: scenario checked.

### Pressure

- INV-18. The pressure clock advances only while a living player exists, the dummy is neither STAGGERED nor DEAD, and separation exceeds 1.7 tiles. It advances in every other dummy state, including mid-swing. Coverage: scenario checked for the camping case (the v7 kite fixture). Clock behavior during the dummy's own WINDUP and STRIKE is not checked (GAP-5).
- INV-19. Pressure engages only when the clock reaches 2.5 s, and pressure_sting fires exactly once per engagement. Coverage: scenario checked, including the cue count.
- INV-20. Pressure and its clock reset only on a contact resolution on either side, or on respawn. A swing resolving into air resets neither. Coverage: scenario checked (the v8 contact-only proof checks).
- INV-21 (amended by D33). While the clock's conditions hold, the dummy's posture decay rate is zero. While pressure is engaged, ADVANCE speed is exactly 9.0 tiles per second for an enemy whose dash-attack is disabled by its parameter, and exactly 5.0 for a dash-enabled enemy, whose closure is the dash (Section 4.6b); no other movement number changes in either case. Coverage: scenario checked for decay pause; the burst at 9.0 is checked where it survives (dash_attack_aggression 0, D33) and the 5.0 advance for the dash-enabled dummy is checked in the D29 composition case as updated by D33 and in the D33 block.

### Block-punish (D29)

- INV-47. The punish clock advances only on ticks where the player is alive and in GUARD with guard_age past 0.16 s and the deflect input down, the enemy is alive and not STAGGERED or DEAD, and separation is within the enemy's aggro range; any other tick resets it to zero. Coverage: scenario checked (D29 punish trigger, including the window-tap and out-of-range negatives).
- INV-48. Punish engages only when the clock reaches BLOCK_PUNISH_DELAY / block_punish_aggression for that enemy; at aggression 0 it never engages. Coverage: scenario checked at aggression 1.0, 2.0 and 0 (D29).
- INV-49. While punishing, the pattern gap is exactly 0.25 s and a recover entered runs exactly 0.55 s (plus the Mikiri extension when earned), applied only at decision points: no combo, windup or strike in flight is ever interrupted or retimed. Coverage: scenario checked (D29 tempo and recover).
- INV-50. The phase 5 selection bias prefers a perilous attack only when its cooldown is ready and the range is legal; it never shortens the 3.5 s perilous cooldown, never breaks a fairness floor, and never fires in phases 1 to 4. Coverage: scenario checked (D29 bias and cooldown sanctity).
- INV-51 (amended by D33). Punish clears only after 0.25 s of continuous time out of the block phase, or on enemy respawn, player death, or the enemy's STAGGERED / DEAD entry. A blocked strike (a contact resolution) resets pressure but never clears punish; where both run, pressure owns the decay pause and (for a dash-disabled enemy) ADVANCE speed, the dash owns a dash-enabled enemy's closure, punish owns tempo and selection, and no speed ever stacks. The dash-attack composes with punish as Section 4.5b states: its recover takes the punish tempo, its follow-up is never converted by the bias, and the dash clears neither system. Coverage: scenario checked (D29 grace and both composition cases; the punish and dash overlap in the D33 block).

### The closing dash (D33)

- INV-53. The closing dash has no hitbox: on every tick of the DASH state, no strike resolves from the dash itself, and the only strike resolution the maneuver produces is its follow-up's, through the normal strike path. Body collision still separates the two fighters during the travel, so neither ends up inside the other. Coverage: scenario checked per tick (D33: a player standing in the travel path takes no damage and no posture across the whole dash, with separation held at or above the body radii sum).
- INV-54. The dash-attack is chosen only in phase 5, only at separation inside 3.4 to 8.0 tiles, only at a decision point (the idle-guard pattern-gap decision, or an advance's entry into the band), only with its cooldown ready, and never from the idle-guard decision while a deflect count is live. The cooldown runs 4.0 / dash_attack_aggression seconds from dash start; at aggression 0 the dash is never chosen and the pressure burst is intact; at 2.0 the cooldown halves. Coverage: scenario checked (D33: band edges across repeated decision points, cooldown values at aggression 1.0 and 2.0 with refusal inside it, the aggression 0 free-running horizon with the burst measured, and phase gating in phases 1 to 4).
- INV-55. The follow-up is exactly one light slash (18 damage, 1.7 tiles, 60 degree half-arc) at a 0.40 s windup, resolving once at 45 percent of its active phase, never perilous, and it shows the hitbox fill telegraph as a first swing; the dash itself shows no floor telegraph, fires whoosh_dash exactly once, and perilous_warn never fires anywhere in the maneuver. Coverage: scenario checked (D33: economics for deflect, block, and open hit; measured windup; telegraph presence and absence; cue counts).
- INV-56. From the gather's first tick to the follow-up's resolve, at the band's lower edge (3.4 tiles), at least 0.60 s elapse. Coverage: scenario checked, measured from the dash entry frame to the resolution event's frame (D33).

### The Prana charge (D37)

- INV-57. The player's Prana charges stay within 0 and Cfg.PRANA_MAX (3). A charge is earned exactly when a strike against the player resolves "deflect", paid in take_strike's deflect branch on the defender; a resolution of "block", "hit", "sweep", "miss" or "mikiri" pays nothing, and no other event pays (the Mikiri is a different verb, excluded by the CEO's clarified scope). The dummy's own deflects earn it nothing (the payment is a player-only override of the defender hook). No mechanic spends charges yet: the count changes only by earning (+1, capped) and by the player's death, which resets it to 0 on the flask's terms. Coverage: scenario checked (D37: earn on deflect, none on block, none on Mikiri, the cap at 3, the death reset, the HUD pips tracking the count).

### The move kit (D38)

- INV-58. Kit records are data: every move in play is a MoveSpec loaded from game/data/move_kit.json through MoveKit, its fields never change at runtime, and an unknown id or a malformed record yields no move (never a partial record). Coverage: scenario checked (D38: the three foundation records load at the design's values; a bad id and malformed records are refused).
- INV-59. Fill equals cast: while a cast runs, the telegraph's fill fraction is the cast's elapsed time over its cast_time, clamped to 1, on the physics clock (hitstop freezes it with every combat timer); the resolution lands on the first tick the fraction reaches 1, never before, and the telegraph is hidden on that tick. Coverage: scenario checked (D38: the fill sampled mid-cast, no resolution a tick early, the resolution on the completing tick).
- INV-60. The snapshot rule: a snapshot move judges the target's plane at the resolution tick only; a position inside the shape during the cast but outside at the snapshot is safe, and a position outside during the cast but inside at the snapshot is caught. Coverage: scenario checked both ways (D38, Ember Bloom).
- INV-61. An unparryable catch never consults the guard: guarding inside the window, guarding past it, and unguarded catches pay the identical prices (the record's posture_on_caught scaled by the receiver's posture_scale, and the hp_damage), dash i-frames answer miss, and a killing catch pays no posture. Coverage: scenario checked (D38: Ember Bloom and Kolam Ring against the guard states, and the dash answer).
- INV-62. A parryable catch is a strike: it resolves through Combatant.take_strike at the record's tier with the record's posture_on_caught as its block charge, so a deflect pays the owner the tier's deflect charge scaled by the owner's posture_scale, a block costs the defender the record's price, and an undefended catch costs only the HP damage. Coverage: scenario checked (D38: Firebrand Arc, all three answers, plus the cone's facing lock).
- INV-63. Telegraph truth: the drawn shape is the tested shape - the telegraph's geometry at fill 1 is the record's shape at the cast's anchor and locked facing, the fill at fraction f has outer radius inner + f x (outer - inner) (a donut's safe disc is never filled), and parryable shapes carry the white-hot rim and the origin mark while unparryable shapes carry neither. Coverage: scenario checked (D38: drawn radii at sampled fills for all three shapes; rim and origin presence by parry class).
- INV-64. The cycle: an owner's casts start only in kit-list cyclic order (the scan takes the first eligible move after the last started move's position, wrapping; with every move eligible the order is the list order repeating), only with no cast active, only with the move's cooldown ready (running from its cast start), only with the target inside the record's range band, and only at least KIT_CYCLE_GAP after the previous cast's resolution; the forced starter start_cast bypasses the cycle, the gap and the band but never the cooldown, an active cast, or an unsupported record, and advances the cycle position to the move it fired. Coverage: scenario checked (D38: a full cycle and a wrap in order, forced-start refusals for cooldown, active cast and unknown id, the measured gap).
- INV-65. A cast dies with its owner: if the owner dies mid-cast, the cast cancels, the telegraph hides, and nothing resolves at the cast's end. Coverage: scenario checked (D38: the lab owner killed mid-cast).

### Audio: the CEO's mix (D40)

- INV-66. The sampled map is the CEO's (D27 as remapped by D40): the block plays deflect_c.wav (the warm take) alone, the deflect pool is exactly deflect_a.wav and deflect_b.wav dealt round-robin, the deathblow's layered ping deals from the same pool, and no cue plays stagger_b.wav. Coverage: scenario checked (the D27 block as amended by D40: pool contents and the two-take round-robin).
- INV-67. The duck: a deflect or block play cuts every whoosh voice by Sfx.WHOOSH_DUCK_DB at the moment of the play; the cut holds and restores on the physics clock across Sfx.WHOOSH_DUCK_SECONDS, the restore inside the final Sfx.WHOOSH_DUCK_RESTORE seconds; a whoosh started mid-duck starts at the ducked gain; the contact cue itself is never ducked; and no cue other than deflect and block ducks. Coverage: scenario checked (D40: direct plays at the Sfx funnel, voice gains at the cut and after expiry, a mid-duck start, no duck on a hit or a Mikiri, and real take_strike deflect and block resolutions).
- INV-68. The level order: every cue in Sfx.CUES carries a CUE_GAIN_DB entry and no gain is positive; all six whoosh gains are at most -3 dB; and the sampled family's resulting levels (each shipped sample file's measured RMS plus its cue's gain) order deathblow above stagger above every deflect variant above every hit variant above block above whoosh_heavy above whoosh_light. Coverage: scenario checked (D40: the table's coverage and signs, the whoosh trims, and the RMS order computed from the sample files in the suite).
- INV-70. The lunge hit test is exactly the D42 rectangle: anchored at the lunge start, along the locked direction, length Cfg.LUNGE_HIT_LENGTH (the dash distance plus Cfg.LUNGE_HIT_RANGE), half-width Cfg.LUNGE_HIT_HALF_WIDTH. A player inside it at dash end takes the thrust; a player outside it at dash end is not struck, whatever their distance from the dummy or their angle to the lunge line (the pre-D42 sector, 0.9 tiles by 30 degrees from the dash-end point, is gone). Coverage: scenario checked (D42: the lateral edge bracketed past the dash end, caught at 0.595 and safe at 0.605, and a catch standing in the rectangle past the dash end).
- INV-71. The dash-in watch (D25 as amended by D42): during the lunge's STRIKE, a player in DASH state resolves the strike at first contact only when all three hold: inside the INV-70 rectangle, within Cfg.LUNGE_HIT_RANGE of the dummy's live position, and the Section 3.4 direction test passes. The drawn telegraph (the ghost at fill 1) and the strike flash are the same rectangle. Coverage: scenario checked (D42: the abeam dash-in the old arc whiffed, the telegraph ghost's rectangle width; the D25 and D31 dash-in pins unamended).

### The mobile flask (D41)

- INV-69. The mobile drink: in DRINK the player moves at full move speed under the movement input for the whole drink, and movement alone never ends it; an attack, guard or dash press ends the drink on that press and resolves exactly as the same press from IDLE; the healing a cut-short drink keeps is exactly the per-tick delivery up to the cut (never above INV-27's 40, never clawed back), the spent charge is not refunded, and flask_done does not fire; a hit interrupts a moving drink as it does a standing one; a heal press at full HP spends a charge and enters DRINK. Coverage: scenario checked (D41: the five approved points, including the drink begun from a held guard then moving, under an InvariantMonitor with no violations).


### The dummy deflect

- INV-22 (amended by D33). Counted blocks come only from player strikes blocked while the dummy is in IDLE_GUARD, ADVANCE, or DASH (the closing dash) in phase 5. Mid-swing blocks and open hits never count, and phases 1 to 4 never count. Coverage: scenario checked (v8 and v9 suites; the dash case in the D33 block).
- INV-23. The arm requires 3 counted blocks inside a sliding 2.5 s window that each counted block refreshes. Window lapse clears both counter and arm. Coverage: scenario checked for arming under spam; the lapse case is checked in the v8 suite.
- INV-24 (amended by D33). An armed dummy deflects exactly the next player swing it blocks in any guarding state (IDLE_GUARD, ADVANCE, WINDUP, STRIKE, or DASH), exactly once: the arm is consumed, the player pays the deflect charge (26 or 34, scaled by the player's own posture_scale per Section 2), and the player enters RECOIL if it was attacking and is neither broken nor dead. Coverage: scenario checked, including the heavy charge and the recoil; the mid-swing firing is scenario checked (D30).
- INV-25. A riposte follows each dummy deflect exactly once, with a 0.45 s windup, in slash form inside 1.25 tiles of separation at the deflect moment and stab form at or beyond it. It deals light damage and is never perilous. Coverage: scenario checked both forms (v9 suite), including the answer windows against it.
- INV-52 (amended by D33). While the deflect counter is live (above zero) in phase 5, the dummy starts no combo, no perilous move, and no dash-attack from its idle-guard decision point; it holds its guard until the arm fires or the window lapses. The forced starters (start_combo, start_sweep, start_lunge, start_dash_attack) bypass the hold, and phases 1 to 4 are unaffected. Coverage: scenario checked (D30: the free-running spam block and its lapse companion).

### Flask, streak, and run state

- INV-26. Flask charges stay within 0 and 3, are spent exactly at drink start, and refill only on player death or fresh start. A dummy kill never refills. Coverage: scenario checked (v8 flask checks).
- INV-27. A drink heals at most 40 HP in total and never above maximum HP. An interrupted drink keeps only what was delivered. flask_raise fires exactly once per drink start; flask_done fires if and only if a drink completes uninterrupted. Coverage: scenario checked, including cue counts (v9; a cut-short drink counts as interrupted, D41).
- INV-28. The kill streak increments exactly once per enemy death, from either a deathblow or an HP kill. Player death resets the live streak to zero. The best streak never decreases within a run. Coverage: scenario checked (v8 streak checks).
- INV-29. The retry phase record is written only on a player death in a phase above 1, is restored exactly once by the next spawn, and is consumed by that restore. A reset while alive writes nothing. Coverage: scenario checked through the real scene reload (v7 suite).

### Clock, movement, and space

- INV-30. While hitstop is active, no state timer, posture timer, knockback, deflect chain timer, or camera shake advances for either combatant, and input is still polled into the buffers. Coverage: scenario checked for input capture and state freeze. Not every timer class is individually checked under a freeze (GAP-7).
- INV-31. Hitstop remaining never increases except by a trigger, a trigger never shortens it, and it never goes below zero. Coverage: the bounds slice (remaining within zero and the largest trigger value) is swept per tick (D32); the max rule itself is not checked. The Hitstop class is small and static, but no suite check asserts the max rule (GAP-7).
- INV-32. A strike resolves exactly once, at 45 percent of its active phase, except the lunge, which resolves at dash end. No strike resolves at phase entry. Coverage: scenario checked by frame-count fixtures on both sides.
- INV-33. The player is invulnerable only while in DASH with state time under 0.15 s. Entering any other state clears invulnerability. Coverage: scenario checked for the dash i-frame answers (sweep dash-through, lunge dash). The no-leak direction (invulnerability never survives a state change) is not checked directly.
- INV-34. A dash covers exactly 2.88 tiles along its direction (before arena clamping and body collision), and its cooldown is 0.8 s from dash start. Coverage: scenario checked for distance and cooldown refusal.
- INV-35. A knockback slide's total displacement equals the requested distance, and knockback does not integrate during hitstop. Coverage: point checked (shove distances in deflect and Mikiri checks). No check composes stacked knockbacks.
- INV-36. At the end of every physics frame, no two living bodied combatants overlap. Corpses never push. Coverage: scenario checked (body collision checks in the player and dummy suites), and swept per tick across the D32 soak's long free-running fights.
- INV-37. Both combatants' plane positions stay inside the arena bounds, 1 to 15 tiles on each axis. Coverage: point checked for voluntary movement, advance, drift, and dash; knockback integration clamps on every step that starts inside the arena (D31), and a heavy knockback driven into the wall in the non-clamping states (dummy RECOVER, player HITSTUN) is scenario checked per tick (D31). The plane is also swept per tick by the monitor (D32), under the same starts-inside arming.

### Phases and teaching

- INV-38. The phase advances exactly one step per completed lesson, only through the demonstrated answers of Section 4.11, with counters reset on advance. No timer advances a phase. Coverage: scenario checked per phase (v6 and v7 suites).
- INV-39. Phase changes move selection only: every damage, posture, timing, and range number is identical in every phase. Coverage: scenario checked by construction of the phase fixtures (the same swings are asserted across phases in several checks), but there is no systematic cross-phase number comparison (GAP-8).
- INV-40. A phase 3 sweep counts only if it resolved with no damage to a living player. An eaten sweep and a killing sweep never count. Coverage: scenario checked (the D17 amendment checks).
- INV-41 (amended by D33). Each phase 5 lesson shows at most once per run, in the order guard, flask, dash; the flask lesson arms only on the first phase 5 hurt with charges remaining, and the dash lesson arms only on the first dash-attack trigger. Coverage: scenario checked (v9 lesson checks for guard and flask; the dash lesson's arming rides the D33 trigger checks).

### Cues and presentation

- INV-42. Each named sound cue fires at most once per triggering event: the attacker whoosh once per swing at active entry; perilous_warn once per perilous windup entry; delayed_hold once per delayed windup, at its 70 percent point; pressure_sting once per engagement (INV-19); the flask cues per INV-27; exactly one contact cue per strike resolution, chosen by its outcome; the stagger cue once per posture break; the deathblow cue once per death. Coverage: scenario checked by cue counts against neighbor events, the standing suite convention since D18. This is the best-covered invariant family in the suite.
- INV-43. A DeflectSpark lives exactly 0.5 s on the physics clock from its spawn and re-seats every tick on the live midpoint of the combatants it tracks (or rides its one tracked combatant). Coverage: scenario checked for lifetime and tracking under fixed fps.
- INV-44. No floor marks exist: an open hit spawns no floor decal, and no FloorMarks node or floor_marks group member is ever present (D24, superseding the D12/D20 cap-and-fade rule). Coverage: scenario checked (open hits in both directions leave no mark node).
- INV-45. Trauma stays within 0 and 1, decays linearly at 2.5 per second, and the shake output amplitude is always 10 times trauma squared. Coverage: scenario checked (v9 trauma checks, including stacking and deterministic replay).
- INV-46. The perilous telegraph alpha and danger mark scale are pure functions of windup progress (Section 5), with no free-running oscillation. Coverage: scenario checked (phase-locked telegraph checks, D14 onward).

## 7. Gaps: invariants the suite does not check, ranked by risk

Ranking weighs how bad a silent violation would be against how plausible it is, given the code as written. These are the candidates for per-tick invariant assertions in debug builds first, and for model checking second.

- GAP-1 (closed by D20, pass v10). execute_deathblow did not verify readiness, so INV-15 held only because its single caller checked first. D20 added the guard inside execute_deathblow (it refuses outside STAGGERED) and a suite check that a direct call on a non-ready dummy does nothing, so the executor now enforces readiness itself.
- GAP-2 (closed by D31, 2026-12-17). Arena containment under knockback (INV-37). Knockback integration never clamped the plane, so a combatant knocked while in a state whose tick does not clamp (the dummy in RECOVER or STAGGERED, the player in HITSTUN) could sit outside the arena until its next moving state; the designer critic measured 124 probe ticks outside the 1..15 plane, max excursion 0.45 tiles (one full heavy slide). D31 clamps the plane inside Combatant._integrate_knockback on every step that starts inside the arena (BodyCollision already clamped its separations), and the suite drives a heavy knockback into the wall in both non-clamping cases, asserting containment on every tick of the slide.
- GAP-3 (closed by D32, 2026-12-17). No per-tick sweeps. INV-1, INV-2, and INV-36 were asserted at scenario points only, so a transient violation that self-corrected between the suite's observation points (a one-tick posture overshoot, a one-frame body overlap during a dash through a corner) would pass unnoticed. D32 adds the InvariantMonitor (game/scripts/combat/invariant_monitor.gd), which observes end-of-tick state on every physics tick in debug builds and asserts the per-tick-tractable invariants there; the suite's D32 block proves the checker bites on three forced breaches and drives it through a 3,600-tick free-running soak with zero violations. The full swept set, and what stays outside the sweep by construction (transition-table legality, simultaneity, event-once and mid-tick properties), are recorded in D32; that remainder belongs to GAP-4, GAP-7, and the Section 8 model-checking item.
- GAP-4 (closed by D36, 2026-12-19). Simultaneous death events (INV-3). Two lethal resolutions in the same tick are now exercised, and the spec gains the simultaneity rule the code already implemented: fighters tick in scene-tree order (the shipped scene runs the player before the dummy) and every contact resolution triggers hitstop, whose countdown is deferred to the tick's end (D22), so at most one contact resolution lands per tick. A second resolution due the same tick slips by exactly the first's freeze when its fighter's state survives (measured at the tie: the block and the hit land 2 ticks apart, the HITSTOP_BLOCK slip; one tick of due-offset adds exactly one tick), and never lands when the first resolution changes its state (an open hit cancels the player's pending swing in HITSTUN, a breaking block abandons the dummy's in STAGGERED, a deflect replaces the dummy's pending swing with its riposte, death ends it); the tie-break follows tree order, proven by a flipped fixture. A mutual kill by two in-flight swings is unreachable: WINDUP and STRIKE are guarding states, so a strike into a swinging dummy resolves block or deflect and never deals HP damage, and the deathblow requires STAGGERED, a state with no swing in flight. The reachable lethal race (the player at lethal HP on the tie tick) resolves with exactly one death. On one fighter, the deathblow preempts a lethal strike against a staggered dummy (readiness is checked before the strike), and after an HP death a same-tick execute_deathblow refuses and a repeated lethal take_strike on the corpse fires neither died nor hp_changed again; the streak increments exactly once per death on either path. The guards the gap cited (just_died, the idempotent _enter_dead) are the mechanism, now proven rather than plausible.
- GAP-5. The pressure clock during the dummy's own attacks (INV-18). The clock's conditions include WINDUP, STRIKE, and RECOVER while the player is out of range, which is how the code reads, but the suite only proves the camping case from guard states. If running the clock mid-swing is not the design intent, the spec and the code are wrong together and only a check will surface it.
- GAP-6 (closed by D25, 2026-12-17). The Mikiri facing hole. The guard branch it tracked was removed by the CEO's ruling: perilous thrusts ignore guard entirely, and the counter is a dash into the thrust, which carries a direction condition (dot greater than 0.5 toward the attacker) by construction. P15 pins both directions of that condition.
- GAP-7. Hitstop's own rules (INV-30, INV-31) are only partially proven. Input capture during a freeze and the state freeze are checked; the max-never-shortens rule and the freeze of every individual timer class (peril cooldown, guard counter window, deflect chain) are not. A timer class that quietly ticked during hitstop would desynchronize the deterministic replay the suite depends on.
- GAP-8. Cross-phase number identity (INV-39) is assumed, not compared. The phases share code paths, so a violation would require a phase-conditional number to creep in, which is exactly the kind of change a future pass could add innocently. A cheap check exists: run one identical scripted exchange in each phase and compare every resulting number.
- GAP-9. Respawn completeness. The respawn reset list (Section 4.10) is long and hand-maintained, and its history includes a presentation leak (a strike wedge surviving death) that was fixed by hand. No check asserts the full reset state after a respawn: every transient field and every presentation node's visibility. Each new transient field added by a future pass is a fresh chance to leak.
- GAP-10. Buffer priority under contention (Section 3.10). The priority order attack, guard, dash, heal is checked pairwise in places, but no check sets three or four buffers live on the same state exit, and the guard-cancel-clears-all rule is checked only on the cancel paths the v4 suite exercises. The heal-last rule in particular has only the v8 checks behind it.

## 8. How to use this spec

For a new mechanic, state its transitions and timers here before or alongside its decisions entry, and name the invariants it touches. For QA, the per-tick invariant sweep exists (GAP-3, closed by D32; GAP-1, GAP-2 and GAP-6 are also closed); the open assertion work is the remainder the sweep cannot observe (recorded in D32), and GAP-7 (GAP-4 was closed by D36). For model checking, the tractable core is Sections 3, 4.7, and 4.8 with INV-5 to INV-25: two small state machines, discrete timers, and bounded resources. That item is closed by D35 (2026-12-17): the legal transition tables for both machines (56 player edges and 24 dummy edges, non-self, at end-of-tick granularity) live in the InvariantMonitor beside the sweep, every observed state change in the suite and its free-running soak is asserted against them, and the coverage accounting (49 of 80 non-self edges exercised, the rest named and accounted for) is recorded in D35. What remains outside any sweep or table is GAP-7 (hitstop's own rules), an event property, not a transition; simultaneity (GAP-4) was an event property too, and D36 closed it with directed fixtures rather than a sweep. Presentation invariants (INV-42 to INV-46) are better served by the existing cue-count and fixed-fps checks than by a model.
