extends SceneTree

## Headless test suite for Godotion's runtime core.
##
## Run with:
##   godot --headless --path . --script res://tests/test_core.gd
##
## Exits non-zero on the first failing assertion count, so it is CI-usable.
## Only `core/` is covered — the editor UI needs a real editor to drive.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_test_easing()
	_test_bezier()
	_test_track_sampling()
	_test_interpolation_types()
	_test_track_kinds()
	_test_timeline_time()
	_test_null_holes()
	_test_key_removal()
	_test_player_applies_to_scene()

	print("")
	print("%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: %s" % label)


func _close(a: float, b: float, label: String, epsilon: float = 0.0001) -> void:
	_check(absf(a - b) <= epsilon, "%s (got %f, expected %f)" % [label, a, b])


func _test_easing() -> void:
	_close(MotionEasing.apply(MotionKey.Interp.LINEAR, 0.5), 0.5, "linear midpoint")
	_close(MotionEasing.apply(MotionKey.Interp.LINEAR, 0.0), 0.0, "linear start")
	_close(MotionEasing.apply(MotionKey.Interp.LINEAR, 1.0), 1.0, "linear end")
	_close(MotionEasing.apply(MotionKey.Interp.CONSTANT, 0.99), 0.0, "constant holds")
	_close(MotionEasing.apply(MotionKey.Interp.EASE_IN, 0.5), 0.125, "ease in midpoint")
	_close(MotionEasing.apply(MotionKey.Interp.EASE_OUT, 0.5), 0.875, "ease out midpoint")
	_close(MotionEasing.apply(MotionKey.Interp.EASE_IN_OUT, 0.5), 0.5, "ease in-out midpoint")

	# Out-of-range input must clamp rather than extrapolate.
	_close(MotionEasing.apply(MotionKey.Interp.LINEAR, 1.8), 1.0, "linear clamps high")
	_close(MotionEasing.apply(MotionKey.Interp.LINEAR, -0.4), 0.0, "linear clamps low")

	# Every curve must be monotonic across the segment.
	for interp in [MotionKey.Interp.LINEAR, MotionKey.Interp.EASE_IN,
			MotionKey.Interp.EASE_OUT, MotionKey.Interp.EASE_IN_OUT]:
		var previous := -1.0
		var monotonic := true
		for step in range(21):
			var w: float = MotionEasing.apply(interp, step / 20.0)
			if w < previous - 0.0001:
				monotonic = false
			previous = w
		_check(monotonic, "curve %d is monotonic" % interp)


func _test_bezier() -> void:
	var out_h := Vector2(0.25, 0.0)
	var in_h := Vector2(-0.25, 0.0)
	_close(MotionEasing.bezier_weight(out_h, in_h, 0.0), 0.0, "bezier start")
	_close(MotionEasing.bezier_weight(out_h, in_h, 1.0), 1.0, "bezier end")
	_close(MotionEasing.bezier_weight(out_h, in_h, 0.5), 0.5, "bezier symmetric midpoint", 0.01)

	# Flat handles are the case that breaks a Newton solver; bisection must cope.
	var flat := MotionEasing.bezier_weight(Vector2(1.0, 0.0), Vector2(-1.0, 0.0), 0.5)
	_check(flat >= 0.0 and flat <= 1.0, "flat handles stay in range (got %f)" % flat)


