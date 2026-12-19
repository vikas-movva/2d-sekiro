class_name TalaScheduler
extends Node
## D50: the tala scheduler, a component any Combatant can own (the
## KitCaster pattern). The owner calls tick() from its own physics
## tick, after its hitstop check, so the beat freezes under hitstop
## like every combat timer.
##
## The beat: one beat is Cfg.TALA_BEAT seconds of unfrozen tick
## time. The scheduler counts beats from its setup; the owner's
## cycle length in beats is data given at setup (7 for Mahish, 8
## for the player's adi cycle), and beat_in_cycle is the count
## modulo that length. The samam is the beat the cycle wraps to
## zero. Two owners started together realign every lcm(a, b) beats
## (realignment_beats): 7 against 8 is 56 beats, 28.0 s.
##
## The korvai (the scheduler's scheduled phrase type, INV-117 to
## INV-120): a phrase composed as data in Cfg (KORVAI_*), placed
## once per phase by schedule_korvai. Its count-in begins on the
## next beat boundary and its contacts land one per beat on the
## expanded timeline (korvai_contacts): 4 count-in beats, then
## three repetitions of 6 contact beats and 2 rest beats. The
## scheduler counts and composes only; resolving a contact as a
## strike is the owner's work, at the prices the data carries (a
## heavy slash pays the standing deflect price; the third
## repetition's final contact is the variation the stance flag
## selects).
##
## Endings: the owner breaking mid-phrase ends the phrase at the
## break ("boss_broken"); the target breaking during it ends it
## without rescheduling ("player_broken"); either consumes the
## phase's slot. abandon_korvai() suspends a running korvai: no
## contact fires while it stands suspended, the owner's posture
## decay is held (posture_pause kept topped at one beat on every
## tick), and the phrase resumes at the next samam strictly after
## the abandonment beat, from the next unplayed contact.

signal beat_fired(beat_count: int)
signal samam_fired(beat_count: int)
signal korvai_count_in(stance: String)
signal korvai_contact(index: int, contact: Dictionary)
signal korvai_ended(reason: String)
signal korvai_suspended
signal korvai_resumed

const STANCES := ["high", "low"]

var move_owner: Combatant = null
var cycle_beats := 8
var beat_count := 0

var _beat_clock := 0.0
var _korvai_used: Dictionary = {}  # phase (int) -> true, once consumed
var _korvai_phase := 0
var _korvai_stance := ""
var _korvai_timeline: Array = []   # one entry per beat: {} or a contact Dictionary
var _korvai_pos := 0               # the next timeline beat to play
var _korvai_pending := false       # scheduled; the count-in begins on the next beat
var _korvai_active := false        # the count-in or the phrase is playing
var _korvai_suspended := false     # abandoned mid-phrase; resumes at the next samam
var _korvai_contacts_fired := 0


func setup(p_owner: Combatant, p_cycle_beats: int) -> void:
	move_owner = p_owner
	cycle_beats = maxi(p_cycle_beats, 1)


func beat_in_cycle() -> int:
	return beat_count % cycle_beats


## The beat arithmetic the scheduler is audited against: two cycles
## of lengths a and b, started together, share a samam exactly at
## the multiples of lcm(a, b) beats.
static func realignment_beats(a: int, b: int) -> int:
	var x := maxi(a, 1)
	var y := maxi(b, 1)
	return x / _gcd(x, y) * y


static func realignment_seconds(a: int, b: int) -> float:
	return float(realignment_beats(a, b)) * Cfg.TALA_BEAT


static func _gcd(a: int, b: int) -> int:
	while b != 0:
		var r := a % b
		a = b
		b = r
	return a


## The korvai record, expanded onto its timeline: one entry per
## beat, {} for count-in and rest beats and a contact Dictionary
## ({rep, index, kind, heavy, variation}) for contact beats. Every
## contact is the sword family's heavy form except the last
## repetition's final contact, which the stance swaps.
static func korvai_contacts(stance: String) -> Array:
	var beats: Array = []
	for i in Cfg.KORVAI_COUNT_IN_BEATS:
		beats.append({})
	for rep in Cfg.KORVAI_REPETITIONS:
		for i in Cfg.KORVAI_CONTACTS_PER_REP:
			var kind := "slash"
			var variation := false
			if rep == Cfg.KORVAI_REPETITIONS - 1 and i == Cfg.KORVAI_CONTACTS_PER_REP - 1:
				kind = Cfg.KORVAI_VARIATION_HIGH if stance == "high" else Cfg.KORVAI_VARIATION_LOW
				variation = true
			beats.append({"rep": rep + 1, "index": i, "kind": kind, "heavy": true, "variation": variation})
		for i in Cfg.KORVAI_REST_BEATS:
			beats.append({})
	return beats


## One repetition's block cost, computed from the shipped prices:
## 6 heavy contacts at BLOCK_POSTURE_HEAVY (20) = 120, the tuning
## sheet's governing floor, at full HP.
static func korvai_block_cost_per_rep() -> float:
	return float(Cfg.KORVAI_CONTACTS_PER_REP) * Cfg.BLOCK_POSTURE_HEAVY


