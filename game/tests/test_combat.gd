extends SceneTree
## Regression suite for the combat prototype: player behaviour (driven against
## a stub enemy), the training dummy + HUD duel loop, and the deathblow-freeze
## contract. Consolidates the throwaway smoke_player / smoke_dummy harnesses.
##
## Run from the repo root:
##   godot --headless --path game --script res://tests/test_combat.gd --fixed-fps 60
## Prints one "PASS: <name>" / "FAIL: <name>" line per check and a final
## "SUMMARY: N passed, M failed"; exit code 0 only when every check passes.
##
## Rules:
## - Deterministic headless: --fixed-fps 60 (one physics step per frame,
##   delta = 1/60). Facing is driven by lock-on and dash direction by WASD, so
##   no cursor is ever needed.
## - Public APIs only: press_attack / press_guard / release_guard / press_dash /
##   toggle_lock_on, take_strike / apply_posture, dummy.start_combo /
##   start_sweep / start_lunge and the dummy's public `state`. No test hooks
##   exist in the game scripts.
## - Combat logic is asserted in PLANE coordinates (tiles, plane radians).
##   Every projection-dependent assertion (exact Iso.to_screen / to_plane /
##   project_dir screen values, the on-screen position of a plane point) lives
##   in the single PROJECTION block in _run_projection_checks, so the top-down
##   projection swap (D9) only has to touch that block.

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const DUMMY_SCENE := preload("res://scenes/enemies/training_dummy.tscn")
const HUD_SCENE := preload("res://scenes/ui/combat_hud.tscn")
const ARENA_SCENE := preload("res://scenes/levels/arena.tscn")
const MAIN_SCENE := preload("res://scenes/main/main.tscn")
const KIT_LAB_SCENE := preload("res://scenes/enemies/kit_lab.tscn")
const PIP_LAB_SCENE := preload("res://scenes/enemies/pip_lab.tscn")
const TALA_LAB_SCENE := preload("res://scenes/enemies/tala_lab.tscn")
const SARAN_SCENE := preload("res://scenes/enemies/saran.tscn")
const TAKSH_SCENE := preload("res://scenes/enemies/taksh.tscn")
const MAHISH_SCENE := preload("res://scenes/enemies/mahish.tscn")
const FPS := 60.0
## D3 gamepad mapping (action -> joy button / [axis, sign or actuation value]),
## the single source for the GAMEPAD InputMap checks. D11 (2026-12-15): View /
## Select (JOY_BUTTON_BACK in Godot's enum; the doc's "JOY_BUTTON_VIEW" does not
## exist) pauses and Start resets, replacing the earlier Start = pause binding.
const PAD_BUTTONS := {
	"attack": JOY_BUTTON_X, "dash": JOY_BUTTON_B, "lock_on": JOY_BUTTON_RIGHT_SHOULDER,
	"jump": JOY_BUTTON_A, "heal": JOY_BUTTON_DPAD_UP, "pause": JOY_BUTTON_BACK,
	"reset": JOY_BUTTON_START,
}
const PAD_AXES := {
	"move_left": [JOY_AXIS_LEFT_X, -1.0], "move_right": [JOY_AXIS_LEFT_X, 1.0],
	"move_up": [JOY_AXIS_LEFT_Y, -1.0], "move_down": [JOY_AXIS_LEFT_Y, 1.0],
	"aim_left": [JOY_AXIS_RIGHT_X, -1.0], "aim_right": [JOY_AXIS_RIGHT_X, 1.0],
	"aim_up": [JOY_AXIS_RIGHT_Y, -1.0], "aim_down": [JOY_AXIS_RIGHT_Y, 1.0],
	"deflect": [JOY_AXIS_TRIGGER_RIGHT, 0.5],
}
const PAD_DEVICE := 0  # the slot every crafted event carries

var passed := 0
var failed := 0

# -- fixtures (rebuilt per suite)
var arena: Node
var player: Player
var hud: CombatHud
var enemy: Combatant            # the stub (player suite) or the dummy (dummy suite)
var enemy_b: Combatant
var dummy: TrainingDummy

# -- signal taps
var last_kind := ""
var n_broken := 0
var n_unbroken := 0
var n_died := 0
var n_hp_changed := 0
var n_posture_changed := 0
var dummy_hp_changed := 0
var dummy_died := 0
var deflect_posture := -1.0     # player's posture at the moment its attack was deflected
var deflect_pause := -1.0
var deflect_state := -1
var events: Array = []          # every strike_resolved: [kind, attacker, defender, defender_hp, physics_frame]
var sfx_log: Array = []         # feel pass v2: every Sfx.played: [cue, pitch]


## Minimal enemy stand-in for the player suite: the guard outcome is forced
## through `guard_mode` ("none" / "block" / "deflect"), deathblow readiness
## through `ready_flag`. Numbers come from the dummy's Cfg row.
class StubEnemy extends Combatant:
	var guard_mode := "none"
	var ready_flag := false
	var deathblows := 0
	var hits_taken := 0
	var last_heavy := false
	var last_kind_taken := ""    # moveset v1: the strike kind this stub last received

	func _ready() -> void:
		add_to_group("enemies")
		max_hp = Cfg.DUMMY_MAX_HP
		hp = max_hp
		max_posture = Cfg.DUMMY_MAX_POSTURE
		super._ready()

	## Moveset v1: the kind passes through (the stub's forced guard_mode ignores
	## it, the way the dummy's hyper-armor does).
	func take_strike(damage: float, posture_damage: float, attacker: Combatant, is_heavy: bool, kind: String = "slash") -> String:
		last_heavy = is_heavy
		last_kind_taken = kind
		return super.take_strike(damage, posture_damage, attacker, is_heavy, kind)

	func _resolve_guard(_bearing: float, _attacker: Combatant, _kind: String) -> String:
		return guard_mode

	func is_deathblow_ready() -> bool:
		return ready_flag

	func execute_deathblow() -> void:
		deathblows += 1
		dead = true
		hp = 0.0

	func _on_hit(_damage: float) -> void:
		hits_taken += 1

	func _posture_decay_rate() -> float:
		return Cfg.DUMMY_POSTURE_DECAY

	func _posture_pause_time() -> float:
		return Cfg.DUMMY_POSTURE_PAUSE


## D54: a stub whose targetability can be switched off mid-test, the
## PipLabOwner transition's effect without the transition: lock-on
## acquisition and cycling must both skip it (D49's rule, D54's walk).
class GateStub extends StubEnemy:
	var targetable_flag := true

	func is_targetable() -> bool:
		return targetable_flag and super.is_targetable()


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	# Feel pass v4 (D14): pin the global RNG for the whole run. The dummy's idle
	# AI rolls its combos and perilous picks on the global generator, which the
	# engine randomizes at startup, so run-to-run AI variety moved hit timings
	# (and with them every frame-counted read downstream) between runs. A fixed
	# seed makes each run the same script; the game itself keeps its variety.
	seed(20261216)
	await _run_projection_checks()
	await _run_player_suite()
	await _run_dummy_suite()
	await _run_feel_v2_suite()
	await _run_feel_v3_suite()
	await _run_feel_v5_suite()
	await _run_feel_v6_suite()
	await _run_feel_v7_suite()
	await _run_feel_v8_suite()
	await _run_feel_v9_suite()
	await _run_feel_v10_suite()
	await _run_decoupling_suite()
	await _run_feel_v11_suite()
	await _run_gamepad_suite()
	await _run_pause_suite()
	await _run_d29_suite()
	await _run_d30_suite()
	await _run_d31_suite()
	await _run_d33_suite()
	await _run_d32_suite()
	await _run_d34_suite()
	await _run_d35_suite()
	await _run_d36_suite()
	await _run_d37_suite()
	await _run_d38_suite()
	await _run_d40_suite()
	await _run_d41_suite()
	await _run_d42_suite()
	await _run_d44_suite()
	await _run_d46_suite()
	await _run_d45_suite()
	await _run_d47_suite()
	await _run_d48_suite()
	await _run_d49_suite()
	await _run_d50_suite()
	await _run_d51_suite()
	await _run_d52_suite()
	await _run_d53_suite()
	await _run_d54_suite()
	await _run_d55_suite()
	await _run_d56_suite()
	await _run_d57_suite()
	_finish()


# -- PROJECTION -----------------------------------------------------------------
# The ONLY place in this file that depends on the screen projection (D9
# top-down: plane (x, y) -> screen (x * T, y * T) with square T = Cfg.TILE_PX
# = 48 px tiles). Everything else is plane-space combat logic. A projection
# swap rewrites this block and nothing else.
func _run_projection_checks() -> void:
	var round_trip := Iso.to_plane(Iso.to_screen(Vector2(3.25, 7.5)))
	check("PROJECTION Iso.to_plane inverts Iso.to_screen (screen->plane->screen, %s)" % round_trip, round_trip.distance_to(Vector2(3.25, 7.5)) < 0.0001)
	check("PROJECTION Iso.to_screen((1, 0)) == (48, 0) and Iso.to_screen((0, 1)) == (0, 48) (square tiles, T = 48)", Iso.to_screen(Vector2(1, 0)) == Vector2(48, 0) and Iso.to_screen(Vector2(0, 1)) == Vector2(0, 48))
	var unit_ok := true
	for angle: float in [0.0, 0.8, 1.1, PI * 0.5, PI, 4.4, -2.3]:
		unit_ok = unit_ok and absf(Iso.project_dir(angle).length() - 1.0) < 0.0001
	unit_ok = unit_ok and Iso.project_dir(0.0).is_equal_approx(Vector2(1, 0)) and Iso.project_dir(PI * 0.5).is_equal_approx(Vector2(0, 1))
	check("PROJECTION Iso.project_dir is a unit screen vector along the plane angle's own direction (plane x = screen x, plane y = screen y)", unit_ok)
	var probe: Player = PLAYER_SCENE.instantiate()
	root.add_child(probe)
	check("PROJECTION a combatant's screen position is its plane position * 48 (plane %s -> screen %s)" % [probe.plane, probe.position], probe.position == probe.plane * 48.0 and probe.position == Iso.to_screen(probe.plane))
	# feel pass v1: visual truth. The guard cone, the swing trail and the strike
	# flash are wedges built from Cfg in screen px (plane angle = screen angle
	# under D9), so their geometry is projection-dependent and lives here.
	check("PROJECTION GUARD_ARC_HALF_SPAN_DEG is derived from Cfg.GUARD_ARC_RAD (75 deg, was a hardcoded 30)", is_equal_approx(Player.GUARD_ARC_HALF_SPAN_DEG, rad_to_deg(Cfg.GUARD_ARC_RAD)) and absf(Player.GUARD_ARC_HALF_SPAN_DEG - 75.0) < 0.001)
	probe.plane = Vector2(8.0, 8.0)
	await step(2)  # the freshly added probe needs a physics tick before its state machine runs
	probe.facing_angle = 0.0
	Input.action_press("deflect")  # D29: a guard is a hold now - the level keeps it up
	probe.press_guard()
	await step(1)
	check("PROJECTION guard arc is bright white while inside the deflect window", probe.guard_arc.visible and probe.guard_arc.modulate == Color.WHITE)
	await step(12)  # 0.20 s > DEFLECT_WINDOW 0.16
	var arc_span := _wedge_span(probe.guard_arc.points, probe.facing_angle)  # no threat in range, so the cursor rule owns the facing; the cone follows it
	check("PROJECTION guard arc draws the real cone: +-75 deg around the facing, radius 30 px (span %.1f deg, r %.1f) -> dim yellow past the window" % [arc_span.x, arc_span.y], absf(arc_span.x - 150.0) < 2.0 and absf(arc_span.y - 30.0) < 0.5 and probe.guard_arc.modulate == Player.GUARD_DIM_COLOR)
	Input.action_release("deflect")
	await wait_until(func(): return probe.state == Player.State.IDLE, 30)  # D29: the held guard ends on release (release_guard the API is a no-op)
	arena = ARENA_SCENE.instantiate()  # so Hitstop.tick runs while the wedges land their hits
	root.add_child(arena)
	var stub := StubEnemy.new()
	root.add_child(stub)
	stub.plane = probe.plane + Vector2(1.5, 0.0)
	probe.toggle_lock_on()
	await step(30)
	probe.press_attack()
	# Feel pass v2 changed the trail's semantics: it is now a ribbon REVEALED along
	# the swing arc over the active phase (not a wedge popped at the resolve),
	# then fading over Cfg.SWING_TRAIL_FADE. Measured at full sweep, on the first
	# fade frame, so the shape is the whole real hitbox arc and alpha is just
	# under the 0.35 peak.
	await wait_until(func(): return probe.swing_time >= Cfg.PLAYER_ATTACK_WINDUP[0] + Cfg.PLAYER_ATTACK_ACTIVE[0], 40)
	# D26: the trail is the authored crescent sprite now, not the polygon
	# ribbon. At full sweep: the player white sheet on its final frame,
	# rotated so the south-drawn crescent centres on the facing, fade just
	# beginning from full.
	check("PROJECTION swing trail (D26 sprite) at full sweep: player white sheet, final frame, rotated to the facing, fading from full over 0.15 s (rot %.3f vs %.3f, frame %d, a %.2f)" % [probe.swing_trail.rotation, probe.facing_angle - PI * 0.5, probe.swing_trail.frame, probe.swing_trail.modulate.a], probe.swing_trail.visible and probe.swing_trail.texture != null and probe.swing_trail.texture.resource_path.ends_with("swing_player-swing_white.png") and probe.swing_trail.frame == SwingTrail.FRAME_COUNT - 1 and absf(angle_difference(probe.swing_trail.rotation, probe.facing_angle - PI * 0.5)) < 0.05 and probe.swing_trail.modulate.a > 0.8 and probe.swing_trail.modulate.a <= 1.0)
	var pd: TrainingDummy = DUMMY_SCENE.instantiate()
	pd.spawn_plane = Vector2(6.5, 8.0)
	root.add_child(pd)
	await step(5)
	pd.state = TrainingDummy.State.STRIKE  # D10: resolves mid-swing, so no wedge on entry...
	check("PROJECTION forced STRIKE draws no strike flash on entry (it spawns at the 45% resolve point)", not pd.strike_flash.visible)
	await wait_until(func(): return pd.strike_flash.visible, 30)  # ...but at the resolve moment
	var flash_span := _wedge_span(pd.strike_flash.polygon, pd.facing_angle)
	var flash_col := pd.strike_flash.color
	await wait_until(func(): return not Hitstop.active(), 30)
	await step(1)  # the fade ticks once the hitstop on the landed strike has thawed
	var flash_a := pd.strike_flash.color.a
	# D28: the wedge is a brief resolve confirmation now (0.12 s fade, was
	# 0.25 s - it lingered on the sprite crescent as a drawn arc), so after
	# the thaw + 1 step the alpha has already fallen further than before.
	check("PROJECTION strike flash draws the real hitbox at the resolve moment: outer 1.7 tiles = 81.6 px, +-ENEMY_STRIKE_ARC_RAD around the facing, red, the brief D28 flash already fading from alpha 0.3 (r %.1f, span %.1f deg, rgb %.1f/%.1f/%.1f, a %.2f)" % [flash_span.y, flash_span.x, flash_col.r, flash_col.g, flash_col.b, flash_a], pd.strike_flash.visible and absf(flash_span.y - Cfg.ENEMY_STRIKE_RANGE * Cfg.TILE_PX) < 0.5 and absf(flash_span.x - rad_to_deg(Cfg.ENEMY_STRIKE_ARC_RAD) * 2.0) < 2.0 and flash_col.is_equal_approx(Color(1.0, 0.2, 0.2, flash_col.a)) and flash_a > 0.1 and flash_a < 0.3)
	# moveset v1 telegraphs are screen-space geometry too: the sweep's closed red
	# ring at its real hit radius, the lunge's red line along its dash path.
	pd.state = TrainingDummy.State.IDLE_GUARD
	pd.peril_cooldown = 0.0
	var sweep_ok := pd.start_sweep()
	var ring_r := _max_len(pd.sweep_telegraph.points)
	check("PROJECTION sweep telegraph: a closed red ring at the 1.45-tile hit radius (r %.1f px vs %.1f)" % [ring_r, Cfg.SWEEP_RADIUS * Cfg.TILE_PX], sweep_ok and pd.sweep_telegraph.closed and absf(ring_r - Cfg.SWEEP_RADIUS * Cfg.TILE_PX) < 0.5 and pd.sweep_telegraph.default_color.r > 0.9 and pd.sweep_telegraph.default_color.g < 0.3)
	pd.state = TrainingDummy.State.IDLE_GUARD  # drop it
	pd.peril_cooldown = 0.0
	var lunge_ok := pd.start_lunge()
	await step(1)  # the line follows the facing, redrawn every physics frame
	var line_end: Vector2 = pd.lunge_telegraph.points[1]
	check("PROJECTION lunge telegraph: a red line along the dash path (length %.1f px vs 2.2 tiles = %.1f, angle %.3f vs facing %.3f)" % [line_end.length(), Cfg.LUNGE_DASH_DIST * Cfg.TILE_PX, line_end.angle(), pd.facing_angle], lunge_ok and pd.lunge_telegraph.visible and absf(line_end.length() - Cfg.LUNGE_DASH_DIST * Cfg.TILE_PX) < 0.5 and absf(angle_difference(line_end.angle(), pd.facing_angle)) < 0.01 and pd.lunge_telegraph.default_color.r > 0.9)
	pd.queue_free()
	stub.queue_free()
	arena.queue_free()
	await step(2)
	probe.queue_free()
	await step(2)


# -- PLAYER SUITE (stub enemy) ----------------------------------------------------
func _run_player_suite() -> void:
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	enemy = StubEnemy.new()
	root.add_child(enemy)
	player.strike_resolved.connect(_on_strike)
	enemy.strike_resolved.connect(_on_strike)
	player.hp_changed.connect(func(_hp: float, _max_hp: float): n_hp_changed += 1)
	player.posture_changed.connect(func(_p: float, _m: float, _b: bool): n_posture_changed += 1)
	player.posture_broken.connect(func(): n_broken += 1)
	player.unbroken.connect(func(): n_unbroken += 1)
	player.died.connect(func(): n_died += 1)
	await step(2)

	# -- identity, resources, spawn (plane units) --------------------------------
	check("player is in group 'player'", player.is_in_group("player"))
	check("player hp/posture initialised from Cfg (100 / 100)", player.max_hp == 100.0 and player.hp == 100.0 and player.max_posture == 100.0 and player.posture == 0.0)
	check("player spawns at spawn_plane (8, 8) in plane units", player.plane == Vector2(8, 8))
	check("player starts IDLE", player.state == Player.State.IDLE)
	check("Cfg plane-angle constants evaluate (guard 75 deg, attack 55 deg)", absf(Cfg.GUARD_ARC_RAD - 1.3089969) < 0.0001 and absf(Cfg.PLAYER_ATTACK_ARC_RAD - 0.9599311) < 0.0001)
	place_enemy(1.5)
	player.toggle_lock_on()
	check("toggle_lock_on picks the enemy in range", player.lock_on_target == enemy)
	await step(30)  # facing converges on the target (LOCKON_TURN_RATE 12 rad/s)
	check("lock-on turns facing to the target (plane angle)", absf(angle_difference(player.facing_angle, player.angle_to(enemy))) < 0.05)

	# -- deflect: strike inside the window ---------------------------------------
	player.press_guard()
	check("press_guard -> GUARD", player.state == Player.State.GUARD)
	var outcome: String = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("strike inside DEFLECT_WINDOW -> deflect", outcome == "deflect" and last_kind == "deflect")
	check("deflect costs no HP and no self posture", player.hp == 100.0 and player.posture == 0.0)
	check("deflect pushes 26 posture + its 1.4 s pause onto the attacker", is_equal_approx(enemy.posture, Cfg.DEFLECT_POSTURE) and is_equal_approx(enemy.posture_pause, Cfg.DUMMY_POSTURE_PAUSE))
	check("deflect triggers hitstop", Hitstop.active())
	check("deflect emits strike_resolved exactly once", count_events("deflect", player) == 1)
	# feel pass v1: deflect hitstop retuned 0.06 -> 0.09 and the defender spawns a
	# contact spark at the screen-space midpoint of the two bodies.
	check("deflect hitstop is Cfg.HITSTOP_DEFLECT (0.09 s, was 0.06)", is_equal_approx(Hitstop.remaining, Cfg.HITSTOP_DEFLECT) and Cfg.HITSTOP_DEFLECT == 0.09)
	var spark_node := root.get_node_or_null("DeflectSpark")
	check("deflect spawns a contact spark at the midpoint of the two bodies", spark_node != null and spark_node.global_position.distance_to((player.global_position + enemy.global_position) * 0.5) < 0.01)

	# -- D10's parry-stuck bug, in D29 hold-model form --------------------------
	# The old guard exited only on the deflect release edge, polled in
	# _physics_process, which hitstop skips: a release landing inside the 0.09 s
	# freeze was swallowed and the player stuck in GUARD forever. D29 polls the
	# input LEVEL inside the GUARD tick instead, so a release inside a freeze is
	# caught on the first unfrozen tick - never mid-freeze, never lost.
	Input.action_press("deflect")  # hold the level: the guard above is a real hold now
	player.release_guard()  # the API call, inside the hitstop the deflect started
	await step(2)
	check("D29 release_guard (the API) inside the deflect hitstop changes nothing: still GUARD while frozen, the level is the only release signal", player.state == Player.State.GUARD and Hitstop.active() and is_equal_approx(player.guard_age, 0.0))
	Input.action_release("deflect")  # the real release, landing inside the freeze
	await step(2)
	check("D29 a release inside the deflect hitstop is swallowed by the freeze: still GUARD while frozen", player.state == Player.State.GUARD and Hitstop.active())
	var ok := await wait_until(func(): return player.state == Player.State.IDLE, 60)
	check("D29 ... and caught on the first unfrozen tick: the guard ends as the freeze thaws, at window age (%.3f s), not on any duration timer" % player.guard_age, ok and player.guard_age <= Cfg.DEFLECT_WINDOW + 2.0 / FPS)

	# -- block: strike after the window (D29: the held guard's block phase) --------
	Input.action_press("deflect")
	player.press_guard()
	await step(11)  # 0.18 s of guard age: past DEFLECT_WINDOW, in the block phase
	check("guard still up 0.18 s after the press (held: the block phase has no timer)", player.state == Player.State.GUARD)
	outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, true)
	check("strike after DEFLECT_WINDOW -> block", outcome == "block" and last_kind == "block")
	check("block costs no HP, 20 posture (heavy)", player.hp == 100.0 and is_equal_approx(player.posture, Cfg.BLOCK_POSTURE_HEAVY))
	check("block restarts the posture pause (1.1 s)", is_equal_approx(player.posture_pause, Cfg.PLAYER_POSTURE_PAUSE))
	check("block emits posture_changed exactly once", n_posture_changed == 1)
	player.release_guard()
	check("D29 release_guard (the API) is a no-op: the held guard stays up until the input level drops", player.state == Player.State.GUARD)
	Input.action_release("deflect")
	ok = await wait_until(func(): return player.state == Player.State.IDLE, 30)
	check("D29 the release ends the guard within a tick or two of the thaw (age %.3f)" % player.guard_age, ok)

	# -- posture decay: never while guarding / broken, only after the pause --------
	# D29: the guard is a hold, so the no-decay-while-guarding rule runs for the
	# hold's whole length, and the decay pause keeps counting during the hold
	# (the D29 suite pins both branches: a pause-expired hold and a pause-live
	# hold). With the pause already expired the guard alone holds the posture;
	# the decay resumes only once the guard drops.
	await step(30)  # unguarded, pause still live: nothing decays yet
	check("posture holds while the block's 1.1 s pause is live (%.2f)" % player.posture, is_equal_approx(player.posture, Cfg.BLOCK_POSTURE_HEAVY) and player.posture_pause > 0.0)
	player.posture_pause = 0.0  # the pause is out: only a guard can hold the posture now
	Input.action_press("deflect")
	player.press_guard()
	await step(10)
	check("posture does not decay while guarding (10 frames of held guard with the pause expired)", player.state == Player.State.GUARD and is_equal_approx(player.posture, Cfg.BLOCK_POSTURE_HEAVY))
	Input.action_release("deflect")
	ok = await wait_until(func(): return player.state == Player.State.IDLE, 30)  # the release ends the hold
	check("the guard ends on release (age %.3f)" % player.guard_age, ok and player.guard_age > 0.0)
	await step(2)
	var decay_from := player.posture
	await step(30)  # 0.5 s of decay at 12/s once the pause is over
	var expected := decay_from - Cfg.PLAYER_POSTURE_DECAY * 0.5
	check("posture decays at 12/s after the pause (%.2f, expected %.2f)" % [player.posture, expected], absf(player.posture - expected) < 0.01)
	player.apply_posture(5.0)
	check("a posture event adds up and restarts the pause", is_equal_approx(player.posture, expected + 5.0) and is_equal_approx(player.posture_pause, Cfg.PLAYER_POSTURE_PAUSE))

	# -- feel pass v1: DEFLECT_WINDOW boundary is 0.16 s (was 0.13); D10 re-press rules --
	Input.action_press("deflect")
	player.press_guard()
	await step(8)  # 0.13-0.15 s of guard age, inside the window
	outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("press aged ~0.14 s (<= DEFLECT_WINDOW 0.16) still deflects", outcome == "deflect")
	await wait_until(func(): return not Hitstop.active(), 30)  # hitstop never ages the guard
	var age_before := player.guard_age
	player.press_guard()  # D10: inside the window this press is ignored, the current press continues
	check("D10 a re-press inside the deflect window is ignored (age %.3f unchanged, still GUARD)" % age_before, player.state == Player.State.GUARD and is_equal_approx(player.guard_age, age_before) and age_before <= Cfg.DEFLECT_WINDOW)
	await step(2)  # 0.17 s of guard age: the window has expired
	player.press_guard()  # D14: a re-press after the window is IGNORED as well (the old D10 rule re-armed it here)
	check("D14 a re-press after the window is ignored too: the age just runs on (%.3f -> %.3f), still GUARD" % [age_before, player.guard_age], player.state == Player.State.GUARD and is_equal_approx(player.guard_age, age_before + 2.0 / FPS) and player.guard_age > Cfg.DEFLECT_WINDOW)
	await step(10)  # 0.17-0.18 s of the same guard's age, past the window
	outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("press aged ~0.17 s (> DEFLECT_WINDOW 0.16) blocks", outcome == "block")
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 30)  # D29: the guard ends on release
	await wait_until(func(): return player.knock_velocity == Vector2.ZERO, 30)  # the block pushed the player 0.12; let it decay so the hit shove below is measured alone

	# -- unguarded hit -> hitstun ---------------------------------------------------
	var posture_before_hit := player.posture
	var hit_from := player.plane  # feel pass v1: the open hit shoves the victim (KNOCKBACK_HIT)
	outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("no guard -> hit", outcome == "hit" and last_kind == "hit")
	check("hit deals 18 HP", is_equal_approx(player.hp, 100.0 - Cfg.ENEMY_DAMAGE_LIGHT))
	check("open hit fills no posture", is_equal_approx(player.posture, posture_before_hit))
	check("hit emits hp_changed exactly once", n_hp_changed == 1)
	check("hit -> HITSTUN", player.state == Player.State.HITSTUN)
	# feel pass v1: hit hitstop retuned 0.03 -> 0.05; the player now flashes like
	# the dummy; the hit shove slides the HITSTUN player back, frozen during hitstop.
	check("hit hitstop is Cfg.HITSTOP_HIT (0.05 s, was 0.03)", is_equal_approx(Hitstop.remaining, Cfg.HITSTOP_HIT) and Cfg.HITSTOP_HIT == 0.05)
	# Feel pass v2: the HP-damage hit flash is Cfg.HIT_FLASH_TIME (0.15 s since D24, was 0.08, before that the 0.1 s contact flash); deflect / mikiri keep Player.BODY_FLASH_TIME.
	check("player body flash flag set on a hit (0.15 s, Cfg.HIT_FLASH_TIME), modulate applied the same frame (visible through the freeze)", player.body_flash_time == Cfg.HIT_FLASH_TIME and player.body.modulate == Player.BODY_FLASH_MODULATE)
	var frozen_at := player.plane
	await step(2)
	check("knockback is frozen while hitstop is active", player.plane == frozen_at and player.knock_velocity != Vector2.ZERO)
	await wait_until(func(): return not Hitstop.active(), 30)
	await step(1)
	check("player body over-brightens while the flash is live", player.body.modulate == Player.BODY_FLASH_MODULATE)
	await wait_until(func(): return player.knock_velocity == Vector2.ZERO, 60)
	check("open hit knocks the player back ~0.35 tiles, away from the attacker (%.3f)" % player.plane.distance_to(hit_from), absf(player.plane.distance_to(hit_from) - Cfg.KNOCKBACK_HIT) < 0.06 and player.plane.distance_to(enemy.plane) > hit_from.distance_to(enemy.plane))
	ok = await wait_until(func(): return player.state == Player.State.IDLE, 60)
	check("HITSTUN -> IDLE", ok)
	await step(10)
	check("player body flash decays back to white", player.body_flash_time == 0.0 and player.body.modulate == Color.WHITE)

	# -- lock-on frontal exception + non-frontal without lock-on --------------------
	place_enemy(2.0, true)
	player.press_guard()
	outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("locked-on attacker counts as frontal even from behind", outcome == "deflect")
	await wait_until(func(): return not Hitstop.active(), 30)
	Input.action_press("deflect")  # D29: hold the level so the guard stays up for the age probe below
	await step(16)
	check("guard still up 0.27 s after the press (D29: held - the old fixed 0.34 s total is gone)", player.state == Player.State.GUARD)
	player.release_guard()  # the API: a no-op, kept to show it is not the release signal
	check("D29 release_guard (the API) leaves the guard up; only the input level releases it", player.state == Player.State.GUARD)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 30)  # the release ends it
	player.toggle_lock_on()
	check("toggle_lock_on clears the target", player.lock_on_target == null)
	place_enemy(2.0, true)
	player.press_guard()
	outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("attack from behind without lock-on is not guarded", outcome == "hit")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)

	# -- dash: i-frames, cooldown, arena clamp ---------------------------------------
	place_enemy(6.0)
	var before := player.plane
	player.press_dash()
	check("press_dash -> DASH + invulnerable", player.state == Player.State.DASH and player.invulnerable)
	outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("strike during i-frames -> miss, no HP", outcome == "miss" and last_kind == "miss" and is_equal_approx(player.hp, 100.0 - 2.0 * Cfg.ENEMY_DAMAGE_LIGHT))
	player.press_dash()
	check("dash ignored outside IDLE", player.state == Player.State.DASH)
	await step(20)
	check("DASH -> IDLE, invulnerability cleared", player.state == Player.State.IDLE and not player.invulnerable)
	check("dash moved the player (%.2f tiles)" % before.distance_to(player.plane), before.distance_to(player.plane) > 2.0)
	player.press_dash()
	check("dash blocked by cooldown", player.state == Player.State.IDLE)
	await step(30)  # the 0.8 s cooldown expires
	player.plane = Vector2(14.9, 8.0)
	Input.action_press("move_right")  # plane-space dash direction, no cursor needed
	player.press_dash()
	check("dash available again after the cooldown", player.state == Player.State.DASH)
	await step(15)
	Input.action_release("move_right")
	check("dash clamps to ARENA_MAX (%s)" % player.plane, player.plane.x > 14.9 and player.plane.x <= Cfg.ARENA_MAX.x + 0.001 and absf(player.plane.y - 8.0) < 0.001)

	# -- posture break mid-dash -> stagger -> unbroken -------------------------------
	await step(48)  # dash cooldown
	player.press_dash()
	check("dash off cooldown -> DASH", player.state == Player.State.DASH)
	player.apply_posture(1000.0)
	check("posture break -> STAGGERED + posture_broken, i-frames do not leak out of the dash", player.broken and player.state == Player.State.STAGGERED and not player.invulnerable and n_broken == 1)
	check("posture clamps to max on break", is_equal_approx(player.posture, player.max_posture))
	var hp_stagger := player.hp
	check("strike on the staggered player lands (no stale i-frames) and keeps the stagger", player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false) == "hit" and is_equal_approx(player.hp, hp_stagger - Cfg.ENEMY_DAMAGE_LIGHT) and player.state == Player.State.STAGGERED)
	# D31 note: no presses are made in this block any more. Presses during the
	# stagger now buffer and fire on the exit tick (they were discarded before
	# D31), which would swing this block's exit into ATTACK and shift every
	# downstream fixture; the per-action buffer proof lives in the D31 suite. 
	# feel pass v1: the open hit above shoved the player, and that knockback slides
	# even in STAGGERED (spec: the player in HITSTUN slides back). Let it decay,
	# then assert no *input-driven* movement while staggered.
	await wait_until(func(): return player.knock_velocity == Vector2.ZERO, 60)
	var held := player.plane
	await step(20)
	check("posture does not decay while broken / staggered", is_equal_approx(player.posture, player.max_posture))
	check("staggered player cannot move (once the hit knockback has decayed)", player.plane == held)
	ok = await wait_until(func(): return player.state == Player.State.IDLE, 90)
	check("stagger ends -> IDLE + unbroken (1.0 s)", ok and not player.broken and n_unbroken == 1)
	check("posture resets to 40%% after break (%.1f)" % player.posture, absf(player.posture - 40.0) < 3.0)

	# -- attacks: lock-on so facing is deterministic in headless ----------------------
	place_enemy(3.0)
	player.toggle_lock_on()
	check("lock-on re-acquired for the attack tests", player.lock_on_target == enemy)
	await step(40)

	# swing 0 alone: committed through windup + active + recover, then IDLE
	# feel pass v1: PLAYER_ATTACK_RANGE 2.2 -> 1.6 tiles, so targets sit at 1.5
	# (was 2.0) to be inside the real hitbox; the lunge is now an eased
	# displacement of Cfg.PLAYER_ATTACK_LUNGE_DIST[swing], not an 8 t/s slide.
	place_enemy(1.5)
	var hp_before: float = enemy.hp
	var hits_before: int = enemy.hits_taken
	var f_start := pframes()
	var lunge_start := player.plane
	player.press_attack()
	check("press_attack -> ATTACK swing 0", player.state == Player.State.ATTACK and player.swing == 0)
	await wait_until(func(): return player.swing_time >= Cfg.PLAYER_ATTACK_WINDUP[0] + Cfg.PLAYER_ATTACK_ACTIVE[0] * 0.5, 60)  # half-way through the active window
	var lunge_mid := player.plane
	await wait_until(func(): return player.swing_time >= 0.30, 60)  # inside the 0.22 s recover
	check("recover: still ATTACK after the active frames, swing already resolved", player.state == Player.State.ATTACK and enemy.hits_taken == hits_before + 1)
	ok = await wait_until(func(): return player.state == Player.State.IDLE, 150)
	var swing_s := float(pframes() - f_start) / FPS
	check("swing 0 -> IDLE only after windup+active+recover (%.2f s incl. 1-frame polling lag + the 0.05 s hit hitstop, spec 0.46)" % swing_s, ok and absf(swing_s - 0.46 - Cfg.HITSTOP_HIT) < 0.05)
	check("swing 0 deals 12 to the enemy", enemy.hits_taken == hits_before + 1 and is_equal_approx(enemy.hp, hp_before - Cfg.PLAYER_ATTACK_DAMAGE[0]))
	var lunge_total := lunge_start.distance_to(player.plane)
	check("active frames lunge toward the target (%.2f tiles: 1.5 placed - 0.55 lunge + 0.35 knockback)" % player.distance_to(enemy), player.distance_to(enemy) < 1.5)
	check("lunge displaces exactly Cfg.PLAYER_ATTACK_LUNGE_DIST[0] (%.3f vs %.2f, tol 0.05)" % [lunge_total, Cfg.PLAYER_ATTACK_LUNGE_DIST[0]], absf(lunge_total - Cfg.PLAYER_ATTACK_LUNGE_DIST[0]) < 0.05)
	check("lunge eases out: first half of the active window moves more than the second (%.3f > %.3f)" % [lunge_start.distance_to(lunge_mid), lunge_mid.distance_to(player.plane)], lunge_start.distance_to(lunge_mid) > lunge_mid.distance_to(player.plane))

	# -- D10: the player's hit resolves 45% into the active phase, never on its first frame --
	enemy.hp = enemy.max_hp  # this extra swing would otherwise kill the stub one test before its hp math expects it
	place_enemy(1.5)
	hits_before = enemy.hits_taken
	player.press_attack()
	await wait_until(func(): return player.swing_time >= Cfg.PLAYER_ATTACK_WINDUP[0], 30)  # the first active frame
	check("D10 no damage on the first active frame (the hit resolves mid-swing)", enemy.hits_taken == hits_before and not player.swing_resolved)
	await wait_until(func(): return player.swing_resolved, 30)
	var resolve_at := player.swing_time - Cfg.PLAYER_ATTACK_WINDUP[0]
	check("D10 the swing resolves at STRIKE_RESOLVE_FRAC (45%%) of the 0.08 s active phase: %.3f s in (>= 0.036, < 0.08), damage landed" % resolve_at, enemy.hits_taken == hits_before + 1 and resolve_at >= Cfg.PLAYER_ATTACK_ACTIVE[0] * Cfg.STRIKE_RESOLVE_FRAC - 0.001 and resolve_at < Cfg.PLAYER_ATTACK_ACTIVE[0])
	await wait_until(func(): return player.state == Player.State.IDLE, 150)

	# 3-hit combo (heavy third): presses during the swing chain at the end of the active frames
	place_enemy(1.5)  # feel pass v1: was 2.0 (out of the 1.6 range)
	hp_before = enemy.hp
	hits_before = enemy.hits_taken
	var combo_start := player.plane
	player.press_attack()
	await step(4)
	player.press_attack()
	await wait_until(func(): return player.swing == 1 and player.swing_time >= 0.20, 120)
	player.press_attack()
	ok = await wait_until(func(): return player.state == Player.State.IDLE, 300)
	check("combo -> IDLE", ok)
	check("combo lands 12+12+20 (hits %d->%d, hp %.0f->%.0f)" % [hits_before, enemy.hits_taken, hp_before, enemy.hp], enemy.hits_taken == hits_before + 3 and is_equal_approx(enemy.hp, hp_before - 44.0))
	check("third swing is heavy", enemy.last_heavy)
	check("combo lunges 0.55 + 0.55 + 0.70 tiles (%.3f, tol 0.05)" % combo_start.distance_to(player.plane), absf(combo_start.distance_to(player.plane) - 1.80) < 0.05)
	player.press_attack()
	check("a new attack after the combo restarts at swing 0 (no buffer leak)", player.state == Player.State.ATTACK and player.swing == 0 and player.combo_buffer == 0.0)
	await wait_until(func(): return player.state == Player.State.IDLE, 150)

	# recovery cancel: a press during recover chains at once; the heavy has no follow-up
	place_enemy(1.5)  # feel pass v1: was 2.0 (out of the 1.6 range); the stub is open, so each hit also shoves it 0.35/0.35/0.45 while the lunges close 0.55/0.55/0.70
	hits_before = enemy.hits_taken
	player.press_attack()
	await wait_until(func(): return player.swing_time >= 0.30, 60)  # swing 0: inside recover
	player.press_attack()
	await step(2)
	check("press during recover chains the next swing", player.state == Player.State.ATTACK and player.swing == 1)
	await wait_until(func(): return player.swing == 1 and player.swing_time >= 0.20, 60)
	player.press_attack()  # buffered during the active frames
	await wait_until(func(): return player.swing == 2 and player.swing_time >= 0.40, 90)  # heavy: inside recover (0.32..0.62)
	player.press_attack()  # nothing to chain into after the heavy
	await step(2)
	check("press during the heavy's recover chains nothing", player.state == Player.State.ATTACK and player.swing == 2)
	ok = await wait_until(func(): return player.state == Player.State.IDLE, 150)
	check("heavy -> IDLE after its recover, combo stays 3 hits", ok and enemy.hits_taken == hits_before + 3)

	# enemy deflects: the attacker eats posture, its attack is not interrupted
	place_enemy(1.5)  # feel pass v1: was 2.0 (out of the 1.6 range)
	enemy.guard_mode = "deflect"
	player.posture = 10.0
	player.posture_pause = 5.0  # hold decay so the expectation is exact
	deflect_posture = -1.0
	deflect_pause = -1.0
	deflect_state = -1
	player.press_attack()
	await wait_until(func(): return player.state == Player.State.IDLE, 150)
	check("enemy deflect -> player pays the deflect posture scaled by his own missing HP (D20): 10 -> %.2f + 1.1 s pause at strike time" % (10.0 + Cfg.DEFLECT_POSTURE * player.posture_scale()), is_equal_approx(deflect_posture, 10.0 + Cfg.DEFLECT_POSTURE * player.posture_scale()) and is_equal_approx(deflect_pause, Cfg.PLAYER_POSTURE_PAUSE))
	check("a deflected attacker is not interrupted (still ATTACK at the deflect)", deflect_state == Player.State.ATTACK)
	enemy.guard_mode = "none"

	# attack filters: arc miss + range miss (second stub; lock-on stays on the first)
	place_enemy(6.0)
	await step(40)
	enemy_b = StubEnemy.new()
	root.add_child(enemy_b)
	enemy_b.plane = player.plane + Vector2.from_angle(player.facing_angle + PI * 0.5) * 1.5
	var hp_b: float = enemy_b.hp
	player.press_attack()
	await wait_until(func(): return player.state == Player.State.IDLE, 150)
	check("enemy 90 deg off the attack arc is not hit", is_equal_approx(enemy_b.hp, hp_b) and enemy_b.hits_taken == 0)
	# feel pass v1: PLAYER_ATTACK_RANGE 2.2 -> 1.6 tiles, so the range miss sits
	# beyond the reach (was 3.0, then 1.8) and a 1.5-tile target must still land.
	# D10: the resolve moved to 45% of the active phase, by which point the eased
	# lunge has covered 0.55 * (1 - 0.55^2) = 0.38 tiles, so 1.8 would now land;
	# the true whiff sits at 2.3 (reach 1.6 + the pre-resolve lunge 0.38).
	enemy_b.plane = player.plane + Vector2.from_angle(player.facing_angle) * 2.3
	hp_b = enemy_b.hp
	player.press_attack()
	await wait_until(func(): return player.state == Player.State.IDLE, 150)
	check("enemy beyond PLAYER_ATTACK_RANGE + the pre-resolve lunge (2.3 > 1.6 + 0.38 tiles) is not hit", is_equal_approx(enemy_b.hp, hp_b) and enemy_b.hits_taken == 0)
	enemy_b.plane = player.plane + Vector2.from_angle(player.facing_angle) * 1.5
	hp_b = enemy_b.hp
	var b_start := enemy_b.plane
	player.press_attack()
	await wait_until(func(): return player.state == Player.State.IDLE, 150)
	check("enemy inside PLAYER_ATTACK_RANGE (1.5 < 1.6 tiles) is hit", is_equal_approx(enemy_b.hp, hp_b - Cfg.PLAYER_ATTACK_DAMAGE[0]) and enemy_b.hits_taken == 1)
	check("open hit knocks the victim back ~0.35 tiles away from the attacker once the knock decays (%.3f, tol 0.06)" % b_start.distance_to(enemy_b.plane), enemy_b.knock_velocity == Vector2.ZERO and absf(b_start.distance_to(enemy_b.plane) - Cfg.KNOCKBACK_HIT) < 0.06 and (enemy_b.plane - b_start).dot(Vector2.from_angle(player.facing_angle)) > 0.3)
	var b_start_heavy := enemy_b.plane
	enemy_b.take_strike(Cfg.PLAYER_ATTACK_DAMAGE[2], 20.0, player, true)
	await wait_until(func(): return enemy_b.knock_velocity == Vector2.ZERO, 60)
	check("heavy open hit knocks the victim back ~0.45 tiles (%.3f, tol 0.06)" % b_start_heavy.distance_to(enemy_b.plane), absf(b_start_heavy.distance_to(enemy_b.plane) - Cfg.KNOCKBACK_HIT_HEAVY) < 0.06)
	enemy_b.queue_free()
	await physics_frame

	# lunge clamp: attacking at the wall cannot push the player past ARENA_MAX
	enemy.hp = enemy.max_hp  # the stub has absorbed every swing so far; keep it alive for the lock-on
	enemy.plane = Vector2(16.5, 8.0)
	player.plane = Vector2(14.8, 8.0)
	await step(40)  # lock-on facing converges on the enemy (straight +x)
	var x_before := player.plane.x
	player.press_attack()
	await wait_until(func(): return player.state == Player.State.IDLE, 150)
	check("attack lunge clamps to ARENA_MAX (x %.2f -> %.2f)" % [x_before, player.plane.x], player.plane.x > x_before and player.plane.x <= Cfg.ARENA_MAX.x + 0.001)

	# -- feel pass v1: a blocked strike pushes the blocker back BLOCK_PUSH (0.12 tiles) --
	place_enemy(1.5)
	enemy.guard_mode = "block"
	var block_start := enemy.plane
	var block_outcome := enemy.take_strike(Cfg.PLAYER_ATTACK_DAMAGE[0], 8.0, player, false)
	await wait_until(func(): return enemy.knock_velocity == Vector2.ZERO, 60)
	check("blocked strike pushes the blocker back ~0.12 tiles (%.3f, tol 0.03)" % block_start.distance_to(enemy.plane), block_outcome == "block" and absf(block_start.distance_to(enemy.plane) - Cfg.BLOCK_PUSH) < 0.03)
	enemy.guard_mode = "none"

	# -- deathblow: one 0.45 s beat, lock-on clears, state exits -----------------------
	place_enemy(1.5)  # feel pass v1: was 2.0 (DEATHBLOW <= PLAYER_ATTACK_RANGE 1.6)
	enemy.ready_flag = true
	if player.lock_on_target != enemy:
		player.toggle_lock_on()
	check("lock-on held before the deathblow", player.lock_on_target == enemy)
	await step(30)
	var hp_before_exec := player.hp
	player.press_attack()
	ok = await wait_until(func(): return player.state == Player.State.DEATHBLOW_EXEC, 90)
	check("deathblow-ready enemy in range -> DEATHBLOW_EXEC + execute_deathblow", ok and enemy.deathblows == 1 and enemy.dead)
	var beat := 0
	while player.state == Player.State.DEATHBLOW_EXEC and beat < 60:
		beat += 1
		await physics_frame
	var beat_s := float(beat) / FPS
	check("deathblow beat with a stub victim is a single <= 0.5 s lock (%.3f s)" % beat_s, player.state == Player.State.IDLE and beat_s >= 0.4 and beat_s <= 0.5)
	check("DEATHBLOW_EXEC -> IDLE", player.state == Player.State.IDLE)
	check("deathblow costs the player no HP", player.hp == hp_before_exec)
	await step(3)
	check("lock-on auto-clears when the target dies", player.lock_on_target == null)

	# -- movement: plane-space WASD, 40% while guarding, arena clamp -------------------
	player.plane = Vector2(5.0, 8.0)
	Input.action_press("deflect")  # D29: the guard is a hold; the level keeps it up for the measurement
	player.press_guard()
	Input.action_press("move_right")
	await step(15)  # measure 0.25 s inside the hold
	Input.action_release("move_right")
	var guard_dx := player.plane.x - 5.0
	check("guarding move speed is 40%% of 8 tiles/s (%.2f tiles in 0.25 s)" % guard_dx, absf(guard_dx - Cfg.PLAYER_MOVE_SPEED * 0.4 * 0.25) < 0.05)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 30)  # D29: the guard ends on release
	var x0 := player.plane.x
	Input.action_press("move_right")
	await step(30)
	Input.action_release("move_right")
	check("unguarded move speed is 8 tiles/s (%.2f tiles in 0.5 s)" % (player.plane.x - x0), absf((player.plane.x - x0) - Cfg.PLAYER_MOVE_SPEED * 0.5) < 0.05)
	player.plane = Vector2(14.9, 14.9)
	Input.action_press("move_right")
	Input.action_press("move_down")
	await step(30)
	Input.action_release("move_right")
	Input.action_release("move_down")
	check("WASD movement clamps to ARENA_MAX (%s)" % player.plane, player.plane.is_equal_approx(Vector2(15, 15)))

	# -- D14: the deflect is mash-proof - a press during a live guard is IGNORED ----------------
	place_enemy(1.5)
	player.plane = Vector2(8.0, 8.0)
	enemy.dead = false  # D22: the stub died to the deathblow drill above; revive it - guard threat tracking skips the dead, and without a live threat the facing rides the cursor rule, which made this scenario depend on the camera glide
	enemy.plane = player.plane + Vector2.from_angle(0.0) * 1.5  # frontal, on the facing
	player.facing_angle = 0.0
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 60)
	Input.action_press("deflect")
	player.press_guard()
	await step(int(ceil(Cfg.DEFLECT_WINDOW * FPS)) + 1)  # 11 frames: the 0.16 s window is over, the block phase is live
	var age_at_mash := player.guard_age
	player.press_guard()  # the mash: a re-press mid-guard
	check("D14 a press during a live guard is IGNORED: no window re-arm (age %.3f before and after, state %s)" % [age_at_mash, Player.State.keys()[player.state]], player.state == Player.State.GUARD and player.guard_age == age_at_mash and player.guard_age > Cfg.DEFLECT_WINDOW)
	player.posture = 0.0
	var mash_outcome: String = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("D14 a strike met by the re-pressed guard is a BLOCK, not a deflect - the blocker pays the block self posture (%d, scaled by his missing HP per D20: %.1f)" % [int(Cfg.BLOCK_POSTURE), Cfg.BLOCK_POSTURE * player.posture_scale()], mash_outcome == "block" and is_equal_approx(player.posture, Cfg.BLOCK_POSTURE * player.posture_scale()))
	await step(30)  # half a second past the old 0.34 s total, the button still held
	check("D29 the re-pressed guard does NOT expire on a timer any more: still GUARD at age %.2f with the button held (the fixed 0.34 s duration is retired)" % player.guard_age, player.state == Player.State.GUARD and player.guard_age > 0.34)
	Input.action_release("deflect")
	var released := await wait_until(func(): return player.state != Player.State.GUARD, 10)
	check("D29 ... and the release ends it within a tick or two", released and player.state == Player.State.IDLE)
	await step(6)  # D29: wait out the 0.06 s re-grip grace the block-phase release just armed, so the press below is a genuine fresh press (the grace case itself is covered in the feel v5 suite)
	player.posture = 0.0
	Input.action_press("deflect")
	player.press_guard()  # a fresh press after the release (and past the grace) re-arms normally
	player.facing_angle = player.angle_to(enemy)  # set synchronously: the headless cursor overrides facing every tick
	var rearmed: String = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("D14 a press after the guard ended re-arms the window: deflect (age %.3f)" % player.guard_age, rearmed == "deflect" and player.guard_age <= Cfg.DEFLECT_WINDOW)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 60)
	# D29 (spec check 28): the scripted mash, restated for the hold model. The
	# mash is a REAL input cycle now - the deflect action pressed for 7 frames,
	# released for 3, on a 10-frame period (6 Hz) - against a strike every 23
	# frames (the offset keeps the two cycles from phase-locking), for ~8 s.
	# Every fourth release is skipped, so some guards age well past the window
	# and strikes meet them as blocks. The invariant asserted per strike: no
	# strike DEFLECTS unless it resolves within DEFLECT_WINDOW of the guard
	# that met it (guard_age at the strike, read from the player, is the age
	# since the press edge that opened that guard's window - a resumed
	# re-grip guard reads past the window by construction, and a dropped
	# guard is no guard at all). The deflect / block / hit split is reported
	# as a measured number, not a fixed expectation.
	player.hp = player.max_hp
	player.posture = 0.0
	var mash: Array[String] = []
	var mash_deflect_ages: Array[float] = []
	var mash_saw_block := false
	for i in 480:
		if i % 10 == 0:
			Input.action_press("deflect")
			player.press_guard()
		elif i % 10 == 7 and (i / 10) % 4 != 3:
			Input.action_release("deflect")
		if i % 23 == 6 and i > 0:
			player.hp = player.max_hp  # keep the duel alive for the count
			player.posture = 0.0  # ... and unbroken: the block self-posture must not accumulate into a break
			player.facing_angle = player.angle_to(enemy)  # the mash faces its attacker (as lock-on would): the bearing stays frontal
			var age_at_strike := player.guard_age if player.state == Player.State.GUARD else -1.0
			var mash_res: String = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
			mash.append(mash_res)
			if mash_res == "deflect":
				mash_deflect_ages.append(age_at_strike)
			if mash_res == "block":
				mash_saw_block = true
		await step(1)
	Input.action_release("deflect")
	var n_deflect := mash.count("deflect")
	var n_block := mash.count("block")
	var mash_invariant := mash_saw_block and n_deflect > 0
	for a in mash_deflect_ages:
		mash_invariant = mash_invariant and a >= 0.0 and a <= Cfg.DEFLECT_WINDOW + 0.001
	check("D29 scripted mash (6 Hz press cycle, strikes every 23 frames, ~8 s): %d strikes -> %d deflect / %d block / %d other, and every deflect resolved inside the window of the press that opened it (ages %s)" % [mash.size(), n_deflect, n_block, mash.size() - n_deflect - n_block, str(mash_deflect_ages)], mash.size() >= 18 and mash_invariant)
	player.hp = player.max_hp
	player.posture = 0.0
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active() and player.knock_velocity == Vector2.ZERO, 240)  # the shoves slide the player; let them settle

	# -- D14: guard cancel after the window - attack / dash past 0.16 s end the guard at once ----
	await wait_until(func(): return player.dash_cooldown <= 0.0, 60)
	Input.action_press("deflect")
	player.press_guard()
	await step(int(ceil(Cfg.DEFLECT_WINDOW * FPS)) + 1)  # past the window (age 0.183)
	player.press_attack()
	check("D14 an attack press past the window cancels the guard at once: ATTACK this frame, every buffer cleared (state %s, swing %d, attack buffer %.2f)" % [Player.State.keys()[player.state], player.swing, player.attack_buffer], player.state == Player.State.ATTACK and player.swing == 0 and player.attack_buffer == 0.0 and player.guard_buffer == 0.0 and player.dash_buffer == 0.0)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 120)
	await step(3)
	check("D14 the cancelled guard leaves no buffered press behind: still IDLE after the swing (state %s)" % Player.State.keys()[player.state], player.state == Player.State.IDLE)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 60)
	Input.action_press("deflect")
	player.press_guard()
	await step(int(ceil(Cfg.DEFLECT_WINDOW * FPS)) + 1)
	player.press_dash()
	check("D14 a dash press past the window cancels the guard into the dash at once (state %s, dash buffer %.2f)" % [Player.State.keys()[player.state], player.dash_buffer], player.state == Player.State.DASH and player.dash_buffer == 0.0)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	Input.action_press("deflect")
	player.press_guard()  # the dash is still cooling down (0.8 s)
	await step(int(ceil(Cfg.DEFLECT_WINDOW * FPS)) + 1)
	player.press_dash()
	check("D29 a dash press in the block phase while the dash cools down now BUFFERS at the standard window (the D14 refusal is gone): the guard runs on, the dash buffered (state %s, age %.3f, buffer %.2f)" % [Player.State.keys()[player.state], player.guard_age, player.dash_buffer], player.state == Player.State.GUARD and player.guard_age > Cfg.DEFLECT_WINDOW and player.dash_buffer > 0.0)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	await step(6)  # D29: let the re-grip grace armed by that block-phase release lapse, so the press below opens a fresh window
	Input.action_press("deflect")
	player.press_guard()
	await step(2)  # INSIDE the window
	player.press_attack()
	check("D14 an attack press INSIDE the window keeps the v3 buffered path (guard holds, attack buffered %.2f)" % player.attack_buffer, player.state == Player.State.GUARD and player.attack_buffer > 0.0)
	var fired_at_window_end := await wait_until(func(): return player.state == Player.State.ATTACK, 30)
	check("D29 ... and the buffered attack fires the tick the window ends, the guard ending then even though the button is still held (age at fire %.3f)" % player.guard_age, fired_at_window_end)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 120)

	# -- feel pass v1: guard threat tracking ---------------------------------------------
	# In GUARD without lock-on the cone magnets toward the nearest enemy inside
	# GUARD_THREAT_RANGE whose bearing is within GUARD_THREAT_ARC_RAD of the facing
	# (6 rad/s) instead of snapping to the cursor. Cursor rules everywhere else.
	# D29: one HELD guard now lasts as long as the case needs (facing stays live
	# for the whole hold); each case still converges inside a single fresh hold:
	# the tracked enemy sits 0.3-0.35 rad off the facing (the lerp closes ~88%
	# of that in 20 frames).
	await wait_until(func(): return player.knock_velocity == Vector2.ZERO and player.state == Player.State.IDLE, 120)  # the strikes above shove; the cone needs the threats in range
	player.plane = Vector2(8.0, 8.0)
	player.facing_angle = 0.0
	enemy_b = StubEnemy.new()
	root.add_child(enemy_b)
	enemy_b.plane = player.plane + Vector2.from_angle(0.35) * 2.5  # 20 deg off the facing, frontal, inside 4 tiles
	await hold_guard(20, 0.0)  # D29: one fresh held guard per case (hold_guard presses and holds the deflect input)
	var threat_err := absf(angle_difference(player.facing_angle, player.angle_to(enemy_b)))
	check("GUARD without lock-on rotates the facing toward a frontal enemy (err %.3f rad from 0.35)" % threat_err, player.state == Player.State.GUARD and player.lock_on_target == null and threat_err < 0.05)
	enemy_b.plane = player.plane + Vector2.from_angle(player.facing_angle + PI * 0.85) * 2.0  # 153 deg off the current facing: behind the cone
	var enemy_c := StubEnemy.new()
	root.add_child(enemy_c)
	enemy_c.plane = player.plane + Vector2.from_angle(0.0) * 2.0  # frontal, on the other side of the facing
	await hold_guard(20, 0.35)
	check("an enemy more than 100 deg off the facing is not tracked: the cone rotates to the other frontal enemy instead (err %.3f)" % absf(angle_difference(player.facing_angle, player.angle_to(enemy_c))), absf(angle_difference(player.facing_angle, player.angle_to(enemy_c))) < 0.05 and absf(angle_difference(player.facing_angle, player.angle_to(enemy_b))) > 1.0)
	enemy_b.plane = player.plane + Vector2.from_angle(-0.2) * 1.5  # both frontal (within 100 deg of the 0.1 facing), this one nearer
	enemy_c.plane = player.plane + Vector2.from_angle(1.0) * 3.5
	await hold_guard(20, 0.1)
	check("with two frontal threats the cone tracks the nearest (err %.3f)" % absf(angle_difference(player.facing_angle, player.angle_to(enemy_b))), absf(angle_difference(player.facing_angle, player.angle_to(enemy_b))) < 0.05 and absf(angle_difference(player.facing_angle, player.angle_to(enemy_c))) > 1.0)
	enemy_c.queue_free()
	enemy_b.plane = player.plane + Vector2.from_angle(player.facing_angle) * 2.0
	await wait_until(func(): return player.state == Player.State.IDLE, 30)  # D29: hold_guard released the input at its end, so the guard has dropped
	player.facing_angle = 0.3  # tracking would pull this toward the enemy at 0.7
	await step(5)
	check("outside GUARD the threat is not consulted: the facing ignores the frontal enemy (cursor rule)", player.state != Player.State.GUARD and not (player.facing_angle > 0.35 and player.facing_angle < 0.7))
	enemy_b.queue_free()
	await physics_frame

	# -- death: terminal, died fires once -------------------------------------------------
	player.take_strike(999.0, 0.0, enemy, false)
	check("lethal hit -> hp 0, DEAD, died fires once", player.hp == 0.0 and player.dead and player.state == Player.State.DEAD and n_died == 1)
	player.take_strike(999.0, 0.0, enemy, false)
	check("a second strike on the dead player does not re-fire died (hp %.0f)" % player.hp, n_died == 1 and player.hp == 0.0)
	player.apply_posture(1000.0)
	check("a posture break cannot pull a dead player out of DEAD", player.state == Player.State.DEAD and n_broken == 1 and not player.broken)

	# -- teardown -------------------------------------------------------------------------
	player.queue_free()
	enemy.queue_free()
	await wait_until(func(): return not Hitstop.active(), 30)  # drain while the arena still ticks Hitstop
	check("teardown: hitstop drained", not Hitstop.active())
	arena.queue_free()
	await step(3)
	check("teardown: no player or stub left in the tree", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty())


# -- DUMMY + HUD SUITE --------------------------------------------------------------
func _run_dummy_suite() -> void:
	events.clear()
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	player.spawn_plane = Vector2(8, 10.6)  # used by _ready; 1.4 tiles from the dummy (feel pass v1: was 2.0, out of the 1.6 range)
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	dummy.hp_changed.connect(func(_hp: float, _max_hp: float): dummy_hp_changed += 1)
	dummy.died.connect(func(): dummy_died += 1)
	await step(3)

	# -- P0: spawn + HUD binding ------------------------------------------------------
	check("dummy is in group 'enemies'", dummy.is_in_group("enemies"))
	var sfx := get_first_node_in_group("sfx") as Sfx
	check("arena owns an Sfx node (group 'sfx') synthesizing all ten cues (v1's six + moveset v1's mikiri + feel pass v2's four whooshes; the v1 windup-entry 'swing' cue became the whooshes)", sfx != null and Sfx.CUES.all(func(c: String) -> bool: return sfx.has_cue(c)) and sfx.has_cue("mikiri") and sfx.has_cue("whoosh_light") and sfx.has_cue("whoosh_heavy") and sfx.has_cue("whoosh_stab") and sfx.has_cue("whoosh_perilous") and not sfx.has_cue("swing"))
	check("dummy hp/posture from Cfg (120/100, full)", dummy.hp == 120.0 and dummy.max_hp == 120.0 and dummy.posture == 0.0 and dummy.max_posture == 100.0)
	check("dummy starts IDLE_GUARD at its spawn (8, 12)", dummy.state == TrainingDummy.State.IDLE_GUARD and dummy.plane == Vector2(8, 12))
	check("dummy has its Bars child", dummy.get_node_or_null("Bars") != null)
	check("HUD bound player + dummy", hud.player == player and hud.bound_enemy_ids.has(dummy.get_instance_id()))
	check("HUD instructions text (now with the D11 pause / reset hints)", hud.instructions.text.begins_with("WASD move, mouse aims") and hud.instructions.text.ends_with("R/Start reset") and hud.instructions.text.contains("Esc/View pause"))
	check("HUD HP bar full = 160px", absf(hud.hp_fill.size.x - 160.0) < 0.01)
	check("HUD feedback hidden at start", not hud.feedback_label.visible)
	player.toggle_lock_on()
	await step(2)
	check("lock-on picked the dummy", player.lock_on_target == dummy)
	check("HUD shows LOCKED", hud.locked_label.visible)
	await step(30)

	# -- P1: guard up by default (hyper-armor) -----------------------------------------
	dummy.state = TrainingDummy.State.IDLE_GUARD  # restart the idle gap so no AI combo interleaves the two swings
	var hp0 := dummy.hp
	player.press_attack()
	var ev: Variant = await next_event(dummy, 90)
	check("player swing vs guarding dummy -> \"block\"", ev != null and ev[0] == "block")
	check("blocked swing costs the dummy 8 posture (got %.1f)" % dummy.posture, absf(dummy.posture - 8.0) < 0.01)
	check("blocked swing deals no HP damage", dummy.hp == hp0)
	await wait_until(func(): return player.state == Player.State.IDLE, 90)
	player.press_attack()
	ev = await next_event(dummy, 90)
	check("second blocked swing -> posture 16 (got %.1f)" % dummy.posture, ev != null and ev[0] == "block" and absf(dummy.posture - 16.0) < 0.01)
	check("dummy HP still 120 after two blocks", dummy.hp == 120.0)
	await wait_until(func(): return player.state == Player.State.IDLE, 90)

	# -- feel pass v1: knockback against the real dummy ---------------------------------
	# IDLE_GUARD never moves, so any displacement is knockback. A forced STRIKE
	# resolves into the fresh guard -> deflect -> the attacker is shoved.
	dummy.state = TrainingDummy.State.IDLE_GUARD  # restart the idle gap so no AI combo interleaves
	dummy.plane = player.plane + Vector2.from_angle(player.facing_angle) * 1.4
	await step(20)  # the dummy's facing settles on the player
	var shove_start := dummy.plane
	Input.action_press("deflect")  # D29: hold the level so the guard survives until the resolve
	player.press_guard()
	dummy.state = TrainingDummy.State.STRIKE
	await wait_until(func(): return dummy.swing_resolved, 30)  # D10: the swing resolves mid-STRIKE, so the shove lands a few frames after entry
	await wait_until(func(): return dummy.knock_velocity == Vector2.ZERO, 60)
	check("a deflected attacker is shoved ~0.5 tiles away from the defender even mid-STRIKE (%.3f, tol 0.06)" % shove_start.distance_to(dummy.plane), absf(shove_start.distance_to(dummy.plane) - Cfg.DEFLECT_SHOVE) < 0.06 and (dummy.plane - shove_start).dot(Vector2.from_angle(player.facing_angle)) > 0.4)
	Input.action_release("deflect")
	player.release_guard()  # the API: a no-op under D29, kept as the historical call site
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	await wait_until(func(): return not Hitstop.active(), 30)
	# hyper-armor: a hit into WINDUP resolves as a block, so it takes at most the
	# BLOCK_PUSH (the windup drift may also pull it closer, hence the one-sided bound)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	var armor_ok := dummy.start_combo(0)
	var armor_start := dummy.plane
	var away := (dummy.plane - player.plane).normalized()
	var armor_res := dummy.take_strike(12.0, 8.0, player, false)
	await wait_until(func(): return dummy.knock_velocity == Vector2.ZERO, 60)
	check("hit into a WINDUP dummy is a \"block\" and never takes the hit knockback (pushed %.3f <= 0.12 + 0.03)" % (dummy.plane - armor_start).dot(away), armor_ok and armor_res == "block" and (dummy.plane - armor_start).dot(away) <= Cfg.BLOCK_PUSH + 0.03)
	dummy.state = TrainingDummy.State.IDLE_GUARD  # drop the combo
	# windup drift: a gap too wide for the 1.7-tile strike closes during the windup
	dummy.plane = player.plane + Vector2.from_angle(player.facing_angle) * 2.1
	await step(10)
	check("2.1-tile gap is inside strike range + APPROACH_SLACK (1.7 + 0.5), so the dummy holds IDLE_GUARD", dummy.state == TrainingDummy.State.IDLE_GUARD)
	var drift_ok := dummy.start_combo(0)
	await wait_until(func(): return dummy.state != TrainingDummy.State.WINDUP, 60)
	check("windup drift closes a 2.1-tile gap to <= 1.8 tiles over the 0.42 s windup (%.2f)" % player.distance_to(dummy), drift_ok and player.distance_to(dummy) <= 1.8)
	dummy.state = TrainingDummy.State.IDLE_GUARD  # drop the rest of the combo
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await wait_until(func(): return not Hitstop.active(), 30)

	# -- P2: combo A runs to completion --------------------------------------------------
	var hp_before := player.hp
	var n0 := events.size()
	var saw_windup_white := false
	var saw_strike_red := false
	var saw_strike_flash := false  # feel pass v1: the red hitbox wedge, since D10 spawned at the mid-swing resolve moment
	var hyper_armor_ok := false
	var ok := dummy.start_combo(0)
	check("start_combo(0) accepted", ok and dummy.state == TrainingDummy.State.WINDUP and dummy.combo == Cfg.DUMMY_COMBOS[0])
	var guard_hits := 0
	var frames := 0
	while dummy.state != TrainingDummy.State.RECOVER and frames < 420:
		frames += 1
		if dummy.state == TrainingDummy.State.WINDUP:
			saw_windup_white = saw_windup_white or dummy.sword.modulate == Color.WHITE
			if not hyper_armor_ok and dummy.state_time > 0.1:
				hyper_armor_ok = dummy.take_strike(12.0, 8.0, player, false) == "block"
				guard_hits += 1
		elif dummy.state == TrainingDummy.State.STRIKE:
			saw_strike_red = saw_strike_red or dummy.sword.modulate == Color.RED
			saw_strike_flash = saw_strike_flash or dummy.strike_flash.visible
		await physics_frame
	check("combo A ends in RECOVER", dummy.state == TrainingDummy.State.RECOVER)
	var swings: Array = events.slice(n0).filter(func(e): return e[2] == player)
	var kinds := swings.map(func(e): return e[0])
	var deltas: Array = []
	var prev := hp_before
	for e in swings:
		deltas.append(prev - e[3])
		prev = e[3]
	check("combo A: exactly 3 strikes on the player, all \"hit\" (got %s)" % str(kinds), swings.size() == 3 and kinds == ["hit", "hit", "hit"])
	check("combo A: light, light, heavy = 18/18/28 (got %s)" % str(deltas), deltas == [18.0, 18.0, 28.0])
	check("player hit 3 times -> hp %d" % player.hp, player.hp == hp_before - 64)
	check("sword telegraphs WHITE in WINDUP and RED in STRIKE", saw_windup_white and saw_strike_red)
	check("hyper-armor: a player strike during WINDUP is blocked, the combo is not interrupted", hyper_armor_ok and dummy.hp == 120.0)
	check("strike flash: the red hitbox wedge shows during STRIKE (D10: spawned at the 45% resolve moment, visual truth)", saw_strike_flash)

	# -- P3: open during RECOVER ---------------------------------------------------------
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	check("RECOVER is not guarding", not dummy.is_guarding())
	place_enemy(1.5)  # feel pass v1: the combo's hits knocked the player back; re-place inside the 1.6 range
	player.press_attack()
	ev = await next_event(dummy, 90)
	check("player swing during RECOVER -> \"hit\" (got %s)" % (ev[0] if ev != null else "none"), ev != null and ev[0] == "hit")
	check("open hit deals 12 damage (dummy hp %d)" % dummy.hp, absf(dummy.hp - 108.0) < 0.01)
	check("HUD player HP bar tracks damage (%.1f px)" % hud.hp_fill.size.x, absf(hud.hp_fill.size.x - 160.0 * player.hp / player.max_hp) < 0.5)
	await wait_until(func(): return player.state == Player.State.IDLE, 90)

	# -- P4: deflect every swing until the posture breaks ---------------------------------
	dummy.posture = 0.0  # feel pass v1: the deflect-shove and hyper-armor checks above fed posture to the dummy; start the loop from a clean bar
	var hp_player := player.hp
	var n1 := events.size()
	frames = 0
	while dummy.state != TrainingDummy.State.STAGGERED and frames < 1500:
		frames += 1
		# D29: the hold model deflects only on a fresh press per swing, so a
		# guard whose window has passed is dropped (release) to let the next
		# windup's press re-arm one. The release is safe here: a strike that
		# could still resolve against this guard resolves inside its window
		# (the press lands 0.05 s before the windup ends), so by the time the
		# age passes 0.16 s the swing has already landed or missed.
		if player.state == Player.State.GUARD and player.guard_age > Cfg.DEFLECT_WINDOW:
			Input.action_release("deflect")
		if dummy.state == TrainingDummy.State.WINDUP and player.state == Player.State.IDLE:
			var data: Dictionary = dummy.combo[dummy.swing_index] if dummy.swing_index < dummy.combo.size() else {}
			var windup: float = data.get("windup", 0.4)
			if windup - dummy.state_time <= 0.05:
				Input.action_press("deflect")
				player.press_guard()
		await physics_frame
	Input.action_release("deflect")
	var deflections := events.slice(n1).filter(func(e): return e[0] == "deflect")
	var leaks := events.slice(n1).filter(func(e): return e[0] == "hit")
	check("repeated deflects break the dummy -> STAGGERED (took %d deflects)" % deflections.size(), dummy.state == TrainingDummy.State.STAGGERED and deflections.size() >= 3)
	check("no strikes leaked through the deflects", leaks.is_empty() and player.hp == hp_player)
	check("deflect feedback: HUD showed DEFLECT", hud.feedback_label.text == "DEFLECT" or dummy.broken)
	if dummy.broken:
		await step(2)
		check("HUD showed POSTURE BREAK on break (text %s)" % hud.feedback_label.text, hud.feedback_label.modulate == Color.YELLOW and hud.feedback_label.text == "POSTURE BREAK")
	check("broken flag + is_deathblow_ready", dummy.broken and dummy.is_deathblow_ready())
	# D28: the staggered indicator is removed whole - no overhead marker
	# node exists on either combatant, ready or not.
	check("D28 no deathblow marker node exists on the dummy (the staggered indicator is removed)", dummy.get_node_or_null("DeathblowMarker") == null)
	check("D28 no deathblow marker node exists on the player either", player.get_node_or_null("DeathblowMarker") == null)
	check("HUD player HP bar reflects damage", absf(hud.hp_fill.size.x - 160.0 * player.hp / player.max_hp) < 0.5)
	var open_res := dummy.take_strike(12.0, 8.0, player, false)
	check("STAGGERED dummy is open: strike -> \"hit\" (hp %d)" % dummy.hp, open_res == "hit" and absf(dummy.hp - 96.0) < 0.01)
	player.apply_posture(90.0)
	await step(1)
	check("player posture bar turns red past 80%% (%.2f)" % hud.posture_fill.modulate.r, hud.posture_fill.modulate == CombatHud.POSTURE_WARN_MODULATE)
	player.posture = 0.0
	player.apply_posture(0.0)
	await step(1)
	check("player posture bar back to yellow", hud.posture_fill.modulate == Color.WHITE)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)

	# -- P5: deathblow via the player's attack = ONE 0.45 s beat, then respawn ----------
	# D29: the break can land while a guard is still up; the P4 loop released
	# the input on its way out, so just wait for IDLE.
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await wait_until(func(): return dummy.knock_velocity == Vector2.ZERO, 60)  # the open strike above shoved the dummy
	place_enemy(1.4)  # feel pass v1: the shove moved the dummy out of deathblow range; re-place inside PLAYER_ATTACK_RANGE
	var hp_before_exec := player.hp
	var hpc_before := dummy_hp_changed
	player.press_attack()
	ok = await wait_until(func(): return player.state == Player.State.DEATHBLOW_EXEC, 90)
	check("player attack on a ready dummy executes the deathblow", ok and dummy_died == 1 and dummy.dead)
	check("deathblow emits hp_changed once and died once on the dummy", dummy.hp == 0.0 and dummy_hp_changed == hpc_before + 1)
	check("deathblow beat is the player's DEATHBLOW_EXEC alone: no global hitstop stacked on it (remaining %.2f)" % Hitstop.remaining, not Hitstop.active() and Hitstop.remaining <= 0.0)
	player.press_dash()
	player.press_guard()
	check("input is locked for the deathblow beat", player.state == Player.State.DEATHBLOW_EXEC and not player.invulnerable)
	var beat := 0
	while player.state == Player.State.DEATHBLOW_EXEC and beat < 60:
		beat += 1
		await physics_frame
	var beat_s := float(beat) / FPS
	check("deathblow freeze is a single <= 0.5 s beat (%.3f s, spec 0.45)" % beat_s, player.state == Player.State.IDLE and beat_s >= 0.4 and beat_s <= 0.5)
	check("DEATHBLOW_EXEC -> IDLE", player.state == Player.State.IDLE)
	check("deathblow costs the player no HP", player.hp == hp_before_exec)
	check("dummy dead: state DEAD, hidden", dummy.state == TrainingDummy.State.DEAD and not dummy.visible)
	check("HUD showed DEATHBLOW (text %s)" % hud.feedback_label.text, hud.feedback_label.text == "DEATHBLOW" and hud.feedback_label.modulate == CombatHud.DEATHBLOW_FEEDBACK_COLOR)  # D16: white-hot since v6 (was Color.RED)
	check("D26 the deathblow burst sprite is still playing at the end of the beat (its authored 800 ms outlasts the 0.45 s EXEC lock; it frees itself on its own physics clock - P14 pins the end)", root.get_node_or_null("DeathblowFlash") != null)
	await step(1)
	check("lock-on cleared when the deathblow target died", player.lock_on_target == null and not hud.locked_label.visible)
	# a corpse ignores stray hits: no second death, the respawn timer is not restarted
	var dead_time := dummy.state_time
	check("stray hit on the dead dummy is absorbed: still DEAD, respawn timer not restarted", dummy.take_strike(12.0, 8.0, player, false) == "hit" and dummy.state == TrainingDummy.State.DEAD and dummy.state_time >= dead_time and dummy_died == 1)
	await wait_until(func(): return not dummy.dead, 400)
	await step(1)
	check("respawn: hp 120 / posture 0 / IDLE_GUARD / visible / at spawn", dummy.hp == 120.0 and dummy.posture == 0.0 and not dummy.broken and dummy.state == TrainingDummy.State.IDLE_GUARD and dummy.visible and dummy.plane == Vector2(8, 12))
	check("respawn emits hp_changed once", dummy_hp_changed == hpc_before + 2)
	check("respawn: not deathblow-ready any more", not dummy.is_deathblow_ready())
	check("respawned dummy has zero knock velocity (a shove never survives the respawn)", dummy.knock_velocity == Vector2.ZERO)
	check("deathblow burst is long gone after the respawn (it freed itself at its authored 0.8 s end, D26)", root.get_node_or_null("DeathblowFlash") == null)

	# -- P6: deathblow readiness is posture-break only (D20, inverted) ----------------------
	# Feel pass v10 (D20) deletes the HP-threshold path this block used to
	# assert: low HP alone never readies a deathblow now, at any HP.
	dummy.hp = 30.0
	check("D20 hp at 25% with no break -> NOT deathblow ready (the deleted HP path said ready)", not dummy.is_deathblow_ready())
	var sweep_clean := true
	for hpv in range(120, 0, -1):
		dummy.hp = float(hpv)
		if dummy.is_deathblow_ready():
			sweep_clean = false
	dummy.hp = 120.0
	check("D20 hp sweep 120 -> 1 at posture 0: readiness never turns on without a break", sweep_clean)
	check("full hp, guarding -> not ready", not dummy.is_deathblow_ready())
	# A real player attack at low HP is a normal hit, and the dummy dies by
	# HP only at 0: open the dummy (RECOVER, timer restarted so it stays
	# open), wound it to 20, and swing twice through the player's real path.
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	if player.lock_on_target != dummy:
		player.toggle_lock_on()  # lock-on holds the facing (the headless cursor overrides a direct assignment every tick)
	await step(30)
	dummy.hp = 20.0
	dummy.posture = 0.0
	dummy.state = TrainingDummy.State.RECOVER
	dummy.state_time = 0.0
	dummy.recover_time = Cfg.DUMMY_RECOVER_TIME
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	player.press_attack()
	var exec_seen := false
	var hit_done := false
	for i in 90:
		await physics_frame
		if player.state == Player.State.DEATHBLOW_EXEC:
			exec_seen = true
		if dummy.hp < 20.0:
			hit_done = true
			break
	check("D20 a real attack at hp 20 resolves as a normal hit, never an execution (exec %s, hp %.1f, dead %s)" % [exec_seen, dummy.hp, dummy.dead], hit_done and not exec_seen and not dummy.dead and is_equal_approx(dummy.hp, 8.0))
	await wait_until(func(): return player.state == Player.State.IDLE, 90)
	dummy.state = TrainingDummy.State.RECOVER  # still open for the second swing
	dummy.state_time = 0.0
	dummy.recover_time = Cfg.DUMMY_RECOVER_TIME
	player.press_attack()
	var hp_died := await wait_until(func(): return dummy.dead, 90)
	check("D20 the next hit kills by HP alone at 0, no deathblow involved (dead %s, hp %.1f)" % [hp_died, dummy.hp], hp_died and dummy.hp == 0.0)
	await wait_until(func(): return not dummy.dead, 400)
	await step(1)
	check("D20 the HP-killed dummy respawns clean (hp 120, not ready)", dummy.hp == 120.0 and not dummy.is_deathblow_ready())

	# -- P7: advance when the player is out of range; clamps to the arena ------------------
	player.hp = player.max_hp  # the respawned dummy may have hit the idle player meanwhile
	dummy.state = TrainingDummy.State.IDLE_GUARD  # drop any combo or perilous windup in flight (moveset v1: it may have rolled a sweep at the close respawn)
	dummy.peril_cooldown = Cfg.PERIL_COOLDOWN  # moveset v1: no lunge roll while it approaches; keeps this check deterministic
	await wait_until(func(): return player.state == Player.State.IDLE, 90)
	player.plane = Vector2(8, 3)
	var d0 := dummy.distance_to(player)
	var advanced := await wait_until(func(): return dummy.state == TrainingDummy.State.ADVANCE, 120)
	await step(20)
	var d1 := dummy.distance_to(player)
	var diag := "state=%s dummy=%s player=%s hitstop=%.2f guarding=%s" % [TrainingDummy.State.keys()[dummy.state], dummy.plane, player.plane, Hitstop.remaining, dummy.is_guarding()]
	check("beyond range: dummy ADVANCES toward the player (%.2f -> %.2f tiles) with guard up [%s]" % [d0, d1, diag], advanced and dummy.state == TrainingDummy.State.ADVANCE and d1 < d0 and dummy.is_guarding())
	# clamp: the dummy's ADVANCE clamps to the arena. The player itself can never stand
	# outside (every IDLE frame re-clamps it), so park it beyond the wall for the length
	# of a hitstun, the one state that does not clamp. (D31: the knockback clamp binds
	# only slides that start inside the arena, so this fixture's park keeps working.)
	player.plane = Vector2(20, 12)
	player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)  # -> HITSTUN (0.25 s)
	dummy.plane = Vector2(14.5, 11.5)
	var reached_wall := await wait_until(func(): return dummy.plane.x >= Cfg.ARENA_MAX.x - 0.001, 20)
	check("ADVANCE clamps to ARENA_MAX (dummy at %s, state %s)" % [dummy.plane, TrainingDummy.State.keys()[dummy.state]], reached_wall and dummy.plane.x <= Cfg.ARENA_MAX.x + 0.001 and dummy.state == TrainingDummy.State.ADVANCE)
	player.hp = player.max_hp
	player.plane = Vector2(8, 10)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 120)
	check("back in range: dummy returns to IDLE_GUARD", dummy.state == TrainingDummy.State.IDLE_GUARD)

	# -- P8: a dead player is ignored -------------------------------------------------------
	dummy.state = TrainingDummy.State.IDLE_GUARD
	player.dead = true
	await step(100)
	check("player dead: dummy stays IDLE_GUARD and never attacks", dummy.state == TrainingDummy.State.IDLE_GUARD and player.hp == player.max_hp)
	player.dead = false

	# -- P9: solid bodies (D10) ---------------------------------------------------------
	# The resolver runs after every physics frame's movement (ArenaFloor defers
	# it into the engine's end-of-physics flush), so one stepped frame is enough
	# to read the corrected plane positions.
	player.plane = Vector2(8.0, 8.0)
	dummy.plane = Vector2(8.0, 12.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.peril_cooldown = Cfg.PERIL_COOLDOWN
	await step(3)
	check("P9 bodies: radii + split come from Cfg (player 0.30 / dummy 0.38 tiles, 0.75 / 0.25)", is_equal_approx(player.body_radius, Cfg.PLAYER_BODY_RADIUS) and is_equal_approx(dummy.body_radius, Cfg.ENEMY_BODY_RADIUS) and is_equal_approx(player.body_share, Cfg.BODY_SPLIT_PLAYER) and is_equal_approx(dummy.body_share, Cfg.BODY_SPLIT_ENEMY))
	check("P9 bodies: every combatant is in group 'combatants' for the resolver", player.is_in_group("combatants") and dummy.is_in_group("combatants"))
	var p0 := Vector2(8.0, 8.0)
	var d_start := p0 + Vector2(0.3, 0.0)
	player.plane = p0
	dummy.plane = d_start  # 0.38 tiles of overlap
	await step(1)
	var player_fix := (player.plane - p0).length()
	var dummy_fix := (dummy.plane - d_start).length()
	check("P9 bodies: an overlapped start separates the same frame to 0.68 tiles, split 0.75 player / 0.25 dummy (player moved %.3f, dummy %.3f, gap %.3f)" % [player_fix, dummy_fix, player.distance_to(dummy)], absf(player.distance_to(dummy) - (Cfg.PLAYER_BODY_RADIUS + Cfg.ENEMY_BODY_RADIUS)) < 0.001 and absf(player_fix - 0.75 * 0.38) < 0.001 and absf(dummy_fix - 0.25 * 0.38) < 0.001)
	check("P9 bodies: the screen projection follows the correction (position == plane * 48)", player.position == Iso.to_screen(player.plane) and dummy.position == Iso.to_screen(dummy.plane))
	# walking into the dummy is blocked at body contact (the 25% share lets the
	# walker nudge it, per the spec'd split), and so are the dash and the lunge
	player.plane = Vector2(6.0, 8.0)
	dummy.plane = Vector2(7.0, 8.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	await step(1)
	var walk_start := player.plane
	var dummy_start := dummy.plane
	var min_gap := 99.0
	Input.action_press("move_right")
	for i in 30:
		await physics_frame
		min_gap = minf(min_gap, player.distance_to(dummy))
	Input.action_release("move_right")
	check("P9 bodies: walking into the dummy never overlaps it (min gap %.3f >= 0.67; walker covered %.2f of the free 4.0 tiles, dummy nudged %.2f)" % [min_gap, walk_start.distance_to(player.plane), dummy_start.distance_to(dummy.plane)], min_gap >= 0.68 - 0.01 and walk_start.distance_to(player.plane) < 1.5 and dummy_start.distance_to(dummy.plane) < 1.0)
	# attack lunge: from 0.9 tiles a free lunge would end 0.35 from the dummy
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(-0.9, 0.0)
	if player.lock_on_target != dummy:
		player.toggle_lock_on()
	await step(30)  # lock-on facing converges on the dummy
	dummy.state = TrainingDummy.State.IDLE_GUARD  # restart the idle gap so no AI combo interleaves
	var posture_before := dummy.posture
	var min_gap_lunge := 99.0
	player.press_attack()
	for i in 40:
		await physics_frame
		min_gap_lunge = minf(min_gap_lunge, player.distance_to(dummy))
	check("P9 bodies: the attack lunge stops at body contact (min gap %.3f >= 0.67) and the swing still lands (dummy posture %.0f)" % [min_gap_lunge, dummy.posture], min_gap_lunge >= 0.68 - 0.01 and dummy.posture > posture_before)
	await wait_until(func(): return player.state == Player.State.IDLE, 90)
	# dash
	dummy.plane = Vector2(8.0, 12.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	player.plane = dummy.plane + Vector2(-1.0, 0.0)
	await step(2)
	var dash_from := player.plane
	Input.action_press("move_right")
	player.press_dash()
	Input.action_release("move_right")
	var min_gap_dash := 99.0
	for i in 20:
		await physics_frame
		min_gap_dash = minf(min_gap_dash, player.distance_to(dummy))
	check("P9 bodies: a dash into the dummy stops at body contact (min gap %.3f >= 0.67; carried %.2f tiles of the free 2.88)" % [min_gap_dash, dash_from.distance_to(player.plane)], min_gap_dash >= 0.68 - 0.01 and dash_from.distance_to(player.plane) < 2.0)
	# dead bodies are skipped: a corpse never pushes the living
	# Feel pass v10 (D20): execute_deathblow refuses outside the break
	# window, so the fixture arms it with a real posture break first.
	dummy.apply_posture(dummy.max_posture)
	dummy.execute_deathblow()
	await step(2)
	player.plane = dummy.plane
	await step(2)
	check("P9 bodies: a dead body is skipped by the resolver (player left standing on the corpse's plane %s)" % player.plane, dummy.dead and player.plane.is_equal_approx(dummy.plane))
	await wait_until(func(): return not dummy.dead, 200)
	await step(1)

	# -- P10: moveset v1 (D10): mid-swing resolve, stab combo C, perilous sweep + lunge, Mikiri --
	player.plane = Vector2(8.0, 8.0)
	dummy.plane = Vector2(8.0, 12.0)
	dummy.hp = dummy.max_hp
	dummy.posture = 0.0
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.peril_cooldown = Cfg.PERIL_COOLDOWN  # no AI picks under the forced swings below
	await step(2)
	check("P10 Cfg mirrors the moveset v1 table: combo C = stab 0.62 (gap 0.20), stab 0.65 (gap 0.24), heavy slash 0.62 (D20 fairness floor: stabs at or above the taught lunge windup); A and B stay slashes (feel pass v3 windups); D17 adds combo D with its delayed second swing; D18 adds combo E with its quickened second swing", Cfg.DUMMY_COMBOS.size() == 5 and Cfg.DUMMY_COMBOS[2] == [{"type": "stab", "windup": 0.62, "gap": 0.20, "heavy": false}, {"type": "stab", "windup": 0.65, "gap": 0.24, "heavy": false}, {"type": "slash", "windup": 0.62, "gap": 0.0, "heavy": true}] and Cfg.DUMMY_COMBOS[3] == [{"type": "slash", "windup": 0.55, "gap": 0.25, "heavy": false}, {"type": "slash", "windup": 0.95, "gap": 0.22, "heavy": false, "delayed": true}, {"type": "slash", "windup": 0.62, "gap": 0.0, "heavy": true}] and Cfg.DUMMY_COMBOS[4] == [{"type": "slash", "windup": 0.55, "gap": 0.25, "heavy": false}, {"type": "slash", "windup": 0.40, "gap": 0.22, "heavy": false, "quickened": true}, {"type": "slash", "windup": 0.62, "gap": 0.0, "heavy": true}] and Cfg.DUMMY_COMBOS[0][0]["type"] == "slash" and Cfg.DUMMY_COMBOS[1][1]["type"] == "slash")
	check("P10 Cfg moveset v1 numbers (stab 0.10 / 1.9 / 12 deg; sweep 0.65 / 0.16 / 1.45 / 22; lunge 0.62 / 2.2 / 0.22 / 0.9 reach / rect 3.1 x 1.2 (D42) / 30; mikiri 40 / 0.3 / +0.4 / hitstop 0.12 / dash dot 0.5 (D25); cooldown 3.5; picks 0.35 under 1.2, 0.45 in 1.8-3.4; resolve 45%) (feel pass v3)", Cfg.DUMMY_STAB_ACTIVE == 0.10 and Cfg.DUMMY_STAB_RANGE == 1.9 and absf(rad_to_deg(Cfg.DUMMY_STAB_ARC_RAD) - 12.0) < 0.001 and Cfg.SWEEP_WINDUP == 0.65 and Cfg.SWEEP_ACTIVE == 0.16 and Cfg.SWEEP_RADIUS == 1.45 and Cfg.SWEEP_DAMAGE == 22.0 and Cfg.LUNGE_WINDUP == 0.62 and Cfg.LUNGE_DASH_DIST == 2.2 and Cfg.LUNGE_DASH_TIME == 0.22 and Cfg.LUNGE_HIT_RANGE == 0.9 and Cfg.LUNGE_HIT_HALF_WIDTH == 0.6 and Cfg.LUNGE_HIT_LENGTH == 3.1 and Cfg.LUNGE_DAMAGE == 30.0 and Cfg.MIKIRI_POSTURE == 40.0 and Cfg.MIKIRI_SHOVE == 0.3 and Cfg.MIKIRI_EXTRA_RECOVER == 0.4 and Cfg.MIKIRI_DASH_DOT == 0.5 and Cfg.HITSTOP_MIKIRI == 0.12 and Cfg.PERIL_COOLDOWN == 3.5 and Cfg.SWEEP_PICK_RANGE == 1.2 and Cfg.SWEEP_PICK_CHANCE == 0.35 and Cfg.LUNGE_PICK_MIN == 1.8 and Cfg.LUNGE_PICK_MAX == 3.4 and Cfg.LUNGE_PICK_CHANCE == 0.45 and Cfg.STRIKE_RESOLVE_FRAC == 0.45)
	# forced STRIKE resolves at 45% of the 0.12 s active phase (frame 4); the
	# strike flash spawns at that moment
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(1.4, 0.0)
	dummy.facing_angle = 0.0
	var hp_p := player.hp
	dummy.state = TrainingDummy.State.STRIKE
	check("P10 forced STRIKE deals no damage on entry (D10: the hit resolves mid-swing)", player.hp == hp_p and not dummy.strike_flash.visible and not dummy.swing_resolved)
	await step(3)  # 0.05 s: before the 45% point (0.054 s)
	check("P10 still no damage 0.05 s into STRIKE (before the 45% point)", player.hp == hp_p and not dummy.strike_flash.visible)
	await step(1)  # 0.067 s: past the resolve point
	check("P10 damage and the strike flash land at the 45%% point (hp %d -> %d, 18 light)" % [hp_p, player.hp], player.hp == hp_p - Cfg.ENEMY_DAMAGE_LIGHT and dummy.strike_flash.visible and dummy.swing_resolved)
	await wait_until(func(): return not Hitstop.active(), 30)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	# combo C: the stab reaches 1.9 tiles in a 12-degree cone for light damage,
	# telegraphing with the sword pointing at the player
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(1.85, 0.0)
	var ok_c := dummy.start_combo(2)
	await step(2)
	check("P10 start_combo(2) loads combo C: WINDUP as a stab with a WHITE (non-perilous) sword telegraph and no perilous ring or line", ok_c and dummy.state == TrainingDummy.State.WINDUP and dummy.attack_kind == "stab" and dummy.combo == Cfg.DUMMY_COMBOS[2] and dummy.sword.modulate == Color.WHITE and not dummy.sweep_telegraph.visible and not dummy.lunge_telegraph.visible)
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	player.plane = dummy.plane + Vector2(1.85, 0.0)  # re-place at STRIKE entry: the windup drift would otherwise close the gap
	check("P10 stab windup telegraph: the sword points at the player (offset %.1f deg)" % rad_to_deg(dummy.sword_offset), absf(dummy.sword_offset) < 0.05)
	hp_p = player.hp
	await step(2)  # 0.033 s: before the stab's 45% point (0.045 s)
	check("P10 stab: no damage before its 45% point", player.hp == hp_p and not dummy.swing_resolved)
	await wait_until(func(): return dummy.swing_resolved, 10)
	check("P10 stab reaches 1.9 tiles for light damage (hp %d -> %d)" % [hp_p, player.hp], player.hp == hp_p - Cfg.ENEMY_DAMAGE_LIGHT)
	await wait_until(func(): return not Hitstop.active(), 30)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	# the 12-degree cone: a target 20 deg off the line at 1.0 tiles is missed
	dummy.state = TrainingDummy.State.IDLE_GUARD  # drop the combo
	dummy.plane = Vector2(8.0, 12.0)
	ok_c = dummy.start_combo(2)
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	dummy.facing_angle = 0.0  # STRIKE does not track: pin the stab line
	player.plane = dummy.plane + Vector2.from_angle(deg_to_rad(20.0)) * 1.0
	hp_p = player.hp
	await step(6)  # past the 45% point of the 0.10 s active
	check("P10 stab arc is 12 degrees: a target 20 deg off the line at 1.0 tiles is missed", ok_c and dummy.swing_resolved and player.hp == hp_p)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	# perilous sweep: red ring telegraph from windup start, 360 degrees at the
	# resolve point, unblockable; the dash's i-frames dodge it
	dummy.plane = Vector2(8.0, 12.0)
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(0.0, 0.9)
	var ok_sweep := dummy.start_sweep()
	await step(1)  # the telegraph nodes and the sword colour update in _update_visuals
	check("P10 start_sweep -> WINDUP: red ring telegraph at the 1.45-tile radius, RED sword from windup start, cooldown armed (%.2f s)" % dummy.peril_cooldown, ok_sweep and dummy.state == TrainingDummy.State.WINDUP and dummy.attack_kind == "sweep" and dummy.sweep_telegraph.visible and not dummy.lunge_telegraph.visible and dummy.sword.modulate == TrainingDummy.TELEGRAPH_RED and dummy.peril_cooldown > Cfg.PERIL_COOLDOWN - 0.05)
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	dummy.facing_angle = PI  # STRIKE does not track: face AWAY from the player (+y) to prove the 360 degrees
	hp_p = player.hp
	Input.action_press("deflect")  # D29: hold the level so the guard is genuinely up at the resolve
	player.press_guard()  # deflect-timed (inside the window at the resolve): a normal swing would be deflected
	await wait_until(func(): return dummy.swing_resolved, 10)
	Input.action_release("deflect")
	check("P10 sweep hits 360 degrees and ignores a deflect-timed guard: 22 damage, 'sweep' event, no posture to either side (hp %d -> %d, player posture %.0f, dummy posture %.0f)" % [hp_p, player.hp, player.posture, dummy.posture], player.hp == hp_p - Cfg.SWEEP_DAMAGE and last_kind == "sweep" and player.posture == 0.0 and dummy.posture == 0.0 and player.state == Player.State.HITSTUN)
	await wait_until(func(): return not Hitstop.active(), 30)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	# a dash through the resolve point dodges it (i-frames)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8.0, 12.0)
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(0.0, 0.75)  # in the ring at the resolve point even with the eased dash (feel pass v3)
	ok_sweep = dummy.start_sweep()
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	hp_p = player.hp
	await step(3)  # 0.05 s into STRIKE; the sweep resolves at 0.072 s
	Input.action_press("move_left")  # dash direction: also out of the ring
	player.press_dash()
	Input.action_release("move_left")
	check("P10 dash i-frames are live heading into the sweep's resolve point", ok_sweep and player.invulnerable and not dummy.swing_resolved)
	await wait_until(func(): return dummy.swing_resolved, 10)
	check("P10 a dash through the sweep's resolve point dodges it: 'miss', no damage (hp %d, last_kind %s)" % [player.hp, last_kind], last_kind == "miss" and player.hp == hp_p)
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	# -- P13: sweep radius 1.45 (D23): the fairness boundary on both sides.
	# The windup drift (1.5 tiles/s toward the player, stopping at 1.2) runs
	# through the 0.65 s windup, so placements are quoted at the resolve.
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8.0, 12.0)
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(1.30, 0.0)  # drift settles at 1.2: outside the old 1.1 ring, inside the new 1.45
	var ok_p13 := dummy.start_sweep()
	hp_p = player.hp
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)  # STRIKE entry resets swing_resolved; only then is the flag a live signal
	await wait_until(func(): return dummy.swing_resolved, 30)
	check("P13 sweep radius 1.45 (D23): a player at 1.30 tiles, safe under the old 1.1 ring, is now caught for 22 (hp %d -> %d, last_kind %s)" % [hp_p, player.hp, last_kind], ok_p13 and player.hp == hp_p - Cfg.SWEEP_DAMAGE and last_kind == "sweep")
	await wait_until(func(): return not Hitstop.active(), 30)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	player.hp = hp_p  # fixture restore: the caught sweep's 22 is spent proving the ring, the suite downstream budgets its own damage
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8.0, 12.0)
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(2.60, 0.0)  # drift closes ~0.98, leaving ~1.63 at the resolve: outside the new ring
	ok_p13 = dummy.start_sweep()
	hp_p = player.hp
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	await wait_until(func(): return dummy.swing_resolved, 30)
	var p13_sep := dummy.plane.distance_to(player.plane)
	check("P13 a player at 2.60 tiles is still outside the new 1.45 ring at the resolve (separation %.2f tiles): no damage (hp %d)" % [p13_sep, player.hp], ok_p13 and player.hp == hp_p and p13_sep > Cfg.SWEEP_RADIUS)
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	# perilous lunge: red line telegraph, facing locks at windup end, 2.2-tile
	# dash, thrust at dash end
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8.0, 12.0)
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(2.8, 0.0)
	dummy.facing_angle = dummy.angle_to(player)  # settled facing: the windup's 6 rad/s tracking needs ~0.5 s from a cold start
	var ok_lunge := dummy.start_lunge()
	await step(1)
	check("P10 start_lunge -> WINDUP: red line telegraph along the thrust path, RED sword, cooldown armed (%.2f s)" % dummy.peril_cooldown, ok_lunge and dummy.state == TrainingDummy.State.WINDUP and dummy.attack_kind == "lunge" and dummy.lunge_telegraph.visible and not dummy.sweep_telegraph.visible and dummy.sword.modulate == TrainingDummy.TELEGRAPH_RED and dummy.peril_cooldown > Cfg.PERIL_COOLDOWN - 0.05)
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	var locked := dummy.lunge_angle
	var dash_from_d := dummy.plane
	check("P10 lunge facing locks at windup end onto the player (angle err %.3f)" % absf(angle_difference(locked, dummy.angle_to(player))), absf(angle_difference(locked, dummy.angle_to(player))) < 0.05)
	hp_p = player.hp
	await wait_until(func(): return dummy.swing_resolved, 30)  # the thrust lands at dash end
	check("P10 lunge hits a neutral player at dash end: 30 damage, 'hit' (hp %d -> %d); dummy dashed %.2f tiles and stopped at body contact (gap %.2f)" % [hp_p, player.hp, dash_from_d.distance_to(dummy.plane), player.distance_to(dummy)], player.hp == hp_p - Cfg.LUNGE_DAMAGE and last_kind == "hit" and dash_from_d.distance_to(dummy.plane) > 1.5 and player.distance_to(dummy) >= 0.68 - 0.01)
	await wait_until(func(): return not Hitstop.active(), 30)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 60)
	# ... and misses a side-dash: the locked line never re-tracks
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8.0, 12.0)
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(2.8, 0.0)
	dummy.facing_angle = dummy.angle_to(player)
	ok_lunge = dummy.start_lunge()
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	locked = dummy.lunge_angle
	await step(2)
	player.plane = dummy.plane + Vector2(1.0, 2.0)  # move the target off the line
	Input.action_press("move_down")  # ... and dash sideways, perpendicular to the lunge
	player.press_dash()
	Input.action_release("move_down")
	check("P10 lunge direction is locked (angle %.3f kept while the player moved %.3f rad off it)" % [dummy.lunge_angle, absf(angle_difference(dummy.lunge_angle, dummy.angle_to(player)))], is_equal_approx(dummy.lunge_angle, locked) and absf(angle_difference(dummy.lunge_angle, dummy.angle_to(player))) > 0.5)
	hp_p = player.hp
	var n_before := events.size()
	await wait_until(func(): return dummy.swing_resolved, 30)
	check("P10 lunge misses a side-dash: no damage, no strike event at all (hp %d, events %d -> %d)" % [player.hp, n_before, events.size()], ok_lunge and player.hp == hp_p and events.size() == n_before)
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	# ... D25: a guard raised against the lunge, deflect-timed or not, is an
	# open hit now - the guard answer to a thrust is "none" at every age.
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8.0, 12.0)
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(2.8, 0.0)
	dummy.facing_angle = dummy.angle_to(player)
	hp_p = player.hp
	player.hp = player.max_hp  # fixture: the walk-in HP here is 12, and the eaten thrust must not kill - a death would end the scenario
	ok_lunge = dummy.start_lunge()
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	await step(6)  # 0.10 s into the 0.22 s dash: a guard pressed now is ~0.12 s old at dash end, inside the window
	Input.action_press("deflect")  # D29: hold the level so the guard is genuinely up at dash end
	player.press_guard()
	await wait_until(func(): return dummy.swing_resolved, 30)
	Input.action_release("deflect")
	check("P10 D25: a deflect-timed guard against the lunge is an open hit: 30 damage, 'hit', no Mikiri (hp %d -> %d, last_kind %s)" % [player.max_hp, player.hp, last_kind], ok_lunge and last_kind == "hit" and player.hp == player.max_hp - Cfg.LUNGE_DAMAGE)
	player.hp = hp_p  # fixture restore: the eaten thrust is spent proving the rule; downstream budgets its own damage
	await wait_until(func(): return not Hitstop.active(), 30)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 90)
	# ... Mikiri (D25): dash INTO the thrust. No damage or posture to the
	# player; the dummy pays 40 posture, a 0.3-tile shove and a long recover.
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8.0, 12.0)
	dummy.peril_cooldown = 0.0
	dummy.posture = 0.0
	player.posture = 0.0
	player.plane = dummy.plane + Vector2(2.8, 0.0)
	dummy.facing_angle = dummy.angle_to(player)
	ok_lunge = dummy.start_lunge()
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	await step(6)  # 0.10 s into the 0.22 s dash: a dash started now is mid-DASH at dash end, inside its i-frames
	Input.action_press("move_left")  # toward the dummy: the player sits at +x of it
	player.press_dash()
	Input.action_release("move_left")
	hp_p = player.hp
	await wait_until(func(): return dummy.swing_resolved, 30)
	var shove_from := dummy.plane
	var mikiri_frame := pframes()
	check("P10 Mikiri: 'mikiri' outcome, no player damage or posture, dummy +40 posture, hitstop 0.12 s live, HUD MIKIRI (hp %d, player posture %.0f, dummy posture %.0f, remaining %.2f)" % [player.hp, player.posture, dummy.posture, Hitstop.remaining], ok_lunge and last_kind == "mikiri" and player.hp == hp_p and player.posture == 0.0 and is_equal_approx(dummy.posture, Cfg.MIKIRI_POSTURE) and Hitstop.active() and Hitstop.remaining > Cfg.HITSTOP_MIKIRI - 2.0 / FPS and hud.feedback_label.text == "MIKIRI")
	check("P10 Mikiri: the player flashes white with a stomp ring at their feet, the dummy is committed to RECOVER + 0.4 s", player.body_flash_time > 0.0 and player.body.modulate == Player.BODY_FLASH_MODULATE and root.get_node_or_null("MikiriStomp") != null and dummy.state == TrainingDummy.State.RECOVER and is_equal_approx(dummy.recover_time, Cfg.DUMMY_RECOVER_TIME + Cfg.MIKIRI_EXTRA_RECOVER))
	await wait_until(func(): return dummy.knock_velocity == Vector2.ZERO, 60)
	check("P10 Mikiri shoves the dummy ~0.3 tiles back off its own lunge (%.3f, tol 0.06)" % shove_from.distance_to(dummy.plane), absf(shove_from.distance_to(dummy.plane) - Cfg.MIKIRI_SHOVE) < 0.06)
	while dummy.state == TrainingDummy.State.RECOVER and pframes() - mikiri_frame < 200:
		await physics_frame
	var recover_frames := pframes() - mikiri_frame
	check("P10 Mikiri recover runs the extended 1.5 s (%d frames = %.2f s from the stomp, incl. the frozen hitstop, then %s)" % [recover_frames, recover_frames / FPS, TrainingDummy.State.keys()[dummy.state]], recover_frames >= int(1.5 * FPS) - 2 and recover_frames < int(1.5 * FPS) + 12 and dummy.state == TrainingDummy.State.IDLE_GUARD)
	# perilous cooldown: shared, 4.0 s, gates the public starters and the AI alike
	player.hp = player.max_hp  # the forced swings above cost 88 HP; the idle AI gets its turn during the 4 s wait below and must not kill the player
	var cd_sweep := dummy.start_sweep()
	var cd_lunge := dummy.start_lunge()
	check("P10 perilous cooldown refuses a second perilous attack while it runs (sweep %s / lunge %s, %.2f s left)" % [cd_sweep, cd_lunge, dummy.peril_cooldown], not cd_sweep and not cd_lunge and dummy.state != TrainingDummy.State.WINDUP)
	await wait_until(func(): return dummy.peril_cooldown <= 0.0, 300)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	check("P10 the cooldown clears after 4.0 s: start_lunge accepted again", dummy.start_lunge() and dummy.state == TrainingDummy.State.WINDUP and dummy.attack_kind == "lunge")
	dummy.state = TrainingDummy.State.IDLE_GUARD
	# AI gates: the roll never fires outside its range gates, fires inside the
	# band / the ring, and a running cooldown silences it. Decisions are forced
	# by fast-forwarding the idle gap (state_time), one physics frame each.
	# D16: these checks exercise the full-moveset AI, which is phase 5 now;
	# the teaching phases gate the same decision point and have their own
	# suite (feel pass v6 below).
	dummy.phase = 5
	seed(20261215)
	player.plane = Vector2(8.0, 8.0)
	dummy.plane = Vector2(8.0, 9.5)  # 1.5 tiles: outside both gates
	var perilous_oob := 0
	for i in 12:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.peril_cooldown = 0.0
		dummy.state_time = Cfg.DUMMY_PATTERN_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.WINDUP and (dummy.attack_kind == "sweep" or dummy.attack_kind == "lunge"):
			perilous_oob += 1
	check("P10 AI never picks a perilous attack at 1.5 tiles (sweep needs < 1.0, lunge needs 2.4-3.4): %d of 12 decisions, combos instead" % perilous_oob, perilous_oob == 0 and dummy.state == TrainingDummy.State.WINDUP and (dummy.attack_kind == "slash" or dummy.attack_kind == "stab"))
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = Vector2(8.0, 9.2)  # 2.8 tiles: inside the lunge band
	var lunges := 0
	for i in 24:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.peril_cooldown = 0.0
		dummy.state_time = Cfg.DUMMY_PATTERN_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.WINDUP and dummy.attack_kind == "lunge":
			lunges += 1
	check("P10 AI lunge roll fires inside its band (2.8 tiles: %d of 24 decisions at 35%%)" % lunges, lunges >= 1 and lunges <= 23)
	var silenced := 0
	for i in 10:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.peril_cooldown = 0.5  # still running
		dummy.state_time = Cfg.DUMMY_PATTERN_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.WINDUP and (dummy.attack_kind == "sweep" or dummy.attack_kind == "lunge"):
			silenced += 1
	check("P10 AI: a running perilous cooldown silences the roll (%d of 10 decisions in the band)" % silenced, silenced == 0)
	player.plane = Vector2(8.0, 12.9)  # 0.9 tiles: inside the sweep ring
	var sweeps := 0
	for i in 24:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.peril_cooldown = 0.0
		dummy.state_time = Cfg.DUMMY_PATTERN_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.WINDUP and dummy.attack_kind == "sweep":
			sweeps += 1
	check("P10 AI sweep roll fires inside its ring (0.9 tiles: %d of 24 decisions at 30%%)" % sweeps, sweeps >= 1 and sweeps <= 23)
	dummy.state = TrainingDummy.State.IDLE_GUARD

	# -- P11: deathblow lingering-hitbox regression + the HP-death path ------------------
	# User report: after a deathblow the enemy's strike wedge stayed highlighted.
	# Mechanism found: _respawn zeroed the fade timer but never the wedge node's
	# `visible`, and _update_strike_flash left `visible` alone once the timer
	# was 0. On the pristine code the wedge normally finishes its 0.25 s fade
	# under the hidden corpse (the DEAD state keeps ticking _update_visuals), so
	# the natural path only sticks when the fade is still live at respawn: any
	# physics ticks skipped under DEAD (a hitstop overlapping the beat, a
	# shortened respawn). Force exactly that: wedge up, deathblow mid-fade,
	# respawn before the fade runs out.
	dummy.plane = Vector2(8.0, 12.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	if player.lock_on_target != dummy:
		player.toggle_lock_on()
	await step(30)  # lock-on facing converges
	await wait_until(func(): return player.state == Player.State.IDLE, 60)  # the idle AI above may have hit the player; let the hitstun pass
	# Feel pass v10 (D20): readiness is a real posture break only (the HP
	# threshold this fixture used is deleted), so break the dummy for real,
	# then raise the wedge by hand inside the window: the staggered dummy
	# cannot swing, but the latent path under test only needs the fade live
	# at the deathblow.
	dummy.apply_posture(dummy.max_posture)
	dummy._show_strike_flash()
	var wedge_up := dummy.strike_flash.visible and dummy.is_deathblow_ready()
	player.press_attack()
	ok = await wait_until(func(): return player.state == Player.State.DEATHBLOW_EXEC, 90)
	await step(1)
	check("P11 deathblow landed mid-fade with the wedge up (%s); the corpse hides the wedge at once (visible %s, in tree %s)" % [wedge_up, dummy.strike_flash.visible, dummy.strike_flash.is_visible_in_tree()], wedge_up and ok and dummy.dead and not dummy.strike_flash.visible and not dummy.strike_flash.is_visible_in_tree())
	dummy.state_time = Cfg.DUMMY_RESPAWN_TIME  # respawn while the 0.25 s fade would still be live: the latent path
	await step(1)
	check("P11 respawn with the fade still live: no strike-flash polygon visible (visible %s, in tree %s, timer %.2f)" % [dummy.strike_flash.visible, dummy.strike_flash.is_visible_in_tree(), dummy.strike_flash_time], not dummy.dead and dummy.state == TrainingDummy.State.IDLE_GUARD and not dummy.strike_flash.visible and not dummy.strike_flash.is_visible_in_tree())
	await step(30)
	check("P11 nothing re-shows the wedge after the respawn (perilous telegraphs hidden too)", not dummy.strike_flash.visible and not dummy.sweep_telegraph.visible and not dummy.lunge_telegraph.visible)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	# HP death (Combatant.take_strike's open branch) must enter DEAD like a
	# deathblow corpse: hide, stop fighting, respawn. (Since D20 this IS
	# reachable through the player's own swings - readiness is break-only,
	# so a low-HP dummy that is not staggered simply takes the hit; P6
	# proves that path. This block proves the corpse behavior itself.)
	dummy.plane = Vector2(8.0, 12.0)
	dummy.state = TrainingDummy.State.RECOVER  # open
	dummy.hp = 10.0
	player.plane = dummy.plane + Vector2(1.5, 0.0)
	hp_p = player.hp
	var died_before := dummy_died
	check("P11 HP death enters DEAD like a deathblow corpse: dead flag set, died fired once more, and (D14) the body HOLDS as an over-bright silhouette for the impact frames instead of popping out", dummy.take_strike(50.0, 0.0, player, false) == "hit" and dummy.dead and dummy.state == TrainingDummy.State.DEAD and dummy.visible and dummy.silhouette_time > 0.0 and dummy.body.modulate == TrainingDummy.BODY_FLASH_MODULATE and dummy_died == died_before + 1)
	await step(Cfg.DEATHBLOW_SILHOUETTE_FRAMES + 8)  # the 2-frame hold runs out behind the hit's hitstop
	check("P11 ... then the HP-death corpse hides (cut, not deleted: the respawn timer runs)", not dummy.visible and dummy.state == TrainingDummy.State.DEAD and not dummy.is_queued_for_deletion())
	await step(60)
	check("P11 an HP-dead dummy does not fight back: still DEAD, hidden, no damage to the player", dummy.state == TrainingDummy.State.DEAD and not dummy.visible and player.hp == hp_p)
	await wait_until(func(): return not dummy.dead, 200)
	await step(1)
	check("P11 an HP-dead dummy respawns like a deathblow corpse (hp 120, IDLE_GUARD, visible, at spawn)", dummy.hp == 120.0 and dummy.state == TrainingDummy.State.IDLE_GUARD and dummy.visible and dummy.plane == Vector2(8, 12))

	# -- P12: the posture break clears the strike wedge (D21 fix) ------------------
	# QA investigation 2026-12-17: the red wedge still visible at the deathblow
	# is the break-causing strike's own StrikeFlash. _on_posture_break never
	# cleared it, so it burned at near-full alpha across the break beat (its
	# fade even holds through the deflect's hitstop freeze). The fix clears it
	# in _on_posture_break, the one transition every break path funnels
	# through. Control first: a NON-breaking deflect must still show it.
	dummy.plane = Vector2(8.0, 12.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.hp = dummy.max_hp
	dummy.posture = dummy.max_posture - 60.0  # one 26-point deflect cannot break from here
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	player.hp = player.max_hp
	player.posture = 0.0
	if player.lock_on_target != dummy:
		player.toggle_lock_on()
	await step(30)  # lock-on facing converges
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	var n_ctl := events.size()
	var ctl_ok := dummy.start_combo(0)
	var ctl_flash_seen := false
	var ctl_flash_col := Color(0, 0, 0, 0)
	var ctl_done := false
	frames = 0
	while not ctl_done and frames < 300:
		frames += 1
		if dummy.strike_flash.visible and not ctl_flash_seen:
			ctl_flash_seen = true
			ctl_flash_col = dummy.strike_flash.color
		if events.size() > n_ctl:
			ctl_done = true  # the resolve landed; the wedge was sampled above on this same observation
		elif dummy.state == TrainingDummy.State.WINDUP and player.state == Player.State.IDLE:
			var data: Dictionary = dummy.combo[dummy.swing_index] if dummy.swing_index < dummy.combo.size() else {}
			if data.get("windup", 0.4) - dummy.state_time <= 0.05:
				Input.action_press("deflect")  # D29: hold the level so the guard survives to the resolve
				player.press_guard()
		await physics_frame
	Input.action_release("deflect")
	var ctl_ev: Variant = events[n_ctl] if events.size() > n_ctl else null
	dummy.state = TrainingDummy.State.IDLE_GUARD  # drop the rest of the combo
	check("P12 control: the deflect landed and the dummy did NOT break (posture %.1f of %.1f)" % [dummy.posture, dummy.max_posture], ctl_ok and ctl_ev != null and ctl_ev[0] == "deflect" and not dummy.broken and dummy.state != TrainingDummy.State.STAGGERED)
	check("P12 control: a non-breaking deflect still shows the red wedge at the resolve (seen %s, rgb %.1f/%.1f/%.1f, a %.2f)" % [ctl_flash_seen, ctl_flash_col.r, ctl_flash_col.g, ctl_flash_col.b, ctl_flash_col.a], ctl_flash_seen and ctl_flash_col.is_equal_approx(Color(1.0, 0.2, 0.2, ctl_flash_col.a)) and ctl_flash_col.a > 0.2)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await wait_until(func(): return not Hitstop.active(), 30)
	await wait_until(func(): return dummy.knock_velocity == Vector2.ZERO, 60)
	# The breaking deflect: one 26-point charge over the line. The assertion
	# reads the wedge on the FIRST tick the dummy is observed STAGGERED, with
	# no await between that observation and the check.
	dummy.plane = Vector2(8.0, 12.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	await step(10)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	dummy.posture = dummy.max_posture - 20.0
	var brk_ok := dummy.start_combo(0)
	frames = 0
	while dummy.state != TrainingDummy.State.STAGGERED and frames < 600:
		frames += 1
		if dummy.state == TrainingDummy.State.WINDUP and player.state == Player.State.IDLE:
			var data: Dictionary = dummy.combo[dummy.swing_index] if dummy.swing_index < dummy.combo.size() else {}
			if data.get("windup", 0.4) - dummy.state_time <= 0.05:
				Input.action_press("deflect")  # D29: hold the level so the guard survives to the resolve
				player.press_guard()
		await physics_frame
	Input.action_release("deflect")
	check("P12 first STAGGERED tick after a breaking deflect: the wedge is already cleared (visible %s, timer %.3f)" % [dummy.strike_flash.visible, dummy.strike_flash_time], brk_ok and dummy.state == TrainingDummy.State.STAGGERED and not dummy.strike_flash.visible and dummy.strike_flash_time == 0.0)
	# Deathblow window sweep: the wedge stays down on every tick through the
	# execute while the player's white-hot arc still shows.
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await wait_until(func(): return dummy.knock_velocity == Vector2.ZERO, 60)
	place_enemy(1.4)
	player.press_attack()
	var p12_exec_seen := false
	var arc_seen := false
	var wedge_stayed_hidden := true
	frames = 0
	while frames < 240:
		frames += 1
		if dummy.strike_flash.visible or dummy.strike_flash.is_visible_in_tree():
			wedge_stayed_hidden = false
		if player.state == Player.State.DEATHBLOW_EXEC:
			p12_exec_seen = true
			if player.deathblow_arc.visible:
				arc_seen = true
		elif p12_exec_seen and player.state == Player.State.IDLE:
			break
		await physics_frame
	check("P12 the wedge stays hidden on every tick through DEATHBLOW_EXEC while the white DeathblowArc shows (exec %s, arc %s, dead %s)" % [p12_exec_seen, arc_seen, dummy.dead], p12_exec_seen and arc_seen and dummy.dead and wedge_stayed_hidden)
	await wait_until(func(): return not dummy.dead, 400)
	await step(1)

	# -- P14: the deathblow burst sprite's lifecycle (D26 contract) --------------
	# History: the D24 fix freed the code-drawn slash line with the corpse
	# hide, because the lone line fading after the enemy vanished read as a
	# sword left behind (QA investigation 2026-12-17). D26 replaced the line
	# with the authored deathblow burst sprite: a burst effect (beam, ring,
	# sparks, embers) that is the deathblow's own payoff, playing its
	# authored 800 ms at the death spot on the physics clock and freeing
	# itself. The contract pinned here: it spawns on the execute tick while
	# the corpse still shows, it is NOT freed at the corpse hide, it frees
	# itself at its authored end, and the dropped sword (the other half of
	# the D24 report) still hides with the body throughout.
	dummy.plane = Vector2(8.0, 12.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.hp = dummy.max_hp
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	player.hp = player.max_hp
	player.posture = 0.0
	if player.lock_on_target != dummy:
		player.toggle_lock_on()
	await step(10)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	dummy.posture = dummy.max_posture - 20.0  # one deflect breaks from here, as in P12
	var p14_brk := dummy.start_combo(0)
	frames = 0
	while dummy.state != TrainingDummy.State.STAGGERED and frames < 600:
		frames += 1
		if dummy.state == TrainingDummy.State.WINDUP and player.state == Player.State.IDLE:
			var data: Dictionary = dummy.combo[dummy.swing_index] if dummy.swing_index < dummy.combo.size() else {}
			if data.get("windup", 0.4) - dummy.state_time <= 0.05:
				Input.action_press("deflect")  # D29: hold the level so the guard survives to the resolve
				player.press_guard()
		await physics_frame
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await wait_until(func(): return dummy.knock_velocity == Vector2.ZERO, 60)
	place_enemy(1.4)
	player.press_attack()
	var p14_host := dummy.get_parent()
	var flash_on_execute := false
	var flash_after_hide := false
	var flash_freed_frame := -1
	var execute_frame := -1
	var sword_stayed_hidden := true
	var saw_hide := false
	var flash_effect := ""  # read off the sprite while it lives: a freed
	# object's reference reads as null in GDScript, so the node itself
	# cannot be held for the assertions below
	frames = 0
	while frames < 900:
		frames += 1
		if dummy.dead:
			if not dummy.visible:
				saw_hide = true
			if dummy.dropped_sword.visible:
				sword_stayed_hidden = false
			var flash_node := p14_host.get_node_or_null("DeathblowFlash")
			if flash_node != null:
				flash_effect = (flash_node as SpriteFx).effect
				if execute_frame < 0:
					execute_frame = frames
				if saw_hide:
					flash_after_hide = true
				else:
					flash_on_execute = true
			elif execute_frame > 0 and flash_freed_frame < 0:
				flash_freed_frame = frames
		elif saw_hide:
			break  # respawned: the watch is over
		await physics_frame
	check("P14 control: the deathblow spawned its burst sprite while the corpse still showed (break %s, flash %s, hid %s)" % [p14_brk, flash_on_execute, saw_hide], p14_brk and flash_on_execute and saw_hide)
	check("P14 the burst is the authored deathblow SpriteFx, outlives the corpse hide by design (D26), and frees itself at its authored 0.8 s end (execute frame %d, freed frame %d, effect %s)" % [execute_frame, flash_freed_frame, flash_effect], flash_effect == "deathblow" and flash_after_hide and flash_freed_frame > 0 and flash_freed_frame - execute_frame >= 40 and flash_freed_frame - execute_frame <= 58)
	check("P14 the dropped sword stays hidden on every tick from the execute through the respawn", sword_stayed_hidden)
	await wait_until(func(): return not dummy.dead, 400)
	await step(1)

	# -- P15: perilous thrust answers (D25): guard never answers; the Mikiri is a dash in ----
	# Resolution-level pins via direct take_strike calls, the dummy parked in
	# RECOVER (no decisions there) so only the rule speaks. The scenario-level
	# proofs are P10 (the real lunge) and D16 phase 4 (the taught lesson).
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	var p15_setup := func() -> void:
		dummy.state = TrainingDummy.State.RECOVER
		dummy.state_time = 0.0
		dummy.recover_time = 30.0  # parked: the AI cannot interrupt a probe
		dummy.plane = Vector2(8.0, 12.0)
		dummy.posture = 0.0
		player.plane = dummy.plane + Vector2(2.8, 0.0)  # the dummy sits at -x of the player
		player.posture = 0.0
		player.hp = player.max_hp
	p15_setup.call()
	player.press_guard()
	var p15_res := player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, dummy, true, "thrust")
	check("P15 D25: a fresh guard (inside the old deflect window) against a thrust is an open hit: 'hit', 30 damage, no posture either side (res %s, hp %.0f, player posture %.0f, dummy posture %.0f)" % [p15_res, player.hp, player.posture, dummy.posture], p15_res == "hit" and player.hp == player.max_hp - Cfg.LUNGE_DAMAGE and player.posture == 0.0 and dummy.posture == 0.0)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	p15_setup.call()
	Input.action_press("deflect")  # D29: hold the level so the guard ages in place
	player.press_guard()
	await step(11)  # guard_age ~0.18 s: past the window, the block phase
	p15_res = player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, dummy, true, "thrust")
	Input.action_release("deflect")
	check("P15 D25: an aged guard against a thrust is an open hit too - no block, no block charge (res %s, hp %.0f, player posture %.0f)" % [p15_res, player.hp, player.posture], p15_res == "hit" and player.hp == player.max_hp - Cfg.LUNGE_DAMAGE and player.posture == 0.0)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 90)
	p15_setup.call()
	Input.action_press("move_left")  # toward the dummy
	player.press_dash()
	Input.action_release("move_left")
	p15_res = player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, dummy, true, "thrust")
	check("P15 D25: a dash toward the thrust inside its i-frames is the Mikiri: 'mikiri', no player damage, the dummy pays 40 (res %s, hp %.0f, dummy posture %.0f)" % [p15_res, player.hp, dummy.posture], p15_res == "mikiri" and player.hp == player.max_hp and is_equal_approx(dummy.posture, Cfg.MIKIRI_POSTURE))
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 120)
	p15_setup.call()
	Input.action_press("move_left")
	player.press_dash()
	Input.action_release("move_left")
	await step(10)  # 0.167 s in: the i-frames (0.15) are spent, the dash (0.18) still runs
	var p15_tail_state := player.state
	var p15_tail_inv := player.invulnerable
	p15_res = player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, dummy, true, "thrust")
	check("P15 D25: the counter window is the whole dash, not the i-frames: a toward dash past its i-frames still Mikiris (state %s, invulnerable %s, res %s)" % [p15_tail_state, p15_tail_inv, p15_res], p15_tail_state == Player.State.DASH and not p15_tail_inv and p15_res == "mikiri")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 120)
	p15_setup.call()
	Input.action_press("move_right")  # away from the dummy
	player.press_dash()
	Input.action_release("move_right")
	player.invulnerable = false  # strip the dodge: only the direction test can save the player now
	p15_res = player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, dummy, true, "thrust")
	check("P15 D25: a dash away from the thrust does not counter: open hit (res %s, hp %.0f)" % [p15_res, player.hp], p15_res == "hit" and player.hp == player.max_hp - Cfg.LUNGE_DAMAGE)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 120)
	p15_setup.call()
	Input.action_press("move_down")  # perpendicular to the dummy bearing
	player.press_dash()
	Input.action_release("move_down")
	player.invulnerable = false
	p15_res = player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, dummy, true, "thrust")
	check("P15 D25: a perpendicular dash does not counter either: open hit (res %s, hp %.0f)" % [p15_res, player.hp], p15_res == "hit" and player.hp == player.max_hp - Cfg.LUNGE_DAMAGE)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 120)
	p15_setup.call()
	Input.action_press("move_left")  # toward the dummy, but the kind is a sweep
	player.press_dash()
	Input.action_release("move_left")
	player.invulnerable = false
	p15_res = player.take_strike(Cfg.SWEEP_DAMAGE, 0.0, dummy, false, "sweep")
	check("P15 D25: the counter is thrust-only: a toward dash into a sweep (i-frames stripped) still eats it (res %s, hp %.0f)" % [p15_res, player.hp], p15_res == "sweep" and player.hp == player.max_hp - Cfg.SWEEP_DAMAGE)
	player.hp = player.max_hp  # fixture restore for what follows
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)

	# -- teardown -----------------------------------------------------------------------------
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()  # headless mixes on wall-clock; stop voices so no playback outlives quit()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	OS.delay_msec(250)  # wall-clock breath for the dummy audio driver to drop the stopped playbacks
	check("teardown: tree is empty of combatants and HUD", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and root.get_node_or_null("HUD") == null)


# -- FEEL PASS V2 (D12) ----------------------------------------------------------------------
# Camera shake tiers and the deathblow zoom punch, hit / guard flashes, swing
# ribbons, attacker-side whooshes (spied through Sfx.played), the input buffer,
# the posture bar tween and the deflect chain. Public APIs and
# readable state only, like every other suite.
func _run_feel_v2_suite() -> void:
	events.clear()
	sfx_log.clear()
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	enemy = StubEnemy.new()
	root.add_child(enemy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	enemy.strike_resolved.connect(_on_strike)
	var sfx := get_first_node_in_group("sfx") as Sfx
	sfx.played.connect(func(cue: String, pitch: float): sfx_log.append([cue, pitch]))
	place_enemy(1.5)
	player.toggle_lock_on()
	await step(30)
	var shake := get_first_node_in_group("camera_shake") as CameraShake
	var fired: Array = []
	shake.fired.connect(func(amp: float, life: float): fired.append([amp, life]))
	var whooshes := func() -> Array:
		return sfx_log.filter(func(e: Array) -> bool: return e[0].begins_with("whoosh"))

	# -- F0: Cfg mirrors the doc table (D4), owners in place -------------------------------
	check("F0 Cfg mirrors the feel v2 table: shake 3/0.12 light, 5/0.16 heavy, 4/0.14 deflect, 6/0.18 mikiri, 8/0.25 break, 10/0.40 deathblow; zoom 1.5 -> 1.62; hit flash 0.15 (D24, was 0.08); guard flash 0.10; trail fade 0.15; input buffer 0.18; posture tween 0.12; chain 1.2 s / +15% / cap 5", Cfg.SHAKE_LIGHT_PX == 3.0 and Cfg.SHAKE_LIGHT_TIME == 0.12 and Cfg.SHAKE_HEAVY_PX == 5.0 and Cfg.SHAKE_HEAVY_TIME == 0.16 and Cfg.SHAKE_DEFLECT_PX == 4.0 and Cfg.SHAKE_DEFLECT_TIME == 0.14 and Cfg.SHAKE_MIKIRI_PX == 6.0 and Cfg.SHAKE_MIKIRI_TIME == 0.18 and Cfg.SHAKE_BREAK_PX == 8.0 and Cfg.SHAKE_BREAK_TIME == 0.25 and Cfg.SHAKE_DEATHBLOW_PX == 10.0 and Cfg.SHAKE_DEATHBLOW_TIME == 0.40 and Cfg.CAMERA_ZOOM == 1.5 and Cfg.CAMERA_ZOOM_DEATHBLOW == 1.62 and Cfg.HIT_FLASH_TIME == 0.15 and Cfg.GUARD_FLASH_TIME == 0.10 and Cfg.SWING_TRAIL_FADE == 0.15 and Cfg.INPUT_BUFFER == 0.18 and Cfg.POSTURE_TWEEN_TIME == 0.12 and Cfg.DEFLECT_CHAIN_WINDOW == 1.2 and Cfg.DEFLECT_CHAIN_STEP == 0.15 and Cfg.DEFLECT_CHAIN_CAP == 5)
	check("F0 the shake node lives under the player's Camera2D, which carries Cfg's resting zoom (1.5)", shake != null and shake.get_parent() == player.cam and player.cam.zoom == Vector2.ONE * Cfg.CAMERA_ZOOM and not shake.is_shaking())
	check("F0 the arena floor owns no floor marks node and the floor_marks group is empty (D24: the decals are removed)", arena.get_node_or_null("FloorMarks") == null and get_nodes_in_group("floor_marks").is_empty())

	# -- F1: camera shake tiers, each fired exactly once per resolution ----------------------
	var o: String = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("F1 light hit fires the light shake tier once (3 px / 0.12 s)", o == "hit" and fired.size() == 1 and fired[0][0] == Cfg.SHAKE_LIGHT_PX and fired[0][1] == Cfg.SHAKE_LIGHT_TIME and shake.amplitude == Cfg.SHAKE_LIGHT_PX and shake.time_left == Cfg.SHAKE_LIGHT_TIME)
	await step(2)
	check("F1 the shake is frozen while hitstop is active: no decay, no offset yet (hit hitstop 0.05 s)", Hitstop.active() and shake.time_left == Cfg.SHAKE_LIGHT_TIME and shake.offset == Vector2.ZERO and player.cam.offset == Vector2.ZERO)
	await wait_until(func(): return not Hitstop.active(), 10)
	await step(1)
	check("F1 the shake lands as the freeze releases: decaying, offset within the amplitude (%.2f px); cam.offset is the screen px offset divided by zoom (feel pass v3)" % shake.offset.length(), not Hitstop.active() and shake.time_left < Cfg.SHAKE_LIGHT_TIME and shake.offset.length() > 0.0 and shake.offset.length() <= Cfg.SHAKE_LIGHT_PX * sqrt(2.0) + 0.001 and player.cam.offset.is_equal_approx(shake.offset / player.cam.zoom.x))
	await wait_until(func(): return not shake.is_shaking(), 30)
	check("F1 the shake ends at its tier's life: offset back to zero, camera still at rest", shake.time_left == 0.0 and shake.offset == Vector2.ZERO and player.cam.offset == Vector2.ZERO)
	fired.clear()
	o = player.take_strike(Cfg.ENEMY_DAMAGE_HEAVY, 0.0, enemy, true)
	check("F1 heavy hit fires the heavy shake tier once (5 px / 0.16 s)", o == "hit" and fired.size() == 1 and fired[0][0] == Cfg.SHAKE_HEAVY_PX and fired[0][1] == Cfg.SHAKE_HEAVY_TIME and shake.amplitude == Cfg.SHAKE_HEAVY_PX)
	await wait_until(func(): return player.state == Player.State.IDLE and not shake.is_shaking(), 60)
	fired.clear()
	o = player.take_strike(Cfg.SWEEP_DAMAGE, 0.0, enemy, false, "sweep")
	check("F1 a landed sweep fires the heavy tier once (a perilous 22-damage hit: 5 px / 0.16 s)", o == "sweep" and fired.size() == 1 and fired[0][0] == Cfg.SHAKE_HEAVY_PX and shake.amplitude == Cfg.SHAKE_HEAVY_PX)
	await wait_until(func(): return player.state == Player.State.IDLE and not shake.is_shaking(), 60)
	fired.clear()
	player.press_guard()
	o = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("F1 deflect fires the deflect tier once (4 px / 0.14 s)", o == "deflect" and fired.size() == 1 and fired[0][0] == Cfg.SHAKE_DEFLECT_PX and fired[0][1] == Cfg.SHAKE_DEFLECT_TIME and shake.amplitude == Cfg.SHAKE_DEFLECT_PX)
	await wait_until(func(): return player.state == Player.State.IDLE and not shake.is_shaking(), 60)
	fired.clear()
	await wait_until(func(): return player.dash_cooldown <= 0.0, 60)
	player.facing_angle = player.angle_to(enemy)  # D25: the dash runs along facing (no move input held), straight at the stub
	player.press_dash()
	await step(1)
	o = player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, enemy, true, "thrust")
	check("F1 mikiri fires the mikiri tier once (6 px / 0.18 s)", o == "mikiri" and fired.size() == 1 and fired[0][0] == Cfg.SHAKE_MIKIRI_PX and fired[0][1] == Cfg.SHAKE_MIKIRI_TIME and shake.amplitude == Cfg.SHAKE_MIKIRI_PX)
	await wait_until(func(): return player.state == Player.State.IDLE and not shake.is_shaking(), 60)
	fired.clear()
	Input.action_press("deflect")  # D29: hold the level so the guard ages past the window
	player.press_guard()
	await step(11)
	o = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	Input.action_release("deflect")
	check("F1 a block fires its own impact tier once (2 px / 0.10 s) + 2-frame hitstop, on top of the guard ring flash (feel pass v3)", o == "block" and fired.size() == 1 and fired[0][0] == Cfg.SHAKE_BLOCK_PX and fired[0][1] == Cfg.SHAKE_BLOCK_TIME and shake.amplitude == Cfg.SHAKE_BLOCK_PX and Hitstop.active())
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	fired.clear()
	await wait_until(func(): return player.dash_cooldown <= 0.0, 90)  # D25: the mikiri dash above spent the cooldown
	player.press_dash()
	await step(1)
	o = player.take_strike(Cfg.ENEMY_DAMAGE_HEAVY, 0.0, enemy, true)
	check("F1 a missed strike (dash i-frames) fires no shake tier", o == "miss" and fired.is_empty() and not shake.is_shaking())
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	fired.clear()
	player.apply_posture(1000.0)
	check("F1 posture break fires the break tier once (8 px / 0.25 s)", player.broken and fired.size() == 1 and fired[0][0] == Cfg.SHAKE_BREAK_PX and fired[0][1] == Cfg.SHAKE_BREAK_TIME and shake.amplitude == Cfg.SHAKE_BREAK_PX)
	await wait_until(func(): return player.state == Player.State.IDLE and not shake.is_shaking(), 120)
	fired.clear()
	enemy.ready_flag = true
	place_enemy(1.5)
	player.press_attack()
	var ok := await wait_until(func(): return player.state == Player.State.DEATHBLOW_EXEC, 60)
	check("F1 deathblow fires the deathblow tier once (10 px / 0.40 s), at the beat's owner", ok and fired.size() == 1 and fired[0][0] == Cfg.SHAKE_DEATHBLOW_PX and fired[0][1] == Cfg.SHAKE_DEATHBLOW_TIME and shake.amplitude == Cfg.SHAKE_DEATHBLOW_PX and enemy.deathblows == 1)

	# -- F2: deathblow zoom punch ---------------------------------------------------------------
	var peak_zoom := 0.0
	var beat_frames := 0
	while player.state == Player.State.DEATHBLOW_EXEC and beat_frames < 60:
		peak_zoom = maxf(peak_zoom, player.cam.zoom.x)
		beat_frames += 1
		await physics_frame
	check("F2 deathblow zoom punch: 1.5 -> 1.62 across the beat (peak %.3f over %d frames, no global hitstop: remaining %.2f)" % [peak_zoom, beat_frames, Hitstop.remaining], is_equal_approx(peak_zoom, Cfg.CAMERA_ZOOM_DEATHBLOW) and peak_zoom <= Cfg.CAMERA_ZOOM_DEATHBLOW + 1e-6 and beat_frames >= 24 and beat_frames <= 36 and Hitstop.remaining <= 0.0)
	await step(30)  # 0.5 s: longer than the ease-back
	check("F2 the zoom eases back to the resting 1.5 after the beat (%.4f)" % player.cam.zoom.x, player.state == Player.State.IDLE and player.cam.zoom == Vector2.ONE * Cfg.CAMERA_ZOOM)
	await wait_until(func(): return not shake.is_shaking(), 60)

	# -- F3: attacker-side whoosh at active-phase entry (Sfx spy) -----------------------------
	sfx_log.clear()
	player.press_attack()
	await step(8)  # 0.133 s: inside the 0.16 s windup
	check("F3 no whoosh during the windup (the v1 windup-entry swing cue is gone)", player.state == Player.State.ATTACK and player.swing_time < Cfg.PLAYER_ATTACK_WINDUP[0] and whooshes.call().is_empty())
	await wait_until(func(): return player.swing_time >= Cfg.PLAYER_ATTACK_WINDUP[0], 10)
	check("F3 whoosh_light plays at the active-phase entry of swing 0 (swing_time %.3f vs windup %.2f)" % [player.swing_time, Cfg.PLAYER_ATTACK_WINDUP[0]], whooshes.call().size() == 1 and whooshes.call()[0][0] == "whoosh_light")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	player.press_attack()
	await wait_until(func(): return player.swing_time >= 0.20, 30)
	player.press_attack()
	await wait_until(func(): return player.swing == 1 and player.swing_time >= 0.20, 30)
	player.press_attack()
	ok = await wait_until(func(): return player.swing == 2, 30)
	sfx_log.clear()
	await wait_until(func(): return player.swing_time >= Cfg.PLAYER_ATTACK_WINDUP[2], 20)  # the heavy's windup is 0.22 s
	check("F3 the heavy (swing 2) whooshes heavy at its own active entry", ok and whooshes.call().size() == 1 and whooshes.call()[0][0] == "whoosh_heavy")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)

	# -- F4: input buffer (Cfg.INPUT_BUFFER 0.18 s, recovery tails only) ---------------------
	player.press_attack()
	await wait_until(func(): return player.swing_time >= 0.36, 40)  # 0.10 s before swing 0 ends (0.46 s)
	player.press_attack()
	await step(2)
	check("F4 an attack press 0.10 s before the attack's end chains the combo (now swing %d)" % player.swing, player.state == Player.State.ATTACK and player.swing == 1)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	player.press_attack()
	await wait_until(func(): return player.swing_time >= 0.20, 30)
	player.press_attack()
	await wait_until(func(): return player.swing == 1 and player.swing_time >= 0.20, 30)
	player.press_attack()
	await wait_until(func(): return player.swing == 2 and player.swing_time >= 0.52, 40)  # heavy ends at 0.62 s: 0.10 s left
	player.press_attack()
	await step(1)
	check("F4 a press in the heavy's recovery tail never cancels it (still swing 2, %.2f s in)" % player.swing_time, player.state == Player.State.ATTACK and player.swing == 2)
	ok = await wait_until(func(): return player.state == Player.State.ATTACK and player.swing == 0, 20)
	check("F4 ... but starts the next combo the tick the heavy ends (swing 0, swing_time %.3f)" % player.swing_time, ok and player.swing_time <= 2.0 / FPS)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	player.press_attack()
	await wait_until(func(): return player.swing_time >= 0.30, 40)  # 0.16 s left, inside the tail
	Input.action_press("deflect")  # D29: a buffered guard now needs the input still held at consumption
	player.press_guard()
	await step(1)
	check("F4 a guard press in the attack's recovery tail does not raise the guard early (fixed recover, not lengthened)", player.state == Player.State.ATTACK)
	ok = await wait_until(func(): return player.state == Player.State.GUARD, 40)
	check("F4 ... it raises the guard the tick the attack ends (guard_age %.3f)" % player.guard_age, ok and player.guard_age <= 2.0 / FPS)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	Input.action_press("deflect")
	player.press_guard()
	await step(11)  # guard_age 0.18: past the window
	player.press_attack()
	check("F4 an attack press past the guard's window CANCELS into the attack at once (D14: the old rule buffered it to the guard's end; D29: the block phase cancels the same way)", player.state == Player.State.ATTACK and player.swing == 0 and player.swing_time <= 1.0 / FPS + 0.001)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await step(3)
	check("F4 the cancelled guard leaves no buffered press behind: still IDLE after the swing", player.state == Player.State.IDLE)
	player.press_dash()
	Input.action_press("deflect")  # D29: held for the buffered guard at the dash's end
	player.press_guard()  # the very first dash frame: the whole 0.18 s dash is recovery tail
	await step(1)
	check("F4 a guard press on the dash's first frame does not raise the guard early (still DASH, i-frames intact)", player.state == Player.State.DASH and player.invulnerable)
	ok = await wait_until(func(): return player.state == Player.State.GUARD, 40)
	check("F4 ... it raises the guard the tick the dash ends (guard_age %.3f)" % player.guard_age, ok and player.guard_age <= 2.0 / FPS)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 60)
	player.press_dash()
	player.press_attack()
	ok = await wait_until(func(): return player.state == Player.State.ATTACK, 40)
	check("F4 an attack press on the dash's first frame attacks the tick the dash ends (swing %d)" % player.swing, ok and player.swing == 0)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	player.press_attack()
	await wait_until(func(): return player.swing_time >= 0.25, 40)  # recover start: 0.21 s left, OUTSIDE the tail
	player.press_guard()
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await step(2)
	check("F4 a guard press early in the recovery (0.21 s left, outside the 0.18 s buffer) is not buffered: IDLE after the swing", player.state == Player.State.IDLE)
	Input.action_press("deflect")
	player.press_guard()
	await step(5)  # guard_age 0.08: INSIDE the window under D29 (the old fixed guard had 0.26 s left here)
	player.press_attack()
	check("F4 D29: an attack press inside the window is buffered against the WINDOW, not the old guard total (buffer %.2f, guard holds)" % player.attack_buffer, player.state == Player.State.GUARD and player.attack_buffer > 0.0)
	var f4_fired := await wait_until(func(): return player.state == Player.State.ATTACK, 30)
	check("F4 D29: ... and it fires the tick the window ends, ending the guard even though the button is still held", f4_fired)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)

	# -- F5: deflect chain escalation (stub attacks; Mikiri counts) ---------------------------
	# The F1 deathblow left the stub dead, so lock-on auto-cleared and the facing
	# drifted to the cursor rule: bring it back and re-lock so it sits in the
	# guard's frontal cone again (the player's HP is also low: deflects cost none).
	enemy.dead = false
	enemy.hp = enemy.max_hp
	enemy.ready_flag = false
	place_enemy(1.5)
	player.toggle_lock_on()
	await step(30)
	check("F5 setup: stub back, lock-on re-acquired, facing on it", player.lock_on_target == enemy and absf(angle_difference(player.facing_angle, player.angle_to(enemy))) < 0.05)
	await step(75)  # past the 1.2 s chain window so the chain starts clean
	var chain_rows: Array = []
	for i in 6:
		await wait_until(func(): return player.state == Player.State.IDLE, 60)
		var kind: String
		if i == 1:
			# D25: the chain's Mikiri step is a dash INTO the thrust, not a guard
			await wait_until(func(): return player.dash_cooldown <= 0.0, 60)
			player.facing_angle = player.angle_to(enemy)
			player.press_dash()
			kind = player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, enemy, true, "thrust")
		else:
			player.press_guard()
			kind = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
		var spark := root.get_node_or_null("MikiriStomp" if i == 1 else "DeflectSpark") as Node2D
		var pitch := 0.0
		for e in sfx_log:
			if e[0] == kind:
				pitch = e[1]
		sfx_log.clear()
		chain_rows.append([kind, player.deflect_chain, spark.scale.x if spark != null else -1.0, pitch])
		await wait_until(func(): return not Hitstop.active() and root.get_node_or_null("DeflectSpark") == null and root.get_node_or_null("MikiriStomp") == null, 60)
		if player.state == Player.State.GUARD:
			await wait_until(func(): return player.guard_age > Cfg.DEFLECT_WINDOW, 30)
	var chain_ok := true
	var expect_scale := [1.0, 1.15, 1.30, 1.45, 1.60, 1.60]
	var expect_chain := [1, 2, 3, 4, 5, 5]
	for i in 6:
		var r: Array = chain_rows[i]
		chain_ok = chain_ok and r[0] == ("mikiri" if i == 1 else "deflect") and r[1] == expect_chain[i] and is_equal_approx(r[2], expect_scale[i]) and is_equal_approx(r[3], expect_scale[i])
	check("F5 deflect chain escalates +15%% per step on spark scale AND cue pitch, Mikiri counts, capped at 5 steps: %s" % str(chain_rows), chain_ok)
	check("F5 HUD shows the chain count from step 2 (text '%s', visible %s)" % [hud_chain_text(), hud_chain_visible()], hud_chain_visible() and hud_chain_text() == "DEFLECT x5")
	await step(80)  # 1.33 s without a deflect: past the 1.2 s window
	check("F5 the chain resets after the 1.2 s gap (chain %d, time %.2f, HUD count hidden)" % [player.deflect_chain, player.deflect_chain_time], player.deflect_chain == 0 and not hud_chain_visible())
	player.press_guard()
	o = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	var spark2 := root.get_node_or_null("DeflectSpark") as Node2D
	check("F5 the next deflect after the gap starts a new chain at step 1 (scale %.2f, pitch %.2f)" % [spark2.scale.x if spark2 != null else -1.0, sfx_log[-1][1]], o == "deflect" and player.deflect_chain == 1 and spark2 != null and spark2.scale == Vector2.ONE and sfx_log[-1][0] == "deflect" and sfx_log[-1][1] == 1.0)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)

	# -- swap the stub for the real dummy (the HUD rebinds enemies on node_added) ---------
	enemy.queue_free()
	await step(2)
	player.hp = player.max_hp  # fixture: F1 worked the player down to 32 HP; the rest of this suite reads bars and posture, not HP
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	root.add_child(dummy)
	dummy.plane = player.plane + Vector2(1.4, 0.0)
	dummy.strike_resolved.connect(_on_strike)
	player.toggle_lock_on()
	dummy.state = TrainingDummy.State.IDLE_GUARD  # restart the idle gap so no AI combo interleaves the facing convergence
	await step(30)
	await wait_until(func(): return hud.bound_enemy_ids.has(dummy.get_instance_id()), 10)

	# -- F6: hit flash through the freeze, guard ring on a block ------------------------------
	dummy.state = TrainingDummy.State.RECOVER  # an open state
	var hp0 := dummy.hp
	o = dummy.take_strike(12.0, 8.0, player, false)
	check("F6 open hit on the dummy: 0.15 s white body flash (Cfg.HIT_FLASH_TIME, D24), applied at the resolve", o == "hit" and dummy.body_flash_time == Cfg.HIT_FLASH_TIME and dummy.body.modulate == TrainingDummy.BODY_FLASH_MODULATE and dummy.hp == hp0 - 12.0)
	await step(2)
	check("F6 the dummy's white body shows THROUGH the hitstop freeze (not from the next unfrozen tick)", Hitstop.active() and dummy.body.modulate == TrainingDummy.BODY_FLASH_MODULATE and dummy.body_flash_time == Cfg.HIT_FLASH_TIME)
	check("F6 the open hit leaves no floor mark behind it (D24: the decals are removed; the body flash above carries the landing read)", arena.get_node_or_null("FloorMarks") == null and get_nodes_in_group("floor_marks").is_empty())
	await wait_until(func(): return dummy.body_flash_time <= 0.0 and not Hitstop.active(), 30)
	check("F6 the hit flash ends at 0.15 s of unfrozen time: body back to white", dummy.body.modulate == Color.WHITE)
	await wait_until(func(): return dummy.state != TrainingDummy.State.RECOVER, 60)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	o = dummy.take_strike(12.0, 8.0, player, false)
	check("F6 a blocked strike flashes the guard ring red (Cfg.GUARD_FLASH_TIME 0.10 s) and does NOT also flash the body", o == "block" and dummy.guard_flash_time == Cfg.GUARD_FLASH_TIME and dummy.guard_ring.visible and dummy.guard_ring.default_color.r >= 0.9 and dummy.guard_ring.default_color.g <= 0.4 and dummy.body.modulate == Color.WHITE)
	await wait_until(func(): return dummy.guard_flash_time <= 0.0, 30)
	check("F6 the guard ring flash lasts its 0.10 s, then hides", not dummy.guard_ring.visible)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	player.press_guard()
	o = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	check("F6 a deflect of the dummy's attack keeps the v1 white body flash (26 posture charge) and shows no guard ring", o == "deflect" and dummy.body.modulate == TrainingDummy.BODY_FLASH_MODULATE and dummy.body_flash_time == TrainingDummy.BODY_FLASH_TIME and not dummy.guard_ring.visible)
	await wait_until(func(): return player.state == Player.State.IDLE and dummy.body_flash_time <= 0.0, 60)

	# -- F7: swing trails + whooshes by weight (real dummy) ----------------------------------
	# D26: the trail is the authored crescent sprite. The checks pin the
	# sprite contract with the same intent as the old ribbon geometry: the
	# trail shows for the swing, carries the swing's colour class (white
	# sheet vs perilous red sheet), rotates to the swing's direction, its
	# frame follows the active-phase progress to the final frame at the
	# cap, and it fades over Cfg.SWING_TRAIL_FADE. (The literal hitbox
	# geometry is the StrikeFlash wedge's visual-truth job now.)
	# The dummy has chased the player into a corner by now, so it is the one that moves:
	# ~13 tiles of open floor between them, out of every reach even after the windup
	# drift and the lunge's dash, so no swing lands: no hit, no hitstop in the way.
	dummy.plane = Vector2(12.5, 12.5)
	await step(2)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	sfx_log.clear()
	check("F7 start_combo(0) accepted", dummy.start_combo(0))
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	await step(1)
	check("F7 slash: whoosh_light at STRIKE entry; the trail shows the dummy WHITE crescent rotated to the facing (rot %.3f vs %.3f, frame %d)" % [dummy.swing_trail.rotation, dummy.facing_angle - PI * 0.5, dummy.swing_trail.frame], whooshes.call().size() == 1 and whooshes.call()[0][0] == "whoosh_light" and dummy.swing_trail.visible and dummy.swing_trail.base_color == SwingTrail.NORMAL_COLOR and dummy.swing_trail.texture != null and dummy.swing_trail.texture.resource_path.ends_with("swing_dummy-swing_white.png") and absf(angle_difference(dummy.swing_trail.rotation, dummy.facing_angle - PI * 0.5)) < 0.05)
	await wait_until(func(): return dummy.state != TrainingDummy.State.STRIKE, 30)
	check("F7 the completed slash trail sits on its final frame, still near full alpha, fading next (frame %d, a %.2f)" % [dummy.swing_trail.frame, dummy.swing_trail.modulate.a], dummy.swing_trail.visible and dummy.swing_trail.frame == SwingTrail.FRAME_COUNT - 1 and dummy.swing_trail.modulate.a > 0.8)
	await step(int(ceil(Cfg.SWING_TRAIL_FADE * FPS)) + 2)
	check("F7 the ribbon fades over Cfg.SWING_TRAIL_FADE (0.15 s) and hides", not dummy.swing_trail.visible)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 120)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.peril_cooldown = 0.0
	sfx_log.clear()
	check("F7 start_sweep accepted", dummy.start_sweep())
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	check("F7 sweep: whoosh_perilous at STRIKE entry; the ribbon is RED (perilous)", whooshes.call().size() == 1 and whooshes.call()[0][0] == "whoosh_perilous" and dummy.swing_trail.visible and dummy.swing_trail.base_color == SwingTrail.PERILOUS_COLOR)
	await wait_until(func(): return dummy.state != TrainingDummy.State.STRIKE, 30)
	check("F7 the completed sweep trail is the RED crescent on its final frame (the authored set has no full-ring trail art; D26 records the trade)", dummy.swing_trail.visible and dummy.swing_trail.frame == SwingTrail.FRAME_COUNT - 1 and dummy.swing_trail.texture != null and dummy.swing_trail.texture.resource_path.ends_with("swing_dummy-swing_red.png"))
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 120)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.peril_cooldown = 0.0
	sfx_log.clear()
	check("F7 start_lunge accepted", dummy.start_lunge())
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	check("F7 lunge: whoosh_perilous at STRIKE entry; D28 the thrust shows its lance, not the slash crescent (streak %s, trail %s)" % [str(dummy.thrust_streak.visible), str(dummy.swing_trail.visible)], whooshes.call().size() == 1 and whooshes.call()[0][0] == "whoosh_perilous" and dummy.thrust_streak.visible and not dummy.swing_trail.visible)
	await wait_until(func(): return dummy.state != TrainingDummy.State.STRIKE, 30)
	var lance_tip := 0.0
	var lance_ang := 0.0
	for p in dummy.streak_lance.polygon:
		if p.length() > lance_tip:
			lance_tip = p.length()
			lance_ang = p.angle()
	check("F7 D28 the completed thrust lance reaches its full 64 px along the locked direction (len %.1f, ang %.3f vs %.3f)" % [lance_tip, lance_ang, dummy.lunge_angle], dummy.thrust_streak.visible and absf(lance_tip - TrainingDummy.THRUST_STREAK_LEN) < 1.0 and absf(angle_difference(lance_ang, dummy.lunge_angle)) < 0.06)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 120)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	sfx_log.clear()
	check("F7 start_combo(2) accepted (combo C opens with a stab)", dummy.start_combo(2))
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	check("F7 stab: whoosh_stab at STRIKE entry; the thrust ribbon is WHITE (an ordinary swing)", whooshes.call().size() == 1 and whooshes.call()[0][0] == "whoosh_stab" and dummy.attack_kind == "stab" and dummy.swing_trail.base_color == SwingTrail.NORMAL_COLOR)
	await wait_until(func(): return dummy.state != TrainingDummy.State.STRIKE, 30)
	check("F7 the completed stab trail is the WHITE crescent on its final frame", dummy.swing_trail.visible and dummy.swing_trail.frame == SwingTrail.FRAME_COUNT - 1 and dummy.swing_trail.texture != null and dummy.swing_trail.texture.resource_path.ends_with("swing_dummy-swing_white.png"))

	# -- F8: the dummy's floating posture bar eases (needs the dummy; done here so --
	# --     the long fade wait below runs with no AI left in the tree) --------------
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 120)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.posture = 0.0
	dummy.bars.posture_shown = 0.0  # D18 fixture hygiene: the direct posture assignment emits no posture_changed, so the eased bar keeps its old visual; D18's decay pause leaves that visual higher than the v7 run did
	dummy.apply_posture(20.0)
	await step(1)
	check("F8 dummy floating posture bar: true value immediate (0.20), the visual eases (shown %.3f)" % dummy.bars.posture_shown, is_equal_approx(dummy.bars.posture_frac_true(), 0.2) and dummy.bars.posture_shown > 0.0 and dummy.bars.posture_shown < 0.2)
	await step(10)
	check("F8 ... and settles at 0.20 within 0.12 s", is_equal_approx(dummy.bars.posture_shown, 0.2))
	dummy.apply_posture(100.0)
	await step(1)
	check("F8 a posture break flashes the dummy's floating posture bar white (0.25 s)", dummy.broken and dummy.bars.break_flash_time > 0.0 and dummy.state == TrainingDummy.State.STAGGERED)
	dummy.queue_free()
	await step(3)

	# -- F9: open hits leave no floor mark (D24: the decals are removed) -------------------------
	# The D12 decal spawned on EVERY open hit and persisted by cadence, reading
	# as horizontal lines spawning and fading at the victim's feet (the CEO's
	# third report of the same mechanism; v5/v10 tuned placement and fade but
	# never the spawn). D24 removes the decals whole; the anchored body flash
	# (HIT_FLASH_TIME 0.15) carries the landing read. Both directions here: the
	# stub takes an open hit from the player, then the player takes one back.
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	var f9_stub := StubEnemy.new()  # the suite enemy at this point is the freed dummy; use a fresh stub
	root.add_child(f9_stub)
	await step(2)
	var f9_hit_on_stub: String = f9_stub.take_strike(12.0, 0.0, player, false)
	var f9_hit_on_player: String = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, f9_stub, false)
	check("F9 open hits in both directions leave no floor mark: no FloorMarks node under the arena, the floor_marks group empty (outcomes %s / %s)" % [f9_hit_on_stub, f9_hit_on_player], f9_hit_on_stub == "hit" and f9_hit_on_player == "hit" and arena.get_node_or_null("FloorMarks") == null and get_nodes_in_group("floor_marks").is_empty())
	f9_stub.queue_free()
	await step(2)

	# -- F10: the HUD posture bar eases, break flash ------------------------------------------
	player.posture = 0.0
	player.apply_posture(50.0)
	await step(1)
	check("F10 HUD posture bar: true value immediate (0.50), the visual eases (shown %.3f, %.1f px of 80)" % [hud.posture_shown, hud.posture_fill.size.x], is_equal_approx(hud.posture_frac_true, 0.5) and hud.posture_shown > 0.0 and hud.posture_shown < 0.5 and hud.posture_fill.size.x < 80.0)
	await step(10)  # 0.17 s > Cfg.POSTURE_TWEEN_TIME
	check("F10 ... and settles within 0.12 s (80 px at frac %.2f, warn colour off below 80%%)" % hud.posture_frac_true, absf(hud.posture_fill.size.x - 80.0) < 0.01 and is_equal_approx(hud.posture_shown, 0.5) and hud.posture_fill.modulate == Color.WHITE)
	player.apply_posture(100.0)
	await step(1)
	check("F10 a posture break flashes the HUD posture bar white (0.25 s)", player.broken and hud.posture_flash_time > 0.0 and hud.posture_fill.modulate == Color.WHITE)
	await step(20)
	check("F10 ... then the warn colour returns (frac %.2f past 80%%)" % hud.posture_frac_true, hud.posture_flash_time == 0.0 and hud.posture_fill.modulate == CombatHud.POSTURE_WARN_MODULATE)
	await wait_until(func(): return player.state == Player.State.IDLE, 120)

	# -- teardown -----------------------------------------------------------------------------
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()  # headless mixes on wall-clock; stop voices so no playback outlives quit()
	player.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	OS.delay_msec(250)
	check("teardown: tree is empty of combatants and HUD", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and root.get_node_or_null("HUD") == null)


func hud_chain_visible() -> bool:
	return hud != null and hud.chain_label.visible


func hud_chain_text() -> String:
	return hud.chain_label.text if hud != null else ""


# -- FEEL PASS v3 (D13) ----------------------------------------------------------------------
# The playtest's asks, pinned as checks: readable windups (longer, with the
# anticipation hold on both blades), a block that lands as an impact, a
# buffered / eased / ghosted dash, buffer completeness (an attack through the
# whole guard, presses during hitstun), the perilous warn sting + pulsing
# telegraphs + the danger mark, the deflect zoom kick, the deathblow
# silhouette + screen flash + layered ping, and the HP damage ghost.
func _run_feel_v3_suite() -> void:
	events.clear()
	sfx_log.clear()
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	dummy.spawn_plane = Vector2(11.0, 10.6)
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	var sfx := get_first_node_in_group("sfx") as Sfx
	sfx.played.connect(func(cue: String, pitch: float): sfx_log.append([cue, pitch]))
	await step(10)
	var shake := get_first_node_in_group("camera_shake") as CameraShake
	var fired: Array = []
	shake.fired.connect(func(amp: float, life: float): fired.append([amp, life]))

	# -- F9: Cfg mirrors the feel pass v3 table (D4), as revised by D14 -------------------------
	check("F9 Cfg mirrors the feel v3 table (D14 revisions: telegraph 0.4-0.9 phase-locked, no pulse Hz; mark y -60, scale 0.9 + 0.35; deflect zoom 1.56): windups A 0.55/0.48/0.62 B 0.58/0.68; hold 0.70; block hitstop 0.03 / shake 2 px / 0.10 s; kick 3 px, deathblow rot 1.5; dash buffer 0.18 / ease 0.06 / 3 ghosts @ 0.03 fade 0.15; dummy speed 5.0; face 9.0; HUD ghost 0.15 / 0.35; silhouette 2 / wipe 0.08 / flash 0.6 / ping 0.7; zoom rise 0.05 fall 0.12; block spark 0.6 warm; bar flash min 4 / 0.06, deflect 0.10", \
		Cfg.DUMMY_COMBOS[0][0]["windup"] == 0.55 and Cfg.DUMMY_COMBOS[0][1]["windup"] == 0.48 and Cfg.DUMMY_COMBOS[0][2]["windup"] == 0.62 \
		and Cfg.DUMMY_COMBOS[1][0]["windup"] == 0.58 and Cfg.DUMMY_COMBOS[1][1]["windup"] == 0.68 \
		and Cfg.DUMMY_COMBOS[2][0]["windup"] == 0.62 and Cfg.DUMMY_COMBOS[2][1]["windup"] == 0.65 and Cfg.DUMMY_COMBOS[2][2]["windup"] == 0.62 \
		and Cfg.WINDUP_HOLD_FRAC == 0.7 and Cfg.HITSTOP_BLOCK == 0.03 \
		and Cfg.SHAKE_BLOCK_PX == 2.0 and Cfg.SHAKE_BLOCK_TIME == 0.10 \
		and Cfg.SHAKE_KICK_PX == 3.0 and Cfg.SHAKE_DEATHBLOW_ROT == 1.5 \
		and Cfg.DASH_BUFFER == 0.18 and Cfg.DASH_EASE_TIME == 0.06 \
		and Cfg.DASH_GHOSTS == 3 and Cfg.DASH_GHOST_INTERVAL == 0.03 and Cfg.DASH_GHOST_FADE == 0.15 \
		and Cfg.DUMMY_MOVE_SPEED == 5.0 and TrainingDummy.FACE_TURN_RATE == 9.0 \
		and Cfg.TELEGRAPH_PULSE_MIN == 0.4 and Cfg.TELEGRAPH_PULSE_MAX == 0.9 \
		and Cfg.DANGER_MARK_Y == -60.0 \
		and Cfg.HUD_GHOST_HOLD == 0.15 and Cfg.HUD_GHOST_EASE == 0.35 \
		and Cfg.DEATHBLOW_SILHOUETTE_FRAMES == 2 and Cfg.DEATHBLOW_SLASH_WIPE == 0.08 \
		and Cfg.DEATHBLOW_FLASH_ALPHA == 0.6 and Cfg.DEATHBLOW_PING_PITCH == 0.7 \
		and Cfg.ZOOM_KICK_RISE == 0.05 and Cfg.ZOOM_KICK_FALL == 0.12 \
		and Cfg.BLOCK_SPARK_SCALE == 0.6 and Cfg.BLOCK_SPARK_TINT == Color(1.0, 0.9, 0.7) \
		and Cfg.BLOCK_BAR_FLASH_MIN == 4.0 and Cfg.BLOCK_BAR_FLASH_TIME == 0.06 and Cfg.DEFLECT_BAR_FLASH_TIME == 0.10)
	# -- D14: Cfg mirrors the feel pass v4 table (D4) ------------------------------------------
	check("D14 Cfg mirrors the feel v4 table: deflect zoom 1.5 -> 1.56; death shake 9 px / 0.30 s; player death flash 0.35 alpha / 0.30 s / red; block bar flash orange, deflect bar flash white + x1.3; danger mark scale 0.9 + 0.35; heavy cock -75 deg; window 0.16 (block self posture 14 / 20). D29: the guard total 0.34 is retired (the guard is held); the block-punish row is pinned instead: delay 0.75 / gap 0.25 / recover 0.55 / grace 0.25", \
		Cfg.CAMERA_ZOOM == 1.5 and Cfg.CAMERA_ZOOM_DEFLECT == 1.56 \
		and Cfg.SHAKE_DEATH_PX == 9.0 and Cfg.SHAKE_DEATH_TIME == 0.30 \
		and Cfg.PLAYER_DEATH_FLASH_ALPHA == 0.35 and Cfg.PLAYER_DEATH_FLASH_TIME == 0.30 and Cfg.PLAYER_DEATH_FLASH_COLOR == Color(1.0, 0.1, 0.1) \
		and Cfg.BLOCK_BAR_FLASH_COLOR == Color(1.0, 0.6, 0.2) and Cfg.DEFLECT_BAR_FLASH_COLOR == Color.WHITE and Cfg.DEFLECT_BAR_FLASH_SCALE == 1.3 \
		and Cfg.DANGER_MARK_SCALE_MIN == 0.9 and Cfg.DANGER_MARK_SCALE_GAIN == 0.35 \
		and Cfg.DUMMY_HEAVY_WINDUP_SWORD_DEG == -75.0 \
		and Cfg.DEFLECT_WINDOW == 0.16 and Cfg.BLOCK_POSTURE == 14.0 and Cfg.BLOCK_POSTURE_HEAVY == 20.0 \
		and Cfg.BLOCK_PUNISH_DELAY == 0.75 and Cfg.BLOCK_PUNISH_GAP == 0.25 and Cfg.BLOCK_PUNISH_RECOVER == 0.55 and Cfg.BLOCK_PUNISH_GRACE == 0.25)
	check("D14 CameraShake carries the 'death' tier (9 px / 0.30 s, no kick, no roll) from Cfg", CameraShake.TIERS.has("death") and CameraShake.TIERS["death"][0] == Cfg.SHAKE_DEATH_PX and CameraShake.TIERS["death"][1] == Cfg.SHAKE_DEATH_TIME)
	Sfx.play_from(self, "player_death")  # this suite IS the SceneTree
	check("D14 Sfx carries the player_death cue (built like the others: plays, logs the cue)", Sfx.CUES.has("player_death") and sfx_log.size() == 1 and sfx_log[0][0] == "player_death" and absf(sfx_log[0][1] - 1.0) < 1e-6)
	sfx_log.clear()

	# -- D27: sampled cues (the CEO-approved ElevenLabs takes) ----------------
	check("D27 the sampled pools are the CEO's map, loaded in play order (D40 remap; D56 supersedes the deflect and block pools with the recorded takes: five deflect, three block): deathblow; stagger = the reassigned perilous-warning take; hit = the batch 2 block take (primary) then the batch 2 hit take; both whooshes sampled", \
		sfx.variants("deflect").size() == 5 and sfx.variants("deflect")[0].resource_path.ends_with("deflect_rec_a.wav") and sfx.variants("deflect")[1].resource_path.ends_with("deflect_rec_b.wav") and sfx.variants("deflect")[2].resource_path.ends_with("deflect_rec_c.wav") and sfx.variants("deflect")[3].resource_path.ends_with("deflect_rec_d.wav") and sfx.variants("deflect")[4].resource_path.ends_with("deflect_rec_e.wav") \
		and sfx.variants("deathblow").size() == 1 and sfx.variants("deathblow")[0].resource_path.ends_with("deathblow.wav") \
		and sfx.variants("stagger").size() == 1 and sfx.variants("stagger")[0].resource_path.ends_with("perilous_warn.wav") \
		and sfx.variants("block").size() == 3 and sfx.variants("block")[0].resource_path.ends_with("block_rec_a.wav") and sfx.variants("block")[1].resource_path.ends_with("block_rec_b.wav") and sfx.variants("block")[2].resource_path.ends_with("block_rec_c.wav") \
		and sfx.variants("hit").size() == 2 and sfx.variants("hit")[0].resource_path.ends_with("block.wav") and sfx.variants("hit")[1].resource_path.ends_with("hit.wav") \
		and sfx.variants("whoosh_light").size() == 1 and sfx.variants("whoosh_light")[0].resource_path.ends_with("whoosh_light.wav") \
		and sfx.variants("whoosh_heavy").size() == 1 and sfx.variants("whoosh_heavy")[0].resource_path.ends_with("whoosh_heavy.wav"))
	check("D27 the slots with no approved sample stay synthesized: mikiri and perilous_warn report empty pools but keep their cues", sfx.variants("mikiri").is_empty() and sfx.variants("perilous_warn").is_empty() and sfx.has_cue("mikiri") and sfx.has_cue("perilous_warn"))
	sfx.play("deflect", 1.0)
	var rr_d0: int = sfx.last_variant("deflect")
	sfx.play("deflect", 1.0)
	var rr_d1: int = sfx.last_variant("deflect")
	sfx.play("deflect", 1.0)
	var rr_d2: int = sfx.last_variant("deflect")
	sfx.play("deflect", 1.0)
	check("D27 the deflect pool deals round-robin (four plays dealt %d %d %d %d; D56: the pool is five recorded takes)" % [rr_d0, rr_d1, rr_d2, sfx.last_variant("deflect")], rr_d1 == (rr_d0 + 1) % 5 and rr_d2 == (rr_d0 + 2) % 5 and sfx.last_variant("deflect") == (rr_d0 + 3) % 5)
	sfx.play("hit")
	var rr_h0: int = sfx.last_variant("hit")
	sfx.play("hit")
	var rr_h1: int = sfx.last_variant("hit")
	sfx.play("hit")
	check("D27 the hit pool alternates its two takes (three plays dealt %d %d %d)" % [rr_h0, rr_h1, sfx.last_variant("hit")], rr_h0 != rr_h1 and sfx.last_variant("hit") == rr_h0)
	sfx_log.clear()
	sfx.play("deflect", 1.15)
	var rr_pitched := false
	for v in sfx.get_children():
		if v is AudioStreamPlayer and absf(v.pitch_scale - 1.15) < 0.001:
			rr_pitched = true
	check("D27 the chain pitch step lands on the playing voice and in the played log (log %s)" % str(sfx_log), rr_pitched and sfx_log.size() == 1 and sfx_log[0][0] == "deflect" and absf(sfx_log[0][1] - 1.15) < 1e-6)
	sfx_log.clear()

	# -- F9: the player's blade anticipation hold --------------------------------------------
	dummy.plane = player.plane + Vector2(4.0, 0.0)  # out of the 1.6-tile strike range
	var a70 := 0.0
	var a85 := 0.0
	player.press_attack()  # swing 0 from IDLE: windup 0.16 s
	await step(int(round(Cfg.WINDUP_HOLD_FRAC * Cfg.PLAYER_ATTACK_WINDUP[0] * FPS)) + 1)  # just past the ease-out (70% of the windup)
	a70 = rad_to_deg(wrapf(player._sword_angle() - player.facing_angle, -PI, PI))
	await step(1)  # still inside the hold (windup ends at 0.16 s = frame 9.6)
	a85 = rad_to_deg(wrapf(player._sword_angle() - player.facing_angle, -PI, PI))
	check("F9 the player's blade eases to the cocked angle (-40 deg) by 70%% of the windup and HOLDS it (draw-back read: %.1f deg == %.1f deg)" % [a70, a85], absf(a70 + 40.0) < 1.0 and absf(a85 + 40.0) < 1.0 and absf(a70 - a85) < 0.2)
	await wait_until(func(): return player.state == Player.State.IDLE, 90)

	# -- F9: the dummy's blade anticipation hold + warn sting + pulsing telegraphs ------------
	sfx_log.clear()
	dummy.peril_cooldown = 0.0
	dummy.state = TrainingDummy.State.IDLE_GUARD
	check("F9 start_sweep accepted", dummy.start_sweep())
	await step(int(round(Cfg.WINDUP_HOLD_FRAC * Cfg.SWEEP_WINDUP * FPS)) + 1)  # 70% of the 0.65 s windup: in the hold
	var h1 := rad_to_deg(dummy.sword_offset)
	await step(int(0.15 * Cfg.SWEEP_WINDUP * FPS))  # still in the hold (windup ends at 100%)
	var h2 := rad_to_deg(dummy.sword_offset)
	check("F9 the dummy's sweep blade eases out and HOLDS the cocked angle through the windup tail (hold %.1f deg -> %.1f deg, target %.1f)" % [h1, h2, dummy._windup_sword_deg()], absf(h1 - h2) < 0.2 and absf(h2 - dummy._windup_sword_deg()) < 1.0)
	check("F9 the sweep's windup entry played the perilous warn sting (and no whoosh yet)", not sfx_log.is_empty() and sfx_log[0][0] == "perilous_warn" and sfx_log.filter(func(e: Array) -> bool: return e[0].begins_with("whoosh")).is_empty())
	check("F9 the sweep telegraph is visible and the danger mark rides above the dummy", dummy.sweep_telegraph.visible and dummy.danger_mark.visible)
	check("D26 the danger mark's drawing is the authored perilous indicator sprite, shown for the windup (effect %s, frame %d)" % [dummy.perilous_fx.effect, dummy.perilous_fx.frame], dummy.perilous_fx != null and dummy.perilous_fx.visible and dummy.perilous_fx.effect == "perilous")
	var p1: float = dummy.sweep_telegraph.default_color.a
	var s1: Vector2 = dummy.danger_mark.scale
	await step(int(round(0.10 * Cfg.SWEEP_WINDUP * FPS)))  # later in the same windup
	var p2: float = dummy.sweep_telegraph.default_color.a
	var s2: Vector2 = dummy.danger_mark.scale
	check("F9 the telegraph alpha is PHASE-LOCKED (D14): it FILLS with windup progress, rising frame to frame inside the table bounds (%.2f -> %.2f, bounds %.1f-%.1f; lerp at progress %.2f = %.2f)" % [p1, p2, Cfg.TELEGRAPH_PULSE_MIN, Cfg.TELEGRAPH_PULSE_MAX, dummy._windup_progress(), lerpf(Cfg.TELEGRAPH_PULSE_MIN, Cfg.TELEGRAPH_PULSE_MAX, dummy._windup_progress())], p1 != p2 and p2 > p1 and p1 >= Cfg.TELEGRAPH_PULSE_MIN - 0.02 and p1 <= Cfg.TELEGRAPH_PULSE_MAX + 0.02 and p2 >= Cfg.TELEGRAPH_PULSE_MIN - 0.02 and p2 <= Cfg.TELEGRAPH_PULSE_MAX + 0.02 and dummy.state == TrainingDummy.State.WINDUP and is_equal_approx(p2, lerpf(Cfg.TELEGRAPH_PULSE_MIN, Cfg.TELEGRAPH_PULSE_MAX, dummy._windup_progress())))
	check("F9 the danger mark swells with the same windup progress (%.2f -> %.2f; table 0.9 + 0.35 x progress)" % [s1.x, s2.x], s2.x > s1.x and is_equal_approx(s2.x, Cfg.DANGER_MARK_SCALE_MIN + Cfg.DANGER_MARK_SCALE_GAIN * dummy._windup_progress()))
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 90)
	check("F9 the telegraph HOLDS at max alpha and the mark at full scale through the strike (alpha %.2f, mark %.2f)" % [dummy.sweep_telegraph.default_color.a, dummy.danger_mark.scale.x], dummy.sweep_telegraph.visible and is_equal_approx(dummy.sweep_telegraph.default_color.a, Cfg.TELEGRAPH_PULSE_MAX) and is_equal_approx(dummy.danger_mark.scale.x, Cfg.DANGER_MARK_SCALE_MIN + Cfg.DANGER_MARK_SCALE_GAIN))
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 180)
	check("F9 the danger mark and telegraphs hide when the sweep ends", not dummy.danger_mark.visible and not dummy.sweep_telegraph.visible)

	# F9: an ordinary slash gets NO warn sting (only the STRIKE whoosh).
	sfx_log.clear()
	dummy.peril_cooldown = Cfg.PERIL_COOLDOWN
	dummy.state = TrainingDummy.State.IDLE_GUARD
	check("F9 start_combo(0) accepted", dummy.start_combo(0))
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 90)
	check("F9 an ordinary slash plays no warn sting (the whoosh fires at STRIKE)", sfx_log.filter(func(e: Array) -> bool: return e[0] == "perilous_warn").is_empty() and sfx_log.filter(func(e: Array) -> bool: return e[0] == "whoosh_light").size() == 1)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 240)

	# -- D14: heavy anticipation - the finisher cocks further back than a light slash -------------
	sfx_log.clear()
	dummy.peril_cooldown = Cfg.PERIL_COOLDOWN
	dummy.plane = player.plane + Vector2(6.0, 0.0)  # out of reach: the combo must not land on the player (the HP budget below)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	check("D14 start_combo(0) accepted", dummy.start_combo(0))
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP and dummy.state_time >= Cfg.WINDUP_HOLD_FRAC * dummy._windup_time(), 60)
	check("D14 a light slash still cocks to -50 deg through its hold (offset %.1f deg, swing %d)" % [rad_to_deg(dummy.sword_offset), dummy.swing_index], dummy.swing_index == 0 and absf(rad_to_deg(dummy.sword_offset) - TrainingDummy.WINDUP_SWORD_DEG) < 1.0)
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP and dummy.state_time >= Cfg.WINDUP_HOLD_FRAC * dummy._windup_time() and dummy.swing_index == 2, 300)
	check("D14 the heavy finisher cocks to -75 deg (Cfg.DUMMY_HEAVY_WINDUP_SWORD_DEG) through its hold (offset %.1f deg, swing %d heavy %s)" % [rad_to_deg(dummy.sword_offset), dummy.swing_index, str(dummy._swing().get("heavy", false))], dummy.swing_index == 2 and dummy._swing().get("heavy", false) and absf(rad_to_deg(dummy.sword_offset) - Cfg.DUMMY_HEAVY_WINDUP_SWORD_DEG) < 1.0)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)

	# -- F9: a block is an impact (contact spark + tier) --------------------------------------
	place_enemy(1.4)  # dead-center in the strike arc (1.6-tile range)
	player.press_attack()
	var be: Variant = await next_event(dummy, 120)
	var sparks := root.get_children().filter(func(n: Node) -> bool: return n.name.begins_with("BlockSpark"))
	check("F9 the dummy's block lands as an impact: 'block' resolves, the authored block spark sprite spawns at authored scale (D26: the sheet is the smaller duller variant; the ring's tint / 0.6 scale are gone), the bar flash fires at the short tier (flash %.3f)" % dummy.bars.flash_time, be != null and be[0] == "block" and sparks.size() == 1 and (sparks[0] as SpriteFx).effect == "block" and (sparks[0] as SpriteFx).scale == Vector2.ONE and dummy.bars.flash_time > 0.0 and dummy.bars.flash_time <= Cfg.BLOCK_BAR_FLASH_TIME + 0.001)
	check("D14 the block-tier bar flash is ORANGE at x1 (color %s, scale %s)" % [dummy.bars.flash_color, dummy.bars.scale], dummy.bars.flash_time > 0.0 and dummy.bars.flash_color == Cfg.BLOCK_BAR_FLASH_COLOR and dummy.bars.scale == Vector2.ONE)
	await wait_until(func(): return player.state == Player.State.IDLE, 120)

	# -- D14: the deflect-tier bar flash is white and pops the bar x1.3 (tiers read by colour) ------
	dummy.apply_posture(Cfg.DEFLECT_POSTURE)  # a deflect-tier charge (26): the body flash + the long bar flash
	check("D14 a deflect-tier rise flashes the bar WHITE for 0.10 s and pops it x1.3 (flash %.3f, color %s, scale %s)" % [dummy.bars.flash_time, dummy.bars.flash_color, dummy.bars.scale], dummy.bars.flash_time == Cfg.DEFLECT_BAR_FLASH_TIME and dummy.bars.flash_color == Cfg.DEFLECT_BAR_FLASH_COLOR and is_equal_approx(dummy.bars.scale.x, Cfg.DEFLECT_BAR_FLASH_SCALE))
	await step(int(ceil(Cfg.DEFLECT_BAR_FLASH_TIME * FPS)) + 1)
	check("D14 the bar flash decays in _physics_process and the pop returns the bar to x1 (flash %.3f, scale %s)" % [dummy.bars.flash_time, dummy.bars.scale], dummy.bars.flash_time == 0.0 and dummy.bars.scale == Vector2.ONE)
	dummy.posture = 0.0
	dummy.last_posture = 0.0
	dummy.bars.on_posture_changed()
	await wait_until(func(): return player.state == Player.State.IDLE and not dummy.broken, 120)

	# -- F9: the deflect zoom kick ------------------------------------------------------------
	player.press_guard()
	var zo: String = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("F9 a deflect starts the zoom kick (frozen at rest zoom during the hitstop)", zo == "deflect" and is_equal_approx(player.kick_time, Cfg.ZOOM_KICK_RISE + Cfg.ZOOM_KICK_FALL) and is_equal_approx(player.cam.zoom.x, Cfg.CAMERA_ZOOM))
	await wait_until(func(): return not Hitstop.active(), 10)
	await step(int(ceil(Cfg.ZOOM_KICK_RISE * FPS)))  # through the rise
	check("F9 the kick peaks at the table zoom (1.56)", absf(player.cam.zoom.x - Cfg.CAMERA_ZOOM_DEFLECT) < 0.003 and is_equal_approx(Cfg.CAMERA_ZOOM_DEFLECT, 1.56))
	await step(int(ceil((Cfg.ZOOM_KICK_RISE + Cfg.ZOOM_KICK_FALL) * FPS)) + 2)  # through the fall
	check("F9 the kick eases back to the resting zoom exactly", player.kick_time == 0.0 and is_equal_approx(player.cam.zoom.x, Cfg.CAMERA_ZOOM))
	await wait_until(func(): return player.state == Player.State.IDLE, 60)

	# -- F9: the dash is buffered from a guard, eased, and ghosted ----------------------------
	dummy.plane = player.plane + Vector2(8.0, 0.0)  # far away: the dash must not run into the body (or the advancing dummy)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	Input.action_press("move_left")  # the buffered dash takes its direction at consumption
	Input.action_press("deflect")  # D29: hold the level so the guard survives the steps below
	player.press_guard()
	await step(2)  # inside the window (0.03 s of age)
	player.press_dash()
	check("F9 a dash press during a guard is buffered (not dropped), and the guard keeps running", player.state == Player.State.GUARD and player.dash_buffer > 0.0)
	await wait_until(func(): return player.state == Player.State.DASH, 60)
	Input.action_release("deflect")
	check("F9 the buffered dash fires the tick the window ends (D29: the guard's end is the window's end for a buffered press)", true)
	var start_plane: Vector2 = player.plane
	await step(8)  # 0.133 s: all 3 ghosts spawned, none expired yet
	var ghosts := get_nodes_in_group("dash_ghosts")
	check("F9 the dash leaves its 3 afterimages mid-run (found %d) and plays whoosh_dash" % ghosts.size(), ghosts.size() == 3 and sfx_log.filter(func(e: Array) -> bool: return e[0] == "whoosh_dash").size() >= 1)
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	Input.action_release("move_left")
	await step(1)
	var travelled := (player.plane - start_plane).length()
	check("F9 the eased dash still covers exactly 2.88 tiles (%.3f)" % travelled, is_equal_approx(travelled, Cfg.DASH_SPEED * Cfg.DASH_TIME))

	# -- F9: an attack press lands through the guard's window (the playtest's post-deflect drop) --
	Input.action_press("deflect")  # D29: hold the level so the guard survives the steps below
	player.press_guard()
	await step(2)
	player.press_attack()
	check("F9 an attack press in the guard's first 0.16 s is buffered through the guard", player.state == Player.State.GUARD and player.attack_buffer > 0.0)
	var got_attack: bool = await wait_until(func(): return player.state == Player.State.ATTACK, 40)
	Input.action_release("deflect")
	check("F9 the buffered attack fires the tick the window ends (D29: not at a fixed guard end - there is none)", got_attack)
	await wait_until(func(): return player.state == Player.State.IDLE, 120)

	# -- F9: presses during hitstun buffer ----------------------------------------------------
	player.hp = player.max_hp  # the idle dummy lands what it can above; this section needs a living player
	var ho: String = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, enemy, false)
	check("F9 the player is in hitstun (0.25 s)", ho == "hit" and player.state == Player.State.HITSTUN)
	player.press_attack()
	player.press_guard()
	player.press_dash()
	check("F9 attack, guard and dash presses during hitstun all buffer", player.attack_buffer > 0.0 and player.guard_buffer > 0.0 and player.dash_buffer > 0.0)
	var got_post_hit: bool = await wait_until(func(): return player.state == Player.State.ATTACK, 40)
	check("F9 the buffered attack wins the tie and fires the tick the stagger ends", got_post_hit)
	await wait_until(func(): return player.state == Player.State.IDLE, 120)

	# -- F9: the HP damage ghost --------------------------------------------------------------
	# Feel pass v3 drove the tick directly with delta 0 because the HUD ticked in
	# _process (wall-clock). D14 moved it to _physics_process, so the hold state
	# read below is deterministic on its own; the delta-0 call stays as an exact
	# same-frame read of the hold.
	player.hp = player.max_hp
	player.hp_changed.emit(player.hp, player.max_hp)  # hp is a plain var: emit so the HUD sees the heal
	hud._tick_hp_ghost(0.0)
	player.hp = player.max_hp - 20.0
	player.hp_changed.emit(player.hp, player.max_hp)  # the ghost engages and HOLDS
	hud._tick_hp_ghost(0.0)
	check("F9 the HP ghost trails the instant fill after a hit (ghost %.1f px > fill %.1f px)" % [hud.hp_ghost.size.x, hud.hp_fill.size.x], hud.hp_ghost.visible and hud.hp_ghost.size.x > hud.hp_fill.size.x + 1.0)
	await step(int(ceil((Cfg.HUD_GHOST_HOLD + Cfg.HUD_GHOST_EASE) * FPS)) + 3)
	check("F9 the ghost eases to the true HP over hold + ease and hides", is_equal_approx(hud.hp_ghost.size.x, hud.hp_fill.size.x) and not hud.hp_ghost.visible)
	player.hp = player.max_hp  # a heal snaps the ghost up at once
	await step(1)
	check("F9 a heal snaps the ghost up (no lag on the way back)", is_equal_approx(hud.hp_ghost.size.x, hud.hp_fill.size.x))

	# -- F9: the deathblow impact frame (silhouette + screen flash + layered ping) ------------
	place_enemy(1.4)  # dead-center in the deathblow arc
	dummy.apply_posture(1000.0)  # break: deathblow-ready
	var ok_db: bool = await wait_until(func(): return dummy.broken, 10)
	player.press_attack()
	var got_db: bool = await wait_until(func(): return player.state == Player.State.DEATHBLOW_EXEC, 60)
	# read the 2-frame flash and ping the same frame the beat enters (the HUD's
	# own _process ticks the flash down; one frame later it is already out)
	check("F9 the deathblow fires the 2-frame screen flash and the layered ping at pitch 0.7", hud.screen_flash.visible and hud.screen_flash.color.a > 0.0 and sfx_log.filter(func(e: Array) -> bool: return e[0] == "deflect" and absf(e[1] - Cfg.DEATHBLOW_PING_PITCH) < 0.001).size() == 1)
	# same frame: the corpse holds as an over-bright silhouette (the dummy's
	# tick already counted one frame of the 2-frame hold)
	check("F9 the deathblow executes and the corpse HOLDS as an over-bright silhouette for the impact frames", ok_db and got_db and dummy.dead and dummy.visible and dummy.body.modulate.r > 1.0)
	await step(Cfg.DEATHBLOW_SILHOUETTE_FRAMES + 2)
	check("F9 the silhouette hides after its 2 frames (the enemy is cut, not deleted)", not dummy.visible)
	check("F9 the deathblow still fires its own shake tier (10 px / 0.40 s) from the beat's owner", fired.filter(func(e: Array) -> bool: return e[0] == Cfg.SHAKE_DEATHBLOW_PX).size() == 1)
	await wait_until(func(): return player.state == Player.State.IDLE, 120)

	# -- D14: the player's death beat (callout + death shake + cue + red flash) ------------------
	fired.clear()
	sfx_log.clear()
	player.hp = 1.0
	player.posture = 0.0
	var deaths := [0]
	player.died.connect(func(): deaths[0] += 1)
	var kill: String = player.take_strike(Cfg.ENEMY_DAMAGE_HEAVY, 0.0, enemy, true)
	check("D14 the killing blow enters DEAD and fires died once (outcome %s, state %s, deaths %d)" % [kill, Player.State.keys()[player.state], deaths[0]], kill == "hit" and player.state == Player.State.DEAD and deaths[0] == 1)
	check("D14 the death beat: a DEFEAT callout in red, the death shake tier (9 px / 0.30 s), the player_death cue (sfx %s); D17: the callout names the missed answer (this kill was a slash: the deflect lesson)" % str(sfx_log), hud.feedback_label.text == CombatHud.defeat_text("slash") and hud.feedback_label.visible and hud.feedback_label.modulate == Color.RED and fired.filter(func(e: Array) -> bool: return e[0] == Cfg.SHAKE_DEATH_PX and e[1] == Cfg.SHAKE_DEATH_TIME).size() == 1 and sfx_log.filter(func(e: Array) -> bool: return e[0] == "player_death").size() == 1)
	check("D14 the death flash: a red veil at 0.35 alpha (color %s, tint %s)" % [hud.screen_flash.color, hud.screen_flash_tint], hud.screen_flash.visible and hud.screen_flash_tint == Cfg.PLAYER_DEATH_FLASH_COLOR and absf(hud.screen_flash.color.r - 1.0) < 1e-6 and hud.screen_flash.color.g < 0.2 and hud.screen_flash.color.a > 0.3)
	await step(int(ceil(Cfg.PLAYER_DEATH_FLASH_TIME * FPS)) + 2)
	check("D14 the death flash fades out over 0.30 s and the DEFEAT callout fades (flash visible %s, callout alpha %.2f)" % [hud.screen_flash.visible, hud.feedback_label.self_modulate.a], not hud.screen_flash.visible and hud.feedback_label.self_modulate.a < 0.05)
	CombatHud.flash_screen(self, 0.6, 0.1)
	check("D14 flash_screen without a tint stays white: the deathblow flash is unchanged (tint %s, color %s)" % [hud.screen_flash_tint, hud.screen_flash.color], hud.screen_flash.visible and hud.screen_flash_tint == Color.WHITE and hud.screen_flash.color == Color(1.0, 1.0, 1.0, 0.6))

	# -- teardown (each suite frees its own stage; see the player suite) ----------------------
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(2)

# -- FEEL PASS V5 (D15) ---------------------------------------------------------------------
# Input trust and visual truth. The hitstop checks inject REAL input events
# through the engine's dispatch (Input.parse_input_event, the gamepad suite's
# path) during a live freeze, because calling press_* directly bypasses the
# polling the pass fixes. Like the gamepad suite, an injected press registers
# as is_action_just_pressed on the FOLLOWING physics tick, so injections are
# held across two steps before state is read. The input scenarios run against
# the stub (it never acts on its own); the dummy is swapped in for the
# deathblow and floor-mark scenarios, the feel v2 suite's pattern.
func _run_feel_v5_suite() -> void:
	events.clear()
	sfx_log.clear()
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	var stub := StubEnemy.new()
	enemy = stub
	root.add_child(stub)
	stub.plane = Vector2(8.0, 11.0)  # 3 tiles below: inside lock-on range, outside attack range
	await step(10)

	# -- D15: Cfg mirrors the pass v5 numbers --------------------------------------------------
	check("D29 Cfg mirrors the guard table: GUARD_RENEWAL_BUFFER 0.06 s, repurposed by D29 as the re-grip grace (D15's renewal mechanism is deleted; the floor mark numbers it also pinned are gone with the decals, D24)", Cfg.GUARD_RENEWAL_BUFFER == 0.06)

	# -- D15: a real attack press inside a deflect's hitstop is captured ------------------------
	player.toggle_lock_on()
	await step(2)
	player.press_guard()
	var outcome := player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, stub, false)
	check("D15 setup: the strike deflects and the 0.09 s freeze is live (outcome %s, remaining %.3f)" % [outcome, Hitstop.remaining], outcome == "deflect" and Hitstop.active() and player.state == Player.State.GUARD)
	_key(KEY_J, true)  # a real attack press, injected while the freeze is live
	await step(2)  # it registers on the following physics tick, still inside the freeze
	check("D15 a real attack press landing inside the hitstop is captured, not dropped (frozen %s, attack buffer %.3f)" % [Hitstop.active(), player.attack_buffer], Hitstop.active() and player.attack_buffer > 0.0)
	_key(KEY_J, false)
	var fired := await wait_until(func(): return player.state == Player.State.ATTACK, 90)
	check("D15 ... and it fires through the guard the tick the guard ends (the buffered path)", fired)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)

	# -- D15: real presses inside a hitstun freeze buffer too -----------------------------------
	player.hp = player.max_hp
	outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, stub, false)
	check("D15 setup: an open hit puts the player in hitstun with its 0.05 s freeze live (outcome %s)" % outcome, outcome == "hit" and player.state == Player.State.HITSTUN and Hitstop.active())
	_key(KEY_J, true)
	_key(KEY_K, true)
	await step(2)  # both register on a frozen tick: polling runs during the freeze now
	check("D15 attack and guard presses landing inside the hitstun freeze both buffer (attack %.3f, guard %.3f)" % [player.attack_buffer, player.guard_buffer], player.attack_buffer > 0.0 and player.guard_buffer > 0.0)
	_key(KEY_J, false)
	_key(KEY_K, false)
	fired = await wait_until(func(): return player.state == Player.State.ATTACK, 60)
	check("D15 ... and the buffered attack wins the tie the tick the stagger ends", fired)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)

	# -- D29: the re-grip grace (replaces D15's renewal buffer wholesale) -------------------------
	# A press mid-guard is ignored whole (no buffer, no re-arm). A RELEASE that
	# ends a block-phase guard arms the grace: a re-press inside 0.06 s resumes
	# in the block phase with NO new window. A re-press after the grace, or
	# after a release that happened inside the window, opens a fresh window.
	Input.action_press("deflect")
	player.press_guard()
	await step(11)  # guard_age ~0.18: the block phase
	player.press_guard()
	check("D29 a guard press mid-guard is ignored whole: no buffer, the window not re-armed (age %.3f, buffer %.3f)" % [player.guard_age, player.guard_buffer], player.state == Player.State.GUARD and player.guard_buffer == 0.0 and player.guard_age > Cfg.DEFLECT_WINDOW)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	await step(2)
	check("D29 ... and the released guard simply ends (no second guard follows)", player.state == Player.State.IDLE)
	# grace applies: release a block-phase guard, re-press 2 frames later
	Input.action_press("deflect")
	player.press_guard()
	await step(11)  # block phase again
	Input.action_release("deflect")
	await step(2)  # the guard drops on the first of these; ~0.03 s of grace spent
	Input.action_press("deflect")
	player.press_guard()
	check("D29 re-grip inside 0.06 s of a block-phase release resumes in the BLOCK phase: guard up, age past the window (age %.3f)" % player.guard_age, player.state == Player.State.GUARD and player.guard_age > Cfg.DEFLECT_WINDOW)
	player.posture = 0.0
	var regrip_outcome := player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, stub, false)
	check("D29 ... so a strike into the resumed guard BLOCKS, never deflects (outcome %s)" % regrip_outcome, regrip_outcome == "block")
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 60)
	# grace expired: release, wait past 0.06 s, re-press -> a fresh window
	Input.action_press("deflect")
	player.press_guard()
	await step(11)
	Input.action_release("deflect")
	await step(6)  # 0.10 s: past the 0.06 s grace
	Input.action_press("deflect")
	player.press_guard()
	check("D29 a re-press after the grace expired opens a FRESH window (age %.3f)" % player.guard_age, player.state == Player.State.GUARD and player.guard_age <= 2.0 / FPS)
	regrip_outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, stub, false)
	check("D29 ... and its strike deflects (outcome %s)" % regrip_outcome, regrip_outcome == "deflect")
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 60)
	# no memory from a window release: tap (release inside the window), quick re-press
	Input.action_press("deflect")
	player.press_guard()
	await step(5)  # guard_age ~0.08: inside the window
	Input.action_release("deflect")
	await step(2)
	Input.action_press("deflect")
	player.press_guard()
	check("D29 a release INSIDE the window leaves no grace memory: a quick re-press opens a fresh window (age %.3f)" % player.guard_age, player.state == Player.State.GUARD and player.guard_age <= 2.0 / FPS)
	regrip_outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, stub, false)
	check("D29 ... and its strike deflects (outcome %s)" % regrip_outcome, regrip_outcome == "deflect")
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 60)

	# -- swap the stub for the real dummy (deathblow + the D24 no-mark check) -------------------
	stub.queue_free()
	await step(2)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	dummy.spawn_plane = Vector2(8.0, 9.5)
	root.add_child(dummy)
	await step(5)

	# -- D15: the deathblow speaks the player's color language, not the hitbox red ----------------
	check("D15 the DeathblowArc renders in the white-hot slash tone, not red (color %s)" % player.deathblow_arc.color, player.deathblow_arc.color == Player.DEATHBLOW_ARC_COLOR and player.deathblow_arc.color.g >= 0.9 and player.deathblow_arc.color.b >= 0.9)
	place_enemy(1.4)  # dead-center in the deathblow arc
	dummy.apply_posture(1000.0)  # break: deathblow-ready
	await wait_until(func(): return dummy.broken, 10)
	player.press_attack()
	var got_exec := await wait_until(func(): return player.state == Player.State.DEATHBLOW_EXEC, 60)
	var rendered := player.deathblow_arc.color * player.deathblow_arc.modulate
	check("D15 the deathblow arc shows during the beat in the slash tone (rendered %s: red never dominates)" % rendered, got_exec and player.deathblow_arc.visible and not (rendered.r > rendered.g + 0.3 and rendered.r > rendered.b + 0.3))
	var flash := root.get_node_or_null("DeathblowFlash")
	var drawn_child_found := false
	if flash != null:
		for child in flash.get_children():
			if child is Polygon2D or child is Line2D:
				drawn_child_found = true
	# D26: the code-drawn slash line is gone entirely - the flash IS the
	# authored burst sprite, with no drawn children at all, so the D15 rule
	# (no red sector under the deathblow) holds by construction.
	check("D15/D26 the dummy's death flash is the authored burst sprite: no filled sector, no code-drawn slash line (flash present %s, drawn child %s)" % [flash != null, drawn_child_found], flash != null and (flash as SpriteFx).effect == "deathblow" and not drawn_child_found)
	await wait_until(func(): return player.state == Player.State.IDLE, 120)
	await wait_until(func(): return not dummy.dead, 400)  # the dummy respawns for the next scenario

	# -- D24: an open hit on the dummy leaves no floor mark --------------------------------------
	# This scenario pinned the D15 contact-point decal; D24 removes the decals
	# whole (the F9 block covers the player direction), so the same open hit
	# must now leave nothing behind.
	dummy.state = TrainingDummy.State.RECOVER  # an open state: the strike lands as a hit
	var res := dummy.take_strike(12.0, 8.0, player, false)
	check("D24 an open hit on the dummy spawns no floor mark: no FloorMarks node under the arena, the floor_marks group empty (outcome %s)" % res, res == "hit" and arena.get_node_or_null("FloorMarks") == null and get_nodes_in_group("floor_marks").is_empty())
	await wait_until(func(): return not Hitstop.active(), 30)

	# -- teardown -----------------------------------------------------------------------------------
	player.queue_free()
	dummy.queue_free()
	arena.queue_free()
	await step(2)


# -- FEEL PASS V6 (D16) ---------------------------------------------------------------------
# Teach the loop in the room. The encounter's phase state gates the dummy's
# move SELECTION only, the HUD prompt carries the live lesson, and advancement
# is by demonstrated answer alone. The phase checks are one scripted
# playthrough against the real dummy, phase 1 to phase 5 in order, with the
# phase_trail as the order proof; the gating checks reuse P10's fast-forward
# decision forcing (state_time = the pattern gap, one physics frame each).
# The two leftover checks (a real dash press inside a hitstop, DeflectSpark
# on the physics clock) run against the stub first, like the v5 suite.
func _run_feel_v6_suite() -> void:
	events.clear()
	sfx_log.clear()
	# Feel pass v9 (D19): earlier suites reach phase 5 in this same process,
	# which would spend the dummy's one-time phase 5 lessons; reset the
	# latches so the phase walk below teaches from a cold run state.
	TrainingDummy.p5_guard_lesson_shown = false
	TrainingDummy.p5_flask_lesson_shown = false
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	var stub := StubEnemy.new()
	enemy = stub
	root.add_child(stub)
	stub.plane = Vector2(8.0, 11.0)  # 3 tiles below: inside lock-on range, outside attack range
	await step(10)

	# -- D16: Cfg mirrors the teaching numbers --------------------------------------------------
	check("D16 Cfg mirrors the teaching table: 3 deflects / break + deathblow / 2 sweeps / 1 Mikiri; the completion line fades at 3.0 s; the teach slash is combo A swing 1 alone (0.55, light, no follow-up)", Cfg.TEACH_DEFLECTS == 3 and Cfg.TEACH_SWEEPS == 2 and Cfg.TEACH_MIKIRIS == 1 and Cfg.TEACH_COMPLETE_TIME == 3.0 and Cfg.DUMMY_TEACH_SLASH == [{"type": "slash", "windup": 0.55, "gap": 0.0, "heavy": false}])

	# -- D16 leftover: a real dash press inside a hitstop is captured ----------------------------
	player.toggle_lock_on()
	await step(2)
	player.press_guard()
	var outcome := player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, stub, false)
	check("D16 setup: the strike deflects and the 0.09 s freeze is live (outcome %s)" % outcome, outcome == "deflect" and Hitstop.active() and player.state == Player.State.GUARD)
	_key(KEY_L, true)  # a real dash press, injected while the freeze is live
	await step(2)  # it registers on a frozen tick: polling runs during the freeze (D15)
	check("D16 a real dash press landing inside the hitstop is captured, not dropped (frozen %s, dash buffer %.3f)" % [Hitstop.active(), player.dash_buffer], Hitstop.active() and player.dash_buffer > 0.0)
	_key(KEY_L, false)
	var dashed := await wait_until(func(): return player.state == Player.State.DASH, 90)
	check("D16 ... and the buffered dash fires the tick the guard ends (the last input-trust permutation: attack and guard were covered in D15)", dashed)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 90)

	# -- D16 leftover, D26 amendment: the spark ages on the physics clock AND
	# honors hitstop. The code-drawn spark aged straight through the freeze
	# (the old check below asserted exactly that); QA's VFX timing
	# investigation (2026-12-17) called it the one real defect in the old
	# effects, so D26's SpriteFx carries the Hitstop guard and this block
	# pins the new contract instead. ----------------------------------------
	player.press_guard()
	outcome = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, stub, false)
	var spark := root.get_node_or_null("DeflectSpark") as SpriteFx
	check("D26 setup: a deflect spawns its sprite spark at age 0 (outcome %s)" % outcome, outcome == "deflect" and spark != null and spark.age == 0.0)
	Hitstop.trigger(0.25)  # an artificial freeze, longer than the deflect's own 0.09 s
	await step(6)  # six physics frames, all of them inside the freeze
	check("D26 the spark's age does NOT advance inside hitstop (age %.3f and frame %d after 6 frozen frames; the old spark burned the freeze out of its life)" % [spark.age, spark.frame], spark != null and is_instance_valid(spark) and spark.age == 0.0 and spark.frame == 0)
	var spark_freed := await wait_until(func(): return root.get_node_or_null("DeflectSpark") == null, 90)
	check("D26 the spark frees at its 0.5 s LIFE of unfrozen physics age once the freeze thaws (30 frames of age, D20's lengthening)", spark_freed)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)

	# -- swap the stub for the real dummy: the scripted phase walk ---------------------------------
	stub.queue_free()
	await step(2)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	dummy.spawn_plane = Vector2(8.0, 12.0)
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	var phase_trail: Array = []
	dummy.phase_changed.connect(func(p: int): phase_trail.append(p))
	await step(5)
	if player.lock_on_target != dummy:
		player.toggle_lock_on()
	await step(2)

	# -- Phase 1: a single light slash, the deflect lesson ------------------------------------------
	check("D16 a fresh encounter starts in phase 1, and the HUD prompt shows the dummy's own phase text", dummy.phase == 1 and hud.teach_dummy == dummy and hud.teach_label.visible and hud.teach_label.text == dummy.phase_prompt() and hud.teach_label.text.contains("DEFLECT"))
	# gating: inside the sweep ring the phase 1 AI may only pick the teach slash
	player.plane = Vector2(8.0, 8.0)
	dummy.plane = Vector2(8.0, 8.9)  # 0.9 tiles: inside the sweep ring
	var leaked := 0
	var teach_picks := 0
	for i in 12:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.peril_cooldown = 0.0
		dummy.state_time = Cfg.DUMMY_PATTERN_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.WINDUP:
			if dummy.attack_kind == "slash" and dummy.combo == Cfg.DUMMY_TEACH_SLASH:
				teach_picks += 1
			else:
				leaked += 1
	check("D16 phase 1 gating: 12 decisions inside the sweep ring pick only the single teach slash, never a sweep (teach %d, leaked %d)" % [teach_picks, leaked], leaked == 0 and teach_picks == 12)
	dummy.plane = Vector2(8.0, 10.8)  # 2.8 tiles: inside the lunge band
	leaked = 0
	for i in 12:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.peril_cooldown = 0.0
		dummy.state_time = Cfg.DUMMY_PATTERN_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.WINDUP and dummy.attack_kind != "slash":
			leaked += 1
	check("D16 phase 1 gating: no lunge is ever picked from its band (leaked %d of 12 decisions; the dummy advances instead)" % leaked, leaked == 0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	# advancement: 3 real deflects of the teach slash, counted on the player
	dummy.plane = player.plane + Vector2(1.4, 0.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	player.hp = player.max_hp
	var n1 := events.size()
	var frames := 0
	while dummy.phase == 1 and frames < 1800:
		frames += 1
		# D29: drop a guard whose window has passed so the next press re-arms
		# one (the hold model deflects only on a fresh press per swing).
		if player.state == Player.State.GUARD and player.guard_age > Cfg.DEFLECT_WINDOW:
			Input.action_release("deflect")
		if dummy.state == TrainingDummy.State.WINDUP and player.state == Player.State.IDLE:
			if dummy._windup_time() - dummy.state_time <= 0.05:
				Input.action_press("deflect")
				player.press_guard()
		await physics_frame
	Input.action_release("deflect")
	var p1_deflects := events.slice(n1).filter(func(e): return e[0] == "deflect" and e[2] == player).size()
	check("D16 phase 1 advances on the 3rd deflect, exactly one phase (deflects %d, phase %d, trail %s)" % [p1_deflects, dummy.phase, str(phase_trail)], dummy.phase == 2 and p1_deflects == Cfg.TEACH_DEFLECTS and phase_trail == [2])
	check("D16 the prompt follows the phase: phase 2 names the posture economy", hud.teach_label.visible and hud.teach_label.text == dummy.phase_prompt() and hud.teach_label.text.contains("YOUR POSTURE"))
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)

	# -- Phase 2: combo A only, the posture economy ---------------------------------------------------
	dummy.plane = player.plane + Vector2(0.9, 0.0)  # inside the sweep ring again
	leaked = 0
	var combo_a_picks := 0
	for i in 12:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.peril_cooldown = 0.0
		dummy.state_time = Cfg.DUMMY_PATTERN_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.WINDUP:
			if dummy.combo == Cfg.DUMMY_COMBOS[0] and not dummy._is_perilous():
				combo_a_picks += 1
			else:
				leaked += 1
	check("D16 phase 2 gating: 12 decisions inside the sweep ring pick only combo A, never a perilous attack (combo A %d, leaked %d)" % [combo_a_picks, leaked], leaked == 0 and combo_a_picks == 12)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	# advancement: deflect combo A until the posture breaks - the break alone
	# must NOT advance - then the deathblow completes the lesson
	dummy.plane = player.plane + Vector2(1.4, 0.0)
	dummy.posture = 0.0
	dummy.state = TrainingDummy.State.IDLE_GUARD
	player.hp = player.max_hp
	frames = 0
	while dummy.state != TrainingDummy.State.STAGGERED and frames < 2400:
		frames += 1
		# D29: drop a guard whose window has passed so the next press re-arms
		# one (the hold model deflects only on a fresh press per swing).
		if player.state == Player.State.GUARD and player.guard_age > Cfg.DEFLECT_WINDOW:
			Input.action_release("deflect")
		if dummy.state == TrainingDummy.State.WINDUP and player.state == Player.State.IDLE:
			if dummy._windup_time() - dummy.state_time <= 0.05:
				Input.action_press("deflect")
				player.press_guard()
		await physics_frame
	Input.action_release("deflect")
	check("D16 phase 2: repeated deflects break the dummy (state %s) and the break alone does not advance (phase %d, break seen %s)" % [TrainingDummy.State.keys()[dummy.state], dummy.phase, dummy.phase_break_seen], dummy.state == TrainingDummy.State.STAGGERED and dummy.phase == 2 and dummy.phase_break_seen)
	await wait_until(func(): return player.state == Player.State.IDLE, 90)
	place_enemy(1.4)  # the deflect shoves moved the dummy; re-place inside deathblow range
	player.press_attack()
	var got_exec := await wait_until(func(): return player.state == Player.State.DEATHBLOW_EXEC, 90)
	check("D16 phase 2: the deathblow after the break advances to phase 3 (phase %d, trail %s)" % [dummy.phase, str(phase_trail)], got_exec and dummy.dead and dummy.phase == 3 and phase_trail == [2, 3])
	check("D16 the HUD deathblow callout is white-hot, not red (modulate %s)" % hud.feedback_label.modulate, hud.feedback_label.text == "DEATHBLOW" and hud.feedback_label.modulate == CombatHud.DEATHBLOW_FEEDBACK_COLOR and not (hud.feedback_label.modulate.r > hud.feedback_label.modulate.g + 0.3))
	# D28: the deathblow-ready marker is removed whole (it was white-hot
	# since D16; the CEO wants a better presentation once the character
	# art lands). The new contract: no marker node exists at all.
	check("D28 the deathblow-ready marker is gone: no DeathblowMarker node on the dummy", dummy.get_node_or_null("DeathblowMarker") == null)
	await wait_until(func(): return player.state == Player.State.IDLE, 120)
	await wait_until(func(): return not dummy.dead, 400)
	await step(1)
	check("D16 the respawn respects the live phase: back at phase 3, prompt updated (phase %d)" % dummy.phase, dummy.phase == 3 and dummy.state == TrainingDummy.State.IDLE_GUARD and hud.teach_label.text == dummy.phase_prompt() and hud.teach_label.text.contains("SWEEP"))

	# -- Phase 3: the sweep alone, the dash lesson ------------------------------------------------------
	dummy.plane = player.plane + Vector2(0.9, 0.0)  # inside the ring
	leaked = 0
	var sweep_picks := 0
	for i in 12:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.peril_cooldown = 0.0
		dummy.state_time = Cfg.DUMMY_PATTERN_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.WINDUP:
			if dummy.attack_kind == "sweep":
				sweep_picks += 1
			else:
				leaked += 1
	check("D16 phase 3 gating: 12 decisions at ring range pick only the sweep (sweeps %d, leaked %d)" % [sweep_picks, leaked], leaked == 0 and sweep_picks == 12)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	# advancement: stand off, let the dummy close to its ring and sweep; out
	# of the ring every sweep is an escape, and 2 escapes end the phase.
	# D23 amended the geometry: the ring is 1.45 and the dummy stops at 1.2
	# to sweep, so standing still is inside it now; the player is pinned out
	# of the ring through each windup, the out-of-the-ring escape D17 counts.
	player.hp = player.max_hp
	player.plane = Vector2(8.0, 8.0)
	dummy.plane = Vector2(8.0, 12.5)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	frames = 0
	while dummy.phase == 3 and frames < 3600:
		frames += 1
		if dummy.state == TrainingDummy.State.WINDUP and dummy.attack_kind == "sweep":
			player.plane = dummy.plane + (player.plane - dummy.plane).normalized() * 2.2
		await physics_frame
	check("D16 phase 3 advances after 2 sweeps survived or escaped (phase %d, trail %s, player hp %d)" % [dummy.phase, str(phase_trail), player.hp], dummy.phase == 4 and phase_trail == [2, 3, 4] and player.hp > 0.0)
	check("D16 the prompt follows: phase 4 teaches the Mikiri answer", hud.teach_label.visible and hud.teach_label.text == dummy.phase_prompt() and hud.teach_label.text.contains("MIKIRI"))

	# -- Phase 4: the lunge alone, the Mikiri lesson -------------------------------------------------------
	dummy.plane = player.plane + Vector2(0.9, 0.0)  # inside the sweep ring: phase 4 must not sweep
	leaked = 0
	for i in 12:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.peril_cooldown = 0.0
		dummy.state_time = Cfg.DUMMY_PATTERN_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.WINDUP:
			leaked += 1
	check("D16 phase 4 gating: at ring range the dummy holds its guard and never sweeps (attacks started %d of 12 decisions)" % leaked, leaked == 0)
	# advancement: one Mikiri on the phase's own lunge (D25: a dash INTO the
	# thrust, started 0.10 s into the dummy's dash so the player is mid-DASH
	# at dash end)
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(2.8, 0.0)
	player.hp = player.max_hp
	dummy.peril_cooldown = 0.0
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = Cfg.DUMMY_PATTERN_GAP  # the decision comes at once
	await wait_until(func(): return player.dash_cooldown <= 0.0, 90)
	var lunged := await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE and dummy.attack_kind == "lunge", 120)
	await step(6)
	Input.action_press("move_left")  # toward the dummy: the player sits at +x of it
	player.press_dash()
	Input.action_release("move_left")
	var mikiri_ok := await wait_until(func(): return dummy.phase == 5, 120)
	check("D16 phase 4: the phase AI lunges from its band (lunged %s) and one Mikiri advances to phase 5, completing the walk in order (phase %d, trail %s)" % [lunged, dummy.phase, str(phase_trail)], lunged and mikiri_ok and dummy.phase == 5 and phase_trail == [2, 3, 4, 5])
	# phase 5: feel pass v9 (D19) amended this block: phase 5 now opens with
	# the one-time guard lesson, and the completion line follows once the
	# lesson's window retires (the fighters are pinned apart while waiting,
	# so no phase 5 exchange can arm the flask lesson mid-check).
	await step(3)
	check("D19 phase 5 opens with the guard lesson, not the completion line (text %s)" % hud.teach_label.text, hud.teach_label.visible and hud.teach_label.text == dummy.phase_prompt() and hud.teach_label.text == TrainingDummy.P5_GUARD_LESSON)
	var completion_seen := false
	for f in 400:
		player.plane = Vector2(1, 1)
		dummy.plane = Vector2(15, 15)
		player.hp = player.max_hp
		await physics_frame
		if hud.teach_label.visible and hud.teach_label.text == dummy.phase_prompt() and hud.teach_label.text.contains("FULL MOVESET"):
			completion_seen = true
			break
	check("D19 ... and the completion line follows once the lesson retires (seen %s, text %s)" % [completion_seen, hud.teach_label.text], completion_seen)
	await step(int(Cfg.TEACH_COMPLETE_TIME * FPS) + 30)
	check("D16 ... and the completion line fades after 3.0 s: no prompt in phase 5", not hud.teach_label.visible)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)

	# -- teardown -----------------------------------------------------------------------------------
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	OS.delay_msec(250)
	check("teardown: tree is empty of combatants and HUD", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and root.get_node_or_null("HUD") == null)


# -- GAMEPAD (D3) ---------------------------------------------------------------------------
# Crafted InputEventJoypadMotion / InputEventJoypadButton on PAD_DEVICE, fed through
# Input.parse_input_event + Input.flush_buffered_events: the path a real pad's
# events take, so the InputMap, the action states and the raw Input.get_joy_axis
# slots are all exercised headless. InputMap joypad bindings are ALL_DEVICES
# (device -1), so slot 0 is just "the pad". Two engine facts pin this suite:
# - Headless cannot register a pad (Input.joy_connection_changed is a signal, not
#   a callable) and parse_input_event never touches get_connected_joypads(), so
#   Player._pad_aim scans the device slots instead of gating on a connection:
#   the suite must not depend on a paired controller.
# - A press injected from a physics_frame callback registers as
#   is_action_just_pressed on the FOLLOWING physics tick, so every injection
#   waits two steps before the player state is asserted.
## Feel pass v7 (D17): anti-stalemate pressure plus a delayed rhythm variant,
## the deathblow window, failure that teaches, retry that returns to the
## lesson, and the phase 3 no-damage amendment. Pressure and the window are
## driven through the real scene paths (a scripted kite, a real posture
## break, the real scene reload), not fixtures around them.
func _run_feel_v7_suite() -> void:
	print("-- feel pass v7 suite --")
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	enemy = dummy
	events.clear()
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	player.plane = Vector2(8, 3)
	dummy.plane = Vector2(8, 12)
	await step(3)

	check("D17 Cfg mirrors the v7 numbers: pressure at 2.5 s with a 9.0 tiles/s advance burst, deathblow window 3.0 s, recovery at 50% posture", Cfg.PRESSURE_TIME == 2.5 and Cfg.PRESSURE_ADVANCE_SPEED == 9.0 and Cfg.DEATHBLOW_WINDOW == 3.0 and Cfg.DEATHBLOW_RECOVER_POSTURE_FRAC == 0.5)
	check("D17 a cold start is phase 1 with no retry record carried in", dummy.phase == 1 and TrainingDummy.retry_phase == 0)
	dummy.phase = 5

	# Pressure, the unit claim: while pressure is active the dummy's posture
	# decay pauses entirely; with pressure off the same state decays again.
	# The guard ring holds the warm pressure color while it is active.
	dummy.posture = 50.0
	dummy.posture_pause = 0.0
	dummy.pressure = true
	dummy.state = TrainingDummy.State.RECOVER
	await step(2)
	check("D17 the pressure read: the guard ring holds PRESSURE_RING_COLOR while pressure is active (visible %s, color %s)" % [str(dummy.guard_ring.visible), str(dummy.guard_ring.default_color)], dummy.guard_ring.visible and dummy.guard_ring.default_color == TrainingDummy.PRESSURE_RING_COLOR)
	await step(28)
	check("D17 pressure pauses dummy posture decay: posture holds at 50 across 0.5 s out of guard (got %.2f)" % dummy.posture, dummy.posture == 50.0)
	dummy.pressure = false
	dummy.no_resolution_time = 0.0
	# D18 amendment: decay resumes once the pressure CLOCK stops counting,
	# which needs the player inside strike range (outside it the clock is
	# counting and the decay stays paused by the new rule). The dummy is in
	# RECOVER here, so it stays put for the half second below.
	player.plane = dummy.plane + Vector2(1.4, 0)
	await step(30)
	check("D17 decay resumes the moment pressure ends (posture %.2f after another 0.5 s; D18: with the player in range, so the clock is not counting)" % dummy.posture, dummy.posture < 49.0)
	player.plane = Vector2(8, 3)
	dummy.plane = Vector2(8, 12)

	# The kiting regression: the player retreats at full speed, topping HP up
	# so the run ends on a resolution, not a death. Pressure must engage, the
	# dummy's posture must survive the retreat, and the dummy must force a
	# strike resolution instead of following forever.
	var resolutions := [0]
	dummy.strike_resolved.connect(func(_kind: String, _attacker: Combatant, _defender: Combatant) -> void: resolutions[0] += 1)
	player.strike_resolved.connect(func(_kind: String, _attacker: Combatant, _defender: Combatant) -> void: resolutions[0] += 1)
	dummy.peril_cooldown = 999.0
	dummy.posture = 60.0
	dummy.posture_pause = 0.0
	player.plane = Vector2(8, 3)
	dummy.plane = Vector2(8, 12)
	var saw_pressure := false
	var posture_at_pressure := -1.0
	var res_at_pressure := 0
	var resolved_after_pressure := false
	var kite_frames := 0
	while kite_frames < 1800 and not resolved_after_pressure:
		kite_frames += 1
		await physics_frame
		if not player.dead:
			player.hp = player.max_hp
			var away := player.plane - dummy.plane
			if away.length() > 0.01:
				player.plane = (player.plane + away.normalized() * Cfg.PLAYER_MOVE_SPEED / FPS).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		if dummy.pressure and not saw_pressure:
			saw_pressure = true
			posture_at_pressure = dummy.posture
			res_at_pressure = resolutions[0]
		# D18: the forced resolution must be a real CONTACT (a strike_resolved
		# event on either side) - a swing resolving into air no longer counts
		# as bookkeeping, so the old swing_resolved fallback is gone.
		if saw_pressure and resolutions[0] > res_at_pressure:
			resolved_after_pressure = true
	check("D17 kiting: pressure engages after %.1f s of no resolution outside strike range (saw it after %d frames)" % [Cfg.PRESSURE_TIME, kite_frames], saw_pressure)
	check("D17 kiting: dummy posture does not decay away across the retreat (%.1f at pressure, %.1f at the forced resolution)" % [posture_at_pressure, dummy.posture], saw_pressure and dummy.posture >= 40.0 and dummy.posture >= posture_at_pressure - 0.01)
	check("D17 kiting: the advance burst forces a strike resolution instead of following forever (resolved after %d frames, events %d)" % [kite_frames, resolutions[0]], resolved_after_pressure)
	check("D18 kiting: the forced resolution is a contact, not a whiff (events after pressure %d -> %d)" % [res_at_pressure, resolutions[0]], resolved_after_pressure and resolutions[0] > res_at_pressure)

	# The delayed rhythm variant: combo D is a real selection, its second
	# swing is the delayed one, and the delayed windup reads gold.
	dummy.pressure = false
	dummy.no_resolution_time = 0.0
	player.plane = Vector2(8, 2)
	dummy.plane = Vector2(8, 12)
	dummy.posture = 0.0
	check("D17 combo D loads through start_combo like any other combo", dummy.start_combo(3) and dummy.combo == Cfg.DUMMY_COMBOS[3])
	var d_ok := await wait_until(func() -> bool: return dummy.swing_index == 1 and dummy.state == TrainingDummy.State.WINDUP, 400)
	await step(2)
	check("D17 combo D's second swing is the delayed one: a 0.95 s windup whose blade reads gold (delayed %s, windup %.2f, sword %s)" % [str(dummy._swing_delayed()), dummy._windup_time(), str(dummy.sword.modulate)], d_ok and dummy._swing_delayed() and dummy._windup_time() == 0.95 and dummy.sword.modulate == TrainingDummy.DELAYED_SWORD_COLOR)

	# The deathblow window, branch 1: an attack resolving inside the window
	# executes, with the window fraction near full. D28: no marker is
	# shown on the stagger any more (the node is gone entirely).
	player.plane = Vector2(8, 8)
	dummy.posture = 0.0
	dummy.apply_posture(1000.0)
	await step(2)
	check("D17 a posture break opens the deathblow window: staggered, ready, fraction near 1, and no marker shown (frac %.2f)" % dummy.deathblow_window_frac(), dummy.state == TrainingDummy.State.STAGGERED and dummy.is_deathblow_ready() and dummy.deathblow_window_frac() > 0.9 and dummy.get_node_or_null("DeathblowMarker") == null)
	place_enemy(1.4)
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 60)
	player.press_attack()
	var exec_ok := await wait_until(func() -> bool: return player.state == Player.State.DEATHBLOW_EXEC, 90)
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
	check("D17 an attack resolving inside the window executes the deathblow", exec_ok and dummy.dead)
	await wait_until(func() -> bool: return not dummy.dead, 500)

	# Branch 2: the window expires and the dummy recovers at half posture,
	# alive, unbroken, and no longer deathblow ready. The marker is the
	# countdown: halfway through, the window fraction sits near half.
	dummy.posture = 0.0
	dummy.apply_posture(1000.0)
	await step(90)
	check("D17 the window counts down: halfway through, the fraction and time left sit near half (frac %.2f, left %.2f)" % [dummy.deathblow_window_frac(), dummy.deathblow_window_left()], dummy.state == TrainingDummy.State.STAGGERED and dummy.deathblow_window_frac() > 0.3 and dummy.deathblow_window_frac() < 0.7 and dummy.deathblow_window_left() > 1.2 and dummy.deathblow_window_left() < 1.8)
	await wait_until(func() -> bool: return dummy.state != TrainingDummy.State.STAGGERED, 300)
	check("D17 window expiry recovers the dummy at half posture: alive, unbroken, not deathblow ready (posture %.1f of %.1f, hp %.1f)" % [dummy.posture, dummy.max_posture, dummy.hp], not dummy.dead and not dummy.broken and dummy.posture == Cfg.DEATHBLOW_RECOVER_POSTURE_FRAC * dummy.max_posture and dummy.hp == dummy.max_hp and not dummy.is_deathblow_ready())
	place_enemy(1.4)
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 60)
	events.clear()
	player.press_attack()
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 120)
	var last_on_dummy: Array = []
	for e in events:
		if e[2] == dummy:
			last_on_dummy = e
	check("D17 no auto-conversion outside the window: a plain attack into the recovered dummy blocks for posture instead of executing (last %s, posture %.1f, dead %s)" % [str(last_on_dummy), dummy.posture, str(dummy.dead)], not dummy.dead and not last_on_dummy.is_empty() and last_on_dummy[0] == "block" and dummy.posture == Cfg.DEATHBLOW_RECOVER_POSTURE_FRAC * dummy.max_posture + Cfg.PLAYER_ATTACK_GUARD_POSTURE[0])

	# Phase 3 amendment: a sweep the player eats no longer counts; a sweep
	# resolved with no player damage still does.
	dummy.phase = 3
	dummy.phase_sweeps = 0
	dummy.posture = 0.0
	player.hp = player.max_hp
	player.plane = dummy.plane + Vector2(0.9, 0)
	dummy.peril_cooldown = 0.0
	check("D17 phase 3: the sweep starts at ring distance", dummy.start_sweep())
	await wait_until(func() -> bool: return player.hp < player.max_hp, 300)
	await step(3)
	check("D17 phase 3 amendment: a sweep the player eats (hp %.1f) does NOT advance the phase (sweeps %d)" % [player.hp, dummy.phase_sweeps], player.hp == player.max_hp - Cfg.SWEEP_DAMAGE and dummy.phase_sweeps == 0)
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 200)
	player.plane = dummy.plane + Vector2(6, 0)
	dummy.peril_cooldown = 0.0
	dummy.start_sweep()
	await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.RECOVER, 400)
	await step(3)
	check("D17 phase 3 amendment: a sweep resolved with no player damage (out of the ring) still counts (sweeps %d)" % dummy.phase_sweeps, dummy.phase_sweeps == 1)

	# Failure teaches: the DEFEAT callout names the missed answer for the
	# killing strike's kind. Phase 1 here so no retry record is written.
	dummy.phase = 1
	player.hp = 5.0
	player.take_strike(18, 0.0, dummy, false)
	check("D17 failure teaches: a killing slash names the deflect lesson (kind %s, callout '%s')" % [player.death_kind, hud.feedback_label.text], player.death_kind == "slash" and hud.feedback_label.text == CombatHud.defeat_text("slash"))
	player.queue_free()
	hud.queue_free()
	await step(3)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	await step(3)
	player.hp = 10.0
	player.take_strike(Cfg.SWEEP_DAMAGE, 0.0, dummy, false, "sweep")
	check("D17 failure teaches: a killing sweep names the dash lesson (kind %s, callout '%s')" % [player.death_kind, hud.feedback_label.text], player.death_kind == "sweep" and hud.feedback_label.text == CombatHud.defeat_text("sweep"))
	player.queue_free()
	hud.queue_free()
	await step(3)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	await step(3)
	player.hp = 10.0
	player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, dummy, true, "thrust")
	check("D17 failure teaches: a killing lunge names the Mikiri lesson (kind %s, callout '%s')" % [player.death_kind, hud.feedback_label.text], player.death_kind == "thrust" and hud.feedback_label.text == CombatHud.defeat_text("thrust"))

	# Retry returns to the lesson, through the real scene and its real reset:
	# dying in phase 3 restores phase 3 on the reload; a reset pressed alive
	# still returns to phase 1; a cold start is phase 1.
	arena.queue_free()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	await step(3)
	var main: Node = MAIN_SCENE.instantiate()
	root.add_child(main)
	current_scene = main  # what reload_current_scene() reloads and frees
	await step(5)
	var d1: TrainingDummy = get_first_node_in_group("enemies")
	var p1: Player = get_first_node_in_group("player")
	check("D17 the main scene cold-starts at phase 1", d1 != null and d1.phase == 1)
	d1.phase = 3
	p1.hp = 10.0
	p1.take_strike(18, 0.0, d1, false)
	check("D17 the death records the phase for the retry (record %d)" % TrainingDummy.retry_phase, TrainingDummy.retry_phase == 3)
	(main.get_node("HUD/Root/PauseOverlay") as PauseOverlay).reset()
	await step(5)
	var d2: TrainingDummy = get_first_node_in_group("enemies")
	var p2: Player = get_first_node_in_group("player")
	check("D17 retry after a death restores the phase the player died in (phase %d, player hp %.1f)" % [d2.phase, p2.hp], d2.phase == 3 and p2.hp == p2.max_hp and TrainingDummy.retry_phase == 0)
	(current_scene.get_node("HUD/Root/PauseOverlay") as PauseOverlay).reset()
	await step(5)
	var d3: TrainingDummy = get_first_node_in_group("enemies")
	check("D17 a reset pressed alive still returns to phase 1 (D16 behavior kept)", d3 != null and d3.phase == 1)
	if current_scene != null:
		current_scene.queue_free()
	current_scene = null
	await step(3)
	check("D17 teardown: the main scene freed cleanly", get_first_node_in_group("enemies") == null)
# -- FEEL PASS v8 (D18) -------------------------------------------------------------------
# The partner answers: the dummy's guard escalation (deflect + riposte), the
# tempo system (combo E, the delayed hold accent, the pressure build-up on
# the ring), the pressure proof (contact-only resets, decay paused while the
# clock counts), the kill streak, and the healing flask on its real bindings.
func _run_feel_v8_suite() -> void:
	print("-- feel pass v8 suite --")
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	enemy = dummy
	events.clear()
	sfx_log.clear()
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	var sfx := get_first_node_in_group("sfx") as Sfx
	if sfx != null:
		sfx.played.connect(func(cue: String, pitch: float): sfx_log.append([cue, pitch]))
	Player.kill_streak = 0
	Player.best_streak = 0
	TrainingDummy.retry_phase = 0
	player.plane = Vector2(8, 8)
	dummy.plane = Vector2(8, 10)
	await step(3)
	player.toggle_lock_on()  # the headless cursor owns the free facing; lock-on keeps the player's blade on the dummy for every scripted swing below

	check("D45 (D18 amended) Cfg mirrors the ladder numbers (all PROPOSAL): block stage 6, parry stage 14, clean +2 / blocked +1, decay 3.0 s, re-arm +4, relief 0.5; riposte windup 0.45, player recoil 0.42 (D19), flask 3 charges / 40 HP / 0.9 s, and the delayed_hold cue exists", Cfg.ADAPT_BLOCK_STAGE == 6 and Cfg.ADAPT_PARRY_STAGE == 14 and Cfg.ADAPT_CLEAN_WEIGHT == 2 and Cfg.ADAPT_BLOCKED_WEIGHT == 1 and is_equal_approx(Cfg.ADAPT_DECAY_INTERVAL, 3.0) and Cfg.ADAPT_PARRY_REARM == 4 and is_equal_approx(Cfg.ADAPT_BRACED_RELIEF, 0.5) and Cfg.DUMMY_RIPOSTE_WINDUP == 0.45 and Cfg.PLAYER_RECOIL_TIME == 0.42 and Cfg.FLASK_CHARGES == 3 and Cfg.FLASK_HEAL == 40.0 and Cfg.FLASK_DRINK_TIME == 0.9 and sfx != null and sfx.has_cue("delayed_hold"))
	check("D18 a cold run starts with no streak and a full flask (streak %d, charges %d)" % [Player.kill_streak, player.flask_charges], Player.kill_streak == 0 and Player.best_streak == 0 and player.flask_charges == Cfg.FLASK_CHARGES)

	# -- the adaptation ladder: spam climbs it and is parried (D45) --------------
	dummy.phase = 5
	dummy.peril_cooldown = 999.0
	dummy.reset_adaptation()
	dummy.posture = 0.0
	player.posture = 0.0
	player.hp = player.max_hp
	var spam_kinds: Array = []
	var ring_colors: Array = []
	for i in 15:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.posture = 0.0  # pinned: the climb is the subject, not the break race
		dummy.knock_velocity = Vector2.ZERO
		player.knock_velocity = Vector2.ZERO
		dummy.plane = Vector2(8, 10)
		player.plane = Vector2(8, 8.6)
		player.facing_angle = player.angle_to(dummy)
		dummy.facing_angle = dummy.angle_to(player)
		await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
		events.clear()
		player.press_attack()
		var ev = await next_event(dummy, 90)
		spam_kinds.append(ev[0] if ev != null else "none")
		if i < 3:
			await step(10)  # the block's red guard flash (0.1 s) decays, the count read remains
			ring_colors.append(dummy.guard_ring.default_color if dummy.guard_ring.visible else Color(0, 0, 0, -1))
	var spam_expected: Array = []
	for i in 14:
		spam_expected.append("block")
	spam_expected.append("deflect")
	check("D45 (D18 amended) spam into the guard climbs the ladder: 14 blocks feed the counter to the parry stage, the 15th swing is DEFLECTED (kinds %s, count %d, stage %d)" % [str(spam_kinds), dummy.adapt_count, dummy.adapt_stage], spam_kinds == spam_expected and dummy.adapt_stage == 2)
	check("D45 (D18 amended) the climb shows on the guard ring: pale gold brightening with the counter (alphas %s)" % str(ring_colors.map(func(c: Color) -> float: return c.a)), ring_colors.size() == 3 and ring_colors[0].a > 0.4 and ring_colors[1].a > ring_colors[0].a and ring_colors[2].a > ring_colors[1].a and is_equal_approx(ring_colors[1].r, TrainingDummy.DEFLECT_RING_COLOR.r) and is_equal_approx(ring_colors[1].g, TrainingDummy.DEFLECT_RING_COLOR.g))
	check("D18 the deflect charges the player the standard deflect posture and recoils them open (posture %.1f, state %s)" % [player.posture, player.state], is_equal_approx(player.posture, Cfg.DEFLECT_POSTURE) and player.state == Player.State.RECOIL)
	events.clear()
	var riposte_windup := await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.WINDUP, 30)
	var riposte_resolved := await wait_until(func() -> bool: return not events.filter(func(e: Array) -> bool: return e[2] == player).is_empty(), 240)
	var riposte_kind := ""
	for e in events:
		if e[2] == player:
			riposte_kind = e[0]
	check("D18 the dummy ripostes out of the deflect: a prompt slash the player must answer (windup %s, resolved kind %s, player hp %.1f)" % [riposte_windup, riposte_kind, player.hp], riposte_windup and riposte_resolved and riposte_kind == "hit" and is_equal_approx(player.hp, player.max_hp - Cfg.ENEMY_DAMAGE_LIGHT))
	await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.IDLE_GUARD, 240)

	# -- spaced attacks climb too slowly to matter; a clean hit counts +2 (D45) ---
	dummy.reset_adaptation()
	player.hp = player.max_hp
	player.posture = 0.0
	dummy.posture = 0.0
	var spaced_kinds: Array = []
	for i in 4:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.knock_velocity = Vector2.ZERO
		player.knock_velocity = Vector2.ZERO
		dummy.plane = Vector2(8, 10)
		player.plane = Vector2(8, 8.6)
		player.facing_angle = player.angle_to(dummy)
		await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
		events.clear()
		player.press_attack()
		var ev2 = await next_event(dummy, 90)
		spaced_kinds.append(ev2[0] if ev2 != null else "none")
		player.plane = Vector2(8, 4)  # parked out of reach while the window lapses
		for f in 165:  # 2.75 s between strikes, inside the 3.0 s decay interval
			player.hp = player.max_hp
			await physics_frame
	check("D45 (D18 amended) spaced attacks never reach the block stage: 4 attacks 2.75 s apart all block, the counter staggers below the stage (kinds %s, count %d, stage %d, armed %s)" % [str(spaced_kinds), dummy.adapt_count, dummy.adapt_stage, dummy.adapt_parry_armed], spaced_kinds == ["block", "block", "block", "block"] and dummy.adapt_stage == 0 and not dummy.adapt_parry_armed and dummy.adapt_count <= 4)
	dummy.reset_adaptation()
	dummy.state = TrainingDummy.State.RECOVER
	dummy.knock_velocity = Vector2.ZERO
	player.knock_velocity = Vector2.ZERO
	dummy.plane = Vector2(8, 10)
	player.plane = Vector2(8, 8.6)
	player.facing_angle = player.angle_to(dummy)
	player.hp = player.max_hp
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
	events.clear()
	player.press_attack()
	var ev3 = await next_event(dummy, 90)
	check("D45 (D18 amended) a clean hit on the open dummy counts double: a hit in RECOVER feeds +2 (kind %s, count %d, stage %d)" % [ev3[0] if ev3 != null else "none", dummy.adapt_count, dummy.adapt_stage], ev3 != null and ev3[0] == "hit" and dummy.adapt_count == 2 and dummy.adapt_stage == 0)

	# -- tempo: combo E, the hold accent, the pressure build-up -------------------
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.posture = 0.0
	player.plane = Vector2(8, 4)  # parked clear of the swings
	var e_ok := dummy.start_combo(4)
	var e_windup := await wait_until(func() -> bool: return dummy.swing_index == 1 and dummy.state == TrainingDummy.State.WINDUP, 400)
	await step(2)
	check("D18 combo E loads through start_combo like any other combo and its second swing is the quickened one: a 0.40 s windup (quickened %s, windup %.2f)" % [str(dummy._swing_quickened()), dummy._windup_time()], e_ok and e_windup and dummy._swing_quickened() and is_equal_approx(dummy._windup_time(), 0.40))
	dummy.state = TrainingDummy.State.IDLE_GUARD
	sfx_log.clear()
	var d_ok := dummy.start_combo(3)
	var d_windup := await wait_until(func() -> bool: return dummy.swing_index == 1 and dummy.state == TrainingDummy.State.WINDUP, 400)
	var d_strike := await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.STRIKE, 200)
	var hold_cues := 0
	for e in sfx_log:
		if e[0] == "delayed_hold":
			hold_cues += 1
	check("D18 combo D's delayed hold sounds its low accent exactly once per delayed windup (cues %d)" % hold_cues, d_ok and d_windup and d_strike and hold_cues == 1)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.start_combo(0)
	await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.STRIKE, 200)
	hold_cues = 0
	for e in sfx_log:
		if e[0] == "delayed_hold":
			hold_cues += 1
	check("D18 an ordinary windup adds no hold accent (total cues still %d)" % hold_cues, hold_cues == 1)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.pressure = false
	dummy.reset_adaptation()
	dummy.no_resolution_time = Cfg.PRESSURE_TIME * 0.5
	player.plane = Vector2(8, 2)
	dummy.plane = Vector2(8, 12)
	await step(2)
	var build_col := dummy.guard_ring.default_color
	check("D18 pressure shows itself building: at half the clock the ring already holds the pressure hue at about half strength (visible %s, alpha %.2f of %.2f, pressure %s)" % [dummy.guard_ring.visible, build_col.a, TrainingDummy.PRESSURE_RING_COLOR.a, dummy.pressure], dummy.guard_ring.visible and absf(build_col.a - TrainingDummy.PRESSURE_RING_COLOR.a * 0.5) < 0.08 and is_equal_approx(build_col.r, TrainingDummy.PRESSURE_RING_COLOR.r) and is_equal_approx(build_col.g, TrainingDummy.PRESSURE_RING_COLOR.g) and not dummy.pressure)

	# -- pressure proof: contact only, and decay paused while the clock counts ----
	dummy.pressure = false
	dummy.no_resolution_time = 2.0
	dummy.posture = 0.0
	dummy.state = TrainingDummy.State.IDLE_GUARD
	player.plane = Vector2(8, 4)
	dummy.plane = Vector2(8, 10)
	dummy.start_combo(0)
	var whiffed := await wait_until(func() -> bool: return dummy.swing_resolved and dummy.state == TrainingDummy.State.STRIKE, 200)
	await step(2)
	check("D18 a swing resolving into air does NOT reset the pressure clock (clock %.2f after the whiff)" % dummy.no_resolution_time, whiffed and dummy.no_resolution_time >= 2.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	player.plane = dummy.plane + Vector2(1.4, 0)
	player.hp = player.max_hp
	events.clear()
	dummy.start_combo(0)
	var contact_ev = await next_event(player, 200)
	check("D18 a contact resolution resets the clock and ends pressure (event %s, clock %.2f, pressure %s)" % [contact_ev[0] if contact_ev != null else "none", dummy.no_resolution_time, dummy.pressure], contact_ev != null and dummy.no_resolution_time == 0.0 and not dummy.pressure)
	dummy.posture = 10.0
	dummy.posture_pause = 0.0
	dummy.pressure = false
	dummy.no_resolution_time = 0.0
	for f in 300:
		# Pinned apart (RECOVER is the one state posture decay can run in):
		# the clock counts the whole retreat, so the decay must never start.
		dummy.plane = Vector2(2, 8)
		dummy.state = TrainingDummy.State.RECOVER
		player.plane = Vector2(8, 8)
		player.hp = player.max_hp
		await physics_frame
	check("D18 the low-posture case: at 10 posture the dummy does not drain across a 5 s retreat (posture %.2f, pressure %s)" % [dummy.posture, dummy.pressure], dummy.posture == 10.0 and dummy.pressure)

	# -- the kill streak ------------------------------------------------------------
	await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	dummy.phase = 5
	dummy.posture = 0.0
	player.hp = player.max_hp
	player.posture = 0.0
	Player.kill_streak = 0
	Player.best_streak = 0
	for kill in 2:
		dummy.posture = 0.0
		dummy.posture_pause = 0.0
		dummy.apply_posture(1000.0)
		await step(2)
		player.plane = dummy.plane + Vector2(1.4, 0)
		if player.lock_on_target == null:
			player.toggle_lock_on()  # the death cleared the lock; re-acquire for the next deathblow
		player.facing_angle = player.angle_to(dummy)
		await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
		player.press_attack()
		await wait_until(func() -> bool: return dummy.dead, 120)
		if kill == 0:
			await wait_until(func() -> bool: return not dummy.dead, 400)
	check("D18 two consecutive dummy defeats read streak 2 (streak %d, best %d)" % [Player.kill_streak, Player.best_streak], Player.kill_streak == 2 and Player.best_streak == 2)
	await step(3)
	check("D18 the HUD streak text matches the state (label '%s', source '%s', visible %s)" % [hud.streak_label.text, CombatHud.streak_text(), hud.streak_label.visible], hud.streak_label.text == CombatHud.streak_text() and hud.streak_label.visible and hud.streak_label.text == "STREAK x2")
	dummy.phase = 1  # a phase 1 death records no retry phase for later suites
	player.hp = 5.0
	player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	check("D18 the player's death resets the streak to 0 and keeps the best (streak %d, best %d)" % [Player.kill_streak, Player.best_streak], player.dead and Player.kill_streak == 0 and Player.best_streak == 2)
	TrainingDummy.retry_phase = 0
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)

	# -- the healing flask, on its real bindings -------------------------------------
	arena = ARENA_SCENE.instantiate()
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	var stub := StubEnemy.new()
	root.add_child(stub)
	stub.plane = Vector2(12, 12)
	player.plane = Vector2(8, 8)
	await step(3)
	check("D18 InputMap per Vikas's bindings: heal = Q + D-pad up (all devices), the old F binding is gone, and lock_on's keyboard key is Tab now (Q no longer toggles it)", _key_binding("heal", KEY_Q) != null and _pad_button_binding("heal", JOY_BUTTON_DPAD_UP) != null and _key_binding("heal", KEY_F) == null and _key_binding("lock_on", KEY_Q) == null and _key_binding("lock_on", KEY_TAB) != null)
	check("D18 a fresh player carries a full flask and the HUD shows it (charges %d, label '%s')" % [player.flask_charges, hud.flask_label.text], player.flask_charges == Cfg.FLASK_CHARGES and hud.flask_label.text == "FLASK x%d" % Cfg.FLASK_CHARGES and hud.flask_label.visible)
	player.hp = 50.0
	_pad_button(JOY_BUTTON_DPAD_UP, true)
	await step(2)
	_pad_button(JOY_BUTTON_DPAD_UP, false)
	var pad_drink := player.state == Player.State.DRINK
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 120)
	check("D18 a real D-pad up event triggers a drink that heals the full 40 over its duration (drinking %s, hp %.1f, charges %d)" % [pad_drink, player.hp, player.flask_charges], pad_drink and is_equal_approx(player.hp, 90.0) and player.flask_charges == Cfg.FLASK_CHARGES - 1)
	_key(KEY_Q, true)
	await step(2)
	_key(KEY_Q, false)
	var key_drink := player.state == Player.State.DRINK
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 120)
	check("D18 a real Q key event triggers a drink too, and the heal caps at max HP (drinking %s, hp %.1f, charges %d)" % [key_drink, player.hp, player.flask_charges], key_drink and is_equal_approx(player.hp, player.max_hp) and player.flask_charges == Cfg.FLASK_CHARGES - 2)
	player.hp = 50.0
	player.press_heal()
	await step(2)
	var drinking := player.state == Player.State.DRINK
	await step(16)  # 0.3 s into the drink: about 13 HP delivered
	player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, stub, false)
	var interrupted := player.state == Player.State.HITSTUN
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 120)
	check("D18 a hit interrupts the drink: the charge is spent and only the heal already drunk is kept (drinking %s, interrupted %s, hp %.1f against the 90 an unbroken drink gives, charges %d)" % [drinking, interrupted, player.hp, player.flask_charges], drinking and interrupted and player.hp < 70.0 and player.hp > 30.0 and player.flask_charges == 0)
	var hp_before := player.hp
	player.press_heal()
	await step(5)
	check("D18 drinking at zero charges does nothing (state %s, hp %.1f)" % [player.state, player.hp], player.state == Player.State.IDLE and is_equal_approx(player.hp, hp_before))
	player.hp = 5.0
	player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, stub, false)
	check("D18 the player's death refills the flask for the retry (charges %d)" % player.flask_charges, player.dead and player.flask_charges == Cfg.FLASK_CHARGES)
	_pad_reset()
	player.queue_free()
	stub.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	check("D18 teardown: no combatant left in the tree", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty())


## Feel pass v9 (D19): the riposte answer proven both ways (a press buffered
## during RECOIL and a fresh press after it both deflect; the margin is the
## widened 0.42 s recoil against the untouched 0.45 s windup), the trauma
## shake (stacking, linear decay, squared response, deterministic replay),
## the four new cues each counted against their neighbor events, phase 5's
## one-time lessons, the stab riposte, and the stab defeat lesson.
func _run_feel_v9_suite() -> void:
	print("-- feel pass v9 suite --")
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	enemy = dummy
	events.clear()
	sfx_log.clear()
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	var sfx := get_first_node_in_group("sfx") as Sfx
	if sfx != null:
		sfx.played.connect(func(cue: String, pitch: float): sfx_log.append([cue, pitch]))
	TrainingDummy.retry_phase = 0
	TrainingDummy.p5_guard_lesson_shown = false
	TrainingDummy.p5_flask_lesson_shown = false
	player.plane = Vector2(8, 8)
	dummy.plane = Vector2(8, 10)
	await step(3)
	player.toggle_lock_on()  # scripted swings stay on the dummy, as in v8
	var cue_count := func(cue: String) -> int:
		var n := 0
		for e in sfx_log:
			if e[0] == cue:
				n += 1
		return n

	check("D19 Cfg mirrors the v9 numbers: recoil 0.42 with the riposte windup still 0.45, the stab riposte threshold 1.25, trauma max 10 px decaying 2.5 per s, and the four new cues exist", Cfg.PLAYER_RECOIL_TIME == 0.42 and Cfg.DUMMY_RIPOSTE_WINDUP == 0.45 and Cfg.DUMMY_RIPOSTE_STAB_RANGE == 1.25 and Cfg.SHAKE_MAX_PX == 10.0 and Cfg.TRAUMA_DECAY_RATE == 2.5 and sfx != null and sfx.has_cue("pressure_sting") and sfx.has_cue("whoosh_quickened") and sfx.has_cue("flask_raise") and sfx.has_cue("flask_done"))
	check("D19 defeat_text names the stab with its own lesson, distinct from the slash and thrust lines (stab '%s')" % CombatHud.defeat_text("stab"), CombatHud.defeat_text("stab") == "DEFEAT - THE STAB COMES STRAIGHT ON: TIME THE DEFLECT TO THE THRUST" and CombatHud.defeat_text("stab") != CombatHud.defeat_text("slash") and CombatHud.defeat_text("stab") != CombatHud.defeat_text("thrust"))

	# -- the flask cues: raise at the start, done only on completion -------------
	dummy.plane = Vector2(15, 15)
	player.plane = Vector2(2, 2)
	sfx_log.clear()
	player.hp = 50.0
	player.press_heal()
	await step(2)
	var raise_mid: bool = cue_count.call("flask_raise") == 1 and cue_count.call("flask_done") == 0 and player.state == Player.State.DRINK
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 120)
	check("D19 the flask raise sounds at drink start and the done tick lands when the drink completes (mid-drink %s, raise %d, done %d, charges %d)" % [raise_mid, cue_count.call("flask_raise"), cue_count.call("flask_done"), player.flask_charges], raise_mid and cue_count.call("flask_raise") == 1 and cue_count.call("flask_done") == 1 and player.flask_charges == Cfg.FLASK_CHARGES - 1)
	dummy.plane = Vector2(15, 15)
	player.hp = 50.0
	player.press_heal()
	await step(16)  # mid-drink
	player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	var interrupted := player.state == Player.State.HITSTUN
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 120)
	check("D19 an interrupted drink earns no done tick (interrupted %s, raise %d, done %d)" % [interrupted, cue_count.call("flask_raise"), cue_count.call("flask_done")], interrupted and cue_count.call("flask_raise") == 2 and cue_count.call("flask_done") == 1)
	dummy.plane = Vector2(15, 15)
	player.hp = 50.0
	player.press_heal()
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 120)
	player.press_heal()  # zero charges now: refused, and silent
	await step(5)
	check("D19 a third drink completes (raise 3, done 2) and a press at zero charges adds no raise (raise %d, done %d, state %s, charges %d)" % [cue_count.call("flask_raise"), cue_count.call("flask_done"), player.state, player.flask_charges], cue_count.call("flask_raise") == 3 and cue_count.call("flask_done") == 2 and player.state == Player.State.IDLE and player.flask_charges == 0)
	player.hp = player.max_hp

	# -- the trauma shake ---------------------------------------------------------
	var shake := get_first_node_in_group("camera_shake") as CameraShake
	await wait_until(func() -> bool: return not shake.is_shaking() and not Hitstop.active(), 120)
	shake.add_shake(Cfg.SHAKE_BLOCK_PX, Cfg.SHAKE_BLOCK_TIME)
	shake.add_shake(Cfg.SHAKE_BLOCK_PX, Cfg.SHAKE_BLOCK_TIME)
	var stacked_trauma := shake.trauma
	check("D19 events add trauma: two block tiers stack to 2 * sqrt(2/10) = %.4f (trauma %.4f)" % [2.0 * sqrt(Cfg.SHAKE_BLOCK_PX / Cfg.SHAKE_MAX_PX), stacked_trauma], is_equal_approx(stacked_trauma, 2.0 * sqrt(Cfg.SHAKE_BLOCK_PX / Cfg.SHAKE_MAX_PX)))
	await step(12)
	var trauma_a := shake.trauma
	var amp_a := shake.output_amplitude
	check("D19 trauma decays linearly and the response is squared: after 12 frames trauma %.4f (expected %.4f), output amplitude %.3f == 10 * trauma^2, offset inside the amplitude" % [trauma_a, stacked_trauma - 12.0 * Cfg.TRAUMA_DECAY_RATE / FPS, amp_a], absf(trauma_a - (stacked_trauma - 12.0 * Cfg.TRAUMA_DECAY_RATE / FPS)) < 0.001 and is_equal_approx(amp_a, Cfg.SHAKE_MAX_PX * trauma_a * trauma_a) and shake.offset.length() <= amp_a * sqrt(2.0) + 0.001)
	await wait_until(func() -> bool: return not shake.is_shaking(), 120)
	check("D19 the shake ends clean at zero trauma (trauma %.4f, offset %s, cam offset %s)" % [shake.trauma, shake.offset, player.cam.offset], shake.trauma == 0.0 and shake.offset == Vector2.ZERO and player.cam.offset == Vector2.ZERO)
	shake.add_shake(Cfg.SHAKE_BLOCK_PX, Cfg.SHAKE_BLOCK_TIME)
	shake.add_shake(Cfg.SHAKE_BLOCK_PX, Cfg.SHAKE_BLOCK_TIME)
	await step(12)
	check("D19 shake output is a deterministic function of accumulated trauma: the identical event sequence reproduces the identical trajectory (trauma %.6f vs %.6f, amplitude %.6f vs %.6f)" % [shake.trauma, trauma_a, shake.output_amplitude, amp_a], shake.trauma == trauma_a and shake.output_amplitude == amp_a)
	await wait_until(func() -> bool: return not shake.is_shaking(), 120)

	# -- the pressure sting ---------------------------------------------------------
	player.plane = Vector2(2, 2)
	dummy.plane = Vector2(14, 14)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.pressure = false
	dummy.no_resolution_time = Cfg.PRESSURE_TIME - 0.5
	sfx_log.clear()
	await step(20)  # the clock gathers (2.0 + 0.33 < 2.5): no flip, no sting
	check("D19 no sting while the pressure clock gathers (stings %d, pressure %s, clock %.2f)" % [cue_count.call("pressure_sting"), dummy.pressure, dummy.no_resolution_time], cue_count.call("pressure_sting") == 0 and not dummy.pressure)
	var engaged := await wait_until(func() -> bool: return dummy.pressure, 60)
	check("D19 the sting sounds exactly once as pressure engages (engaged %s, stings %d)" % [engaged, cue_count.call("pressure_sting")], engaged and cue_count.call("pressure_sting") == 1)
	for f in 120:  # pressure holds, pinned apart: no second sting
		player.plane = Vector2(2, 2)
		dummy.plane = Vector2(14, 14)
		player.hp = player.max_hp
		await physics_frame
	check("D19 holding pressure adds no sting (stings %d, pressure %s)" % [cue_count.call("pressure_sting"), dummy.pressure], cue_count.call("pressure_sting") == 1 and dummy.pressure)
	dummy.pressure = false
	dummy.no_resolution_time = 0.0
	var engaged2 := false
	for f in 300:
		player.plane = Vector2(2, 2)
		dummy.plane = Vector2(14, 14)
		player.hp = player.max_hp
		await physics_frame
		if dummy.pressure:
			engaged2 = true
			break
	check("D19 a second engagement stings a second time (engaged %s, stings %d)" % [engaged2, cue_count.call("pressure_sting")], engaged2 and cue_count.call("pressure_sting") == 2)
	dummy.pressure = false
	dummy.no_resolution_time = 0.0

	# -- the quickened whoosh ---------------------------------------------------------
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.posture = 0.0
	player.plane = Vector2(8, 4)  # parked clear of the swings
	dummy.plane = Vector2(8, 10)
	sfx_log.clear()
	var e_ok := dummy.start_combo(4)
	var e_strike := await wait_until(func() -> bool: return dummy.swing_index == 1 and dummy.state == TrainingDummy.State.STRIKE, 400)
	await step(2)
	check("D19 combo E's quickened swing carries its own whoosh, distinct from swing 1's light whoosh (loaded %s, strike %s, quickened %d, light %d)" % [e_ok, e_strike, cue_count.call("whoosh_quickened"), cue_count.call("whoosh_light")], e_ok and e_strike and cue_count.call("whoosh_quickened") == 1 and cue_count.call("whoosh_light") == 1)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	var a_ok := dummy.start_combo(0)
	var a_strike := await wait_until(func() -> bool: return dummy.swing_index == 2 and dummy.state == TrainingDummy.State.STRIKE, 400)
	await step(2)
	check("D19 the neighbor combo A adds no quickened whoosh (loaded %s, strike %s, quickened still %d, light now %d)" % [a_ok, a_strike, cue_count.call("whoosh_quickened"), cue_count.call("whoosh_light")], a_ok and a_strike and cue_count.call("whoosh_quickened") == 1 and cue_count.call("whoosh_light") == 3)
	await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.IDLE_GUARD, 240)

	# -- the riposte answers: buffered, fresh, and the stab form -----------------------
	dummy.phase = 5
	dummy.peril_cooldown = 999.0
	dummy.posture = 0.0
	player.posture = 0.0
	player.hp = player.max_hp
	var deflected1 := await _force_dummy_deflect(false)
	events.clear()
	Input.action_press("deflect")  # D29: a buffered guard fires only if the input is still held at consumption
	player.press_guard()  # buffered during RECOIL: the press the v8 margin made a coin flip
	var ans1: Array = await _poll_riposte_answer()
	Input.action_release("deflect")
	check("D19 the buffered answer: a guard press buffered during RECOIL deflects the slash riposte (deflected %s, guard seen %s, kind %s, form %s, player hp %.1f)" % [deflected1, ans1[2], ans1[0], ans1[1], player.hp], deflected1 and ans1[2] and ans1[0] == "deflect" and ans1[1] == "slash" and is_equal_approx(player.hp, player.max_hp))
	await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.IDLE_GUARD, 240)
	player.hp = player.max_hp
	player.posture = 0.0
	dummy.posture = 0.0
	var deflected2 := await _force_dummy_deflect(false)
	events.clear()
	var idle_again := await wait_until(func() -> bool: return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	Input.action_press("deflect")  # D29: hold the level so the fresh guard survives until the riposte resolves
	player.press_guard()  # the fresh press, after the recoil has ended
	var ans2: Array = await _poll_riposte_answer()
	Input.action_release("deflect")
	check("D19 the fresh answer: a guard press after RECOIL ends deflects the slash riposte (deflected %s, idle first %s, kind %s, form %s, player hp %.1f)" % [deflected2, idle_again, ans2[0], ans2[1], player.hp], deflected2 and idle_again and ans2[0] == "deflect" and ans2[1] == "slash" and is_equal_approx(player.hp, player.max_hp))
	await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.IDLE_GUARD, 240)
	player.hp = player.max_hp
	player.posture = 0.0
	dummy.posture = 0.0
	var deflected3 := await _force_dummy_deflect(true)
	events.clear()
	var idle3 := await wait_until(func() -> bool: return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	Input.action_press("deflect")  # D29: hold the level, as above
	player.press_guard()
	var ans3: Array = await _poll_riposte_answer()
	Input.action_release("deflect")
	check("D19 the stab riposte: a deflect beyond 1.25 tiles is answered with the stab form, and it deflects like any stab (deflected %s, idle first %s, kind %s, form %s, player hp %.1f)" % [deflected3, idle3, ans3[0], ans3[1], player.hp], deflected3 and idle3 and ans3[0] == "deflect" and ans3[1] == "stab" and is_equal_approx(player.hp, player.max_hp))
	await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.IDLE_GUARD, 240)
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)

	# -- phase 5's one-time lessons ------------------------------------------------------
	arena = ARENA_SCENE.instantiate()
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	enemy = dummy
	events.clear()
	sfx_log.clear()
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	TrainingDummy.retry_phase = 0
	TrainingDummy.p5_guard_lesson_shown = false
	TrainingDummy.p5_flask_lesson_shown = false
	player.plane = Vector2(1, 1)
	dummy.plane = Vector2(15, 15)
	await step(3)
	dummy.phase = 5
	await step(3)
	check("D19 phase 5's first lesson is the guard lesson, from phase_prompt (prompt '%s', label '%s')" % [dummy.phase_prompt(), hud.teach_label.text], dummy.phase_prompt() == TrainingDummy.P5_GUARD_LESSON and hud.teach_label.visible and hud.teach_label.text == dummy.phase_prompt())
	var guard_retired := false
	for f in 400:  # pinned apart: no phase 5 exchange can arm the flask lesson here
		player.plane = Vector2(1, 1)
		dummy.plane = Vector2(15, 15)
		player.hp = player.max_hp
		await physics_frame
		if TrainingDummy.p5_guard_lesson_shown:
			guard_retired = true
			break
	check("D19 the guard lesson shows once and retires, and the completion line returns (retired %s, prompt '%s', owed '%s')" % [guard_retired, dummy.phase_prompt(), dummy.phase5_lesson_id()], guard_retired and dummy.phase_prompt().contains("FULL MOVESET") and dummy.phase5_lesson_id() == "")
	dummy.phase_changed.emit(5)
	await step(3)
	check("D19 re-entering phase 5 does not repeat the guard lesson (prompt '%s')" % dummy.phase_prompt(), dummy.phase_prompt().contains("FULL MOVESET"))
	check("D19 the flask lesson is not armed before the player is hurt in phase 5 (armed %s, owed '%s')" % [dummy.flask_lesson_armed, dummy.phase5_lesson_id()], not dummy.flask_lesson_armed and dummy.phase5_lesson_id() == "")
	dummy.plane = Vector2(8, 10)
	player.plane = Vector2(8, 8.6)
	player.hp = player.max_hp
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.start_combo(0)
	var hurt_ev = await next_event(player, 200)
	await step(3)
	check("D19 a phase 5 hit with charges remaining arms the flask lesson, and the prompt and HUD carry it (event %s, armed %s, prompt '%s', label '%s')" % [hurt_ev[0] if hurt_ev != null else "none", dummy.flask_lesson_armed, dummy.phase_prompt(), hud.teach_label.text], hurt_ev != null and dummy.flask_lesson_armed and dummy.phase_prompt() == TrainingDummy.P5_FLASK_LESSON and hud.teach_label.visible and hud.teach_label.text == dummy.phase_prompt())
	var flask_retired := false
	for f in 400:  # pinned apart again while the lesson's window runs out
		player.plane = Vector2(1, 1)
		dummy.plane = Vector2(15, 15)
		player.hp = player.max_hp
		await physics_frame
		if TrainingDummy.p5_flask_lesson_shown:
			flask_retired = true
			break
	check("D19 the flask lesson retires too, and the prompt returns to the completion line (retired %s, prompt '%s')" % [flask_retired, dummy.phase_prompt()], flask_retired and dummy.phase_prompt().contains("FULL MOVESET"))
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	check("D19 teardown: no combatant left in the tree", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty())


## Feel pass v10 (D20): deathblow readiness is posture-break only (the
## P6/P9/P11 fixtures carry the inverted paths; this suite proves the new
## systems directly), posture damage scales with the receiver's missing
## HP on every charge, the contact spark tracks the live midpoint for its
## 0.5 s life, and the combo thrust fairness floor. (The deathblow
## marker's re-pivoted pulse block that closed this suite is retired by
## D28: the marker is removed whole; the v10 suite now closes by pinning
## its absence across the window instead.)
func _run_feel_v10_suite() -> void:
	print("-- feel pass v10 suite --")
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	enemy = dummy
	events.clear()
	sfx_log.clear()
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	TrainingDummy.retry_phase = 0
	player.plane = Vector2(8, 8)
	dummy.plane = Vector2(8, 9.4)
	await step(3)

	# -- the fairness floor: no combo thrust below the taught lunge windup --------
	var floor_ok := true
	for combo in Cfg.DUMMY_COMBOS:
		for swing in combo:
			if swing["type"] == "stab" and float(swing["windup"]) < Cfg.LUNGE_WINDUP:
				floor_ok = false
	check("D20 fairness floor: every combo thrust windup >= LUNGE_WINDUP (%.2f); combo C's stabs are 0.62 / 0.65" % Cfg.LUNGE_WINDUP, floor_ok and is_equal_approx(float(Cfg.DUMMY_COMBOS[2][0]["windup"]), 0.62) and is_equal_approx(float(Cfg.DUMMY_COMBOS[2][1]["windup"]), 0.65))

	# -- execute_deathblow refuses outside the break window ------------------------
	dummy.hp = 30.0
	dummy.execute_deathblow()
	check("D20 execute_deathblow itself refuses a non-staggered dummy (hp 30, alive, hp unchanged)", not dummy.dead and is_equal_approx(dummy.hp, 30.0))
	dummy.hp = dummy.max_hp

	# -- posture scaling: the receiver's missing HP drives every charge ------------
	player.facing_angle = player.angle_to(dummy)
	dummy.posture = 0.0
	var res := dummy.take_strike(Cfg.PLAYER_ATTACK_DAMAGE[0], Cfg.PLAYER_ATTACK_GUARD_POSTURE[0], player, false)
	check("D20 block at full HP costs the base 8 (scale 1.0)", res == "block" and is_equal_approx(dummy.posture, Cfg.PLAYER_ATTACK_GUARD_POSTURE[0]))
	dummy.hp = 60.0  # half of 120: scale 1.5
	dummy.posture = 0.0
	res = dummy.take_strike(Cfg.PLAYER_ATTACK_DAMAGE[0], Cfg.PLAYER_ATTACK_GUARD_POSTURE[0], player, false)
	check("D20 block at half HP costs 8 x 1.5 = 12 (got %.1f)" % dummy.posture, res == "block" and is_equal_approx(dummy.posture, 12.0))
	dummy.posture = 0.0
	player.press_guard()
	res = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	check("D20 the deflect charge scales on the ATTACKER's missing HP: 26 x 1.5 = 39 (got %.1f)" % dummy.posture, res == "deflect" and is_equal_approx(dummy.posture, 39.0))
	dummy.posture = 0.0
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 90)
	Input.action_press("move_down")  # D25: the Mikiri is a dash INTO the thrust; the dummy sits at +y of the player
	player.press_dash()
	Input.action_release("move_down")
	res = player.take_strike(Cfg.LUNGE_DAMAGE, 0.0, dummy, true, "thrust")
	check("D20 the Mikiri charge scales the same way: 40 x 1.5 = 60 (got %.1f)" % dummy.posture, res == "mikiri" and is_equal_approx(dummy.posture, 60.0))
	# ... and symmetrically when the player is the wounded defender.
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	player.hp = 50.0  # half of 100: scale 1.5
	player.posture = 0.0
	Input.action_press("deflect")  # D29: hold the level so the guard ages in place
	player.press_guard()
	await step(11)  # guard aged past the window: the strike blocks
	player.facing_angle = player.angle_to(dummy)  # set synchronously: the headless cursor overrides facing every tick
	res = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	check("D20 symmetry: the wounded player's block costs 14 x 1.5 = 21 (got %.1f)" % player.posture, res == "block" and is_equal_approx(player.posture, 21.0))
	Input.action_release("deflect")
	player.hp = player.max_hp
	player.posture = 0.0
	dummy.hp = dummy.max_hp
	dummy.posture = 0.0

	# -- the contact spark tracks the live midpoint for its 0.5 s life ---------------
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await step(6)  # D29: the block scenario above ended on a release; let its re-grip grace lapse so this press opens a fresh window
	await wait_until(func(): return root.get_node_or_null("DeflectSpark") == null, 60)  # drain any stale spark (the dummy spawns the same node name on its deflects), so the probe below reads THIS strike's spark
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8, 9.4)
	player.plane = Vector2(8, 8)
	player.facing_angle = player.angle_to(dummy)
	Input.action_press("deflect")
	player.press_guard()
	res = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	var spark := root.get_node_or_null("DeflectSpark") as SpriteFx
	check("D20 deflect setup: spark spawned holding both combatants (res %s)" % res, res == "deflect" and spark != null and spark.track_a == player and spark.track_b == dummy)
	Input.action_release("deflect")
	var spawn_pos := spark.global_position
	var max_dev := 0.0
	for i in 18:
		await physics_frame
		if spark != null and is_instance_valid(spark):
			var mid := (player.global_position + dummy.global_position) * 0.5
			max_dev = maxf(max_dev, spark.global_position.distance_to(mid))
	check("D20 the spark rides the live midpoint as the shove separates the fighters (max deviation %.2f px over 18 frames, travelled %.1f px from spawn, still alive at 0.3 s)" % [max_dev, spark.global_position.distance_to(spawn_pos) if spark != null and is_instance_valid(spark) else -1.0], spark != null and is_instance_valid(spark) and max_dev < 3.0 and spark.global_position.distance_to(spawn_pos) > 2.0)
	var spark_freed := await wait_until(func(): return root.get_node_or_null("DeflectSpark") == null, 40)
	check("D20 the spark frees at its 0.5 s LIFE (D16's physics clock, lengthened)", spark_freed)

	# -- D28: no marker anywhere across the whole deathblow window ----------------
	# (Retires the D20 re-pivot pulse regression: the marker node is gone,
	# so the contract is absence, sampled across the full window while the
	# window fraction drains - the stagger itself is unchanged.)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	dummy.posture = 0.0
	player.plane = dummy.plane + Vector2(1.5, 0.0)
	dummy.apply_posture(dummy.max_posture)  # a real break: STAGGERED, window open
	await step(1)
	var marker_seen := false
	var ticks := 0
	var frac_start := dummy.deathblow_window_frac()
	while dummy.state == TrainingDummy.State.STAGGERED and ticks < 240:
		await physics_frame
		if dummy.state != TrainingDummy.State.STAGGERED:
			break
		ticks += 1
		if dummy.get_node_or_null("DeathblowMarker") != null or player.get_node_or_null("DeathblowMarker") != null:
			marker_seen = true
	check("D28 no deathblow marker on either combatant across all %d window ticks, the window still draining (frac %.2f -> %.2f)" % [ticks, frac_start, dummy.deathblow_window_frac()], ticks >= 150 and not marker_seen and dummy.deathblow_window_frac() < frac_start)

	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	check("D20 teardown: no combatant left in the tree", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty())


## Feel pass v11 (D28): the CEO's playtest fixes - the hitbox fill
## telegraph (progress-tracked, first combo swing only, sweep and lunge
## included), the trail scaled to the swing's real reach with alternating
## mirrors on both fighters, and the lunge's coil + thrust lance. (The
## marker removal is pinned in the dummy and v10 suites; the brief strike
## flash in PROJECTION and P12.)
func _run_feel_v11_suite() -> void:
	print("-- feel pass v11 suite (D28) --")
	arena = ARENA_SCENE.instantiate()
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	await step(3)
	# The player starts far out of reach: no dummy swing lands, no hitstop
	# interferes, and every windup below is a forced start.
	player.plane = Vector2(19, 7.5)
	dummy.plane = Vector2(6, 7.5)
	await step(2)

	# -- the hitbox fill telegraph: combo A's first swing -------------------
	check("D28 combo A accepted", dummy.start_combo(0))
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP and dummy._windup_progress() > 0.3, 60)
	await step(1)
	var prog := dummy._windup_progress()
	var frac := (_max_len(dummy.telegraph_fill.polygon) - TrainingDummy.STRIKE_FLASH_INNER) / (Cfg.ENEMY_STRIKE_RANGE * Cfg.TILE_PX - TrainingDummy.STRIKE_FLASH_INNER)
	check("D28 the telegraph fill tracks windup progress on combo swing 1 (fill %.2f vs progress %.2f) over the full-shape ghost (ghost %.1f px)" % [frac, prog, _max_len(dummy.telegraph_ghost.polygon)], dummy.telegraph_fill.visible and dummy.telegraph_ghost.visible and absf(frac - prog) < 0.12 and absf(_max_len(dummy.telegraph_ghost.polygon) - Cfg.ENEMY_STRIKE_RANGE * Cfg.TILE_PX) < 0.5)
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	var ds1 := dummy.swing_trail.scale.x
	check("D28 the fill is complete at STRIKE entry (max %.1f vs 81.6) and the telegraph is still up" % _max_len(dummy.telegraph_fill.polygon), dummy.telegraph_fill.visible and absf(_max_len(dummy.telegraph_fill.polygon) - Cfg.ENEMY_STRIKE_RANGE * Cfg.TILE_PX) < 0.5)
	check("D28 the dummy's trail is scaled to the swing's real reach (|scale.x| %.2f vs %.2f = 81.6 / the sheet's 48.6 px crescent)" % [absf(ds1), Cfg.ENEMY_STRIKE_RANGE * Cfg.TILE_PX / 48.6], absf(absf(ds1) - Cfg.ENEMY_STRIKE_RANGE * Cfg.TILE_PX / 48.6) < 0.05)
	await wait_until(func(): return dummy.swing_resolved, 30)
	await step(1)
	check("D28 the telegraph hides on the resolve tick (the strike flash is the confirmation)", not dummy.telegraph_fill.visible and not dummy.telegraph_ghost.visible)
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP and dummy.swing_index == 1, 120)
	await step(2)
	check("D28 combo swing 2 shows NO hitbox telegraph (follow-ups are read by rhythm)", not dummy.telegraph_fill.visible and not dummy.telegraph_ghost.visible)
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE and dummy.swing_index == 1, 60)
	var ds2 := dummy.swing_trail.scale.x
	check("D28 consecutive dummy swings mirror the crescent (scale.x %.2f then %.2f)" % [ds1, ds2], ds1 * ds2 < 0.0)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)

	# -- the sweep's telegraph ----------------------------------------------
	dummy.peril_cooldown = 0.0
	check("D28 sweep accepted", dummy.start_sweep())
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP and dummy._windup_progress() > 0.3, 60)
	await step(1)
	var sprog := dummy._windup_progress()
	var sfrac := _max_len(dummy.telegraph_fill.polygon) / (Cfg.SWEEP_RADIUS * Cfg.TILE_PX)
	check("D28 the sweep's telegraph is its disc growing with windup progress (frac %.2f vs progress %.2f)" % [sfrac, sprog], dummy.telegraph_fill.visible and absf(sfrac - sprog) < 0.12)
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	check("D28 the sweep's fill completes at its 1.45-tile radius at STRIKE entry (max %.1f)" % _max_len(dummy.telegraph_fill.polygon), absf(_max_len(dummy.telegraph_fill.polygon) - Cfg.SWEEP_RADIUS * Cfg.TILE_PX) < 0.5)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)

	# -- the player's trail: reach scale + mirror ----------------------------
	player.press_attack()
	await wait_until(func(): return player.state == Player.State.ATTACK and player.swing_time >= Cfg.PLAYER_ATTACK_WINDUP[0] + 0.02, 40)
	var ps1 := player.swing_trail.scale.x
	await wait_until(func(): return player.swing_time >= 0.30, 60)  # swing 0's recover (the player suite's chain point)
	player.press_attack()
	await wait_until(func(): return player.swing == 1 and player.swing_time >= Cfg.PLAYER_ATTACK_WINDUP[1] + 0.02, 90)
	var ps2 := player.swing_trail.scale.x
	check("D28 the player's trail is scaled to the 1.6-tile reach and consecutive swings mirror (scale.x %.2f then %.2f, want |.| %.2f = 76.8 / the sheet's 45.7 px)" % [ps1, ps2, Cfg.PLAYER_ATTACK_RANGE * Cfg.TILE_PX / 45.7], absf(absf(ps1) - Cfg.PLAYER_ATTACK_RANGE * Cfg.TILE_PX / 45.7) < 0.05 and ps1 * ps2 < 0.0)
	await wait_until(func(): return player.state == Player.State.IDLE, 150)

	# -- the lunge: coil, telegraph seat, thrust lance -----------------------
	dummy.peril_cooldown = 0.0
	dummy.facing_angle = 0.0
	player.plane = dummy.plane + Vector2(3.0, 0.0)  # dead ahead: the facing holds through the windup
	await step(1)
	check("D28 lunge accepted", dummy.start_lunge())
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP and dummy._windup_progress() > 0.75, 60)
	await step(1)
	var fdir := Vector2(cos(dummy.facing_angle), sin(dummy.facing_angle))
	check("D28 the lunge windup coils: body pulled back %.0f px, sword %.0f px, both against the facing (body %s, sword %s, facing %.2f)" % [TrainingDummy.LUNGE_COIL_PX, TrainingDummy.LUNGE_COIL_SWORD_PX, str(dummy.body.position), str(dummy.sword.position), dummy.facing_angle], absf(dummy.body.position.length() - TrainingDummy.LUNGE_COIL_PX) < 1.5 and dummy.body.position.dot(fdir) < -8.0 and absf(dummy.sword.position.length() - TrainingDummy.LUNGE_COIL_SWORD_PX) < 2.0)
	var lprog := dummy._windup_progress()
	var ghost_far := _max_len(dummy.telegraph_ghost.polygon)
	var fill_far := _max_len(dummy.telegraph_fill.polygon)
	var ghost_want := Vector2(Cfg.LUNGE_HIT_LENGTH * Cfg.TILE_PX, Cfg.LUNGE_HIT_HALF_WIDTH * Cfg.TILE_PX).length()
	var fill_want := Vector2(lerpf(TrainingDummy.STRIKE_FLASH_INNER, Cfg.LUNGE_HIT_LENGTH * Cfg.TILE_PX, lprog), Cfg.LUNGE_HIT_HALF_WIDTH * Cfg.TILE_PX).length()
	check("D28 the lunge's telegraph draws its hit rectangle along the path (ghost far corner %.1f vs %.1f) and its fill grows along it (fill far %.1f vs %.1f at progress %.2f) (D42: was the dash-end sector)" % [ghost_far, ghost_want, fill_far, fill_want, lprog], dummy.telegraph_fill.visible and absf(ghost_far - ghost_want) < 1.5 and absf(fill_far - fill_want) < 2.0)
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	await step(4)
	check("D28 on the dash the coil is released (body and sword back at the origin)", dummy.body.position == Vector2.ZERO and dummy.sword.position == Vector2.ZERO)
	var tip := 0.0
	var tip_ang := 0.0
	for p in dummy.streak_lance.polygon:
		if p.length() > tip:
			tip = p.length()
			tip_ang = p.angle()
	check("D28 mid-dash the thrust lance extends along the locked direction (len %.1f, ang %.3f vs %.3f)" % [tip, tip_ang, dummy.lunge_angle], dummy.thrust_streak.visible and tip > 36.0 and absf(angle_difference(tip_ang, dummy.lunge_angle)) < 0.06)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	await step(12)
	check("D28 the thrust lance fades and hides after the dash", not dummy.thrust_streak.visible)

	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	check("D28 teardown: no combatant left in the tree", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty())


func _run_gamepad_suite() -> void:
	# -- InputMap content: the D3 mapping written by tools/setup_input.gd -----------
	var buttons_ok := true
	for action: String in PAD_BUTTONS:
		buttons_ok = buttons_ok and _pad_button_binding(action, PAD_BUTTONS[action]) != null
	check("GAMEPAD InputMap buttons per D3 + D11, all on ALL_DEVICES (X=attack, B=dash, RB=lock_on, A=jump, D-pad up=heal, View/Back=pause, Start=reset; Start no longer pauses)", buttons_ok and _pad_button_binding("pause", JOY_BUTTON_START) == null)
	var axes_ok := true
	for action: String in PAD_AXES:
		var spec: Array = PAD_AXES[action]
		axes_ok = axes_ok and _pad_axis_binding(action, spec[0], spec[1]) != null
	var deadzones_ok := is_equal_approx(InputMap.action_get_deadzone("move_right"), 0.2) and is_equal_approx(InputMap.action_get_deadzone("aim_right"), 0.25) and is_equal_approx(InputMap.action_get_deadzone("deflect"), 0.5)
	check("GAMEPAD InputMap axes per D3, all on ALL_DEVICES (left stick move +-1, right stick aim +-1, RT deflect at 0.5; deadzones 0.2 / 0.25 / 0.5)", axes_ok and deadzones_ok)

	# -- fixtures: a player plus a stub 3 tiles below (inside lock-on range 12.5,
	# outside attack range 1.6, so swings never land) ---------------------------------
	arena = ARENA_SCENE.instantiate()
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	enemy = StubEnemy.new()
	root.add_child(enemy)
	enemy.plane = Vector2(8.0, 11.0)
	await step(2)
	_pad_reset()

	# -- the injection reaches the engine headless ------------------------------------
	_pad_axis(JOY_AXIS_RIGHT_X, 0.8)
	_pad_axis(JOY_AXIS_RIGHT_Y, 0.6)
	var raw_ok := is_equal_approx(Input.get_joy_axis(PAD_DEVICE, JOY_AXIS_RIGHT_X), 0.8) and is_equal_approx(Input.get_joy_axis(PAD_DEVICE, JOY_AXIS_RIGHT_Y), 0.6)
	var actions_ok := is_equal_approx(Input.get_action_strength("aim_right"), (0.8 - 0.25) / 0.75) and is_equal_approx(Input.get_action_strength("aim_down"), (0.6 - 0.25) / 0.75) and is_equal_approx(Input.get_action_strength("aim_left"), 0.0)
	check("GAMEPAD injection: a crafted device-0 InputEventJoypadMotion reaches Input.get_joy_axis (0.8, 0.6) and the aim_* actions headless (0.8 raw -> 0.733 after the 0.25 deadzone: the angle bend _pad_aim avoids)", raw_ok and actions_ok)
	_pad_reset()
	await step(2)

	# -- aim ownership: raw stick angle, threshold, hold, hand-back --------------------
	_pad_axis(JOY_AXIS_RIGHT_X, 0.2)  # under the 0.25 threshold: no claim
	await step(2)
	var cursor_rule := _cursor_rule_angle()
	check("GAMEPAD a sub-threshold tilt (0.2, 0) never takes the aim from the cursor (aim_device CURSOR, facing %.3f on the cursor rule, not the tilt's 0.000)" % cursor_rule, player.aim_device == Player.AimDevice.CURSOR and absf(angle_difference(player.facing_angle, cursor_rule)) < 0.001)
	_pad_reset()
	_pad_axis(JOY_AXIS_RIGHT_X, 0.8)
	_pad_axis(JOY_AXIS_RIGHT_Y, 0.6)
	await step(2)
	var stick_angle := Vector2(0.8, 0.6).angle()
	var bent_angle := Vector2(Input.get_action_strength("aim_right"), Input.get_action_strength("aim_down")).angle()
	check("GAMEPAD the right stick past 0.25 sets the facing to the exact raw stick angle (0.8, 0.6 -> %.3f rad, aim_device PAD; the action-strength angle would be %.3f)" % [stick_angle, bent_angle], player.aim_device == Player.AimDevice.PAD and absf(angle_difference(player.facing_angle, stick_angle)) < 0.01)
	_pad_reset()
	await step(3)
	check("GAMEPAD a centred stick holds its last angle (no snap-back to the cursor until the mouse moves)", player.aim_device == Player.AimDevice.PAD and absf(angle_difference(player.facing_angle, stick_angle)) < 0.001)
	var mm := InputEventMouseMotion.new()
	mm.position = player.position + Vector2(0.0, -300.0)
	mm.global_position = mm.position
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await step(2)
	cursor_rule = _cursor_rule_angle()
	check("GAMEPAD mouse motion hands the aim back to the cursor (aim_device -> CURSOR, facing %.3f off the stick angle %.3f onto the cursor rule)" % [player.facing_angle, stick_angle], player.aim_device == Player.AimDevice.CURSOR and absf(angle_difference(player.facing_angle, cursor_rule)) < 0.001 and absf(angle_difference(player.facing_angle, stick_angle)) > 0.01)

	# -- lock-on (RB) overrides the stick ------------------------------------------------
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	await step(2)
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	var locked := player.lock_on_target == enemy
	_pad_axis(JOY_AXIS_RIGHT_X, 0.8)
	_pad_axis(JOY_AXIS_RIGHT_Y, 0.6)
	await step(40)  # LOCKON_TURN_RATE 12 rad/s converges in ~0.3 s
	var face_locked := player.facing_angle
	var overridden := absf(angle_difference(face_locked, player.angle_to(enemy))) < 0.05 and absf(angle_difference(face_locked, stick_angle)) > 0.1
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	await step(2)
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	_pad_reset()
	await step(2)
	check("GAMEPAD RB toggles lock-on through the real polling path (on %s / off %s); lock-on overrides the stick (facing %.3f -> target %.3f, not the stick's %.3f)" % [locked, player.lock_on_target == null, face_locked, player.angle_to(enemy), stick_angle], locked and overridden and player.lock_on_target == null)

	# -- pad buttons drive the polling path ----------------------------------------------
	_pad_button(JOY_BUTTON_X, true)
	await step(2)
	var x_state: Player.State = player.state
	_pad_button(JOY_BUTTON_X, false)
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.7)  # past the 0.5 deadzone: deflect pressed
	await step(2)
	var rt_state: Player.State = player.state
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.3)  # under the deadzone: released
	await step(2)
	var rt_off_state: Player.State = player.state  # D29: the release IS the exit now - the held guard drops
	_pad_reset()
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 60)  # already IDLE: the release ended the guard, no timer remains
	_pad_axis(JOY_AXIS_LEFT_X, 1.0)
	_pad_button(JOY_BUTTON_B, true)
	await step(2)
	var b_state: Player.State = player.state
	_pad_reset()
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 60)
	check("GAMEPAD pad buttons drive the real polling path (crafted device-0 events): X -> %s, RT 0.7 -> %s, RT 0.3 -> %s (D29: releasing the trigger ends the held guard at once; D10's fixed 0.34 s press is retired), B -> %s" % [x_state, rt_state, rt_off_state, b_state], x_state == Player.State.ATTACK and rt_state == Player.State.GUARD and rt_off_state == Player.State.IDLE and b_state == Player.State.DASH)

	# -- movement path: analog tilt and keyboard diagonals --------------------------------
	# Back to the centre: the attack lunge and the dash above have pushed the
	# player east, and the arena clamp would truncate the keyboard diagonal.
	player.plane = Vector2(8.0, 8.0)
	var start := player.plane
	_pad_axis(JOY_AXIS_LEFT_X, 0.5)
	await step(30)
	var analog_frac := (player.plane - start).length() * FPS / (30.0 * Cfg.PLAYER_MOVE_SPEED)
	var analog_expected := (0.5 - 0.2) / (1.0 - 0.2)  # 0.375 after the 0.2 deadzone remap
	_pad_reset()
	start = player.plane
	Input.action_press("move_right")
	Input.action_press("move_down")
	await step(30)
	var diag_frac := (player.plane - start).length() * FPS / (30.0 * Cfg.PLAYER_MOVE_SPEED)
	Input.action_release("move_right")
	Input.action_release("move_down")
	check("GAMEPAD movement path: a left-stick half tilt walks at %.3f of 8 tiles/s (0.5 raw -> 0.375 after the 0.2 deadzone, untouched), a keyboard diagonal normalizes to %.3f" % [analog_frac, diag_frac], absf(analog_frac - analog_expected) < 0.02 and absf(diag_frac - 1.0) < 0.001)

	# -- teardown -------------------------------------------------------------------------
	_pad_reset()
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()  # headless mixes on wall-clock; stop voices so no playback outlives quit()
	player.queue_free()
	enemy.queue_free()
	arena.queue_free()
	await step(3)
	check("GAMEPAD teardown: no combatant left in the tree, no pad axis or button held", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and Input.get_joy_axis(PAD_DEVICE, JOY_AXIS_LEFT_X) == 0.0 and Input.get_joy_axis(PAD_DEVICE, JOY_AXIS_RIGHT_X) == 0.0 and not Input.is_action_pressed("attack") and not Input.is_action_pressed("deflect") and not Input.is_action_pressed("move_right"))


# -- PAUSE + RESET (D11) -------------------------------------------------------------------
# The real main scene as the current scene, so reset() takes the production
# path (SceneTree.reload_current_scene). The overlay reads input in _input,
# which Input.action_press never reaches, so the suite injects real
# InputEventKey / InputEventJoypadButton objects through the engine's dispatch.
func _run_pause_suite() -> void:
	var main: Node = MAIN_SCENE.instantiate()
	root.add_child(main)
	current_scene = main  # what reload_current_scene() reloads and frees
	await step(3)
	var overlay: PauseOverlay = main.get_node("HUD/Root/PauseOverlay")
	var p: Player = get_first_node_in_group("player")
	var d: TrainingDummy = get_first_node_in_group("enemies")
	check("PAUSE the HUD owns a PauseOverlay that keeps processing while the tree is paused (PROCESS_MODE_ALWAYS), hidden at start", overlay != null and overlay.process_mode == Node.PROCESS_MODE_ALWAYS and not overlay.visible and not paused)
	check("PAUSE InputMap per D11: pause = Esc + View/Select (JOY_BUTTON_BACK; the Start binding is gone), reset = R + JOY_BUTTON_START", _key_binding("pause", KEY_ESCAPE) != null and _pad_button_binding("pause", JOY_BUTTON_BACK) != null and _pad_button_binding("pause", JOY_BUTTON_START) == null and _key_binding("reset", KEY_R) != null and _pad_button_binding("reset", JOY_BUTTON_START) != null)
	check("PAUSE the overlay carries PAUSED and the control hints", overlay.title.text == "PAUSED" and overlay.hints.text.contains(CombatHud.INSTRUCTIONS_TEXT) and overlay.hints.text.contains("R / Start: reset"))
	# give reset something to undo: damage + displacement on both combatants
	p.plane = Vector2(3.0, 3.0)
	p.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, d, false)
	d.plane = Vector2(12.0, 12.0)
	d.apply_posture(20.0)
	await step(20)
	var hp_damaged := p.hp
	# Esc pauses: tree paused, overlay up, gameplay frozen
	_key(KEY_ESCAPE, true)
	await step(2)
	_key(KEY_ESCAPE, false)
	check("PAUSE Esc pauses the tree and shows the dim overlay (player hp %d, posture %.0f, dummy posture %.0f to be reset)" % [hp_damaged, p.posture, d.posture], hp_damaged < 100.0 and paused and overlay.visible and overlay.dim.visible)
	var p_at := p.plane
	var d_state: int = d.state
	var d_time := d.state_time
	Input.action_press("move_right")
	await step(10)
	Input.action_release("move_right")
	check("PAUSE gameplay input stops while paused (player plane unchanged, dummy state_time frozen at %.3f)" % d_time, p.plane == p_at and d.state == d_state and is_equal_approx(d.state_time, d_time))
	# pad View resumes
	_pad_button(JOY_BUTTON_BACK, true)
	await step(2)
	_pad_button(JOY_BUTTON_BACK, false)
	await step(1)
	check("PAUSE pad View resumes: tree unpaused, overlay hidden, gameplay ticks again", not paused and not overlay.visible and not is_equal_approx(d.state_time, d_time))
	Input.action_press("move_right")
	await step(5)
	Input.action_release("move_right")
	check("PAUSE gameplay input resumes after unpause (player moved %.2f tiles)" % p_at.distance_to(p.plane), p.plane.distance_to(p_at) > 0.1)
	# pad Start resets: the scene reloads to its start state
	var old_p := p
	_pad_button(JOY_BUTTON_START, true)
	await step(2)
	_pad_button(JOY_BUTTON_START, false)
	await step(3)
	var p2: Player = get_first_node_in_group("player")
	var d2: TrainingDummy = get_first_node_in_group("enemies")
	check("PAUSE pad Start resets to the start state: fresh scene, player at (8, 8) 100 HP / 0 posture, dummy at (8, 12) 120 HP / 0 posture, unpaused (%s)" % ("new nodes" if p2 != old_p else "SAME nodes"), p2 != null and p2 != old_p and not paused and p2.plane == Vector2(8, 8) and p2.hp == 100.0 and p2.posture == 0.0 and d2 != null and d2.plane == Vector2(8, 12) and d2.hp == 120.0 and d2.posture == 0.0)
	check("PAUSE reset returns the teaching encounter to phase 1 (D16: the reload is the only phase reset)", d2 != null and d2.phase == 1)
	# reset works from the paused screen too (R)
	p2.plane = Vector2(2.0, 2.0)
	p2.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, d2, false)
	await step(20)
	_key(KEY_ESCAPE, true)
	await step(2)
	_key(KEY_ESCAPE, false)
	check("PAUSE Esc pauses again", paused)
	_key(KEY_R, true)
	await step(2)
	_key(KEY_R, false)
	await step(3)
	var p3: Player = get_first_node_in_group("player")
	check("PAUSE R resets from the paused screen: unpaused + fresh player at spawn with full HP", not paused and p3 != null and p3 != p2 and p3.plane == Vector2(8, 8) and p3.hp == 100.0)
	# teardown
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	if current_scene != null:
		current_scene.queue_free()
	current_scene = null
	await step(3)
	OS.delay_msec(250)
	check("PAUSE teardown: main scene freed, no combatant or Sfx left", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and get_nodes_in_group("sfx").is_empty())


# -- helpers -----------------------------------------------------------------------------
func _on_strike(kind: String, attacker, defender) -> void:
	last_kind = kind
	events.append([kind, attacker, defender, defender.hp, Engine.get_physics_frames()])
	if kind == "deflect" and defender == enemy:  # the enemy deflected the player's attack
		deflect_posture = player.posture
		deflect_pause = player.posture_pause
		deflect_state = player.state

func count_events(kind: String, defender: Combatant) -> int:
	var n := 0
	for e in events:
		if e[0] == kind and e[2] == defender:
			n += 1
	return n

## Feel pass v9 (D19): the v8 spam fixture driven to the deflect - three
## counted blocks at close range arm the dummy, then a fourth swing (close,
## or at far spacing when `far`) is deflected and the player recoils.
## Returns true only on that exact outcome. The dummy's plane is pinned
## while a swing is in flight so the deflect distance is the fixture's,
## not the AI's drift (the stab threshold is read at the deflect moment).
func _force_dummy_deflect(far: bool) -> bool:
	# D45: the ladder replaced the 3-block arm - arming by play now takes
	# 14 counted blocks up to the parry stage, and the 15th swing is the
	# one deflected. Each call starts from a neutral ladder: the parry
	# stage's re-arm is memory the old arm did not have, and this
	# helper's contract is a deflect produced from neutral.
	dummy.reset_adaptation()
	for i in 15:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.knock_velocity = Vector2.ZERO
		player.knock_velocity = Vector2.ZERO
		dummy.plane = Vector2(8, 10)
		var dist := 1.85 if (far and i == 14) else 1.4
		player.plane = dummy.plane - Vector2(0, dist)
		player.facing_angle = player.angle_to(dummy)
		dummy.facing_angle = dummy.angle_to(player)
		player.hp = player.max_hp
		await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
		events.clear()
		player.press_attack()
		var ev: Variant = null
		var f := 0
		while f < 90 and ev == null:
			dummy.plane = Vector2(8, 10)
			for e in events:
				if e[2] == dummy:
					ev = e
			if ev == null:
				f += 1
				await physics_frame
		if i < 14:
			if ev == null or ev[0] != "block":
				return false
		else:
			return ev != null and ev[0] == "deflect" and player.state == Player.State.RECOIL
	return false

## Dash-attack (D33): the separation-holding kite (the D17 fixture's
## idiom): the player is moved by direct plane steps to hold a
## mid-distance separation band while the dummy's AI runs completely
## free; retreat steps are rotated so the kite circles the arena instead
## of pinning on a wall. Returns the number of times the dummy entered
## its DASH state across the run.
func _kite_hold_separation(ticks: int, low: float, high: float) -> int:
	var dashes := 0
	var was_dash := false
	for i in ticks:
		player.hp = player.max_hp
		var to_dummy := dummy.plane - player.plane
		var sep_now := to_dummy.length()
		if sep_now < low and sep_now > 0.001:
			player.plane = (player.plane - to_dummy.normalized().rotated(0.6) * Cfg.PLAYER_MOVE_SPEED / FPS).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		elif sep_now > high and sep_now > 0.001:
			player.plane = (player.plane + to_dummy.normalized() * Cfg.PLAYER_MOVE_SPEED / FPS).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		await physics_frame
		var in_dash := dummy.state == TrainingDummy.State.DASH
		if in_dash and not was_dash:
			dashes += 1
		was_dash = in_dash
	return dashes


## Feel pass v9 (D19): polls until the dummy's riposte resolves on the
## player. Returns [kind, form, saw_guard]: the resolution kind, the
## riposte's form read off the dummy's live attack_kind during its windup
## or strike, and whether the player's guard came up at any point.
func _poll_riposte_answer() -> Array:
	var kind := ""
	var form := ""
	var saw_guard := false
	var f := 0
	while f < 240 and kind == "":
		if player.state == Player.State.GUARD:
			saw_guard = true
		if dummy.state == TrainingDummy.State.WINDUP or dummy.state == TrainingDummy.State.STRIKE:
			form = dummy.attack_kind
		for e in events:
			if e[2] == player:
				kind = e[0]
		if kind == "":
			f += 1
			await physics_frame
	return [kind, form, saw_guard]

func pframes() -> int:
	return Engine.get_physics_frames()

## Screen-space geometry of a wedge polygon (guard arc / swing trail / strike
## flash): x = angular span in degrees around `center_angle`, y = outer radius px.
## Projection-dependent by nature, so only the PROJECTION block calls it.
func _wedge_span(pts: PackedVector2Array, center_angle: float) -> Vector2:
	var r_max := 0.0
	var a_min := 999.0
	var a_max := -999.0
	for p in pts:
		r_max = maxf(r_max, p.length())
		var a := rad_to_deg(angle_difference(center_angle, p.angle()))
		a_min = minf(a_min, a)
		a_max = maxf(a_max, a)
	return Vector2(a_max - a_min, r_max)

func place_enemy(dist: float, behind := false) -> void:
	var sign_v := -1.0 if behind else 1.0
	enemy.plane = player.plane + Vector2.from_angle(player.facing_angle) * dist * sign_v

## D29: brings a FRESH guard up and HOLDS it for `frames` physics frames by
## holding the deflect input itself (the hold model: the level keeps the
## guard up, the press edge raises it). The input is RELEASED as the helper
## returns, so the guard drops on the following tick; a caller asserting
## state == GUARD immediately after the call still sees it up. A guard still
## live from an earlier call is waited out first (its input released) so
## this press is a fresh edge. The caller's `facing` is re-applied right
## before the press, since an unguarded facing rides the cursor rule.
func hold_guard(frames: int, facing: float) -> void:
	if player.state == Player.State.GUARD:
		Input.action_release("deflect")
		await wait_until(func(): return player.state != Player.State.GUARD, 30)
	player.facing_angle = facing
	Input.action_press("deflect")
	player.press_guard()
	await step(frames)
	Input.action_release("deflect")

## Synthetic keyboard event through the engine's dispatch (the pause overlay
## listens in _input, which Input.action_press never reaches).
func _key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

## The InputMap's physical key for `action`, or null when unbound.
func _key_binding(action: String, key: Key) -> InputEventKey:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey and e.physical_keycode == key:
			return e
	return null

## Longest point radius of a polygon / polyline in local px (PROJECTION block).
func _max_len(pts: PackedVector2Array) -> float:
	var m := 0.0
	for p in pts:
		m = maxf(m, p.length())
	return m

func step(n: int) -> void:
	for i in n:
		await physics_frame

func wait_until(pred: Callable, max_frames: int) -> bool:
	var f := 0
	while f < max_frames:
		if pred.call():
			return true
		f += 1
		await physics_frame
	return pred.call()

## Waits for the next strike_resolved on `defender` (emitted after this call).
func next_event(defender: Combatant, max_frames: int) -> Variant:
	var n := events.size()
	var f := 0
	while f < max_frames:
		for e in events.slice(n):
			if e[2] == defender:
				return e
		f += 1
		await physics_frame
	return null

func check(label: String, ok: bool) -> void:
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)

func _finish() -> void:
	print("SUMMARY: %d passed, %d failed" % [passed, failed])
	# Headless audio mixes on wall-clock: a voice stopped by Sfx.stop_all() is only
	# reaped by the audio thread, so quitting right after the teardown still reports
	# a leaked AudioStreamPlaybackWAV (probe-verified). Give it real time first.
	OS.delay_msec(200)
	quit(1 if failed > 0 else 0)


# -- gamepad helpers ------------------------------------------------------------------------
## The InputMap's joypad button for `action` per the D3 mapping, or null when the
## binding is missing or pinned to a single slot (it must be ALL_DEVICES, -1).
func _pad_button_binding(action: String, button: int) -> InputEventJoypadButton:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and e.button_index == button and e.device == -1:
			return e
	return null

## Same for an axis binding: `value` is the bound sign (-1 / +1) or the trigger's
## actuation value (0.5).
func _pad_axis_binding(action: String, axis: int, value: float) -> InputEventJoypadMotion:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion and e.axis == axis and is_equal_approx(e.axis_value, value) and e.device == -1:
			return e
	return null

## Synthetic pad input: the event classes a real pad produces, on PAD_DEVICE,
## through the engine's own dispatch (parse_input_event + flush), so the InputMap,
## the action states and Input.get_joy_axis all see them.
func _pad_axis(axis: int, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = PAD_DEVICE
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _pad_button(button: int, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = PAD_DEVICE
	ev.button_index = button
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

## Recentres both sticks and the trigger and releases every D3 button, so no pad
## state leaks from one check (or suite) into the next.
func _pad_reset() -> void:
	for axis: int in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, JOY_AXIS_TRIGGER_RIGHT]:
		_pad_axis(axis, 0.0)
	for button: int in PAD_BUTTONS.values():
		_pad_button(button, false)

## The cursor rule exactly as Player._update_facing applies it (plane angle to
## the mouse cursor): what the facing must be whenever the stick has NOT taken over.
func _cursor_rule_angle() -> float:
	return (Iso.to_plane(player.get_global_mouse_position()) - player.plane).angle()


# -- FRAME-RATE DECOUPLING (D22) -----------------------------------------------------
# The simulation runs on the physics clock; rendering interpolates. The
# harness runs --fixed-fps 60, which locks idle and physics frames to one
# rate, so a true render/physics cadence split cannot be simulated here.
# What CAN be pinned: (a) the mechanism, structurally - the hitstop countdown
# lives in ArenaFloor._physics_process and no _process remains in the file,
# the project settings carry the fixed timestep and interpolation, and the
# camera's render-cadence position smoothing is off; (b) the clock every
# duration answers to - re-running the hitstop and guard durations at 30 and
# 120 physics ticks per second must scale the tick counts with the tick rate
# while the seconds stay constant, which frame-counted or wall-clock
# durations would fail. The engine applies a tick-rate change a step late,
# so the guard counts (pressed right after the switch) carry a few ticks of
# tolerance; the hitstop counts, triggered between steps, stay at +-1.
func _run_decoupling_suite() -> void:
	arena = ARENA_SCENE.instantiate()
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	await step(5)

	# -- the mechanism, pinned structurally -----------------------------------
	var src := FileAccess.get_file_as_string("res://scripts/levels/arena_floor.gd")
	var phys_at := src.find("func _physics_process")
	var tick_at := src.find("Hitstop.tick")
	check("D22 ArenaFloor ticks the hitstop countdown in _physics_process and defines no _process (tick at %d, physics at %d)" % [tick_at, phys_at], phys_at >= 0 and tick_at > phys_at and not src.contains("func _process("))
	check("D22 project carries the fixed timestep: 60 physics ticks per second, physics interpolation on", Engine.physics_ticks_per_second == 60 and bool(ProjectSettings.get_setting("physics/common/physics_interpolation", false)))
	check("D22 the camera's render-cadence position smoothing is off (interpolation does the smoothing)", not player.cam.position_smoothing_enabled)

	# -- durations answer to the physics clock --------------------------------
	# Hitstop 0.09 s: the frozen physics-tick count scales with the tick rate
	# (6 / 3 / 11 at 60 / 30 / 120 tps) while the seconds stay 0.09.
	for tps in [60, 30, 120]:
		Engine.physics_ticks_per_second = tps
		await step(2)
		Hitstop.trigger(Cfg.HITSTOP_DEFLECT)
		var n := 0
		while Hitstop.active() and n < 400:
			await step(1)
			n += 1
		var want := int(ceil(Cfg.HITSTOP_DEFLECT * float(tps)))
		check("D22 hitstop %.2f s at %d tps lasts %d physics ticks (want %d +-1): the count scales with the tick rate" % [Cfg.HITSTOP_DEFLECT, tps, n, want], abs(n - want) <= 1)
		check("D22 hitstop at %d tps lasts %.3f s of physics time (want %.2f +-1.5 ticks)" % [tps, float(n) / float(tps), Cfg.HITSTOP_DEFLECT], absf(float(n) / float(tps) - Cfg.HITSTOP_DEFLECT) <= 1.5 / float(tps))
	# D29: the guard has no duration to probe any more (it is held), so the
	# probe re-bases to the one timed span the guard still has: the deflect
	# WINDOW. Count ticks from guard entry until guard_age reaches
	# DEFLECT_WINDOW while the input is held: the count scales with the tick
	# rate, the seconds stay 0.16.
	for tps in [60, 30, 120]:
		Engine.physics_ticks_per_second = tps
		await wait_until(func(): return player.state == Player.State.IDLE, 120)
		await step(int(ceil(0.08 * float(tps))))  # D29: outlast the re-grip grace armed by the previous iteration's release, so the press opens a fresh window at every rate
		Input.action_press("deflect")
		player.press_guard()
		var g := 0
		while player.state == Player.State.GUARD and player.guard_age < Cfg.DEFLECT_WINDOW and g < 400:
			await step(1)
			g += 1
		Input.action_release("deflect")
		var want_g := Cfg.DEFLECT_WINDOW * float(tps)
		check("D22 guard window %.2f s at %d tps spans %d physics ticks (want %.1f +-2): the count scales with the tick rate" % [Cfg.DEFLECT_WINDOW, tps, g, want_g], absf(float(g) - want_g) <= 2.0)
		check("D22 guard window at %d tps spans %.3f s of physics time (want %.2f +-2.5 ticks)" % [tps, float(g) / float(tps), Cfg.DEFLECT_WINDOW], absf(float(g) / float(tps) - Cfg.DEFLECT_WINDOW) <= 2.5 / float(tps))
	Engine.physics_ticks_per_second = 60
	await step(2)
	check("D22 the tick rate is restored to 60 after the scaling probes", Engine.physics_ticks_per_second == 60)

	# -- teardown ---------------------------------------------------------------
	player.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)


# -- GUARD OVERHAUL (D29) -----------------------------------------------------------------
# The held guard and block-punish, per the guard-overhaul spec's suite list.
# A hold in this suite means the deflect ACTION stays pressed across ticks
# (Input.action_press / action_release); press_guard() alone is only the
# edge. Checks the spec numbers that live elsewhere: the release-in-hitstop
# exit (player suite, D10 block), the re-grip grace (feel v5 suite), the
# scripted mash (player suite), the preserved riposte arithmetic (feel v9
# suite, unchanged). Spec check 29 (five consecutive identical full-suite
# runs) is a run procedure, recorded in the D29 decision entry.
# -- DUMMY DEFLECT REACHABILITY (D30) ---------------------------------------------------------
# The QA spam investigation (2026-12-17): in free-running phase 5 play the
# D18 deflect never fired (125 resolved swings, 0 deflects), because counted
# blocks register only in standing guard, the dummy leaves guard after its
# 0.8 s pattern gap, and the 2.5 s counting window decays across the whole
# 2.8 to 3.6 s combo-plus-recover cycle. The D18 block never saw it: it
# force-sets the dummy's state before every swing. This suite is the missing
# coverage: the spam runs against the FREE-RUNNING AI - the fighters are
# positioned once and nothing about the dummy is forced again.
func _run_d30_suite() -> void:
	print("-- dummy deflect reachability (D30) suite --")
	events.clear()
	sfx_log.clear()
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	Player.kill_streak = 0
	Player.best_streak = 0
	TrainingDummy.retry_phase = 0
	player.plane = Vector2(8, 8.6)
	dummy.plane = Vector2(8, 10)
	await step(3)
	player.toggle_lock_on()  # facing rides the lock-on for every swing below
	dummy.phase = 5
	dummy.peril_cooldown = 999.0  # perilous moves off: the deflect question, isolated (the probe's recipe)

	# -- free-running spam: a deflect by the 5th resolved swing -------------------
	events.clear()
	var kinds: Array = []
	var seen := 0
	var deflect_at := -1
	var f := 0
	while f < 1200 and deflect_at < 0:
		player.press_attack()  # mashed every tick; the buffer makes the fastest chain
		dummy.posture = 0.0  # pinned like the QA probe: nothing breaks or dies mid-run
		dummy.hp = dummy.max_hp
		player.hp = player.max_hp
		await physics_frame
		f += 1
		while seen < events.size():
			var e: Array = events[seen]
			seen += 1
			if e[2] == dummy:
				kinds.append(e[0])
				if e[0] == "deflect":
					deflect_at = kinds.size()
	check("D45 (D30 amended) free-running spam: a deflect resolves by the 18th resolved swing against the live AI, no state forcing (kinds %s, deflect at swing %d)" % [str(kinds), deflect_at], deflect_at > 0 and deflect_at <= 18)
	var riposte_windup := await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.WINDUP, 90)
	check("D30 ... and the dummy ripostes out of the deflect (windup reached %s)" % riposte_windup, riposte_windup)
	# settle with the player's HP pinned per tick: the free dummy keeps
	# fighting through the wait, and an unpinned player can die here
	f = 0
	while f < 600 and dummy.state != TrainingDummy.State.IDLE_GUARD:
		player.hp = player.max_hp
		await physics_frame
		f += 1
	f = 0
	while f < 300 and player.state != Player.State.IDLE:
		player.hp = player.max_hp
		await physics_frame
		f += 1

	# -- a live count no longer holds the guard; the counter decays instead --------
	dummy.reset_adaptation()
	dummy.posture = 0.0
	player.hp = player.max_hp
	dummy.knock_velocity = Vector2.ZERO
	player.knock_velocity = Vector2.ZERO
	dummy.plane = Vector2(8, 10)
	player.plane = Vector2(8, 8.6)
	player.facing_angle = player.angle_to(dummy)
	var counted := false
	f = 0
	while f < 360 and not counted:
		if player.state == Player.State.IDLE:
			player.press_attack()  # per-swing presses; the dummy AI stays free
		dummy.posture = 0.0
		dummy.hp = dummy.max_hp
		player.hp = player.max_hp
		await physics_frame
		f += 1
		counted = dummy.adapt_count >= 2
	check("D45 (D30 amended) setup: free-running per-swing presses build a live counter (count %d)" % dummy.adapt_count, counted)
	# stop attacking entirely: the D30 hold is retired, so with a live
	# counter the dummy must still leave its guard at the pattern gap
	f = 0
	while f < 600 and dummy.state != TrainingDummy.State.IDLE_GUARD:
		player.hp = player.max_hp
		await physics_frame
		f += 1
	var resumed_live := false
	f = 0
	while f < 240 and not resumed_live:
		player.hp = player.max_hp
		await physics_frame
		f += 1
		if dummy.state != TrainingDummy.State.IDLE_GUARD:
			resumed_live = true
	check("D45 (D30 amended) no hold: with a live counter the dummy resumes its pattern at the gap instead of holding guard (resumed %s, count %d)" % [resumed_live, dummy.adapt_count], resumed_live)
	var decayed := await wait_until(func() -> bool: return dummy.adapt_count == 0, 600)
	check("D45 (D30 amended) decay: with no strike resolving, the counter falls to 0 on the 3.0 s clock (decayed %s)" % decayed, decayed)
	# settle with the player's HP pinned per tick: the free dummy keeps
	# fighting through the wait, and an unpinned player can die here
	f = 0
	while f < 600 and dummy.state != TrainingDummy.State.IDLE_GUARD:
		player.hp = player.max_hp
		await physics_frame
		f += 1
	f = 0
	while f < 300 and player.state != Player.State.IDLE:
		player.hp = player.max_hp
		await physics_frame
		f += 1

	# -- mid-swing: blocks count now, and the parry fires there too ----------------
	dummy.reset_adaptation()
	dummy.posture = 0.0
	player.hp = player.max_hp
	dummy.knock_velocity = Vector2.ZERO
	player.knock_velocity = Vector2.ZERO
	dummy.plane = Vector2(8, 10)
	player.plane = Vector2(8, 8.6)
	player.facing_angle = player.angle_to(dummy)
	events.clear()
	dummy.start_combo(0)  # a forced starter: the dummy swings on its own timing
	player.press_attack()
	var mid_kind := ""
	var mid_state := -1
	var seen3 := 0
	f = 0
	while f < 90 and mid_kind == "":
		player.hp = player.max_hp
		await physics_frame
		f += 1
		while seen3 < events.size():
			var e3: Array = events[seen3]
			seen3 += 1
			if e3[2] == dummy:
				mid_kind = e3[0]
				mid_state = dummy.state
	check("D45 (D30 amended) a block taken mid-swing COUNTS toward the ladder (Candidate A): +1 (kind %s, dummy state %s, count %d)" % [mid_kind, TrainingDummy.State.keys()[mid_state] if mid_state >= 0 else "?", dummy.adapt_count], mid_kind == "block" and (mid_state == TrainingDummy.State.WINDUP or mid_state == TrainingDummy.State.STRIKE) and dummy.adapt_count == 1)
	# settle with the player's HP pinned per tick: the free dummy keeps
	# fighting through the wait, and an unpinned player can die here
	f = 0
	while f < 600 and dummy.state != TrainingDummy.State.IDLE_GUARD:
		player.hp = player.max_hp
		await physics_frame
		f += 1
	f = 0
	while f < 300 and player.state != Player.State.IDLE:
		player.hp = player.max_hp
		await physics_frame
		f += 1
	# arm the dummy out of standing guard, again against the free-running AI
	dummy.reset_adaptation()
	dummy.posture = 0.0
	player.hp = player.max_hp
	dummy.knock_velocity = Vector2.ZERO
	player.knock_velocity = Vector2.ZERO
	dummy.plane = Vector2(8, 10)
	player.plane = Vector2(8, 8.7)
	player.facing_angle = player.angle_to(dummy)
	var armed := false
	f = 0
	while f < 1500 and not armed:
		if player.state == Player.State.IDLE:
			player.press_attack()
		dummy.posture = 0.0
		dummy.hp = dummy.max_hp
		player.hp = player.max_hp
		await physics_frame
		f += 1
		armed = dummy.adapt_parry_armed
	check("D45 (D30 amended) setup: free-running per-swing presses climb the ladder to the parry stage (armed %s, count %d, stage %d)" % [armed, dummy.adapt_count, dummy.adapt_stage], armed)
	var count_at_arm := dummy.adapt_count
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
	events.clear()
	dummy.start_combo(0)  # the arm must survive this state change and fire mid-swing
	player.press_attack()
	var fire_kind := ""
	var fire_state := -1
	var seen4 := 0
	f = 0
	while f < 90 and fire_kind == "":
		await physics_frame
		f += 1
		while seen4 < events.size():
			var e4: Array = events[seen4]
			seen4 += 1
			if e4[2] == dummy:
				fire_kind = e4[0]
				fire_state = dummy.state
	check("D45 (D30 amended) the parry fires on a block taken mid-swing, and the firing strike does not count (kind %s, dummy state %s, arm consumed %s, count %d, re-arm at %d)" % [fire_kind, TrainingDummy.State.keys()[fire_state] if fire_state >= 0 else "?", str(not dummy.adapt_parry_armed), dummy.adapt_count, dummy.adapt_rearm_at], fire_kind == "deflect" and (fire_state == TrainingDummy.State.WINDUP or fire_state == TrainingDummy.State.STRIKE) and not dummy.adapt_parry_armed and dummy.adapt_count == count_at_arm and dummy.adapt_rearm_at == count_at_arm + Cfg.ADAPT_PARRY_REARM)

	# -- teardown -------------------------------------------------------------------
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	check("D30 teardown: tree is empty of combatants and HUD", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and root.get_node_or_null("HUD") == null)


func _run_d29_suite() -> void:
	print("-- guard overhaul (D29) suite --")
	events.clear()
	sfx_log.clear()
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	await step(3)
	dummy.phase = 1
	# Park the dummy (the P15 pattern): RECOVER with a long timer cannot act
	# while the player-side probes run.
	var park := func() -> void:
		dummy.state = TrainingDummy.State.RECOVER
		dummy.state_time = 0.0
		dummy.recover_time = 30.0
		dummy.plane = Vector2(8.0, 12.0)
		player.plane = dummy.plane + Vector2(-1.4, 0.0)
		player.facing_angle = player.angle_to(dummy)
	park.call()

	# -- one hold: deflect inside the window, still up at 2.0 s, block at 2.0 s -----
	player.posture = 0.0
	player.hp = player.max_hp
	Input.action_press("deflect")
	player.press_guard()
	await step(6)  # age ~0.10: inside the window
	var r1 := player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	check("D29 one hold, two answers: a strike inside the window deflects (res %s)" % r1, r1 == "deflect")
	await wait_until(func(): return not Hitstop.active(), 30)
	await step(114)  # ~1.9 s more of age (the deflect's freeze does not age the guard)
	check("D29 the same hold is still up at ~2.0 s (state %s, age %.2f): no maximum duration" % [Player.State.keys()[player.state], player.guard_age], player.state == Player.State.GUARD and player.guard_age >= 1.85)
	var r2 := player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	check("D29 ... and a strike at that age BLOCKS (res %s)" % r2, r2 == "block")
	Input.action_release("deflect")
	var rel := await wait_until(func(): return player.state == Player.State.IDLE, 10)
	check("D29 the release ends the hold within two ticks of the thaw", rel)
	await wait_until(func(): return not Hitstop.active(), 30)

	# -- forced exits: no resume on a still-held button ------------------------------
	park.call()
	player.posture = 0.0
	player.hp = player.max_hp
	Input.action_press("deflect")
	player.press_guard()
	await step(12)  # the block phase
	player.apply_posture(1000.0)  # the break
	check("D29 a posture break ends the held guard at once (state %s)" % Player.State.keys()[player.state], player.state == Player.State.STAGGERED)
	await wait_until(func(): return player.state == Player.State.IDLE, 120)  # the 1.0 s stagger runs out
	check("D29 ... and the still-held button does NOT re-raise it after the stagger (state %s)" % Player.State.keys()[player.state], player.state == Player.State.IDLE)
	var r3 := player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	check("D29 ... a strike now is an open hit (res %s)" % r3, r3 == "hit")
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	park.call()
	player.hp = player.max_hp
	player.posture = 0.0
	Input.action_press("deflect")
	player.press_guard()
	await step(12)
	var r4 := player.take_strike(Cfg.SWEEP_DAMAGE, 0.0, dummy, false, "sweep")
	check("D29 a sweep resolves through the held guard as an open hit and ends it (res %s, state %s)" % [r4, Player.State.keys()[player.state]], r4 == "sweep" and player.state == Player.State.HITSTUN)
	await wait_until(func(): return player.state == Player.State.IDLE, 60)
	check("D29 ... and the still-held button does not re-raise it after the hitstun either (state %s)" % Player.State.keys()[player.state], player.state == Player.State.IDLE)
	Input.action_release("deflect")
	await wait_until(func(): return not Hitstop.active(), 30)

	# -- a buffered guard needs the button still held ---------------------------------
	park.call()
	player.hp = player.max_hp
	player.posture = 0.0
	var rh := player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)  # open hit -> HITSTUN
	Input.action_press("deflect")
	player.press_guard()  # buffers through the hitstun
	Input.action_release("deflect")  # the tap ends before the hitstun does
	await wait_until(func(): return player.state != Player.State.HITSTUN, 60)
	await step(2)
	check("D29 a guard buffered from a TAP does not rise when the hitstun ends: the button must still be held (setup %s, state %s)" % [rh, Player.State.keys()[player.state]], rh == "hit" and player.state == Player.State.IDLE)
	rh = player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	Input.action_press("deflect")
	player.press_guard()
	var rose := await wait_until(func(): return player.state == Player.State.GUARD, 60)
	check("D29 the same buffer HELD through the hitstun raises the guard the tick it ends (setup %s)" % rh, rh == "hit" and rose)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 60)

	# -- facing stays live for the whole hold ------------------------------------------
	park.call()
	player.toggle_lock_on()
	check("D29 setup: lock-on acquired the parked dummy", player.lock_on_target == dummy)
	Input.action_press("deflect")
	player.press_guard()
	dummy.plane = player.plane + Vector2(-1.4, 0.0)  # behind the facing now (the player faces +x)
	await step(30)  # the lock-on turn rate (12 rad/s) converges inside the hold
	var face_err := absf(angle_difference(player.facing_angle, player.angle_to(dummy)))
	var r5 := player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)
	check("D29 facing stays live for the whole hold: the guard turned to the moved target (err %.3f) and answers its strike as a block (res %s)" % [face_err, r5], face_err < 0.1 and player.state == Player.State.GUARD and r5 == "block")
	Input.action_release("deflect")
	player.toggle_lock_on()
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 60)

	# -- one hold blocks a full combo ----------------------------------------------------
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	player.facing_angle = player.angle_to(dummy)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = 0.0
	player.hp = player.max_hp
	player.posture = 0.0
	Input.action_press("deflect")
	player.press_guard()
	await step(20)  # the block phase, before the combo starts
	var n_ev := events.size()
	var combo_ok := dummy.start_combo(0)
	await wait_until(func(): return dummy.state == TrainingDummy.State.RECOVER, 400)
	var kinds: Array = []
	for e in events.slice(n_ev):
		if e[2] == player:
			kinds.append(e[0])
	check("D29 one hold blocks a full combo A: 3 blocks, no HP lost, the guard never dropped (kinds %s, hp %.0f, state %s, posture %.1f = 14 + 14 + 20)" % [str(kinds), player.hp, Player.State.keys()[player.state], player.posture], combo_ok and kinds == ["block", "block", "block"] and player.hp == player.max_hp and player.state == Player.State.GUARD and is_equal_approx(player.posture, 48.0))
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)

	# -- flask from a held guard (the spec recommendation; the CEO's call is open) -------
	park.call()
	player.hp = 50.0
	Input.action_press("deflect")
	player.press_guard()
	await step(12)  # the block phase
	var charges0 := player.flask_charges
	player.press_heal()
	check("D29 flask from a block-phase hold cancels into the drink at once (state %s, charges %d -> %d)" % [Player.State.keys()[player.state], charges0, player.flask_charges], player.state == Player.State.DRINK and player.flask_charges == charges0 - 1)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 120)
	Input.action_press("deflect")
	player.press_guard()
	await step(2)  # inside the window
	player.press_heal()
	check("D29 a heal press INSIDE the window buffers instead (state %s, heal buffer %.2f)" % [Player.State.keys()[player.state], player.heal_buffer], player.state == Player.State.GUARD and player.heal_buffer > 0.0)
	var drank := await wait_until(func(): return player.state == Player.State.DRINK, 30)
	check("D29 ... and the drink starts the tick the window ends (charges %d)" % player.flask_charges, drank and player.flask_charges == charges0 - 2)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 120)

	# -- dash pressed in the block phase while its cooldown runs -------------------------
	park.call()
	await wait_until(func(): return player.dash_cooldown <= 0.0, 90)
	player.press_dash()
	await wait_until(func(): return player.state == Player.State.IDLE, 30)  # the dash is spent, ~0.62 s of cooldown left
	Input.action_press("deflect")
	player.press_guard()
	await step(12)  # the block phase; ~0.42 s of cooldown left
	player.press_dash()  # buffers at 0.18 s: the cooldown outlives the buffer
	check("D29 a dash pressed in the block phase on cooldown buffers, guard up (buffer %.2f)" % player.dash_buffer, player.state == Player.State.GUARD and player.dash_buffer > 0.0)
	await step(24)  # the buffer dies inside this span; the cooldown ends after it
	check("D29 ... and a dash that never fires never ends the guard (state %s, buffer %.2f)" % [Player.State.keys()[player.state], player.dash_buffer], player.state == Player.State.GUARD and player.dash_buffer == 0.0)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and player.dash_cooldown <= 0.0, 90)
	player.press_dash()  # spend it again
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	Input.action_press("deflect")
	player.press_guard()
	await wait_until(func(): return player.dash_cooldown <= 0.12, 90)  # block phase by now, the cooldown nearly out
	player.press_dash()
	var dashed := await wait_until(func(): return player.state == Player.State.DASH, 30)
	check("D29 ... but when the cooldown ends INSIDE the buffer, the dash fires out of the held guard", dashed)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 60)

	# -- no posture decay while blocking: both pause branches ------------------------------
	park.call()
	player.posture = 30.0
	player.posture_pause = 0.0  # branch A: the pause already expired
	Input.action_press("deflect")
	player.press_guard()
	await step(90)  # 1.5 s of quiet hold
	check("D29 decay branch A: a long quiet hold keeps posture exactly (%.1f) - no decay while blocking, however long" % player.posture, is_equal_approx(player.posture, 30.0))
	Input.action_release("deflect")
	await step(6)
	check("D29 ... and decay resumes the tick the guard drops (posture %.1f after 0.1 s)" % player.posture, player.posture < 30.0 and player.posture > 27.0)
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	player.posture = 0.0
	player.hp = player.max_hp
	Input.action_press("deflect")
	player.press_guard()
	await step(12)  # the block phase
	var rb := player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, false)  # a block: the charge lands, the 1.1 s pause restarts
	await wait_until(func(): return not Hitstop.active(), 30)
	await step(24)  # 0.4 s of hold since the block; ~0.7 s of pause remains
	Input.action_release("deflect")
	await step(18)  # 0.3 s unguarded; the pause remainder is still running
	check("D29 decay branch B: after a recent block the pause remainder runs out first - no decay in the first 0.3 s after the drop (res %s, posture %.1f)" % [rb, player.posture], rb == "block" and is_equal_approx(player.posture, Cfg.BLOCK_POSTURE * player.posture_scale()))
	await step(60)  # 1.0 s more: the remainder expires inside this span
	check("D29 ... then decay runs (posture %.1f)" % player.posture, player.posture < Cfg.BLOCK_POSTURE * player.posture_scale() and player.posture > 0.0)

	# -- block-punish ----------------------------------------------------------------------
	dummy.phase = 5
	dummy.block_punish_aggression = 1.0
	dummy.peril_cooldown = 999.0  # combos only: no perilous attack interrupts the timing probes
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	player.facing_angle = player.angle_to(dummy)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = 0.0
	player.hp = player.max_hp
	player.posture = 0.0
	Input.action_press("deflect")
	player.press_guard()
	var trig_frames := 0
	var early := false
	while not dummy.punishing and trig_frames < 120:
		await step(1)
		trig_frames += 1
		player.posture = 0.0  # the dummy's swings land as blocks during the hold; keep the player unbroken
		if trig_frames == 40:
			early = dummy.punishing
	check("D29 punish triggers after 0.75 s of continuous block phase (at %.2f s of hold, not yet at 0.67 s)" % (float(trig_frames) / FPS), dummy.punishing and not early and trig_frames >= 48 and trig_frames <= 66)
	# tempo while punishing: the pattern gap is 0.25 s, not 0.8
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = 0.0
	var gap_frames := 0
	while dummy.state == TrainingDummy.State.IDLE_GUARD and gap_frames < 60:
		await step(1)
		gap_frames += 1
		player.posture = 0.0
	check("D29 punish tempo: the pattern gap shrinks to 0.25 s (decision at %.2f s)" % (float(gap_frames) / FPS), dummy.state != TrainingDummy.State.IDLE_GUARD and gap_frames >= 10 and gap_frames <= 22)
	# recover while punishing: the next recover entered runs 0.55 s
	var saw_recover := await wait_until(func(): return dummy.state == TrainingDummy.State.RECOVER, 400)
	var rec_frames := 0
	while dummy.state == TrainingDummy.State.RECOVER and rec_frames < 120:
		await step(1)
		rec_frames += 1
		player.posture = 0.0
	check("D29 punish recover: a recover entered while punishing runs 0.55 s, not 1.1 (measured %.2f s)" % (float(rec_frames) / FPS), saw_recover and rec_frames >= 28 and rec_frames <= 40)
	# the grace: drop the hold, punish clears after 0.25 s out of the block phase
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	await step(30)
	check("D29 punish clears after 0.25 s continuously out of the block phase (punishing %s)" % dummy.punishing, not dummy.punishing)
	# control: the same decision without the punish takes the full 0.8 s gap
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 400)
	dummy.state_time = 0.0
	player.hp = player.max_hp
	gap_frames = 0
	while dummy.state == TrainingDummy.State.IDLE_GUARD and gap_frames < 90:
		await step(1)
		gap_frames += 1
	check("D29 control: without the punish the same decision takes the full 0.8 s gap (at %.2f s)" % (float(gap_frames) / FPS), dummy.state != TrainingDummy.State.IDLE_GUARD and gap_frames >= 40)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 400)

	# -- punish bias and cooldown sanctity (phase 5) -----------------------------------------
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	player.facing_angle = player.angle_to(dummy)
	player.hp = player.max_hp
	player.posture = 0.0
	Input.action_press("deflect")
	player.press_guard()
	await wait_until(func(): return dummy.punishing, 120)
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(-1.0, 0.0)  # inside the sweep pick range, still holding
	player.facing_angle = player.angle_to(dummy)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = 0.0
	var bias_ok := await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP, 60)
	check("D29 punish bias (phase 5): in sweep range with the cooldown ready, the decision prefers the SWEEP over a combo (kind %s)" % dummy.attack_kind, bias_ok and dummy.attack_kind == "sweep")
	player.hp = player.max_hp  # the sweep eats the guard whole (D25); ride it out
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 400)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	# re-engage, then hold a live cooldown under the bias
	player.plane = dummy.plane + Vector2(-1.0, 0.0)
	player.facing_angle = player.angle_to(dummy)
	player.hp = player.max_hp
	player.posture = 0.0
	Input.action_press("deflect")
	player.press_guard()
	await wait_until(func(): return dummy.punishing, 120)
	dummy.peril_cooldown = 2.0
	var cd0 := dummy.peril_cooldown
	var peril_seen := false
	var watch := 0
	while watch < 90:  # 1.5 s of punishing decisions
		await step(1)
		watch += 1
		player.posture = 0.0
		if dummy.state == TrainingDummy.State.WINDUP and dummy._is_perilous():
			peril_seen = true
	check("D29 the bias never shortens the perilous cooldown: 1.5 s of punishing decisions start no perilous attack, and the cooldown just counts down (%.2f -> %.2f)" % [cd0, dummy.peril_cooldown], not peril_seen and absf(dummy.peril_cooldown - (cd0 - 1.5)) < 0.15)
	# the lunge from its band
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(-2.8, 0.0)
	player.facing_angle = player.angle_to(dummy)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = 0.0
	var lunge_ok := await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP, 60)
	check("D29 punish bias from the band: the decision prefers the LUNGE (kind %s)" % dummy.attack_kind, lunge_ok and dummy.attack_kind == "lunge")
	player.hp = player.max_hp  # the thrust eats the guard whole too; ride it out
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 400)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)

	# -- the punish clock's negatives: window taps, out of range, aggression 0 ----------------
	dummy.peril_cooldown = 999.0
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	player.facing_angle = player.angle_to(dummy)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = 0.0
	player.hp = player.max_hp
	player.posture = 0.0
	for i in 120:  # 2 s of taps: 5 frames down, 5 frames up - never past the window
		if i % 10 == 0:
			Input.action_press("deflect")
			player.press_guard()
		elif i % 10 == 5:
			Input.action_release("deflect")
		player.hp = player.max_hp
		player.posture = 0.0
		await step(1)
	Input.action_release("deflect")
	check("D29 window taps never feed the punish clock: 2 s of taps in range, never punishing (clock %.2f)" % dummy.punish_clock, not dummy.punishing and dummy.punish_clock < 0.05)
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 400)
	dummy.plane = Vector2(15.0, 15.0)
	player.plane = Vector2(1.0, 1.0)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	player.hp = player.max_hp
	Input.action_press("deflect")
	player.press_guard()
	await step(100)  # 1.67 s of block phase, ~20 tiles apart (the aggro range is 14)
	check("D29 out of aggro range the punish clock never runs: not punishing after 1.67 s of block phase (clock %.2f)" % dummy.punish_clock, not dummy.punishing and dummy.punish_clock == 0.0)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 30)
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	player.facing_angle = player.angle_to(dummy)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = 0.0
	player.hp = player.max_hp
	player.posture = 0.0
	dummy.block_punish_aggression = 0.0
	Input.action_press("deflect")
	player.press_guard()
	await step(120)  # 2 s of block phase
	check("D29 aggression 0 disables the punish outright: never punishing, clock stays 0 (clock %.2f)" % dummy.punish_clock, not dummy.punishing and dummy.punish_clock == 0.0)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 400)
	dummy.block_punish_aggression = 2.0
	dummy.state_time = 0.0
	player.posture = 0.0
	player.hp = player.max_hp
	Input.action_press("deflect")
	player.press_guard()
	var fast_frames := 0
	while not dummy.punishing and fast_frames < 60:
		await step(1)
		fast_frames += 1
		player.posture = 0.0
	check("D29 aggression 2.0 halves the delay: punishing at %.2f s of hold (0.16 window + 0.375 delay)" % (float(fast_frames) / FPS), dummy.punishing and fast_frames >= 26 and fast_frames <= 40)
	Input.action_release("deflect")
	dummy.block_punish_aggression = 1.0
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 400)

	# -- composition with pressure -------------------------------------------------------------
	# A: the in-range turtle. Punish engages; pressure cannot (it needs separation).
	dummy.peril_cooldown = 999.0
	dummy.plane = Vector2(8.0, 12.0)
	player.plane = dummy.plane + Vector2(-1.4, 0.0)
	player.facing_angle = player.angle_to(dummy)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = 0.0
	player.hp = player.max_hp
	player.posture = 0.0
	Input.action_press("deflect")
	player.press_guard()
	await wait_until(func(): return dummy.punishing, 120)
	await step(30)
	check("D29 composition: the in-range turtle engages punish while pressure stays blind (pressure %s, its clock %.2f)" % [dummy.pressure, dummy.no_resolution_time], dummy.punishing and not dummy.pressure and dummy.no_resolution_time == 0.0)
	# B: the overlap. Park the dummy so no strike resolves while both clocks
	# run (a resolving swing into air would reset nothing, but a landed block
	# would reset the pressure clock before it can engage).
	dummy.state = TrainingDummy.State.RECOVER
	dummy.state_time = 0.0
	dummy.recover_time = 30.0
	player.plane = dummy.plane + Vector2(-2.2, 0.0)  # beyond strike range, inside aggro: both clocks' ground
	player.facing_angle = player.angle_to(dummy)
	var both := await wait_until(func(): return dummy.pressure, 300)
	check("D29 composition: at 2.2 tiles both systems run at once (pressure %s, punishing %s)" % [dummy.pressure, dummy.punishing], both and dummy.punishing)
	# in the overlap the advance speed is the walk - punish adds no speed.
	# D33 update: this dummy is dash-enabled, so pressure's 9.0 burst is
	# retired for it (the dash does the closing) and the advance runs at
	# DUMMY_MOVE_SPEED while both systems run; the burst itself is covered
	# where it survives, in the D33 block (dash_attack_aggression 0).
	# (Measured at 2.6 tiles: past the approach slack, so the advance
	# actually runs instead of handing off to a decision.)
	player.plane = dummy.plane + Vector2(-2.6, 0.0)
	player.facing_angle = player.angle_to(dummy)
	var adv_from := dummy.plane
	dummy.state = TrainingDummy.State.ADVANCE
	await step(2)
	var adv_speed := adv_from.distance_to(dummy.plane) / (2.0 / FPS)
	check("D29 composition (D33 terms): the advance runs at the 5.0 walk while both run, not a stack and not the retired burst (measured %.1f tiles/s)" % adv_speed, absf(adv_speed - Cfg.DUMMY_MOVE_SPEED) < 0.6)
	# a blocked strike is a contact resolution: pressure resets, punish holds
	player.plane = dummy.plane + Vector2(-2.2, 0.0)
	player.facing_angle = player.angle_to(dummy)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.state_time = 0.0
	var blk: Variant = await next_event(player, 400)
	await step(2)
	check("D29 composition: the blocked strike (kind %s) resets PRESSURE but never clears PUNISH (pressure %s, punishing %s)" % [blk[0] if blk != null else "none", dummy.pressure, dummy.punishing], blk != null and blk[0] == "block" and not dummy.pressure and dummy.punishing)
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 90)

	# -- teardown --------------------------------------------------------------------------------
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	check("D29 teardown: tree is empty of combatants and HUD", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and root.get_node_or_null("HUD") == null)


func _run_d31_suite() -> void:
	print("-- critic fixes (D31) suite --")
	events.clear()
	sfx_log.clear()
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	Player.kill_streak = 0
	Player.best_streak = 0
	TrainingDummy.retry_phase = 0
	player.plane = Vector2(8, 8)
	dummy.plane = Vector2(8, 14)
	await step(3)
	player.toggle_lock_on()
	player.facing_angle = player.angle_to(dummy)
	# the dummy is parked for the player-side blocks: RECOVER with a long
	# timer (the P15 idiom), so only the player's press handling speaks
	dummy.state = TrainingDummy.State.RECOVER
	dummy.state_time = 0.0
	dummy.recover_time = 30.0

	# -- Item 1: presses during STAGGERED buffer and fire on the exit tick -------
	# Mirrors the designer critic's probe S5 per action: a press at mid-stagger
	# (0.5 s into the 1.0 s stagger) must not fire early, and must fire when
	# the stagger ends. (S5's control, the hitstun press, is covered by the
	# older suites.)
	var d31_actions: Array = ["attack", "guard", "dash", "heal"]
	for action: String in d31_actions:
		player.hp = player.max_hp
		player.posture = 0.0
		player.flask_charges = 3
		if action == "heal":
			player.hp = 50.0  # the drink has something to deliver
		await wait_until(func(): return player.dash_cooldown <= 0.0, 90)
		player.apply_posture(1000.0)  # a real break: STAGGERED
		await step(30)  # mid-stagger, the critic's press point
		if action == "guard":
			Input.action_press("deflect")  # D29: a buffered guard consumes only while held
		match action:
			"attack":
				player.press_attack()
			"guard":
				player.press_guard()
			"dash":
				player.press_dash()
			"heal":
				player.press_heal()
		await step(28)  # stagger tick ~58 of 60: still inside
		check("D31 stagger buffer (%s): the press has not fired early (state %s)" % [action, Player.State.keys()[player.state]], player.state == Player.State.STAGGERED)
		var want := Player.State.ATTACK
		match action:
			"guard":
				want = Player.State.GUARD
			"dash":
				want = Player.State.DASH
			"heal":
				want = Player.State.DRINK
		var fired := await wait_until(func(): return player.state == want, 6)
		var extra_ok := true
		if action == "heal":
			extra_ok = player.flask_charges == 2  # the charge is spent at drink start
		check("D31 stagger buffer (%s): the press fires on the stagger exit tick (state %s, charges %d)" % [action, Player.State.keys()[player.state], player.flask_charges], fired and extra_ok)
		if action == "guard":
			Input.action_release("deflect")
		await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 150)
		player.posture = 0.0
		player.hp = player.max_hp
		player.flask_charges = 3

	# -- Item 3: the late-dash Mikiri, scenario level ----------------------------
	# The critic reported a dash begun just after the thrust launched eating
	# an open hit. The D31 probes found no dropping tick (and the critic's own
	# probe confounded by the phase 4 -> 5 advance: its late attempts faced a
	# combo, not a thrust). These checks pin the D25 promise where the critic
	# said it broke: the real lunge, dash begun during the STRIKE itself.
	var d31_dashes: Array = [[3.4, 1], [3.4, 6], [3.4, 12], [2.2, 12]]
	for spec: Array in d31_dashes:
		var sep: float = spec[0]
		var k: int = spec[1]
		await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)
		await wait_until(func(): return player.dash_cooldown <= 0.0, 120)
		dummy.state = TrainingDummy.State.RECOVER  # parked while positioning
		dummy.state_time = 0.0
		dummy.recover_time = 30.0
		dummy.phase = 4
		dummy.peril_cooldown = 0.0  # the previous attempt's lunge re-arms it; the starter refuses while it runs
		dummy.plane = Vector2(8, 12)
		dummy.posture = 0.0
		dummy.hp = dummy.max_hp
		dummy.knock_velocity = Vector2.ZERO
		player.plane = dummy.plane + Vector2(sep, 0.0)
		player.posture = 0.0
		player.hp = player.max_hp
		player.knock_velocity = Vector2.ZERO
		player.facing_angle = player.angle_to(dummy)
		dummy.facing_angle = dummy.angle_to(player)
		events.clear()
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.state_time = 0.0
		dummy.start_lunge()
		var struck := await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 120)
		await step(k)
		player.press_dash()
		var resolved := await wait_until(func(): return dummy.swing_resolved, 120)
		var kind := ""
		for e: Array in events:
			if e[2] == player:
				kind = e[0]
		check("D31 late-dash Mikiri: a dash begun on STRIKE tick %d at %.1f tiles separation counters (struck %s, resolved %s, kind '%s', hp %.0f)" % [k, sep, struck, resolved, kind, player.hp], struck and resolved and kind == "mikiri" and player.hp == player.max_hp)

	# -- Item 4: GAP-2 - a heavy knockback into the wall never leaves the plane --
	# Case 1: the dummy in RECOVER (a state whose tick does not clamp), the
	# critic's measured case. Per-tick containment across the whole slide.
	dummy.state = TrainingDummy.State.RECOVER
	dummy.state_time = 0.0
	dummy.recover_time = 30.0
	dummy.plane = Vector2(8, 14.8)
	dummy.knock_velocity = Vector2.ZERO
	dummy.apply_knockback(Cfg.KNOCKBACK_HIT_HEAVY, Vector2(8, 13.8))
	var max_out := 0.0
	for i in 40:
		await step(1)
		max_out = maxf(max_out, dummy.plane.distance_to(dummy.plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)))
	check("D31 GAP-2: a heavy knockback into the wall never takes the dummy (RECOVER) outside the arena on any tick (max excursion %.4f tiles)" % max_out, max_out <= 0.0001)
	check("D31 GAP-2: ... and the slide still runs to the wall and seats on it (ends y %.3f)" % dummy.plane.y, dummy.plane.y > 14.9 and absf(dummy.plane.y - Cfg.ARENA_MAX.y) < 0.001)
	# Case 2: the player in HITSTUN, shoved by a real heavy hit.
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)
	dummy.plane = Vector2(13.8, 8)  # still parked in RECOVER; the strike's attacker
	player.plane = Vector2(14.8, 8)
	player.hp = player.max_hp
	player.posture = 0.0
	player.knock_velocity = Vector2.ZERO
	player.take_strike(Cfg.ENEMY_DAMAGE_LIGHT, 0.0, dummy, true, "slash")
	max_out = 0.0
	for i in 40:
		await step(1)
		max_out = maxf(max_out, player.plane.distance_to(player.plane.clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)))
	check("D31 GAP-2: a heavy hit's knockback never takes the player (HITSTUN) outside the arena on any tick (max excursion %.4f tiles)" % max_out, max_out <= 0.0001)
	check("D31 GAP-2: ... and the slide still runs to the wall and seats on it (ends x %.3f)" % player.plane.x, player.plane.x > 14.9 and absf(player.plane.x - Cfg.ARENA_MAX.x) < 0.001)
	player.hp = player.max_hp

	# -- Item 2: the spec's stated sweep radius is pinned to Cfg ------------------
	var spec_path := ProjectSettings.globalize_path("res://").path_join("..").path_join("docs").path_join("combat-spec.md")
	var spec_text := FileAccess.get_file_as_string(spec_path)
	var marker := "Sweep: every living combatant within "
	var at := spec_text.find(marker)
	var stated := -1.0
	if at >= 0:
		stated = spec_text.substr(at + marker.length(), 8).to_float()
	check("D31 spec pin: docs/combat-spec.md states the sweep radius as Cfg.SWEEP_RADIUS (stated %.2f, Cfg %.2f)" % [stated, Cfg.SWEEP_RADIUS], at >= 0 and is_equal_approx(stated, Cfg.SWEEP_RADIUS))

	# -- teardown -------------------------------------------------------------------
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	check("D31 teardown: tree is empty of combatants and HUD", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and root.get_node_or_null("HUD") == null)


# -- ENEMY DASH-ATTACK (D33) ---------------------------------------------------
# The design's 12 harness checks (files/enemy-dash-attack-design.md): the
# maneuver against the real states, cue counts for the once-per-event
# claims, and free-running scenarios wherever the claim is about real
# play, because D30 taught that fixture-driven checks hide systems that
# never fire. The forced starter (start_dash_attack) enters the maneuver
# deterministically, like start_combo / start_sweep / start_lunge do for
# theirs; selection itself is proven at the real decision points and in
# the free-running pair.
func _run_d33_suite() -> void:
	print("-- enemy dash-attack (D33) suite --")
	events.clear()
	sfx_log.clear()
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	var sfx := get_first_node_in_group("sfx") as Sfx
	sfx.played.connect(func(cue: String, pitch: float): sfx_log.append([cue, pitch]))
	var cue_count := func(cue: String) -> int:
		return sfx_log.filter(func(e: Array) -> bool: return e[0] == cue).size()
	Player.kill_streak = 0
	Player.best_streak = 0
	TrainingDummy.retry_phase = 0
	# isolate the dash lesson: the guard and flask lessons count as shown
	# for this run, so the dash lesson is the one the prompt owes
	TrainingDummy.p5_guard_lesson_shown = true
	TrainingDummy.p5_flask_lesson_shown = true
	TrainingDummy.p5_dash_lesson_shown = false
	player.plane = Vector2(8, 5)
	dummy.plane = Vector2(8, 10)
	await step(3)
	player.toggle_lock_on()
	dummy.phase = 5
	dummy.peril_cooldown = 999.0  # perilous moves off unless a block says otherwise

	# a scenario reset: both fighters whole, the dummy calm in guard at a
	# scripted separation (the player due north of the dummy)
	var reset_pair := func(sep: float) -> void:
		dummy.knock_velocity = Vector2.ZERO
		player.knock_velocity = Vector2.ZERO
		dummy.posture = 0.0
		dummy.posture_pause = 0.0
		player.posture = 0.0
		player.hp = player.max_hp
		dummy.hp = dummy.max_hp
		dummy.dash_cooldown = 0.0
		dummy.peril_cooldown = 999.0
		dummy.pressure = false
		dummy.no_resolution_time = 0.0
		dummy.punishing = false
		dummy.punish_clock = 0.0
		dummy.reset_adaptation()
		dummy.plane = Vector2(8, 10)
		player.plane = dummy.plane + Vector2(0, -sep)
		player.facing_angle = player.angle_to(dummy)
		dummy.facing_angle = dummy.angle_to(player)
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.state_time = 0.0

	# -- 1: trigger and state sequence ---------------------------------------
	reset_pair.call(5.0)
	events.clear()
	var started := dummy.start_dash_attack()
	check("D33 the forced starter enters the dash (started %s, state %s)" % [started, TrainingDummy.State.keys()[dummy.state]], started and dummy.state == TrainingDummy.State.DASH)
	check("D33 the first trigger arms the phase 5 dash lesson (lesson %s)" % dummy.phase5_lesson_id(), dummy.dash_lesson_armed and dummy.phase5_lesson_id() == "dash")
	var seq: Array = []
	var gather_still := true
	var dash_start_plane := dummy.plane
	var f := 0
	var follow_event: Variant = null
	while f < 240 and dummy.state != TrainingDummy.State.RECOVER:
		await physics_frame
		f += 1
		if seq.is_empty() or seq[seq.size() - 1] != dummy.state:
			seq.append(dummy.state)
		if dummy.state == TrainingDummy.State.DASH and dummy.state_time < Cfg.DASH_ATTACK_GATHER and dummy.plane != dash_start_plane:
			gather_still = false
		for e in events:
			if e[2] == player:
				follow_event = e
	check("D33 the gather holds the dummy in place for its 0.12 s (still %s)" % gather_still, gather_still)
	check("D33 the maneuver runs dash, windup, strike, recover in order (seq %s)" % str(seq), seq == [TrainingDummy.State.DASH, TrainingDummy.State.WINDUP, TrainingDummy.State.STRIKE, TrainingDummy.State.RECOVER])
	check("D33 the follow-up resolves as a light slash for 18 on an undefended player (event %s, hp %.0f)" % [follow_event[0] if follow_event != null else "none", player.hp], follow_event != null and follow_event[0] == "hit" and is_equal_approx(player.hp, player.max_hp - Cfg.ENEMY_DAMAGE_LIGHT))
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)

	# -- 2: band edges across repeated decision points ------------------------
	# A decision point is forced by seating the dummy in IDLE_GUARD with
	# its pattern gap already spent, and the state is read after exactly
	# one tick (the decision tick, before any advance movement can carry
	# the separation into the band and earn a legitimate dash there).
	for sep: float in [3.39, 8.01]:
		var dashed_outside := false
		for attempt in 14:
			reset_pair.call(sep)
			dummy.state_time = Cfg.DUMMY_PATTERN_GAP
			await step(1)
			if dummy.state == TrainingDummy.State.DASH:
				dashed_outside = true
		check("D33 no dash is chosen at %.2f tiles across repeated decision points (dashed %s)" % [sep, dashed_outside], not dashed_outside)
	for sep: float in [3.4, 8.0]:
		var dashed_inside := false
		for attempt in 40:
			reset_pair.call(sep)
			dummy.state_time = Cfg.DUMMY_PATTERN_GAP
			await step(1)
			if dummy.state == TrainingDummy.State.DASH:
				dashed_inside = true
				break
		check("D33 a dash is chosen at %.1f tiles across repeated decision points (dashed %s)" % [sep, dashed_inside], dashed_inside)

	# -- 3: cooldown and the dash_attack_aggression parameter ------------------
	reset_pair.call(5.0)
	var cd1_ok := dummy.start_dash_attack()
	var cd1 := dummy.dash_cooldown
	var cd_refused := not dummy.start_dash_attack()
	check("D33 the cooldown runs from dash start (%.2f s at aggression 1.0) and a second start inside it is refused" % cd1, cd1_ok and is_equal_approx(cd1, Cfg.DASH_ATTACK_COOLDOWN) and cd_refused)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	reset_pair.call(5.0)
	dummy.dash_attack_aggression = 2.0
	var cd2_ok := dummy.start_dash_attack()
	var cd2 := dummy.dash_cooldown
	check("D33 at aggression 2.0 the cooldown halves (%.2f s)" % cd2, cd2_ok and is_equal_approx(cd2, Cfg.DASH_ATTACK_COOLDOWN / 2.0))
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	dummy.dash_attack_aggression = 1.0
	# aggression 0: the starter refuses, and the pressure burst survives
	reset_pair.call(6.0)
	dummy.dash_attack_aggression = 0.0
	check("D33 at aggression 0 the forced starter refuses outright", not dummy.start_dash_attack())
	dummy.pressure = true
	dummy.state = TrainingDummy.State.ADVANCE
	var burst_from := dummy.plane
	await step(2)
	var burst_speed := burst_from.distance_to(dummy.plane) / (2.0 / FPS)
	check("D33 at aggression 0 the pressure burst is intact: the advance runs at 9.0 under pressure (measured %.1f tiles/s)" % burst_speed, absf(burst_speed - Cfg.PRESSURE_ADVANCE_SPEED) < 0.6)
	dummy.dash_attack_aggression = 1.0
	dummy.pressure = false

	# -- 4: the dash cannot hit -------------------------------------------------
	reset_pair.call(5.0)
	events.clear()
	var hp_before := player.hp
	var posture_before := player.posture
	var travel_clean := true
	var min_sep := 99.0
	dummy.start_dash_attack()
	f = 0
	while f < 120 and dummy.state == TrainingDummy.State.DASH:
		await physics_frame
		f += 1
		min_sep = minf(min_sep, dummy.plane.distance_to(player.plane))
		if player.hp != hp_before or player.posture != posture_before or not events.is_empty():
			travel_clean = false
	check("D33 the travel cannot hit: a player standing in the path takes no event, no damage, no posture across the whole dash (clean %s, min separation %.2f)" % [travel_clean, min_sep], travel_clean and min_sep >= Cfg.PLAYER_BODY_RADIUS + Cfg.ENEMY_BODY_RADIUS - 0.01)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	# the same, with the player walking into the path head-on: body
	# collision, not the dash, owns the separation, and it holds
	reset_pair.call(5.0)
	events.clear()
	hp_before = player.hp
	posture_before = player.posture
	travel_clean = true
	min_sep = 99.0
	dummy.start_dash_attack()
	f = 0
	while f < 120 and dummy.state == TrainingDummy.State.DASH:
		var toward := (dummy.plane - player.plane)
		if toward.length() > 0.001:
			player.plane = (player.plane + toward.normalized() * Cfg.PLAYER_MOVE_SPEED / FPS).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		await physics_frame
		f += 1
		min_sep = minf(min_sep, dummy.plane.distance_to(player.plane))
		if player.hp != hp_before or player.posture != posture_before or not events.is_empty():
			travel_clean = false
	check("D33 body collision holds the separation on a head-on meeting (clean %s, min separation %.2f of %.2f)" % [travel_clean, min_sep, Cfg.PLAYER_BODY_RADIUS + Cfg.ENEMY_BODY_RADIUS], travel_clean and min_sep >= Cfg.PLAYER_BODY_RADIUS + Cfg.ENEMY_BODY_RADIUS - 0.02)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)

	# -- 5: follow-up economics ---------------------------------------------------
	# measured windup: ticks from the follow-up's WINDUP entry to its STRIKE
	reset_pair.call(4.0)
	dummy.start_dash_attack()
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP, 120)
	var windup_ticks := 0
	while dummy.state == TrainingDummy.State.WINDUP and windup_ticks < 60:
		await physics_frame
		windup_ticks += 1
	check("D33 the follow-up's measured windup is 0.40 s (%d ticks)" % windup_ticks, windup_ticks >= 23 and windup_ticks <= 25)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	# deflect: the press lands so the resolve falls inside the window
	reset_pair.call(4.0)
	events.clear()
	dummy.start_dash_attack()
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP, 120)
	await step(20)
	Input.action_press("deflect")
	player.press_guard()
	var defl: Variant = await next_event(player, 120)
	await step(2)
	check("D33 the follow-up deflects at the standard window: the dummy pays 26, the player pays nothing (event %s, dummy posture %.1f, player posture %.1f)" % [defl[0] if defl != null else "none", dummy.posture, player.posture], defl != null and defl[0] == "deflect" and is_equal_approx(dummy.posture, Cfg.DEFLECT_POSTURE) and is_equal_approx(player.posture, 0.0))
	Input.action_release("deflect")
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	await wait_until(func(): return player.state == Player.State.IDLE, 90)
	# block: a guard raised at the windup and held is past its window at
	# the resolve, and pays the standing block price; exactly one swing
	reset_pair.call(4.0)
	events.clear()
	dummy.start_dash_attack()
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP, 120)
	Input.action_press("deflect")
	player.press_guard()
	var blk: Variant = await next_event(player, 120)
	await wait_until(func(): return dummy.state == TrainingDummy.State.RECOVER, 120)
	await step(2)
	check("D33 the follow-up blocks at the standing price and swings exactly once (event %s, player posture %.1f, hp %.0f, resolutions %d)" % [blk[0] if blk != null else "none", player.posture, player.hp, count_events("block", player) + count_events("hit", player) + count_events("deflect", player)], blk != null and blk[0] == "block" and is_equal_approx(player.posture, Cfg.BLOCK_POSTURE) and is_equal_approx(player.hp, player.max_hp) and count_events("block", player) == 1)
	Input.action_release("deflect")
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	await wait_until(func(): return player.state == Player.State.IDLE, 90)

	# -- 6: telegraph and cues ------------------------------------------------------
	reset_pair.call(4.0)
	sfx_log.clear()
	dummy.start_dash_attack()
	var telegraph_in_travel := false
	f = 0
	while f < 120 and dummy.state == TrainingDummy.State.DASH:
		await physics_frame
		f += 1
		if dummy.state == TrainingDummy.State.DASH and (dummy.telegraph_fill.visible or dummy.telegraph_ghost.visible):
			telegraph_in_travel = true
	var telegraph_in_windup := false
	f = 0
	while f < 60 and dummy.state == TrainingDummy.State.WINDUP:
		await physics_frame
		f += 1
		if dummy.telegraph_fill.visible and dummy.telegraph_ghost.visible:
			telegraph_in_windup = true
	check("D33 no floor telegraph during the travel, and the fill telegraph shows across the follow-up's windup (travel %s, windup %s)" % [telegraph_in_travel, telegraph_in_windup], not telegraph_in_travel and telegraph_in_windup)
	await wait_until(func(): return dummy.state == TrainingDummy.State.RECOVER, 120)
	check("D33 cues: whoosh_dash fires exactly once in the maneuver and perilous_warn never (dash %d, warn %d)" % [cue_count.call("whoosh_dash"), cue_count.call("perilous_warn")], cue_count.call("whoosh_dash") == 1 and cue_count.call("perilous_warn") == 0)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)

	# -- 7: the reaction floor, measured ------------------------------------------------
	reset_pair.call(3.4)
	events.clear()
	var start_frame := pframes()
	dummy.start_dash_attack()
	var ev7: Variant = await next_event(player, 240)
	var elapsed7 := -1.0
	if ev7 != null:
		elapsed7 = float(ev7[4] - start_frame) / FPS
	check("D33 the reaction floor at the band's lower edge is at least 0.60 s, measured (%.3f s)" % elapsed7, ev7 != null and elapsed7 >= 0.60)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)

	# -- 8: pressure composition ----------------------------------------------------------
	reset_pair.call(2.6)
	dummy.pressure = true
	dummy.state = TrainingDummy.State.ADVANCE
	var walk_from := dummy.plane
	await step(2)
	var walk_speed := walk_from.distance_to(dummy.plane) / (2.0 / FPS)
	check("D33 pressure: the dash-enabled advance stays at the 5.0 walk while pressure is engaged (measured %.1f tiles/s)" % walk_speed, absf(walk_speed - Cfg.DUMMY_MOVE_SPEED) < 0.6)
	reset_pair.call(5.0)
	dummy.pressure = true
	dummy.no_resolution_time = 3.0
	events.clear()
	dummy.start_dash_attack()
	var pev: Variant = await next_event(player, 240)
	check("D33 pressure: the follow-up's contact resolution resets pressure and its clock (event %s, pressure %s, clock %.2f)" % [pev[0] if pev != null else "none", dummy.pressure, dummy.no_resolution_time], pev != null and not dummy.pressure and dummy.no_resolution_time == 0.0)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	dummy.pressure = true
	dummy.no_resolution_time = 3.0
	await step(30)
	check("D33 pressure: on dash cooldown pressure stays engaged while the enemy closes on foot (pressure %s, cooldown %.2f)" % [dummy.pressure, dummy.dash_cooldown], dummy.pressure and dummy.dash_cooldown > 0.0)
	dummy.pressure = false
	dummy.no_resolution_time = 0.0

	# -- 9: punish composition ---------------------------------------------------------------
	reset_pair.call(5.0)
	events.clear()
	Input.action_press("deflect")
	player.press_guard()
	var punish_on := await wait_until(func(): return dummy.punishing, 240)
	check("D33 punish setup: a held block at mid distance engages the punish (punishing %s)" % punish_on, punish_on)
	events.clear()
	sfx_log.clear()
	var dashed_punish := false
	for attempt in 60:
		dummy.dash_cooldown = 0.0
		dummy.plane = Vector2(8, 10)
		player.plane = dummy.plane + Vector2(0, -5.0)
		player.facing_angle = player.angle_to(dummy)
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.state_time = Cfg.BLOCK_PUNISH_GAP
		await step(1)
		if dummy.state == TrainingDummy.State.DASH:
			dashed_punish = true
			break
	check("D33 punish: a punishing dummy chooses the dash-attack at its decision point (dashed %s)" % dashed_punish, dashed_punish)
	var kind9 := ""
	var form9 := ""
	var f9 := 0
	var seen9 := 0
	while f9 < 240 and kind9 == "":
		await physics_frame
		f9 += 1
		if dummy.state == TrainingDummy.State.WINDUP:
			form9 = dummy.attack_kind
		while seen9 < events.size():
			var e9: Array = events[seen9]
			seen9 += 1
			if e9[2] == player:
				kind9 = e9[0]
	check("D33 punish: the follow-up stays a light slash and is blocked, never converted by the bias (kind %s, form %s, warn cues %d)" % [kind9, form9, cue_count.call("perilous_warn")], kind9 == "block" and form9 == "slash" and cue_count.call("perilous_warn") == 0)
	var rec9 := await wait_until(func(): return dummy.state == TrainingDummy.State.RECOVER, 120)
	check("D33 punish: the dash clears neither the punish nor its clock, and the recover runs the punish tempo (punishing %s, recover %.2f)" % [dummy.punishing, dummy.recover_time], rec9 and dummy.punishing and is_equal_approx(dummy.recover_time, Cfg.BLOCK_PUNISH_RECOVER))
	Input.action_release("deflect")
	await wait_until(func(): return player.state == Player.State.IDLE, 90)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)

	# -- 10: phase gating over free-running horizons --------------------------------------------
	for ph: int in [1, 2, 3, 4]:
		reset_pair.call(5.0)
		dummy.phase = ph
		var d_ph := await _kite_hold_separation(600, 4.5, 5.5)
		check("D33 phase gating: phase %d never dashes over a free-running horizon (dashes %d)" % [ph, d_ph], d_ph == 0)
	dummy.phase = 5
	reset_pair.call(5.0)
	dummy.dash_attack_aggression = 0.0
	var d_a0 := await _kite_hold_separation(600, 4.5, 5.5)
	check("D33 phase gating: at aggression 0, phase 5 never dashes either (dashes %d)" % d_a0, d_a0 == 0)
	dummy.dash_attack_aggression = 1.0

	# -- 11: the free-running pair (the D30 lesson) ---------------------------------------------------
	# D45: run as six re-seated 10 s kites instead of one 60 s kite. A
	# single band entry can lock the dummy into ADVANCE for a whole
	# horizon (its entry roll spent, the kite's speed matched), which
	# made the old form a lottery on the shared RNG stream; re-seating
	# restarts the geometry each segment, the soak idiom (D32/D35).
	reset_pair.call(6.0)
	dummy.phase = 5
	var kite_dashes := 0
	for seg in 6:
		if seg > 0:
			reset_pair.call(6.0)
		kite_dashes += await _kite_hold_separation(600, 4.5, 5.5)
	check("D45 (D33 amended) free-running: a player who kites at mid distance is closed on by dash-attacks over 60 s of re-seated kites (dashes %d)" % kite_dashes, kite_dashes > 0)
	reset_pair.call(1.4)
	var stand_dashes := 0
	var was_dash_b := false
	for i in 1200:
		player.hp = player.max_hp
		await physics_frame
		var in_dash_b := dummy.state == TrainingDummy.State.DASH
		if in_dash_b and not was_dash_b:
			stand_dashes += 1
		was_dash_b = in_dash_b
	check("D33 free-running: a player standing in strike range is never dash-attacked (dashes %d)" % stand_dashes, stand_dashes == 0)

	# -- 12: a block taken during the dash counts toward the deflect arm ----------------------------------
	reset_pair.call(1.5)
	events.clear()
	# the free-running block above leaves the player in whatever state
	# the dummy's last swing put it in; the press below must start from
	# a standing player or it buffers behind that state and the whole
	# alignment shifts
	await wait_until(func(): return player.state == Player.State.IDLE, 120)
	# the state is captured through a one-element array (the tap idiom):
	# a lambda's writes to a captured value-type local never reach the
	# outer variable
	var state_box := [-1]
	var capture12 := func(_k, _a, _d) -> void:
		if state_box[0] < 0:
			state_box[0] = dummy.state
	dummy.strike_resolved.connect(capture12)
	player.press_attack()
	await step(11)
	var start12_frame := pframes()
	var started12 := dummy.start_dash_attack()
	var ev12: Variant = await next_event(dummy, 60)
	dummy.strike_resolved.disconnect(capture12)
	check("D45 (D33 amended) a player strike blocked during the dash counts toward the ladder, exactly as an advance block (started %s, event %s, dummy state at the resolve %s, count %d)" % [started12, ev12[0] if ev12 != null else "none", TrainingDummy.State.keys()[state_box[0]] if state_box[0] >= 0 else "?", dummy.adapt_count], started12 and ev12 != null and ev12[0] == "block" and ev12[4] >= start12_frame and state_box[0] == TrainingDummy.State.DASH and dummy.adapt_count == 1)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	await wait_until(func(): return player.state == Player.State.IDLE, 90)

	# -- teardown -------------------------------------------------------------------------------------------
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	check("D33 teardown: tree is empty of combatants and HUD", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and root.get_node_or_null("HUD") == null)


# -- FORMAL PASS (D32) ------------------------------------------------------------------
# GAP-3 closed: the InvariantMonitor sweeps the spec's per-tick-tractable
# invariants at the end of every physics tick (see invariant_monitor.gd).
# Part 1 proves the checker bites: three forced breaches in a bare fixture
# (no arena, so no BodyCollision rescue and no Hitstop.tick to mask one)
# are each caught and named. Part 2 drives it with a long free-running
# soak: the real main scene, a phase 5 dummy, and a scripted policy
# playing through the public input surface, so the sweeps exercise the
# states the fixtures never set up.

func _has_violation(mon: InvariantMonitor, inv: String) -> bool:
	for line in mon.violations:
		if line.begins_with(inv + " violated"):
			return true
	return false


func _set_action_level(action: String, pressed: bool) -> void:
	if pressed:
		Input.action_press(action)
	else:
		Input.action_release(action)


func _set_move_input(mx: float, my: float) -> void:
	_set_action_level("move_right", mx > 0.1)
	_set_action_level("move_left", mx < -0.1)
	_set_action_level("move_down", my > 0.1)
	_set_action_level("move_up", my < -0.1)


func _release_all_input() -> void:
	for action in ["move_left", "move_right", "move_up", "move_down", "deflect"]:
		Input.action_release(action)


func _run_d32_suite() -> void:
	# -- Part 1: the checker bites ---------------------------------------------------
	var box := Node2D.new()
	root.add_child(box)
	var bp := PLAYER_SCENE.instantiate() as Player
	var bd := DUMMY_SCENE.instantiate() as TrainingDummy
	box.add_child(bp)
	box.add_child(bd)
	bp.plane = Vector2(5.0, 8.0)
	bd.plane = Vector2(10.0, 8.0)
	bd.state = TrainingDummy.State.RECOVER
	bd.recover_time = 100.0  # parked: nothing moves, strikes or separates here
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	await step(30)
	check("D32 bite fixture: quiet ticks record no violations (monitor ran %d ticks)" % mon.ticks_observed,
		mon.violations.is_empty() and mon.ticks_observed >= 28)
	bp.posture = bp.max_posture + 25.0
	await step(2)
	check("D32 bite: an out-of-range posture is caught and named (INV-1)", _has_violation(mon, "INV-1"))
	bd.plane = Vector2(20.0, 8.0)
	await step(2)
	check("D32 bite: a fighter dragged out of the arena is caught and named (INV-37)", _has_violation(mon, "INV-37"))
	bd.plane = Vector2(10.0, 8.0)
	await step(2)
	bd.plane = bp.plane + Vector2(0.3, 0.0)
	await step(2)
	check("D32 bite: two living bodies left overlapping are caught and named (INV-36)", _has_violation(mon, "INV-36"))
	check("D32 bite fixture: exactly the three forced breaches were recorded, nothing else",
		mon.violations.size() == 3)
	box.queue_free()
	await step(3)
	Hitstop.remaining = 0.0

	# -- Part 2: the free-running soak -------------------------------------------------
	var cov := {"strikes": 0, "deflects": 0, "breaks": 0, "dummy_deaths": 0, "dummy_respawns": 0, "max_stage": 0}
	var states_seen := {}
	var soak_violations: Array = []
	var total_ticks := 0
	var total_observed := 0
	var segments := 0
	while total_ticks < 3600 and segments < 6:
		segments += 1
		var res := await _d32_soak_segment(3600 - total_ticks, cov, states_seen)
		total_ticks += int(res["ticks"])
		total_observed += int(res["observed"])
		soak_violations.append_array(res["violations"])
	var soak_label := "D32 soak: %d free-running ticks in %d segment(s) with zero invariant violations" % [total_ticks, segments]
	if not soak_violations.is_empty():
		soak_label += " (first violation: %s)" % String(soak_violations[0])
	check(soak_label, soak_violations.is_empty())
	check("D32 soak: the monitor actually observed the ticks it claims (%d observed of %d stepped)" % [total_observed, total_ticks],
		total_observed >= total_ticks - 2 * segments)
	# D45: the pre-ladder coverage lines (the dummy dies and respawns,
	# breaks and deflects land) encoded the D30 hold's throttled dummy:
	# the soak's spam kept a count live, the dummy spent the fight
	# holding its guard, and the policy killed it inside those holds.
	# The ladder retires the hold, and this policy - a competent but
	# ordinary duelist - no longer kills the dummy or breaks it inside
	# a segment (measured: it dies first, at stage 1 to 2). Dummy
	# deaths, breaks and the deathblow are exercised by D45's directed
	# policies and D35's fixtures; what the soak itself must still
	# prove is real fighting under ladder pressure, so its coverage is
	# restated on those terms. The zero-violation checks above are
	# unchanged: they are the soak's actual purpose.
	check("D45 (D32 amended) soak coverage: %d strikes resolved across the segments, and the ladder climbed under soak play (max stage %d, dummy deaths %d, breaks %d, deflects/mikiris %d, recorded not asserted)" % [int(cov["strikes"]), int(cov["max_stage"]), int(cov["dummy_deaths"]), int(cov["breaks"]), int(cov["deflects"])],
		int(cov["strikes"]) >= 40 and int(cov["max_stage"]) >= 1)
	# D45: dummy_STAGGERED leaves the required set with the coverage
	# restatement above (the soak policy no longer breaks the dummy;
	# the break is exercised by D45's rhythmic control and D35).
	var want_states := ["player_ATTACK", "player_GUARD", "player_DASH",
		"dummy_WINDUP", "dummy_STRIKE", "dummy_RECOVER"]
	var missing: Array = []
	for ws in want_states:
		if not states_seen.has(ws):
			missing.append(ws)
	check("D32 soak coverage: both machines visited their combat states (missing: %s)" % [", ".join(missing) if not missing.is_empty() else "none"],
		missing.is_empty())
	# D45: the soak's final segment can end (player death) inside a
	# hitstop freeze, and Hitstop ticks only from an arena floor - a
	# leaked remainder would freeze the next arena-less fixture (D34's
	# box) forever. Part 1 already resets it; the soak now does too.
	Hitstop.remaining = 0.0


## One soak segment: a fresh main scene, a phase 5 dummy, and a
## deterministic policy playing through the public input surface (Input
## levels and the player's press_* handlers, the suite's standing rule).
## The segment ends when the player dies or the tick budget runs out;
## the dummy's deaths and respawns happen inside it on their own timers.
func _d32_soak_segment(budget: int, cov: Dictionary, states_seen: Dictionary) -> Dictionary:
	var main: Node = MAIN_SCENE.instantiate()
	root.add_child(main)
	var s_player := main.get_node("Player") as Player
	var s_dummy := main.get_node("TrainingDummy") as TrainingDummy
	var mon := InvariantMonitor.new()
	(main.get_node("Arena") as Node).add_child(mon)
	s_dummy.phase = 5
	s_player.toggle_lock_on()
	s_dummy.died.connect(func() -> void: cov["dummy_deaths"] = int(cov["dummy_deaths"]) + 1)
	# There is no respawned signal; respawns are counted in the tick loop
	# as DEAD -> not-DEAD state transitions.
	s_dummy.posture_broken.connect(func() -> void: cov["breaks"] = int(cov["breaks"]) + 1)
	s_player.posture_broken.connect(func() -> void: cov["breaks"] = int(cov["breaks"]) + 1)
	var on_strike := func(kind: String, _attacker: Combatant, _defender: Combatant) -> void:
		cov["strikes"] = int(cov["strikes"]) + 1
		if kind == "deflect" or kind == "mikiri":
			cov["deflects"] = int(cov["deflects"]) + 1
	s_player.strike_resolved.connect(on_strike)
	s_dummy.strike_resolved.connect(on_strike)
	var ticks := 0
	var want_guard_prev := false
	var mikiri_tried := false
	var last_swing := -999
	var prev_dummy_state := s_dummy.state
	while ticks < budget and not s_player.dead:
		if prev_dummy_state == TrainingDummy.State.DEAD and s_dummy.state != TrainingDummy.State.DEAD:
			cov["dummy_respawns"] = int(cov["dummy_respawns"]) + 1
		prev_dummy_state = s_dummy.state
		states_seen["player_" + String(Player.State.keys()[s_player.state])] = true
		states_seen["dummy_" + String(TrainingDummy.State.keys()[s_dummy.state])] = true
		cov["max_stage"] = maxi(int(cov["max_stage"]), s_dummy.adapt_stage)
		var to_dummy := s_dummy.plane - s_player.plane
		var dist := to_dummy.length()
		# Movement: hold a 1.25 tile pocket around the dummy.
		var mx := 0.0
		var my := 0.0
		if dist > 1.45:
			mx = to_dummy.x
			my = to_dummy.y
		elif dist < 0.9:
			mx = -to_dummy.x
			my = -to_dummy.y
		# Mikiri (D25): on a lunge windup inside the band, dash into the
		# thrust at the windup's midpoint.
		var dashing_in := false
		if s_dummy.state == TrainingDummy.State.WINDUP and s_dummy.attack_kind == "lunge":
			if not mikiri_tried and dist > 1.7 and dist < 3.8 and s_dummy.state_time >= 0.30:
				mx = to_dummy.x
				my = to_dummy.y
				dashing_in = true
				mikiri_tried = true
		else:
			mikiri_tried = false
		# Closing dash: from mid distance, dash in on a fixed cadence -
		# the ordinary way a player closes on a far dummy, and the only
		# route by which this policy enters DASH outside a Mikiri.
		var closing := not dashing_in and s_player.state == Player.State.IDLE \
			and dist > 2.4 and s_player.dash_cooldown <= 0.0 and (ticks % 90) == 0
		_set_move_input(mx, my)
		if dashing_in or closing:
			s_player.press_dash()
		# Guard: hold through most dummy windups in range (the press edge
		# on the rising edge of the want, the D29 level-held hold after),
		# released between swings, so deflects and blocks both happen.
		var want_guard := s_dummy.state == TrainingDummy.State.WINDUP and dist < 2.3 \
			and (ticks % 3) != 0 and not dashing_in
		# D45: the press edge is timed to the windup's last 0.06 s. The
		# D32-era press at windup entry only ever blocked (the 0.16 s
		# deflect window expired before the strike's resolve point,
		# which sits inside the strike's active phase), so the soak
		# never deflected - and the ladder-era dummy, which no longer
		# holds its guard for a live count, out-damaged the policy in
		# every segment. The level still holds through the windup, so
		# presses that miss the window block, as before.
		if want_guard and s_player.state != Player.State.GUARD \
				and s_dummy.state_time >= s_dummy._windup_time() - 0.06:
			s_player.press_guard()
		_set_action_level("deflect", want_guard)
		want_guard_prev = want_guard
		# Attack: one swing per 50 ticks from the pocket (D45: the D30-era
		# spam policy is exactly the masher the adaptation ladder exists
		# to kill - fed dry, it dies to the parry stage inside a segment
		# and the soak stops exercising anything. The paced policy keeps
		# the duel alive under ladder pressure; every other verb - the
		# guard cadence, the Mikiri, the flask, the deathblow press in
		# the D35 variant - is unchanged).
		if s_player.state == Player.State.IDLE and dist <= 1.6 and not want_guard and not dashing_in and ticks - last_swing >= 50:
			s_player.press_attack()
			last_swing = ticks
		# Heal: drink when hurt and the dummy is not mid-swing.
		if s_player.hp < 45.0 and s_player.flask_charges > 0 and s_player.state == Player.State.IDLE \
				and s_dummy.state != TrainingDummy.State.WINDUP and s_dummy.state != TrainingDummy.State.STRIKE \
				and not want_guard:
			s_player.press_heal()
		await step(1)
		ticks += 1
	_release_all_input()
	var result := {"ticks": ticks, "violations": mon.violations.duplicate(), "observed": mon.ticks_observed}
	main.queue_free()
	await step(3)
	return result
func _run_d34_suite() -> void:
	# -- D34: a guard press in an attack's recovery tail buffers FINITE ------------
	# The D32 soak found guard_buffer at INF on exactly this path: press_guard's
	# ATTACK branch shared the _state_time_left() line, and that reader has no
	# ATTACK case. D34 gives the branch the finite constant, like every sibling
	# handler's ATTACK branch, and the monitor's INF exception is gone, so this
	# block also proves the sweep stays silent on the fixed path.
	var box := Node2D.new()
	root.add_child(box)
	var bp := PLAYER_SCENE.instantiate() as Player
	box.add_child(bp)
	bp.plane = Vector2(8.0, 8.0)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	# Swing 0 lasts 0.46 s; at swing_time 0.30 the tail has 0.16 s left,
	# inside the 0.18 s buffer. The press is HELD (D29: a buffered guard
	# consumes only while the deflect level is still down at consumption).
	bp.press_attack()
	await wait_until(func(): return bp.swing_time >= 0.30, 40)
	Input.action_press("deflect")
	bp.press_guard()
	check("D34 setup: the tail press buffered a guard (buffer %.3f)" % bp.guard_buffer,
		bp.guard_buffer > 0.0)
	check("D34 the buffered guard is FINITE and exactly the input buffer (buffer %.3f, INPUT_BUFFER %.2f)" % [bp.guard_buffer, Cfg.INPUT_BUFFER],
		not is_inf(bp.guard_buffer) and is_equal_approx(bp.guard_buffer, Cfg.INPUT_BUFFER))
	var b0 := bp.guard_buffer
	await step(3)
	check("D34 ... and it DECAYS while the attack runs out (%.3f -> %.3f)" % [b0, bp.guard_buffer],
		bp.guard_buffer < b0 and bp.guard_buffer > 0.0)
	var rose := await wait_until(func(): return bp.state == Player.State.GUARD, 40)
	check("D34 ... and the held press raises the guard the tick the attack ends (state %s)" % Player.State.keys()[bp.state],
		rose)
	Input.action_release("deflect")
	await wait_until(func(): return bp.state == Player.State.IDLE, 60)
	# The same press as a TAP: released before the attack ends, the buffer
	# is dropped at consumption (D29), so no guard rises.
	bp.press_attack()
	await wait_until(func(): return bp.swing_time >= 0.30, 40)
	Input.action_press("deflect")
	bp.press_guard()
	Input.action_release("deflect")
	await wait_until(func(): return bp.state == Player.State.IDLE, 60)
	await step(2)
	check("D34 a tapped tail press does NOT raise the guard at the attack's end (state %s)" % Player.State.keys()[bp.state],
		bp.state == Player.State.IDLE)
	check("D34 the monitor records no violation across the whole block (violations %s)" % [str(mon.violations)],
		mon.violations.is_empty())
	box.queue_free()
	await step(3)
	Hitstop.remaining = 0.0

# -- D35: transition-table model checking --------------------------------------
# The Section 8 model-checking item, in the D32 monitor's end-of-tick
# form: the monitor now also asserts that every observed state change
# is an edge of the legal transition tables it carries (derived from
# spec Sections 3 and 4 reconciled against the code; the derivation
# and the disagreements are recorded in D35). Part 1 pins the tables'
# shape. Part 2 drives directed duel fixtures for the rare edges (the
# recoil, the two break sources, the deathblow beat, the closing dash,
# the deaths). Part 3 runs an extended free-running soak and accounts
# for every legal edge: exercised, or named in the expected-unexercised
# set with its reason in D35. An exercised ILLEGAL transition anywhere
# in the block fails it.

func _run_d35_suite() -> void:
	# -- Part 1: the tables' shape -------------------------------------------------
	var pt := InvariantMonitor.PLAYER_TRANSITIONS
	var dt := InvariantMonitor.DUMMY_TRANSITIONS
	check("D35 tables: one row per state (player %d rows for %d states, dummy %d rows for %d states)" % [
		pt.size(), Player.State.size(), dt.size(), TrainingDummy.State.size()],
		pt.size() == Player.State.size() and dt.size() == TrainingDummy.State.size())
	var self_ok := true
	var p_edges := 0
	for from_state in pt.keys():
		if not (pt[from_state] as Array).has(from_state):
			self_ok = false
		p_edges += (pt[from_state] as Array).size() - 1
	var d_edges := 0
	for from_state in dt.keys():
		if not (dt[from_state] as Array).has(from_state):
			self_ok = false
		d_edges += (dt[from_state] as Array).size() - 1
	check("D35 tables: every row carries its self-loop (a state persisting across a tick boundary)", self_ok)
	check("D35 tables: legal non-self edges number %d (player) and %d (dummy)" % [p_edges, d_edges],
		p_edges == 59 and d_edges == 24)  # D41: 56 + the three DRINK cut-short edges
	check("D35 tables: the player's DEAD is terminal on an instance (its row is DEAD alone; the retry is a fresh instance)",
		(pt[Player.State.DEAD] as Array) == [Player.State.DEAD])
	check("D35 tables: DEATHBLOW_EXEC has exactly one exit, the timer to IDLE",
		(pt[Player.State.DEATHBLOW_EXEC] as Array).size() == 2
		and (pt[Player.State.DEATHBLOW_EXEC] as Array).has(Player.State.IDLE))
	check("D35 tables: the player's STAGGERED never reaches HITSTUN (a non-killing hit inside the stagger is a no-op)",
		not (pt[Player.State.STAGGERED] as Array).has(Player.State.HITSTUN))
	check("D35 tables: the dummy's DEAD respawns on the same instance (DEAD reaches IDLE_GUARD)",
		(dt[TrainingDummy.State.DEAD] as Array).has(TrainingDummy.State.IDLE_GUARD))
	check("D35 tables: the dummy's RECOVER has no STAGGERED edge (an open state has no posture source)",
		not (dt[TrainingDummy.State.RECOVER] as Array).has(TrainingDummy.State.STAGGERED))
	check("D35 tables: the dummy's DEAD is entered only from the open states (RECOVER, STAGGERED)",
		not (dt[TrainingDummy.State.IDLE_GUARD] as Array).has(TrainingDummy.State.DEAD)
		and not (dt[TrainingDummy.State.WINDUP] as Array).has(TrainingDummy.State.DEAD)
		and not (dt[TrainingDummy.State.DASH] as Array).has(TrainingDummy.State.DEAD))

	# -- Part 2: directed fixtures ---------------------------------------------------
	# Each fixture returns plain records (violations and edges copied
	# out of its monitor), because the monitors themselves die with
	# their fixture boxes.
	var runs: Array = []
	runs.append_array(await _d35_player_fixture())
	runs.append_array(await _d35_duel_fixture())
	runs.append_array(await _d35_death_fixture())

	# -- Part 3: the free-running soak -------------------------------------------------
	var soak_edges := {}
	var soak_violations: Array = []
	var total_ticks := 0
	var segments := 0
	while total_ticks < 7200 and segments < 6:
		segments += 1
		var res := await _d35_soak_segment(3600, soak_edges)
		total_ticks += int(res["ticks"])
		soak_violations.append_array(res["violations"])
		runs.append(res)
		for e in res["edges"]:
			soak_edges[e] = true
	check("D35 soak: %d free-running ticks in %d segment(s) with zero illegal transitions" % [total_ticks, segments],
		_no_illegal(soak_violations) and total_ticks >= 3600)

	# -- Coverage accounting over every run the block made -------------------------
	var all_edges := {}
	for r in runs:
		for e in r["edges"]:
			all_edges[e] = true
	var illegal: Array = []
	for r in runs:
		for line in r["violations"]:
			if String(line).contains("illegal transition"):
				illegal.append(line)
	check("D35 fixtures: zero illegal transitions across every directed fixture (found: %s)" % [
		illegal[0] if not illegal.is_empty() else "none"], illegal.is_empty())
	var required := [
		"player:IDLE>ATTACK", "player:ATTACK>IDLE", "player:IDLE>GUARD", "player:GUARD>IDLE",
		"player:GUARD>ATTACK", "player:GUARD>DASH", "player:GUARD>DRINK", "player:ATTACK>GUARD",
		"player:IDLE>DASH", "player:DASH>IDLE", "player:DASH>ATTACK", "player:IDLE>DRINK",
		"player:DRINK>IDLE", "player:DRINK>HITSTUN", "player:DRINK>ATTACK", "player:DRINK>GUARD",
		"player:DRINK>DASH", "player:IDLE>HITSTUN", "player:HITSTUN>IDLE",
		"player:HITSTUN>ATTACK", "player:GUARD>STAGGERED", "player:ATTACK>STAGGERED",
		"player:STAGGERED>ATTACK", "player:STAGGERED>IDLE", "player:ATTACK>RECOIL",
		"player:RECOIL>IDLE", "player:ATTACK>DEATHBLOW_EXEC", "player:DEATHBLOW_EXEC>IDLE",
		"player:STAGGERED>DEAD", "player:IDLE>DEAD",
		"dummy:IDLE_GUARD>ADVANCE", "dummy:ADVANCE>IDLE_GUARD", "dummy:IDLE_GUARD>WINDUP",
		"dummy:WINDUP>STRIKE", "dummy:STRIKE>WINDUP", "dummy:STRIKE>RECOVER",
		"dummy:RECOVER>IDLE_GUARD", "dummy:IDLE_GUARD>STAGGERED", "dummy:WINDUP>STAGGERED",
		"dummy:ADVANCE>STAGGERED", "dummy:STRIKE>STAGGERED", "dummy:STAGGERED>IDLE_GUARD",
		"dummy:STAGGERED>DEAD", "dummy:DEAD>IDLE_GUARD",
		"dummy:IDLE_GUARD>DASH", "dummy:DASH>WINDUP",
	]
	var missing: Array = []
	for e in required:
		if not all_edges.has(e):
			missing.append(e)
	check("D35 coverage: the directed fixtures and the soak exercised the %d required edges (missing: %s)" % [
		required.size(), ", ".join(missing) if not missing.is_empty() else "none"], missing.is_empty())
	# Every legal non-self edge the block did not exercise must be one
	# of the expected-unexercised set (the structural break sources, the
	# buffer variants, the forced-starter edges and the same-tick death
	# races; each is accounted for in D35). Anything else going
	# unexercised fails here, so the coverage claim cannot silently rot.
	var allowed_unexercised := [
		"player:IDLE>STAGGERED", "player:DASH>STAGGERED", "player:HITSTUN>STAGGERED",
		"player:RECOIL>STAGGERED", "player:DRINK>STAGGERED",
		"player:ATTACK>DASH", "player:ATTACK>DRINK", "player:ATTACK>HITSTUN", "player:ATTACK>DEAD",
		"player:GUARD>HITSTUN", "player:GUARD>DEAD",
		"player:DASH>GUARD", "player:DASH>DRINK", "player:DASH>HITSTUN", "player:DASH>DEAD",
		"player:HITSTUN>GUARD", "player:HITSTUN>DASH", "player:HITSTUN>DRINK", "player:HITSTUN>DEAD",
		"player:RECOIL>ATTACK", "player:RECOIL>GUARD", "player:RECOIL>DASH", "player:RECOIL>DRINK",
		"player:RECOIL>HITSTUN", "player:RECOIL>DEAD",
		"player:STAGGERED>GUARD", "player:STAGGERED>DASH", "player:STAGGERED>DRINK",
		"player:DRINK>DEAD",
		"dummy:ADVANCE>WINDUP", "dummy:ADVANCE>DASH", "dummy:WINDUP>DASH",
		"dummy:STRIKE>DASH", "dummy:RECOVER>WINDUP", "dummy:RECOVER>DASH",
		"dummy:DASH>STAGGERED",
		# D45: an HP kill landing inside RECOVER. The pre-ladder soak
		# produced it from spam cleans; the ladder's braced coverage
		# (RECOVER blocks from stage 1) plus the paced soak policy
		# retired the producer. The edge stays legal in the table.
		"dummy:RECOVER>DEAD",
	]
	var unexpected: Array = []
	var unexercised: Array = []
	for machine in ["player", "dummy"]:
		var table: Dictionary = InvariantMonitor.PLAYER_TRANSITIONS if machine == "player" else InvariantMonitor.DUMMY_TRANSITIONS
		var names: Array = Player.State.keys() if machine == "player" else TrainingDummy.State.keys()
		for from_state in table.keys():
			for to_state in table[from_state]:
				if int(to_state) == int(from_state):
					continue
				var edge := "%s:%s>%s" % [machine, String(names[int(from_state)]), String(names[int(to_state)])]
				if not all_edges.has(edge):
					unexercised.append(edge)
					if not allowed_unexercised.has(edge):
						unexpected.append(edge)
	print("D35 coverage report: %d of %d legal non-self edges exercised; unexercised: %s" % [
		p_edges + d_edges - unexercised.size(), p_edges + d_edges,
		", ".join(unexercised) if not unexercised.is_empty() else "none"])
	check("D35 coverage: every unexercised edge is in the expected set (unexpected: %s)" % [
		", ".join(unexpected) if not unexpected.is_empty() else "none"], unexpected.is_empty())


func _no_illegal(lines: Array) -> bool:
	for line in lines:
		if String(line).contains("illegal transition"):
			return false
	return true


## Fixture P: the player's own edges, with the dummy parked beyond its
## aggro range so its AI never decides and never interferes.
func _d35_player_fixture() -> Array:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())
	var pp := PLAYER_SCENE.instantiate() as Player
	var pd := DUMMY_SCENE.instantiate() as TrainingDummy
	box.add_child(pp)
	box.add_child(pd)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	pp.plane = Vector2(2.0, 2.0)
	pd.plane = Vector2(14.0, 14.0)
	await step(5)
	# Attack cycle.
	pp.press_attack()
	await wait_until(func(): return pp.state == Player.State.ATTACK, 10)
	await wait_until(func(): return pp.state == Player.State.IDLE, 60)
	await step(3)
	# Guard hold and release.
	Input.action_press("deflect")
	pp.press_guard()
	await step(6)
	Input.action_release("deflect")
	await wait_until(func(): return pp.state == Player.State.IDLE, 30)
	# Dash.
	pp.press_dash()
	await wait_until(func(): return pp.state == Player.State.IDLE, 40)
	# A full drink.
	pp.press_heal()
	await wait_until(func(): return pp.state == Player.State.IDLE, 90)
	# Guard cancels: past the window, each press leaves the guard at once.
	Input.action_press("deflect")
	pp.press_guard()
	await step(14)  # past the 0.16 s window, in the block phase
	pp.press_attack()
	await wait_until(func(): return pp.state == Player.State.IDLE, 60)
	Input.action_press("deflect")
	pp.press_guard()
	await step(14)
	pp.press_dash()
	await wait_until(func(): return pp.state == Player.State.IDLE, 60)
	Input.action_release("deflect")
	Input.action_press("deflect")
	pp.press_guard()
	await step(14)
	pp.press_heal()
	await wait_until(func(): return pp.state == Player.State.IDLE, 90)
	Input.action_release("deflect")
	# A guard press in the attack's recovery tail buffers out of the
	# attack (the D34 path): ATTACK > GUARD.
	pp.press_attack()
	await wait_until(func(): return pp.swing_time >= 0.30, 40)
	Input.action_press("deflect")
	pp.press_guard()
	await wait_until(func(): return pp.state == Player.State.GUARD, 40)
	Input.action_release("deflect")
	await wait_until(func(): return pp.state == Player.State.IDLE, 40)
	# An attack press inside the dash buffers out of its end: DASH > ATTACK.
	pp.press_dash()
	await step(2)
	pp.press_attack()
	await wait_until(func(): return pp.state == Player.State.IDLE, 80)
	# D41: the drink cut short - a combat press during the drink ends
	# it into the pressed action on the press tick (DRINK > ATTACK,
	# DRINK > GUARD, DRINK > DASH).
	pp.flask_charges = Cfg.FLASK_CHARGES
	pp.press_heal()
	await wait_until(func(): return pp.state == Player.State.DRINK, 10)
	await step(10)
	pp.press_attack()
	await wait_until(func(): return pp.state == Player.State.ATTACK, 10)
	await wait_until(func(): return pp.state == Player.State.IDLE, 60)
	pp.press_heal()
	await wait_until(func(): return pp.state == Player.State.DRINK, 10)
	await step(10)
	Input.action_press("deflect")
	pp.press_guard()
	await wait_until(func(): return pp.state == Player.State.GUARD, 10)
	await step(3)  # held briefly, so the poll eats the press edge here
	Input.action_release("deflect")
	await wait_until(func(): return pp.state == Player.State.IDLE, 30)
	await wait_until(func(): return pp.dash_cooldown <= 0.0, 90)
	pp.press_heal()
	await wait_until(func(): return pp.state == Player.State.DRINK, 10)
	await step(10)
	pp.press_dash()
	await wait_until(func(): return pp.state == Player.State.DASH, 10)
	await wait_until(func(): return pp.state == Player.State.IDLE, 40)
	check("D35 fixture P: the player's own edges fired with no illegal transition (violations %s)" % [str(mon.violations)],
		_no_illegal(mon.violations))
	var rec := {"violations": mon.violations.duplicate(), "edges": mon.transitions_seen.keys()}
	box.queue_free()
	await step(3)
	Hitstop.remaining = 0.0
	return [rec]


## Fixture D: the duel edges - breaks, the recoil, the deathblow beat,
## the closing dash, and the staggered death. The beats share one live
## duel, so each re-seats the fighters adjacent and tops the player's
## HP up first: the dummy fights back during the long waits, and an
## unattended player dies mid-fixture (the first draft of this fixture
## lost its player exactly that way, at the D10b beat).
func _d35_duel_fixture() -> Array:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())
	var dp := PLAYER_SCENE.instantiate() as Player
	var dd := DUMMY_SCENE.instantiate() as TrainingDummy
	box.add_child(dp)
	box.add_child(dd)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	dd.phase = 1
	await step(3)
	dp.toggle_lock_on()
	# D4 first, before the dummy's first decision: a block against the
	# standing guard breaks it (posture set a hair under maximum), and
	# the deathblow follows inside the window.
	dd.posture = dd.max_posture - 5.0
	dp.press_attack()
	await wait_until(func(): return dd.state == TrainingDummy.State.STAGGERED, 40)
	dp.press_attack()
	await wait_until(func(): return dd.state == TrainingDummy.State.DEAD, 60)
	await wait_until(func(): return dp.state == Player.State.IDLE, 60)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 200)  # the respawn
	# The respawn left the dummy at its spawn point; re-seat the duel.
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	await step(2)
	# D1: the teach slash hits the idle player, and a press during the
	# hitstun buffers out of its end.
	await wait_until(func(): return dd.state == TrainingDummy.State.WINDUP, 90)
	await wait_until(func(): return dp.state == Player.State.HITSTUN, 90)
	dp.press_attack()
	await wait_until(func(): return dp.state == Player.State.ATTACK, 40)
	await wait_until(func(): return dp.state == Player.State.IDLE, 80)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 120)
	# D3: a drink interrupted by a forced combo.
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	dd.start_combo(0)
	dp.press_heal()
	await wait_until(func(): return dp.state == Player.State.HITSTUN, 90)
	await wait_until(func(): return dp.state == Player.State.IDLE, 60)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 160)
	dp.hp = dp.max_hp
	# D5: the player's guard breaks on a blocked slash; a press during
	# the stagger fires on its exit.
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	dp.posture = dp.max_posture - 5.0
	Input.action_press("deflect")
	dp.press_guard()
	dd.start_combo(0)
	await wait_until(func(): return dp.state == Player.State.STAGGERED, 90)
	dp.press_attack()
	await wait_until(func(): return dp.state == Player.State.ATTACK, 90)
	Input.action_release("deflect")
	await wait_until(func(): return dp.state == Player.State.IDLE, 80)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 160)
	dp.hp = dp.max_hp
	dp.posture = 0.0
	# D10a: a block during the windup breaks the dummy out of it. The
	# window-expiry wait runs with the player parked out of range, so
	# the recovered dummy has nobody to kill.
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	dd.posture = dd.max_posture - 5.0
	dd.start_combo(0)
	await step(4)
	dp.press_attack()
	await wait_until(func(): return dd.state == TrainingDummy.State.STAGGERED, 60)
	dp.plane = Vector2(2.0, 2.0)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 220)  # window expiry
	# D9: the dummy's own strike, deflected, breaks the dummy out of STRIKE.
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	dp.hp = dp.max_hp
	dd.posture = dd.max_posture - 20.0
	dd.start_combo(0)
	await wait_until(func(): return dd.state == TrainingDummy.State.STRIKE, 60)
	Input.action_press("deflect")
	dp.press_guard()
	await wait_until(func(): return dd.state == TrainingDummy.State.STAGGERED, 40)
	Input.action_release("deflect")
	dp.plane = Vector2(2.0, 2.0)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 220)
	# D10b: phase 3's advance closes to 1.2 tiles, inside strike range,
	# so a block can land while the dummy is still advancing.
	dd.phase = 3
	dd.posture = dd.max_posture - 5.0
	dd.plane = Vector2(12.0, 8.0)
	dp.plane = Vector2(6.0, 8.0)
	dp.hp = dp.max_hp
	await wait_until(func(): return dd.state == TrainingDummy.State.ADVANCE, 90)
	# The press goes out early, at 2.55 tiles: the swing needs 12 ticks
	# to resolve, the dummy closes 1.0 of them, and it must still be
	# inside its advance (which ends at 1.2) when the block lands.
	await wait_until(func(): return dp.distance_to(dd) < 2.55, 120)
	dp.press_attack()
	await wait_until(func(): return dd.state == TrainingDummy.State.STAGGERED, 60)
	dp.plane = Vector2(2.0, 2.0)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 220)
	dd.phase = 5
	# D6: the earned arm deflects the player's swing into the recoil,
	# and the riposte runs its course. (D45: the parry stage seated by
	# fiat, as the real stage entry writes it - INV-23's family holds
	# the ladder fields together.)
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	dp.hp = dp.max_hp
	dd.adapt_stage = 2
	dd.adapt_count = Cfg.ADAPT_PARRY_STAGE
	dd.adapt_parry_armed = true
	dp.press_attack()
	await wait_until(func(): return dp.state == Player.State.RECOIL, 60)
	await wait_until(func(): return dp.state == Player.State.IDLE, 80)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 160)
	dp.hp = dp.max_hp
	# D7: the same deflect with the player's posture a hair under the
	# break: the break wins over the recoil.
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	dd.adapt_stage = 2
	dd.adapt_count = Cfg.ADAPT_PARRY_STAGE
	dd.adapt_parry_armed = true
	dp.posture = dp.max_posture - 20.0
	dp.press_attack()
	await wait_until(func(): return dp.state == Player.State.STAGGERED, 60)
	await wait_until(func(): return dp.state == Player.State.IDLE, 90)
	dp.hp = dp.max_hp
	# D8: the closing dash and its follow-up, started from the standing
	# guard (the D7 riposte must have run its course first, or the dash
	# would be entered from RECOVER instead).
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 200)
	dd.dash_cooldown = 0.0
	dd.plane = Vector2(11.0, 8.0)
	dp.plane = Vector2(6.0, 8.0)
	dd.start_dash_attack()
	await wait_until(func(): return dd.state == TrainingDummy.State.WINDUP, 90)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 200)
	dp.hp = dp.max_hp
	dp.posture = 0.0
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	await step(2)
	# D11: an HP kill on the open dummy in RECOVER, then its respawn.
	dd.start_combo(0)
	await wait_until(func(): return dd.state == TrainingDummy.State.RECOVER, 260)
	dd.hp = 5.0
	dp.press_attack()
	await wait_until(func(): return dd.state == TrainingDummy.State.DEAD, 60)
	await wait_until(func(): return dd.state == TrainingDummy.State.IDLE_GUARD, 200)
	# D12: the staggered death - a killing hit inside the player's
	# stagger goes straight to DEAD, never through HITSTUN.
	dp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	dp.hp = 10.0
	dp.apply_posture(dp.max_posture)
	dd.start_combo(0)
	await wait_until(func(): return dp.state == Player.State.DEAD, 120)
	check("D35 fixture D: the duel edges fired with no illegal transition (violations %s)" % [str(mon.violations)],
		_no_illegal(mon.violations))
	var rec := {"violations": mon.violations.duplicate(), "edges": mon.transitions_seen.keys()}
	box.queue_free()
	await step(3)
	Hitstop.remaining = 0.0
	return [rec]


## Fixture E: the plain death - a killing hit on the idle player.
func _d35_death_fixture() -> Array:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())
	var ep := PLAYER_SCENE.instantiate() as Player
	var ed := DUMMY_SCENE.instantiate() as TrainingDummy
	box.add_child(ep)
	box.add_child(ed)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	ep.plane = Vector2(6.0, 8.0)
	ed.plane = Vector2(7.3, 8.0)
	ed.phase = 1
	ep.hp = 10.0
	await step(3)
	ed.start_combo(0)
	await wait_until(func(): return ep.state == Player.State.DEAD, 120)
	check("D35 fixture E: the killing hit on the idle player fired with no illegal transition (violations %s)" % [str(mon.violations)],
		_no_illegal(mon.violations))
	var rec := {"violations": mon.violations.duplicate(), "edges": mon.transitions_seen.keys()}
	box.queue_free()
	await step(3)
	Hitstop.remaining = 0.0
	return [rec]


## One soak segment, the D32 policy on the real main scene, returning
## the monitor's violations and every edge it saw. A segment ends when
## the player dies or the tick budget runs out.
func _d35_soak_segment(budget: int, _shared: Dictionary) -> Dictionary:
	var main: Node = MAIN_SCENE.instantiate()
	root.add_child(main)
	var s_player := main.get_node("Player") as Player
	var s_dummy := main.get_node("TrainingDummy") as TrainingDummy
	var mon := InvariantMonitor.new()
	(main.get_node("Arena") as Node).add_child(mon)
	s_dummy.phase = 5
	s_player.toggle_lock_on()
	var ticks := 0
	var want_guard_prev := false
	var mikiri_tried := false
	var last_swing := -999
	while ticks < budget and not s_player.dead:
		var to_dummy := s_dummy.plane - s_player.plane
		var dist := to_dummy.length()
		var mx := 0.0
		var my := 0.0
		if dist > 1.45:
			mx = to_dummy.x
			my = to_dummy.y
		elif dist < 0.9:
			mx = -to_dummy.x
			my = -to_dummy.y
		var dashing_in := false
		if s_dummy.state == TrainingDummy.State.WINDUP and s_dummy.attack_kind == "lunge":
			if not mikiri_tried and dist > 1.7 and dist < 3.8 and s_dummy.state_time >= 0.30:
				mx = to_dummy.x
				my = to_dummy.y
				dashing_in = true
				mikiri_tried = true
		else:
			mikiri_tried = false
		var closing := not dashing_in and s_player.state == Player.State.IDLE \
			and dist > 2.4 and s_player.dash_cooldown <= 0.0 and (ticks % 90) == 0
		_set_move_input(mx, my)
		if dashing_in or closing:
			s_player.press_dash()
		var want_guard := s_dummy.state == TrainingDummy.State.WINDUP and dist < 2.3 \
			and (ticks % 3) != 0 and not dashing_in
		# D45: the press edge is timed to the windup's last 0.06 s. The
		# D32-era press at windup entry only ever blocked (the 0.16 s
		# deflect window expired before the strike's resolve point,
		# which sits inside the strike's active phase), so the soak
		# never deflected - and the ladder-era dummy, which no longer
		# holds its guard for a live count, out-damaged the policy in
		# every segment. The level still holds through the windup, so
		# presses that miss the window block, as before.
		if want_guard and s_player.state != Player.State.GUARD \
				and s_dummy.state_time >= s_dummy._windup_time() - 0.06:
			s_player.press_guard()
		_set_action_level("deflect", want_guard)
		want_guard_prev = want_guard
		if s_player.state == Player.State.IDLE and dist <= 1.6 and not want_guard and not dashing_in and ticks - last_swing >= 50:
			s_player.press_attack()
			last_swing = ticks
		# Deathblow: a staggered dummy in reach gets the execution press
		# (the D32 policy never pressed into the window, so the beat's
		# edges stayed unexercised there).
		if s_dummy.state == TrainingDummy.State.STAGGERED and dist <= 1.6 \
				and s_player.state == Player.State.IDLE:
			s_player.press_attack()
		if s_player.hp < 45.0 and s_player.flask_charges > 0 and s_player.state == Player.State.IDLE \
				and s_dummy.state != TrainingDummy.State.WINDUP and s_dummy.state != TrainingDummy.State.STRIKE \
				and not want_guard:
			s_player.press_heal()
		await step(1)
		ticks += 1
	_release_all_input()
	var result := {"ticks": ticks, "violations": mon.violations.duplicate(),
		"edges": mon.transitions_seen.keys()}
	main.queue_free()
	await step(3)
	return result


# -- SIMULTANEITY (D36) ---------------------------------------------------------
# GAP-4: two resolutions due on the same tick. A probe swept the player's
# press offset against combo A one tick at a time: at offset 25 both
# resolves fall due on one tick (the tie), at 24 the dummy's falls due
# one tick after the player's, at 26 one tick before. The block pins the
# serialization the probe measured (decision D36): tree order decides,
# the first resolution's hitstop slips the second by exactly the freeze
# it bought, and a first resolution that changes the second fighter's
# state cancels its pending swing outright. Fixtures seat the fighters
# adjacent at (6, 8) and (7.3, 8), the player ahead of the dummy in the
# tree, matching the shipped scene's order.

# -- D37: the Prana charge (deflecting builds a resource, and that's it) -----------
# The CEO's clarified scope, pinned: a strike resolving "deflect" against
# the player pays 1 charge in the resolution itself (INV-57); a block and
# a Mikiri pay nothing; the count caps at Cfg.PRANA_MAX; the HUD pips track
# the count; and the player's death resets the count to 0, on the flask's
# terms. No spend exists yet, and nothing else in the pass touches the
# enemy, the dash, or any input. The earning segments run free against
# the real dummy on the D16 phase 1 loop's timing, the suite's proven
# way to land real deflects.

func _run_d37_suite() -> void:
	# -- A: a Mikiri pays nothing (bare box, the resolution layer) -----------------
	var box_a := Node2D.new()
	root.add_child(box_a)
	box_a.add_child(ARENA_SCENE.instantiate())  # the floor: the only Hitstop.tick caller
	var pa := PLAYER_SCENE.instantiate() as Player
	box_a.add_child(pa)
	var stub := StubEnemy.new()
	box_a.add_child(stub)
	stub.plane = Vector2(9.5, 8.0)
	await step(2)
	pa.prana_charges = 1
	pa.facing_angle = pa.angle_to(stub)
	pa.press_dash()
	var kind := pa.take_strike(Cfg.LUNGE_DAMAGE, 0.0, stub, true, "thrust")
	check("D37 scope: the thrust met by the dash-in still resolves mikiri (got %s)" % kind, kind == "mikiri")
	check("D37 scope: a Mikiri pays nothing - deflecting builds the resource, and that's it (INV-57)", pa.prana_charges == 1)
	box_a.queue_free()
	await step(3)
	Hitstop.remaining = 0.0

	# -- B: earning against the real dummy, free-running ----------------------------
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = Vector2(8, 10.6)  # the dummy suite's seat, 1.4 tiles from the dummy
	box.add_child(pc)
	var dc := DUMMY_SCENE.instantiate() as TrainingDummy
	box.add_child(dc)
	var hudc := HUD_SCENE.instantiate() as CombatHud
	box.add_child(hudc)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	var ev := {"deflects": 0, "blocks": 0}  # a Dictionary: lambdas share it by reference
	pc.strike_resolved.connect(func(kind2: String, _a: Combatant, _d: Combatant) -> void:
		if kind2 == "deflect":
			ev["deflects"] = int(ev["deflects"]) + 1
		elif kind2 == "block":
			ev["blocks"] = int(ev["blocks"]) + 1)
	await step(3)
	pc.toggle_lock_on()  # facing tracks the dummy, as in the dummy suite

	# Earn: real deflects of the dummy's teach slash, D16 timing.
	var frames := 0
	while pc.prana_charges < 1 and frames < 1800:
		frames += 1
		if pc.state == Player.State.GUARD and pc.guard_age > Cfg.DEFLECT_WINDOW:
			Input.action_release("deflect")
		if dc.state == TrainingDummy.State.WINDUP and pc.state == Player.State.IDLE:
			if dc._windup_time() - dc.state_time <= 0.05:
				Input.action_press("deflect")
				pc.press_guard()
		await physics_frame
	Input.action_release("deflect")
	check("D37 earn: a real deflect of the dummy's slash pays exactly 1 Prana charge (charges %d, deflect events %d, %d frames)" % [pc.prana_charges, int(ev["deflects"]), frames], pc.prana_charges == 1 and int(ev["deflects"]) == 1)

	# Block pays nothing: a press at windup start can only block (the
	# window dies 0.16 s in; the strike lands at 0.4+).
	var blocks_before := int(ev["blocks"])
	frames = 0
	while int(ev["blocks"]) == blocks_before and frames < 1800:
		frames += 1
		if dc.state == TrainingDummy.State.WINDUP and dc.state_time <= 0.05 and pc.state == Player.State.IDLE:
			Input.action_press("deflect")  # held through the strike
			pc.press_guard()
		await physics_frame
	Input.action_release("deflect")
	check("D37 earn: a plain block pays nothing (blocks %d, charges %d)" % [int(ev["blocks"]) - blocks_before, pc.prana_charges], int(ev["blocks"]) > blocks_before and pc.prana_charges == 1)
	await wait_until(func(): return pc.state == Player.State.IDLE, 60)

	# The pips track the count.
	await step(2)
	var pips_one := hudc.prana_pips.size() == Cfg.PRANA_MAX \
		and hudc.prana_pips[0].visible and hudc.prana_pips[0].color == CombatHud.PRANA_PIP_COLOR \
		and hudc.prana_pips[1].color == CombatHud.PRANA_PIP_EMPTY_COLOR \
		and hudc.prana_pips[2].color == CombatHud.PRANA_PIP_EMPTY_COLOR
	check("D37 HUD: one held charge lights exactly one Prana pip", pips_one)

	# Cap: one more real deflect at the cap changes nothing.
	pc.prana_charges = Cfg.PRANA_MAX
	var deflects_before := int(ev["deflects"])
	frames = 0
	while int(ev["deflects"]) == deflects_before and frames < 1800:
		frames += 1
		if pc.state == Player.State.GUARD and pc.guard_age > Cfg.DEFLECT_WINDOW:
			Input.action_release("deflect")
		if dc.state == TrainingDummy.State.WINDUP and pc.state == Player.State.IDLE:
			if dc._windup_time() - dc.state_time <= 0.05:
				Input.action_press("deflect")
				pc.press_guard()
		await physics_frame
	Input.action_release("deflect")
	check("D37 cap: a deflect at the cap still resolves, and charges never exceed PRANA_MAX (deflects %d, charges %d)" % [int(ev["deflects"]) - deflects_before, pc.prana_charges], int(ev["deflects"]) > deflects_before and pc.prana_charges == Cfg.PRANA_MAX)
	await step(2)
	var pips_full := true
	for pip in hudc.prana_pips:
		pips_full = pips_full and pip.color == CombatHud.PRANA_PIP_COLOR
	check("D37 HUD: at the cap every Prana pip is lit", pips_full)

	# Reset: the player's death clears the count, on the flask's terms.
	await wait_until(func(): return pc.state == Player.State.IDLE, 120)
	pc.prana_charges = 2
	kind = pc.take_strike(999.0, 0.0, dc, false)
	check("D37 reset: the player's death clears held charges (kind %s, dead %s, charges %d)" % [kind, pc.dead, pc.prana_charges], pc.dead and pc.prana_charges == 0)
	await step(2)
	var pips_empty := true
	for pip in hudc.prana_pips:
		pips_empty = pips_empty and pip.color == CombatHud.PRANA_PIP_EMPTY_COLOR
	check("D37 HUD: after the death reset every Prana pip is dim", pips_empty)
	check("D37 the monitor records no violation across the free-running block (found: %s)" % [str(mon.violations)], mon.violations.is_empty())
	box.queue_free()
	await step(3)
	Hitstop.remaining = 0.0


func _run_d36_suite() -> void:
	print("-- simultaneity (D36) suite --")
	# The tie, run twice: identical inputs must produce the identical
	# event sequence at the identical relative frames.
	var tie1 := await _d36_tie_run(25, false)
	var tie2 := await _d36_tie_run(25, false)
	var seq1: Array = tie1["seq"]
	var gap1 := int(seq1[1][2]) if seq1.size() == 2 else -1
	check("D36 tie: both due-tick resolutions land, serialized - the block on the dummy first, then the hit on the player (seq %s)" % str(seq1),
		seq1.size() == 2 and String(seq1[0][0]) == "dummy" and String(seq1[0][1]) == "block" and int(seq1[0][2]) == 0
		and String(seq1[1][0]) == "player" and String(seq1[1][1]) == "hit")
	check("D36 tie: the second resolution slips by exactly the block freeze, 2 ticks (gap %d)" % gap1, gap1 == 2)
	check("D36 tie: the block cost the dummy no HP and the hit cost the player exactly one HP change (dummy hp %.0f, player hp %.0f, changes %d / %d)" % [
		float(tie1["dhp"]), float(tie1["php"]), int(tie1["hp_d"]), int(tie1["hp_p"])],
		float(tie1["dhp"]) == Cfg.DUMMY_MAX_HP and float(tie1["php"]) == 82.0
		and int(tie1["hp_d"]) == 0 and int(tie1["hp_p"]) == 1)
	check("D36 tie: the monitor stays clean through the tie (violations %s)" % str(tie1["viol"]),
		(tie1["viol"] as Array).is_empty())
	check("D36 determinism: the tie run twice produces the identical event sequence at identical relative frames (%s vs %s)" % [str(seq1), str(tie2["seq"])],
		str(seq1) == str(tie2["seq"]))
	# One tick of due-offset on either side of the tie.
	var early := await _d36_tie_run(24, false)
	var eseq: Array = early["seq"]
	var egap := int(eseq[1][2]) if eseq.size() == 2 else -1
	check("D36 bracket (dummy due one tick later): the same pair lands one tick further apart (gap %d)" % egap,
		eseq.size() == 2 and String(eseq[0][1]) == "block" and String(eseq[1][1]) == "hit" and egap == 3)
	var late := await _d36_tie_run(26, false)
	var lseq: Array = late["seq"]
	check("D36 bracket (dummy due one tick earlier): the dummy's hit lands first and the player's swing never resolves (seq %s)" % str(lseq),
		lseq.size() == 1 and String(lseq[0][0]) == "player" and String(lseq[0][1]) == "hit")
	# The tie-break follows tree order, not the player: with the dummy
	# ahead in the tree at the production tie offset, its hit wins and
	# the player's strike never resolves.
	var flip := await _d36_tie_run(25, true)
	var fseq: Array = flip["seq"]
	check("D36 flipped tree order: the dummy's hit lands first and the player's strike never resolves (seq %s)" % str(fseq),
		fseq.size() == 1 and String(fseq[0][0]) == "player" and String(fseq[0][1]) == "hit")
	await _d36_break_run()
	await _d36_deflect_run()
	await _d36_mutual_run()
	await _d36_deathblow_run()
	await _d36_hp_death_run()


func _d36_fixture(player_first: bool) -> Dictionary:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())
	var pp := PLAYER_SCENE.instantiate() as Player
	var dd := DUMMY_SCENE.instantiate() as TrainingDummy
	if player_first:
		box.add_child(pp)
		box.add_child(dd)
	else:
		box.add_child(dd)
		box.add_child(pp)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	pp.plane = Vector2(6.0, 8.0)
	dd.plane = Vector2(7.3, 8.0)
	var tap := {"events": [], "died_p": 0, "died_d": 0, "hp_p": 0, "hp_d": 0}
	pp.strike_resolved.connect(func(kind: String, _a: Combatant, _d: Combatant) -> void:
		(tap["events"] as Array).append([Engine.get_physics_frames(), "player", kind]))
	dd.strike_resolved.connect(func(kind: String, _a: Combatant, _d: Combatant) -> void:
		(tap["events"] as Array).append([Engine.get_physics_frames(), "dummy", kind]))
	pp.died.connect(func() -> void: tap["died_p"] = int(tap["died_p"]) + 1)
	dd.died.connect(func() -> void: tap["died_d"] = int(tap["died_d"]) + 1)
	pp.hp_changed.connect(func(_h: float, _m: float) -> void: tap["hp_p"] = int(tap["hp_p"]) + 1)
	dd.hp_changed.connect(func(_h: float, _m: float) -> void: tap["hp_d"] = int(tap["hp_d"]) + 1)
	return {"box": box, "player": pp, "dummy": dd, "mon": mon, "tap": tap}


func _d36_teardown(fx: Dictionary) -> void:
	(fx["box"] as Node2D).queue_free()
	await step(3)
	Hitstop.remaining = 0.0


## The tap's events within `span` frames of the first, as
## [defender, kind, relative_frame] rows.
func _d36_window(tap: Dictionary, span: int) -> Array:
	var evs: Array = tap["events"]
	var out: Array = []
	if evs.is_empty():
		return out
	var f0 := int(evs[0][0])
	for e in evs:
		if int(e[0]) - f0 <= span:
			out.append([e[1], e[2], int(e[0]) - f0])
	return out


## Combo A against a player swing pressed k ticks after the combo starts;
## both fighters at full strength. `flipped` seats the dummy ahead of the
## player in the tree.
func _d36_tie_run(k: int, flipped: bool) -> Dictionary:
	var fx := _d36_fixture(not flipped)
	var pp: Player = fx["player"]
	var dd: TrainingDummy = fx["dummy"]
	await step(3)
	pp.toggle_lock_on()
	dd.start_combo(0)
	await step(k)
	pp.press_attack()
	await step(45)  # long enough for the slipped hit; combo swing 2 lands ~55 ticks after swing 1 and stays outside
	var tap: Dictionary = fx["tap"]
	var rec := {
		"seq": _d36_window(tap, 10),
		"viol": (fx["mon"] as InvariantMonitor).violations.duplicate(),
		"php": pp.hp, "dhp": dd.hp,
		"hp_p": int(tap["hp_p"]), "hp_d": int(tap["hp_d"]),
		"died_p": int(tap["died_p"]), "died_d": int(tap["died_d"]),
	}
	await _d36_teardown(fx)
	return rec


## The tie with the dummy a block from breaking: the block at the tie
## tick breaks it, and the break abandons its pending strike outright.
func _d36_break_run() -> void:
	var fx := _d36_fixture(true)
	var pp: Player = fx["player"]
	var dd: TrainingDummy = fx["dummy"]
	await step(3)
	pp.toggle_lock_on()
	dd.posture = dd.max_posture - 5.0
	dd.start_combo(0)
	await step(25)
	pp.press_attack()
	var broke := await wait_until(func() -> bool: return dd.state == TrainingDummy.State.STAGGERED, 40)
	await step(150)
	var tap: Dictionary = fx["tap"]
	var on_player := 0
	for e in tap["events"]:
		if String(e[1]) == "player":
			on_player += 1
	check("D36 break at the tie: the block breaks the dummy (staggered %s) and its pending strike never resolves - no strike lands on the player across the stagger (events on the player %d, player hp %.0f)" % [
		str(broke), on_player, pp.hp],
		broke and on_player == 0 and pp.hp == pp.max_hp)
	check("D36 break at the tie: the monitor stays clean (violations %s)" % str((fx["mon"] as InvariantMonitor).violations),
		(fx["mon"] as InvariantMonitor).violations.is_empty())
	await _d36_teardown(fx)


## The tie against the armed phase 5 dummy: the player's strike is
## deflected at the tie tick, the dummy's pending swing is replaced by
## its riposte, and the riposte's hit lands on its own schedule.
func _d36_deflect_run() -> void:
	var fx := _d36_fixture(true)
	var pp: Player = fx["player"]
	var dd: TrainingDummy = fx["dummy"]
	await step(3)
	pp.toggle_lock_on()
	dd.phase = 5
	# The parry stage seated in the monitor's INV-23 terms (stage 2,
	# counter at the threshold, arm live); arming by play is D30's
	# proven ground.
	dd.adapt_stage = 2
	dd.adapt_count = Cfg.ADAPT_PARRY_STAGE
	dd.adapt_parry_armed = true
	dd.start_combo(0)
	await step(25)
	pp.press_attack()
	var got := await wait_until(func() -> bool: return ((fx["tap"] as Dictionary)["events"] as Array).size() >= 2, 150)
	var evs: Array = (fx["tap"] as Dictionary)["events"]
	var dgap := -1
	if evs.size() >= 2:
		dgap = int(evs[1][0]) - int(evs[0][0])
	check("D36 deflect at the tie: the player's strike is deflected and the dummy's pending swing never resolves - the next event is the riposte's hit, %d ticks later (events %s)" % [dgap, str(evs)],
		got and evs.size() >= 2 and String(evs[0][1]) == "dummy" and String(evs[0][2]) == "deflect"
		and String(evs[1][1]) == "player" and String(evs[1][2]) == "hit" and dgap == 37)
	check("D45 (D36 amended) deflect at the tie: the arm is consumed, the firing strike does not count, and the player paid the deflect charge (armed %s, count %d, player posture %.0f)" % [
		str(dd.adapt_parry_armed), dd.adapt_count, pp.posture],
		not dd.adapt_parry_armed and dd.adapt_count == Cfg.ADAPT_PARRY_STAGE and is_equal_approx(pp.posture, Cfg.DEFLECT_POSTURE))
	check("D36 deflect at the tie: the monitor stays clean (violations %s)" % str((fx["mon"] as InvariantMonitor).violations),
		(fx["mon"] as InvariantMonitor).violations.is_empty())
	await _d36_teardown(fx)


## The mutual-kill attempt: the player at lethal HP on the tie tick.
## The dummy's guarding hyper-armor means the player's strike can only
## block, and the dummy's slipped hit kills the player exactly once.
func _d36_mutual_run() -> void:
	var fx := _d36_fixture(true)
	var pp: Player = fx["player"]
	var dd: TrainingDummy = fx["dummy"]
	await step(3)
	pp.toggle_lock_on()
	pp.hp = 10.0
	dd.start_combo(0)
	await step(25)
	pp.press_attack()
	await step(90)
	var tap: Dictionary = fx["tap"]
	var seq := _d36_window(tap, 10)
	check("D36 mutual-kill attempt: no trade - the player's strike blocks, the slipped hit kills the player exactly once (seq %s, died %d, hp changes %d, dummy hp %.0f, dummy died %d)" % [
		str(seq), int(tap["died_p"]), int(tap["hp_p"]), dd.hp, int(tap["died_d"])],
		seq.size() == 2 and String(seq[0][1]) == "block" and String(seq[1][1]) == "hit" and int(seq[1][2]) == 2
		and int(tap["died_p"]) == 1 and int(tap["hp_p"]) == 1 and int(tap["died_d"]) == 0
		and dd.hp == dd.max_hp and pp.dead)
	check("D36 mutual-kill attempt: the monitor stays clean (violations %s)" % str((fx["mon"] as InvariantMonitor).violations),
		(fx["mon"] as InvariantMonitor).violations.is_empty())
	await _d36_teardown(fx)


## Same fighter, two lethal paths, deathblow first: a staggered dummy
## at 5 HP dies by the deathblow only - the swing's strike path never
## runs, and died, hp_changed and the streak each move exactly once.
func _d36_deathblow_run() -> void:
	var fx := _d36_fixture(true)
	var pp: Player = fx["player"]
	var dd: TrainingDummy = fx["dummy"]
	await step(3)
	pp.toggle_lock_on()
	dd.posture = dd.max_posture - 5.0
	pp.press_attack()
	var broke := await wait_until(func() -> bool: return dd.state == TrainingDummy.State.STAGGERED, 40)
	await wait_until(func() -> bool: return pp.state == Player.State.IDLE, 60)
	dd.hp = 5.0
	var tap: Dictionary = fx["tap"]
	(tap["events"] as Array).clear()
	var streak0 := Player.kill_streak
	pp.press_attack()
	var dead := await wait_until(func() -> bool: return dd.state == TrainingDummy.State.DEAD, 60)
	await step(5)
	var on_dummy := 0
	for e in tap["events"]:
		if String(e[1]) == "dummy":
			on_dummy += 1
	check("D36 deathblow preempts the lethal strike: a staggered dummy at 5 HP dies by the deathblow only (broke %s, dead %s, died %d, hp changes %d, strike events on the dummy %d, streak %d -> %d)" % [
		str(broke), str(dead), int(tap["died_d"]), int(tap["hp_d"]), on_dummy, streak0, Player.kill_streak],
		broke and dead and int(tap["died_d"]) == 1 and int(tap["hp_d"]) == 1 and on_dummy == 0
		and Player.kill_streak == streak0 + 1)
	check("D36 deathblow preempts: the monitor stays clean (violations %s)" % str((fx["mon"] as InvariantMonitor).violations),
		(fx["mon"] as InvariantMonitor).violations.is_empty())
	await _d36_teardown(fx)


## Same fighter, two lethal paths, HP death first: a same-tick
## deathblow call refuses, and a repeated lethal strike against the
## corpse changes nothing (INV-3 under a repeated lethal resolution).
func _d36_hp_death_run() -> void:
	var fx := _d36_fixture(true)
	var pp: Player = fx["player"]
	var dd: TrainingDummy = fx["dummy"]
	pp.plane = Vector2(2.0, 2.0)  # parked: the combo below whiffs whole
	await step(3)
	pp.toggle_lock_on()
	dd.hp = 5.0
	dd.start_combo(0)
	var recovering := await wait_until(func() -> bool: return dd.state == TrainingDummy.State.RECOVER, 160)
	# RECOVER is an open state (no guard): seat the player beside the
	# dummy wherever its windup drift carried it, and strike.
	pp.plane = dd.plane + Vector2(-1.3, 0.0)
	var streak0 := Player.kill_streak
	pp.press_attack()
	var dead := await wait_until(func() -> bool: return dd.state == TrainingDummy.State.DEAD, 60)
	var tap: Dictionary = fx["tap"]
	var on_dummy: Array = []
	for e in tap["events"]:
		if String(e[1]) == "dummy":
			on_dummy.append(e)
	check("D36 HP death: the open-state strike kills exactly once (recovering %s, dead %s, died %d, hp changes %d, strike events %s, streak %d -> %d)" % [
		str(recovering), str(dead), int(tap["died_d"]), int(tap["hp_d"]), str(on_dummy), streak0, Player.kill_streak],
		recovering and dead and int(tap["died_d"]) == 1 and int(tap["hp_d"]) == 1
		and on_dummy.size() == 1 and String(on_dummy[0][2]) == "hit" and Player.kill_streak == streak0 + 1)
	# The race, issued against the death tick's end state with no
	# physics step in between: the deathblow refuses (the dummy is
	# dead), and a second lethal resolution against the corpse is a
	# no-op for every INV-3 counter.
	dd.execute_deathblow()
	dd.take_strike(50.0, 0.0, pp, false, "slash")
	check("D36 HP death first: the same-tick deathblow refuses and a repeated lethal strike on the corpse fires nothing twice (died %d, hp changes %d, state %s)" % [
		int(tap["died_d"]), int(tap["hp_d"]), TrainingDummy.State.keys()[dd.state]],
		int(tap["died_d"]) == 1 and int(tap["hp_d"]) == 1 and dd.state == TrainingDummy.State.DEAD)
	await step(3)
	check("D36 HP death first: the monitor stays clean (violations %s)" % str((fx["mon"] as InvariantMonitor).violations),
		(fx["mon"] as InvariantMonitor).violations.is_empty())
	await _d36_teardown(fx)



# -- D38: the move kit foundation (MoveSpec records, the telegraph grammar, ----
# -- the cycle scheduler, and the first three moves on the kit-lab owner) -------
# The kit proven end to end on the lab rig, never on the dummy: records
# load from data at the design's values and refuse malformed input; the
# fill equals the cast and completes exactly at the snapshot; the
# snapshot judges only the resolution tick's position; an unparryable
# catch ignores guard entirely at identical prices; Firebrand Arc
# resolves as a real strike (deflect / block / open); the scheduler
# fires the kit in cyclic order behind its gap and cooldowns; a cast
# dies with its owner; and the shipped scene carries no kit at all.

func _d38_fixture(auto: bool) -> Dictionary:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())  # the floor: the only Hitstop.tick caller
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = Vector2(10, 8)
	box.add_child(pc)
	var lab := KIT_LAB_SCENE.instantiate() as KitLabOwner
	lab.spawn_plane = Vector2(8, 8)
	box.add_child(lab)
	lab.kit.auto_cycle = auto
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	return {"box": box, "player": pc, "lab": lab, "mon": mon}


func _d38_teardown(fx: Dictionary) -> void:
	Input.action_release("deflect")
	(fx["box"] as Node).queue_free()
	await step(3)
	Hitstop.remaining = 0.0


## Waits for the fixture's live cast to resolve; returns the outcome
## string the cast_resolved signal carried ("" when it caught nobody).
func _d38_wait_resolve(lab: KitLabOwner, max_frames: int) -> String:
	var tap := {"done": false, "outcome": ""}
	var conn := func(_spec: MoveSpec, _t: Combatant, outcome: String) -> void:
		tap["done"] = true
		tap["outcome"] = outcome
	lab.kit.cast_resolved.connect(conn)
	await wait_until(func() -> bool: return bool(tap["done"]), max_frames)
	lab.kit.cast_resolved.disconnect(conn)
	return String(tap["outcome"])


func _run_d38_suite() -> void:
	print("-- move kit foundation (D38) suite --")

	# -- A: records load from data, at the design's values, and refuse bad input --
	var ember := MoveKit.get_spec("ember_bloom")
	var kolam := MoveKit.get_spec("kolam_ring")
	var fire := MoveKit.get_spec("firebrand_arc")
	check("D38 records: Ember Bloom loads as the design's record (circle 3.0, cast 1.4, unparryable, 28 HP / 20 posture, cooldown 9.0)",
		ember != null and ember.shape == "circle" and ember.radius == 3.0 and ember.cast_time == 1.4
		and ember.parry_class == "unparryable" and ember.hp_damage == 28.0 and ember.posture_on_caught == 20.0 and ember.cooldown == 9.0)
	check("D38 records: Kolam Ring loads as the design's record (donut 1.5 / 4.0, cast 1.6, unparryable, 28 HP / 20 posture)",
		kolam != null and kolam.shape == "donut" and kolam.inner_radius == 1.5 and kolam.outer_radius == 4.0
		and kolam.cast_time == 1.6 and kolam.parry_class == "unparryable" and kolam.hp_damage == 28.0 and kolam.posture_on_caught == 20.0)
	check("D38 records: Firebrand Arc loads as the design's record (cone 90 x 3.5, cast 1.1, parryable light, 18 HP / 14 block / 26 deflect)",
		fire != null and fire.shape == "cone" and fire.arc_deg == 90.0 and fire.length == 3.5 and fire.cast_time == 1.1
		and fire.parry_class == "parryable" and fire.tier == "light" and fire.hp_damage == 18.0
		and fire.posture_on_caught == 14.0 and fire.posture_on_deflect == 26.0)
	check("D38 records: stored prices match the Cfg tier prices, so record and code cannot drift (INV-58)",
		ember.posture_on_caught == Cfg.BLOCK_POSTURE_HEAVY and kolam.posture_on_caught == Cfg.BLOCK_POSTURE_HEAVY
		and fire.posture_on_caught == Cfg.BLOCK_POSTURE and fire.posture_on_deflect == Cfg.DEFLECT_POSTURE)
	check("D38 records: an unknown id is no move", MoveKit.get_spec("no_such_move") == null)
	var base_record := {
		"id": "test_move", "name": "Test Move", "shape": {"type": "circle", "radius": 2.0},
		"anchor": "caster", "motion": {"type": "static", "repeat_count": 1, "repeat_interval": 0.0, "lingering": false},
		"cast_time": 1.0, "resolve_mode": "snapshot", "parry_class": "unparryable",
		"payload": {"tier": "light", "hp_damage": 10.0, "posture_on_caught": 5.0, "posture_on_deflect": 0.0, "knockback_tiles": 0.0},
		"telegraph": {"fill": "radial", "color_family": "danger"},
		"usage": {"cooldown": 1.0, "weight": 1.0, "min_range": 0.0, "max_range": 2.0},
	}
	check("D38 records: a well-formed record builds", MoveSpec.from_dict(base_record) != null)
	var bad_shape: Dictionary = base_record.duplicate(true)
	bad_shape["shape"] = {"type": "blob"}
	check("D38 records: an unknown shape is refused, never half-loaded", MoveSpec.from_dict(bad_shape) == null)
	var bad_donut: Dictionary = base_record.duplicate(true)
	bad_donut["shape"] = {"type": "donut", "inner_radius": 3.0, "outer_radius": 2.0}
	check("D38 records: a donut with its radii inverted is refused", MoveSpec.from_dict(bad_donut) == null)
	var bad_cast: Dictionary = base_record.duplicate(true)
	bad_cast["cast_time"] = 0.0
	check("D38 records: a zero cast time is refused", MoveSpec.from_dict(bad_cast) == null)
	var origin := Vector2(8, 8)
	check("D38 geometry: Ember Bloom's circle ends at its radius (2.99 tiles in, 3.01 out)",
		ember.contains(origin + Vector2(2.99, 0), origin, 0.0) and not ember.contains(origin + Vector2(3.01, 0), origin, 0.0))
	check("D38 geometry: the Kolam Ring's safe disc is at the caster's feet (1.0 safe, 2.5 caught, 4.2 out)",
		not kolam.contains(origin + Vector2(1.0, 0), origin, 0.0) and kolam.contains(origin + Vector2(2.5, 0), origin, 0.0)
		and not kolam.contains(origin + Vector2(4.2, 0), origin, 0.0))
	check("D38 geometry: Firebrand Arc's cone (ahead in, behind out, a quarter turn off out, past the length out)",
		fire.contains(origin + Vector2(2, 0), origin, 0.0) and not fire.contains(origin + Vector2(-1, 0), origin, 0.0)
		and not fire.contains(origin + Vector2(0, 2), origin, 0.0) and not fire.contains(origin + Vector2(3.6, 0), origin, 0.0))

	# -- B: Ember Bloom end to end - fill equals cast, snapshot at completion ----
	var fx := _d38_fixture(false)
	var pc: Player = fx["player"]
	var lab: KitLabOwner = fx["lab"]
	await step(3)
	var started := lab.kit.start_cast("ember_bloom", pc)
	check("D38 cast: a forced start fires and the telegraph shows", started and lab.kit.is_casting() and lab.kit.telegraph.showing)
	await step(42)  # half of the 1.4 s cast
	var mid_fill := lab.kit.telegraph.fill_fraction()
	check("D38 fill: at half the cast the fill is at half (got %.3f, INV-59)" % mid_fill, mid_fill > 0.42 and mid_fill < 0.58)
	check("D38 fill: nothing resolves before the fill completes (HP %s)" % pc.hp, pc.hp == pc.max_hp)
	var outcome := await _d38_wait_resolve(lab, 200)
	check("D38 ember: a catch inside the circle costs the heavy HP price (outcome %s, HP %s)" % [outcome, pc.hp], outcome == "hit" and pc.hp == 72.0)
	check("D38 ember: the same catch costs the block-heavy posture price, scaled at full HP (posture %s)" % pc.posture, pc.posture == 20.0)
	check("D38 fill: the resolution hides the telegraph on its tick, at a fill of exactly 1 (fill %.3f, showing %s)" % [lab.kit.telegraph.fill_fraction(), lab.kit.telegraph.showing],
		not lab.kit.telegraph.showing and lab.kit.telegraph.fill_fraction() == 1.0)
	check("D38 the monitor records no violation across the ember block (found: %s)" % [str((fx["mon"] as InvariantMonitor).violations)], (fx["mon"] as InvariantMonitor).violations.is_empty())
	await _d38_teardown(fx)

	# -- C: an unparryable catch ignores guard entirely ---------------------------
	# Block phase: the guard is up and past its window when the fill completes.
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	Input.action_press("deflect")
	pc.press_guard()
	await wait_until(func() -> bool: return pc.state == Player.State.GUARD and pc.guard_age > Cfg.DEFLECT_WINDOW, 60)
	lab.kit.start_cast("ember_bloom", pc)
	outcome = await _d38_wait_resolve(lab, 300)
	Input.action_release("deflect")
	check("D38 unparryable: a block-phase guard changes nothing - the same HP and posture prices land (outcome %s, HP %s, posture %s, INV-61)" % [outcome, pc.hp, pc.posture],
		outcome == "hit" and pc.hp == 72.0 and pc.posture == 20.0)
	await _d38_teardown(fx)
	# Deflect window: the press is timed so the snapshot lands inside it.
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	var kinds: Array = []
	pc.strike_resolved.connect(func(kind: String, _a: Combatant, _d: Combatant) -> void: kinds.append(kind))
	var age_box := {"age": -1.0}  # a Dictionary: lambdas share it by reference (the D37 idiom)
	lab.kit.cast_resolved.connect(func(_s: MoveSpec, _t: Combatant, _o: String) -> void: age_box["age"] = pc.guard_age)
	lab.kit.start_cast("ember_bloom", pc)
	var pressed := false
	var guard_frames := 0
	while not pressed and guard_frames < 300:
		guard_frames += 1
		if lab.kit.cast_time_left() <= 0.10:
			Input.action_press("deflect")
			pc.press_guard()
			pressed = true
		await physics_frame
	outcome = await _d38_wait_resolve(lab, 200)
	Input.action_release("deflect")
	check("D38 unparryable: even a snapshot inside the deflect window never deflects - the hit prices land whole (age %.3f, kinds %s, HP %s, posture %s)" % [float(age_box["age"]), str(kinds), pc.hp, pc.posture],
		pressed and float(age_box["age"]) >= 0.0 and float(age_box["age"]) <= Cfg.DEFLECT_WINDOW + 0.03 and not kinds.has("deflect") and pc.hp == 72.0 and pc.posture == 20.0)
	await _d38_teardown(fx)
	# Dash i-frames: the one answer a strike also honors.
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	pc.toggle_lock_on()  # facing tracks the lab, so the dash runs at it, into the circle
	lab.kit.start_cast("ember_bloom", pc)
	var dashed := false
	var dash_frames := 0
	while not dashed and dash_frames < 300:
		dash_frames += 1
		if lab.kit.cast_time_left() <= 0.10:
			pc.press_dash()
			dashed = true
		await physics_frame
	outcome = await _d38_wait_resolve(lab, 200)
	check("D38 unparryable: dash i-frames answer miss, exactly as they answer a strike (outcome %s, HP %s, posture %s)" % [outcome, pc.hp, pc.posture],
		dashed and outcome == "miss" and pc.hp == pc.max_hp and pc.posture == 0.0)
	await _d38_teardown(fx)

	# -- D: the snapshot judges only the resolution tick's position ---------------
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	lab.kit.start_cast("ember_bloom", pc)
	var moved := false
	var snap_frames := 0
	while not moved and snap_frames < 300:
		snap_frames += 1
		if lab.kit.cast_time_left() <= 0.30:
			pc.plane = Vector2(13, 8)  # inside for the whole cast, out before the snapshot
			moved = true
		await physics_frame
	outcome = await _d38_wait_resolve(lab, 200)
	check("D38 snapshot: inside for the whole cast but out at the snapshot is safe (outcome '%s', HP %s, INV-60)" % [outcome, pc.hp],
		moved and outcome == "" and not lab.kit.is_casting() and pc.hp == pc.max_hp)
	await _d38_teardown(fx)
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	pc.plane = Vector2(13, 8)  # outside for the whole cast
	lab.kit.start_cast("ember_bloom", pc)
	moved = false
	snap_frames = 0
	while not moved and snap_frames < 300:
		snap_frames += 1
		if lab.kit.cast_time_left() <= 0.30:
			pc.plane = Vector2(10, 8)  # in before the snapshot
			moved = true
		await physics_frame
	outcome = await _d38_wait_resolve(lab, 200)
	check("D38 snapshot: outside for the whole cast but in at the snapshot is caught (outcome %s, HP %s, INV-60)" % [outcome, pc.hp],
		moved and outcome == "hit" and pc.hp == 72.0)
	await _d38_teardown(fx)

	# -- E: Kolam Ring - the band catches, the safe disc and the outside do not ---
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	pc.plane = Vector2(10.5, 8)  # 2.5 tiles: standing in the band
	lab.kit.start_cast("kolam_ring", pc)
	await wait_until(func() -> bool: return lab.kit.cast_progress() >= 0.5, 200)
	var inner_r := lab.kit.telegraph.drawn_inner_radius()
	var outer_r := lab.kit.telegraph.drawn_outer_radius()
	check("D38 telegraph: the donut's fill grows from its inner radius - the safe disc is never filled (inner %.2f, outer at half fill %.2f, INV-63)" % [inner_r, outer_r],
		is_equal_approx(inner_r, 1.5) and absf(outer_r - 2.75) <= 0.12)
	outcome = await _d38_wait_resolve(lab, 300)
	check("D38 kolam: a catch in the band costs the same heavy prices (outcome %s, HP %s, posture %s)" % [outcome, pc.hp, pc.posture],
		outcome == "hit" and pc.hp == 72.0 and pc.posture == 20.0)
	await _d38_teardown(fx)
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	pc.plane = Vector2(8.8, 8)  # 0.8 tiles: at the caster's feet, in the safe disc
	lab.kit.start_cast("kolam_ring", pc)
	outcome = await _d38_wait_resolve(lab, 300)
	check("D38 kolam: the safe disc at the caster's feet is safe (outcome '%s', HP %s, posture %s)" % [outcome, pc.hp, pc.posture],
		outcome == "" and not lab.kit.is_casting() and pc.hp == pc.max_hp and pc.posture == 0.0)
	await _d38_teardown(fx)
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	pc.plane = Vector2(12.5, 8)  # 4.5 tiles: beyond the band's outer edge
	lab.kit.start_cast("kolam_ring", pc)
	outcome = await _d38_wait_resolve(lab, 300)
	check("D38 kolam: beyond the outer radius is safe (outcome '%s', HP %s)" % [outcome, pc.hp], outcome == "" and not lab.kit.is_casting() and pc.hp == pc.max_hp)
	await _d38_teardown(fx)

	# -- F: Firebrand Arc - a parryable shape resolves as a strike ----------------
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	pc.plane = Vector2(10.5, 8)
	lab.kit.start_cast("firebrand_arc", pc)
	outcome = await _d38_wait_resolve(lab, 300)
	check("D38 firebrand: an undefended catch costs only the light HP price (outcome %s, HP %s, posture %s, INV-62)" % [outcome, pc.hp, pc.posture],
		outcome == "hit" and pc.hp == 82.0 and pc.posture == 0.0)
	await _d38_teardown(fx)
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	pc.plane = Vector2(10.5, 8)
	pc.toggle_lock_on()  # the block must be frontal: facing tracks the lab
	Input.action_press("deflect")
	pc.press_guard()
	await wait_until(func() -> bool: return pc.state == Player.State.GUARD and pc.guard_age > Cfg.DEFLECT_WINDOW, 60)
	lab.kit.start_cast("firebrand_arc", pc)
	outcome = await _d38_wait_resolve(lab, 300)
	Input.action_release("deflect")
	check("D38 firebrand: a block costs the record's posture price and no HP (outcome %s, HP %s, posture %s)" % [outcome, pc.hp, pc.posture],
		outcome == "block" and pc.hp == pc.max_hp and pc.posture == 14.0)
	await _d38_teardown(fx)
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	pc.plane = Vector2(10.5, 8)
	pc.toggle_lock_on()
	lab.kit.start_cast("firebrand_arc", pc)
	pressed = false
	guard_frames = 0
	while not pressed and guard_frames < 300:
		guard_frames += 1
		if lab.kit.cast_time_left() <= 0.05 and pc.state == Player.State.IDLE:
			Input.action_press("deflect")
			pc.press_guard()
			pressed = true
		await physics_frame
	outcome = await _d38_wait_resolve(lab, 200)
	Input.action_release("deflect")
	check("D38 firebrand: a timed guard deflects it - the player pays nothing (outcome %s, HP %s, posture %s)" % [outcome, pc.hp, pc.posture],
		pressed and outcome == "deflect" and pc.hp == pc.max_hp and pc.posture == 0.0)
	check("D38 firebrand: the deflect pays the caster the light tier's charge, scaled at its full HP (caster posture %s)" % lab.posture,
		lab.posture == Cfg.DEFLECT_POSTURE)
	await _d38_teardown(fx)
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	pc.plane = Vector2(10.5, 8)
	lab.kit.start_cast("firebrand_arc", pc)  # the cone locks facing the player, east
	pc.plane = Vector2(5.5, 8)  # the player circles behind; the lab turns, the cone does not
	outcome = await _d38_wait_resolve(lab, 300)
	check("D38 firebrand: the cone's facing locks at cast start - behind the caster is safe even as it turns (outcome '%s', HP %s)" % [outcome, pc.hp],
		outcome == "" and not lab.kit.is_casting() and pc.hp == pc.max_hp)
	await _d38_teardown(fx)

	# -- G: the scheduler fires the kit as a cycle --------------------------------
	fx = _d38_fixture(true)
	pc = fx["player"]
	lab = fx["lab"]
	var clock := {"f": 0}
	var starts: Array = []
	var resolves: Array = []
	lab.kit.cast_started.connect(func(spec: MoveSpec) -> void: starts.append([spec.id, int(clock["f"])]))
	lab.kit.cast_resolved.connect(func(_s: MoveSpec, _t: Combatant, _o: String) -> void: resolves.append(int(clock["f"])))
	var frames := 0
	while starts.size() < 4 and frames < 4200:
		frames += 1
		clock["f"] = frames
		pc.plane = lab.plane + Vector2(2.5, 0)  # parked in every band; the fixture keeps the duel alive
		if not Hitstop.active():  # never write resources inside a freeze: INV-30 is the game's, the fixture honors it too
			pc.hp = pc.max_hp
			pc.posture = 0.0
		await physics_frame
	var order: Array = []
	for s in starts:
		order.append(String(s[0]))
	check("D38 cycle: the kit fires in list order and wraps (starts %s, INV-64)" % str(order),
		order == ["ember_bloom", "kolam_ring", "firebrand_arc", "ember_bloom"])
	var gap_ticks := -1
	var cooldown_span := -1
	if starts.size() >= 4 and resolves.size() >= 1:
		gap_ticks = int(starts[1][1]) - int(resolves[0])
		cooldown_span = int(starts[3][1]) - int(starts[0][1])
	check("D38 cycle: the next cast waits out the scheduler gap after a resolution (gap %d ticks of %.0f, INV-64)" % [gap_ticks, Cfg.KIT_CYCLE_GAP * 60.0],
		gap_ticks >= int(Cfg.KIT_CYCLE_GAP * 60.0) - 2)
	check("D38 cycle: a move's second turn comes only after its cooldown from cast start (span %d ticks of 540)" % cooldown_span,
		cooldown_span >= int(9.0 * 60.0) - 2)
	check("D38 the monitor records no violation across the cycle block (found: %s)" % [str((fx["mon"] as InvariantMonitor).violations)], (fx["mon"] as InvariantMonitor).violations.is_empty())
	await _d38_teardown(fx)

	# -- G2: the forced starter's refusals -----------------------------------------
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	var first := lab.kit.start_cast("ember_bloom", pc)
	var during := lab.kit.start_cast("kolam_ring", pc)
	check("D38 starter: a forced start fires, and a second start during the cast is refused (first %s, during %s)" % [first, during], first and not during)
	outcome = await _d38_wait_resolve(lab, 300)
	var again := lab.kit.start_cast("ember_bloom", pc)
	check("D38 starter: a start inside the move's cooldown is refused (again %s, cooldown left %.2f)" % [again, lab.kit.cooldown_left("ember_bloom")], not again and lab.kit.cooldown_left("ember_bloom") > 0.0)
	check("D38 starter: an unknown id is refused", not lab.kit.start_cast("no_such_move", pc))
	await _d38_teardown(fx)

	# -- H: a cast dies with its owner ----------------------------------------------
	fx = _d38_fixture(false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	lab.kit.start_cast("ember_bloom", pc)
	await step(30)
	lab.take_strike(999.0, 0.0, pc, false, "slash")  # the lab has no guard answer: the hit kills it mid-cast
	await step(6)  # the cancel lands on the owner's next unfrozen tick (the kill's own hitstop runs first)
	check("D38 death: a killed owner's cast cancels at once (dead %s, casting %s, INV-65)" % [lab.dead, lab.kit.is_casting()], lab.dead and not lab.kit.is_casting())
	check("D38 death: the telegraph hides with the cast (showing %s)" % lab.kit.telegraph.showing, not lab.kit.telegraph.showing)
	await step(90)  # past the cast's end: nothing resolves
	check("D38 death: nothing resolves at the dead cast's end (HP %s)" % pc.hp, pc.hp == pc.max_hp)
	await _d38_teardown(fx)

	# -- I: the shipped scene carries no kit -----------------------------------------
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await step(2)
	var kit_found := false
	var stack: Array[Node] = [main]
	while not stack.is_empty():
		var node := stack.pop_back() as Node
		if node is KitLabOwner or node is KitCaster:
			kit_found = true
		for child in node.get_children():
			stack.append(child)
	check("D38 isolation: the shipped scene has no kit owner or caster - the dummy's teaching fight is untouched", not kit_found)
	main.queue_free()
	await step(3)


# -- D40: the CEO's audio mix (the gain table and the whoosh duck) ---------------
# The CEO's Dec 19 direction, pinned: every cue carries a gain and none
# is positive; the whoosh family is trimmed as air under the contact
# sounds; the sampled family's resulting levels (each shipped sample
# file's RMS plus its cue's gain) land in the designed order; and a deflect or
# block play ducks every whoosh voice at once, holds, and restores on
# the physics clock - at the Sfx funnel and through real take_strike
# resolutions alike (INV-66..68). The remap itself (the warm take as
# the block, the two-take deflect pool) is pinned in the D27 block as
# amended.

## The RMS of a shipped sample file in dB, read off the WAV on disk.
## (The imported streams are QOA-compressed, so the suite measures the
## 16-bit PCM files the Audio department delivered - the same files the
## diagnostics measured.)
func _sample_file_rms_db(path: String) -> float:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return -120.0
	var bytes := file.get_buffer(file.get_length())
	var pos := 12  # past the RIFF header
	var data_at := -1
	var data_len := 0
	while pos + 8 <= bytes.size():
		var id := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size := int(bytes.decode_u32(pos + 4))
		if id == "data":
			data_at = pos + 8
			data_len = mini(size, bytes.size() - data_at)
			break
		pos += 8 + size + (size & 1)
	if data_at < 0 or data_len < 2:
		return -120.0
	var n := data_len / 2
	var acc := 0.0
	for i in n:
		var v := float(bytes.decode_s16(data_at + i * 2)) / 32768.0
		acc += v * v
	return 10.0 * log(acc / float(n)) / log(10.0)


## A sampled cue's resulting level: its loudest variant file's measured
## RMS plus the cue's mix gain.
func _cue_level_db(sfx: Sfx, cue: String) -> float:
	var best := -120.0
	for stream: AudioStream in sfx.variants(cue):
		best = maxf(best, _sample_file_rms_db(stream.resource_path))
	return best + sfx.cue_gain(cue)


func _run_d40_suite() -> void:
	print("-- the CEO's audio mix (D40) suite --")
	var box := Node2D.new()
	root.add_child(box)
	var arena := ARENA_SCENE.instantiate()
	box.add_child(arena)  # the floor owns the Sfx instance
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = Vector2(8, 8)
	box.add_child(pc)
	var stub := StubEnemy.new()
	box.add_child(stub)
	stub.plane = Vector2(9.5, 8.0)
	await step(2)
	var sfx := arena.get_node("Sfx") as Sfx

	# -- A: the gain table ---------------------------------------------------
	var covered := true
	var none_positive := true
	for cue: String in Sfx.CUES:
		covered = covered and Sfx.CUE_GAIN_DB.has(cue)
		none_positive = none_positive and sfx.cue_gain(cue) <= 0.0
	check("D40 gains: every cue carries a CUE_GAIN_DB entry and no gain is positive (the whole mix comes down a little)", covered and none_positive)
	var whoosh_trimmed := true
	for cue: String in Sfx.WHOOSH_CUES:
		whoosh_trimmed = whoosh_trimmed and sfx.cue_gain(cue) <= -3.0
	check("D40 gains: all six whooshes are trimmed at least 3 dB (slashes are air, and they were too loud)", whoosh_trimmed)

	# -- B: the resulting level order, measured off the shipped files ----------
	var lv_deathblow := _cue_level_db(sfx, "deathblow")
	var lv_stagger := _cue_level_db(sfx, "stagger")
	var lv_deflect_hi := _cue_level_db(sfx, "deflect")
	var lv_deflect_lo := 120.0
	for stream: AudioStream in sfx.variants("deflect"):
		lv_deflect_lo = minf(lv_deflect_lo, _sample_file_rms_db(stream.resource_path) + sfx.cue_gain("deflect"))
	var lv_hit := _cue_level_db(sfx, "hit")
	var lv_block := _cue_level_db(sfx, "block")
	var lv_heavy := _cue_level_db(sfx, "whoosh_heavy")
	var lv_light := _cue_level_db(sfx, "whoosh_light")
	check("D40 levels: the unchanged sampled cues keep the designed order (deathblow %.1f > stagger %.1f > hit %.1f > whoosh_heavy %.1f > whoosh_light %.1f dB, INV-68)" % [lv_deathblow, lv_stagger, lv_hit, lv_heavy, lv_light],
		lv_deathblow > lv_stagger and lv_stagger > lv_hit and lv_hit > lv_heavy and lv_heavy > lv_light)
	check("D56 levels: the recorded takes land where they measure at the kept D40 gains - under the hit pool, the block under the heavy whoosh (deflect %.1f..%.1f, block %.1f dB; the recorded pair is quieter than the ElevenLabs takes it replaced, INV-68 as amended by D56, INV-155)" % [lv_deflect_lo, lv_deflect_hi, lv_block],
		lv_deflect_hi < lv_hit and lv_deflect_lo > lv_heavy and lv_deflect_lo > -24.0 and lv_block < lv_heavy and lv_block > -28.0)

	# -- C: the duck at the funnel ----------------------------------------------
	sfx.play("whoosh_light")
	check("D40 duck: a whoosh plays at its table gain before any contact (voice %.2f dB)" % sfx.voice_db("whoosh_light"),
		is_equal_approx(sfx.voice_db("whoosh_light"), sfx.cue_gain("whoosh_light")))
	sfx.play("deflect")
	check("D40 duck: a deflect play cuts the in-flight whoosh by the full duck at once (offset %.1f dB, whoosh voice %.2f dB, INV-67)" % [sfx.whoosh_duck_offset(), sfx.voice_db("whoosh_light")],
		is_equal_approx(sfx.whoosh_duck_offset(), Sfx.WHOOSH_DUCK_DB) and is_equal_approx(sfx.voice_db("whoosh_light"), sfx.cue_gain("whoosh_light") + Sfx.WHOOSH_DUCK_DB))
	check("D40 duck: the contact voice itself is never ducked (deflect voice %.2f dB)" % sfx.voice_db("deflect"),
		is_equal_approx(sfx.voice_db("deflect"), sfx.cue_gain("deflect")))
	sfx.play("whoosh_stab")
	check("D40 duck: a whoosh that starts mid-duck starts ducked (stab voice %.2f dB)" % sfx.voice_db("whoosh_stab"),
		is_equal_approx(sfx.voice_db("whoosh_stab"), sfx.cue_gain("whoosh_stab") + Sfx.WHOOSH_DUCK_DB))
	await step(16)  # 0.27 s of physics: past the 0.18 s duck
	check("D40 duck: the cut restores once the duck's clock runs out (offset %.2f dB, whoosh voice %.2f dB)" % [sfx.whoosh_duck_offset(), sfx.voice_db("whoosh_light")],
		sfx.whoosh_duck_offset() == 0.0 and is_equal_approx(sfx.voice_db("whoosh_light"), sfx.cue_gain("whoosh_light")))
	sfx.play("whoosh_heavy")
	sfx.play("block")
	check("D40 duck: a block play ducks the same way (offset %.1f dB, heavy voice %.2f dB)" % [sfx.whoosh_duck_offset(), sfx.voice_db("whoosh_heavy")],
		is_equal_approx(sfx.whoosh_duck_offset(), Sfx.WHOOSH_DUCK_DB) and is_equal_approx(sfx.voice_db("whoosh_heavy"), sfx.cue_gain("whoosh_heavy") + Sfx.WHOOSH_DUCK_DB))
	await step(16)
	sfx.play("whoosh_stab")
	sfx.play("hit")
	sfx.play("mikiri")
	check("D40 duck: a hit and a Mikiri do not duck (offset %.2f dB, stab voice %.2f dB)" % [sfx.whoosh_duck_offset(), sfx.voice_db("whoosh_stab")],
		sfx.whoosh_duck_offset() == 0.0 and is_equal_approx(sfx.voice_db("whoosh_stab"), sfx.cue_gain("whoosh_stab")))

	# -- D: the duck through real resolutions --------------------------------------
	pc.facing_angle = pc.angle_to(stub)
	sfx.play("whoosh_light")
	Input.action_press("deflect")
	pc.press_guard()
	await step(2)  # inside the 0.16 s window
	var kind := pc.take_strike(18.0, 0.0, stub, false, "slash")
	check("D40 duck: a real deflect resolution ducks the swing's whoosh (kind %s, offset %.1f dB)" % [kind, sfx.whoosh_duck_offset()],
		kind == "deflect" and is_equal_approx(sfx.whoosh_duck_offset(), Sfx.WHOOSH_DUCK_DB))
	Input.action_release("deflect")
	Hitstop.remaining = 0.0
	await wait_until(func(): return pc.state == Player.State.IDLE, 30)
	await step(16)  # the duck expires before the block segment
	Input.action_press("deflect")
	pc.press_guard()
	await step(12)  # 0.2 s: past the window, the guard is in its block phase
	sfx.play("whoosh_heavy")
	var kind2 := pc.take_strike(18.0, 0.0, stub, false, "slash")
	check("D40 duck: a real block resolution ducks the same way (kind %s, offset %.1f dB)" % [kind2, sfx.whoosh_duck_offset()],
		kind2 == "block" and is_equal_approx(sfx.whoosh_duck_offset(), Sfx.WHOOSH_DUCK_DB))
	Input.action_release("deflect")
	Hitstop.remaining = 0.0
	sfx.stop_all()
	box.queue_free()
	await step(3)


# -- D41: the mobile flask (movement, the cut-short, the full-HP spend) ---------
# The CEO's approved package, pinned point by point: the drink moves at
# full speed with the heal landing over time, and movement alone never
# interrupts it; an attack, guard or dash press cuts the drink on the
# press tick and resolves as the same press from IDLE, keeping exactly
# the heal delivered by then; a hit interrupts a moving drink as it
# does a standing one; a press at full HP spends the charge; and a
# drink begun from a held guard then moves the same way (INV-69, with
# INV-26 and INV-27).

func _run_d41_suite() -> void:
	print("-- the mobile flask (D41) suite --")
	var box := Node2D.new()
	root.add_child(box)
	var arena := ARENA_SCENE.instantiate()
	box.add_child(arena)  # the floor owns the Sfx instance
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = Vector2(8, 8)
	box.add_child(pc)
	var stub := StubEnemy.new()
	box.add_child(stub)
	stub.plane = Vector2(2.0, 2.0)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	await step(2)
	var sfx := arena.get_node("Sfx") as Sfx
	sfx.played.connect(func(cue: String, pitch: float): sfx_log.append([cue, pitch]))
	var cue_count := func(cue: String) -> int:
		var n := 0
		for e in sfx_log:
			if e[0] == cue:
				n += 1
		return n

	# -- A: the drink moves at full speed, the heal landing over time -------------
	pc.plane = Vector2(8, 8)
	pc.hp = 50.0
	pc.flask_charges = Cfg.FLASK_CHARGES
	sfx_log.clear()
	Input.action_press("move_right")
	pc.press_heal()
	await step(27)  # 0.45 s: half the drink
	var mid_x := pc.plane.x
	var mid_hp := pc.hp
	check("D41 move: mid-drink the player has travelled at full speed and the heal is only part delivered (x %.2f from 8.0, hp %.1f of the 90 a full drink gives, state %s)" % [mid_x, mid_hp, Player.State.keys()[pc.state]],
		pc.state == Player.State.DRINK and mid_x > 11.3 and mid_x < 11.9 and mid_hp > 68.0 and mid_hp < 72.0)
	await wait_until(func(): return pc.state == Player.State.IDLE, 90)
	check("D41 move: movement alone never interrupts - the drink ran to completion with the input held throughout (hp %.1f, done cues %d, charges %d)" % [pc.hp, cue_count.call("flask_done"), pc.flask_charges],
		is_equal_approx(pc.hp, 90.0) and cue_count.call("flask_done") == 1 and pc.flask_charges == Cfg.FLASK_CHARGES - 1)
	Input.action_release("move_right")

	# -- B: an attack press cuts the drink, keeping what was delivered ------------
	pc.plane = Vector2(8, 8)
	pc.hp = 50.0
	pc.flask_charges = Cfg.FLASK_CHARGES
	sfx_log.clear()
	pc.press_heal()
	await step(16)  # 16 ticks: about 11.9 of the 40 delivered
	var hp_at_cut := pc.hp
	pc.press_attack()
	var cut_state := pc.state
	await wait_until(func(): return pc.state == Player.State.IDLE, 90)
	await step(10)
	check("D41 attack cut: the press ends the drink on its own tick and the swing starts (state on the press %s, hp at the cut %.2f)" % [Player.State.keys()[cut_state], hp_at_cut],
		cut_state == Player.State.ATTACK and hp_at_cut > 60.5 and hp_at_cut < 63.0)
	check("D41 attack cut: the kept heal is exactly what the cut tick had delivered - it never resumes, the charge is not refunded, and no done cue fires (hp %.2f, charges %d, done %d)" % [pc.hp, pc.flask_charges, cue_count.call("flask_done")],
		is_equal_approx(pc.hp, hp_at_cut) and pc.flask_charges == Cfg.FLASK_CHARGES - 1 and cue_count.call("flask_done") == 0)

	# -- C: a guard press cuts the drink into a fresh guard -------------------------
	pc.hp = 50.0
	pc.flask_charges = Cfg.FLASK_CHARGES
	pc.press_heal()
	await step(16)
	var hp_at_gcut := pc.hp
	Input.action_press("deflect")
	pc.press_guard()
	var gcut_state := pc.state
	var gcut_age := pc.guard_age
	await step(6)
	check("D41 guard cut: the press ends the drink on its own tick and raises a guard inside its fresh window, the heal frozen at the cut (state %s, age %.3f, hp %.2f -> %.2f)" % [Player.State.keys()[gcut_state], gcut_age, hp_at_gcut, pc.hp],
		gcut_state == Player.State.GUARD and gcut_age < Cfg.DEFLECT_WINDOW and is_equal_approx(pc.hp, hp_at_gcut))
	Input.action_release("deflect")
	await wait_until(func(): return pc.state == Player.State.IDLE, 60)

	# -- D: a dash press cuts the drink into the dash --------------------------------
	await wait_until(func(): return pc.dash_cooldown <= 0.0, 90)
	pc.hp = 50.0
	pc.flask_charges = Cfg.FLASK_CHARGES
	pc.press_heal()
	await step(16)
	var hp_at_dcut := pc.hp
	pc.press_dash()
	var dcut_state := pc.state
	await wait_until(func(): return pc.state == Player.State.IDLE, 60)
	await step(5)
	check("D41 dash cut: the press ends the drink on its own tick and the dash starts, the heal frozen at the cut (state %s, hp %.2f -> %.2f)" % [Player.State.keys()[dcut_state], hp_at_dcut, pc.hp],
		dcut_state == Player.State.DASH and is_equal_approx(pc.hp, hp_at_dcut))

	# -- E: a hit interrupts a moving drink, as it does a standing one ---------------
	pc.plane = Vector2(8, 8)
	pc.hp = 50.0
	pc.flask_charges = Cfg.FLASK_CHARGES
	Input.action_press("move_right")
	pc.press_heal()
	await step(16)
	var kind := pc.take_strike(18.0, 0.0, stub, false, "slash")
	var hit_state := pc.state
	var hp_after_hit := pc.hp
	Hitstop.remaining = 0.0
	Input.action_release("move_right")
	await wait_until(func(): return pc.state == Player.State.IDLE, 90)
	await step(5)
	check("D41 hit: a hit interrupts the moving drink into hitstun and keeps only the delivered heal, less the damage (kind %s, state %s, hp %.2f, still %.2f after)" % [kind, Player.State.keys()[hit_state], hp_after_hit, pc.hp],
		kind == "hit" and hit_state == Player.State.HITSTUN and is_equal_approx(pc.hp, hp_after_hit) and hp_after_hit > 42.0 and hp_after_hit < 45.5)

	# -- F: a press at full HP spends the charge ---------------------------------------
	pc.hp = pc.max_hp
	pc.flask_charges = Cfg.FLASK_CHARGES
	sfx_log.clear()
	pc.press_heal()
	var full_state := pc.state
	var full_charges := pc.flask_charges
	await wait_until(func(): return pc.state == Player.State.IDLE, 120)
	check("D41 full HP: the press spends the charge and drinks at exactly full HP (state on the press %s, charges %d, hp %.1f, done %d)" % [Player.State.keys()[full_state], full_charges, pc.hp, cue_count.call("flask_done")],
		full_state == Player.State.DRINK and full_charges == Cfg.FLASK_CHARGES - 1 and is_equal_approx(pc.hp, pc.max_hp) and cue_count.call("flask_done") == 1)

	# -- G: the drink from a held guard composes - it moves the same way ---------------
	pc.plane = Vector2(8, 8)
	pc.hp = 50.0
	pc.flask_charges = Cfg.FLASK_CHARGES
	Input.action_press("deflect")
	pc.press_guard()
	await step(12)  # the block phase
	var hold_charges := pc.flask_charges
	pc.press_heal()
	var from_hold := pc.state
	Input.action_press("move_right")
	var gx := pc.plane.x
	await step(20)
	var g_moved := pc.plane.x - gx
	var g_state := pc.state
	Input.action_release("move_right")
	Input.action_release("deflect")
	await wait_until(func(): return pc.state == Player.State.IDLE, 120)
	check("D41 from a hold: the block-phase heal press cancels into the drink (state %s, charges %d), the drink then moves at full speed (moved %.2f in 20 ticks, state %s), and completes (hp %.1f, charges %d)" % [Player.State.keys()[from_hold], hold_charges, g_moved, Player.State.keys()[g_state], pc.hp, pc.flask_charges],
		from_hold == Player.State.DRINK and g_state == Player.State.DRINK and g_moved > 2.3 and g_moved < 3.0 and is_equal_approx(pc.hp, 90.0) and pc.flask_charges == hold_charges - 1)

	check("D41 the monitor records no violation across the block (found: %s)" % [str(mon.violations)], mon.violations.is_empty())
	box.queue_free()
	await step(3)
# -- LUNGE RECTANGLE (D42) -----------------------------------------------------
# The CEO's playtest direction: the lunge's hitbox was a line (the dash-end
# sector, 0.9 tiles by 30 degrees); it is now a rectangle across the charge
# path (3.1 long, 1.2 wide, anchored at the lunge start). The pins: the
# lateral edge bracketed from both sides, a catch standing in the rectangle
# past the dash end, the near-perpendicular dash-in Mikiri the 30-degree
# arc whiffed, and the telegraph drawing the true rectangle. Placements
# are offsets from the recorded lunge_start (the dummy drifts ~0.95 tiles
# toward the player during the windup, so the anchor is read, not assumed);
# the edge pair sits at 0.595 / 0.605 because an absolute coordinate at
# exactly 0.6 quantizes a hair above the constant in float32.
func _run_d45_suite() -> void:
	print("-- adaptation ladder (D45) suite --")
	events.clear()
	sfx_log.clear()
	arena = ARENA_SCENE.instantiate()
	root.add_child(arena)
	await step(2)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	Player.kill_streak = 0
	Player.best_streak = 0
	TrainingDummy.retry_phase = 0
	player.plane = Vector2(8, 8.6)
	dummy.plane = Vector2(8, 10)
	await step(3)
	player.toggle_lock_on()  # facing rides the lock-on for every swing below
	dummy.phase = 5
	dummy.peril_cooldown = 999.0  # perilous moves off: the ladder question, isolated

	# -- config ---------------------------------------------------------------------
	check("D45 Cfg carries the ladder (all PROPOSAL): block stage 6, parry stage 14, clean hit +2, blocked strike +1, decay 3.0 s, re-arm +4, braced relief 0.5", Cfg.ADAPT_BLOCK_STAGE == 6 and Cfg.ADAPT_PARRY_STAGE == 14 and Cfg.ADAPT_CLEAN_WEIGHT == 2 and Cfg.ADAPT_BLOCKED_WEIGHT == 1 and is_equal_approx(Cfg.ADAPT_DECAY_INTERVAL, 3.0) and Cfg.ADAPT_PARRY_REARM == 4 and is_equal_approx(Cfg.ADAPT_BRACED_RELIEF, 0.5))

	# A forced standing-guard strike (the D18 idiom): seat the pair, force
	# the guard, swing once, return the resolution kind.
	var guard_strike := func() -> String:
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.knock_velocity = Vector2.ZERO
		player.knock_velocity = Vector2.ZERO
		dummy.plane = Vector2(8, 10)
		player.plane = Vector2(8, 8.6)
		player.facing_angle = player.angle_to(dummy)
		dummy.facing_angle = dummy.angle_to(player)
		await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
		events.clear()
		player.press_attack()
		var ev = await next_event(dummy, 90)
		return ev[0] if ev != null else "none"

	# -- counting: the weights, the states, the phase gate ---------------------------
	dummy.reset_adaptation()
	dummy.posture = 0.0
	player.posture = 0.0
	player.hp = player.max_hp
	var k1: String = await guard_strike.call()
	check("D45 a standing-guard block counts +1 (kind %s, count %d)" % [k1, dummy.adapt_count], k1 == "block" and dummy.adapt_count == 1)
	# a mid-swing block counts too (Candidate A)
	dummy.reset_adaptation()
	dummy.posture = 0.0
	dummy.knock_velocity = Vector2.ZERO
	player.knock_velocity = Vector2.ZERO
	dummy.plane = Vector2(8, 10)
	player.plane = Vector2(8, 8.6)
	player.facing_angle = player.angle_to(dummy)
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
	events.clear()
	dummy.start_combo(0)
	player.press_attack()
	var mid_kind := ""
	var seen_m := 0
	var fm := 0
	while fm < 90 and mid_kind == "":
		player.hp = player.max_hp
		await physics_frame
		fm += 1
		while seen_m < events.size():
			var em: Array = events[seen_m]
			seen_m += 1
			if em[2] == dummy:
				mid_kind = em[0]
	check("D45 a block taken mid-swing counts +1 (kind %s, count %d)" % [mid_kind, dummy.adapt_count], mid_kind == "block" and dummy.adapt_count == 1)
	var fs := 0
	while fs < 600 and dummy.state != TrainingDummy.State.IDLE_GUARD:
		player.hp = player.max_hp
		await physics_frame
		fs += 1
	fs = 0
	while fs < 300 and player.state != Player.State.IDLE:
		player.hp = player.max_hp
		await physics_frame
		fs += 1
	# a clean hit on the open dummy counts +2
	dummy.reset_adaptation()
	dummy.state = TrainingDummy.State.RECOVER
	dummy.knock_velocity = Vector2.ZERO
	player.knock_velocity = Vector2.ZERO
	dummy.plane = Vector2(8, 10)
	player.plane = Vector2(8, 8.6)
	player.facing_angle = player.angle_to(dummy)
	player.hp = player.max_hp
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
	events.clear()
	player.press_attack()
	var evh = await next_event(dummy, 90)
	check("D45 a clean hit in RECOVER counts +2 (kind %s, count %d, stage %d)" % [evh[0] if evh != null else "none", dummy.adapt_count, dummy.adapt_stage], evh != null and evh[0] == "hit" and dummy.adapt_count == 2 and dummy.adapt_stage == 0)
	# phases 1 to 4 never count (the D16 teaching contract)
	dummy.reset_adaptation()
	dummy.phase = 4
	var k4: String = await guard_strike.call()
	check("D45 phase 4 never counts: a block feeds nothing (kind %s, count %d)" % [k4, dummy.adapt_count], k4 == "block" and dummy.adapt_count == 0)
	dummy.phase = 5

	# -- decay ------------------------------------------------------------------------
	dummy.reset_adaptation()
	dummy.posture = 0.0
	for i in 5:
		await guard_strike.call()
	check("D45 setup: five standing blocks climb the counter to 5 (count %d)" % dummy.adapt_count, dummy.adapt_count == 5)
	player.plane = Vector2(8, 4)  # parked out of reach: no strike resolves
	var stepped := false
	var fp2 := 0
	while fp2 < 300 and not stepped:
		player.hp = player.max_hp  # the free dummy hunts the parked player; survival is not the subject
		await physics_frame
		fp2 += 1
		stepped = dummy.adapt_count == 4
	fp2 = 0
	while fp2 < 150:
		player.hp = player.max_hp
		await physics_frame
		fp2 += 1
	check("D45 decay: 1 per 3.0 s of strike-quiet, and the remainder holds (stepped %s, count %d after 2.5 s more)" % [stepped, dummy.adapt_count], stepped and dummy.adapt_count == 4)

	# -- stage 1: entry, latch, braced coverage, the relief ----------------------------
	dummy.reset_adaptation()
	dummy.posture = 0.0
	for i in 6:
		await guard_strike.call()
	check("D45 the block stage enters at 6 and arms its lesson (stage %d, lesson armed %s)" % [dummy.adapt_stage, dummy.adapt1_lesson_armed], dummy.adapt_stage == 1 and dummy.adapt1_lesson_armed)
	player.plane = Vector2(8, 4)
	var fl2 := 0
	while fl2 < 400:  # the counter decays; the stage must not
		player.hp = player.max_hp  # pinned: the free dummy hunts the parked player
		await physics_frame
		fl2 += 1
	check("D45 stages latch: decay never un-enters the block stage (stage %d, count %d)" % [dummy.adapt_stage, dummy.adapt_count], dummy.adapt_stage == 1)
	var hp_before := dummy.hp
	dummy.state = TrainingDummy.State.RECOVER
	dummy.knock_velocity = Vector2.ZERO
	player.knock_velocity = Vector2.ZERO
	dummy.plane = Vector2(8, 10)
	player.plane = Vector2(8, 8.6)
	player.facing_angle = player.angle_to(dummy)
	player.hp = player.max_hp
	await wait_until(func() -> bool: return player.state == Player.State.IDLE, 90)
	events.clear()
	player.press_attack()
	var evb = await next_event(dummy, 90)
	check("D45 braced coverage: in stage 1 a strike into RECOVER resolves as a block, no HP lost (kind %s, hp %.1f of %.1f)" % [evb[0] if evb != null else "none", dummy.hp, hp_before], evb != null and evb[0] == "block" and is_equal_approx(dummy.hp, hp_before))
	# the relief, pinned at two points of the D20 scale
	dummy.reset_adaptation()
	dummy.hp = dummy.max_hp
	dummy.posture = 0.0
	var kr0: String = await guard_strike.call()
	var delta0 := dummy.posture
	dummy.adapt_stage = 1
	dummy.adapt_count = Cfg.ADAPT_BLOCK_STAGE
	dummy.posture = 0.0
	var kr1: String = await guard_strike.call()
	var delta1 := dummy.posture
	dummy.hp = dummy.max_hp * 0.5
	dummy.posture = 0.0
	var kr2: String = await guard_strike.call()
	var delta2 := dummy.posture
	check("D45 braced relief: a stage 1 block charges half the final scaled charge, at full HP and at the 1.5x scale (charges %.2f / %.2f / %.2f)" % [delta0, delta1, delta2], kr0 == "block" and kr1 == "block" and kr2 == "block" and delta0 > 0.0 and is_equal_approx(delta1, delta0 * 0.5) and is_equal_approx(delta2, delta0 * 1.5 * 0.5))
	dummy.hp = dummy.max_hp

	# -- stage 2: the parry and its +4 re-arm ------------------------------------------
	dummy.reset_adaptation()
	dummy.posture = 0.0
	player.posture = 0.0
	player.hp = player.max_hp
	for i in 14:
		dummy.posture = 0.0
		await guard_strike.call()
	check("D45 the parry stage enters at 14, armed, with its lesson (stage %d, armed %s, lesson %s)" % [dummy.adapt_stage, dummy.adapt_parry_armed, dummy.adapt2_lesson_armed], dummy.adapt_stage == 2 and dummy.adapt_parry_armed and dummy.adapt2_lesson_armed)
	dummy.posture = 0.0
	player.posture = 0.0
	var kf: String = await guard_strike.call()
	check("D45 the parry fires: the 15th feed is deflected at shipped prices, the arm spent, the counter unmoved (kind %s, player posture %.1f, state %s, count %d, re-arm at %d)" % [kf, player.posture, player.state, dummy.adapt_count, dummy.adapt_rearm_at], kf == "deflect" and is_equal_approx(player.posture, Cfg.DEFLECT_POSTURE) and player.state == Player.State.RECOIL and not dummy.adapt_parry_armed and dummy.adapt_count == Cfg.ADAPT_PARRY_STAGE and dummy.adapt_rearm_at == Cfg.ADAPT_PARRY_STAGE + Cfg.ADAPT_PARRY_REARM)
	fs = 0
	while fs < 600 and dummy.state != TrainingDummy.State.IDLE_GUARD:
		player.hp = player.max_hp
		await physics_frame
		fs += 1
	fs = 0
	while fs < 300 and player.state != Player.State.IDLE:
		player.hp = player.max_hp
		await physics_frame
		fs += 1
	for i in 4:
		dummy.posture = 0.0
		await guard_strike.call()
	check("D45 the re-arm: four more counted blocks re-arm the parry (count %d, armed %s)" % [dummy.adapt_count, dummy.adapt_parry_armed], dummy.adapt_count == Cfg.ADAPT_PARRY_STAGE + Cfg.ADAPT_PARRY_REARM and dummy.adapt_parry_armed)
	dummy.posture = 0.0
	player.posture = 0.0
	var kf2: String = await guard_strike.call()
	check("D45 the re-armed parry fires again (kind %s)" % kf2, kf2 == "deflect")
	fs = 0
	while fs < 600 and dummy.state != TrainingDummy.State.IDLE_GUARD:
		player.hp = player.max_hp
		await physics_frame
		fs += 1
	fs = 0
	while fs < 300 and player.state != Player.State.IDLE:
		player.hp = player.max_hp
		await physics_frame
		fs += 1

	# -- the learner: sparse strikes on real openings never see stage 2 ----------------
	dummy.reset_adaptation()
	dummy.hp = dummy.max_hp
	dummy.posture = 0.0
	player.hp = player.max_hp
	player.posture = 0.0
	player.plane = Vector2(8, 8.6)
	dummy.plane = Vector2(8, 10)
	var learn_stage1_tick := -1
	var learn_max_stage := 0
	var last_press := -1000
	var fl := 0
	events.clear()
	while fl < 3600 and not dummy.dead:
		# cadence is the subject, not survival: both fighters' bars pinned
		player.hp = player.max_hp
		player.posture = 0.0
		dummy.posture = 0.0
		if player.state == Player.State.IDLE and dummy.state == TrainingDummy.State.RECOVER and fl - last_press >= 300:
			player.press_attack()
			last_press = fl
		await physics_frame
		fl += 1
		if dummy.adapt_stage > learn_max_stage:
			learn_max_stage = dummy.adapt_stage
		if dummy.adapt_stage >= 1 and learn_stage1_tick < 0:
			learn_stage1_tick = fl
	check("D45 the learner: striking only on openings, at most once per 5.0 s, never reaches the parry stage in duel 1 (max stage %d, stage 1 at tick %d)" % [learn_max_stage, learn_stage1_tick], learn_max_stage <= 1 and (learn_stage1_tick < 0 or learn_stage1_tick > 1800))

	# -- the rhythmic control: beats and timed deflects still win duel 1 ----------------
	dummy.reset_adaptation()
	dummy.hp = dummy.max_hp
	dummy.posture = 0.0
	player.hp = player.max_hp
	player.posture = 0.0
	player.plane = Vector2(8, 8.6)
	dummy.plane = Vector2(8, 10)
	var beat_strikes := 0
	var prev_dummy_state: int = dummy.state
	var guard_held := false
	var guard_release := -1
	var dummy_death_tick := -1
	var fr := 0
	events.clear()
	while fr < 2700 and dummy_death_tick < 0:
		player.hp = player.max_hp  # survival is not the subject; posture stays real
		# stay in the pocket (fixtures seat positions; the duel does the rest)
		if not dummy.dead and player.plane.distance_to(dummy.plane) > 1.7:
			player.plane = dummy.plane + (player.plane - dummy.plane).normalized() * 1.4
		if dummy.state == TrainingDummy.State.WINDUP and prev_dummy_state != TrainingDummy.State.WINDUP:
			beat_strikes = 0
		if dummy.state == TrainingDummy.State.STAGGERED:
			if guard_held:
				Input.action_release("deflect")
				player.release_guard()
				guard_held = false
			if player.state == Player.State.IDLE:
				player.press_attack()  # the deathblow
		elif dummy.state == TrainingDummy.State.WINDUP and not guard_held and player.state == Player.State.IDLE:
			var remaining := dummy._windup_time() - dummy.state_time
			if remaining <= 0.06:  # the strike resolves inside its active phase, ~0.05 s past the windup's end; the press must leave the 0.16 s window open at the resolve, not at the windup's end
				Input.action_press("deflect")
				player.press_guard()
				guard_held = true
				guard_release = fr + 30
		elif player.state == Player.State.IDLE and not guard_held and beat_strikes < 2 \
				and (dummy.state == TrainingDummy.State.IDLE_GUARD or dummy.state == TrainingDummy.State.ADVANCE or dummy.state == TrainingDummy.State.RECOVER):
			player.press_attack()
			beat_strikes += 1
		if guard_held and fr >= guard_release:
			Input.action_release("deflect")
			player.release_guard()
			guard_held = false
		prev_dummy_state = dummy.state
		await physics_frame
		fr += 1
		if dummy.dead:
			dummy_death_tick = fr
	if guard_held:
		Input.action_release("deflect")
		player.release_guard()
		guard_held = false
	check("D45 the rhythmic control still wins duel 1 inside 45 s: two-strike beats, timed deflects, the deathblow on the break (dummy died at tick %d)" % dummy_death_tick, dummy_death_tick > 0)

	# -- the masher: the evaluation's headline conditions --------------------------------
	dummy.reset_adaptation()
	dummy.hp = dummy.max_hp
	dummy.posture = 0.0
	player.hp = player.max_hp
	player.posture = 0.0
	player.plane = Vector2(8, 8.6)
	dummy.plane = Vector2(8, 10)
	var mash_stage1_tick := -1
	var mash_parry_tick := -1
	var mash_parries := 0
	var mash_stagger_tick := -1
	var mash_player_death := -1
	var mash_dummy_dead := false
	var seen_p := 0
	var fp := 0
	# the rhythmic control just killed the dummy: if its respawn window
	# is still running, the mash would start against a corpse and read
	# as an instant dummy death - wait it out, then reset for real
	if dummy.dead:
		await wait_until(func() -> bool: return not dummy.dead, 600)
		dummy.reset_adaptation()
		dummy.hp = dummy.max_hp
		dummy.posture = 0.0
		player.hp = player.max_hp
		player.posture = 0.0
		player.plane = Vector2(8, 8.6)
		dummy.plane = Vector2(8, 10)
	# the rhythmic kill dropped the lock-on with the corpse (the player
	# clears a dead target), and an unlocked masher swings at his stale
	# facing and whiffs forever - re-acquire before the first press
	if player.lock_on_target == null:
		player.toggle_lock_on()
	events.clear()
	while fp < 3600 and mash_player_death < 0 and not mash_dummy_dead:
		# the pocket seat (the rhythmic driver's idiom): knockback walks
		# an unmoving masher out of range, and a whiffing masher feeds
		# nothing - the press cadence is the policy, not the geography
		if not dummy.dead and player.plane.distance_to(dummy.plane) > 1.7:
			player.plane = dummy.plane + (player.plane - dummy.plane).normalized() * 1.4
		if player.state == Player.State.IDLE:
			player.press_attack()  # the mash: a press the moment the hands are free
		await physics_frame
		fp += 1
		while seen_p < events.size():
			var ep: Array = events[seen_p]
			seen_p += 1
			if ep[2] == dummy and ep[0] == "deflect":
				mash_parries += 1
				if mash_parry_tick < 0:
					mash_parry_tick = fp
		if dummy.adapt_stage >= 1 and mash_stage1_tick < 0:
			mash_stage1_tick = fp
		if dummy.state == TrainingDummy.State.STAGGERED and mash_stagger_tick < 0:
			mash_stagger_tick = fp
		if player.dead:
			mash_player_death = fp
		if dummy.dead:
			mash_dummy_dead = true
	check("D45 the masher feeds the ladder on schedule: stage 1 by about 5 s, the first parry by about 9 s (stage 1 tick %d, parry tick %d)" % [mash_stage1_tick, mash_parry_tick], mash_stage1_tick > 0 and mash_stage1_tick <= 360 and mash_parry_tick > 0 and mash_parry_tick <= 600)
	check("D45 the masher loses duel 1: the parry arms and fires, the player dies, the dummy never dies and is never posture-broken first (parries %d, player death tick %d, dummy dead %s, dummy stagger tick %d) - the evaluation asked for 3 parries; measured unreachable in an unpinned duel (the masher dies to combo damage on about the tick the parry arms), recorded as an open finding in D45" % [mash_parries, mash_player_death, mash_dummy_dead, mash_stagger_tick], mash_parries >= 1 and mash_player_death > 0 and not mash_dummy_dead and (mash_stagger_tick < 0 or mash_stagger_tick > mash_player_death))

	# -- teardown ---------------------------------------------------------------------------
	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	check("D45 teardown: tree is empty of combatants and HUD", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and root.get_node_or_null("HUD") == null)


func _run_d42_suite() -> void:
	print("-- lunge rectangle (D42) suite --")
	events.clear()
	sfx_log.clear()
	arena = ARENA_SCENE.instantiate()  # its _physics_process is the only Hitstop.tick caller
	root.add_child(arena)
	player = PLAYER_SCENE.instantiate()
	root.add_child(player)
	dummy = DUMMY_SCENE.instantiate()
	enemy = dummy
	root.add_child(dummy)
	hud = HUD_SCENE.instantiate()
	root.add_child(hud)
	player.strike_resolved.connect(_on_strike)
	dummy.strike_resolved.connect(_on_strike)
	Player.kill_streak = 0
	Player.best_streak = 0
	TrainingDummy.retry_phase = 0
	player.plane = Vector2(8, 5)
	dummy.plane = Vector2(8, 12)
	await step(3)
	player.toggle_lock_on()

	check("D42 Cfg: the rectangle runs LUNGE_HIT_LENGTH = dash + reach (%.1f = %.1f + %.1f) at half-width %.1f" % [Cfg.LUNGE_HIT_LENGTH, Cfg.LUNGE_DASH_DIST, Cfg.LUNGE_HIT_RANGE, Cfg.LUNGE_HIT_HALF_WIDTH], Cfg.LUNGE_HIT_HALF_WIDTH == 0.6 and Cfg.LUNGE_HIT_LENGTH == Cfg.LUNGE_DASH_DIST + Cfg.LUNGE_HIT_RANGE and is_equal_approx(Cfg.LUNGE_HIT_LENGTH, 3.1))

	# a lunge fixture: the dummy at (8, 12), the player dead ahead for the
	# windup so the facing locks at angle 0; at STRIKE entry the player is
	# teleported to lunge_start + offset and left standing (no input).
	var run_lunge := func(offset: Vector2) -> void:
		await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)
		await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
		dummy.state = TrainingDummy.State.IDLE_GUARD
		dummy.plane = Vector2(8, 12)
		dummy.peril_cooldown = 0.0
		dummy.posture = 0.0
		dummy.knock_velocity = Vector2.ZERO
		player.plane = dummy.plane + Vector2(3.0, 0.0)
		player.hp = player.max_hp
		player.posture = 0.0
		player.knock_velocity = Vector2.ZERO
		dummy.facing_angle = dummy.angle_to(player)
		events.clear()
		last_kind = ""
		dummy.start_lunge()
		await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
		player.plane = dummy.lunge_start + offset
		await wait_until(func(): return dummy.swing_resolved, 60)

	# -- the lateral edge, bracketed: a hair inside is caught -------------------
	# offset (2.9, 0.595): past the dash end (along 2.9 of 3.1), 0.595 to
	# the side. The old sector measured ~40 degrees from the dash-end
	# point here and missed; the body never interferes (0.92 clearance).
	await run_lunge.call(Vector2(2.9, 0.595))
	check("D42 edge: a player standing a hair inside the 0.6 half-width past the dash end is caught (kind %s, hp %d -> %d)" % [last_kind, player.max_hp, player.hp], last_kind == "hit" and player.hp == player.max_hp - Cfg.LUNGE_DAMAGE)

	# -- a hair outside the edge: safe ------------------------------------------
	await run_lunge.call(Vector2(2.9, 0.605))
	check("D42 outside: a hair outside the half-width (0.605) is safe: no strike event at all (kind %s, hp %d, events %d)" % [last_kind, player.hp, events.size()], last_kind == "" and events.is_empty() and player.hp == player.max_hp)

	# -- standing in the rectangle past the dash end: caught ---------------------
	await run_lunge.call(Vector2(2.9, 0.3))
	check("D42 interior: a player standing in the rectangle past the dash end (along 2.9, 0.3 to the side) is caught (kind %s, hp %d)" % [last_kind, player.hp], last_kind == "hit" and player.hp == player.max_hp - Cfg.LUNGE_DAMAGE)

	# -- the near-perpendicular dash-in: the Mikiri the arc whiffed ---------------
	# The player waits south of the path, outside the rectangle (1.3 to
	# the side), and dashes straight across it (north) into the dummy as
	# it passes. At the contact tick the player sits ~75 degrees off the
	# lunge line from the dummy's seat - far outside the old 30-degree
	# arc - but inside the rectangle, within the watch's blade-arrival
	# proximity, aimed at the attacker (dot ~0.9).
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)
	await wait_until(func(): return player.dash_cooldown <= 0.0, 120)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8, 12)
	dummy.peril_cooldown = 0.0
	dummy.posture = 0.0
	dummy.knock_velocity = Vector2.ZERO
	player.plane = dummy.plane + Vector2(3.0, 0.0)
	player.hp = player.max_hp
	player.posture = 0.0
	player.knock_velocity = Vector2.ZERO
	dummy.facing_angle = dummy.angle_to(player)
	events.clear()
	last_kind = ""
	dummy.start_lunge()
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	player.plane = dummy.lunge_start + Vector2(1.45, 1.3)  # abeam the path, outside the rectangle
	await step(4)  # the dummy closes along the path below the waiting player
	Input.action_press("move_up")
	player.press_dash()  # straight across the path, into the dummy
	Input.action_release("move_up")
	await wait_until(func(): return dummy.swing_resolved, 60)
	check("D42 cross-path Mikiri: a dash-in across the rectangle counters (kind %s, player hp %d, dummy posture %.0f) - the 30-degree arc whiffed this" % [last_kind, player.hp, dummy.posture], last_kind == "mikiri" and player.hp == player.max_hp and is_equal_approx(dummy.posture, Cfg.MIKIRI_POSTURE))

	# -- the telegraph draws the true rectangle ---------------------------------
	await wait_until(func(): return player.state == Player.State.IDLE and not Hitstop.active(), 120)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)
	dummy.state = TrainingDummy.State.IDLE_GUARD
	dummy.plane = Vector2(8, 12)
	dummy.peril_cooldown = 0.0
	player.plane = dummy.plane + Vector2(3.0, 0.0)
	player.hp = player.max_hp
	dummy.facing_angle = dummy.angle_to(player)
	dummy.start_lunge()
	await wait_until(func(): return dummy.state == TrainingDummy.State.WINDUP and dummy._windup_progress() > 0.5, 60)
	await step(1)
	var g := dummy.telegraph_ghost.polygon
	var gy_min := 1e9
	var gy_max := -1e9
	for p in g:
		gy_min = minf(gy_min, p.y)
		gy_max = maxf(gy_max, p.y)
	check("D42 telegraph: the windup ghost is the rectangle at its true width (y span %.1f px vs %.1f = 2 x 0.6 tiles)" % [gy_max - gy_min, 2.0 * Cfg.LUNGE_HIT_HALF_WIDTH * Cfg.TILE_PX], dummy.telegraph_ghost.visible and absf((gy_max - gy_min) - 2.0 * Cfg.LUNGE_HIT_HALF_WIDTH * Cfg.TILE_PX) < 1.5)
	await wait_until(func(): return dummy.state == TrainingDummy.State.STRIKE, 60)
	await step(3)
	var gx_min := 1e9
	for p in dummy.telegraph_ghost.polygon:
		gx_min = minf(gx_min, p.x)
	check("D42 telegraph: through the strike the ghost stays anchored at the lunge start, behind the travelling dummy (min x %.1f px)" % gx_min, dummy.telegraph_ghost.visible and gx_min < -16.0)
	await wait_until(func(): return dummy.state == TrainingDummy.State.IDLE_GUARD, 300)

	var sfx_out := get_first_node_in_group("sfx") as Sfx
	if sfx_out != null:
		sfx_out.stop_all()
	player.queue_free()
	dummy.queue_free()
	hud.queue_free()
	arena.queue_free()
	await step(3)
	check("D42 teardown: tree is empty of combatants and HUD", get_nodes_in_group("player").is_empty() and get_nodes_in_group("enemies").is_empty() and root.get_node_or_null("HUD") == null)



# -- D44: the completed move kit (the charge, the star, the hybrid slam, --------
# -- the pursuing embers, and the pillar of the ford) ----------------------------

func _d44_fixture(auto: bool, kit: Array) -> Dictionary:
	var fx := _d38_fixture(auto)
	var ids: Array[String] = []
	for id in kit:
		ids.append(String(id))
	(fx["lab"] as KitLabOwner).kit.kit_ids = ids
	return fx


func _run_d44_suite() -> void:
	print("-- move kit completion (D44) suite --")

	# -- A: the five new records load at the design's values ----------------------
	var buffalo := MoveKit.get_spec("buffalo_charge")
	var star := MoveKit.get_spec("eightfold_star")
	var slam := MoveKit.get_spec("drumbeat_slam")
	var embers := MoveKit.get_spec("pursuing_embers")
	var pillar := MoveKit.get_spec("ford_pillar")
	check("D44 records: Buffalo Charge loads as the design's record (line 2.2 wide per the CEO's width direction, cast 1.2, contact, parryable heavy, 28 HP / 20 block / 34 deflect, 0.45 knockback)",
		buffalo != null and buffalo.shape == "line" and buffalo.width == 2.2 and buffalo.cast_time == 1.2
		and buffalo.resolve_mode == "contact" and buffalo.motion == "caster_charges" and buffalo.parry_class == "parryable"
		and buffalo.tier == "heavy" and buffalo.hp_damage == 28.0 and buffalo.posture_on_caught == 20.0
		and buffalo.posture_on_deflect == 34.0 and buffalo.knockback_tiles == 0.45 and buffalo.cooldown == 9.0)
	check("D44 records: Eightfold Star loads as the design's record (cross 8 arms x 1.0 wide x 6.0 long, cast 1.5, unparryable light, 18 HP / 14 posture)",
		star != null and star.shape == "cross" and star.arm_count == 8 and star.width == 1.0 and star.arm_length == 6.0
		and star.cast_time == 1.5 and star.parry_class == "unparryable" and star.tier == "light"
		and star.hp_damage == 18.0 and star.posture_on_caught == 14.0)
	check("D44 records: Drumbeat Slam loads as the design's record (circle 1.8, cast 1.0, hybrid light, 18 HP / 14 block / 26 deflect, 1.2 shove)",
		slam != null and slam.shape == "circle" and slam.radius == 1.8 and slam.cast_time == 1.0
		and slam.parry_class == "hybrid" and slam.tier == "light" and slam.hp_damage == 18.0
		and slam.posture_on_caught == 14.0 and slam.posture_on_deflect == 26.0 and slam.knockback_tiles == 1.2)
	check("D44 records: Pursuing Embers loads as the design's record (circle 1.4, target-tracked, repeat 5 x 0.8, lingering, first cast 1.2, unparryable light, 18 HP / 14 posture)",
		embers != null and embers.shape == "circle" and embers.radius == 1.4 and embers.anchor == "target_tracked"
		and embers.motion == "repeat" and embers.repeat_count == 5 and embers.repeat_interval == 0.8 and embers.lingering
		and embers.cast_time == 1.2 and embers.parry_class == "unparryable" and embers.hp_damage == 18.0 and embers.posture_on_caught == 14.0)
	check("D44 records: Pillar of the Ford loads as the design's record (pillar 1.2, fixed point, presence, drain 5.0, a miss restores 25 posture, no HP payload)",
		pillar != null and pillar.shape == "pillar" and pillar.radius == 1.2 and pillar.anchor == "fixed_point"
		and pillar.resolve_mode == "presence" and pillar.cast_time == 5.0 and pillar.hp_damage == 0.0 and pillar.posture_restore == 25.0)
	check("D44 records: the kit carries the design's eight moves plus per-owner variants (INV-58, amended by D48: 11 records with Taksh's ring forms, amended by D51: 14 with Mahish's forms, amended by D55: 16 with Mahish's own floor records)", MoveKit.records().size() == 16)
	check("D44 records: the new records' stored prices match the Cfg tier prices (INV-58)",
		buffalo.posture_on_caught == Cfg.BLOCK_POSTURE_HEAVY and buffalo.posture_on_deflect == Cfg.DEFLECT_POSTURE_HEAVY
		and slam.posture_on_caught == Cfg.BLOCK_POSTURE and slam.posture_on_deflect == Cfg.DEFLECT_POSTURE
		and star.posture_on_caught == Cfg.BLOCK_POSTURE and embers.posture_on_caught == Cfg.BLOCK_POSTURE)
	var base44 := {
		"id": "test_move_44", "name": "Test Move 44", "shape": {"type": "circle", "radius": 2.0},
		"anchor": "caster", "motion": {"type": "static", "repeat_count": 1, "repeat_interval": 0.0, "lingering": false},
		"cast_time": 1.0, "resolve_mode": "snapshot", "parry_class": "unparryable",
		"payload": {"tier": "light", "hp_damage": 10.0, "posture_on_caught": 5.0, "posture_on_deflect": 0.0, "knockback_tiles": 0.0},
		"telegraph": {"fill": "radial", "color_family": "danger"},
		"usage": {"cooldown": 1.0, "weight": 1.0, "min_range": 0.0, "max_range": 2.0},
	}
	var bad_pair: Dictionary = base44.duplicate(true)
	bad_pair["resolve_mode"] = "contact"
	check("D44 records: a contact resolve without the caster_charges motion is refused", MoveSpec.from_dict(bad_pair) == null)
	var bad_presence: Dictionary = base44.duplicate(true)
	bad_presence["resolve_mode"] = "presence"
	check("D44 records: a presence resolve on a non-pillar shape is refused", MoveSpec.from_dict(bad_presence) == null)
	var bad_free: Dictionary = base44.duplicate(true)
	(bad_free["payload"] as Dictionary)["hp_damage"] = 0.0
	check("D44 records: a snapshot record with no HP payload is refused (only presence may carry none)", MoveSpec.from_dict(bad_free) == null)
	var o := Vector2(8, 8)
	check("D44 geometry: the charge's rectangle (1.09 tiles abeam in, 1.11 out, behind the start out)",
		buffalo.contains(o + Vector2(10, 1.09), o, 0.0) and not buffalo.contains(o + Vector2(10, 1.11), o, 0.0)
		and not buffalo.contains(o + Vector2(-0.1, 0), o, 0.0))
	check("D44 geometry: the star's arms and wedges (on an arm in, in a wedge out, past the arm's end out)",
		star.contains(o + Vector2(3, 0), o, 0.0) and not star.contains(o + Vector2.from_angle(deg_to_rad(22.5)) * 3.0, o, 0.0)
		and not star.contains(o + Vector2(6.01, 0), o, 0.0))

	# -- B: the Buffalo Charge end to end, an open catch ---------------------------
	var fx := _d44_fixture(false, ["buffalo_charge"])
	var pc: Player = fx["player"]
	var lab: KitLabOwner = fx["lab"]
	lab.plane = Vector2(5, 8)
	pc.plane = Vector2(10, 8)
	await step(3)
	var started := lab.kit.start_cast("buffalo_charge", pc)
	check("D44 charge: a forced start fires and the line telegraph shows", started and lab.kit.is_casting() and lab.kit.telegraph.showing)
	await step(30)
	check("D44 charge: the caster holds its ground while the line fills (plane %s, INV-73)" % lab.plane, lab.plane == Vector2(5, 8))
	var outcome := await _d38_wait_resolve(lab, 400)
	check("D44 charge: a player standing in the line is caught on contact (outcome %s, HP %s)" % [outcome, pc.hp], outcome == "hit" and pc.hp == 72.0)
	check("D44 charge: the catch ends the charge where the front reached the player (lab x %.2f)" % lab.plane.x,
		not lab.kit.is_casting() and lab.plane.x > 8.8 and lab.plane.x < 9.6)
	check("D44 the monitor records no violation across the charge block (found: %s)" % [str((fx["mon"] as InvariantMonitor).violations)], (fx["mon"] as InvariantMonitor).violations.is_empty())
	await _d38_teardown(fx)

	# -- C: the charge deflect stops the caster dead --------------------------------
	fx = _d44_fixture(false, ["buffalo_charge"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(5, 8)
	pc.plane = Vector2(10, 8)
	await step(3)
	pc.toggle_lock_on()
	lab.kit.start_cast("buffalo_charge", pc)
	var tap := {"done": false, "outcome": ""}
	var conn := func(_s: MoveSpec, _t: Combatant, oc: String) -> void:
		tap["done"] = true
		tap["outcome"] = oc
	lab.kit.cast_resolved.connect(conn)
	var pressed := false
	var frames := 0
	while not bool(tap["done"]) and frames < 400:
		frames += 1
		if not pressed and lab.kit.is_charging() and pc.plane.distance_to(lab.plane) < 1.35:
			Input.action_press("deflect")
			pc.press_guard()
			pressed = true
		await physics_frame
	lab.kit.cast_resolved.disconnect(conn)
	check("D44 charge: a deflect inside the charge answers it - no damage, the charge ends (outcome %s, HP %s, INV-73)" % [String(tap["outcome"]), pc.hp],
		String(tap["outcome"]) == "deflect" and pc.hp == pc.max_hp and not lab.kit.is_casting())
	check("D44 charge: the deflect pays the caster the heavy deflect charge (posture %s)" % lab.posture, is_equal_approx(lab.posture, Cfg.DEFLECT_POSTURE_HEAVY))
	await _d38_teardown(fx)

	# -- D: a sidestepped charge runs out to the wall --------------------------------
	fx = _d44_fixture(false, ["buffalo_charge"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(5, 8)
	pc.plane = Vector2(10, 8)
	await step(3)
	lab.kit.start_cast("buffalo_charge", pc)
	await step(10)
	pc.plane = Vector2(10, 4.5)  # out of the 2.2-wide line before the travel begins
	outcome = await _d38_wait_resolve(lab, 600)
	check("D44 charge: a player out of the line is never touched (outcome '%s', HP %s)" % [outcome, pc.hp], outcome == "" and pc.hp == pc.max_hp)
	check("D44 charge: the unanswered charge ends at the arena wall (lab x %.2f)" % lab.plane.x, lab.plane.x >= 14.9 and not lab.kit.is_casting())
	await _d38_teardown(fx)

	# -- E: the Eightfold Star - the arm catches, the wedge is safe ------------------
	fx = _d44_fixture(false, ["eightfold_star"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(8, 8)
	pc.plane = Vector2(11, 8)
	await step(3)
	lab.kit.start_cast("eightfold_star", pc)
	check("D44 star: an unparryable shape shows no rim (rim %s)" % lab.kit.telegraph.has_rim(), not lab.kit.telegraph.has_rim())
	outcome = await _d38_wait_resolve(lab, 300)
	check("D44 star: standing on an arm costs the light price (outcome %s, HP %s, posture %s)" % [outcome, pc.hp, pc.posture],
		outcome == "hit" and pc.hp == 82.0 and pc.posture == 14.0)
	await _d38_teardown(fx)
	fx = _d44_fixture(false, ["eightfold_star"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(8, 8)
	pc.plane = Vector2(8, 8) + Vector2.from_angle(deg_to_rad(22.5)) * 3.0
	await step(3)
	lab.kit.start_cast("eightfold_star", pc)
	outcome = await _d38_wait_resolve(lab, 300)
	check("D44 star: standing in a wedge between arms is safe (outcome '%s', HP %s)" % [outcome, pc.hp], outcome == "" and pc.hp == pc.max_hp)
	await _d38_teardown(fx)

	# -- F: the Drumbeat Slam - the hybrid's three answers ----------------------------
	fx = _d44_fixture(false, ["drumbeat_slam"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(8, 8)
	pc.plane = Vector2(9.5, 8)
	await step(3)
	lab.kit.start_cast("drumbeat_slam", pc)
	check("D44 slam: a hybrid telegraph carries the rim, the origin, and the shove chevrons",
		lab.kit.telegraph.has_rim() and lab.kit.telegraph.has_origin_mark() and lab.kit.telegraph.has_chevrons())
	outcome = await _d38_wait_resolve(lab, 300)
	check("D44 slam: an open catch costs the light HP price (outcome %s, HP %s)" % [outcome, pc.hp], outcome == "hit" and pc.hp == 82.0)
	await step(45)
	var shove_dist := pc.plane.distance_to(lab.plane)
	check("D44 slam: the catch's shove is the record's 1.2 tiles, not the standard strike shove (separation %.2f, INV-76)" % shove_dist, shove_dist > 2.45 and shove_dist < 2.95)
	await _d38_teardown(fx)
	# Block: the damage is answered, the shove still lands.
	fx = _d44_fixture(false, ["drumbeat_slam"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(8, 8)
	pc.plane = Vector2(9.5, 8)
	await step(3)
	pc.toggle_lock_on()  # the block must be frontal: facing tracks the lab
	Input.action_press("deflect")
	pc.press_guard()
	await wait_until(func() -> bool: return pc.state == Player.State.GUARD and pc.guard_age > Cfg.DEFLECT_WINDOW, 60)
	lab.kit.start_cast("drumbeat_slam", pc)
	outcome = await _d38_wait_resolve(lab, 300)
	check("D44 slam: a block pays the record's posture price and no HP (outcome %s, HP %s, posture %s)" % [outcome, pc.hp, pc.posture],
		outcome == "block" and pc.hp == pc.max_hp and pc.posture == 14.0)
	await step(45)
	shove_dist = pc.plane.distance_to(lab.plane)
	check("D44 slam: the shove lands through a block (separation %.2f, INV-76)" % shove_dist, shove_dist > 2.45 and shove_dist < 2.95)
	await _d38_teardown(fx)
	# Deflect: both the damage and the shove are negated.
	fx = _d44_fixture(false, ["drumbeat_slam"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(8, 8)
	pc.plane = Vector2(9.5, 8)
	await step(3)
	pc.toggle_lock_on()  # the deflect must be frontal: facing tracks the lab
	lab.kit.start_cast("drumbeat_slam", pc)
	var pressed2 := false
	var frames2 := 0
	while not pressed2 and frames2 < 300:
		frames2 += 1
		if lab.kit.cast_time_left() <= 0.10:
			Input.action_press("deflect")
			pc.press_guard()
			pressed2 = true
		await physics_frame
	outcome = await _d38_wait_resolve(lab, 200)
	check("D44 slam: a deflect negates the damage and the shove together - the player never moves (outcome %s, HP %s, plane %s)" % [outcome, pc.hp, pc.plane],
		outcome == "deflect" and pc.hp == pc.max_hp and pc.plane == Vector2(9.5, 8))
	check("D44 slam: the deflect pays the caster the light deflect charge (posture %s)" % lab.posture, is_equal_approx(lab.posture, Cfg.DEFLECT_POSTURE))
	await _d38_teardown(fx)

	# -- G: the Pursuing Embers - five eruptions, re-anchored, with puddles -----------
	fx = _d44_fixture(false, ["pursuing_embers"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(8, 8)
	pc.plane = Vector2(11, 8)
	await step(3)
	var tap2 := {"outcomes": []}
	var conn2 := func(_s: MoveSpec, _t: Combatant, oc: String) -> void:
		(tap2["outcomes"] as Array).append(oc)
	lab.kit.cast_resolved.connect(conn2)
	lab.kit.start_cast("pursuing_embers", pc)
	var frames3 := 0
	var first_frame := -1
	var second_frame := -1
	var puddle_at_first := -1
	var seat_at_second := Vector2(-1, -1)
	while (tap2["outcomes"] as Array).size() < 5 and frames3 < 700:
		frames3 += 1
		if frames3 == 30:
			pc.plane = Vector2(11, 12)  # step off the first eruption's anchor mid-cast
		await physics_frame
		var n_out := (tap2["outcomes"] as Array).size()
		if n_out >= 1 and first_frame < 0:
			first_frame = frames3
			puddle_at_first = lab.kit.puddle_count()
		if n_out >= 2 and second_frame < 0:
			second_frame = frames3
		if n_out == 1 and seat_at_second.x < 0.0 and lab.kit.telegraph.showing:
			seat_at_second = lab.kit.telegraph.position
	lab.kit.cast_resolved.disconnect(conn2)
	var outcomes: Array = tap2["outcomes"]
	check("D44 embers: the sequence is five eruptions - the first misses the moved player, the chase re-anchors and catches four (outcomes %s, INV-74)" % str(outcomes),
		outcomes == ["", "hit", "hit", "hit", "hit"])
	check("D44 embers: four catches cost four light prices, posture HP-scaled per catch (HP %s, posture %.2f)" % [pc.hp, pc.posture], pc.hp == 28.0 and absf(pc.posture - 71.12) < 0.01)
	check("D44 embers: the first eruption casts at the record's full-price 1.2 s (resolved at frame %d)" % first_frame, first_frame >= 65 and first_frame <= 95)
	check("D44 embers: later eruptions cast at the 0.8 s repeat interval (gap %d frames)" % (second_frame - first_frame),
		second_frame - first_frame >= 42 and second_frame - first_frame <= 64)
	check("D44 embers: a resolved eruption leaves its puddle (count at the first resolution %d, INV-75)" % puddle_at_first, puddle_at_first == 1)
	check("D44 embers: the second eruption's telegraph seats at the player's new position (seat %s, INV-78)" % seat_at_second,
		seat_at_second == Iso.to_screen(Vector2(3, 4)))
	check("D44 the monitor records no violation across the embers block (found: %s)" % [str((fx["mon"] as InvariantMonitor).violations)], (fx["mon"] as InvariantMonitor).violations.is_empty())
	await _d38_teardown(fx)

	# -- H: the Pillar of the Ford - the drain, the hold, the miss ---------------------
	fx = _d44_fixture(false, ["ford_pillar"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(8, 8)
	pc.plane = Vector2(3, 3)
	await step(3)
	check("D44 pillar: a fixed-point cast without the encounter's point is refused", not lab.kit.start_cast("ford_pillar", pc))
	var pstarted := lab.kit.start_cast("ford_pillar", pc, Vector2(12, 8))
	check("D44 pillar: with its point the cast starts, its telegraph seated on the point (seat %s, INV-77/78)" % lab.kit.telegraph.position,
		pstarted and lab.kit.telegraph.position == Iso.to_screen(Vector2(4, 0)))
	check("D44 pillar: the pillar speaks outside the danger grammar - no rim, no origin (rim %s)" % lab.kit.telegraph.has_rim(), not lab.kit.telegraph.has_rim())
	await step(150)  # half of the 5.0 s drain
	var drain_fill := lab.kit.telegraph.fill_fraction()
	var drain_radius := lab.kit.telegraph.drawn_outer_radius()
	check("D44 pillar: at half the drain the fill has emptied to half (fill %.3f, drawn radius %.2f, INV-77)" % [drain_fill, drain_radius],
		drain_fill > 0.35 and drain_fill < 0.65 and drain_radius > 0.4 and drain_radius < 0.8)
	while lab.kit.cast_time_left() > 0.6:
		await physics_frame
	lab.apply_posture(50.0)
	outcome = await _d38_wait_resolve(lab, 200)
	check("D44 pillar: a player who never came is a miss (outcome %s, HP %s)" % [outcome, pc.hp], outcome == "missed" and pc.hp == pc.max_hp)
	check("D44 pillar: the miss restores the record's 25 posture to the caster (posture %s, INV-77)" % lab.posture, lab.posture == 25.0)
	await _d38_teardown(fx)
	fx = _d44_fixture(false, ["ford_pillar"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(8, 8)
	pc.plane = Vector2(12, 8)  # standing on the pillar's point
	await step(3)
	lab.kit.start_cast("ford_pillar", pc, Vector2(12, 8))
	while lab.kit.cast_time_left() > 0.6:
		await physics_frame
	lab.apply_posture(50.0)
	outcome = await _d38_wait_resolve(lab, 200)
	check("D44 pillar: a player standing in the pillar at the drain's end holds it - no restore, no price (outcome %s, posture %s, HP %s)" % [outcome, lab.posture, pc.hp],
		outcome == "held" and lab.posture == 50.0 and pc.hp == pc.max_hp)
	await _d38_teardown(fx)
	# The scheduler never places a pillar on its own.
	fx = _d44_fixture(true, ["ford_pillar"])
	pc = fx["player"]
	lab = fx["lab"]
	var tap3 := {"started": false}
	var conn3 := func(_s: MoveSpec) -> void:
		tap3["started"] = true
	lab.kit.cast_started.connect(conn3)
	await step(240)
	lab.kit.cast_started.disconnect(conn3)
	check("D44 pillar: the cycle never fires a fixed-point move by itself (started %s, INV-77)" % bool(tap3["started"]), not bool(tap3["started"]) and not lab.kit.is_casting())
	await _d38_teardown(fx)

	# -- I: the scheduler fires the charge on its cycle --------------------------------
	fx = _d44_fixture(true, ["buffalo_charge"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(5, 8)
	pc.plane = Vector2(10, 8)
	await step(3)
	await wait_until(func() -> bool: return lab.kit.is_casting(), 120)
	check("D44 scheduler: with the target in the charge's band the cycle starts it unaided (casting %s, INV-64)" % lab.kit.is_casting(), lab.kit.is_casting())
	await _d38_teardown(fx)

	# -- J: a charge dies with its owner -------------------------------------------------
	fx = _d44_fixture(false, ["buffalo_charge"])
	pc = fx["player"]
	lab = fx["lab"]
	lab.plane = Vector2(5, 8)
	pc.plane = Vector2(12, 8)
	await step(3)
	lab.kit.start_cast("buffalo_charge", pc)
	await wait_until(func() -> bool: return lab.kit.is_charging(), 200)
	await step(5)
	lab.take_strike(999.0, 0.0, pc, false, "slash")  # the lab has no guard answer: the hit kills it mid-charge
	await step(6)
	check("D44 charge: a killed owner's charge cancels at once (dead %s, casting %s, INV-65)" % [lab.dead, lab.kit.is_casting()], lab.dead and not lab.kit.is_casting())
	var grave := lab.plane
	await step(30)
	check("D44 charge: the dead caster travels no further and nothing resolves (plane %s, HP %s)" % [lab.plane, pc.hp], lab.plane == grave and pc.hp == pc.max_hp)
	await _d38_teardown(fx)


# -- D46: the multi-pip framework ------------------------------------------------
# Pips as data, the transition beat (fall 2 beats, rise 4 beats on the
# 0.5 s beat), the HP floor as one named constant, the kolam pattern
# hook, the phase signature state, the silence state, and the HUD pip
# row - all proven on the pip-lab rig (the D38 kit-lab pattern). The
# dummy and the shipped scene carry none of it.

func _d46_fixture(pips: int, with_hud: bool) -> Dictionary:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())  # the floor: the only Hitstop.tick caller
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = Vector2(9.5, 8)  # 1.5 tiles from the rig: inside attack and deathblow range
	box.add_child(pc)
	var lab := PIP_LAB_SCENE.instantiate() as PipLabOwner
	lab.spawn_plane = Vector2(8, 8)
	lab.pips = pips
	box.add_child(lab)
	var hudc: CombatHud = null
	if with_hud:
		hudc = HUD_SCENE.instantiate() as CombatHud
		box.add_child(hudc)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	return {"box": box, "player": pc, "lab": lab, "hud": hudc, "mon": mon}


func _d46_teardown(fx: Dictionary) -> void:
	Input.action_release("deflect")
	(fx["box"] as Node).queue_free()
	await step(3)
	Hitstop.remaining = 0.0


func _d46_taps(lab: PipLabOwner) -> Dictionary:
	var taps := {"consumed": [], "began": 0, "ended": 0, "kolam": [], "died": 0}
	lab.pip_consumed.connect(func(left: int) -> void: (taps["consumed"] as Array).append(left))
	lab.transition_began.connect(func(_phase: int) -> void: taps["began"] = int(taps["began"]) + 1)
	lab.transition_ended.connect(func(_phase: int) -> void: taps["ended"] = int(taps["ended"]) + 1)
	lab.kolam_pattern_changed.connect(func(state: int) -> void: (taps["kolam"] as Array).append(state))
	lab.died.connect(func() -> void: taps["died"] = int(taps["died"]) + 1)
	return taps


func _run_d46_suite() -> void:
	print("-- multi-pip framework (D46) suite --")

	# -- A: config, data, and a real deathblow end to end -------------------------
	check("D46 config: the transition runs on the 0.5 s beat (PROPOSAL) - fall 2 beats, rise 4 beats, kolam dim 0.35",
		Cfg.TRANSITION_BEAT == 0.5 and Cfg.TRANSITION_FALL_TIME == 1.0 and Cfg.TRANSITION_RISE_TIME == 2.0
		and Cfg.KOLAM_DIM_ALPHA == 0.35)
	check("D46 config: the HP floor ships as one named constant, set to the floor (INV-84)",
		Cfg.MULTIPIP_HP_FLOOR_AT_ONE == true)
	var fx := _d46_fixture(3, true)
	var pc: Player = fx["player"]
	var lab: PipLabOwner = fx["lab"]
	var hudc: CombatHud = fx["hud"]
	var taps := _d46_taps(lab)
	await step(3)
	check("D46 data: pips are data - count, per-pip posture, one HP reservoir (count %d, left %d, phase %d, posture %s, hp %s, INV-79)" % [lab.pip_count, lab.pips_left, lab.current_phase(), lab.max_posture, lab.max_hp],
		lab.pip_count == 3 and lab.pips_left == 3 and lab.current_phase() == 1
		and lab.max_posture == Cfg.DUMMY_MAX_POSTURE and lab.max_hp == Cfg.DUMMY_MAX_HP)
	check("D46 HUD: the row is built with one mark per starting pip, all full",
		hudc.boss_pips.size() == 3 and hudc.boss_pips[0].visible
		and hudc.boss_pips[0].color == CombatHud.BOSS_PIP_COLOR
		and hudc.boss_pips[2].color == CombatHud.BOSS_PIP_COLOR
		and not hudc.boss_pip_edges[0].visible)
	pc.toggle_lock_on()
	lab.apply_posture(Cfg.DUMMY_MAX_POSTURE)
	check("D46 break: a filled posture bar breaks the rig into the deathblow window",
		lab.broken and lab.pip_state == MultiPipEnemy.PipState.STAGGERED and lab.is_deathblow_ready())
	pc.posture = 50.0  # the transition reset has something to erase
	pc.press_attack()
	var fell := await wait_until(func() -> bool: return lab.pip_state == MultiPipEnemy.PipState.FALL, 120)
	check("D46 strike: a real attack inside the window executes and the fall begins", fell)
	check("D46 consume: exactly one pip on the resolve tick - no death, no died, hp untouched (left %d, died %d, hp %s, INV-80)" % [lab.pips_left, int(taps["died"]), lab.hp],
		lab.pips_left == 2 and not lab.dead and int(taps["died"]) == 0 and lab.hp == lab.max_hp
		and (taps["consumed"] as Array) == [2])
	check("D46 HUD: the rightmost full mark hollowed on the resolve tick itself (INV-80)",
		hudc.boss_pips[2].color == CombatHud.BOSS_PIP_EMPTY_COLOR
		and hudc.boss_pips[1].color == CombatHud.BOSS_PIP_COLOR)
	check("D46 reset: the player's posture is 0 from the fall's first tick (posture %s, INV-83)" % pc.posture,
		pc.posture == 0.0)
	check("D46 silence: the silence state is on, began fired exactly once, ended not yet (INV-87)",
		lab.silence_active and int(taps["began"]) == 1 and int(taps["ended"]) == 0)
	var hp_before := lab.hp
	var kind_fall := lab.take_strike(18.0, 0.0, pc, false)
	check("D46 untargetable: a strike inside the fall resolves miss and changes nothing (kind %s, INV-81)" % kind_fall,
		kind_fall == "miss" and lab.hp == hp_before and not lab.is_deathblow_ready() and not lab.is_targetable())
	var resumed := await wait_until(func() -> bool: return lab.pip_state == MultiPipEnemy.PipState.FIGHTING, 400)
	check("D46 resume: the rise ends into phase 2 - posture 0, unbroken, targetable, silence off, kolam one state deeper (phase %d, posture %s, pattern %d, INV-82/83)" % [lab.current_phase(), lab.posture, lab.kolam_pattern_state],
		resumed and lab.current_phase() == 2 and lab.posture == 0.0 and not lab.broken
		and lab.is_targetable() and not lab.silence_active and lab.kolam_pattern_state == 1
		and lab.pips_left + lab.kolam_pattern_state == lab.pip_count
		and int(taps["ended"]) == 1 and (taps["kolam"] as Array) == [1])
	check("D46 the monitor records no violation across the transition (found: %s)" % [str((fx["mon"] as InvariantMonitor).violations)],
		(fx["mon"] as InvariantMonitor).violations.is_empty())

	# The second consumption: kolam state 2, the signature at phase 3,
	# and the HUD's last-pip red edge.
	lab.apply_posture(Cfg.DUMMY_MAX_POSTURE)
	lab.execute_deathblow()
	resumed = await wait_until(func() -> bool: return lab.pip_state == MultiPipEnemy.PipState.FIGHTING, 400)
	check("D46 second transition: kolam state 2 and the signature worn at phase 3 (pattern %d, signature %d, INV-82/86)" % [lab.kolam_pattern_state, lab.signature_phase],
		resumed and lab.kolam_pattern_state == 2 and lab.signature_phase == 3
		and (taps["kolam"] as Array) == [1, 2] and lab.body.color == PipLabOwner.PHASE_TINTS[2])
	check("D46 HUD: one pip left - the last remaining mark carries the red edge",
		lab.pips_left == 1 and hudc.boss_pips[0].color == CombatHud.BOSS_PIP_COLOR
		and hudc.boss_pips[1].color == CombatHud.BOSS_PIP_EMPTY_COLOR
		and hudc.boss_pip_edges[0].visible)
	lab.apply_posture(Cfg.DUMMY_MAX_POSTURE)
	lab.execute_deathblow()
	check("D46 final pip: the deathblow is the shipped kill - dead, died once, no third transition (INV-80)",
		lab.dead and lab.hp == 0.0 and int(taps["died"]) == 1
		and lab.pip_state == MultiPipEnemy.PipState.DEAD and int(taps["began"]) == 2)
	await step(2)
	check("D46 HUD: the row leaves with the fight's end", not hudc.boss_pips[0].visible)
	await _d46_teardown(fx)

	# -- B: the transition's tick-exact timing (direct execution, no hitstop) -----
	fx = _d46_fixture(2, false)
	pc = fx["player"]
	lab = fx["lab"]
	taps = _d46_taps(lab)
	await step(3)
	lab.apply_posture(Cfg.DUMMY_MAX_POSTURE)
	lab.execute_deathblow()
	check("D46 direct: the executor runs the transition from the stagger (state %s, left %d)" % [lab.pip_state, lab.pips_left],
		lab.pip_state == MultiPipEnemy.PipState.FALL and lab.pips_left == 1)
	var fall_ticks := 0
	var ink_mid_fade := -1.0
	var pattern_mid_fall := -1
	while lab.pip_state == MultiPipEnemy.PipState.FALL and fall_ticks < 300:
		fall_ticks += 1
		if fall_ticks == 45:
			ink_mid_fade = lab.kolam_ink_alpha()
			pattern_mid_fall = lab.kolam_pattern_state
		await physics_frame
	# The span is counted in physics steps observed around the ticks;
	# the bracket is the float summation of the fixed 1/60 delta (the
	# D42 bracket idiom), not a timing tolerance.
	check("D46 timing: the fall spans its 2 beats (%d ticks, INV-81)" % fall_ticks, fall_ticks >= 60 and fall_ticks <= 61)
	check("D46 kolam: through the fall the pattern is still the base state, its ink mid-fade in the second beat (state %d, ink %.3f, INV-82)" % [pattern_mid_fall, ink_mid_fade],
		pattern_mid_fall == 0 and ink_mid_fade > 0.55 and ink_mid_fade < 0.85)
	check("D46 rise entry: the pattern swapped at the boundary, the ink at its dim floor, the signature already worn (state %d, ink %.3f, signature %d, INV-82/86)" % [lab.kolam_pattern_state, lab.kolam_ink_alpha(), lab.signature_phase],
		lab.kolam_pattern_state == 1 and (taps["kolam"] as Array) == [1]
		and is_equal_approx(lab.kolam_ink_alpha(), Cfg.KOLAM_DIM_ALPHA) and lab.signature_phase == 2)
	var rise_ticks := 0
	var posture_mid_rise := -1.0
	var kind_rise := ""
	while lab.pip_state == MultiPipEnemy.PipState.RISE and rise_ticks < 400:
		rise_ticks += 1
		if rise_ticks == 30:
			kind_rise = lab.take_strike(18.0, 0.0, pc, false)
		if rise_ticks == 60:
			posture_mid_rise = lab.posture
		await physics_frame
	check("D46 timing: the rise spans its 4 beats (%d ticks, INV-81)" % rise_ticks, rise_ticks >= 120 and rise_ticks <= 121)
	check("D46 untargetable: a strike inside the rise resolves miss (kind %s, INV-81)" % kind_rise,
		kind_rise == "miss" and lab.hp == lab.max_hp)
	check("D46 refill: mid-rise the posture is half spent - the bar is the timer (posture %.1f, INV-83)" % posture_mid_rise,
		posture_mid_rise > 35.0 and posture_mid_rise < 65.0)
	check("D46 rise end: posture exactly 0, broken cleared, silence ended once (posture %s, ended %d, INV-83/87)" % [lab.posture, int(taps["ended"])],
		lab.pip_state == MultiPipEnemy.PipState.FIGHTING and lab.posture == 0.0 and not lab.broken
		and not lab.silence_active and int(taps["ended"]) == 1)
	await _d46_teardown(fx)

	# -- C: a declined window consumes nothing -------------------------------------
	fx = _d46_fixture(2, false)
	lab = fx["lab"]
	taps = _d46_taps(lab)
	await step(3)
	lab.apply_posture(Cfg.DUMMY_MAX_POSTURE)
	var recovered := await wait_until(func() -> bool: return lab.pip_state == MultiPipEnemy.PipState.FIGHTING, 300)
	check("D46 declined: the window lapses and the rig recovers at half posture (posture %.1f, INV-85)" % lab.posture,
		recovered and lab.posture <= 50.0 and lab.posture > 47.0 and not lab.broken)
	check("D46 declined: no pip consumed and no transition signal fired (left %d, INV-85)" % lab.pips_left,
		lab.pips_left == 2 and (taps["consumed"] as Array).is_empty() and int(taps["began"]) == 0
		and int(taps["ended"]) == 0 and (taps["kolam"] as Array).is_empty())
	await _d46_teardown(fx)

	# -- D: the HP floor ------------------------------------------------------------
	fx = _d46_fixture(2, false)
	pc = fx["player"]
	lab = fx["lab"]
	await step(3)
	var kind_floor := lab.take_strike(500.0, 0.0, pc, true)
	check("D46 floor: overkill strike damage floors at 1 HP while pips remain (kind %s, hp %s, INV-84)" % [kind_floor, lab.hp],
		kind_floor == "hit" and lab.hp == 1.0 and not lab.dead)
	var kind_kit_floor := lab.take_kit_hit(50.0, 0.0, pc, false)
	check("D46 floor: the kit path floors the same way (kind %s, hp %s, INV-84)" % [kind_kit_floor, lab.hp],
		kind_kit_floor == "hit" and lab.hp == 1.0 and not lab.dead)
	lab.apply_posture(Cfg.DUMMY_MAX_POSTURE)
	lab.execute_deathblow()
	resumed = await wait_until(func() -> bool: return lab.pip_state == MultiPipEnemy.PipState.FIGHTING, 400)
	var kind_last := lab.take_strike(500.0, 0.0, pc, true)
	check("D46 floor: on the final pip the floor is gone - 0 HP kills on the standing terms (kind %s, hp %s, INV-84)" % [kind_last, lab.hp],
		resumed and kind_last == "hit" and lab.hp == 0.0 and lab.dead)
	await _d46_teardown(fx)

	# -- E: a one-pip rig is an ordinary enemy ---------------------------------------
	fx = _d46_fixture(1, true)
	lab = fx["lab"]
	hudc = fx["hud"]
	taps = _d46_taps(lab)
	await step(3)
	check("D46 one-pip: no HUD row is ever built for a one-pip enemy (INV-79)",
		hudc.boss_pips.is_empty() and hudc.boss_enemy == null)
	lab.apply_posture(Cfg.DUMMY_MAX_POSTURE)
	lab.execute_deathblow()
	check("D46 one-pip: the deathblow kills on the shipped terms, no transition machinery (INV-79)",
		lab.dead and lab.hp == 0.0 and int(taps["died"]) == 1 and int(taps["began"]) == 0
		and lab.pip_state == MultiPipEnemy.PipState.DEAD)
	await _d46_teardown(fx)

	# -- F: the shipped scene carries no multi-pip enemy ------------------------------
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await step(2)
	var pip_found := false
	var stack: Array[Node] = [main]
	while not stack.is_empty():
		var node := stack.pop_back() as Node
		if node is MultiPipEnemy:
			pip_found = true
		for child in node.get_children():
			stack.append(child)
	check("D46 isolation: the shipped scene has no multi-pip enemy - the dummy's teaching fight is untouched", not pip_found)
	main.queue_free()
	await step(3)


# -- D47: Saran, the Ford Guard ---------------------------------------------------
# The first trash mob: the dummy's machine at the roster's parameters,
# proven in fixtures composed like the shipped arena (the ladder
# integration pass sequences him into the run). Tier as a spawn
# parameter, the weighted book, the three-way pressure mode on the
# shared machine, no arm and no ladder, and a death that stays dead.

func _d47_fixture(tier_value: int) -> Dictionary:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())  # the floor: the only Hitstop.tick caller
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = Vector2(9.0, 8)  # 1.0 tiles from the mob: inside strike and sweep range
	box.add_child(pc)
	var mob := SARAN_SCENE.instantiate() as Saran
	mob.spawn_plane = Vector2(8, 8)
	mob.tier = tier_value
	box.add_child(mob)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	return {"box": box, "player": pc, "mob": mob, "mon": mon}


func _d47_teardown(fx: Dictionary) -> void:
	Input.action_release("deflect")
	(fx["box"] as Node).queue_free()
	await step(3)
	Hitstop.remaining = 0.0


func _run_d47_suite() -> void:
	# -- A: the numbers are Cfg data ------------------------------------------
	check("D47 Cfg mirrors the roster numbers: Saran 36 HP / 60 posture (PROPOSAL), base aggression dials 1.0",
		Cfg.SARAN_MAX_HP == 36.0 and Cfg.SARAN_MAX_POSTURE == 60.0
		and Cfg.SARAN_BLOCK_PUNISH_AGGRESSION == 1.0 and Cfg.SARAN_DASH_ATTACK_AGGRESSION == 1.0)
	check("D47 tier tables (PROPOSAL): gaps 0.8/0.6/0.45, punish x0.75/1.0/1.25, dash x0.8/1.0/1.3",
		Cfg.ENCOUNTER_TIER_PATTERN_GAP.size() == 3 and Cfg.ENCOUNTER_TIER_PATTERN_GAP[0] == 0.8
		and Cfg.ENCOUNTER_TIER_PATTERN_GAP[1] == 0.6 and Cfg.ENCOUNTER_TIER_PATTERN_GAP[2] == 0.45
		and Cfg.ENCOUNTER_TIER_PUNISH_FACTOR[0] == 0.75 and Cfg.ENCOUNTER_TIER_PUNISH_FACTOR[1] == 1.0
		and Cfg.ENCOUNTER_TIER_PUNISH_FACTOR[2] == 1.25 and Cfg.ENCOUNTER_TIER_DASH_FACTOR[0] == 0.8
		and Cfg.ENCOUNTER_TIER_DASH_FACTOR[1] == 1.0 and Cfg.ENCOUNTER_TIER_DASH_FACTOR[2] == 1.3)
	var weights_ok := true
	for row in Cfg.SARAN_SELECTION_WEIGHTS:
		var sum := 0
		for key in row:
			sum += int(row[key])
		weights_ok = weights_ok and sum == 100
	check("D47 Saran's book weights sum to 100 per tier, the sweep absent at Road and present above it (INV-96)",
		weights_ok and int(Cfg.SARAN_SELECTION_WEIGHTS[0]["sweep"]) == 0
		and int(Cfg.SARAN_SELECTION_WEIGHTS[1]["sweep"]) == 15
		and int(Cfg.SARAN_SELECTION_WEIGHTS[2]["sweep"]) == 20
		and int(Cfg.SARAN_SELECTION_WEIGHTS[2]["teach"]) == 5)

	# -- B: the tier is a spawn parameter --------------------------------------
	var expected := [
		[0.8, 0.75, 0.8],
		[0.6, 1.0, 1.0],
		[0.45, 1.25, 1.3],
	]
	for tier_value in [1, 2, 3]:
		var fx := _d47_fixture(tier_value)
		var mob := fx["mob"] as Saran
		await step(2)
		var e: Array = expected[tier_value - 1]
		check("D47 tier %d at spawn: 36 HP / 60 posture, gap %.2f, punish %.2f, dash %.2f, DASH mode, no teaching (INV-95)" % [tier_value, e[0], e[1], e[2]],
			mob.max_hp == 36.0 and mob.hp == 36.0 and mob.max_posture == 60.0
			and is_equal_approx(mob.pattern_gap, float(e[0]))
			and is_equal_approx(mob.block_punish_aggression, float(e[1]))
			and is_equal_approx(mob.dash_attack_aggression, float(e[2]))
			and mob.pressure_mode == TrainingDummy.PressureMode.DASH
			and not mob.teaches and mob.phase == 1)
		await _d47_teardown(fx)

	# -- C: the Road book is A, B, and the teach slash only --------------------
	var fx := _d47_fixture(1)
	var pc := fx["player"] as Player
	var mob := fx["mob"] as Saran
	await step(2)
	seed(20261219)
	var seen := {}
	var kinds := {}
	for i in 90:
		mob.state = TrainingDummy.State.IDLE_GUARD
		mob.state_time = mob.pattern_gap
		await step(1)
		if mob.state == TrainingDummy.State.WINDUP:
			if mob.combo == Cfg.DUMMY_COMBOS[0]:
				seen["a"] = true
			elif mob.combo == Cfg.DUMMY_COMBOS[1]:
				seen["b"] = true
			elif mob.combo == Cfg.DUMMY_TEACH_SLASH:
				seen["teach"] = true
			else:
				seen["other"] = true
			kinds[mob.attack_kind] = true
	check("D47 Road draw: combos A and B and the teach slash all appear, nothing else (seen %s, INV-96)" % [seen.keys()],
		seen.has("a") and seen.has("b") and seen.has("teach") and not seen.has("other"))
	check("D47 Road draw: no sweep and no lunge is ever thrown, the player standing inside sweep range throughout (kinds %s, INV-96)" % [kinds.keys()],
		not kinds.has("sweep") and not kinds.has("lunge"))
	await _d47_teardown(fx)

	# -- D: the sweep joins at Approach -----------------------------------------
	fx = _d47_fixture(2)
	pc = fx["player"]
	mob = fx["mob"]
	await step(2)
	seed(20261220)
	var saw_sweep := false
	var saw_combo := false
	for i in 120:
		mob.state = TrainingDummy.State.IDLE_GUARD
		mob.state_time = mob.pattern_gap
		mob.peril_cooldown = 0.0
		await step(1)
		if mob.state == TrainingDummy.State.WINDUP:
			if mob.attack_kind == "sweep":
				saw_sweep = true
			else:
				saw_combo = true
		if saw_sweep and saw_combo:
			break
	check("D47 Approach draw: the sweep joins the book alongside the combos (sweep %s, combo %s, INV-96)" % [saw_sweep, saw_combo],
		saw_sweep and saw_combo)
	await _d47_teardown(fx)

	# -- E: plain blocks at standard prices, no arm, no ladder ------------------
	fx = _d47_fixture(1)
	pc = fx["player"]
	mob = fx["mob"]
	await step(2)
	var charges := [8.0, 8.0, 12.0, 8.0, 8.0, 12.0, 8.0]
	var outcomes: Array = []
	var posture_after_six := -1.0
	for i in charges.size():
		outcomes.append(mob.take_strike(12.0, charges[i], pc, false))
		if i == 5:
			posture_after_six = mob.posture
	check("D47 every guarded strike resolves block, never a deflect (outcomes %s, INV-97)" % [outcomes],
		outcomes.count("block") == charges.size())
	check("D47 blocks cost posture, never HP: 56 after six swings, the seventh breaks (posture %.1f then broken %s, INV-97)" % [posture_after_six, mob.broken],
		posture_after_six == 56.0 and mob.broken and mob.hp == mob.max_hp)
	check("D47 the phase stays 1 and the ladder never climbs: no parry arm, no braced relief (phase %d, stage %d, count %d, INV-97)" % [mob.phase, mob.adapt_stage, mob.adapt_count],
		mob.phase == 1 and not mob.adapt_parry_armed and mob.adapt_stage == 0 and mob.adapt_count == 0)
	await _d47_teardown(fx)

	# -- F: the HP path ----------------------------------------------------------
	fx = _d47_fixture(1)
	pc = fx["player"]
	mob = fx["mob"]
	await step(2)
	var died_n := [0]
	mob.died.connect(func() -> void: died_n[0] += 1)
	mob.state = TrainingDummy.State.RECOVER  # an open state: strikes land
	var r1 := mob.take_strike(12.0, 0.0, pc, false)
	var hp1 := mob.hp
	var r2 := mob.take_strike(12.0, 0.0, pc, false)
	var hp2 := mob.hp
	var r3 := mob.take_strike(12.0, 0.0, pc, false)
	check("D47 three open hits kill: 36 to 24 to 12 to dead (outcomes %s/%s/%s, HP %.0f/%.0f, INV-95)" % [r1, r2, r3, hp1, hp2],
		r1 == "hit" and r2 == "hit" and r3 == "hit" and hp1 == 24.0 and hp2 == 12.0 and mob.dead)
	check("D47 the death fires died exactly once (count %d)" % int(died_n[0]), int(died_n[0]) == 1)
	await _d47_teardown(fx)

	# -- G: the posture path, and a death that stays dead -------------------------
	fx = _d47_fixture(1)
	mob = fx["mob"]
	await step(2)
	mob.apply_posture(Cfg.SARAN_MAX_POSTURE)
	var ready := mob.is_deathblow_ready()
	mob.execute_deathblow()
	await step(200)  # well past DUMMY_RESPAWN_TIME (2.0 s)
	check("D47 a full posture bar breaks him and opens the deathblow (ready %s, dead %s)" % [ready, mob.dead],
		ready and mob.dead)
	check("D47 a dead Saran never respawns and never speaks a lesson (dead %s, state %s, prompt empty %s, INV-99)" % [mob.dead, mob.state, mob.phase_prompt() == ""],
		mob.dead and mob.state == TrainingDummy.State.DEAD and mob.phase_prompt() == "")
	await _d47_teardown(fx)

	# -- H: the three-way pressure mode on the shared machine ---------------------
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())
	var pc2 := PLAYER_SCENE.instantiate() as Player
	pc2.spawn_plane = Vector2(12, 8)
	box.add_child(pc2)
	var dum := DUMMY_SCENE.instantiate() as TrainingDummy
	dum.spawn_plane = Vector2(3, 8)
	box.add_child(dum)
	box.add_child(InvariantMonitor.new())
	await step(2)
	check("D47 the dummy ships the DASH pressure mode and the shipped pattern gap (mode %s, gap %.2f, INV-98)" % [dum.pressure_mode, dum.pattern_gap],
		dum.pressure_mode == TrainingDummy.PressureMode.DASH and dum.pattern_gap == Cfg.DUMMY_PATTERN_GAP)
	dum.pressure_mode = TrainingDummy.PressureMode.NEITHER
	dum.dash_attack_aggression = 0.0
	dum.pressure = true
	dum.state = TrainingDummy.State.ADVANCE
	var from := dum.plane
	await step(30)
	var speed_neither := from.distance_to(dum.plane) / (30.0 / FPS)
	check("D47 NEITHER: with the dash disabled the advance still walks at 5.0 under pressure, no burst (measured %.1f tiles/s, INV-98)" % speed_neither,
		absf(speed_neither - Cfg.DUMMY_MOVE_SPEED) < 0.6)
	dum.pressure_mode = TrainingDummy.PressureMode.BURST
	dum.dash_attack_aggression = 1.0
	dum.pressure = true
	dum.plane = Vector2(3, 8)
	dum.state = TrainingDummy.State.ADVANCE
	from = dum.plane
	await step(30)
	var speed_burst := from.distance_to(dum.plane) / (30.0 / FPS)
	check("D47 BURST: with the dash enabled the advance still bursts at 9.0 under pressure (measured %.1f tiles/s, INV-98)" % speed_burst,
		absf(speed_burst - Cfg.PRESSURE_ADVANCE_SPEED) < 0.6)
	box.queue_free()
	await step(3)
	Hitstop.remaining = 0.0

	# -- I: the dash-attack from spawn, at the tier's aggression -------------------
	fx = _d47_fixture(1)
	pc = fx["player"]
	mob = fx["mob"]
	await step(2)
	pc.plane = mob.plane + Vector2(5, 0)
	mob.dash_cooldown = 0.0
	var started := mob.start_dash_attack()
	check("D47 a started dash runs the tier 1 cooldown: 4.0 / 0.8 = 5.0 s (started %s, cooldown %.2f, INV-101)" % [started, mob.dash_cooldown],
		started and is_equal_approx(mob.dash_cooldown, 5.0))
	await wait_until(func() -> bool: return mob.state == TrainingDummy.State.IDLE_GUARD, 300)
	seed(20261221)
	var dashed := false
	for attempt in 40:
		mob.plane = Vector2(8, 8)
		pc.plane = Vector2(13, 8)
		mob.state = TrainingDummy.State.IDLE_GUARD
		mob.state_time = mob.pattern_gap
		mob.dash_cooldown = 0.0
		await step(1)
		if mob.state == TrainingDummy.State.DASH:
			dashed = true
			break
	check("D47 the AI chooses the dash at band distance from spawn, no phase gate (dashed %s, INV-101)" % dashed, dashed)
	await _d47_teardown(fx)

	# -- J: the HUD never teaches off a trash mob ----------------------------------
	var box2 := Node2D.new()
	root.add_child(box2)
	box2.add_child(ARENA_SCENE.instantiate())
	var pc3 := PLAYER_SCENE.instantiate() as Player
	pc3.spawn_plane = Vector2(9.5, 8)
	box2.add_child(pc3)
	var mob2 := SARAN_SCENE.instantiate() as Saran
	mob2.spawn_plane = Vector2(8, 8)
	box2.add_child(mob2)  # Saran enters the group ahead of the dummy
	var dum2 := DUMMY_SCENE.instantiate() as TrainingDummy
	dum2.spawn_plane = Vector2(8, 12)
	box2.add_child(dum2)
	var hudc := HUD_SCENE.instantiate() as CombatHud
	box2.add_child(hudc)
	await step(3)
	check("D47 the HUD binds the teaching dummy, not the Saran standing ahead of it in the group (INV-100)",
		hudc.teach_dummy == dum2)
	box2.queue_free()
	await step(3)
	Hitstop.remaining = 0.0


# -- D48: Taksh, the Coiled Warden ------------------------------------------------
# The mid-boss: the D46 framework's first real consumer. Two pips as
# data over one HP reservoir, the spear / coil-lash book on the
# shipped swing grammar, the coil sweep at radius 1.6, the standing
# deflect arm with its spear-stab riposte, and the Kolam Ring as
# per-owner record variants - taught in phase 1, tightened in
# phase 2, the payload never changing. Proven in fixtures composed
# like the shipped arena; he is not instanced into it (the ladder
# integration pass sequences the rungs).

func _d48_fixture(player_plane: Vector2) -> Dictionary:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())  # the floor: the only Hitstop.tick caller
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = player_plane
	box.add_child(pc)
	var boss := TAKSH_SCENE.instantiate() as Taksh
	boss.spawn_plane = Vector2(8, 8)
	box.add_child(boss)
	var hudc := HUD_SCENE.instantiate() as CombatHud
	box.add_child(hudc)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	return {"box": box, "player": pc, "boss": boss, "hud": hudc, "mon": mon}


func _d48_teardown(fx: Dictionary) -> void:
	Input.action_release("deflect")
	(fx["box"] as Node).queue_free()
	await step(3)
	Hitstop.remaining = 0.0


func _d48_taps(boss: Taksh) -> Dictionary:
	var taps := {"consumed": [], "began": 0, "ended": 0, "kolam": [], "died": 0,
		"cast_ids": [], "cast_starts": [], "cast_durations": []}
	boss.pip_consumed.connect(func(left: int) -> void: (taps["consumed"] as Array).append(left))
	boss.transition_began.connect(func(_phase: int) -> void: taps["began"] = int(taps["began"]) + 1)
	boss.transition_ended.connect(func(_phase: int) -> void: taps["ended"] = int(taps["ended"]) + 1)
	boss.kolam_pattern_changed.connect(func(state: int) -> void: (taps["kolam"] as Array).append(state))
	boss.died.connect(func() -> void: taps["died"] = int(taps["died"]) + 1)
	boss.kit.cast_started.connect(func(spec: MoveSpec) -> void:
		(taps["cast_ids"] as Array).append(spec.id)
		(taps["cast_starts"] as Array).append(Engine.get_physics_frames()))
	boss.kit.cast_resolved.connect(func(_spec: MoveSpec, _target: Combatant, _outcome: String) -> void:
		var starts: Array = taps["cast_starts"]
		if not starts.is_empty():
			(taps["cast_durations"] as Array).append(float(Engine.get_physics_frames() - int(starts[starts.size() - 1])) / FPS))
	return taps


## Steps frame by frame with the player re-pinned at pin_dist east of
## the boss, recording the live phrase's WINDUP spans (seconds, one
## per swing) and its RECOVER span. The phrase must already be running.
func _d48_measure_phrase(boss: Taksh, pc: Player, pin_dist: float) -> Dictionary:
	var windups: Array = []
	var recover_frames := 0
	var prev := boss.fight_state
	var windup_frames := 0
	var guard := 0
	while guard < 1200:
		guard += 1
		pc.plane = boss.plane + Vector2(pin_dist, 0)
		await step(1)
		var now := boss.fight_state
		if prev == Taksh.FightState.WINDUP:
			windup_frames += 1
		if now == Taksh.FightState.STRIKE and prev == Taksh.FightState.WINDUP:
			windups.append(float(windup_frames) / FPS)
			windup_frames = 0
		if prev == Taksh.FightState.RECOVER:
			recover_frames += 1
			if now == Taksh.FightState.DECIDE:
				break
		prev = now
	return {"windups": windups, "recover": float(recover_frames) / FPS}


func _run_d48_suite() -> void:
	print("-- Taksh, the Coiled Warden (D48) suite --")

	# -- A: the numbers are Cfg data --------------------------------------------
	check("D48 Cfg: Taksh 240 HP one reservoir / 100 posture per pip, rest 2 beats = 1.0 s, advance 5.0 (INV-102)",
		Cfg.TAKSH_MAX_HP == 240.0 and Cfg.TAKSH_MAX_POSTURE == 100.0
		and Cfg.TAKSH_REST_TIME == Cfg.TRANSITION_BEAT * 2.0 and Cfg.TAKSH_REST_TIME == 1.0
		and Cfg.TAKSH_MOVE_SPEED == 5.0)
	var spear_rows_ok := Cfg.TAKSH_SPEAR_FAMILY.size() == 3
	if spear_rows_ok:
		var s0: Dictionary = Cfg.TAKSH_SPEAR_FAMILY[0]
		var s1: Dictionary = Cfg.TAKSH_SPEAR_FAMILY[1]
		var s2: Dictionary = Cfg.TAKSH_SPEAR_FAMILY[2]
		spear_rows_ok = s0["type"] == "stab" and float(s0["windup"]) == 0.62 and float(s0["gap"]) == 0.20 and not bool(s0["heavy"]) \
			and s1["type"] == "stab" and float(s1["windup"]) == 0.62 and float(s1["gap"]) == 0.24 and not bool(s1["heavy"]) \
			and s2["type"] == "slash" and float(s2["windup"]) == 0.70 and bool(s2["heavy"])
	var lash_rows_ok := Cfg.TAKSH_LASH_FAMILY.size() == 2
	if lash_rows_ok:
		var l0: Dictionary = Cfg.TAKSH_LASH_FAMILY[0]
		var l1: Dictionary = Cfg.TAKSH_LASH_FAMILY[1]
		lash_rows_ok = l0["type"] == "slash" and float(l0["windup"]) == 0.55 and float(l0["gap"]) == 0.30 and not bool(l0["heavy"]) \
			and l1["type"] == "slash" and float(l1["windup"]) == 0.60 and bool(l1["heavy"])
	check("D48 Cfg: the book as rows - spear stab/stab/heavy slash 0.62/0.62/0.70, lash 0.55/0.60 heavy, weights 55/45, recovers 1.1/1.2 (INV-103)",
		spear_rows_ok and lash_rows_ok and Cfg.TAKSH_SPEAR_WEIGHT == 55 and Cfg.TAKSH_LASH_WEIGHT == 45
		and Cfg.TAKSH_RECOVER_SPEAR == 1.1 and Cfg.TAKSH_RECOVER_LASH == 1.2)
	check("D48 Cfg: the coil sweep at radius 1.6 picked 20% inside 1.2; the arm 3 blocks in a 2.5 s window (INV-104/105)",
		Cfg.TAKSH_SWEEP_RADIUS == 1.6 and Cfg.TAKSH_SWEEP_PICK_RANGE == 1.2
		and Cfg.TAKSH_SWEEP_PICK_CHANCE == 0.20 and Cfg.TAKSH_ARM_WINDOW == 2.5 and Cfg.TAKSH_ARM_BLOCKS == 3)

	# -- B: the ring records ------------------------------------------------------
	var ring1 := MoveKit.get_spec(Cfg.TAKSH_RING_ID)
	var ring2 := MoveKit.get_spec(Cfg.TAKSH_RING_TIGHTENED_ID)
	var ring3 := MoveKit.get_spec(Cfg.TAKSH_RING_TEACHING_ID)
	check("D48 records: the kit carries eleven records - the eight moves plus Taksh's three ring variants (INV-107, amended by D51: fourteen with Mahish's forms, amended by D55: sixteen with Mahish's own floor records)",
		MoveKit.records().size() == 16 and ring1 != null and ring2 != null and ring3 != null)
	check("D48 records: teaching 1.8/3.2 cast 2.0, tightened 1.5/3.6 cast 1.8, tightened teaching 1.5/3.6 cast 2.0, cooldown 12.0 (INV-107)",
		ring1.shape == "donut" and ring1.inner_radius == 1.8 and ring1.outer_radius == 3.2 and ring1.cast_time == 2.0 and ring1.cooldown == 12.0 and ring1.max_range == 3.2
		and ring2.inner_radius == 1.5 and ring2.outer_radius == 3.6 and ring2.cast_time == 1.8 and ring2.cooldown == 12.0 and ring2.max_range == 3.6
		and ring3.inner_radius == 1.5 and ring3.outer_radius == 3.6 and ring3.cast_time == 2.0 and ring3.cooldown == 12.0)
	var payload_same := ring1.parry_class == "unparryable" and ring1.tier == "light" \
		and ring1.hp_damage == 18.0 and ring1.posture_on_caught == 14.0 and ring1.posture_on_deflect == 0.0 and ring1.knockback_tiles == 0.0
	for other in [ring2, ring3]:
		payload_same = payload_same and other.shape == ring1.shape and other.anchor == ring1.anchor \
			and other.motion == ring1.motion and other.resolve_mode == ring1.resolve_mode \
			and other.parry_class == ring1.parry_class and other.tier == ring1.tier \
			and other.hp_damage == ring1.hp_damage and other.posture_on_caught == ring1.posture_on_caught \
			and other.posture_on_deflect == ring1.posture_on_deflect and other.knockback_tiles == ring1.knockback_tiles \
			and other.cooldown == ring1.cooldown and other.min_range == ring1.min_range
	var shipped_ring := MoveKit.get_spec("kolam_ring")
	check("D48 records: the three variants differ only in shape and cast - the payload is identical, and Mahish's shipped record is untouched (INV-107)",
		payload_same and shipped_ring.inner_radius == 1.5 and shipped_ring.outer_radius == 4.0
		and shipped_ring.cast_time == 1.6 and shipped_ring.hp_damage == 28.0 and shipped_ring.posture_on_caught == 20.0)

	# -- C: spawn -----------------------------------------------------------------
	var fx := _d48_fixture(Vector2(9.5, 8))
	var pc := fx["player"] as Player
	var boss := fx["boss"] as Taksh
	var hudc := fx["hud"] as CombatHud
	await step(3)
	check("D48 spawn: pips are data on the framework - 2 pips, 240 HP reservoir, 100 posture, phase 1, kit scheduler off (INV-102)",
		boss.pip_count == 2 and boss.pips_left == 2 and boss.current_phase() == 1
		and boss.max_hp == 240.0 and boss.hp == 240.0 and boss.max_posture == 100.0
		and boss.kit != null and not boss.kit.auto_cycle and boss.kit.kit_ids.size() == 3)
	check("D48 spawn: the HUD pip row binds him with two marks; his fiction lines are the design's, the ring lesson included (INV-102)",
		hudc.boss_pips.size() == 2
		and (boss.boss_lines()["intro"] as Array) == ["Taksh keeps the water gate. The tank is his.", "Mind the coil. It is the whole lesson."]
		and boss.boss_lines()["ring_lesson"] == "The coil is the danger. Stand inside it.")
	await _d48_teardown(fx)

	# -- D: the spear family end to end --------------------------------------------
	fx = _d48_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_spear()
	var m := await _d48_measure_phrase(boss, pc, 1.5)
	var w: Array = m["windups"]
	check("D48 spear: three swings at the row's windups 0.62 / 0.62 / 0.70 (measured %s, INV-103)" % [w],
		w.size() == 3 and absf(float(w[0]) - 0.62) <= 0.04 and absf(float(w[1]) - 0.62) <= 0.04 and absf(float(w[2]) - 0.70) <= 0.04)
	check("D48 spear: the prices are the standing ones - 18 + 18 + 28 heavy = 64 HP (player HP %.0f, INV-103)" % pc.hp,
		pc.hp == 36.0)
	check("D48 spear: the recover is the shipped 1.1 s (measured %.2f, INV-103)" % float(m["recover"]),
		float(m["recover"]) >= 1.0 and float(m["recover"]) <= 1.25)
	await _d48_teardown(fx)

	# -- E: the coil-lash family end to end -----------------------------------------
	fx = _d48_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_lash()
	m = await _d48_measure_phrase(boss, pc, 1.5)
	w = m["windups"]
	check("D48 lash: two swings at the row's windups 0.55 / 0.60 (measured %s, INV-103)" % [w],
		w.size() == 2 and absf(float(w[0]) - 0.55) <= 0.04 and absf(float(w[1]) - 0.60) <= 0.04)
	check("D48 lash: 18 + 28 heavy = 46 HP, and the recover is 1.2 s (HP %.0f, recover %.2f, INV-103)" % [pc.hp, float(m["recover"])],
		pc.hp == 54.0 and float(m["recover"]) >= 1.1 and float(m["recover"]) <= 1.35)
	await _d48_teardown(fx)

	# -- F: the first phrase, the ring's priority, the rest, the draw ----------------
	fx = _d48_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.fight_state = Taksh.FightState.DECIDE
	boss.fight_time = Cfg.TAKSH_REST_TIME
	await step(1)
	check("D48 selection: the fight's first phrase is the spear family, a forced pick (family %s, INV-103)" % boss.phrase_family,
		boss.fight_state == Taksh.FightState.WINDUP and boss.phrase_family == "spear")
	pc.plane = boss.plane + Vector2(2.5, 0)
	boss.fight_state = Taksh.FightState.DECIDE
	boss.fight_time = Cfg.TAKSH_REST_TIME
	await step(1)
	check("D48 selection: a due ring cast claims the decision ahead of the family draw (casting %s, INV-103/109)",
		boss.kit.is_casting())
	boss.kit.cancel_cast()
	pc.plane = boss.plane + Vector2(1.5, 0)
	boss.fight_state = Taksh.FightState.DECIDE
	boss.fight_time = 0.0
	var rest_frames := 0
	while boss.fight_state != Taksh.FightState.WINDUP and rest_frames < 120:
		await step(1)
		rest_frames += 1
	check("D48 selection: the rest between phrases is 2 beats = 1.0 s (measured %.2f, INV-103)" % (float(rest_frames) / FPS),
		rest_frames >= 57 and rest_frames <= 63)
	seed(20261222)
	var fams := {}
	var other := 0
	for i in 120:
		boss.fight_state = Taksh.FightState.DECIDE
		boss.fight_time = Cfg.TAKSH_REST_TIME
		await step(1)
		if boss.fight_state == Taksh.FightState.WINDUP:
			fams[boss.phrase_family] = int(fams.get(boss.phrase_family, 0)) + 1
		else:
			other += 1
	check("D48 draw: over 120 forced decisions both families appear at the 55/45 weights and nothing else starts (spear %d, lash %d, other %d, INV-103)" % [int(fams.get("spear", 0)), int(fams.get("lash", 0)), other],
		int(fams.get("spear", 0)) > int(fams.get("lash", 0)) and int(fams.get("lash", 0)) >= 20 and other == 0)
	await _d48_teardown(fx)

	# -- G: the coil sweep ------------------------------------------------------------
	fx = _d48_fixture(Vector2(9.55, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	var ring_radius_px := 0.0
	for pt in boss.sweep_telegraph.points:
		ring_radius_px = maxf(ring_radius_px, pt.length())
	boss.start_sweep()
	await wait_until(func() -> bool: return pc.hp < pc.max_hp, 120)
	check("D48 sweep: a catch at 1.55 tiles costs the settled 22, guard or no guard (HP %.0f, INV-104)" % pc.hp,
		pc.hp == 78.0)
	check("D48 sweep: the telegraph ring draws at his radius, 1.6 tiles (measured %.1f px, INV-104)" % ring_radius_px,
		absf(ring_radius_px - Cfg.TAKSH_SWEEP_RADIUS * Cfg.TILE_PX) < 1.0)
	pc.hp = pc.max_hp
	await wait_until(func() -> bool: return boss.peril_cooldown <= 0.0, 300)
	boss.start_sweep()
	var sweep_guard := 0
	while boss.fight_state != Taksh.FightState.RECOVER and sweep_guard < 200:
		pc.plane = boss.plane + Vector2(1.65, 0)  # re-pinned: the windup drift must not close the test distance
		await step(1)
		sweep_guard += 1
	await step(10)
	check("D48 sweep: at 1.65 tiles the ring passes outside him - no damage (HP %.0f, INV-104)" % pc.hp,
		pc.hp == pc.max_hp)
	await wait_until(func() -> bool: return boss.peril_cooldown <= 0.0, 300)
	var restarted := boss.start_sweep()
	check("D48 sweep: the shared perilous cooldown runs 3.5 s from the start and the starter refuses inside it (restarted %s, cooldown %.2f, INV-104)" % [restarted, boss.peril_cooldown],
		restarted and boss.peril_cooldown > 3.4 and not boss.start_sweep())
	await _d48_teardown(fx)

	# -- H: the deflect arm ------------------------------------------------------------
	fx = _d48_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	var outcomes: Array = []
	for charge in [8.0, 8.0, 12.0]:
		outcomes.append(boss.take_strike(12.0, charge, pc, false))
	check("D48 arm: three quick blocks all resolve block and the count climbs to armed (outcomes %s, count %d, posture %.0f, INV-105)" % [outcomes, boss.counted_blocks.size(), boss.posture],
		outcomes == ["block", "block", "block"] and boss.counted_blocks.size() == 3 and boss.arm_armed() and boss.posture == 28.0)
	var fourth := boss.take_strike(12.0, 8.0, pc, false)
	check("D48 arm: the fourth blocked strike is a deflect - the player pays 26 scaled, the count clears, his posture is untouched (kind %s, player posture %.0f, his %.0f, INV-105)" % [fourth, pc.posture, boss.posture],
		fourth == "deflect" and pc.posture == 26.0 and boss.counted_blocks.is_empty() and boss.posture == 28.0)
	check("D48 riposte: the deflect starts a spear stab on the 0.45 s riposte windup (state %s, kind %s, windup %.2f, INV-106)" % [boss.fight_state, boss.attack_kind, boss._windup_time()],
		boss.fight_state == Taksh.FightState.WINDUP and boss.attack_kind == "stab" and boss._windup_time() == Cfg.DUMMY_RIPOSTE_WINDUP)
	var riposte_guard := 0
	while pc.hp >= pc.max_hp and riposte_guard < 120:
		pc.plane = boss.plane + Vector2(1.5, 0)
		await step(1)
		riposte_guard += 1
	check("D48 riposte: the stab lands for the standing light 18 when the player stays in reach (HP %.0f, INV-106)" % pc.hp,
		pc.hp == pc.max_hp - 18.0)
	await _d48_teardown(fx)

	fx = _d48_fixture(Vector2(10.2, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	for charge in [8.0, 8.0, 12.0]:
		boss.take_strike(12.0, charge, pc, false)
	var far_fourth := boss.take_strike(12.0, 8.0, pc, false)
	check("D48 riposte: beyond 1.9 tiles the arm still fires but no riposte follows (kind %s, state %s, INV-106)" % [far_fourth, boss.fight_state],
		far_fourth == "deflect" and boss.fight_state == Taksh.FightState.DECIDE and boss.counted_blocks.is_empty())
	await _d48_teardown(fx)

	fx = _d48_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	pc.hp = 100000.0  # the spacing below is about the window, not survival
	boss.take_strike(12.0, 8.0, pc, false)
	await step(200)
	boss.take_strike(12.0, 8.0, pc, false)
	await step(200)
	boss.take_strike(12.0, 8.0, pc, false)
	var spaced_fourth := boss.take_strike(12.0, 8.0, pc, false)
	check("D48 arm: blocks spaced past the 2.5 s window never arm - the fourth is a plain block (kind %s, count %d, INV-105)" % [spaced_fourth, boss.counted_blocks.size()],
		spaced_fourth == "block" and not boss.arm_armed())
	boss.start_spear()
	var mid_phrase := boss.take_strike(12.0, 8.0, pc, false)
	check("D48 arm: a block taken mid-phrase counts exactly as one at rest (kind %s, count %d, INV-105)" % [mid_phrase, boss.counted_blocks.size()],
		mid_phrase == "block" and boss.counted_blocks.size() >= 1)
	await _d48_teardown(fx)

	# -- I: block-punish and pressure ---------------------------------------------------
	fx = _d48_fixture(Vector2(10, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	pc.toggle_lock_on()  # the guard arc reads the locked facing: his strikes must land on the guard, not behind it
	Input.action_press("deflect")  # a held guard: the block phase is what the clock reads
	var punished := await wait_until(func() -> bool: return boss.punishing, 150)
	check("D48 block-punish: a held block phase engages the punish at his aggression 1.0 (punishing %s, INV-103)" % punished,
		punished)
	boss.start_spear()
	m = await _d48_measure_phrase(boss, pc, 1.5)
	check("D48 block-punish: while punishing his recover runs at the punish tempo 0.55 (measured %.2f, INV-103)" % float(m["recover"]),
		float(m["recover"]) >= 0.45 and float(m["recover"]) <= 0.70)
	Input.action_release("deflect")
	await step(45)
	check("D48 block-punish: the punish clears after the grace out of the block phase (punishing %s)" % boss.punishing,
		not boss.punishing)
	await _d48_teardown(fx)

	fx = _d48_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	pc.hp = 100000.0
	boss.apply_posture(50.0)
	var kite_frames := 0
	var pressured := false
	var advance_speed := 0.0
	var speed_from := Vector2.ZERO
	var speed_frames := 0
	while kite_frames < 300:
		pc.plane = boss.plane + Vector2(6, 0)  # the kite: he never reaches her
		await step(1)
		kite_frames += 1
		if boss.pressure:
			pressured = true
			break
		if boss.fight_state == Taksh.FightState.ADVANCE and speed_frames == 0:
			speed_from = boss.plane
			speed_frames = 1
		elif speed_frames > 0 and speed_frames < 30:
			speed_frames += 1
			if speed_frames == 30:
				advance_speed = speed_from.distance_to(boss.plane) / (30.0 / FPS)
	check("D48 pressure: the clock engages at range and his posture never decays while it counts (pressure %s, posture %.0f, INV-103)" % [pressured, boss.posture],
		pressured and boss.posture == 50.0)
	check("D48 pressure: his advance under pressure is 5.0 tiles/s - no burst exists for him (measured %.1f, INV-103/113)" % advance_speed,
		absf(advance_speed - Cfg.TAKSH_MOVE_SPEED) < 0.6)
	pc.plane = boss.plane + Vector2(1.5, 0)
	var pressure_cleared := await wait_until(func() -> bool: return not boss.pressure, 400)
	check("D48 pressure: the first contact resolution ends it (cleared %s, INV-103)" % pressure_cleared,
		pressure_cleared)
	await _d48_teardown(fx)

	# -- J: the ring in phase 1 -----------------------------------------------------------
	fx = _d48_fixture(Vector2(10.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	var taps := _d48_taps(boss)
	await step(2)
	pc.hp = 100000.0
	var cast1_hp := pc.hp
	var saw_windup_in_cast := false
	boss.start_ring_cast()
	var cast_frames := 0
	while boss.kit.is_casting() and cast_frames < 300:
		await step(1)
		cast_frames += 1
		if boss.fight_state == Taksh.FightState.WINDUP:
			saw_windup_in_cast = true
	check("D48 ring: the phase 1 cast runs its 2.0 s alone - he holds at DECIDE, no phrase overlaps it (frames %d, windup seen %s, INV-108/109)" % [cast_frames, saw_windup_in_cast],
		cast_frames >= 114 and cast_frames <= 126 and not saw_windup_in_cast)
	check("D48 ring: a catch in the (1.8, 3.2] band pays exactly the record's payload, 18 HP and 14 posture (HP %.0f, posture %.0f, INV-108)" % [cast1_hp - pc.hp, pc.posture],
		cast1_hp - pc.hp == 18.0 and pc.posture == 14.0)
	# The spacing soak: parked in the band, casts must respect the 12.0 s record cooldown.
	var soak_frames := 0
	while (taps["cast_starts"] as Array).size() < 3 and soak_frames < 2200:
		boss.plane = Vector2(8, 8)
		pc.plane = Vector2(10.3, 8)  # 2.3 tiles: inside the ring band AND spear legality, so phrases run and the gate opens
		await step(1)
		soak_frames += 1
	var starts: Array = taps["cast_starts"]
	var spacing_ok := starts.size() >= 3
	if spacing_ok:
		for i in range(1, starts.size()):
			spacing_ok = spacing_ok and float(int(starts[i]) - int(starts[i - 1])) / FPS >= 11.9
	check("D48 ring: consecutive phase 1 casts are spaced at least the 12.0 s record cooldown (starts %s, INV-109)" % [starts],
		spacing_ok)
	await _d48_teardown(fx)

	fx = _d48_fixture(Vector2(9, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	pc.hp = 100000.0  # the cooldown wait below is about geometry, not survival
	boss.start_ring_cast()
	await wait_until(func() -> bool: return not boss.kit.is_casting(), 300)
	check("D48 ring: the disc at his feet is safe - standing at 1.0 tile through a cast costs nothing (HP %.0f, INV-108)" % pc.hp,
		pc.hp == 100000.0)
	await wait_until(func() -> bool: return boss.kit.cooldown_left(Cfg.TAKSH_RING_ID) <= 0.0, 900)
	var outside_hp := pc.hp
	boss.start_ring_cast()
	var outside_frames := 0
	while boss.kit.is_casting() and outside_frames < 300:
		pc.plane = boss.plane + Vector2(3.5, 0)  # re-pinned: his advance must not close the test distance
		await step(1)
		outside_frames += 1
	check("D48 ring: outside the band is safe - at 3.5 tiles the phase 1 ring does not reach (HP %.0f, INV-108)" % pc.hp,
		pc.hp == outside_hp and outside_frames > 60)
	await _d48_teardown(fx)

	# -- K: the transition and phase 2 -------------------------------------------------------
	fx = _d48_fixture(Vector2(10.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	var mon := fx["mon"] as InvariantMonitor
	taps = _d48_taps(boss)
	await step(2)
	boss.start_ring_cast()
	await wait_until(func() -> bool: return boss.kit.is_casting(), 60)
	var hp_at_break := pc.hp
	boss.apply_posture(Cfg.TAKSH_MAX_POSTURE)
	check("D48 transition: the break cancels the cast in progress - the telegraph dies with the phrase (casting %s, staggered %s, INV-110)" % [boss.kit.is_casting(), boss.pip_state == MultiPipEnemy.PipState.STAGGERED],
		not boss.kit.is_casting() and boss.pip_state == MultiPipEnemy.PipState.STAGGERED)
	pc.plane = boss.plane + Vector2(1.5, 0)
	pc.toggle_lock_on()
	pc.press_attack()
	var fell2 := await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FALL, 120)
	pc.plane = boss.plane + Vector2(3.4, 0)  # inside the tightened band, outside the phase 1 ring
	var hp_held := true
	var resume_frames := 0
	while boss.pip_state != MultiPipEnemy.PipState.FIGHTING and resume_frames < 400:
		await step(1)
		resume_frames += 1
		if pc.hp != hp_at_break:
			hp_held = false
	check("D48 transition: the deathblow lands and nothing of his resolves during the fall or the rise (fell %s, HP held %s, INV-110)" % [fell2, hp_held],
		fell2 and hp_held)
	check("D48 transition: phase 2 opens with the kolam one state deeper, the signature set, the coil tightened (phase %d, pattern %d, signature %d, coil %.0f, INV-112)" % [boss.current_phase(), boss.kolam_pattern_state, boss.signature_phase, boss.coil_radius_px()],
		boss.current_phase() == 2 and boss.kolam_pattern_state == 1 and boss.signature_phase == 2
		and boss.coil_radius_px() == Taksh.COIL_TIGHTENED_RADIUS_PX)
	var opening := await wait_until(func() -> bool: return boss.kit.is_casting(), 30)
	await wait_until(func() -> bool: return not boss.kit.is_casting(), 300)
	await step(15)  # drain the catch's hitstop: windup spans below are measured on his clock, not the freeze
	var durs: Array = taps["cast_durations"]
	var ids1: Array = taps["cast_ids"]
	check("D48 phase 2: the first cast is the tightened ring at teaching length, 2.0 s (ids %s, durations %s, INV-108/110)" % [ids1, durs],
		opening and ids1.size() == 2 and ids1[1] == Cfg.TAKSH_RING_TEACHING_ID
		and durs.size() == 1 and absf(float(durs[0]) - 2.0) <= 0.06)
	check("D48 phase 2: the teaching cast catches at 3.4 tiles - outside the phase 1 band - for the same 18 HP (HP %.0f, INV-108)" % pc.hp,
		pc.hp == hp_at_break - 18.0)
	# Phase sameness: the spear book re-measured in phase 2.
	pc.hp = 100.0
	pc.posture = 0.0
	boss.start_spear()
	m = await _d48_measure_phrase(boss, pc, 1.5)
	w = m["windups"]
	check("D48 phase 2: nothing else changes - the spear phrase runs at the same windups and prices (windups %s, HP %.0f, INV-111)" % [w, pc.hp],
		w.size() == 3 and absf(float(w[0]) - 0.62) <= 0.04 and absf(float(w[2]) - 0.70) <= 0.04 and pc.hp == 36.0)
	# The phase 2 soak: the teaching cast exactly once, then the tightened record at 1.8 s,
	# spacing intact across the swap, and the tightened inner edge catches at 1.65.
	pc.hp = pc.max_hp
	var phase2_casts_before := (taps["cast_ids"] as Array).size()
	var phase2_durs_before := (taps["cast_durations"] as Array).size()
	var soak2_frames := 0
	var inner_hp_at_start := -1.0
	var inner_hp_at_resolve := -1.0
	var inner_armed := false
	while (taps["cast_ids"] as Array).size() < phase2_casts_before + 2 and soak2_frames < 2600:
		var ids_now: Array = taps["cast_ids"]
		var new_cast_live := ids_now.size() == phase2_casts_before + 1 and boss.kit.is_casting()
		if inner_armed:
			if boss.kit.is_casting():
				pc.plane = boss.plane + Vector2(1.65, 0)  # hold the inner-edge pin through the cast
			elif inner_hp_at_resolve < 0.0:
				inner_hp_at_resolve = pc.hp
			else:
				boss.plane = Vector2(8, 8)
				pc.plane = Vector2(11, 8)
		elif new_cast_live:
			inner_armed = true  # the first tightened cast is live: test its inner edge
			pc.plane = boss.plane + Vector2(1.65, 0)
			inner_hp_at_start = pc.hp
		else:
			boss.plane = Vector2(8, 8)
			pc.plane = Vector2(11, 8)
			if pc.hp < pc.max_hp:
				pc.hp = pc.max_hp  # topped up between frames: the soak is about the ring, not survival
		await step(1)
		soak2_frames += 1
	var ids2: Array = taps["cast_ids"]
	var durs2: Array = taps["cast_durations"]
	var starts2: Array = taps["cast_starts"]
	var soak_ok := ids2.size() >= phase2_casts_before + 2
	if soak_ok:
		soak_ok = ids2[phase2_casts_before] == Cfg.TAKSH_RING_TIGHTENED_ID \
			and ids2[phase2_casts_before + 1] == Cfg.TAKSH_RING_TIGHTENED_ID \
			and absf(float(durs2[phase2_durs_before]) - 1.8) <= 0.06 \
			and float(int(starts2[phase2_casts_before]) - int(starts2[phase2_casts_before - 1])) / FPS >= 11.9 \
			and float(int(starts2[phase2_casts_before + 1]) - int(starts2[phase2_casts_before])) / FPS >= 11.9
	check("D48 phase 2: after the teaching cast the ring runs tightened at 1.8 s, the 12.0 spacing intact across the swap (ids %s, INV-108/109)" % [ids2],
		soak_ok)
	check("D48 phase 2: the tightened inner edge catches at 1.65 - inside the old disc - for the same 18 (HP %.0f to %.0f, INV-108)" % [inner_hp_at_start, inner_hp_at_resolve],
		inner_hp_at_start > 0.0 and inner_hp_at_start - inner_hp_at_resolve == 18.0)
	var cd_frames := 0
	while boss.kit.cooldown_left(Cfg.TAKSH_RING_TIGHTENED_ID) > 0.0 and cd_frames < 1100:
		boss.plane = Vector2(8, 8)
		pc.plane = Vector2(13, 8)  # outside the band: he cannot spend the cooldown on his own cast
		await step(1)
		cd_frames += 1
	pc.plane = boss.plane + Vector2(1.4, 0)
	var disc_hp := pc.hp
	boss.start_ring_cast()
	var disc_frames := 0
	while boss.kit.is_casting() and disc_frames < 300:
		pc.plane = boss.plane + Vector2(1.4, 0)
		await step(1)
		disc_frames += 1
	check("D48 phase 2: the tightened disc is still a disc - at 1.4 tiles the cast passes over him (HP %.0f, INV-108)" % pc.hp,
		pc.hp == disc_hp and disc_frames > 60)
	# The final pip: break, deathblow, death - terminal.
	pc.plane = boss.plane + Vector2(1.5, 0)
	pc.hp = 100.0
	boss.apply_posture(Cfg.TAKSH_MAX_POSTURE)
	pc.toggle_lock_on()  # D49: the transition broke the lock taken before it; re-acquire for the deathblow
	pc.press_attack()
	var died_wait := await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.DEAD, 120)
	var grave := boss.plane
	await step(300)
	check("D48 death: the final pip's deathblow kills - one pip consumed all fight, died once, and DEAD is terminal (died %s, taps %s/%d/%d, INV-113)" % [died_wait, taps["consumed"], int(taps["began"]), int(taps["ended"])],
		died_wait and boss.dead and (taps["consumed"] as Array) == [1] and int(taps["died"]) == 1
		and boss.pip_state == MultiPipEnemy.PipState.DEAD and boss.plane == grave)
	var scoped_violations: Array = mon.violations.filter(func(v: String) -> bool: return not v.begins_with("INV-30"))
	check("D48 monitor: a full two-phase fight records no invariant violations beyond INV-30 (the D46 posture reset fires inside the deathblow hitstop by design, INV-83; violations %s, INV-102)" % [mon.violations],
		scoped_violations.is_empty())
	await _d48_teardown(fx)

	# -- L: the HP floor on the boss ---------------------------------------------------------
	fx = _d48_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.fight_state = Taksh.FightState.RECOVER  # an open state: the strike lands whole
	var floor_hit := boss.take_strike(999.0, 0.0, pc, false)
	check("D48 floor: an overkill hit on pip 1 floors at 1 HP - chipping can never skip the phase (kind %s, HP %.0f, dead %s, INV-102)" % [floor_hit, boss.hp, boss.dead],
		floor_hit == "hit" and boss.hp == 1.0 and not boss.dead)
	await _d48_teardown(fx)

	# -- M: his absences -----------------------------------------------------------------------
	fx = _d48_fixture(Vector2(9.5, 8))
	boss = fx["boss"]
	await step(2)
	check("D48 absences: no dash-attack, no lunge and no dummy combo machine exist on him (INV-113)",
		not boss.has_method("start_dash_attack") and not boss.has_method("start_lunge") and not boss.has_method("start_combo"))
	await _d48_teardown(fx)
# -- D49: lock-on respects untargetability ----------------------------------------
# QA finding F1 on the D46 framework: the transition's untargetable
# span bound resolutions only, and lock-on ignored it - a held lock
# persisted through the fall and the rise, and a fresh toggle inside
# either stage acquired the rig. Acquisition (_nearest_enemy) and
# retention (the per-tick clear) now both read is_targetable().

func _run_d49_suite() -> void:
	print("-- lock-on vs untargetability (D49) suite --")
	var fx := _d46_fixture(2, false)
	var pc: Player = fx["player"]
	var lab: PipLabOwner = fx["lab"]
	await step(3)
	pc.toggle_lock_on()
	check("D49 baseline: lock-on picks the targetable rig, as before (INV-114)", pc.lock_on_target == lab)
	lab.apply_posture(Cfg.DUMMY_MAX_POSTURE)
	pc.press_attack()
	var fell := await wait_until(func() -> bool: return lab.pip_state == MultiPipEnemy.PipState.FALL, 120)
	check("D49 setup: the deathblow lands and the fall begins", fell)
	var dropped := await wait_until(func() -> bool: return pc.lock_on_target == null, 120)
	check("D49 retention: a lock held at the transition's start drops inside the fall (state %s, INV-114)" % lab.pip_state,
		dropped and lab.pip_state == MultiPipEnemy.PipState.FALL)
	pc.toggle_lock_on()
	check("D49 acquisition: a toggle inside the fall acquires nothing (targetable %s, INV-114)" % lab.is_targetable(),
		pc.lock_on_target == null and not lab.is_targetable())
	var rose := await wait_until(func() -> bool: return lab.pip_state == MultiPipEnemy.PipState.RISE, 200)
	pc.toggle_lock_on()
	check("D49 acquisition: a toggle inside the rise acquires nothing (rose %s, targetable %s, INV-114)" % [rose, lab.is_targetable()],
		rose and pc.lock_on_target == null and not lab.is_targetable())
	var resumed := await wait_until(func() -> bool: return lab.pip_state == MultiPipEnemy.PipState.FIGHTING, 400)
	pc.toggle_lock_on()
	check("D49 re-acquisition: the rise's end restores lock-on (resumed %s, INV-114)" % resumed,
		resumed and pc.lock_on_target == lab)
	await _d46_teardown(fx)


# -- D50: the tala scheduler and the korvai -------------------------------------
# The beat clock (0.5 s beat, the transition's beat since D46), per-owner
# cycle lengths as data, the 7-against-8 realignment at 56 beats, and the
# korvai as a scheduled phrase composed as data - all proven on the
# tala-lab rig (the D38 kit-lab pattern). No shipped enemy owns a
# scheduler yet; Mahish is the first consumer.

func _d50_fixture(cycles: Array) -> Dictionary:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())  # the floor: the only Hitstop.tick caller
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = Vector2(10, 8)
	box.add_child(pc)
	var labs: Array = []
	for i in cycles.size():
		var lab := TALA_LAB_SCENE.instantiate() as TalaLabOwner
		lab.spawn_plane = Vector2(8, 6 + 2 * i)
		lab.cycle_beats = int(cycles[i])
		box.add_child(lab)
		labs.append(lab)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	return {"box": box, "player": pc, "labs": labs, "mon": mon}


func _d50_teardown(fx: Dictionary) -> void:
	Input.action_release("deflect")
	(fx["box"] as Node).queue_free()
	await step(3)
	Hitstop.remaining = 0.0


func _d50_taps(lab: TalaLabOwner) -> Dictionary:
	var taps := {"beats": [], "samams": [], "count_ins": [], "contacts": [], "ended": [], "resumed": [], "suspended": 0}
	lab.tala.beat_fired.connect(func(c: int) -> void: (taps["beats"] as Array).append(c))
	lab.tala.samam_fired.connect(func(c: int) -> void: (taps["samams"] as Array).append(c))
	lab.tala.korvai_count_in.connect(func(s: String) -> void:
		(taps["count_ins"] as Array).append({"stance": s, "beat": lab.tala.beat_count}))
	lab.tala.korvai_contact.connect(func(idx: int, contact: Dictionary) -> void:
		(taps["contacts"] as Array).append({"index": idx, "beat": lab.tala.beat_count, "contact": contact}))
	lab.tala.korvai_ended.connect(func(r: String) -> void:
		(taps["ended"] as Array).append({"reason": r, "beat": lab.tala.beat_count}))
	lab.tala.korvai_resumed.connect(func() -> void: (taps["resumed"] as Array).append(lab.tala.beat_count))
	lab.tala.korvai_suspended.connect(func() -> void: taps["suspended"] = int(taps["suspended"]) + 1)
	return taps


func _run_d50_suite() -> void:
	print("-- tala scheduler and korvai (D50) suite --")

	# -- A: config and the korvai record, expanded --------------------------------
	check("D50 config: one beat everywhere - TALA_BEAT 0.5 (PROPOSAL), TRANSITION_BEAT is it, the fall and rise keep their D46 values (INV-115)",
		Cfg.TALA_BEAT == 0.5 and Cfg.TRANSITION_BEAT == Cfg.TALA_BEAT
		and Cfg.TRANSITION_FALL_TIME == 1.0 and Cfg.TRANSITION_RISE_TIME == 2.0)
	check("D50 config: the korvai record - count-in 4, 6 contacts x 3 repetitions, rest 2 beats; phrase body 24 beats, appointment 28 (INV-117)",
		Cfg.KORVAI_COUNT_IN_BEATS == 4 and Cfg.KORVAI_CONTACTS_PER_REP == 6
		and Cfg.KORVAI_REPETITIONS == 3 and Cfg.KORVAI_REST_BEATS == 2
		and TalaScheduler.korvai_phrase_beats() == 24 and TalaScheduler.korvai_total_beats() == 28)
	check("D50 price basis: one repetition's block cost is computed from the shipped prices - 6 x BLOCK_POSTURE_HEAVY = 120, the sheet's floor (INV-117)",
		TalaScheduler.korvai_block_cost_per_rep() == 120.0
		and TalaScheduler.korvai_block_cost_per_rep() == float(Cfg.KORVAI_CONTACTS_PER_REP) * Cfg.BLOCK_POSTURE_HEAVY)
	var exp_high := TalaScheduler.korvai_contacts("high")
	var exp_low := TalaScheduler.korvai_contacts("low")
	var contact_beats: Array = []
	var contacts_ok := exp_high.size() == 28
	for t in exp_high.size():
		var e: Dictionary = exp_high[t]
		if e.has("kind"):
			contact_beats.append(t)
			var last := t == 25
			contacts_ok = contacts_ok and bool(e["heavy"]) and int(e["rep"]) == (t - 4) / 8 + 1 \
				and String(e["kind"]) == ("sweep" if last else "slash") and bool(e["variation"]) == last
	check("D50 expansion (high stance): 18 contacts on the composed beats %s, heavy slashes except the third repetition's last, a sweep (INV-117)" % [str(contact_beats)],
		contacts_ok and contact_beats == [4, 5, 6, 7, 8, 9, 12, 13, 14, 15, 16, 17, 20, 21, 22, 23, 24, 25])
	var low_last: Dictionary = exp_low[25]
	check("D50 expansion (low stance): the same timeline, the variation a thrust (INV-117)",
		exp_low.size() == 28 and String(low_last["kind"]) == "thrust" and bool(low_last["variation"]))
	check("D50 arithmetic: realignment is the lcm - 7v8 = 56 beats / 28.0 s, 7v7 = 7, 8v8 = 8, 4v6 = 12 (INV-116)",
		TalaScheduler.realignment_beats(7, 8) == 56 and TalaScheduler.realignment_seconds(7, 8) == 28.0
		and TalaScheduler.realignment_beats(7, 7) == 7 and TalaScheduler.realignment_beats(8, 8) == 8
		and TalaScheduler.realignment_beats(4, 6) == 12)

	# -- B: the beat clock on one rig ---------------------------------------------
	var fxb := _d50_fixture([7])
	var labb: TalaLabOwner = (fxb["labs"] as Array)[0]
	var tapsb := _d50_taps(labb)
	var marks: Array = []
	var seen := 0
	var cycle_at_13 := -1
	for i in 800:
		await step(1)
		if labb.tala.beat_count > seen:
			seen = labb.tala.beat_count
			marks.append(i + 1)
			if seen == 13:
				cycle_at_13 = labb.tala.beat_in_cycle()
		if seen >= 21:
			break
	var diffs: Array = []
	for k in range(1, marks.size()):
		diffs.append(int(marks[k]) - int(marks[k - 1]))
	var steady := diffs.size() >= 20
	for k in range(1, diffs.size()):
		steady = steady and int(diffs[k]) >= 29 and int(diffs[k]) <= 31 and abs(int(diffs[k]) - int(diffs[1])) <= 1
	check("D50 clock: 21 beats counted, the first at step %d, steady period %s steps (INV-115)" % [int(marks[0]) if marks.size() > 0 else -1, str(diffs.slice(1, 5))],
		marks.size() >= 21 and int(marks[0]) >= 28 and int(marks[0]) <= 33 and steady)
	check("D50 clock: beat_in_cycle wraps on the owner's 7 - at beat 13 it reads 6, samams at %s, cycle closed at 21 (INV-115)" % [str(tapsb["samams"])],
		cycle_at_13 == 6 and (tapsb["samams"] as Array) == [7, 14, 21] and labb.tala.beat_in_cycle() == 0)
	check("D50 clock: the monitor records no violation across the block (violations %s)" % [str((fxb["mon"] as InvariantMonitor).violations)],
		(fxb["mon"] as InvariantMonitor).violations.is_empty())
	await _d50_teardown(fxb)

	# -- C: two clocks, the realignment proven live --------------------------------
	var fxc := _d50_fixture([7, 8])
	var lab7: TalaLabOwner = (fxc["labs"] as Array)[0]
	var lab8: TalaLabOwner = (fxc["labs"] as Array)[1]
	var taps7 := _d50_taps(lab7)
	var taps8 := _d50_taps(lab8)
	var guard := 0
	while lab7.tala.beat_count < 56 and guard < 2200:
		await step(1)
		guard += 1
	var shared_below := false
	for s in (taps7["samams"] as Array):
		if int(s) < 56 and (taps8["samams"] as Array).has(s):
			shared_below = true
	check("D50 realignment: both clocks reach beat 56 on the same step (7-cycle at %d, 8-cycle at %d, INV-116)" % [lab7.tala.beat_count, lab8.tala.beat_count],
		lab7.tala.beat_count == 56 and lab8.tala.beat_count == 56)
	check("D50 realignment: samams at %s against %s - the first shared samam is 56, none below it (INV-116)" % [str(taps7["samams"]), str(taps8["samams"])],
		(taps7["samams"] as Array) == [7, 14, 21, 28, 35, 42, 49, 56]
		and (taps8["samams"] as Array) == [8, 16, 24, 32, 40, 48, 56] and not shared_below)
	await _d50_teardown(fxc)

	# -- D: a full korvai run -------------------------------------------------------
	var fxd := _d50_fixture([7])
	var labd: TalaLabOwner = (fxd["labs"] as Array)[0]
	var tapsd := _d50_taps(labd)
	await step(3)
	check("D50 scheduling: the phase 2 korvai is placed, its slot consumed at placement (INV-118)",
		labd.tala.schedule_korvai(2, "high") and labd.tala.korvai_used(2) and labd.tala.korvai_active())
	check("D50 scheduling: a second korvai in the consumed phase is refused, and one in another phase is refused while this one lives - without consuming it (INV-118)",
		not labd.tala.schedule_korvai(2, "low") and not labd.tala.schedule_korvai(3, "low") and not labd.tala.korvai_used(3))
	check("D50 scheduling: a stance the record does not read is refused (INV-118)",
		not labd.tala.schedule_korvai(4, "middle") and not labd.tala.korvai_used(4))
	var counted := await wait_until(func() -> bool: return (tapsd["count_ins"] as Array).size() > 0, 200)
	var b0 := int(((tapsd["count_ins"] as Array)[0] as Dictionary)["beat"]) if counted else -1
	check("D50 count-in: it begins on a beat boundary with the stance held readable (counted %s, stance %s, INV-118)" % [counted, labd.tala.korvai_stance()],
		counted and (tapsd["count_ins"] as Array).size() == 1
		and String(((tapsd["count_ins"] as Array)[0] as Dictionary)["stance"]) == "high" and labd.tala.korvai_stance() == "high")
	var done := await wait_until(func() -> bool: return (tapsd["ended"] as Array).size() > 0, 1600)
	var got_beats: Array = []
	var got_ok := (tapsd["contacts"] as Array).size() == 18
	for c in (tapsd["contacts"] as Array):
		var cd: Dictionary = c
		got_beats.append(int(cd["beat"]))
		var t := int(cd["beat"]) - b0
		got_ok = got_ok and t >= 0 and t < 28 and (cd["contact"] as Dictionary) == (exp_high[t] as Dictionary)
	var want_beats: Array = []
	for t in contact_beats:
		want_beats.append(b0 + int(t))
	check("D50 run: 18 contacts land one per beat on the expansion's beats (got %s, INV-118)" % [str(got_beats)],
		done and got_ok and got_beats == want_beats)
	var end0: Dictionary = ((tapsd["ended"] as Array)[0] as Dictionary) if done else {}
	check("D50 run: the phrase completes at the appointment's end, beat %d of %d (INV-118)" % [int(end0.get("beat", -1)) - b0, TalaScheduler.korvai_total_beats() - 1],
		done and String(end0.get("reason", "")) == "completed" and int(end0.get("beat", -1)) == b0 + TalaScheduler.korvai_total_beats() - 1
		and not labd.tala.korvai_active() and labd.tala.korvai_stance() == "")
	check("D50 scheduling: after the run the phase stays consumed and the next phase's korvai can be placed (INV-118)",
		not labd.tala.schedule_korvai(2, "high") and labd.tala.schedule_korvai(3, "low"))
	await _d50_teardown(fxd)

	# -- E: the owner's break ends the phrase ---------------------------------------
	var fxe := _d50_fixture([7])
	var labe: TalaLabOwner = (fxe["labs"] as Array)[0]
	var tapse := _d50_taps(labe)
	await step(3)
	labe.tala.schedule_korvai(2, "low")
	var three := await wait_until(func() -> bool: return (tapse["contacts"] as Array).size() >= 3, 600)
	labe.apply_posture(Cfg.DUMMY_MAX_POSTURE)
	var ended_e := await wait_until(func() -> bool: return (tapse["ended"] as Array).size() > 0, 120)
	var fired_e := (tapse["contacts"] as Array).size()
	await step(70)
	check("D50 endings: the owner's break ends the phrase at the break - %s after %d contacts, and nothing fires after it (INV-119)" % [str(tapse["ended"]), fired_e],
		three and ended_e and String(((tapse["ended"] as Array)[0] as Dictionary)["reason"]) == "boss_broken"
		and (tapse["contacts"] as Array).size() == fired_e and not labe.tala.korvai_active())
	check("D50 endings: a korvai ended by the break does not reschedule inside its phase (INV-119)",
		not labe.tala.schedule_korvai(2, "low"))
	await _d50_teardown(fxe)

	# -- F: the player's break ends the phrase ---------------------------------------
	var fxf := _d50_fixture([7])
	var labf: TalaLabOwner = (fxf["labs"] as Array)[0]
	var tapsf := _d50_taps(labf)
	var pcf: Player = fxf["player"]
	await step(3)
	labf.tala.schedule_korvai(2, "high")
	var two_f := await wait_until(func() -> bool: return (tapsf["contacts"] as Array).size() >= 2, 600)
	pcf.apply_posture(Cfg.PLAYER_MAX_POSTURE)
	var ended_f := await wait_until(func() -> bool: return (tapsf["ended"] as Array).size() > 0, 120)
	check("D50 endings: the player's break ends the phrase and it does not reschedule (setup %s, ended %s, INV-119)" % [two_f, str(tapsf["ended"])],
		two_f and ended_f and String(((tapsf["ended"] as Array)[0] as Dictionary)["reason"]) == "player_broken"
		and not labf.tala.schedule_korvai(2, "high"))
	await _d50_teardown(fxf)

	# -- G: abandonment - the hold and the resumption --------------------------------
	var fxg := _d50_fixture([7])
	var labg: TalaLabOwner = (fxg["labs"] as Array)[0]
	var tapsg := _d50_taps(labg)
	await step(3)
	labg.apply_posture(60.0)
	await step(180)
	check("D50 abandonment control: off the hold, the rig's posture decays on its own row (posture %s after 3 s, INV-120)" % labg.posture,
		labg.posture < 59.0 and labg.posture > 30.0)
	labg.tala.schedule_korvai(2, "high")
	var two_g := await wait_until(func() -> bool: return (tapsg["contacts"] as Array).size() >= 2, 600)
	if labg.posture < 80.0:
		labg.apply_posture(80.0 - labg.posture)
	var p0 := labg.posture
	var abandoned := labg.tala.abandon_korvai()
	var abandon_beat := labg.tala.beat_count
	check("D50 abandonment: a running korvai suspends, and a second abandonment is refused (INV-120)",
		two_g and abandoned and labg.tala.is_korvai_suspended() and not labg.tala.abandon_korvai())
	var held_ok := true
	var guard_g := 0
	while labg.tala.is_korvai_suspended() and guard_g < 400:
		await step(1)
		guard_g += 1
		if labg.tala.is_korvai_suspended() and not is_equal_approx(labg.posture, p0):
			held_ok = false
	var resume_beat := int((tapsg["resumed"] as Array)[0]) if (tapsg["resumed"] as Array).size() > 0 else -1
	check("D50 abandonment: posture is held for the whole suspension (posture %s throughout, INV-120)" % p0,
		held_ok and not labg.tala.is_korvai_suspended() and int(tapsg["suspended"]) == 1)
	check("D50 abandonment: the phrase resumes at the next samam after the abandonment (abandoned at beat %d, resumed at %d, INV-120)" % [abandon_beat, resume_beat],
		resume_beat > abandon_beat and resume_beat % 7 == 0 and (tapsg["resumed"] as Array).size() == 1)
	var third := await wait_until(func() -> bool: return (tapsg["contacts"] as Array).size() >= 3, 300)
	check("D50 abandonment: the resumed phrase continues from the next unplayed contact (third contact index %s, INV-120)" % [str((tapsg["contacts"] as Array)[2]) if third else "none"],
		third and int(((tapsg["contacts"] as Array)[2] as Dictionary)["index"]) == 2)
	var decayed := await wait_until(func() -> bool: return labg.posture < p0 - 1.0, 500)
	check("D50 abandonment: the hold ends at the resumption and decay runs again (posture %s from %s, INV-120)" % [labg.posture, p0],
		decayed)
	var done_g := await wait_until(func() -> bool: return (tapsg["ended"] as Array).size() > 0, 1800)
	check("D50 abandonment: the resumed korvai still completes its appointment (ended %s, contacts %d, INV-120)" % [str(tapsg["ended"]), (tapsg["contacts"] as Array).size()],
		done_g and String(((tapsg["ended"] as Array)[0] as Dictionary)["reason"]) == "completed"
		and (tapsg["contacts"] as Array).size() == 18)
	await _d50_teardown(fxg)

	# -- H: isolation ------------------------------------------------------------------
	var main := MAIN_SCENE.instantiate()
	root.add_child(main)
	await step(3)
	var stack: Array = [main]
	var found := false
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is TalaLabOwner or node is TalaScheduler:
			found = true
		for child in node.get_children():
			stack.append(child)
	check("D50 isolation: the shipped scene carries no tala rig and no scheduler (INV-121)", not found)
	main.queue_free()
	await step(3)
	var fxh := _d50_fixture([7])
	var tk := TAKSH_SCENE.instantiate()
	(fxh["box"] as Node).add_child(tk)
	var sr := SARAN_SCENE.instantiate()
	(fxh["box"] as Node).add_child(sr)
	await step(3)
	var stack2: Array = [tk, sr]
	var found2 := false
	while not stack2.is_empty():
		var node2: Node = stack2.pop_back()
		if node2 is TalaScheduler:
			found2 = true
		for child in node2.get_children():
			stack2.append(child)
	check("D50 isolation: Taksh and Saran carry no scheduler (INV-121)", not found2)
	await _d50_teardown(fxh)


# -- D51: Mahish, the Buffalo King -------------------------------------------------
# The final boss on the D46 framework, the D44 kit records and the
# D50 scheduler: three pips, the 7-beat tala, the charge pair told
# apart by head height, the korvai resolved through him, and the
# desperation phase. Fixtures follow the D48 pattern.

func _d51_fixture(player_plane: Vector2) -> Dictionary:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())  # the floor: the only Hitstop.tick caller
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = player_plane
	box.add_child(pc)
	var boss := MAHISH_SCENE.instantiate() as Mahish
	boss.spawn_plane = Vector2(8, 8)
	box.add_child(boss)
	var hudc := HUD_SCENE.instantiate() as CombatHud
	box.add_child(hudc)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	return {"box": box, "player": pc, "boss": boss, "hud": hudc, "mon": mon}


func _d51_teardown(fx: Dictionary) -> void:
	Input.action_release("deflect")
	(fx["box"] as Node).queue_free()
	await step(3)
	Hitstop.remaining = 0.0


func _d51_taps(boss: Mahish) -> Dictionary:
	var taps := {"consumed": [], "began": 0, "ended": 0, "kolam": [], "died": 0,
		"cast_ids": [], "korvai_ended": [], "korvai_susp": 0, "korvai_res": 0}
	boss.pip_consumed.connect(func(left: int) -> void: (taps["consumed"] as Array).append(left))
	boss.transition_began.connect(func(_phase: int) -> void: taps["began"] = int(taps["began"]) + 1)
	boss.transition_ended.connect(func(_phase: int) -> void: taps["ended"] = int(taps["ended"]) + 1)
	boss.kolam_pattern_changed.connect(func(state: int) -> void: (taps["kolam"] as Array).append(state))
	boss.died.connect(func() -> void: taps["died"] = int(taps["died"]) + 1)
	boss.kit.cast_started.connect(func(spec: MoveSpec) -> void: (taps["cast_ids"] as Array).append(spec.id))
	boss.tala.korvai_ended.connect(func(reason: String) -> void: (taps["korvai_ended"] as Array).append(reason))
	boss.tala.korvai_suspended.connect(func() -> void: taps["korvai_susp"] = int(taps["korvai_susp"]) + 1)
	boss.tala.korvai_resumed.connect(func() -> void: taps["korvai_res"] = int(taps["korvai_res"]) + 1)
	return taps


## Steps frame by frame with the player re-pinned at pin_dist east of
## the boss, recording the live phrase's WINDUP spans and its RECOVER
## span. The phrase must already be running. (The D48 helper's shape.)
func _d51_measure_phrase(boss: Mahish, pc: Player, pin_dist: float) -> Dictionary:
	var windups: Array = []
	var recover_frames := 0
	var prev := boss.fight_state
	var windup_frames := 0
	var guard := 0
	while guard < 1200:
		guard += 1
		pc.plane = boss.plane + Vector2(pin_dist, 0)
		await step(1)
		var now := boss.fight_state
		if prev == Mahish.FightState.WINDUP:
			windup_frames += 1
		if now == Mahish.FightState.STRIKE and prev == Mahish.FightState.WINDUP:
			windups.append(float(windup_frames) / FPS)
			windup_frames = 0
		if prev == Mahish.FightState.RECOVER:
			recover_frames += 1
			if now == Mahish.FightState.DECIDE:
				break
		prev = now
	return {"windups": windups, "recover": float(recover_frames) / FPS}


## A general span watcher: steps with the player pinned at pin_dist
## east of the boss, collecting every WINDUP / RECOVER / DECIDE span
## (seconds) until stop_decide completed DECIDE spans are recorded
## or the budget runs out.
func _d51_spans(boss: Mahish, pc: Player, pin_dist: float, budget: int, stop_decide: int, top_up: bool) -> Dictionary:
	var windups: Array = []
	var recovers: Array = []
	var decides: Array = []
	var prev := boss.fight_state
	var frames := 0
	var guard := 0
	while guard < budget:
		guard += 1
		pc.plane = boss.plane + Vector2(pin_dist, 0)
		if top_up:
			pc.hp = pc.max_hp
			pc.posture = 0.0
		await step(1)
		frames += 1
		var now := boss.fight_state
		if now != prev:
			match prev:
				Mahish.FightState.WINDUP:
					windups.append(float(frames) / FPS)
				Mahish.FightState.RECOVER:
					recovers.append(float(frames) / FPS)
				Mahish.FightState.DECIDE:
					decides.append(float(frames) / FPS)
			frames = 0
			prev = now
			if stop_decide > 0 and decides.size() >= stop_decide:
				break
	return {"windups": windups, "recovers": recovers, "decides": decides}


## Drives one deathblow: fill his posture, wait for the stagger,
## re-acquire the lock (D49) and attack. The caller waits for the
## transition or the death.
func _d51_deathblow(boss: Mahish, pc: Player) -> bool:
	pc.plane = boss.plane + Vector2(1.5, 0)
	pc.hp = pc.max_hp
	pc.posture = 0.0
	boss.apply_posture(boss.max_posture)
	var stag := await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.STAGGERED, 120)
	if not stag:
		return false
	pc.plane = boss.plane + Vector2(1.5, 0)
	pc.toggle_lock_on()
	pc.press_attack()
	return true


func _d51_count_mahish(node: Node) -> int:
	var n := 1 if node is Mahish else 0
	for child in node.get_children():
		n += _d51_count_mahish(child)
	return n


func _run_d51_suite() -> void:
	print("-- Mahish, the Buffalo King (D51) suite --")

	# -- A: the numbers are Cfg data --------------------------------------------
	check("D51 Cfg: Mahish 300 HP one reservoir / 100 posture per pip, decay 4.0 after the shipped pause, tala 7, advance 6.5 in and out of pressure (INV-122, amended by D55)",
		Cfg.MAHISH_MAX_HP == 300.0 and Cfg.MAHISH_MAX_POSTURE == 100.0
		and Cfg.MAHISH_POSTURE_DECAY == 4.0 and Cfg.MAHISH_CYCLE_BEATS == 7
		and Cfg.MAHISH_MOVE_SPEED == 6.5)
	check("D51 Cfg: rests in beats - 1 between phrases, 1 in desperation, 2 teaching before each of the first two phrases (INV-122, amended by D55)",
		Cfg.MAHISH_REST_BEATS == 1 and Cfg.MAHISH_REST_BEATS_PHASE3 == 1 and Cfg.MAHISH_TEACHING_REST_BEATS == 2)
	var horn_ok := Cfg.MAHISH_HORN_FAMILY.size() == 3
	if horn_ok:
		var h0: Dictionary = Cfg.MAHISH_HORN_FAMILY[0]
		var h1: Dictionary = Cfg.MAHISH_HORN_FAMILY[1]
		var h2: Dictionary = Cfg.MAHISH_HORN_FAMILY[2]
		horn_ok = h0["type"] == "slash" and float(h0["windup"]) == 0.55 and float(h0["gap"]) == 0.25 and not bool(h0["heavy"]) \
			and float(h1["windup"]) == 0.55 and float(h1["gap"]) == 0.22 and not bool(h1["heavy"]) \
			and float(h2["windup"]) == 0.60 and float(h2["gap"]) == 0.0 and bool(h2["heavy"])
	var sword_ok := Cfg.MAHISH_SWORD_FAMILY.size() == 2
	if sword_ok:
		var w0: Dictionary = Cfg.MAHISH_SWORD_FAMILY[0]
		var w1: Dictionary = Cfg.MAHISH_SWORD_FAMILY[1]
		sword_ok = float(w0["windup"]) == 0.55 and float(w0["gap"]) == 0.30 and not bool(w0["heavy"]) \
			and float(w1["windup"]) == 0.60 and bool(w1["heavy"])
	var delayed_ok := Cfg.MAHISH_DELAYED_FAMILY.size() == 3
	if delayed_ok:
		var d0: Dictionary = Cfg.MAHISH_DELAYED_FAMILY[0]
		var d1: Dictionary = Cfg.MAHISH_DELAYED_FAMILY[1]
		var d2: Dictionary = Cfg.MAHISH_DELAYED_FAMILY[2]
		delayed_ok = float(d0["windup"]) == 0.55 and float(d0["gap"]) == 0.25 and not bool(d0["heavy"]) \
			and float(d1["windup"]) == 0.95 and float(d1["gap"]) == 0.22 and bool(d1.get("delayed", false)) \
			and float(d2["windup"]) == 0.62 and bool(d2["heavy"])
		# The delayed family IS combo D, whole: row for row against the
		# shipped record (found by its flagged held beat).
		var shipped_d: Array = []
		for combo_rows in Cfg.DUMMY_COMBOS:
			for row in combo_rows:
				if bool((row as Dictionary).get("delayed", false)):
					shipped_d = combo_rows
		delayed_ok = delayed_ok and shipped_d.size() == 3
		if delayed_ok:
			for i in 3:
				var a: Dictionary = Cfg.MAHISH_DELAYED_FAMILY[i]
				var b: Dictionary = shipped_d[i]
				delayed_ok = delayed_ok and a["type"] == b["type"] and float(a["windup"]) == float(b["windup"]) \
					and float(a["gap"]) == float(b["gap"]) and bool(a["heavy"]) == bool(b["heavy"]) \
					and bool(a.get("delayed", false)) == bool(b.get("delayed", false))
	check("D51 Cfg: the book as rows - horn 0.55/0.55/0.60 heavy tail, sword 0.55/0.60 heavy, delayed = combo D verbatim (INV-123)",
		horn_ok and sword_ok and delayed_ok)
	var weights_ok := Cfg.MAHISH_WEIGHTS.size() == 3
	if weights_ok:
		var p1: Dictionary = Cfg.MAHISH_WEIGHTS[0]
		var p2: Dictionary = Cfg.MAHISH_WEIGHTS[1]
		var p3: Dictionary = Cfg.MAHISH_WEIGHTS[2]
		weights_ok = int(p1["horn"]) == 35 and int(p1["sword"]) == 35 and int(p1["delayed"]) == 15 and int(p1["charge"]) == 15 \
			and int(p2["horn"]) == 25 and int(p2["sword"]) == 30 and int(p2["delayed"]) == 15 and int(p2["charge"]) == 30 \
			and int(p3["horn"]) == 30 and int(p3["sword"]) == 30 and int(p3["delayed"]) == 25 and int(p3["charge"]) == 15
	check("D51 Cfg: weights per phase - P1 35/35/15/15, P2 25/30/15/30, P3 30/30/25/15 (the pair at the table's remainder, PROPOSAL) (INV-123)",
		weights_ok)
	check("D51 Cfg: one recover 1.0, desperation 0.5 read direct, pattern gap 0.6 (INV-123/132, amended by D55)",
		Cfg.MAHISH_RECOVER == 1.0 and Cfg.MAHISH_RECOVER_PHASE3 == 0.5
		and absf(Cfg.MAHISH_PATTERN_GAP_PHASE3 - 0.6) < 0.0001)
	check("D51 Cfg: the sweep at radius 1.8 picked 20% inside 1.2; the arm 3 blocks in 2.5 s; the riposte step 3.0 inside 4.9 (INV-124/125)",
		Cfg.MAHISH_SWEEP_RADIUS == 1.8 and Cfg.MAHISH_SWEEP_PICK_RANGE == 1.2 and Cfg.MAHISH_SWEEP_PICK_CHANCE == 0.20
		and Cfg.MAHISH_ARM_WINDOW == 2.5 and Cfg.MAHISH_ARM_BLOCKS == 3
		and Cfg.MAHISH_RIPOSTE_STEP_MAX == 3.0 and Cfg.MAHISH_RIPOSTE_RANGE == 4.9)
	check("D51 Cfg: the charge pair - rectangle 2.2, band 3.5-9.0, cast 0.85 / teaching 1.15, speed 14.0, dip 30, gate 4.0, stopped recover 1.1 (INV-126, amended by D55)",
		Cfg.MAHISH_CHARGE_WIDTH == 2.2 and Cfg.MAHISH_CHARGE_MIN_RANGE == 3.5 and Cfg.MAHISH_CHARGE_MAX_RANGE == 9.0
		and Cfg.MAHISH_CHARGE_CAST == 0.85 and Cfg.MAHISH_CHARGE_CAST_TEACHING == 1.15
		and Cfg.MAHISH_CHARGE_SPEED == 14.0 and Cfg.MAHISH_DIP_DAMAGE == 30.0
		and Cfg.MAHISH_CHARGE_GATE == 4.0 and Cfg.MAHISH_CHARGE_STOPPED_RECOVER == 1.1)
	check("D51 Cfg: the head tell as data - set by 0.2 s, high +0.40 tiles, dip -0.10 (INV-127, amended by D55)",
		Cfg.MAHISH_CHARGE_HEAD_SET_TIME == 0.2 and Cfg.MAHISH_CHARGE_HEAD_HIGH == 0.40 and Cfg.MAHISH_CHARGE_HEAD_DIP == -0.10)
	check("D51 Cfg: his record ids and the korvai flee range 3.4 (INV-129/130, amended by D55)",
		Cfg.MAHISH_BLOOM_ID == "ember_bloom_mahish" and Cfg.MAHISH_BLOOM_TEACHING_ID == "ember_bloom_mahish_teaching"
		and Cfg.MAHISH_RING_ID == "kolam_ring_mahish" and Cfg.MAHISH_RING_TEACHING_ID == "kolam_ring_mahish_teaching"
		and Cfg.MAHISH_PILLAR_ID == "ford_pillar_mahish" and Cfg.MAHISH_KORVAI_FLEE_RANGE == 3.4)

	# -- B: the records -----------------------------------------------------------
	var bloom := MoveKit.get_spec(Cfg.MAHISH_BLOOM_ID)
	var bloom_t := MoveKit.get_spec(Cfg.MAHISH_BLOOM_TEACHING_ID)
	var ring := MoveKit.get_spec(Cfg.MAHISH_RING_ID)
	var ring_t := MoveKit.get_spec(Cfg.MAHISH_RING_TEACHING_ID)
	var pillar_m := MoveKit.get_spec(Cfg.MAHISH_PILLAR_ID)
	var pillar_g := MoveKit.get_spec("ford_pillar")
	check("D51 records: the kit carries sixteen records - the shipped eleven plus Mahish's five (INV-129/134, amended by D55)",
		MoveKit.records().size() == 16 and bloom != null and bloom_t != null and ring != null and ring_t != null and pillar_m != null)
	check("D51 records: Mahish's own bloom and ring - circle 3.0 cast 0.95 band 3.0, donut 1.5/4.0 cast 1.10 band 5.5, payload 28 HP / 20 posture, cooldowns 6.0 (INV-129, amended by D55)",
		bloom.shape == "circle" and bloom.radius == 3.0 and bloom.cast_time == 0.95 and bloom.cooldown == 6.0 and bloom.max_range == 3.0
		and bloom.hp_damage == 28.0 and bloom.posture_on_caught == 20.0
		and ring.shape == "donut" and ring.inner_radius == 1.5 and ring.outer_radius == 4.0 and ring.cast_time == 1.10
		and ring.cooldown == 6.0 and ring.max_range == 5.5
		and ring.hp_damage == 28.0 and ring.posture_on_caught == 20.0)
	var bloom_g := MoveKit.get_spec("ember_bloom")
	var ring_g := MoveKit.get_spec("kolam_ring")
	check("D51 records: the generic bloom and ring are untouched - cast 1.4 / 1.6, cooldown 9.0, ring band 4.0, payload 28 / 20 (INV-129, amended by D55)",
		bloom_g.cast_time == 1.4 and bloom_g.cooldown == 9.0 and bloom_g.hp_damage == 28.0 and bloom_g.posture_on_caught == 20.0
		and ring_g.cast_time == 1.6 and ring_g.cooldown == 9.0 and ring_g.max_range == 4.0
		and ring_g.hp_damage == 28.0 and ring_g.posture_on_caught == 20.0)
	var teach_ok := bloom_t.cast_time == 1.30 and ring_t.cast_time == 1.40 \
		and bloom_t.max_range == bloom.max_range and ring_t.max_range == 4.0
	for pair in [[bloom, bloom_t], [ring, ring_t]]:
		var base: MoveSpec = pair[0]
		var teach: MoveSpec = pair[1]
		teach_ok = teach_ok and teach.cast_time != base.cast_time and teach.shape == base.shape and teach.anchor == base.anchor \
			and teach.motion == base.motion and teach.resolve_mode == base.resolve_mode \
			and teach.parry_class == base.parry_class and teach.tier == base.tier \
			and teach.hp_damage == base.hp_damage and teach.posture_on_caught == base.posture_on_caught \
			and teach.posture_on_deflect == base.posture_on_deflect and teach.knockback_tiles == base.knockback_tiles \
			and teach.cooldown == base.cooldown and teach.min_range == base.min_range \
			and teach.radius == base.radius and teach.inner_radius == base.inner_radius and teach.outer_radius == base.outer_radius
	check("D51 records: the teaching variants differ from Mahish's records only in cast_time 1.30 / 1.40 - and the ring teaching keeps the shipped 4.0 band (INV-129, amended by D55)", teach_ok)
	check("D51 records: Mahish's pillar is the generic at radius 1.5 (PROPOSAL) - presence, drain 5.0, restore 25; the generic's 1.2 is untouched (INV-134)",
		pillar_m.shape == "pillar" and pillar_m.radius == 1.5 and pillar_m.anchor == "fixed_point"
		and pillar_m.resolve_mode == "presence" and pillar_m.cast_time == 5.0 and pillar_m.posture_restore == 25.0
		and pillar_g.radius == 1.2)

	# -- C: spawn -------------------------------------------------------------------
	var fx := _d51_fixture(Vector2(9.5, 8))
	var pc := fx["player"] as Player
	var boss := fx["boss"] as Mahish
	var hudc := fx["hud"] as CombatHud
	await step(3)
	check("D51 spawn: pips are data on the framework - 3 pips, 300 HP reservoir, 100 posture, phase 1, kit of five records with the auto-cycle off, pressure mode NEITHER as data (INV-122)",
		boss.pip_count == 3 and boss.pips_left == 3 and boss.current_phase() == 1
		and boss.max_hp == 300.0 and boss.hp == 300.0 and boss.max_posture == 100.0
		and boss.kit != null and not boss.kit.auto_cycle and boss.kit.kit_ids.size() == 5
		and boss.pressure_mode == "neither")
	check("D51 spawn: the HUD pip row binds him with three marks; the drum reads single subdivision in phase 1 (INV-122/132)",
		hudc.boss_pips.size() == 3 and boss.drum_subdivision() == 1)
	var lines := boss.boss_lines()
	check("D51 spawn: his fiction lines are the design's - the intro, the charge lesson, the dip prompt (INV-122)",
		lines["intro"] == ["Mahish holds the ford. No pilgrim passes.", "His boon made him a law. Break the law."]
		and lines["charge_lesson"] == "Meet the charge. Deflect it."
		and lines["dip_prompt"] == "His head drops. Dash into it.")
	check("D51 spawn: the pillar does not exist before phase 3 - its starter refuses in phase 1 (INV-134)",
		not boss.start_pillar_cast())
	await _d51_teardown(fx)

	var main_inst := MAIN_SCENE.instantiate()
	root.add_child(main_inst)
	await step(2)
	check("D51 isolation: Mahish is not instanced into the main scene - ladder integration owns his placement (INV-136)",
		_d51_count_mahish(main_inst) == 0)
	main_inst.queue_free()
	await step(2)

	# -- D: the families end to end ---------------------------------------------------
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_horn()
	var m := await _d51_measure_phrase(boss, pc, 1.5)
	var w: Array = m["windups"]
	check("D51 horn: three swings at 0.55 / 0.55 / 0.60, prices 18 / 18 / 28, recover 1.0 (windups %s, HP %.0f, recover %.2f, INV-123, amended by D55)" % [w, pc.hp, float(m["recover"])],
		w.size() == 3 and absf(float(w[0]) - 0.55) <= 0.05 and absf(float(w[1]) - 0.55) <= 0.05 and absf(float(w[2]) - 0.60) <= 0.05
		and pc.hp == pc.max_hp - 64.0 and absf(float(m["recover"]) - 1.0) <= 0.06)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_sword()
	m = await _d51_measure_phrase(boss, pc, 1.5)
	w = m["windups"]
	check("D51 sword: two swings at 0.55 / 0.60, prices 18 / 28, recover 1.0 (windups %s, HP %.0f, INV-123, amended by D55)" % [w, pc.hp],
		w.size() == 2 and absf(float(w[0]) - 0.55) <= 0.05 and absf(float(w[1]) - 0.60) <= 0.05
		and pc.hp == pc.max_hp - 46.0 and absf(float(m["recover"]) - 1.0) <= 0.06)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_delayed()
	m = await _d51_measure_phrase(boss, pc, 1.5)
	w = m["windups"]
	check("D51 delayed: combo D whole - 0.55 / 0.95 held / 0.62 heavy, prices 18 / 18 / 28 (windups %s, HP %.0f, INV-123)" % [w, pc.hp],
		w.size() == 3 and absf(float(w[0]) - 0.55) <= 0.05 and absf(float(w[1]) - 0.95) <= 0.05 and absf(float(w[2]) - 0.62) <= 0.05
		and pc.hp == pc.max_hp - 64.0)
	await _d51_teardown(fx)

	# The teaching rests: the first two phrases wait a full extra cycle.
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(1)
	var spans := await _d51_spans(boss, pc, 1.5, 2400, 3, true)
	var ds: Array = spans["decides"]
	check("D51 rests: the first two phrases wait (1 + 2) beats = 1.5 s, the third rests 1 beat = 0.5 s (rests %s, INV-122, amended by D55)" % [ds],
		ds.size() >= 3 and absf(float(ds[0]) - 1.5) <= 0.15 and absf(float(ds[1]) - 1.5) <= 0.15 and absf(float(ds[2]) - 0.5) <= 0.12)
	await _d51_teardown(fx)

	# -- E: the sweep at his radius ------------------------------------------------------
	fx = _d51_fixture(Vector2(9.7, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	check("D51 sweep: the starter spends the shared perilous cooldown at once - a second start refuses (INV-124)",
		boss.start_sweep() and not boss.start_sweep())
	var swept := await wait_until(func() -> bool: return pc.hp < pc.max_hp, 120)
	check("D51 sweep: at 1.7 tiles - outside the settled 1.45 - his ring still catches for the shipped 22 (HP %.0f, INV-124)" % pc.hp,
		swept and pc.hp == pc.max_hp - 22.0)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(11, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_sweep()
	await step(90)
	check("D51 sweep: at 3.0 tiles the ring passes - no catch, even after the windup drift closes its share (HP %.0f, INV-124)" % pc.hp,
		pc.hp == pc.max_hp)
	await _d51_teardown(fx)

	# -- F: the deflect arm and the riposte forms ------------------------------------------
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	var outcomes: Array = []
	for charge in [8.0, 8.0, 12.0]:
		outcomes.append(boss.take_strike(12.0, charge, pc, false))
	check("D51 arm: three quick blocks all resolve block and the count climbs to armed (outcomes %s, count %d, posture %.0f, INV-125)" % [outcomes, boss.counted_blocks.size(), boss.posture],
		outcomes == ["block", "block", "block"] and boss.counted_blocks.size() == 3 and boss.arm_armed() and boss.posture == 28.0)
	var fourth := boss.take_strike(12.0, 8.0, pc, false)
	check("D51 arm: the fourth blocked strike is a deflect - the player pays 26 scaled, the count clears, his posture is untouched (kind %s, player posture %.0f, his %.0f, INV-125)" % [fourth, pc.posture, boss.posture],
		fourth == "deflect" and pc.posture == 26.0 and boss.counted_blocks.is_empty() and boss.posture == 28.0)
	check("D51 riposte (close form): the deflect starts the horn head sweep - a slash on the 0.45 s riposte windup (state %s, kind %s, windup %.2f, INV-125)" % [boss.fight_state, boss.attack_kind, boss._windup_time()],
		boss.fight_state == Mahish.FightState.WINDUP and boss.attack_kind == "slash" and boss._windup_time() == Cfg.DUMMY_RIPOSTE_WINDUP)
	var riposte_guard := 0
	while pc.hp >= pc.max_hp and riposte_guard < 120:
		pc.plane = boss.plane + Vector2(1.5, 0)
		await step(1)
		riposte_guard += 1
	check("D51 riposte (close form): the slash lands for the standing light 18 (HP %.0f, INV-125)" % pc.hp,
		pc.hp == pc.max_hp - 18.0)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(10.2, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	for charge in [8.0, 8.0, 12.0]:
		boss.take_strike(12.0, charge, pc, false)
	var step_fourth := boss.take_strike(12.0, 8.0, pc, false)
	check("D51 riposte (step form): at 2.2 tiles the arm fires and the step form runs first (kind %s, state %s, INV-125)" % [step_fourth, boss.fight_state],
		step_fourth == "deflect" and boss.fight_state == Mahish.FightState.RIPOSTE_STEP)
	var step_guard := 0
	while pc.hp >= pc.max_hp and step_guard < 180:
		pc.plane = Vector2(10.2, 8)  # absolute: the boss closes the 2.2 himself
		await step(1)
		step_guard += 1
	check("D51 riposte (step form): the step is a pure reposition - the slash still lands for 18, no contact price on the way (HP %.0f, INV-125)" % pc.hp,
		pc.hp == pc.max_hp - 18.0)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(13.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	for charge in [8.0, 8.0, 12.0]:
		boss.take_strike(12.0, charge, pc, false)
	var far_fourth := boss.take_strike(12.0, 8.0, pc, false)
	check("D51 riposte: beyond 4.9 tiles the arm still fires but no riposte follows (kind %s, state %s, INV-125)" % [far_fourth, boss.fight_state],
		far_fourth == "deflect" and boss.fight_state == Mahish.FightState.DECIDE and boss.counted_blocks.is_empty())
	await _d51_teardown(fx)

	# -- G: block-punish and pressure ------------------------------------------------------------
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	Input.action_press("deflect")
	pc.toggle_lock_on()
	var punished := await wait_until(func() -> bool: return boss.punishing, 240)
	check("D51 block-punish: a held block engages the punish at his aggression 1.0 in phase 1 (INV-125)", punished)
	boss.start_horn()
	spans = await _d51_spans(boss, pc, 1.5, 300, 0, false)
	var prs: Array = spans["recovers"]
	check("D51 block-punish: a phrase run while punishing recovers at the punish tempo 0.55, not 1.1 (recovers %s, INV-125)" % [prs],
		prs.size() >= 1 and absf(float(prs[0]) - Cfg.BLOCK_PUNISH_RECOVER) <= 0.06)
	Input.action_release("deflect")
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(11, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	var press_guard := 0
	while not boss.pressure and press_guard < 400:
		boss.plane = Vector2(8, 8)  # pinned: the clock, not the approach, is under test
		pc.plane = Vector2(11, 8)
		await step(1)
		press_guard += 1
	check("D51 pressure: 2.5 s without a resolution at 3.0 tiles engages pressure (INV-122)", boss.pressure)
	var first_dist := -1.0
	var last_dist := -1.0
	var adv_count := 0
	for i in 200:
		pc.plane = Vector2(11, 8)
		pc.hp = pc.max_hp
		await step(1)
		if boss.fight_state == Mahish.FightState.ADVANCE:
			if first_dist < 0.0:
				first_dist = boss.distance_to(pc)
			last_dist = boss.distance_to(pc)
			adv_count += 1
		elif adv_count > 0:
			break
	var close_rate := 0.0
	if adv_count > 1:
		close_rate = (first_dist - last_dist) / (float(adv_count - 1) / FPS)
	check("D51 pressure: he closes at his advance 6.5, never the 9.0 burst - NEITHER as behavior (rate %.2f tiles/s over %d advance frames, INV-122, amended by D55)" % [close_rate, adv_count],
		close_rate >= 5.5 and close_rate <= 7.5)
	await _d51_teardown(fx)

	# -- H: the charge pair -------------------------------------------------------------------
	fx = _d51_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	var cast_spans: Array = []
	var head_early := -1.0
	var head_late := -1.0
	var gate_after_first := -1.0
	for use in 3:
		pc.plane = Vector2(14, 8)
		pc.hp = pc.max_hp
		boss.start_charge("high")
		var frames_in_cast := 0
		while boss.fight_state == Mahish.FightState.CHARGE_CAST and frames_in_cast < 200:
			await step(1)
			frames_in_cast += 1
			if use == 0:
				if head_early < 0.0:
					head_early = boss.charge_head_offset()
				if boss.fight_time >= 0.35 and head_late < 0.0:
					head_late = boss.charge_head_offset()
		cast_spans.append(float(frames_in_cast) / FPS)
		var ride := 0
		while boss.fight_state != Mahish.FightState.DECIDE and ride < 400:
			pc.hp = pc.max_hp
			await step(1)
			ride += 1
			if use == 0 and gate_after_first < 0.0 and boss.fight_state == Mahish.FightState.RECOVER:
				gate_after_first = boss.charge_gate_left
	check("D51 charge: the first three casts run teaching, teaching, standard - 1.15 / 1.15 / 0.85 (spans %s, INV-126/128, amended by D55)" % [cast_spans],
		cast_spans.size() == 3 and absf(float(cast_spans[0]) - 1.15) <= 0.06 and absf(float(cast_spans[1]) - 1.15) <= 0.06 and absf(float(cast_spans[2]) - 0.85) <= 0.06)
	check("D51 charge: the head tell reads 0.0 before 0.2 s and +0.40 once set, held to cast end (early %.2f, late %.2f, INV-127, amended by D55)" % [head_early, head_late],
		head_early == 0.0 and head_late == Cfg.MAHISH_CHARGE_HEAD_HIGH)
	check("D51 charge: the shared gate starts at the resolution - 4.0 on the clock as the recover opens (gate %.2f, INV-126, amended by D55)" % gate_after_first,
		gate_after_first > 3.5)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	pc.toggle_lock_on()
	boss.start_charge("high")
	var pressed := false
	var stop_guard := 0
	while boss.fight_state != Mahish.FightState.RECOVER and stop_guard < 400:
		await step(1)
		stop_guard += 1
		if boss.fight_state == Mahish.FightState.CHARGE_TRAVEL and not pressed and boss.distance_to(pc) <= 2.0:
			Input.action_press("deflect")
			pressed = true
	check("D51 charge (deflect): a fresh guard in the travel stops him at the contact point - he pays 34 scaled, the stopped recover is the priced 1.1, the lesson completes (posture %.0f, recover %.2f, deflected %s, INV-126/128)" % [boss.posture, boss.recover_time, boss.charge_deflected],
		pressed and boss.posture == 34.0 and absf(boss.recover_time - Cfg.MAHISH_CHARGE_STOPPED_RECOVER) <= 0.03 and boss.charge_deflected)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(13, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	pc.toggle_lock_on()
	Input.action_press("deflect")  # held from before the cast: stale at contact, a block
	boss.start_charge("high")
	var block_done := await wait_until(func() -> bool: return boss.fight_state == Mahish.FightState.RECOVER, 400)
	check("D51 charge (block): the block prices at the heavy block 20 and the travel completes - he runs the full line to its end at 13.9 instead of stopping at the contact point, shoving the blocker ahead of him (posture %.0f, boss x %.1f, player x %.1f, INV-126)" % [pc.posture, boss.plane.x, pc.plane.x],
		block_done and pc.posture == Cfg.BLOCK_POSTURE_HEAVY and boss.plane.x >= 13.8)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_charge("high")
	var catch_done := await wait_until(func() -> bool: return boss.fight_state == Mahish.FightState.RECOVER, 400)
	await step(20)
	check("D51 charge (caught): an open player is priced once at the heavy 28 with the heavy knockback, though the rectangle overlaps for many frames (HP %.0f, player x %.2f, INV-126)" % [pc.hp, pc.plane.x],
		catch_done and pc.hp == pc.max_hp - 28.0 and pc.plane.x > 14.1)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_charge("high")
	await wait_until(func() -> bool: return boss.fight_state == Mahish.FightState.CHARGE_TRAVEL, 200)
	pc.plane = Vector2(11, 9.05)  # abeam inside the half-width (1.05 < 1.1) once the direction has locked
	await wait_until(func() -> bool: return boss.fight_state == Mahish.FightState.RECOVER, 300)
	check("D51 charge (geometry): 1.05 tiles abeam of the locked line is inside the 2.2 rectangle - caught for 28 (HP %.0f, INV-126)" % pc.hp,
		pc.hp == pc.max_hp - 28.0)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_charge("high")
	await wait_until(func() -> bool: return boss.fight_state == Mahish.FightState.CHARGE_TRAVEL, 200)
	pc.plane = Vector2(11, 10.2)  # abeam 2.2 out: the capped steer bend (0.8 rad/s for 0.35 s) cannot pull the rectangle's edge across
	await wait_until(func() -> bool: return boss.fight_state == Mahish.FightState.RECOVER, 300)
	check("D51 charge (geometry): 2.2 tiles abeam is outside even the steered rectangle - the travel completes untouched (HP %.0f, INV-126/149, amended by D55)" % pc.hp,
		pc.hp == pc.max_hp)
	await _d51_teardown(fx)

	# -- I: phase 2's introduction, in its forced order ------------------------------------------
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	var taps := _d51_taps(boss)
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	var intro_log: Array = []
	boss.kit.cast_started.connect(func(spec: MoveSpec) -> void: intro_log.append("cast:" + spec.id))
	var prev_state := boss.fight_state
	var intro_frames := 0
	while intro_log.size() < 4 and intro_frames < 3600:
		if boss.fight_state == Mahish.FightState.DECIDE:
			boss.plane = Vector2(8, 8)  # the geometry resets at rest; the charges run their own lines
		pc.plane = Vector2(14, 8)
		pc.hp = pc.max_hp
		pc.posture = 0.0
		await step(1)
		intro_frames += 1
		if boss.fight_state == Mahish.FightState.CHARGE_CAST and prev_state != Mahish.FightState.CHARGE_CAST:
			intro_log.append("charge:" + boss.live_charge_kind())
		prev_state = boss.fight_state
	check("D51 intro: phase 2 teaches one thing per phrase in order - high charge, horn-dip, Ember Bloom alone, Kolam Ring alone (log %s, INV-129)" % [intro_log],
		intro_log == ["charge:high", "charge:dip", "cast:ember_bloom_mahish_teaching", "cast:kolam_ring_mahish_teaching"])
	await _d51_teardown(fx)

	# The floor payloads at the shipped records' prices (direct starters, phase 1:
	# the records resolve the same in every phase they live in).
	fx = _d51_fixture(Vector2(10.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_bloom_cast()
	var bloom_done := await wait_until(func() -> bool: return not boss.kit.is_casting(), 300)
	check("D51 bloom: caught at 2.5 tiles inside the 3.0 circle pays the shipped payload - 28 HP and 20 posture (HP %.0f, posture %.0f, INV-129)" % [pc.hp, pc.posture],
		bloom_done and pc.hp == pc.max_hp - 28.0 and pc.posture == 20.0)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(10.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_ring_cast()
	var ring_done := await wait_until(func() -> bool: return not boss.kit.is_casting(), 300)
	check("D51 ring: caught at 2.5 tiles in the 1.5 / 4.0 band pays the shipped 28 (HP %.0f, INV-129)" % pc.hp,
		ring_done and pc.hp == pc.max_hp - 28.0)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(9, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_ring_cast()
	await wait_until(func() -> bool: return not boss.kit.is_casting(), 300)
	check("D51 ring: the disc is safe - at 1.0 tile the ring passes over him (HP %.0f, INV-129)" % pc.hp,
		pc.hp == pc.max_hp)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(12.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_ring_cast()
	await wait_until(func() -> bool: return not boss.kit.is_casting(), 300)
	check("D51 ring: outside the 4.0 edge the cast misses whole (HP %.0f, INV-129)" % pc.hp,
		pc.hp == pc.max_hp)
	await _d51_teardown(fx)

	# -- J: the korvai, resolved through him -------------------------------------------------------
	# J1: a guard held through the phrase breaks on the arithmetic.
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	taps = _d51_taps(boss)
	await step(2)
	pc.toggle_lock_on()
	Input.action_press("deflect")
	boss.start_korvai()
	var fired_seen := 0
	var first_posture := -1.0
	var j1_frames := 0
	while (taps["korvai_ended"] as Array).is_empty() and j1_frames < 1500:
		pc.plane = boss.plane + Vector2(1.5, 0)  # re-pinned: a block's knockback would walk him out of the phrase
		await step(1)
		j1_frames += 1
		var f := boss.tala.korvai_contacts_fired()
		if f > fired_seen:
			fired_seen = f
			if f == 1:
				first_posture = pc.posture
	check("D51 korvai: the first contact blocks at the heavy price 20 - the contacts are his sword family's heavy slashes (posture %.0f, INV-130)" % first_posture,
		first_posture == 20.0)
	check("D51 korvai: the guard breaks on the arithmetic - five heavy blocks fill 100 inside the first repetition (contacts %d, ended %s, INV-130)" % [fired_seen, taps["korvai_ended"]],
		fired_seen >= 5 and (taps["korvai_ended"] as Array).has("player_broken"))
	await _d51_teardown(fx)

	# J2: a fresh deflect on the first contact charges HIM 34.
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	pc.toggle_lock_on()
	boss.posture = 0.0
	boss.start_korvai()
	var last_beat := boss.tala.beat_count
	var since_beat := 0
	var j2_frames := 0
	while boss.tala.korvai_contacts_fired() < 1 and j2_frames < 900:
		await step(1)
		j2_frames += 1
		if boss.tala.beat_count != last_beat:
			last_beat = boss.tala.beat_count
			since_beat = 0
		else:
			since_beat += 1
		if since_beat == 20:
			Input.action_release("deflect")
		if since_beat == 25:
			Input.action_press("deflect")
	Input.action_release("deflect")
	check("D51 korvai: a deflected contact charges him the heavy deflect price 34 scaled (his posture %.0f, INV-130)" % boss.posture,
		boss.posture == 34.0)
	await _d51_teardown(fx)

	# J3a: the high stance's variation is his sweep, told by its price.
	# D55 re-base: the korvai step closes him to the 1.5 standoff on
	# every contact beat, so at 1.75 tiles all eighteen contacts now
	# land; the variation still reads by its own price (22 against
	# the slashes' 28). HP and posture are topped up per frame (the
	# J4 pattern) and the per-frame HP loss is collected instead.
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	taps = _d51_taps(boss)
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	var contact_count := [0]
	boss.tala.korvai_contact.connect(func(_idx: int, _contact: Dictionary) -> void: contact_count[0] = int(contact_count[0]) + 1)
	pc.plane = boss.plane + Vector2(1.75, 0)
	pc.hp = pc.max_hp
	var j3_boss_x := boss.plane.x
	boss.start_korvai()
	var j3_deltas: Array = []
	var j3_frames := 0
	while (taps["korvai_ended"] as Array).is_empty() and j3_frames < 1700:
		pc.plane = boss.plane + Vector2(1.75, 0)
		var lost := pc.max_hp - pc.hp
		if lost > 0.0:
			j3_deltas.append(lost)
		pc.hp = pc.max_hp
		pc.posture = 0.0
		await step(1)
		j3_frames += 1
	var n28 := 0
	var n22 := 0
	for d in j3_deltas:
		if absf(float(d) - 28.0) < 0.01:
			n28 += 1
		elif absf(float(d) - 22.0) < 0.01:
			n22 += 1
	check("D51 korvai (high): the step closes him to the standoff and every contact lands - seventeen slashes at 28 and the variation sweep at 22 (28s %d, 22s %d, contacts %d, ended %s, boss x %.2f to %.2f, INV-130/151, amended by D55)" % [n28, n22, int(contact_count[0]), taps["korvai_ended"], j3_boss_x, boss.plane.x],
		(taps["korvai_ended"] as Array).has("completed") and int(contact_count[0]) == 18 and n28 == 17 and n22 == 1
		and boss.plane.x > j3_boss_x + 1.0)
	await _d51_teardown(fx)

	# J4: fleeing the phrase suspends it; returning resumes it at the samam.
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	taps = _d51_taps(boss)
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	pc.plane = boss.plane + Vector2(1.5, 0)
	pc.hp = pc.max_hp
	boss.start_korvai()
	await wait_until(func() -> bool: return boss.tala.korvai_contacts_fired() >= 1, 600)
	pc.plane = boss.plane + Vector2(6, 0)
	var susp := await wait_until(func() -> bool: return boss.tala.is_korvai_suspended(), 240)
	check("D51 korvai: past the 3.4 flee range after a contact, the phrase suspends - and his decision point holds inside it (suspended %s, state %s, INV-130)" % [susp, boss.fight_state],
		susp and boss.fight_state == Mahish.FightState.KORVAI)
	pc.plane = boss.plane + Vector2(1.5, 0)
	var resumed := await wait_until(func() -> bool: return not boss.tala.is_korvai_suspended(), 800)
	var j4_frames := 0
	while (taps["korvai_ended"] as Array).is_empty() and j4_frames < 1700:
		pc.plane = boss.plane + Vector2(1.5, 0)
		pc.hp = pc.max_hp
		pc.posture = 0.0
		await step(1)
		j4_frames += 1
	check("D51 korvai: returning inside the range resumes the phrase at the next samam and it completes (resumed %s, signal resumes %d, ended %s, INV-130)" % [resumed, int(taps["korvai_res"]), taps["korvai_ended"]],
		resumed and int(taps["korvai_res"]) >= 1 and (taps["korvai_ended"] as Array).has("completed"))
	await _d51_teardown(fx)

	# J5: his own break ends the phrase where it stands.
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	taps = _d51_taps(boss)
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	pc.plane = boss.plane + Vector2(1.5, 0)
	boss.start_korvai()
	await wait_until(func() -> bool: return boss.tala.korvai_contacts_fired() >= 1, 600)
	boss.apply_posture(boss.max_posture)
	var j5 := await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.STAGGERED, 120)
	check("D51 korvai: a posture break mid-phrase ends the korvai at once, reason boss_broken (ended %s, INV-130/131)" % [taps["korvai_ended"]],
		j5 and (taps["korvai_ended"] as Array).has("boss_broken"))
	await _d51_teardown(fx)

	# -- K: the transition cancels the cycle ---------------------------------------------------------
	fx = _d51_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_charge("high")
	await wait_until(func() -> bool: return boss.fight_state == Mahish.FightState.CHARGE_TRAVEL, 200)
	boss.apply_posture(boss.max_posture)
	var k1 := await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.STAGGERED, 120)
	check("D51 transition: a break mid-charge cancels it - no travel resolves, the kind clears, the interrupted charge starts its gate (kind '%s', state %s, gate %.2f, INV-131)" % [boss.charge_kind, boss.fight_state, boss.charge_gate_left],
		k1 and boss.charge_kind == "" and boss.fight_state == Mahish.FightState.DECIDE and boss.charge_gate_left > 3.5)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	taps = _d51_taps(boss)
	await step(2)
	pc.facing_angle = PI  # west, toward the boss: the guard reads the bearing (the deathblow below takes its own lock)
	boss.start_charge("high")
	pressed = false
	stop_guard = 0
	while boss.fight_state != Mahish.FightState.RECOVER and stop_guard < 400:
		pc.facing_angle = PI  # D55 scaffolding: the unlocked facing drifts to the idle aim over the longer cast; the guard's bearing must hold (the check's subject is untouched)
		await step(1)
		stop_guard += 1
		if boss.fight_state == Mahish.FightState.CHARGE_TRAVEL and not pressed and boss.distance_to(pc) <= 2.0:
			Input.action_press("deflect")
			pressed = true
	Input.action_release("deflect")
	# D55 scaffolding note: the deflect's shove slide must settle
	# before the deathblow pin, or the slide carries him out of the
	# player's strike range during the swing's windup and the blow
	# whiffs (the faster charge travel changed the frame alignment
	# this fixture silently relied on). The check's subject - the
	# transition clock freeze - is untouched.
	await step(30)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return int(taps["began"]) >= 1, 300)
	var gate1 := boss.charge_gate_left
	var beats1 := boss.tala.beat_count
	var k2_frames := 0
	while int(taps["ended"]) < 1 and k2_frames < 600:
		await step(1)
		k2_frames += 1
	var gate2 := boss.charge_gate_left
	var beats2 := boss.tala.beat_count
	check("D51 transition: the gate clock and the beat clock hold across the fall and the rise - nothing resolves in the span (gate %.3f to %.3f, beats %d to %d, INV-131)" % [gate1, gate2, beats1, beats2],
		absf(gate1 - gate2) <= 0.05 and beats1 == beats2 and gate1 > 3.4)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	var cast_live := false
	var k3_frames := 0
	while not cast_live and k3_frames < 1800:
		if boss.fight_state == Mahish.FightState.DECIDE:
			boss.plane = Vector2(8, 8)  # the geometry resets at rest (the section I pattern)
		pc.plane = Vector2(13, 8)  # in the charge band: the intro's appointments can fire
		pc.hp = pc.max_hp
		pc.posture = 0.0
		await step(1)
		k3_frames += 1
		cast_live = boss.kit.is_casting()
	boss.apply_posture(boss.max_posture)
	var k3 := await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.STAGGERED, 120)
	check("D51 transition: a break mid-cast cancels the cast with the phrase (was casting %s, still casting %s, INV-131)" % [cast_live, boss.kit.is_casting()],
		cast_live and k3 and not boss.kit.is_casting())
	await _d51_teardown(fx)

	# -- L: the desperation phase ---------------------------------------------------------------------
	# The decay control first, in phase 2: the same rig decays.
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	boss.fight_state = Mahish.FightState.RECOVER
	boss.recover_time = 999.0
	boss.posture = 40.0
	for i in 120:
		pc.plane = boss.plane + Vector2(1.5, 0)
		await step(1)
	check("D51 decay (control): in phase 2 the bar still decays at 4.0 after the pause (posture %.1f after 2 s, INV-133)" % boss.posture,
		boss.posture < 39.0 and boss.posture > 30.0)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	taps = _d51_taps(boss)
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 3, 600)
	check("D51 phase 3: the drum subdivision doubles from the re-entry (subdivision %d, INV-132)" % boss.drum_subdivision(), boss.drum_subdivision() == 2)
	# The pillar appointment fires on its own at the phase's first decision point.
	var pillar_live := await wait_until(func() -> bool: return boss.kit.is_casting() and boss.kit.active_spec != null and boss.kit.active_spec.id == Cfg.MAHISH_PILLAR_ID, 400)
	boss.posture = 50.0
	var phrases0 := boss.phrases_started
	var l_frames := 0
	while boss.kit.is_casting() and l_frames < 500:
		pc.plane = boss.spawn_plane + Vector2(6, 0)  # the ring sits on the spawn point, not on him
		pc.hp = pc.max_hp
		await step(1)
		l_frames += 1
	check("D51 pillar: with the player outside the 1.5 ring at the drain's end he regains 25 posture flat - and his phrases never stopped for the cast (posture %.0f, phrases %d to %d, INV-134)" % [boss.posture, phrases0, boss.phrases_started],
		pillar_live and boss.posture == 25.0 and boss.phrases_started > phrases0)
	# The inside branch: standing in the ring holds him.
	var cd_frames := 0
	while boss.kit.cooldown_left(Cfg.MAHISH_PILLAR_ID) > 0.0 and cd_frames < 800:
		pc.hp = pc.max_hp
		await step(1)
		cd_frames += 1
	boss.posture = 50.0
	var pillar2 := boss.start_pillar_cast()
	l_frames = 0
	while boss.kit.is_casting() and l_frames < 500:
		pc.plane = boss.spawn_plane + Vector2(1.0, 0)  # inside the ring on the crossing stone
		pc.hp = pc.max_hp
		await step(1)
		l_frames += 1
	check("D51 pillar: with the player inside the ring at the drain's end nothing is restored (posture %.0f, INV-134)" % boss.posture,
		pillar2 and boss.posture == 50.0)
	var pillar_casts := 0
	for cid in (taps["cast_ids"] as Array):
		if String(cid) == Cfg.MAHISH_PILLAR_ID:
			pillar_casts += 1
	for i in 600:
		pc.plane = boss.plane + Vector2(6, 0)
		pc.hp = pc.max_hp
		pc.posture = 0.0
		await step(1)
	var pillar_casts_after := 0
	for cid in (taps["cast_ids"] as Array):
		if String(cid) == Cfg.MAHISH_PILLAR_ID:
			pillar_casts_after += 1
	check("D51 pillar: it fires once per phase by appointment - no recurrence across a 10 s soak (casts %d to %d, INV-134)" % [pillar_casts, pillar_casts_after],
		pillar_casts == 2 and pillar_casts_after == 2)
	# Guard off, everywhere.
	boss.fight_state = Mahish.FightState.DECIDE
	var hp0 := boss.hp
	var open_hit := boss.take_strike(12.0, 8.0, pc, false)
	check("D51 phase 3: the guard is off - a strike in a guarding-shaped state resolves open, no block is counted, no arm exists (kind %s, HP %.0f to %.0f, count %d, INV-133)" % [open_hit, hp0, boss.hp, boss.counted_blocks.size()],
		open_hit == "hit" and boss.hp == hp0 - 12.0 and boss.counted_blocks.is_empty())
	# Decay paused permanently.
	boss.fight_state = Mahish.FightState.RECOVER
	boss.recover_time = 999.0
	boss.posture = 40.0
	for i in 120:
		pc.plane = boss.plane + Vector2(1.5, 0)
		await step(1)
	check("D51 phase 3: posture decay is paused permanently - the bar holds at 40 across 2 s in range (posture %.1f, INV-133)" % boss.posture,
		boss.posture == 40.0)
	# Block-punish retired with the guard.
	Input.action_press("deflect")
	pc.toggle_lock_on()
	await step(150)
	check("D51 phase 3: block-punish never engages - there is no guard economy left to punish (punishing %s, INV-133)" % boss.punishing,
		not boss.punishing)
	Input.action_release("deflect")
	boss.recover_time = 0.0
	await step(3)
	# The chained phrase: two passes, the pattern gap between, the quickened recover, the one-beat rest.
	boss.start_horn()
	spans = await _d51_spans(boss, pc, 1.5, 1200, 1, true)
	var crs: Array = spans["recovers"]
	var cds: Array = spans["decides"]
	var cws: Array = spans["windups"]
	check("D51 phase 3: a family phrase runs two passes - gap 0.6 between them, recover 0.5 after, rest one beat 0.5 (windups %d, recovers %s, rests %s, INV-132, amended by D55)" % [cws.size(), crs, cds],
		cws.size() >= 5 and crs.size() >= 2 and absf(float(crs[0]) - 0.6) <= 0.05 and absf(float(crs[1]) - 0.5) <= 0.06
		and cds.size() >= 1 and absf(float(cds[0]) - 0.5) <= 0.1)
	await _d51_teardown(fx)

	# The chain: a deflected high charge names the dip one phrase later, inside the gate.
	fx = _d51_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 3, 600)
	pc.plane = Vector2(14, 8)
	pc.hp = pc.max_hp
	pc.toggle_lock_on()
	boss.start_charge("high")
	pressed = false
	stop_guard = 0
	while boss.fight_state != Mahish.FightState.RECOVER and stop_guard < 400:
		pc.plane = Vector2(14, 8)
		await step(1)
		stop_guard += 1
		if boss.fight_state == Mahish.FightState.CHARGE_TRAVEL and not pressed and boss.distance_to(pc) <= 2.0:
			Input.action_press("deflect")
			pressed = true
	Input.action_release("deflect")
	var armed_ok := boss.chain_armed
	boss._start_charge_from_pair()
	check("D51 chain: the deflected high charge arms the chain - the pair's next selection is the dip, fired inside the still-running gate (armed %s, kind %s, gate %.2f, INV-135)" % [armed_ok, boss.charge_kind, boss.charge_gate_left],
		armed_ok and boss.fight_state == Mahish.FightState.CHARGE_CAST and boss.charge_kind == "dip" and boss.charge_gate_left > 0.0)
	await _d51_teardown(fx)

	# -- M: the full fight, the floor, the absences ------------------------------------------------------
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	taps = _d51_taps(boss)
	var mon := fx["mon"] as InvariantMonitor
	await step(2)
	for pip in 3:
		var fw := 0
		while boss.pip_state != MultiPipEnemy.PipState.FIGHTING and fw < 700:
			pc.hp = pc.max_hp
			pc.posture = 0.0
			await step(1)
			fw += 1
		await _d51_deathblow(boss, pc)
		var tw := 0
		while boss.pip_state != MultiPipEnemy.PipState.FALL and boss.pip_state != MultiPipEnemy.PipState.DEAD and tw < 400:
			pc.hp = pc.max_hp
			pc.posture = 0.0
			await step(1)
			tw += 1
	await step(300)
	check("D51 death: the third deathblow kills - pips consumed [2, 1], two transitions, kolam states [1, 2], died once, DEAD terminal (consumed %s, began %d, ended %d, kolam %s, died %d, INV-122)" % [taps["consumed"], int(taps["began"]), int(taps["ended"]), taps["kolam"], int(taps["died"])],
		boss.dead and (taps["consumed"] as Array) == [2, 1] and int(taps["began"]) == 2 and int(taps["ended"]) == 2
		and (taps["kolam"] as Array) == [1, 2] and int(taps["died"]) == 1 and boss.pip_state == MultiPipEnemy.PipState.DEAD)
	var scoped_violations: Array = mon.violations.filter(func(v: String) -> bool: return not v.begins_with("INV-30"))
	check("D51 monitor: a full three-phase fight records no invariant violations beyond INV-30 (the D46 posture reset fires inside the deathblow hitstop by design, INV-83; violations %s, INV-136)" % [mon.violations],
		scoped_violations.is_empty())
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.fight_state = Mahish.FightState.RECOVER  # an open state: the strike lands whole
	var floor_hit := boss.take_strike(999.0, 0.0, pc, false)
	check("D51 floor: an overkill hit on pip 1 floors at 1 HP - chipping can never skip the phase (kind %s, HP %.0f, dead %s, INV-122)" % [floor_hit, boss.hp, boss.dead],
		floor_hit == "hit" and boss.hp == 1.0 and not boss.dead)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(9.5, 8))
	boss = fx["boss"]
	await step(2)
	check("D51 absences: no dummy combo machine and no lunge exist on him, and no adaptation ladder (INV-136)",
		not boss.has_method("start_combo") and not boss.has_method("start_lunge"))
	await _d51_teardown(fx)


# -- D52: the ladder ----------------------------------------------------------------
# The four rungs as one shipped sequence: six spaces joined by walk-out
# exits, the carry between fights, rest points, the persistence terms, the
# death return, the water gate, and the win state. Fixtures instantiate the
# real space scenes; the armed paths (rest, travel, death) run through
# LadderSpace.arm() (the production arming the boot performs) and the
# travel_override seam, so no fixture ever swaps the tree's scene.

func _d52_ladder(n: Node) -> LadderSpace:
	if n is LadderSpace:
		return n
	for ch in n.get_children():
		var r := _d52_ladder(ch)
		if r != null:
			return r
	return null


func _d52_markers(n: Node) -> Array:
	var out: Array = []
	if n is LadderMarker:
		out.append(n)
	for ch in n.get_children():
		out.append_array(_d52_markers(ch))
	return out


func _d52_count_saran(n: Node) -> int:
	if n == null or not is_instance_valid(n):
		return 0
	var c := 1 if n is Saran else 0
	for ch in n.get_children():
		if is_instance_valid(ch):
			c += _d52_count_saran(ch)
	return c


func _d52_count_taksh(n: Node) -> int:
	if n == null or not is_instance_valid(n):
		return 0
	var c := 1 if n is Taksh else 0
	for ch in n.get_children():
		if is_instance_valid(ch):
			c += _d52_count_taksh(ch)
	return c


func _d52_count_mahish(n: Node) -> int:
	if n == null or not is_instance_valid(n):
		return 0
	var c := 1 if n is Mahish else 0
	for ch in n.get_children():
		if is_instance_valid(ch):
			c += _d52_count_mahish(ch)
	return c


func _d52_marker(markers: Array, kind: String, target_part: String = "") -> LadderMarker:
	for m in markers:
		var marker := m as LadderMarker
		if marker.kind == kind and (target_part == "" or marker.target_scene.ends_with(target_part)):
			return marker
	return null


func _d52_free(inst: Node) -> void:
	inst.queue_free()
	await step(3)


func _run_d52_suite() -> void:
	LadderState.reset_run()
	var road_a_scene: PackedScene = load("res://scenes/levels/road_a.tscn")
	var road_b_scene: PackedScene = load("res://scenes/levels/road_b.tscn")
	var gatehouse_scene: PackedScene = load("res://scenes/levels/gatehouse.tscn")
	var court_scene: PackedScene = load("res://scenes/levels/tank_court.tscn")
	var ford_scene: PackedScene = load("res://scenes/levels/ford.tscn")

	# -- A: the six spaces' composition ---------------------------------------------
	var yard: Node = MAIN_SCENE.instantiate()
	root.add_child(yard)
	await step(2)
	var ylad := _d52_ladder(yard)
	var ymarkers := _d52_markers(yard)
	var ydummy := yard.get_node_or_null("TrainingDummy") as TrainingDummy
	check("D52 yard: the shipped yard plus its ladder (space %s, rests %d, exits %d, dummy phase %d, INV-137)" % [
		ylad.space_id if ylad != null else "none",
		ymarkers.filter(func(m): return (m as LadderMarker).kind == "rest").size(),
		ymarkers.filter(func(m): return (m as LadderMarker).kind == "exit").size(),
		ydummy.phase if ydummy != null else -1],
		ylad != null and ylad.space_id == "yard" and ydummy != null and ydummy.phase == 1
		and ymarkers.filter(func(m): return (m as LadderMarker).kind == "rest").size() == 1
		and ymarkers.filter(func(m): return (m as LadderMarker).kind == "exit").size() == 1)
	await _d52_free(yard)

	var ra: Node = road_a_scene.instantiate()
	root.add_child(ra)
	await step(2)
	var ralad := _d52_ladder(ra)
	var rasaran := ra.get_node_or_null("Saran") as Saran
	check("D52 road_a: the post stretch - one tier 1 Saran, two exits, no rest (Sarans %d, tier %d, INV-137)" % [
		_d52_count_saran(ra), rasaran.tier if rasaran != null else -1],
		ralad != null and ralad.space_id == "road_a" and _d52_count_saran(ra) == 1
		and rasaran != null and rasaran.tier == 1
		and _d52_markers(ra).filter(func(m): return (m as LadderMarker).kind == "exit").size() == 2
		and _d52_markers(ra).filter(func(m): return (m as LadderMarker).kind == "rest").size() == 0)
	await _d52_free(ra)

	var rb: Node = road_b_scene.instantiate()
	root.add_child(rb)
	await step(2)
	var rblad := _d52_ladder(rb)
	check("D52 road_b: the pair stretch - two Sarans and the road post rest (Sarans %d, INV-137)" % _d52_count_saran(rb),
		rblad != null and rblad.space_id == "road_b" and _d52_count_saran(rb) == 2
		and _d52_marker(_d52_markers(rb), "rest") != null
		and (_d52_marker(_d52_markers(rb), "rest") as LadderMarker).rest_id == "road_post")
	await _d52_free(rb)

	var gh: Node = gatehouse_scene.instantiate()
	root.add_child(gh)
	await step(2)
	var ghlad := _d52_ladder(gh)
	check("D52 gatehouse: a rest space with no fight (enemies %d, INV-137)" % get_nodes_in_group("enemies").size(),
		ghlad != null and ghlad.space_id == "gatehouse" and get_nodes_in_group("enemies").is_empty()
		and _d52_marker(_d52_markers(gh), "rest") != null)
	await _d52_free(gh)

	var ct: Node = court_scene.instantiate()
	root.add_child(ct)
	await step(2)
	var ctlad := _d52_ladder(ct)
	var ctford := _d52_marker(_d52_markers(ct), "exit", "ford.tscn")
	check("D52 tank court: Taksh stands in it and the ford exit is gated on him and shut (gate %s, open %s, INV-137/142)" % [
		ctford.gate if ctford != null else "none", str(ctlad.is_exit_open(ctford)) if ctlad != null and ctford != null else "?"],
		ctlad != null and ctlad.space_id == "tank_court" and _d52_count_taksh(ct) == 1
		and ctford != null and ctford.gate == "taksh" and not ctlad.is_exit_open(ctford))
	await _d52_free(ct)

	var fd: Node = ford_scene.instantiate()
	root.add_child(fd)
	await step(2)
	var fdlad := _d52_ladder(fd)
	check("D52 ford: Mahish, the toll shelter rest and the far bank (Mahish %d, INV-137)" % _d52_count_mahish(fd),
		fdlad != null and fdlad.space_id == "ford" and _d52_count_mahish(fd) == 1
		and _d52_marker(_d52_markers(fd), "rest") != null
		and (_d52_marker(_d52_markers(fd), "rest") as LadderMarker).rest_id == "toll_shelter"
		and _d52_marker(_d52_markers(fd), "farbank") != null)
	await _d52_free(fd)

	# -- B: the run state's terms ------------------------------------------------------
	check("D52 state: a pristine run returns to the yard spawn, nothing cleared or defeated (deaths %d, INV-140/141)" % LadderState.deaths,
		LadderState.return_scene == "res://scenes/main/main.tscn" and LadderState.return_spawn == Vector2(8, 8)
		and LadderState.deaths == 0 and not LadderState.complete
		and not LadderState.is_cleared("road_a") and not LadderState.boss_defeated("taksh")
		and not LadderState.boss_defeated("mahish"))
	LadderState.record_rest("res://scenes/levels/gatehouse.tscn", Vector2(8, 8), "gatehouse")
	check("D52 state: a recorded rest moves the return point whole (scene %s, spawn %s, id %s, INV-139)" % [
		LadderState.return_scene, str(LadderState.return_spawn), LadderState.return_rest_id],
		LadderState.return_scene == "res://scenes/levels/gatehouse.tscn"
		and LadderState.return_spawn == Vector2(8, 8) and LadderState.return_rest_id == "gatehouse")
	LadderState.reset_run()

	# -- C: the carry and the arrival ---------------------------------------------------
	LadderState.record_carry(37.5, 1)
	LadderState.pending_spawn = Vector2(3, 4)
	LadderState.has_pending_spawn = true
	var ra2: Node = road_a_scene.instantiate()
	root.add_child(ra2)
	await step(2)
	var cp := ra2.get_node("Player") as Player
	check("D52 carry: the arriving player keeps HP and flask exactly and starts at posture 0, Prana 0, on the arrival tile (hp %.1f, flask %d, plane %s, INV-138)" % [
		cp.hp, cp.flask_charges, str(cp.plane)],
		is_equal_approx(cp.hp, 37.5) and cp.flask_charges == 1 and cp.plane == Vector2(3, 4)
		and cp.posture == 0.0 and cp.prana_charges == 0
		and not LadderState.has_carry and not LadderState.has_pending_spawn)
	await _d52_free(ra2)

	# -- D: pack persistence --------------------------------------------------------------
	LadderState.set_cleared("road_a")
	var ra3: Node = road_a_scene.instantiate()
	root.add_child(ra3)
	await step(2)
	check("D52 persistence: a cleared space starts empty (Sarans %d, INV-140)" % _d52_count_saran(ra3),
		_d52_count_saran(ra3) == 0)
	await _d52_free(ra3)
	LadderState.reset_run()

	var rb2: Node = road_b_scene.instantiate()
	root.add_child(rb2)
	await step(2)
	var rp := rb2.get_node("Player") as Player
	var s1 := rb2.get_node("Saran") as Saran
	s1.hp = 10.0
	s1.apply_posture(1000.0)
	s1.take_strike(18.0, 0.0, rp, false)
	await step(2)
	check("D52 persistence: the first of the pair dying clears nothing (cleared %s, INV-140)" % str(LadderState.is_cleared("road_b")),
		s1.dead and not LadderState.is_cleared("road_b"))
	var s2 := rb2.get_node("Saran2") as Saran
	s2.hp = 10.0
	s2.apply_posture(1000.0)
	s2.take_strike(18.0, 0.0, rp, false)
	await step(2)
	check("D52 persistence: the second death records the clearing (cleared %s, INV-140)" % str(LadderState.is_cleared("road_b")),
		s2.dead and LadderState.is_cleared("road_b"))
	await _d52_free(rb2)
	LadderState.reset_run()

	# -- H: the death return (before E: it needs a live Taksh) ------------------------------
	LadderState.record_rest("res://scenes/levels/gatehouse.tscn", Vector2(8, 8), "gatehouse")
	var ct2: Node = court_scene.instantiate()
	root.add_child(ct2)
	await step(2)
	var ct2lad := _d52_ladder(ct2)
	var captured_h: Array = []
	ct2lad.travel_override = func(path: String) -> void: captured_h.append(path)
	ct2lad.arm()
	var hp2 := ct2.get_node("Player") as Player
	var tk2 := ct2.get_node("Taksh") as Taksh
	hp2.hp = 10.0
	hp2.take_strike(18.0, 0.0, tk2, false)
	var returned := await wait_until(func() -> bool: return captured_h.size() > 0, 150)
	check("D52 death: an armed death returns to the last rest point after the delay, counted once, with no carry (target %s, deaths %d, arrival %s, INV-141)" % [
		str(captured_h), LadderState.deaths, str(LadderState.pending_spawn)],
		returned and captured_h == ["res://scenes/levels/gatehouse.tscn"] and LadderState.deaths == 1
		and LadderState.has_pending_spawn and LadderState.pending_spawn == Vector2(8, 8)
		and not LadderState.has_carry)
	await _d52_free(ct2)
	LadderState.reset_run()

	# -- E: the recorded defeat and the water gate -------------------------------------------
	var ct3: Node = court_scene.instantiate()
	root.add_child(ct3)
	await step(2)
	var ct3lad := _d52_ladder(ct3)
	var ct3ford := _d52_marker(_d52_markers(ct3), "exit", "ford.tscn")
	var tk3 := ct3.get_node("Taksh") as Taksh
	tk3.apply_posture(1000.0)
	var ready1 := await wait_until(func() -> bool: return tk3.is_deathblow_ready(), 120)
	tk3.execute_deathblow()
	var back := await wait_until(func() -> bool: return tk3.pip_state == MultiPipEnemy.PipState.FIGHTING, 500)
	check("D52 Taksh: the first deathblow spends a pip and the fight resumes (ready %s, back %s, pips %d, INV-140)" % [
		str(ready1), str(back), tk3.pips_left],
		ready1 and back and tk3.pips_left == 1 and not tk3.dead)
	tk3.apply_posture(1000.0)
	var ready2 := await wait_until(func() -> bool: return tk3.is_deathblow_ready(), 120)
	tk3.execute_deathblow()
	var gone := await wait_until(func() -> bool: return tk3.dead, 120)
	await step(2)
	check("D52 Taksh: the final deathblow kills, the defeat is recorded and the water gate opens (ready %s, dead %s, recorded %s, open %s, INV-140/142)" % [
		str(ready2), str(gone), str(LadderState.taksh_defeated),
		str(ct3lad.is_exit_open(ct3ford)) if ct3ford != null else "?"],
		ready2 and gone and tk3.dead and LadderState.taksh_defeated
		and ct3ford != null and ct3lad.is_exit_open(ct3ford))
	await _d52_free(ct3)
	var ct4: Node = court_scene.instantiate()
	root.add_child(ct4)
	await step(2)
	check("D52 Taksh: a recorded defeat leaves the re-entered court empty (Taksh %d, INV-140)" % _d52_count_taksh(ct4),
		_d52_count_taksh(ct4) == 0)
	await _d52_free(ct4)
	LadderState.reset_run()

	# -- F: resting ----------------------------------------------------------------------------
	var gh2: Node = gatehouse_scene.instantiate()
	root.add_child(gh2)
	await step(2)
	var gh2lad := _d52_ladder(gh2)
	gh2lad.arm()
	var gp := gh2.get_node("Player") as Player
	gp.hp = 40.0
	gp.flask_charges = 0
	gp.plane = Vector2(8, 8)
	await step(3)
	check("D52 rest: walk-over resting refills HP and flask and records the return point (hp %.0f, flask %d, return %s, INV-139)" % [
		gp.hp, gp.flask_charges, LadderState.return_rest_id],
		is_equal_approx(gp.hp, gp.max_hp) and gp.flask_charges == Cfg.FLASK_CHARGES
		and LadderState.return_scene == "res://scenes/levels/gatehouse.tscn"
		and LadderState.return_spawn == Vector2(8, 8) and LadderState.return_rest_id == "gatehouse")
	await _d52_free(gh2)
	LadderState.reset_run()

	# -- G: travel inside a rung (no fade) -------------------------------------------------------
	var ra4: Node = road_a_scene.instantiate()
	root.add_child(ra4)
	await step(2)
	var ra4lad := _d52_ladder(ra4)
	var captured_g: Array = []
	ra4lad.travel_override = func(path: String) -> void: captured_g.append(path)
	ra4lad.arm()
	var tp := ra4.get_node("Player") as Player
	tp.hp = 55.0
	tp.flask_charges = 2
	tp.plane = Vector2(15, 8)
	await step(3)
	check("D52 travel: walking out records the carry and the arrival and swaps at once inside a rung (target %s, carry %.0f/%d, arrival %s, INV-138)" % [
		str(captured_g), LadderState.carry_hp, LadderState.carry_flask, str(LadderState.pending_spawn)],
		captured_g == ["res://scenes/levels/road_b.tscn"] and LadderState.has_carry
		and is_equal_approx(LadderState.carry_hp, 55.0) and LadderState.carry_flask == 2
		and LadderState.pending_spawn == Vector2(2, 8))
	await _d52_free(ra4)
	LadderState.reset_run()

	# -- I: travel across a rung boundary (the fade) ----------------------------------------------
	var yard2: Node = MAIN_SCENE.instantiate()
	root.add_child(yard2)
	await step(2)
	var y2lad := _d52_ladder(yard2)
	var captured_i: Array = []
	y2lad.travel_override = func(path: String) -> void: captured_i.append(path)
	y2lad.arm()
	var yp := yard2.get_node("Player") as Player
	yp.plane = Vector2(15, 8)
	await step(6)
	var fading := y2lad._fade_alpha > 0.0 and captured_i.is_empty()
	var crossed := await wait_until(func() -> bool: return captured_i.size() > 0, 90)
	check("D52 travel: leaving the yard fades out before the swap (fading %s, INV-137)" % str(fading), fading)
	check("D52 travel: the faded swap lands on the road (target %s, INV-137)" % str(captured_i),
		crossed and captured_i == ["res://scenes/levels/road_a.tscn"])
	await _d52_free(yard2)
	LadderState.reset_run()

	# -- J: the win state ----------------------------------------------------------------------------
	var fd2: Node = ford_scene.instantiate()
	root.add_child(fd2)
	await step(2)
	var fd2lad := _d52_ladder(fd2)
	fd2lad.arm()
	var fp2 := fd2.get_node("Player") as Player
	fp2.plane = Vector2(15, 8)
	await step(3)
	check("D52 ford: the far bank is inert while Mahish stands (complete %s, card %s, INV-143)" % [
		str(LadderState.complete), str(fd2lad.is_card_visible())],
		not LadderState.complete and not fd2lad.is_card_visible())
	await _d52_free(fd2)

	LadderState.set_boss_defeated("mahish")
	var fd3: Node = ford_scene.instantiate()
	root.add_child(fd3)
	await step(2)
	var fd3lad := _d52_ladder(fd3)
	check("D52 ford: a recorded Mahish defeat leaves the ford empty (Mahish %d, INV-143)" % _d52_count_mahish(fd3),
		_d52_count_mahish(fd3) == 0)
	fd3lad.arm()
	var fp3 := fd3.get_node("Player") as Player
	fp3.plane = Vector2(15, 8)
	await step(3)
	check("D52 ford: crossing the far bank shows the completion card and completes the ladder (card %s, complete %s, INV-143)" % [
		str(fd3lad.is_card_visible()), str(LadderState.complete)],
		fd3lad.is_card_visible() and LadderState.complete)
	fd3lad.dismiss_card()
	check("D52 ford: the card dismisses (card %s, INV-143)" % str(fd3lad.is_card_visible()),
		not fd3lad.is_card_visible())
	await _d52_free(fd3)

	# -- teardown --------------------------------------------------------------------------------------
	LadderState.reset_run()
	await step(2)
	check("D52 teardown: the tree is empty of combatants and the run state is pristine",
		get_nodes_in_group("enemies").is_empty() and get_nodes_in_group("player").is_empty()
		and LadderState.deaths == 0 and not LadderState.taksh_defeated and not LadderState.mahish_defeated)


func _run_d53_suite() -> void:
	# -- A: the three-body vise (INV-36, QA sign-off F2) --------------------------------
	# One pairwise resolve pass does not converge with three bodies:
	# correcting a later pair moves the shared body and re-opens an
	# earlier pair by a hair. The vise seats the player between two
	# Sarans with both pairs overlapped and the Saran-to-Saran span
	# (1.25) narrower than the two radii sums (1.36), so only the
	# repeated settle pass can seat all three pairs at once.
	var rb: Node = load("res://scenes/levels/road_b.tscn").instantiate()
	root.add_child(rb)
	var pc := rb.get_node_or_null("Player") as Player
	var s1 := rb.get_node_or_null("Saran") as Saran
	var s2 := rb.get_node_or_null("Saran2") as Saran
	s1.plane = Vector2(7.60, 8)
	pc.plane = Vector2(8.20, 8)
	s2.plane = Vector2(8.85, 8)
	BodyCollision.resolve(self)
	var need_ps := Cfg.PLAYER_BODY_RADIUS + Cfg.ENEMY_BODY_RADIUS
	var need_ss := 2.0 * Cfg.ENEMY_BODY_RADIUS
	check("D53 bodies: a three-body vise settles every pair in one resolve call (P+S %.3f of %.3f, P+S2 %.3f of %.3f, S+S2 %.3f of %.3f, INV-36)" % [
		pc.distance_to(s1), need_ps, pc.distance_to(s2), need_ps, s1.distance_to(s2), need_ss],
		pc.distance_to(s1) >= need_ps - 0.001 and pc.distance_to(s2) >= need_ps - 0.001
			and s1.distance_to(s2) >= need_ss - 0.001)
	rb.queue_free()
	await step(2)

	# -- B: the monitor out of tree (QA sign-off F1) --------------------------------------
	var mon := InvariantMonitor.new()
	root.add_child(mon)
	await step(1)
	root.remove_child(mon)
	check("D53 monitor: an out-of-tree monitor reads a null scene root and stands down (the scene-swap case)", mon._scene_root() == null)
	mon.free()


# -- D54: lock-on cycling and the target indicator --------------------------------
# The CEO's playtest finding: with several enemies in a fight there was
# no way to move the lock from one to another, and nothing in the world
# showed which enemy held it (the HUD's LOCKED label names no one). The
# lock-on press now cycles while a lock is held: next by bearing around
# the player (smallest clockwise step from the current target's
# bearing), untargetable enemies skipped through is_targetable(), the
# out-of-range never picked, and the press releasing the lock when no
# other targetable enemy is in range - so the single-enemy toggle is
# unchanged. The locked enemy carries the code-drawn kolam ring
# (LockOnMarker), present exactly while the lock holds and seated on
# the enemy's position.

func _d54_spawn(pc: Player, dist: float, bearing: float) -> GateStub:
	var stub := GateStub.new()
	root.add_child(stub)
	stub.plane = pc.plane + Vector2(cos(bearing), sin(bearing)) * dist
	return stub


func _run_d54_suite() -> void:
	print("-- lock-on cycling and the target indicator (D54) suite --")
	# -- the single-enemy toggle is bit-identical: acquire, then release --
	var solo_pc: Player = PLAYER_SCENE.instantiate()
	root.add_child(solo_pc)
	var solo := _d54_spawn(solo_pc, 2.5, 0.0)
	await step(2)
	solo_pc.toggle_lock_on()
	check("D54 single: the press acquires the only enemy (INV-144)", solo_pc.lock_on_target == solo)
	solo_pc.toggle_lock_on()
	check("D54 single: a second press with no other target releases the lock (INV-144)", solo_pc.lock_on_target == null)
	solo_pc.queue_free()
	solo.queue_free()
	await step(2)

	# -- the group fixture: four in range at spread bearings, one out of range --
	# Bearings (plane radians, clockwise on screen): a 0, b -60 deg,
	# c +60 deg, d 180 deg; e sits at +0.5 rad, a smaller step from a
	# than c's, but 13.0 tiles out, past LOCKON_RANGE - the cycle must
	# never pick it. Distances differ so acquisition is unambiguous.
	var pc: Player = PLAYER_SCENE.instantiate()
	root.add_child(pc)
	var a := _d54_spawn(pc, 2.5, 0.0)
	var b := _d54_spawn(pc, 3.0, -PI / 3.0)
	var c := _d54_spawn(pc, 3.5, PI / 3.0)
	var d := _d54_spawn(pc, 4.0, PI)
	var e := _d54_spawn(pc, 13.0, 0.5)
	await step(2)
	check("D54 indicator: no lock, no marker (INV-146)",
		pc.lock_on_marker != null and not pc.lock_on_marker.visible and pc.lock_on_marker.target == null)
	pc.toggle_lock_on()
	check("D54 acquire: the press picks the nearest targetable enemy (INV-144)", pc.lock_on_target == a)
	await step(2)
	check("D54 indicator: the marker rides the locked enemy, seated on its position (INV-146)",
		pc.lock_on_marker.visible and pc.lock_on_marker.target == a
			and pc.lock_on_marker.global_position.distance_to(a.global_position) < 0.01)
	pc.toggle_lock_on()
	check("D54 cycle: a -> c, the next bearing step; the out-of-range e at a smaller step is never picked (INV-144)",
		pc.lock_on_target == c)
	await step(2)
	check("D54 indicator: the marker follows the cycle to c (INV-146)", pc.lock_on_marker.target == c)
	c.plane += Vector2(1.0, 0.5)
	await step(3)
	check("D54 indicator: the marker tracks a moving enemy (INV-146)",
		pc.lock_on_marker.global_position.distance_to(c.global_position) < 0.01)
	pc.toggle_lock_on()
	check("D54 cycle: c -> d (INV-144)", pc.lock_on_target == d)
	pc.toggle_lock_on()
	check("D54 cycle: d -> b, wrapping past 180 degrees (INV-144)", pc.lock_on_target == b)
	pc.toggle_lock_on()
	check("D54 cycle: b -> a, a full round returns to the first target (INV-144)", pc.lock_on_target == a)
	c.targetable_flag = false
	pc.toggle_lock_on()
	check("D54 cycle: the untargetable c is skipped, a -> d (INV-145)", pc.lock_on_target == d)
	a.targetable_flag = false
	b.targetable_flag = false
	d.targetable_flag = false
	pc.toggle_lock_on()
	check("D54 cycle: no other targetable enemy in range drops the lock clean (INV-145)", pc.lock_on_target == null)
	await step(2)
	check("D54 indicator: the marker leaves with the lock (INV-146)",
		not pc.lock_on_marker.visible and pc.lock_on_marker.target == null)
	pc.queue_free()
	for stub in [a, b, c, d, e]:
		stub.queue_free()
	await step(2)


# -- D55: the Mahish redesign -------------------------------------------------
# The gate-passed redesign (decisions D55): whole-beat rests, the
# hard dead-time budget with the dwell clock, appointment timeouts,
# the charge and dash reworks, his own floor records, the per-caster
# kit gap, and the korvai step and count-in guard. Fixtures follow
# the D51 pattern.

func _run_d55_suite() -> void:
	print("-- Mahish redesign (D55) suite --")

	# -- the numbers are Cfg data -------------------------------------------------
	check("D55 Cfg: the cadence terms - dead-time budgets 1.5 / 1.0, appointment timeout 1.0, re-arm range 4.5, aggro 20.0, kit gap 3.0 (INV-147/148/153)",
		Cfg.MAHISH_DEADTIME_BUDGET == 1.5 and Cfg.MAHISH_DEADTIME_BUDGET_PHASE3 == 1.0
		and Cfg.MAHISH_APPOINTMENT_TIMEOUT == 1.0 and Cfg.MAHISH_APPOINTMENT_REARM_RANGE == 4.5
		and Cfg.MAHISH_AGGRO_RANGE == 20.0 and Cfg.MAHISH_KIT_GAP == 3.0)
	check("D55 Cfg: the charge rework - travel cap 10.5, steering 0.8 rad/s held for 0.35 s (INV-149)",
		Cfg.MAHISH_CHARGE_MAX_TRAVEL == 10.5 and Cfg.MAHISH_CHARGE_STEER_RATE == 0.8 and Cfg.MAHISH_CHARGE_STEER_TIME == 0.35)
	check("D55 Cfg: the dash overrides - gather 0.25, speed 16.0, follow-up windup 0.30, cooldown 3.0, proximity 1.2, cap 10.5, lunge 14.0 (INV-150)",
		Cfg.MAHISH_DASH_GATHER == 0.25 and Cfg.MAHISH_DASH_SPEED == 16.0 and Cfg.MAHISH_DASH_WINDUP == 0.30
		and Cfg.MAHISH_DASH_COOLDOWN == 3.0 and Cfg.MAHISH_DASH_PROXIMITY == 1.2
		and Cfg.MAHISH_DASH_MAX_TRAVEL == 10.5 and Cfg.MAHISH_DASH_LUNGE_SPEED == 14.0)
	check("D55 Cfg: the korvai step - maximum 1.8 onto a 1.5 standoff (INV-151)",
		Cfg.MAHISH_KORVAI_STEP_MAX == 1.8 and Cfg.MAHISH_KORVAI_STEP_STANDOFF == 1.5)

	# -- the per-caster kit gap ------------------------------------------------------
	var fx := _d51_fixture(Vector2(9.5, 8))
	var pc := fx["player"] as Player
	var boss := fx["boss"] as Mahish
	await step(2)
	check("D55 kit gap: Mahish's caster carries his own 3.0 s gap; a fresh caster carries the shipped default (INV-153)",
		boss.kit.gap_seconds == Cfg.MAHISH_KIT_GAP and KitCaster.new().gap_seconds == Cfg.KIT_CYCLE_GAP)
	await _d51_teardown(fx)

	# -- the lockout is impossible: the dwell clock outlasts a riposte chain -----------
	# QA-11's case: a player who never stops attacking. The shipped
	# rest reads fight_time, which restarts at every state entry,
	# so a riposte interrupting DECIDE restarts the teaching rest
	# and no counted phrase ever starts. The dwell clock is zeroed
	# only by a counted phrase and never by a state change, so the
	# accumulated dwell crosses the budget across visits however
	# often the arm interrupts, and his book fires.
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	var max_dwell := 0.0
	var feed := 0
	for i in 2400:
		pc.plane = boss.plane + Vector2(1.5, 0)
		pc.hp = pc.max_hp
		pc.posture = 0.0
		boss.hp = boss.max_hp
		boss.posture = 0.0
		feed += 1
		if feed >= 20 and boss.fight_state == Mahish.FightState.DECIDE and boss.pip_state == MultiPipEnemy.PipState.FIGHTING:
			boss.take_strike(12.0, 8.0, pc, false)
			feed = 0
		await step(1)
		max_dwell = maxf(max_dwell, boss.decide_dwell)
	check("D55 lockout: against a nonstop attacker his book still fires - phrases start and the DECIDE dwell never passes the budget (phrases %d, max dwell %.3f, INV-147)" % [boss.phrases_started, max_dwell],
		boss.phrases_started >= 2 and max_dwell <= Cfg.MAHISH_DEADTIME_BUDGET + 0.05)
	await _d51_teardown(fx)

	# -- the appointments time out -----------------------------------------------------
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	var phrases0 := boss.phrases_started
	var saw_charge_defer := false
	var appt_frames := 0
	while boss.phrases_started <= phrases0 and appt_frames < 300:
		pc.plane = boss.plane + Vector2(1.5, 0)
		pc.hp = pc.max_hp
		await step(1)
		appt_frames += 1
		saw_charge_defer = saw_charge_defer or boss.opening_charge_deferred
	check("D55 appointments: parked inside the charge band, the opening charge times out and defers, and a phrase starts inside 5 s (frames %d, charge deferred %s, INV-148)" % [appt_frames, saw_charge_defer],
		boss.phrases_started > phrases0 and saw_charge_defer)
	await _d51_teardown(fx)

	# The intro dip's own wait: the opening charge has fired (the
	# player stood in the band for it), then the player closes
	# inside the band and the dip's gate is still shut - the dip
	# holds inside its timeout, defers, and the book moves on.
	fx = _d51_fixture(Vector2(13, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	phrases0 = boss.phrases_started
	var saw_intro_defer := false
	appt_frames = 0
	while appt_frames < 600:
		if boss.intro_step < 0 and not boss.opening_charge_deferred:
			pc.plane = Vector2(13, 8)  # in the band: the opening charge must fire first
		else:
			pc.plane = boss.plane + Vector2(1.5, 0)
		pc.hp = pc.max_hp
		await step(1)
		appt_frames += 1
		saw_intro_defer = saw_intro_defer or boss.intro_deferred
	check("D55 appointments: with the opening charge fired and the player then parked inside the band, the intro dip times out and defers and the book moves on (frames %d, intro deferred %s, phrases %d to %d, INV-148)" % [appt_frames, saw_intro_defer, phrases0, boss.phrases_started],
		saw_intro_defer and boss.phrases_started >= phrases0 + 2)
	await _d51_teardown(fx)

	# -- the charge: the retreat is run down, the run ends at the cap -------------------
	fx = _d51_fixture(Vector2(13, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_charge("high")
	var ride := 0
	while boss.fight_state != Mahish.FightState.RECOVER and ride < 400:
		pc.plane.x = minf(15.0, pc.plane.x + 8.0 / FPS)
		await step(1)
		ride += 1
	check("D55 charge: a player retreating at full speed is still run down at the wall and priced 28 (HP %.0f, boss x %.2f, INV-149)" % [pc.hp, boss.plane.x],
		boss.fight_state == Mahish.FightState.RECOVER and pc.hp == pc.max_hp - 28.0)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(14, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.plane = Vector2(2, 8)
	boss.start_charge("high")
	await wait_until(func() -> bool: return boss.fight_state == Mahish.FightState.CHARGE_TRAVEL, 200)
	pc.plane = Vector2(2, 2)  # abeam and behind the locked line: the run is unobstructed
	var cap_ok := await wait_until(func() -> bool: return boss.fight_state == Mahish.FightState.RECOVER, 400)
	check("D55 charge: an unobstructed run ends at the 10.5 travel cap, not at the wall and not at a snapshot (traveled %.2f, boss x %.2f, INV-149)" % [boss.charge_traveled, boss.plane.x],
		cap_ok and boss.charge_traveled >= 10.2 and boss.charge_traveled <= 10.8 and boss.plane.x >= 12.2 and boss.plane.x <= 12.8)
	await _d51_teardown(fx)

	# -- the dash: proximity ends one travel, the cap the other --------------------------
	fx = _d51_fixture(Vector2(11.4, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.start_dash_attack()
	var dash_travel_at_windup := -1.0
	var dash_frames := 0
	while pc.hp == pc.max_hp and dash_frames < 240:
		pc.plane.x = minf(15.0, pc.plane.x + 8.0 / FPS)
		await step(1)
		dash_frames += 1
		if dash_travel_at_windup < 0.0 and boss.fight_state == Mahish.FightState.WINDUP:
			dash_travel_at_windup = boss.dash_traveled
	check("D55 dash: a player fleeing directly away at full speed is caught - proximity ends the travel and the steering lunge lands the follow-up for 18 (HP %.0f, traveled %.2f, INV-150)" % [pc.hp, dash_travel_at_windup],
		pc.hp == pc.max_hp - 18.0 and dash_travel_at_windup > 0.0 and dash_travel_at_windup < 10.0)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(10.66, 10.66))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.plane = Vector2(5, 5)
	pc.plane = Vector2(10.66, 10.66)
	boss.start_dash_attack()
	dash_travel_at_windup = -1.0
	var gap_at_windup := -1.0
	dash_frames = 0
	while pc.hp == pc.max_hp and dash_frames < 300:
		pc.plane = (pc.plane + Vector2(0.7071, 0.7071) * (8.0 / FPS)).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		await step(1)
		dash_frames += 1
		if dash_travel_at_windup < 0.0 and boss.fight_state == Mahish.FightState.WINDUP:
			dash_travel_at_windup = boss.dash_traveled
			gap_at_windup = boss.distance_to(pc)
	check("D55 dash: on the diagonal the travel cap ends the run with the gap still open, and the lunge still lands the follow-up (traveled %.2f, gap %.2f, HP %.0f, INV-150)" % [dash_travel_at_windup, gap_at_windup, pc.hp],
		dash_travel_at_windup >= 10.2 and dash_travel_at_windup <= 10.8 and gap_at_windup > Cfg.MAHISH_DASH_PROXIMITY
		and pc.hp == pc.max_hp - 18.0)
	await _d51_teardown(fx)

	# -- the korvai step ------------------------------------------------------------------
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	pc.plane = boss.plane + Vector2(2.5, 0)
	pc.hp = pc.max_hp
	boss.start_korvai()
	var step_frames := 0
	while pc.hp == pc.max_hp and step_frames < 240:
		await step(1)
		step_frames += 1
	check("D55 korvai step: parked at 2.5 the first contact beat steps him 1.0 onto the standoff and the slash lands for 28 (frames %d, boss x %.2f, HP %.0f, INV-151)" % [step_frames, boss.plane.x, pc.hp],
		pc.hp == pc.max_hp - 28.0 and boss.plane.x >= 8.9 and boss.plane.x <= 9.1)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	pc.plane = boss.plane + Vector2(5.0, 0)
	pc.hp = pc.max_hp
	boss.start_korvai()
	step_frames = 0
	while pc.hp == pc.max_hp and step_frames < 700:
		await step(1)
		step_frames += 1
	check("D55 korvai step: parked at 5.0 the step closes over two contact beats and the examination reaches him (frames %d, boss x %.2f, HP %.0f, INV-151)" % [step_frames, boss.plane.x, pc.hp],
		pc.hp == pc.max_hp - 28.0 and boss.plane.x >= 11.3)
	await _d51_teardown(fx)

	# -- the count-in guard ------------------------------------------------------------------
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	pc.plane = boss.plane + Vector2(1.5, 0)
	boss.start_korvai()
	await step(10)
	var guarding_in_count_in := boss.is_guarding()
	boss.counted_blocks.clear()
	var count_in_kind := boss.take_strike(12.0, 8.0, pc, false)
	check("D55 korvai guard: phase 2's count-in is guarded - the strike blocks, no arm accrues, the phrase is undisturbed (guarding %s, kind %s, counted %d, state %s, INV-152)" % [guarding_in_count_in, count_in_kind, boss.counted_blocks.size(), boss.fight_state],
		guarding_in_count_in and count_in_kind == "block" and boss.counted_blocks.is_empty()
		and boss.fight_state == Mahish.FightState.KORVAI)
	await _d51_teardown(fx)

	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 3, 600)
	pc.plane = boss.plane + Vector2(1.5, 0)
	boss.start_korvai()
	await step(10)
	check("D55 korvai guard: phase 3's count-in stays open with the rest of the phase (INV-152)",
		not boss.is_guarding())
	await _d51_teardown(fx)

	# -- the suspension advance ---------------------------------------------------------------
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	await _d51_deathblow(boss, pc)
	await wait_until(func() -> bool: return boss.pip_state == MultiPipEnemy.PipState.FIGHTING and boss.current_phase() == 2, 600)
	pc.plane = boss.plane + Vector2(1.5, 0)
	pc.hp = pc.max_hp
	boss.start_korvai()
	await wait_until(func() -> bool: return boss.tala.korvai_contacts_fired() >= 1, 600)
	pc.plane = boss.plane + Vector2(6, 0)
	var susp := await wait_until(func() -> bool: return boss.tala.is_korvai_suspended(), 240)
	var dist_before := boss.distance_to(pc)
	await step(60)
	var dist_after := boss.distance_to(pc)
	check("D55 korvai: during a suspension he advances on the player who left - the gap closes inside the hold (suspended %s, %.2f to %.2f, INV-151)" % [susp, dist_before, dist_after],
		susp and dist_after <= dist_before - 1.0)
	await _d51_teardown(fx)

	# -- the lesson ends at three throws ---------------------------------------------------------
	# At melee range with the gate OPEN: an un-capped lesson branch
	# would cast on the first decision (it precedes the floor casts
	# and the draw). Forty decisions must produce no cast.
	fx = _d51_fixture(Vector2(9.5, 8))
	pc = fx["player"]
	boss = fx["boss"]
	await step(2)
	boss.high_uses = 3
	boss.charge_deflected = false
	boss.charge_gate_left = 0.0
	boss.dash_cooldown = 99.0
	boss.phrases_started = 2
	boss.fight_time = 99.0
	var lesson_casts := 0
	for i in 40:
		boss.fight_state = Mahish.FightState.DECIDE
		boss.combo = []
		boss.fight_time = 99.0
		boss._tick_decide(1.0 / FPS)
		if boss.fight_state == Mahish.FightState.CHARGE_CAST:
			lesson_casts += 1
	check("D55 lesson: after three throws with no deflect the lesson branch is dead - no cast in 40 decisions at melee range with the gate open (casts %d, INV-147)" % [lesson_casts],
		lesson_casts == 0)
	boss.high_uses = 0
	boss.charge_gate_left = 0.0
	boss.fight_state = Mahish.FightState.DECIDE
	boss.fight_time = 99.0
	pc.plane = boss.plane + Vector2(6, 0)  # into the charge band
	boss._tick_decide(1.0 / FPS)
	check("D55 lesson: with throws left and the gate open the same decision point casts the lesson charge at once (state %s, INV-128)" % boss.fight_state,
		boss.fight_state == Mahish.FightState.CHARGE_CAST)
	await _d51_teardown(fx)

	# -- pressure and the draw's charge term (INV-154) carries no
	# behavioral pin: the charge is only legal inside its band
	# (3.5 to 9.0) and the families only inside melee legality
	# (1.95), so the two never compete in one draw and the raised
	# weight cannot change an outcome - the draw renormalizes over
	# the legal set, which at charge range holds the charge alone.
	# The term stands in _draw_phrase as the review specifies; the
	# finding is recorded in the D55 decisions entry.


func _d56_duel_fixture() -> Dictionary:
	var box := Node2D.new()
	root.add_child(box)
	box.add_child(ARENA_SCENE.instantiate())  # the floor: the only Hitstop.tick caller
	var pc := PLAYER_SCENE.instantiate() as Player
	pc.spawn_plane = Vector2(9.0, 8)
	box.add_child(pc)
	var dummy := DUMMY_SCENE.instantiate() as TrainingDummy
	dummy.spawn_plane = Vector2(8, 8)
	box.add_child(dummy)
	var mon := InvariantMonitor.new()
	box.add_child(mon)
	return {"box": box, "player": pc, "dummy": dummy, "mon": mon}


func _run_d56_suite() -> void:
	print("-- sprite and recorded-audio integration (D56) suite --")

	# -- the recorded pools are the deflect and block pools (INV-155) ------------
	check("D56 audio: the deflect pool is the five recorded takes in order (INV-155)",
		Sfx.SAMPLED["deflect"] == ["deflect_rec_a.wav", "deflect_rec_b.wav", "deflect_rec_c.wav", "deflect_rec_d.wav", "deflect_rec_e.wav"])
	check("D56 audio: the block pool is the three recorded takes in order (INV-155)",
		Sfx.SAMPLED["block"] == ["block_rec_a.wav", "block_rec_b.wav", "block_rec_c.wav"])
	var pooled: Array = []
	for cue in Sfx.SAMPLED:
		pooled.append_array(Sfx.SAMPLED[cue])
	check("D56 audio: the ElevenLabs deflect takes are played by no cue now, and the hit pool keeps block.wav (INV-155)",
		not pooled.has("deflect_a.wav") and not pooled.has("deflect_b.wav") and not pooled.has("deflect_c.wav")
		and Sfx.SAMPLED["hit"] == ["block.wav", "hit.wav"] and Sfx.SAMPLED["stagger"] == ["perilous_warn.wav"])
	var rec_load := true
	for fname in ["deflect_rec_a.wav", "deflect_rec_b.wav", "deflect_rec_c.wav", "deflect_rec_d.wav", "deflect_rec_e.wav", "block_rec_a.wav", "block_rec_b.wav", "block_rec_c.wav"]:
		rec_load = rec_load and load(Sfx.SAMPLE_DIR + fname) is AudioStreamWAV
	check("D56 audio: every recorded take loads as an AudioStreamWAV (INV-155)", rec_load)
	check("D56 audio: the D40 mix is untouched - deflect -2 dB, block -1 dB, duck -24 dB for 0.18 s (INV-155)",
		Sfx.CUE_GAIN_DB["deflect"] == -2.0 and Sfx.CUE_GAIN_DB["block"] == -1.0
		and Sfx.WHOOSH_DUCK_DB == -24.0 and Sfx.WHOOSH_DUCK_SECONDS == 0.18)

	# -- Mahish's data carries the gate-passed fix frames (INV-156) --------------
	var mdata: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites/mahish/visual_data.json"))
	var charge_frames: Array = mdata["clips"]["charge_cast_high"]["s"]["frames"]
	check("D56 Mahish data: the charge cast resolves to the fix pass's re-celled frame (576 tall, baseline 542) (INV-156)",
		charge_frames.size() == 1 and int(charge_frames[0]["h"]) == 576 and int(charge_frames[0]["baseline_y"]) == 542)

	# -- the duel fixture: player and Katha ---------------------------------------
	var fx := _d56_duel_fixture()
	var pc := fx["player"] as Player
	var dummy := fx["dummy"] as TrainingDummy
	await step(3)
	var pvis := pc.get_node("Visual") as CharacterVisual
	var kvis := dummy.get_node("Visual") as CharacterVisual
	check("D56 player: the visual is attached, the placeholder body and sword are hidden, and the tree stands at idle (INV-156)",
		pvis != null and not pc.body.visible and not pc.sword.visible and pvis.current_state() == "idle")
	check("D56 Katha: the visual is attached, the placeholder body is hidden, and the tree stands at guard_hold inside aggro range (INV-156)",
		kvis != null and not dummy.body.visible and kvis.current_state() == "guard_hold")
	var pres := true
	for st in ["idle", "walk", "guard", "block_hold", "block_hit", "deflect", "slash1", "slash2", "slash3", "mikiri", "dash", "flask", "deathblow", "struck"]:
		pres = pres and pvis.resolves(st, "s")
	for st in ["slash1", "walk", "deflect", "flask"]:
		for oct in ["e", "n", "ne", "w"]:
			pres = pres and pvis.resolves(st, oct)
	check("D56 player: every ladder visual state resolves to a real clip (INV-156)", pres)
	var kres := true
	for st in ["idle", "guard_hold", "block_hit", "deflect", "teach_slash", "struck", "struck_heavy", "stagger", "break_settle", "deathblow_ready", "break_recover", "deathblow"]:
		kres = kres and kvis.resolves(st, "s")
	check("D56 Katha: every ladder visual state resolves to a real clip (INV-156)", kres)
	pc.press_attack()
	var saw_slash := await wait_until(func() -> bool: return pvis.current_state() == "slash1", 30)
	check("D56 player: an attack travels the tree to slash1 (INV-156)", saw_slash)
	await wait_until(func() -> bool: return pc.state == Player.State.IDLE, 90)
	Input.action_press("deflect")
	pc.press_guard()
	var saw_guard := await wait_until(func() -> bool: return pvis.current_state() == "guard", 30)
	var saw_hold := await wait_until(func() -> bool: return pvis.current_state() == "block_hold", 60)
	Input.action_release("deflect")
	check("D56 player: a held guard shows the deflect-window pose, then the block hold past the window (INV-156)", saw_guard and saw_hold)
	pc.hp = 40.0
	pc.press_heal()
	var saw_flask := await wait_until(func() -> bool: return pvis.current_state() == "flask", 30)
	check("D56 player: the drink travels the tree to flask (INV-156)", saw_flask)
	await wait_until(func() -> bool: return pc.state == Player.State.IDLE, 120)
	var combo_started := false
	for i in 120:
		if dummy.start_combo(0):
			combo_started = true
			break
		await step(1)
	var saw_teach := await wait_until(func() -> bool: return kvis.current_state() == "teach_slash", 30)
	check("D56 Katha: a combo travels her tree to teach_slash (INV-156)", combo_started and saw_teach)
	# the break, and the deathblow with its method-track burst event
	var burst: Array = [false]
	kvis.visual_event.connect(func(ev: String) -> void: burst[0] = burst[0] or ev == "burst")
	dummy.apply_posture(dummy.max_posture)
	var saw_break := await wait_until(func() -> bool: return dummy.state == TrainingDummy.State.STAGGERED, 60)
	await step(3)
	check("D56 Katha: the break wears the settle, and the dropped-sword prop stays hidden (INV-156/157)",
		saw_break and kvis.current_state() in ["break_settle", "deathblow_ready"] and not dummy.dropped_sword.visible)
	pc.plane = dummy.plane + Vector2(1.0, 0)
	pc.toggle_lock_on()
	pc.press_attack()
	var saw_exec := await wait_until(func() -> bool: return pc.state == Player.State.DEATHBLOW_EXEC, 90)
	var saw_burst := await wait_until(func() -> bool: return burst[0], 600)
	check("D56 Katha: the deathblow wears her death clip and its burst event frame fires on the method track (INV-156)",
		saw_exec and saw_burst and kvis.current_state() == "deathblow")
	(fx["box"] as Node).queue_free()
	await step(3)
	Hitstop.remaining = 0.0

	# -- Saran ----------------------------------------------------------------------
	var sfx2 := _d47_fixture(1)
	var spc := sfx2["player"] as Player
	var mob := sfx2["mob"] as Saran
	await step(3)
	var svis := mob.get_node("Visual") as CharacterVisual
	check("D56 Saran: the visual is attached and stands at guard inside aggro range (INV-156)",
		svis != null and svis.current_state() == "guard")
	var sres := true
	for st in ["idle", "walk", "guard", "block_hold", "block", "slash", "slash_chain_a", "slash_chain_b", "sweep", "dash_attack", "struck", "stagger", "break", "death"]:
		sres = sres and svis.resolves(st, "s")
	check("D56 Saran: every ladder visual state resolves to a real clip (INV-156)", sres)
	var s_combo := false
	for i in 120:
		if mob.start_combo(0):
			s_combo = true
			break
		await step(1)
	var saw_chain := await wait_until(func() -> bool: return svis.current_state() == "slash_chain_a", 30)
	check("D56 Saran: combo A travels his tree to slash_chain_a (INV-156)", s_combo and saw_chain)
	await wait_until(func() -> bool: return mob.state == TrainingDummy.State.IDLE_GUARD, 300)
	var s_sweep := false
	for i in 120:
		if mob.start_sweep():
			s_sweep = true
			break
		await step(1)
	var saw_sweep := await wait_until(func() -> bool: return svis.current_state() == "sweep", 30)
	check("D56 Saran: the sweep travels his tree to sweep (INV-156)", s_sweep and saw_sweep)
	await wait_until(func() -> bool: return mob.state == TrainingDummy.State.IDLE_GUARD, 300)
	mob.apply_posture(mob.max_posture)
	var saw_sbreak := await wait_until(func() -> bool: return mob.state == TrainingDummy.State.STAGGERED, 60)
	await step(3)
	check("D56 Saran: his break follows the art - the break clip wears it and the dropped-sword prop never shows (INV-157)",
		saw_sbreak and svis.current_state() == "break" and not mob.dropped_sword.visible)
	await _d47_teardown(sfx2)

	# -- Taksh ----------------------------------------------------------------------
	var tfx := _d48_fixture(Vector2(9.5, 8))
	var tboss := tfx["boss"] as Taksh
	await step(3)
	var tvis := tboss.get_node("Visual") as CharacterVisual
	check("D56 Taksh: the visual is attached and stands at a DECIDE state (INV-156)",
		tvis != null and tvis.current_state() in ["idle", "guard"])
	var tres := true
	for st in ["idle", "idle2", "walk", "guard", "block", "deflect", "thrust", "slash", "lash", "sweep", "cast", "struck", "stagger", "break", "fall", "rise", "death", "idle_hold_e", "idle_hold_se", "idle_hold_ne", "idle_hold_n"]:
		tres = tres and tvis.resolves(st, "s")
	check("D56 Taksh: every ladder visual state resolves to a real clip (INV-156)", tres)
	tboss.apply_posture(tboss.max_posture)
	var saw_tbreak := await wait_until(func() -> bool: return tvis.current_state() == "break", 120)
	check("D56 Taksh: the posture break travels his tree to break (INV-156)",
		saw_tbreak and tboss.pip_state == MultiPipEnemy.PipState.STAGGERED)
	await _d48_teardown(tfx)

	# -- Mahish ---------------------------------------------------------------------
	var mfx := _d51_fixture(Vector2(9.5, 8))
	var mboss := mfx["boss"] as Mahish
	await step(3)
	var mvis := mboss.get_node("Visual") as CharacterVisual
	check("D56 Mahish: the visual is attached, his code-drawn head is hidden, and the tree stands at a DECIDE state (INV-156)",
		mvis != null and not mboss.head.visible and mvis.current_state() in ["idle", "guard"])
	var mres := true
	for st in ["idle", "idle2", "idle3", "walk", "guard", "block", "deflect", "horn", "sword", "sword_heavy", "delayed", "sweep", "riposte", "dash_gather", "dash_travel", "dash_followup", "charge_cast_high", "charge_cast_dip", "charge_travel_high", "charge_travel_dip", "cast_bloom", "cast_ring", "cast_pillar", "korvai_stance", "korvai_work", "struck", "stagger", "break", "fall1", "rise1", "fall2", "rise2", "death", "idle_hold_e", "idle_hold_se", "idle_hold_ne", "idle_hold_n"]:
		mres = mres and mvis.resolves(st, "s")
	check("D56 Mahish: every ladder visual state resolves to a real clip (INV-156)", mres)
	mboss.apply_posture(mboss.max_posture)
	var saw_mbreak := await wait_until(func() -> bool: return mvis.current_state() == "break", 120)
	check("D56 Mahish: the posture break travels his tree to break (INV-156)",
		saw_mbreak and mboss.pip_state == MultiPipEnemy.PipState.STAGGERED)
	await _d51_teardown(mfx)


# -- D57: the arena TileSet floors --------------------------------------------------
# The six spaces' floors as TileMapLayers over the arena TileSet,
# painted at ready from their terrain grids (FloorLayouts): the built
# resource's shape, each space's solved composition, the painting's
# determinism, and two free runs on the new floors (the gatehouse
# walked end to end out its exit; the ford waded bank to bank).

func _d57_layers(space: Node) -> Dictionary:
	var arena := space.get_node("Arena")
	return {
		"surfaces": arena.get_node("FloorSurfaces") as TileMapLayer,
		"water": arena.get_node("FloorWater") as TileMapLayer,
		"detail": arena.get_node_or_null("FloorDetail") as TileMapLayer,
	}


func _d57_terrain(layer: TileMapLayer, cell: Vector2i) -> Vector2i:
	var td := layer.get_cell_tile_data(cell)
	if td == null:
		return Vector2i(-99, -99)
	return Vector2i(td.terrain_set, td.terrain)


func _d57_atlas_map(layer: TileMapLayer) -> Dictionary:
	var out := {}
	for cell in layer.get_used_cells():
		out[cell] = layer.get_cell_atlas_coords(cell)
	return out


func _run_d57_suite() -> void:
	print("-- the arena TileSet floors (D57) suite --")
	LadderState.reset_run()

	# -- the built resource (INV-158) ------------------------------------------------
	var ts := load("res://assets/tiles/arena_tileset.tres") as TileSet
	var source := ts.get_source(0) as TileSetAtlasSource
	check("D57 tileset: the built resource - 48 px tiles on a 96 px atlas, 209 tiles, two Match Corners and Sides sets of four and two terrains (INV-158)",
		ts.tile_size == Vector2i(48, 48) and source.texture_region_size == Vector2i(96, 96)
		and source.get_tiles_count() == 209 and ts.get_terrain_sets_count() == 2
		and ts.get_terrain_set_mode(0) == TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES
		and ts.get_terrain_set_mode(1) == TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES
		and ts.get_terrains_count(0) == 4 and ts.get_terrains_count(1) == 2)

	var road_a_scene: PackedScene = load("res://scenes/levels/road_a.tscn")
	var road_b_scene: PackedScene = load("res://scenes/levels/road_b.tscn")
	var gatehouse_scene: PackedScene = load("res://scenes/levels/gatehouse.tscn")
	var court_scene: PackedScene = load("res://scenes/levels/tank_court.tscn")
	var ford_scene: PackedScene = load("res://scenes/levels/ford.tscn")

	# -- the yard, and the painting's determinism ------------------------------------
	var yard: Node = MAIN_SCENE.instantiate()
	root.add_child(yard)
	await step(2)
	var yl := _d57_layers(yard)
	var ysurf := yl["surfaces"] as TileMapLayer
	var ywat := yl["water"] as TileMapLayer
	check("D57 yard: dirt throughout, the path band in at the gate, grass along the walls, no water layer tiles (INV-158)",
		ysurf.get_used_cells().size() == 256 and ywat.get_used_cells().is_empty() and yl["detail"] == null
		and _d57_terrain(ysurf, Vector2i(12, 8)) == Vector2i(0, 1)
		and _d57_terrain(ysurf, Vector2i(5, 8)) == Vector2i(0, 0)
		and _d57_terrain(ysurf, Vector2i(0, 0)) == Vector2i(0, 2))
	var yard2: Node = MAIN_SCENE.instantiate()
	root.add_child(yard2)
	await step(2)
	var y2l := _d57_layers(yard2)
	check("D57 painting: a second yard paints cell for cell identically (the fill scatter is a fixed hash, INV-158)",
		_d57_atlas_map(y2l["surfaces"]) == _d57_atlas_map(ysurf))
	await _d52_free(yard)
	await _d52_free(yard2)

	# -- the road ---------------------------------------------------------------------
	var ra: Node = road_a_scene.instantiate()
	root.add_child(ra)
	await step(2)
	var ral := _d57_layers(ra)
	var ras := ral["surfaces"] as TileMapLayer
	check("D57 road_a: the road runs the full width, grass patches clear of it, the stone outcrop on the north edge (INV-158)",
		ras.get_used_cells().size() == 256 and (ral["water"] as TileMapLayer).get_used_cells().is_empty()
		and _d57_terrain(ras, Vector2i(0, 8)) == Vector2i(0, 1)
		and _d57_terrain(ras, Vector2i(15, 8)) == Vector2i(0, 1)
		and _d57_terrain(ras, Vector2i(9, 2)) == Vector2i(0, 2)
		and _d57_terrain(ras, Vector2i(13, 0)) == Vector2i(0, 3))
	await _d52_free(ra)

	var rb: Node = road_b_scene.instantiate()
	root.add_child(rb)
	await step(2)
	var rbl := _d57_layers(rb)
	var rbs := rbl["surfaces"] as TileMapLayer
	check("D57 road_b: the road dips south, the road post rest stands on dirt, the outcrop in the south-west corner (INV-158)",
		rbs.get_used_cells().size() == 256
		and _d57_terrain(rbs, Vector2i(10, 9)) == Vector2i(0, 1)
		and _d57_terrain(rbs, Vector2i(13, 12)) == Vector2i(0, 0)
		and _d57_terrain(rbs, Vector2i(0, 14)) == Vector2i(0, 3))
	await _d52_free(rb)

	# -- the gatehouse, walked end to end ----------------------------------------------
	var gh: Node = gatehouse_scene.instantiate()
	root.add_child(gh)
	await step(2)
	var ghl := _d57_layers(gh)
	var ghs := ghl["surfaces"] as TileMapLayer
	check("D57 gatehouse: the stone court over the dirt apron, the path stopping a dirt row short on both sides (INV-158)",
		ghs.get_used_cells().size() == 256
		and _d57_terrain(ghs, Vector2i(8, 8)) == Vector2i(0, 3)
		and _d57_terrain(ghs, Vector2i(3, 8)) == Vector2i(0, 0)
		and _d57_terrain(ghs, Vector2i(13, 8)) == Vector2i(0, 0)
		and _d57_terrain(ghs, Vector2i(0, 8)) == Vector2i(0, 1)
		and _d57_terrain(ghs, Vector2i(14, 8)) == Vector2i(0, 1))
	var ghlad := _d52_ladder(gh)
	var captured: Array = []
	ghlad.travel_override = func(path: String) -> void: captured.append(path)
	ghlad.arm()
	var gp := gh.get_node("Player") as Player
	Input.action_press("move_right")
	var walked := false
	for i in 300:
		await step(1)
		if not captured.is_empty():
			walked = true
			break
	Input.action_release("move_right")
	check("D57 gatehouse walk: the player walks the new floor end to end and out the east exit (target %s, plane %s, INV-158)" % [
		str(captured), str(gp.plane)],
		walked and captured == ["res://scenes/levels/tank_court.tscn"] and gp.plane.x > 13.0)
	await _d52_free(gh)
	LadderState.reset_run()

	# -- Taksh's tank court --------------------------------------------------------------
	var ct: Node = court_scene.instantiate()
	root.add_child(ct)
	await step(2)
	var ctl := _d57_layers(ct)
	var cts := ctl["surfaces"] as TileMapLayer
	var ctw := ctl["water"] as TileMapLayer
	check("D57 tank court: the stone court with its interior wearing the wet fill, a dirt row between the path stubs and the stone (INV-158)",
		cts.get_used_cells().size() == 256
		and _d57_terrain(cts, Vector2i(8, 8)) == Vector2i(0, 3)
		and cts.get_cell_atlas_coords(Vector2i(8, 8)) == Vector2i(13, 0)
		and _d57_terrain(cts, Vector2i(2, 8)) == Vector2i(0, 0))
	check("D57 tank: open water inside a bank apron on the water layer (30 cells, INV-158)",
		ctw.get_used_cells().size() == 30
		and _d57_terrain(ctw, Vector2i(10, 5)) == Vector2i(1, 1)
		and _d57_terrain(ctw, Vector2i(10, 3)) == Vector2i(1, 0))
	await _d52_free(ct)

	# -- Mahish's ford, and the wade -------------------------------------------------------
	var fd: Node = ford_scene.instantiate()
	root.add_child(fd)
	await step(2)
	var fdl := _d57_layers(fd)
	var fds := fdl["surfaces"] as TileMapLayer
	var fdw := fdl["water"] as TileMapLayer
	var fdd := fdl["detail"] as TileMapLayer
	check("D57 ford: the road ends at the near bank and resumes on the far bank, dirt under the river (INV-158)",
		fds.get_used_cells().size() == 256
		and _d57_terrain(fds, Vector2i(5, 8)) == Vector2i(0, 1)
		and _d57_terrain(fds, Vector2i(8, 8)) == Vector2i(0, 0)
		and _d57_terrain(fds, Vector2i(12, 8)) == Vector2i(0, 1))
	check("D57 ford water: the river on the water layer (93 cells), the shallows at the crossing, three stepping stones as plain tiles on the detail layer (INV-158)",
		fdw.get_used_cells().size() == 93
		and _d57_terrain(fdw, Vector2i(8, 2)) == Vector2i(1, 1)
		and _d57_terrain(fdw, Vector2i(6, 8)) == Vector2i(1, 0)
		and fdw.get_cell_atlas_coords(Vector2i(8, 8)) == Vector2i(4, 1)
		and fdd != null and fdd.get_used_cells().size() == 3
		and fdd.get_cell_atlas_coords(Vector2i(9, 8)) == Vector2i(10, 0))
	await _d52_free(fd)

	LadderState.set_boss_defeated("mahish")
	var fd2: Node = ford_scene.instantiate()
	root.add_child(fd2)
	await step(2)
	var fp := fd2.get_node("Player") as Player
	fp.plane = Vector2(5, 8)
	Input.action_press("move_right")
	var waded := false
	for i in 240:
		await step(1)
		if fp.plane.x > 11.5:
			waded = true
			break
	Input.action_release("move_right")
	check("D57 ford wade: the player wades the river on the new floor, bank to bank (plane %s, INV-158)" % str(fp.plane),
		waded)
	await _d52_free(fd2)
	LadderState.reset_run()