func _test_track_sampling() -> void:
	var track := MotionTrack.new()
	track.property = "position:x"
	track.set_key(0.0, 0.0)
	track.set_key(1.0, 100.0)

	_check(track.sample(-1.0) == 0.0, "sample before first key clamps")
	_close(track.sample(0.5), 50.0, "linear sample midpoint")
	_check(track.sample(2.0) == 100.0, "sample after last key clamps")
	_close(track.get_length(), 1.0, "track length is last key time")

	# set_key on an existing time replaces rather than appending.
	track.set_key(1.0, 200.0)
	_check(track.keys.size() == 2, "set_key replaces at the same time")
	_check(track.sample(1.0) == 200.0, "replaced value is used")

	# Keys must stay sorted regardless of insertion order.
	track.set_key(0.5, 999.0)
	_check(track.keys[1].time == 0.5, "keys re-sort on insert")

	# Constant interpolation holds until the next key.
	var hold := MotionTrack.new()
	hold.set_key(0.0, 10.0, MotionKey.Interp.CONSTANT)
	hold.set_key(1.0, 20.0)
	_check(hold.sample(0.99) == 10.0, "constant holds until next key")

	# An empty track has no opinion, which is distinct from keying zero.
	var empty := MotionTrack.new()
	_check(empty.sample(0.0) == null, "empty track samples null")

	# Zero-length segments must not divide by zero.
	var degenerate := MotionTrack.new()
	degenerate.set_key(0.0, 0.0)
	var twin := MotionKey.new()
	twin.time = 0.0
	twin.value = 50.0
	degenerate.add_key(twin)
	_check(degenerate.sample(0.0) != null, "duplicate-time keys do not crash")


func _test_interpolation_types() -> void:
	_close(MotionTrack.interpolate_values(0.0, 10.0, 0.5), 5.0, "float lerp")
	_check(MotionTrack.interpolate_values(0, 10, 0.5) == 5, "int lerp rounds")
	_check(MotionTrack.interpolate_values(Vector2.ZERO, Vector2(10, 20), 0.5) == Vector2(5, 10), "Vector2 lerp")
	_check(MotionTrack.interpolate_values(Vector3.ZERO, Vector3(2, 4, 6), 0.5) == Vector3(1, 2, 3), "Vector3 lerp")
	_check(MotionTrack.interpolate_values(Color.BLACK, Color.WHITE, 0.5).r == 0.5, "Color lerp")
	_check(MotionTrack.interpolate_values(true, false, 0.2) == true, "bool snaps low")
	_check(MotionTrack.interpolate_values(true, false, 0.8) == false, "bool snaps high")
	# Mismatched types must degrade rather than error.
	_check(MotionTrack.interpolate_values(1.0, Vector2.ZERO, 0.2) == 1.0, "type mismatch falls back")


func _test_track_kinds() -> void:
	var cases := {
		"position": MotionTrack.Kind.TRANSFORM,
		"position:x": MotionTrack.Kind.TRANSFORM,
		"rotation": MotionTrack.Kind.ROTATION,
		"scale:y": MotionTrack.Kind.SCALE,
		"modulate": MotionTrack.Kind.COLOR,
		"modulate:a": MotionTrack.Kind.OPACITY,
		"visible": MotionTrack.Kind.CUSTOM,
	}
	for property in cases:
		var track := MotionTrack.new()
		track.property = property
		_check(track.get_kind() == cases[property], "kind of '%s'" % property)

	# An explicit override must win over inference.
	var overridden := MotionTrack.new()
	overridden.property = "position"
	overridden.kind_override = MotionTrack.Kind.COLOR
	_check(overridden.get_kind() == MotionTrack.Kind.COLOR, "kind_override wins")


func _test_timeline_time() -> void:
	var timeline := MotionTimeline.new()
	timeline.duration = 2.0
	timeline.fps = 60

	timeline.loop_mode = MotionTimeline.LoopMode.NONE
	_close(timeline.wrap_time(3.0), 2.0, "no-loop clamps to duration")
	_check(timeline.is_finished(2.0), "no-loop reports finished")

	timeline.loop_mode = MotionTimeline.LoopMode.LOOP
	_close(timeline.wrap_time(2.5), 0.5, "loop wraps")
	_check(not timeline.is_finished(9.0), "looping never finishes")

	timeline.loop_mode = MotionTimeline.LoopMode.PING_PONG
	_close(timeline.wrap_time(1.0), 1.0, "ping-pong forward leg")
	_close(timeline.wrap_time(3.0), 1.0, "ping-pong return leg")
	_close(timeline.wrap_time(4.0), 0.0, "ping-pong completes a cycle")

	_close(timeline.snap_to_frame(0.334), 0.333333, "snap to 60fps frame", 0.0001)

	# duration has a floor so wrap_time can never divide by zero.
	timeline.duration = -5.0
	_check(timeline.duration > 0.0, "duration clamps positive")