## The phrase body in beats (the sheet's 24: repetitions of
## contacts plus rests), and the whole appointment with the
## count-in (28).
static func korvai_phrase_beats() -> int:
	return Cfg.KORVAI_REPETITIONS * (Cfg.KORVAI_CONTACTS_PER_REP + Cfg.KORVAI_REST_BEATS)


static func korvai_total_beats() -> int:
	return Cfg.KORVAI_COUNT_IN_BEATS + korvai_phrase_beats()


## Places the phase's korvai: once per phase, its count-in
## beginning on the next beat boundary. Refused (false) when the
## phase has consumed its korvai, when one is pending, running or
## suspended, when the stance is not one of the two the record
## reads, or when the owner is dead.
func schedule_korvai(phase: int, stance: String) -> bool:
	if move_owner == null or move_owner.dead:
		return false
	if not STANCES.has(stance):
		return false
	if bool(_korvai_used.get(phase, false)):
		return false
	if _korvai_pending or _korvai_active:
		return false
	_korvai_used[phase] = true
	_korvai_phase = phase
	_korvai_stance = stance
	_korvai_timeline = korvai_contacts(stance)
	_korvai_pos = 0
	_korvai_contacts_fired = 0
	_korvai_pending = true
	return true


## Suspends a running korvai (the abandonment rule): it resumes at
## the next samam, from the next unplayed contact, with the
## owner's posture decay held for the whole suspension. Refused
## when no korvai is running (a pending korvai has not begun and
## cannot be abandoned) or when one already stands suspended.
func abandon_korvai() -> bool:
	if not _korvai_active or _korvai_suspended:
		return false
	_korvai_suspended = true
	korvai_suspended.emit()
	return true


## Ends the live korvai from outside (D51): a posture break or a pip
## transition cancels the cycle mid-phrase, which the beat checks
## alone would only catch at the next boundary. A no-op when nothing
## is pending or active; a suspended korvai ends too.
func end_korvai(reason: String) -> void:
	if _korvai_active:
		_end_korvai(reason)


func korvai_used(phase: int) -> bool:
	return bool(_korvai_used.get(phase, false))


func korvai_active() -> bool:
	return _korvai_active or _korvai_pending


## In the count-in (D55): scheduled and not yet through the
## count-in beats - pending, or active with no contact beat played
## and the timeline still inside the count-in span. A reader only;
## the timeline, suspension and resumption are untouched.
func korvai_in_count_in() -> bool:
	if _korvai_pending:
		return true
	return _korvai_active and _korvai_contacts_fired == 0 \
		and _korvai_pos <= Cfg.KORVAI_COUNT_IN_BEATS


func is_korvai_suspended() -> bool:
	return _korvai_suspended


## The stance the live korvai is read by; held from scheduling
## through the count-in and the phrase, "" when no korvai is live.
func korvai_stance() -> String:
	return _korvai_stance if korvai_active() else ""


func korvai_contacts_fired() -> int:
	return _korvai_contacts_fired


func tick(delta: float, target: Combatant) -> void:
	if move_owner == null or move_owner.dead:
		return
	if _korvai_suspended:
		# The abandonment hold: Combatant decays only once
		# posture_pause runs out, and the scheduler keeps it
		# topped at one beat for the whole suspension.
		move_owner.posture_pause = maxf(move_owner.posture_pause, Cfg.TALA_BEAT)
	_beat_clock += delta
	while _beat_clock >= Cfg.TALA_BEAT:
		_beat_clock -= Cfg.TALA_BEAT
		_on_beat(target)


func _on_beat(target: Combatant) -> void:
	beat_count += 1
	beat_fired.emit(beat_count)
	var samam := beat_in_cycle() == 0
	if samam:
		samam_fired.emit(beat_count)
	if _korvai_suspended:
		if not samam:
			return
		_korvai_suspended = false
		korvai_resumed.emit()
	if _korvai_active or _korvai_pending:
		if move_owner.broken:
			_end_korvai("boss_broken")
			return
		if target != null and target.broken:
			_end_korvai("player_broken")
			return
	if _korvai_pending:
		_korvai_pending = false
		_korvai_active = true
		korvai_count_in.emit(_korvai_stance)
		_play_korvai_beat()
	elif _korvai_active:
		_play_korvai_beat()


func _play_korvai_beat() -> void:
	var entry: Dictionary = _korvai_timeline[_korvai_pos]
	_korvai_pos += 1
	if entry.has("kind"):
		korvai_contact.emit(_korvai_contacts_fired, entry)
		_korvai_contacts_fired += 1
	if _korvai_pos >= _korvai_timeline.size():
		_end_korvai("completed")


func _end_korvai(reason: String) -> void:
	_korvai_pending = false
	_korvai_active = false
	_korvai_suspended = false
	_korvai_stance = ""
	korvai_ended.emit(reason)
