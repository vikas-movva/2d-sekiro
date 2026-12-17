extends SceneTree
## One-shot tool: writes the combat input map into project.godot.
## Run from game/: godot --headless --path . --script res://tools/setup_input.gd
## Idempotent: re-running rewrites the same actions with the same events.
## To add or rebind an action, edit ACTIONS below and re-run.
## Never hand-edit the [input] section of project.godot.
##
## Spec keys: "keys" (physical keycodes), "mouse" (mouse buttons),
## "buttons" (JOY_BUTTON_*), "axes" ([[JOY_AXIS_*, axis_value], ...]) and an
## optional "deadzone" (default 0.5). Joypad constants are Godot's
## position-based ones, so an Xbox pad and a PlayStation pad both work.

## Every joypad event binds to ALL devices (device -1): any paired pad in any
## slot. Binding to device 0 only would break the moment the pad re-pairs as
## slot 1.
const ALL_DEVICES := -1
const DEFAULT_DEADZONE := 0.5

const ACTIONS := {
	# D3 gamepad addendum: left stick walks (analog), X attack, RT deflect,
	# B dash, RB lock-on, A jump, D-pad up heal. D11: View / Select pauses and
	# Start / Menu resets (View replaces the earlier Start = pause binding).
	# aim_* are internal, not user-facing: player.gd feeds them to Input.get_vector
	# for the right-stick facing aim.
	"move_left": {"keys": [KEY_A, KEY_LEFT], "axes": [[JOY_AXIS_LEFT_X, -1.0]], "deadzone": 0.2},
	"move_right": {"keys": [KEY_D, KEY_RIGHT], "axes": [[JOY_AXIS_LEFT_X, 1.0]], "deadzone": 0.2},
	"move_up": {"keys": [KEY_W, KEY_UP], "axes": [[JOY_AXIS_LEFT_Y, -1.0]], "deadzone": 0.2},
	"move_down": {"keys": [KEY_S, KEY_DOWN], "axes": [[JOY_AXIS_LEFT_Y, 1.0]], "deadzone": 0.2},
	"jump": {"keys": [KEY_SPACE], "buttons": [JOY_BUTTON_A]},
	"attack": {"keys": [KEY_J], "mouse": [MOUSE_BUTTON_LEFT], "buttons": [JOY_BUTTON_X]},
	# RT deflect: the action deadzone is what gates the press, so 0.5 means
	# "fires past half pull" (digital feel on an analog trigger).
	"deflect": {"keys": [KEY_K], "mouse": [MOUSE_BUTTON_RIGHT], "axes": [[JOY_AXIS_TRIGGER_RIGHT, 0.5]], "deadzone": 0.5},
	"dash": {"keys": [KEY_L, KEY_SHIFT], "buttons": [JOY_BUTTON_B]},
	# Feel pass v8 (D18): Q moves from lock_on to the flask (Vikas's settled
	# binding: Q on keyboard, D-pad up on a pad); lock_on's keyboard key
	# becomes Tab, its MMB and RB bindings unchanged.
	"lock_on": {"keys": [KEY_TAB], "mouse": [MOUSE_BUTTON_MIDDLE], "buttons": [JOY_BUTTON_RIGHT_SHOULDER]},
	"interact": {"keys": [KEY_E]},
	"heal": {"keys": [KEY_Q], "buttons": [JOY_BUTTON_DPAD_UP]},
	# D11 gives R to reset; resurrect (deferred, not polled by the prototype)
	# moves to T so the two never share a key. D11 names the pad's View / Select
	# button "JOY_BUTTON_VIEW"; Godot 4.8 has no such constant, the button is
	# JOY_BUTTON_BACK (4) in its position-based enum.
	"resurrect": {"keys": [KEY_T]},
	"pause": {"keys": [KEY_ESCAPE], "buttons": [JOY_BUTTON_BACK]},
	"reset": {"keys": [KEY_R], "buttons": [JOY_BUTTON_START]},
	"aim_left": {"axes": [[JOY_AXIS_RIGHT_X, -1.0]], "deadzone": 0.25},
	"aim_right": {"axes": [[JOY_AXIS_RIGHT_X, 1.0]], "deadzone": 0.25},
	"aim_up": {"axes": [[JOY_AXIS_RIGHT_Y, -1.0]], "deadzone": 0.25},
	"aim_down": {"axes": [[JOY_AXIS_RIGHT_Y, 1.0]], "deadzone": 0.25},
}

func _initialize() -> void:
	for action in ACTIONS:
		var spec: Dictionary = ACTIONS[action]
		var events := []
		for key in spec.get("keys", []):
			var key_event := InputEventKey.new()
			key_event.physical_keycode = key
			events.append(key_event)
		for button in spec.get("mouse", []):
			var mouse_event := InputEventMouseButton.new()
			mouse_event.button_index = button
			events.append(mouse_event)
		for button in spec.get("buttons", []):
			var pad_event := InputEventJoypadButton.new()
			pad_event.device = ALL_DEVICES
			pad_event.button_index = button
			events.append(pad_event)
		for axis in spec.get("axes", []):
			var axis_event := InputEventJoypadMotion.new()
			axis_event.device = ALL_DEVICES
			axis_event.axis = axis[0]
			axis_event.axis_value = axis[1]
			events.append(axis_event)
		var deadzone: float = spec.get("deadzone", DEFAULT_DEADZONE)
		ProjectSettings.set_setting("input/" + action, {"deadzone": deadzone, "events": events})
		print("input '", action, "': ", events.size(), " events, deadzone ", deadzone)
	var status := ProjectSettings.save()
	print("project.godot saved: ", status)
	quit(0)
