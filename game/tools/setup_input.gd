extends SceneTree
## One-shot tool: writes the combat input map into project.godot.
## Run from game/: godot --headless --path . --script res://tools/setup_input.gd
## Idempotent: re-running rewrites the same actions with the same events.
## To add or rebind an action, edit ACTIONS below and re-run.

const ACTIONS := {
	"move_left": {"keys": [KEY_A, KEY_LEFT]},
	"move_right": {"keys": [KEY_D, KEY_RIGHT]},
	"jump": {"keys": [KEY_SPACE, KEY_UP]},
	"attack": {"keys": [KEY_J], "mouse": [MOUSE_BUTTON_LEFT]},
	"deflect": {"keys": [KEY_K], "mouse": [MOUSE_BUTTON_RIGHT]},
	"dash": {"keys": [KEY_L, KEY_SHIFT]},
	"lock_on": {"keys": [KEY_Q], "mouse": [MOUSE_BUTTON_MIDDLE]},
	"interact": {"keys": [KEY_E]},
	"heal": {"keys": [KEY_F]},
	"resurrect": {"keys": [KEY_R]},
	"pause": {"keys": [KEY_ESCAPE]},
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
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.5, "events": events})
		print("input '", action, "': ", events.size(), " events")
	var status := ProjectSettings.save()
	print("project.godot saved: ", status)
	quit(0)
