extends CharacterBody2D
## Minimal player controller: run + jump. The combat layer (attack, deflect,
## dash) hangs off these same input actions; see docs/combat-system.md.

const SPEED := 300.0
const JUMP_VELOCITY := -420.0

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")

func _ready() -> void:
	print("2D Sekiro player ready (speed=%d, jump=%d)" % [SPEED, JUMP_VELOCITY])

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y += gravity * delta

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	var direction := Input.get_axis("move_left", "move_right")
	if direction:
		velocity.x = direction * SPEED
	else:
		velocity.x = move_toward(velocity.x, 0.0, SPEED)

	move_and_slide()
