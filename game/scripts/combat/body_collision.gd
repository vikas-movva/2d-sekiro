class_name BodyCollision
## Solid bodies (D10): after every physics frame's movement, no two living
## combatants may overlap. Each combatant is a circle in plane space (radius in
## tiles, Combatant.body_radius; 0 = no body, e.g. the suite's stub). An overlap
## is corrected along the center line, split by each side's body_share
## (Cfg.BODY_SPLIT_PLAYER 0.75 / Cfg.BODY_SPLIT_ENEMY 0.25), then clamped to
## the arena; whatever a wall clamps away is taken by the other body, so the
## pair always separates (a player pinned to a wall still cannot be overlapped).
##
## ArenaFloor calls this through call_deferred from its _physics_process: the
## engine flushes the message queue at the END of SceneTree.physics_process,
## after every node's _physics_process, so the resolver sees both combatants'
## final positions of the frame no matter where the Arena sits in tree order
## (probe-verified on 4.8: callbacks run parent -> children, siblings in order,
## Arena first). Position syncs to the screen projection so the correction
## renders this frame. Dead bodies are skipped: a corpse never pushes anyone.

## D53: the settle loop's bound and its quiet threshold (half INV-36's
## 0.001 tolerance, so a settled frame always satisfies the invariant).
const MAX_SETTLE_PASSES := 16
const SETTLE_EPS := 0.0005


static func resolve(tree: SceneTree) -> void:
	if tree == null:
		return
	var bodies: Array[Combatant] = []
	for node in tree.get_nodes_in_group("combatants"):
		var combatant := node as Combatant
		if combatant == null or combatant.dead or combatant.body_radius <= 0.0 or combatant.is_queued_for_deletion():
			continue
		bodies.append(combatant)
	# D53: repeat the pairwise pass until a full pass applies no
	# correction larger than SETTLE_EPS (bounded). A single pass does
	# not converge with three or more bodies: correcting one pair moves
	# the body it shares with the next pair (the player absorbs 75
	# percent of every correction) and can re-open an earlier pair by a
	# hair, the residual INV-36 kept tripping on in pack fights. A
	# two-body separation settles on the first pass and is bit-identical
	# to the single pass this replaces.
	for pass_i in MAX_SETTLE_PASSES:
		var worst := 0.0
		for i in bodies.size():
			for j in range(i + 1, bodies.size()):
				worst = maxf(worst, _separate(bodies[i], bodies[j]))
		if worst <= SETTLE_EPS:
			break


## Returns the overlap it corrected (0.0 when the pair already stands
## separated), the settle loop's convergence read.
static func _separate(a: Combatant, b: Combatant) -> float:
	var min_dist := a.body_radius + b.body_radius
	var delta := b.plane - a.plane
	var dist := delta.length()
	if dist >= min_dist:
		return 0.0
	# Exactly coincident centers have no center line: split along +x.
	var dir := delta / dist if dist > 0.0001 else Vector2.RIGHT
	var overlap := min_dist - dist
	a.plane = (a.plane - dir * overlap * a.body_share).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	b.plane = (b.plane + dir * overlap * b.body_share).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	var residual := min_dist - a.plane.distance_to(b.plane)
	if residual > 0.0001:
		b.plane = (b.plane + dir * residual).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
		residual = min_dist - a.plane.distance_to(b.plane)
		if residual > 0.0001:
			a.plane = (a.plane - dir * residual).clamp(Cfg.ARENA_MIN, Cfg.ARENA_MAX)
	a.position = Iso.to_screen(a.plane)
	b.position = Iso.to_screen(b.plane)
	return overlap