## Regression: adding an element to `tracks` or `keys` in the inspector creates
## a null slot before the user assigns a resource. Every read path must survive
## that, because the panel redraws on the very next frame.
func _test_null_holes() -> void:
	var timeline := MotionTimeline.new()
	var real := MotionTrack.new()
	real.property = "position:x"
	real.set_key(0.0, 0.0)
	real.set_key(1.0, 10.0)

	# Mirrors the inspector: [null, track, null].
	var holed: Array[MotionTrack] = [null, real, null]
	timeline.tracks = holed

	_check(timeline.get_valid_tracks().size() == 1, "null tracks filtered from view")
	_check(timeline.get_valid_tracks()[0] == real, "surviving track is the real one")
	_check(timeline.tracks.size() == 3, "raw array keeps the holes for the inspector")
	_close(timeline.get_keyed_length(), 1.0, "keyed length skips nulls")
	_check(timeline.find_track(real.node_path, "position:x") == real, "find_track skips nulls")

	var track := MotionTrack.new()
	var key_a := MotionKey.new()
	key_a.time = 1.0
	key_a.value = 100.0
	var key_b := MotionKey.new()
	key_b.time = 0.0
	key_b.value = 0.0
	# Unsorted, with holes on both ends — the sort comparator must not deref null.
	var holed_keys: Array[MotionKey] = [null, key_a, null, key_b, null]
	track.keys = holed_keys

	_check(track.get_valid_keys().size() == 2, "null keys filtered from view")
	_check(track.get_valid_keys()[0] == key_b, "valid keys are time-sorted")
	_close(track.get_length(), 1.0, "length ignores nulls")
	_close(track.sample(0.5), 50.0, "sampling works through holes")
	_check(track.find_key_at(1.0) == key_a, "find_key_at skips nulls")

	# A track that is nothing but holes must behave like an empty track.
	var all_null := MotionTrack.new()
	var only_holes: Array[MotionKey] = [null, null]
	all_null.keys = only_holes
	_check(all_null.sample(0.5) == null, "all-null track samples null")
	_close(all_null.get_length(), 0.0, "all-null track has zero length")

	# The player must skip null tracks rather than crash mid-apply.
	var player := MotionPlayer.new()
	get_root().add_child(player)
	player.timeline = timeline
	player.apply_at(0.5)
	_check(true, "player survives null tracks")
	player.queue_free()

	# Track edits must propagate up so the panel repaints.
	var notified := [false]
	timeline.changed.connect(func() -> void: notified[0] = true)
	real.set_key(0.5, 5.0)
	_check(notified[0], "track changes propagate to the timeline")


