# 2D Sekiro

2D Souls-like action game with Sekiro-style posture and deflect combat, built in Godot 4.8. This repo is the whole project: `game/` is the Godot project, `docs/` is the design layer.

## Mental model

- `game/` is the engine's territory: project.godot, scenes, scripts, assets. Nothing outside it is a game resource.
- `docs/` is the design brain: game-design.md (vision and pillars), combat-system.md (mechanics spec), roadmap.md (milestones), decisions.md (decision register).
- Design flows docs to code: mechanics land in the game only after they are SETTLED in docs/decisions.md.

## Key rules

- Decision register uses SETTLED / PROPOSAL / OPEN tags; only SETTLED decisions may be implemented.
- The game stays runnable at every milestone: `godot --headless --path game --quit-after 60` must exit clean with no script errors.
- In Hermes sessions, run and debug through the godot MCP tools (godot-mcp skill); close the game only via stop_project.
- Milestones in docs/roadmap.md are vertical slices: each ends with something playable.

## Anti-patterns

- Do not build combat before the posture and deflect spec is SETTLED.
- Do not put design docs or notes inside game/ (they are not res:// resources).
- Do not hand-edit game/project.godot for input actions; edit game/tools/setup_input.gd and re-run it so Godot re-serializes the map itself.

## Combat-feel loop

- Standing task: iterate combat feel through passes until a fresh critic rates it >= 9.5/10. The session running the loop is the ORCHESTRATOR only; it does not code the passes itself.
- Each pass: the orchestrator dispatches a CODER subagent (GLM 5.4) to implement, and afterwards a FRESH CRITIC subagent (GLM 5.4) that has seen no design discussion and judges the repo only, scoring /10. Loop until the critic score is >= 9.5.
- The orchestrator independently verifies every pass before dispatching the critic: full test suite green (run it several times - presentation must be deterministic) and a clean headless gate.
- Every pass is docs-first: new decisions land in docs/decisions.md as SETTLED with a date, the numbers table in docs/combat-system.md and combat_config.gd are updated together (D4), then code, then tests, then one commit per pass.

## Downlinks

- game/AGENTS.md for engine conventions and the folder map.
- docs/decisions.md for what is currently settled.
- docs/roadmap.md for what gets built next.
