class_name CameraShake
extends Node
## Feel pass v2 (D12): per-event camera shake. Lives under the player's Camera2D
## (its parent) and drives that camera's offset with per-frame noise under an
## exponential decay, one tier per combat event with the amplitudes and lives
## from Cfg (the doc table's mirror).
##
## Feel pass v3 (D13): the table's px are SCREEN px, so the offset is written
## divided by the camera zoom; the deflect tier carries a directional kick (a
## fixed first offset along attacker -> defender that lands the instant the
## hitstop releases); the deathblow tier rotates the camera slightly so the big
## shake reads as a kick, not 24 frames of jitter; offsets ease toward their
## noise target instead of teleporting between frames, so tiers stay smooth.
## Feel pass v4 (D14): a "death" tier for the player's death beat, and the
## tick runs in _physics_process so --fixed-fps makes the decay deterministic.
##
## The shake is FROZEN while Hitstop is active: nothing decays and the offset
## holds, so the shake starts the moment the freeze releases and the two read
## as one impact instead of the shake being eaten by the freeze.
##
## Call sites reach it through the "camera_shake" group with CameraShake.shake(),
## the same lookup Sfx.play_from() uses, so a resolution anywhere in the tree
## fires its tier exactly once (Combatant.take_strike branches, the posture
## break, the player's deathblow entry).

## Emitted on every trigger, before the stronger-shake rule below, so a spy
## sees each event's tier whether or not it replaced the running shake.
signal fired(amplitude_px: float, life_s: float)

## tier -> [amplitude px, life s, kick px, rotation deg]; every value is a Cfg
## constant. The kick and rotation are zero except where D13 gives them: the
## deflect tier kicks along its resolution direction, the deathblow tier turns.
const TIERS := {
	"light": [Cfg.SHAKE_LIGHT_PX, Cfg.SHAKE_LIGHT_TIME, 0.0, 0.0],
	"heavy": [Cfg.SHAKE_HEAVY_PX, Cfg.SHAKE_HEAVY_TIME, 0.0, 0.0],
	"deflect": [Cfg.SHAKE_DEFLECT_PX, Cfg.SHAKE_DEFLECT_TIME, Cfg.SHAKE_KICK_PX, 0.0],
	"mikiri": [Cfg.SHAKE_MIKIRI_PX, Cfg.SHAKE_MIKIRI_TIME, 0.0, 0.0],
	"block": [Cfg.SHAKE_BLOCK_PX, Cfg.SHAKE_BLOCK_TIME, 0.0, 0.0],
	"break": [Cfg.SHAKE_BREAK_PX, Cfg.SHAKE_BREAK_TIME, 0.0, 0.0],
	"deathblow": [Cfg.SHAKE_DEATHBLOW_PX, Cfg.SHAKE_DEATHBLOW_TIME, 0.0, Cfg.SHAKE_DEATHBLOW_ROT],
	# Feel pass v4 (D14): the player's death beat (fired by the HUD on player.died).
	"death": [Cfg.SHAKE_DEATH_PX, Cfg.SHAKE_DEATH_TIME, 0.0, 0.0],
}
## Exponential decay over the tier's life: amplitude * exp(-DECAY * progress).
## 4.0 leaves ~2% of the amplitude at the end of the life, so the table's life
## is the perceptible length of the shake.
const DECAY := 4.0
## D13: offsets lerp toward their per-frame noise target at this rate (per s),
## so a tier reads as motion with direction instead of screen jitter.
const SMOOTH_RATE := 35.0

## The live shake: peak amplitude (px), its life and the time left (seconds).
var amplitude := 0.0
var duration := 0.0
var time_left := 0.0
## Last offset written to the camera in SCREEN px (Vector2.ZERO once over).
var offset := Vector2.ZERO
## D13: rotation amplitude (deg) of the live tier, and the pending directional
## kick (screen px) that lands as the first offset when a freeze releases.
var rotation_deg := 0.0
var _kick := Vector2.ZERO

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("camera_shake")
	_rng.seed = 0x5A4E  # deterministic noise; the amplitudes are the spec, not the sequence


## Feel pass v4 (D14): ticks in _physics_process, not _process - the decay and
## the kick land are asserted by the fixed-fps test suite, and a wall-clock
## delta made the shake run on a different clock than the logic it decorates.
func _physics_process(delta: float) -> void:
	var cam := get_parent() as Camera2D
	if cam == null:
		return
	if Hitstop.active():
		return  # frozen: the shake lands as the freeze releases
	var zoom := cam.zoom.x if cam.zoom.x > 0.001 else 1.0
	if time_left <= 0.0:
		rotation_deg = 0.0
		if offset != Vector2.ZERO or cam.rotation != 0.0 or cam.offset != Vector2.ZERO:
			offset = Vector2.ZERO
			cam.offset = offset
			cam.rotation = 0.0
		return
	time_left = maxf(0.0, time_left - delta)
	var progress := 1.0 - time_left / duration
	var amp_now := amplitude * exp(-DECAY * progress)
	if time_left <= 0.0:
		offset = Vector2.ZERO
		cam.offset = offset / zoom
		cam.rotation = 0.0
		return
	# D13: the directional kick is the first offset of the tier (applied once,
	# the tick the freeze releases); after it, per-frame noise takes over.
	if _kick != Vector2.ZERO:
		offset = _kick
		_kick = Vector2.ZERO
	else:
		var target := Vector2(_rng.randf_range(-amp_now, amp_now), _rng.randf_range(-amp_now, amp_now))
		offset = offset.lerp(target, minf(1.0, delta * SMOOTH_RATE))
		if offset.length() > amp_now:
			offset = offset.normalized() * amp_now
	var rot_now := rotation_deg * exp(-DECAY * progress) * _rng.randf_range(-1.0, 1.0)
	# Screen-space truth (D13): Cfg px are screen px, so divide out the zoom.
	cam.offset = offset / zoom
	cam.rotation = deg_to_rad(rot_now)


func is_shaking() -> bool:
	return time_left > 0.0


## A weaker shake never shortens or softens a stronger one already running: it
## is absorbed into it. Equal or stronger replaces it (so a posture break on
## top of a hit reads as the break's 8 px, not the hit's 3). `kick` and
## `rot_deg` ride the tier that replaces.
func add_shake(amplitude_px: float, life_s: float, kick := Vector2.ZERO, rot_deg := 0.0) -> void:
	fired.emit(amplitude_px, life_s)
	if time_left > 0.0 and amplitude_px < amplitude:
		return
	amplitude = amplitude_px
	duration = life_s
	time_left = life_s
	rotation_deg = rot_deg
	_kick = kick


## Entry point for combat code. Safe without a tree, an unknown tier or before
## any player exists (no shake node yet). `direction` (world space) carries the
## deflect kick: the tier's kick px, normalized along attacker -> defender.
static func shake(tree: SceneTree, tier: String, direction := Vector2.ZERO) -> void:
	if tree == null or not TIERS.has(tier):
		return
	var node := tree.get_first_node_in_group("camera_shake") as CameraShake
	if node != null:
		var kick := Vector2.ZERO
		var kick_px := float(TIERS[tier][2])
		if kick_px > 0.0 and direction.length() > 0.001:
			kick = direction.normalized() * kick_px
		node.add_shake(TIERS[tier][0], TIERS[tier][1], kick, float(TIERS[tier][3]))
