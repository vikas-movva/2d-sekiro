# 2D Sekiro: Game Design

One line: a top-down 2D action game that compresses Souls-like structure (checkpointed levels, corpse recovery, deliberate difficulty) into Sekiro's dueling combat: posture breaks, deflects, deathblows.

## Pillars

1. Deflect-first combat. The core verb is the timed deflect. Blocking is a fallback that costs posture. Dodging repositions but rarely solves an exchange.
2. Duels as skill checkpoints. Enemies punish button mashing. Each named enemy teaches exactly one combat lesson.
3. Death with a cost, not a reset. Dying has consequences (reduced healing, enemy reshuffle) but keeps world state.
4. Readable silhouettes in top-down projection. Windup frames distinguishable at a glance. Animation clarity beats graphical fidelity.

## What this is not

- Not an RPG with builds. Player power comes from skill unlocks on a fixed tree.
- Not metroidvania gating. Level flow is linear with shortcuts, Souls-style.

## Open questions

- Art direction: placeholder polygons now; pixel art versus vector later (decision D5).
- Scope of stealth: Sekiro has it, but how stealth reads in top-down 2D is an open design question.
- Presentation pivot: side-view was the M0 assumption; isometric (D7) superseded it on 2026-12-12; top-down (D9) superseded the isometric projection on 2026-12-13.
