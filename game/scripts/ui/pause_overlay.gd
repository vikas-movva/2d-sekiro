class_name PauseOverlay
extends Control
## D11 pause + reset. Lives inside the HUD layer and is the one node that keeps
## processing while the tree is paused (process_mode PROCESS_MODE_ALWAYS on the
## scene node), so Esc / View can unpause and R / Start can reset from the
## paused screen. Pausing dims the arena behind a "PAUSED" panel with the
## control hints; gameplay input stops by itself because every gameplay node is
## PAUSABLE and skips _physics_process while the tree is paused.
## Reset re-uses the scene reload path (SceneTree.reload_current_scene), so
## nothing can drift from the initial state; it unpauses first so the reloaded
## scene starts running. Actions are read by name only ("pause", "reset"),
## bound in tools/setup_input.gd.

signal pause_changed(is_paused: bool)

@onready var dim: ColorRect = $Dim
@onready var title: Label = $Panel/Title
@onready var hints: Label = %PauseHints

var paused := false


func _ready() -> void:
	hints.text = "Esc / View: resume      R / Start: reset\n" + CombatHud.INSTRUCTIONS_TEXT
	visible = false


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		toggle_pause()
	elif event.is_action_pressed("reset"):
		get_viewport().set_input_as_handled()
		reset()


func toggle_pause() -> void:
	set_paused(not paused)


func set_paused(value: bool) -> void:
	paused = value
	get_tree().paused = paused
	visible = paused
	pause_changed.emit(paused)


## Reloads the current scene (the demo's exact start state) and unpauses.
func reset() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()
