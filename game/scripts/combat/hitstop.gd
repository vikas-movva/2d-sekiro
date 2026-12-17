class_name Hitstop
## Global hitstop timer. While active, every Combatant freezes for a few frames
## so impacts read as weighty. ArenaFloor ticks it once per physics tick (D22),
## so a freeze is a fixed number of physics ticks at any display refresh rate.

static var remaining := 0.0


static func trigger(seconds: float) -> void:
	remaining = maxf(remaining, seconds)


static func active() -> bool:
	return remaining > 0.0


static func tick(delta: float) -> void:
	if remaining > 0.0:
		remaining = maxf(0.0, remaining - delta)
