# Combat System Spec (Sekiro-like, 2D)

Status: PROPOSAL. Nothing here is implemented until SETTLED in decisions.md. The input actions below already exist in game/tools/setup_input.gd.

## Resources

- HP. Player and enemies. Player death at 0 triggers the resurrection decision.
- Posture. Second bar on both sides. Fills when taking blocked hits, when guarding, and on the attacker's side when its attack is deflected. At max: posture break, which opens a deathblow.

## Core verbs

| Action | Input | Intent |
|---|---|---|
| attack | J / LMB | deal damage, build enemy posture on block |
| deflect | K / RMB | timed parry; nullifies damage, spikes the attacker's posture |
| dash | L / Shift | repositioning step with brief invulnerability; limited charges |
| jump | Space / Up | vertical escape; jump kick beats sweep attacks |
| lock_on | Q / MMB | soft camera and facing lock on the duel target |
| heal | F | consumes a limited gourd charge during a slow animation |
| resurrect | R | once per death, at a cost |
| interact | E | grapple points, items, NPCs |

## Rules to settle (each becomes a SETTLED decision with numbers)

1. Deflect timing window in frames, and the reward shape (posture spike versus damage).
2. Posture fill and decay rates for player and enemies; the guard drain curve.
3. Deathblow conditions: posture break only, or also an HP execute threshold.
4. Resurrection: charges per life, cost (half posture, lost healing), enemy repositioning on revive.
5. Enemy archetypes v1: sword grunt (deflect tutorial), spear user (anti block), shield brute (posture sponge), and one named mini-boss duel.
6. Damage baseline: 2 to 3 hits to kill a grunt; a mini-boss takes 2 to 3 deathblows.
