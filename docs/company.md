# Company structure (SETTLED 2026-12-17)

The project is run as a small studio. Vikas is President and CEO: final authority on creative direction, scope, and spending. Muse is Manager: coordinates the departments, verifies work, maintains the boards, and brings decisions to the CEO. Work is done by six departments. Each department may field at most two employees (sub-agents) at a time; the cap is a budget control set by the CEO.

## Departments and charters

### Development
- Mission: implement features and fixes in the Godot project on the Mac, docs first, one commit per pass.
- Standards: combat_config.gd and docs/combat-system.md updated together; the deterministic suite and the headless gate are the contract.
- Done when: full suite green across repeated runs, headless gate clean, commit pushed.

### Art
- Mission: concept art, sprites, environments, and visual effects in the locked style.
- Standards: docs/art-style.md is canonical (Nine Sols hand-drawn register, Devanagari style in-world script, westernized naming). No art ships that contradicts it.
- Done when: the asset matches the style doc and passes the CEO's eye.

### Story Writing
- Mission: world, characters, dialogue, and codex text for the Dharmic themed setting.
- Standards: the respect guidelines in the theme research (no killable worshipped deities, no mantra as flavor gibberish, sources credited in the codex); westernized names.
- Done when: text is consistent with settled decisions and the naming policy.

### Game Design
- Mission: combat mechanics, boss kits, progression systems, and balance numbers.
- Standards: the design pillar is rhythm, every fight should feel like a dance with the enemy; proposals are marked PROPOSAL until the CEO settles them; fairness floors (no combo attack faster than its taught reference) are hard rules.
- Done when: the mechanic is proven in the deterministic harness, not only argued on paper.

### Audio
- Mission: sound effects, the tempo and cue system, and music direction.
- Standards: cues are proven once-only in the suite where they are load bearing; rhythm material follows the Carnatic research (adi tala structure) for boss encounters.
- Done when: cues fire exactly where designed and the suite proves it.

### Quality Assurance
- Mission: independent verification of everything the other departments produce.
- Standards: QA employees are never the agents who built what they test; QA re-runs the suite and the headless gate itself and judges from the repo only.
- Done when: QA signs off. Nothing reaches Completed without QA sign-off.

### Production (held by the Manager)
- Release builds, versioning, store pages, and scheduling. Not a department; the Manager owns it so it never falls through.

## Operating rules

- Source of truth: this repo. The HQ, Kanban, and Decisions spaces are views and interfaces; approved decisions are written into docs/decisions.md, and if a space and the repo disagree, the repo wins and the Manager reconciles.
- Decision tiers: (1) the Manager decides operational matters alone; (2) department leads bring creative decisions to the CEO through the Decisions space with options and a recommendation; (3) spending, scope cuts, and changes to locked items are always the CEO's. The CEO may pull any decision up a tier.
- Intake: anything the CEO says in chat that sounds like work becomes a Kanban card in Planning, confirmed with one line. Nothing lives only in chat.
- Reporting: the Manager sends one short daily report: what shipped, what is blocked, what is waiting on the CEO.
- Staffing: departments staff up only when the Kanban has real cards for them. An idle department costs nothing.