## Regression: `remove_key` used to drop the key from `keys` without rebuilding
## the `_valid_keys` view, so a deleted key kept drawing and kept being sampled.
## This is the undo side of "Insert Keys" as well as the Delete button, so both
## gestures appeared to do nothing.
func _test_key_removal() -> void:
	var track := MotionTrack.new()
	track.property = "position:x"
	track.set_key(0.0, 0.0)
	var doomed := track.set_key(1.0, 100.0)

	_check(track.remove_key(doomed), "remove_key reports success")
	_check(track.keys.size() == 1, "removed key leaves the raw array")
	_check(track.get_valid_keys().size() == 1, "removed key leaves the sampling view")
	_check(track.sample(0.5) == 0.0, "sampling ignores the removed key")
	_close(track.get_length(), 0.0, "length ignores the removed key")
	_check(track.find_key_at(1.0) == null, "find_key_at ignores the removed key")

	# Removing an unknown key must be a no-op, not a corruption.
	var stranger := MotionKey.new()
	_check(not track.remove_key(stranger), "removing an unknown key reports failure")
	_check(track.get_valid_keys().size() == 1, "failed removal leaves the view intact")

	# Re-adding is the undo path for a delete; it must restore sampling too.
	track.add_key(doomed)
	_check(track.get_valid_keys().size() == 2, "re-added key returns to the view")
	_close(track.sample(0.5), 50.0, "re-added key is sampled again")

	# Removing the last key returns the track to "no opinion".
	track.remove_key(doomed)
	track.remove_key(track.get_valid_keys()[0])
	_check(track.get_valid_keys().is_empty(), "emptied track has no valid keys")
	_check(track.sample(0.5) == null, "emptied track samples null")

	# Re-keying a time must update the value in place, which is how the Key
	# button records a new pose onto an existing key.
	var rekeyed := MotionTrack.new()
	rekeyed.property = "position:x"
	rekeyed.set_key(0.0, 0.0)
	rekeyed.set_key(1.0, 100.0)
	rekeyed.set_key(1.0, 500.0)
	_check(rekeyed.get_valid_keys().size() == 2, "re-keying does not add a key")
	_check(rekeyed.find_key_at(1.0).value == 500.0, "re-keying updates the value")
	_close(rekeyed.sample(0.5), 250.0, "re-keyed value is sampled")

	# Editing a key's value must notify, or the panel keeps drawing stale state
	# and the timeline never propagates the change upward.
	var value_notified := [false]
	var edited := MotionTrack.new()
	var edited_key := edited.set_key(0.0, 1.0)
	edited.changed.connect(func() -> void: value_notified[0] = true)
	edited_key.value = 99.0
	_check(value_notified[0], "editing a key value emits changed")

	# Removal must notify so the panel and canvas repaint.
	var notified := [false]
	var watched := MotionTrack.new()
	var key := watched.set_key(0.0, 1.0)
	watched.changed.connect(func() -> void: notified[0] = true)
	watched.remove_key(key)
	_check(notified[0], "removal emits changed")


func _test_player_applies_to_scene() -> void:
	var root := Node2D.new()
	get_root().add_child(root)

	var target := Node2D.new()
	target.name = "Target"
	root.add_child(target)

	var player := MotionPlayer.new()
	root.add_child(player)
	player.root_node = player.get_path_to(root)

	var timeline := MotionTimeline.new()
	timeline.duration = 1.0
	var track := timeline.get_or_create_track(root.get_path_to(target), "position:x")
	track.set_key(0.0, 0.0)
	track.set_key(1.0, 100.0)
	player.timeline = timeline

	player.apply_at(0.0)
	_close(target.position.x, 0.0, "player writes start value")
	player.apply_at(0.5)
	_close(target.position.x, 50.0, "player writes interpolated value")
	player.apply_at(1.0)
	_close(target.position.x, 100.0, "player writes end value")

	# A disabled track must stop writing.
	track.enabled = false
	target.position.x = -1.0
	player.apply_at(0.5)
	_close(target.position.x, -1.0, "disabled track is skipped")
	track.enabled = true

	# get_or_create_track must not duplicate an existing track.
	var again := timeline.get_or_create_track(root.get_path_to(target), "position:x")
	_check(again == track, "get_or_create_track reuses")
	_check(timeline.tracks.size() == 1, "no duplicate track added")

	# seek must clamp to the timeline and keep the scene in sync.
	player.seek(5.0)
	_close(player.get_time(), 1.0, "seek clamps to duration")
	_close(target.position.x, 100.0, "seek applies")

	# An unresolvable node path must warn, not crash.
	var broken := timeline.get_or_create_track(NodePath("Nonexistent"), "position:x")
	broken.set_key(0.0, 5.0)
	player.apply_at(0.0)
	_check(true, "missing node path does not crash")

	root.queue_free()
