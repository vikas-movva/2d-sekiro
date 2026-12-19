class_name MoveKit
extends RefCounted
## D38: the loader for the kit's data file. Every move in play is a
## MoveSpec built from game/data/move_kit.json through here (INV-58);
## the file is read once and cached, and a record that fails validation
## is skipped with its error logged, never half-loaded.

const DATA_PATH := "res://data/move_kit.json"

static var _records: Dictionary = {}
static var _loaded := false


static func records() -> Dictionary:
	if _loaded:
		return _records
	_loaded = true
	var text := FileAccess.get_file_as_string(DATA_PATH)
	if text.is_empty():
		push_error("MoveKit: cannot read %s" % DATA_PATH)
		return _records
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Array):
		push_error("MoveKit: %s is not a JSON array of records" % DATA_PATH)
		return _records
	for entry in parsed:
		if not (entry is Dictionary):
			push_error("MoveKit: a record in %s is not an object" % DATA_PATH)
			continue
		var spec := MoveSpec.from_dict(entry)
		if spec == null:
			continue
		if _records.has(spec.id):
			push_error("MoveKit: duplicate move id %s" % spec.id)
			continue
		_records[spec.id] = spec
	return _records


## The record for `id`, or null when the kit has no such move.
static func get_spec(id: String) -> MoveSpec:
	return records().get(id) as MoveSpec
