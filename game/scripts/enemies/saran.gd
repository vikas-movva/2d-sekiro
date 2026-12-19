class_name Saran
extends TrainingDummy
## D47: Saran, the Ford Guard - the first trash mob and the roster's
## standard enemy: the dummy's machine with the teaching layer off, at
## the roster's parameters (docs/decisions.md D47, spec Section 4.14).
## He is the control group: combos A and B and the teach slash by
## weighted draw, the sweep joining at tiers 2 and 3, no deflect arm,
## no signature mechanic, no kit moves. A dead Saran stays dead.

## The encounter tier (1 Road, 2 Approach, 3 Court), set at spawn
## (the tuning sheet's Requirement 1). The shipped default is Road.
@export var tier := 1

## The live phrase weights for the tier, from Cfg.SARAN_SELECTION_WEIGHTS.
var selection_weights: Dictionary = {}


func _ready() -> void:
	teaches = false  # never the HUD's teaching dummy
	visual_data_path = "res://assets/sprites/saran/visual_data.json"  # D56: his own package, not Katha's
	super._ready()
	# The phase is pinned at 1 (see _advance_phase): the retry-phase
	# record the dummy's _ready may have applied is not Saran's.
	phase = 1
	tier = clampi(tier, 1, 3)
	max_hp = Cfg.SARAN_MAX_HP
	hp = max_hp
	max_posture = Cfg.SARAN_MAX_POSTURE
	posture = 0.0
	last_posture = posture
	# The roster's composition rule: effective dial = base x tier factor.
	pattern_gap = Cfg.ENCOUNTER_TIER_PATTERN_GAP[tier - 1]
	block_punish_aggression = Cfg.SARAN_BLOCK_PUNISH_AGGRESSION * Cfg.ENCOUNTER_TIER_PUNISH_FACTOR[tier - 1]
	dash_attack_aggression = Cfg.SARAN_DASH_ATTACK_AGGRESSION * Cfg.ENCOUNTER_TIER_DASH_FACTOR[tier - 1]
	pressure_mode = PressureMode.DASH
	selection_weights = Cfg.SARAN_SELECTION_WEIGHTS[tier - 1]
	hp_changed.emit(hp, max_hp)
	posture_changed.emit(posture, max_posture, broken)
	bars.queue_redraw()


## No lessons, ever: the phase prompt is the teaching layer's voice.
func phase_prompt() -> String:
	return ""


## The phase never advances: pinned at 1, the deflect arm (phase 5),
## the riposte, the lessons, and the retry-phase record never engage.
## His blocks are plain blocks at the standard prices (the roster rule).
func _advance_phase() -> void:
	pass


## The adaptation ladder (D45) does not run on him either: the feed is
## a no-op, so adapt_stage stays 0, the braced relief never cheapens
## his blocks, RECOVER never guards for him, and the parry stage (also
## phase 5 gated) never arms. The ladder is the teaching yard's.
func _adapt_feed(_weight: int) -> void:
	pass


## Mobs stay dead within a run; the respawn is the teaching yard's.
func _respawn() -> void:
	pass


## The dash-attack without the dummy's phase 5 gate: the gate is the
## teaching schedule, not the maneuver's. Same band, same roll, same
## starter; the cooldown runs at this tier's aggression.
func _try_dash_attack() -> bool:
	if dash_attack_aggression <= 0.0 or dash_cooldown > 0.0:
		return false
	var player := _player()
	if player == null:
		return false
	var dist := distance_to(player)
	if dist < Cfg.DASH_ATTACK_MIN_RANGE or dist > Cfg.DASH_ATTACK_MAX_RANGE:
		return false
	if randf() >= clampf(Cfg.DASH_ATTACK_ROLL * dash_attack_aggression, 0.0, 1.0):
		return false
	return start_dash_attack()


## Saran's decision point: one weighted draw over the phrases legal at
## this separation, the dash roll ahead of it at band distance. No
## phrase legal means advance. The D30 guard hold is not copied: there
## is no arm for it to hold for.
func _tick_idle_guard() -> void:
	var gap := Cfg.BLOCK_PUNISH_GAP if punishing else pattern_gap
	if state_time < gap:
		return
	var player := _player()
	if player == null:
		return
	var dist := distance_to(player)
	if dist > Cfg.DUMMY_AGGRO_RANGE:
		return
	if _try_dash_attack():
		return
	var in_strike := dist <= Cfg.ENEMY_STRIKE_RANGE + APPROACH_SLACK
	var w_a := float(selection_weights.get("combo_a", 0)) if in_strike else 0.0
	var w_b := float(selection_weights.get("combo_b", 0)) if in_strike else 0.0
	var w_t := float(selection_weights.get("teach", 0)) if in_strike else 0.0
	var w_s := 0.0
	if dist < Cfg.SWEEP_PICK_RANGE and peril_cooldown <= 0.0:
		w_s = float(selection_weights.get("sweep", 0))
	var total := w_a + w_b + w_t + w_s
	if total <= 0.0:
		_enter(State.ADVANCE)
		return
	var roll := randf() * total
	if roll < w_a:
		start_combo(0)
		return
	roll -= w_a
	if roll < w_b:
		start_combo(1)
		return
	roll -= w_b
	if roll < w_t:
		_start_teach_slash()
		return
	start_sweep()


## D56: Saran's visual states, in his own manifest's names. The chain
## clips are chosen by the loaded combo's length and the teach slash by
## its single row. The break follows the art: the blade stays planted in
## the slack hand, so the code's dropped-sword prop behaviour is disabled
## for him (the visual suppresses the prop; see the D56 decisions entry).
func _visual_state() -> String:
	match state:
		State.WINDUP, State.STRIKE, State.RECOVER:
			if attack_kind == "sweep":
				return "sweep"
			if combo.size() >= 3:
				return "slash_chain_a"
			if combo.size() == 2:
				return "slash_chain_b"
			return "slash"
		State.DASH:
			return "dash_attack"
		State.ADVANCE:
			return "walk"
		State.STAGGERED:
			return "break"
		State.DEAD:
			return "death"
		_:
			var p := _player()
			return "guard" if p != null and distance_to(p) <= Cfg.DUMMY_AGGRO_RANGE else "idle"
