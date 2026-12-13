# Decision Register

Tags: SETTLED (implementable now), PROPOSAL (awaiting approval), OPEN (under discussion). Only SETTLED items may be implemented. New decisions get appended with a date. Superseded decisions stay in place, marked superseded, with a link to the replacement.

## D1. Engine and renderer. SETTLED 2026-12-12

Godot 4.8, GL Compatibility renderer, 1152x648 window, GDScript only (no C#).

## D2. Project layout. SETTLED 2026-12-12

Repo root holds docs/ and game/; game/ is the Godot project. The decision register lives in docs/decisions.md.

## D3. Input control surface. PROPOSAL

Actions defined in game/tools/setup_input.gd: move_left, move_right, jump, attack, deflect, dash, lock_on, interact, heal, resurrect, pause. Keyboard and mouse both bound. Awaiting: final keybind comfort pass, gamepad support decision.

## D4. Combat numbers. OPEN

Deflect window, posture fill and decay rates, deathblow rules, resurrect cost. Needs a frame-level spec before M2. See combat-system.md, rules 1 to 6.

## D5. Art direction. OPEN

Placeholders are colored polygons until M7. Pixel art versus vector undecided.

## D6. Roadmap shape. PROPOSAL

M1 through M7 vertical slices as listed in roadmap.md. Awaiting approval before milestone order is fixed.
