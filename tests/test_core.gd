extends SceneTree

## Headless test suite for Godotion's runtime core.
##
## Run with:
##   godot --headless --path . --script res://tests/test_core.gd
##
## Exits non-zero on the first failing assertion count, so it is CI-usable.
## Only `core/` is covered — the editor UI needs a real editor to drive.

## Preloaded as a const rather than `load()`ed into a var: the dialog has no
## `class_name`, and GDScript cannot infer `:=` through an untyped dynamic
## member. This is the same trap STATE.md records against both canvases.
const AddTrackDialog := preload("res://addons/godotion/editor/add_track_dialog.gd")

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
	_test_track_offset()
	_test_solo_and_enable()
	_test_markers()
	_test_loop_region()
	_test_easing_presets()
	_test_track_reorder()
	_test_key_is_inspectable()
	_test_layout_conflict()
	_test_property_picker_order()
	_test_player_applies_to_scene()
	_test_duplicate_track_is_complete()
	_test_reorder_by_track()
	_test_handles_emit_changed()
	_test_stale_key_subscriptions()
	_test_active_track_cache()
	_test_property_path_cache()
	_test_player_loops_every_cycle()
	_test_player_respects_play_range()
	_test_trigger_windows()
	_test_trigger_firing()
	_test_trigger_method_picker()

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

	# Integer vectors and Rect2 used to fall through to the discrete branch and
	# snap at the midpoint, which reads as "the track does nothing, then jumps".
	_check(MotionTrack.interpolate_values(Vector2i.ZERO, Vector2i(10, 20), 0.5) == Vector2i(5, 10),
		"Vector2i lerps and rounds")
	_check(MotionTrack.interpolate_values(Vector3i.ZERO, Vector3i(2, 4, 7), 0.5) == Vector3i(1, 2, 4),
		"Vector3i lerps and rounds")
	_check(MotionTrack.interpolate_values(Vector4i.ZERO, Vector4i(2, 4, 6, 8), 0.5) == Vector4i(1, 2, 3, 4),
		"Vector4i lerps and rounds")
	var rect: Rect2 = MotionTrack.interpolate_values(
		Rect2(0, 0, 10, 10), Rect2(10, 10, 20, 20), 0.5)
	_check(rect.position == Vector2(5, 5) and rect.size == Vector2(15, 15), "Rect2 lerps both parts")
	var basis: Basis = MotionTrack.interpolate_values(
		Basis.IDENTITY, Basis.from_euler(Vector3(0, PI * 0.5, 0)), 0.5)
	_check(basis.get_euler().y > 0.1, "Basis slerps rather than snapping")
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


## Staggering: `time_offset` shifts a track in time without moving its keys, so
## many identical tracks can be fanned out.
func _test_track_offset() -> void:
	var track := MotionTrack.new()
	track.property = "position:x"
	track.set_key(0.0, 0.0)
	track.set_key(1.0, 100.0)

	_close(track.sample(0.5), 50.0, "no offset samples normally")
	_close(track.get_length(), 1.0, "no offset length")

	track.time_offset = 0.5
	_close(track.sample(0.5), 0.0, "offset delays the start")
	_close(track.sample(1.0), 50.0, "offset shifts the midpoint")
	_close(track.sample(1.5), 100.0, "offset shifts the end")
	_close(track.get_length(), 1.5, "length includes the offset")

	# A negative offset pulls the track earlier and must still clamp cleanly.
	track.time_offset = -0.5
	_close(track.sample(0.0), 50.0, "negative offset advances the track")
	_close(track.sample(0.5), 100.0, "negative offset reaches the end early")

	# Keys themselves must be untouched by offsetting.
	_close(track.get_valid_keys()[0].time, 0.0, "offset does not move keys")
	_close(track.get_valid_keys()[1].time, 1.0, "offset does not move keys (2)")

	# Curve-editability and range reporting drive the curve view.
	_check(track.is_curve_editable(), "float track is curve editable")
	_check(track.get_value_range() == Vector2(0.0, 100.0), "value range spans the keys")
	var vec := MotionTrack.new()
	vec.set_key(0.0, Vector2.ZERO)
	_check(not vec.is_curve_editable(), "vector track is not curve editable")
	_check(MotionTrack.new().get_value_range() == Vector2.ZERO, "empty track has no range")


## Solo beats enable, matching every mixer the user has ever touched.
func _test_solo_and_enable() -> void:
	var timeline := MotionTimeline.new()
	var a := timeline.get_or_create_track(NodePath("A"), "position:x")
	var b := timeline.get_or_create_track(NodePath("B"), "position:x")
	var c := timeline.get_or_create_track(NodePath("C"), "position:x")

	_check(not timeline.has_solo(), "nothing soloed by default")
	_check(timeline.get_active_tracks().size() == 3, "all enabled tracks are active")

	b.enabled = false
	_check(timeline.get_active_tracks().size() == 2, "disabled track drops out")

	c.solo = true
	_check(timeline.has_solo(), "solo is detected")
	var active := timeline.get_active_tracks()
	_check(active.size() == 1 and active[0] == c, "solo wins over enabled")

	# A soloed but disabled track still plays — solo is an override, not a filter.
	c.enabled = false
	_check(timeline.get_active_tracks().size() == 1, "solo overrides its own enable flag")

	a.solo = true
	_check(timeline.get_active_tracks().size() == 2, "multiple solos accumulate")

	# Clearing every solo restores the enable-based set.
	a.solo = false
	c.solo = false
	_check(timeline.get_active_tracks().size() == 1, "clearing solo restores enable")

	# Property-less tracks are never active; they have nothing to write.
	var blank := MotionTrack.new()
	timeline.add_track(blank)
	blank.enabled = true
	_check(not timeline.get_active_tracks().has(blank), "property-less track is inactive")


func _test_markers() -> void:
	var timeline := MotionTimeline.new()
	var late := MotionMarker.new()
	late.name = "End"
	late.time = 2.0
	var early := MotionMarker.new()
	early.name = "Start"
	early.time = 0.5

	timeline.add_marker(late)
	timeline.add_marker(early)
	_check(timeline.get_valid_markers().size() == 2, "markers are stored")
	_check(timeline.get_valid_markers()[0] == early, "markers sort by time")

	_check(timeline.get_marker_at(0.5) == early, "marker lookup by time")
	_check(timeline.get_marker_at(1.0) == null, "no marker at an empty time")

	# Moving a marker must re-sort on the next mutation, not corrupt the order.
	early.time = 3.0
	timeline.sort_markers()
	_check(timeline.get_valid_markers()[0] == late, "markers re-sort after a move")

	_check(timeline.remove_marker(late), "marker removal reports success")
	_check(timeline.get_valid_markers().size() == 1, "removed marker leaves the view")
	_check(not timeline.remove_marker(late), "removing twice reports failure")

	# Inspector holes must not crash the sort, same as tracks and keys.
	var holed: Array[MotionMarker] = [null, early, null]
	timeline.markers = holed
	_check(timeline.get_valid_markers().size() == 1, "null markers filtered")

	# Marker edits must propagate so the ruler repaints.
	var notified := [false]
	timeline.changed.connect(func() -> void: notified[0] = true)
	early.name = "Renamed"
	_check(notified[0], "marker edits propagate to the timeline")


func _test_loop_region() -> void:
	var timeline := MotionTimeline.new()
	timeline.duration = 4.0

	_check(timeline.get_play_range() == Vector2(0.0, 4.0), "default range is the duration")

	timeline.loop_region_start = 1.0
	timeline.loop_region_end = 3.0
	_check(timeline.get_play_range() == Vector2(0.0, 4.0), "region ignored until enabled")

	timeline.loop_region_enabled = true
	_check(timeline.get_play_range() == Vector2(1.0, 3.0), "enabled region narrows the range")

	timeline.loop_mode = MotionTimeline.LoopMode.NONE
	_close(timeline.wrap_time(0.0), 1.0, "clamping respects the region start")
	_close(timeline.wrap_time(9.0), 3.0, "clamping respects the region end")
	_check(timeline.is_finished(3.0), "finishing respects the region end")
	_check(not timeline.is_finished(2.0), "not finished inside the region")

	timeline.loop_mode = MotionTimeline.LoopMode.LOOP
	_close(timeline.wrap_time(1.5), 1.5, "looping inside the region is identity")
	_close(timeline.wrap_time(3.5), 1.5, "looping wraps within the region")

	timeline.loop_mode = MotionTimeline.LoopMode.PING_PONG
	_close(timeline.wrap_time(2.0), 2.0, "ping-pong forward leg in region")
	_close(timeline.wrap_time(4.0), 2.0, "ping-pong return leg in region")

	# An inverted or empty region must degrade to the full duration, never to a
	# zero-length range that would freeze playback.
	timeline.loop_region_end = 0.5
	_check(timeline.get_play_range() == Vector2(0.0, 4.0), "inverted region is ignored")


func _test_easing_presets() -> void:
	_check(MotionEasing.preset_names().size() > 0, "presets are listed")
	for name in MotionEasing.preset_names():
		var handles := MotionEasing.preset(name)
		_check(handles.size() == 2, "preset '%s' has two handles" % name)
		# Every preset must produce a curve that starts at 0, ends at 1 and never
		# leaves a sane band — overshooting presets are allowed a margin.
		var w0: float = MotionEasing.bezier_weight(handles[0], handles[1], 0.0)
		var w1: float = MotionEasing.bezier_weight(handles[0], handles[1], 1.0)
		_close(w0, 0.0, "preset '%s' starts at 0" % name, 0.01)
		_close(w1, 1.0, "preset '%s' ends at 1" % name, 0.01)
		var sane := true
		for i in range(21):
			var w: float = MotionEasing.bezier_weight(handles[0], handles[1], i / 20.0)
			if w < -1.0 or w > 2.0:
				sane = false
		_check(sane, "preset '%s' stays in a sane band" % name)
	_check(MotionEasing.preset("Nonexistent").is_empty(), "unknown preset returns empty")


func _test_track_reorder() -> void:
	var timeline := MotionTimeline.new()
	var a := timeline.get_or_create_track(NodePath("A"), "position:x")
	var b := timeline.get_or_create_track(NodePath("B"), "position:x")
	var c := timeline.get_or_create_track(NodePath("C"), "position:x")

	_check(timeline.move_track(0, 2), "move reports success")
	_check(timeline.tracks[2] == a, "moved track lands at the target")
	_check(timeline.tracks[0] == b and timeline.tracks[1] == c, "others shift up")
	_check(timeline.get_valid_tracks()[2] == a, "the null-free view follows")

	# Moving back must restore the original order exactly — this is the undo path.
	_check(timeline.move_track(2, 0), "move back reports success")
	_check(timeline.tracks[0] == a and timeline.tracks[1] == b and timeline.tracks[2] == c,
		"move is its own inverse")

	_check(not timeline.move_track(1, 1), "moving onto itself is a no-op")
	_check(not timeline.move_track(-1, 0), "negative source rejected")
	_check(not timeline.move_track(9, 0), "out-of-range source rejected")

	# A drag past the end must clamp, not corrupt the array.
	_check(timeline.move_track(0, 99), "past-the-end target clamps")
	_check(timeline.tracks.size() == 3, "clamped move keeps every track")
	_check(timeline.tracks[2] == a, "clamped move lands at the last slot")


## Regression: `value` was declared `@export_storage`, which stores a property
## without giving it editor usage. It saved and loaded correctly but was
## invisible everywhere in Godot, so there was no way to see what a key held.
func _test_key_is_inspectable() -> void:
	var key := MotionKey.new()
	var seen := {}
	for entry in key.get_property_list():
		seen[entry["name"]] = entry["usage"]

	_check(seen.has("value"), "value appears in the property list")
	var usage: int = seen.get("value", 0)
	_check(usage & PROPERTY_USAGE_STORAGE != 0, "value is stored")
	_check(usage & PROPERTY_USAGE_EDITOR != 0, "value is visible in the inspector")

	# The rest of the key must stay inspectable too.
	for name in ["time", "interp", "in_handle", "out_handle"]:
		_check(seen.get(name, 0) & PROPERTY_USAGE_EDITOR != 0, "%s is inspectable" % name)


## A Control parented to a Container has its position rewritten every layout
## pass, so a position track is applied and then silently undone. The player
## must say so rather than looking broken.
func _test_layout_conflict() -> void:
	var container := VBoxContainer.new()
	var child := ColorRect.new()
	child.name = "Child"
	container.add_child(child)

	_check(not MotionPlayer.describe_layout_conflict(child, "position").is_empty(),
		"position inside a Container is reported")
	_check(not MotionPlayer.describe_layout_conflict(child, "position:x").is_empty(),
		"sub-path position is reported too")
	_check(not MotionPlayer.describe_layout_conflict(child, "size").is_empty(),
		"size inside a Container is reported")

	# Properties a container does not manage must not be flagged.
	for safe in ["modulate", "rotation", "scale", "self_modulate:a"]:
		_check(MotionPlayer.describe_layout_conflict(child, safe).is_empty(),
			"'%s' is not flagged" % safe)

	# A Control that is not in a container is fine.
	var free_control := ColorRect.new()
	var plain := Node2D.new()
	plain.add_child(free_control)
	_check(MotionPlayer.describe_layout_conflict(free_control, "position").is_empty(),
		"Control outside a Container is not flagged")

	# Non-Controls never have this problem.
	var node2d := Node2D.new()
	var holder := Node2D.new()
	holder.add_child(node2d)
	_check(MotionPlayer.describe_layout_conflict(node2d, "position").is_empty(),
		"Node2D is never flagged")

	container.free()
	plain.free()
	holder.free()


## Regression: the Add Track picker offered properties in `get_property_list()`
## order, so index 0 — the default selection — was `process_mode` for every node
## type in existence. Accepting the default produced a track that cannot move
## anything on screen, which reads as "keyframes do nothing".
##
## The dialog script is editor-only but this function is static and pure, so it
## is testable here.
func _test_property_picker_order() -> void:
	const Dialog := preload("res://addons/godotion/editor/add_track_dialog.gd")

	for maker in [Label.new(), ColorRect.new(), Node2D.new(), Sprite2D.new()]:
		var node: Node = maker
		var props := Dialog.collect_animatable_properties(node)
		var label := node.get_class()
		_check(props.size() > 0, "%s exposes animatable properties" % label)
		_check(props[0] == "position", "%s defaults to 'position', not internals" % label)

		# The engine bookkeeping that used to lead the list must be gone entirely.
		for banned in ["process_mode", "process_priority", "physics_interpolation_mode",
				"auto_translate_mode", "process_thread_group"]:
			_check(not props.has(banned), "%s omits '%s'" % [label, banned])

		# Component expansion must survive the reordering.
		_check(props.has("position:x") and props.has("position:y"),
			"%s still expands vector components" % label)
		node.free()

	# Colors keep their channel expansion, and alpha is reachable.
	var rect := ColorRect.new()
	var rect_props := Dialog.collect_animatable_properties(rect)
	_check(rect_props.has("modulate:a"), "modulate:a is offered")
	_check(rect_props.has("color"), "ColorRect keeps its own 'color'")
	# Preferred entries lead, but nothing useful is lost from the tail.
	_check(rect_props.has("visible"), "less-common properties are still listed")
	rect.free()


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


## Regression: duplicating a track dropped `time_offset`, `locked` and `solo`.
## Staggering a duplicate is the main reason to duplicate a track at all, and
## `time_offset` is the field that does the staggering.
func _test_duplicate_track_is_complete() -> void:
	var track := MotionTrack.new()
	track.node_path = NodePath("Card")
	track.property = "position:x"
	track.time_offset = 1.25
	track.locked = true
	track.solo = true
	track.enabled = false
	track.kind_override = MotionTrack.Kind.SCALE
	track.set_key(0.0, 10.0)
	track.set_key(1.0, 20.0)

	var copy := track.duplicate_track()
	_close(copy.time_offset, 1.25, "duplicate keeps time_offset")
	_check(copy.locked, "duplicate keeps locked")
	_check(copy.solo, "duplicate keeps solo")
	_check(not copy.enabled, "duplicate keeps enabled")
	_check(copy.kind_override == MotionTrack.Kind.SCALE, "duplicate keeps kind_override")
	_check(copy.node_path == track.node_path, "duplicate keeps node_path")
	_check(copy.get_valid_keys().size() == 2, "duplicate copies the keys")
	_check(copy.get_valid_keys()[0] != track.get_valid_keys()[0], "duplicated keys are new resources")


## Regression: the dope sheet reported a *row* index — into the filtered,
## null-free view — and the panel fed it to `move_track`, which indexes the raw
## array. With a hole in the array (or a filter set) the track landed in the
## wrong slot. Reordering is now expressed as "put this one before that one".
func _test_reorder_by_track() -> void:
	var a := MotionTrack.new()
	a.property = "a"
	var b := MotionTrack.new()
	b.property = "b"
	var c := MotionTrack.new()
	c.property = "c"

	# The case that used to fail: a hole ahead of every real track.
	var timeline := MotionTimeline.new()
	var raw: Array[MotionTrack] = [null, a, b, c]
	timeline.tracks = raw
	var target := timeline.resolve_move_target(c, b)
	_check(target >= 0, "moving c before b resolves")
	_check(timeline.move_track(timeline.tracks.find(c), target), "move applies")
	var order := PackedStringArray()
	for track in timeline.get_valid_tracks():
		order.append(track.property)
	_check(order == PackedStringArray(["a", "c", "b"]),
		"c lands before b across a hole (got %s)" % [order])

	# Forward moves: the source is spliced out first, so the target shifts down.
	var forward := MotionTimeline.new()
	var raw2: Array[MotionTrack] = [a, b, c]
	forward.tracks = raw2
	var t2 := forward.resolve_move_target(a, c)
	_check(forward.move_track(0, t2), "moving a before c applies")
	_check(forward.tracks[0] == b and forward.tracks[1] == a and forward.tracks[2] == c,
		"a lands immediately before c")

	# A null target means "to the end".
	var tail := MotionTimeline.new()
	var raw3: Array[MotionTrack] = [a, b, c]
	tail.tracks = raw3
	var t3 := tail.resolve_move_target(a, null)
	_check(tail.move_track(0, t3), "moving a to the end applies")
	_check(tail.tracks[2] == a, "a lands last")

	# No-ops must be reported as such rather than pushing an empty undo step.
	_check(tail.resolve_move_target(a, a) == -1, "moving a track before itself is a no-op")
	_check(tail.resolve_move_target(a, null) == -1, "moving the last track to the end is a no-op")
	var orphan := MotionTrack.new()
	_check(tail.resolve_move_target(orphan, a) == -1, "a track not in the timeline is rejected")


## Regression: in_handle and out_handle were the only key members without a
## setter, so editing a bezier handle changed the curve and notified nobody.
func _test_handles_emit_changed() -> void:
	var key := MotionKey.new()
	var count := [0]
	key.changed.connect(func() -> void: count[0] += 1)

	key.out_handle = Vector2(0.5, 0.5)
	_check(count[0] == 1, "out_handle emits changed")
	key.in_handle = Vector2(-0.5, 0.5)
	_check(count[0] == 2, "in_handle emits changed")

	# And the track must relay it, the way it already relays value/time/interp.
	var track := MotionTrack.new()
	track.add_key(key)
	var relayed := [0]
	track.changed.connect(func() -> void: relayed[0] += 1)
	key.out_handle = Vector2(0.75, 0.0)
	_check(relayed[0] > 0, "the track relays a handle edit")


## Regression: sort_keys subscribed to every key but never unsubscribed, so a
## removed key kept repainting the track it no longer belonged to — and stayed
## alive as long as that track did.
func _test_stale_key_subscriptions() -> void:
	var track := MotionTrack.new()
	var key := MotionKey.new()
	key.time = 0.0
	key.value = 1.0
	track.add_key(key)
	_check(key.changed.get_connections().size() == 1, "the track subscribes to its key")

	track.remove_key(key)
	_check(key.changed.get_connections().is_empty(), "removing a key drops the subscription")

	var timeline := MotionTimeline.new()
	timeline.add_track(track)
	_check(track.changed.get_connections().size() == 1, "the timeline subscribes to its track")
	timeline.remove_track(track)
	_check(track.changed.get_connections().is_empty(), "removing a track drops the subscription")

	var marker := MotionMarker.new()
	timeline.add_marker(marker)
	_check(marker.changed.get_connections().size() == 1, "the timeline subscribes to its marker")
	timeline.remove_marker(marker)
	_check(marker.changed.get_connections().is_empty(), "removing a marker drops the subscription")


## get_active_tracks is called every frame, so it caches — but the cache must
## fall over the moment solo, enable or the track list changes.
func _test_active_track_cache() -> void:
	var timeline := MotionTimeline.new()
	var a := timeline.get_or_create_track(NodePath("A"), "position:x")
	var b := timeline.get_or_create_track(NodePath("B"), "position:x")
	_check(timeline.get_active_tracks().size() == 2, "both tracks start active")
	_check(timeline.get_active_tracks().size() == 2, "a repeat call agrees")

	b.enabled = false
	_check(timeline.get_active_tracks().size() == 1, "disabling invalidates the cache")
	b.enabled = true
	b.solo = true
	var active := timeline.get_active_tracks()
	_check(active.size() == 1 and active[0] == b, "solo invalidates the cache and wins")

	b.solo = false
	timeline.remove_track(a)
	_check(timeline.get_active_tracks().size() == 1, "removing a track invalidates the cache")


## The player resolves this path for every active track every frame; building it
## per frame was pure allocation.
func _test_property_path_cache() -> void:
	var track := MotionTrack.new()
	_check(track.get_property_path().is_empty(), "an unset property has no path")
	track.property = "position:x"
	_check(track.get_property_path() == NodePath("position:x"), "the path matches the property")
	_check(track.get_property_path() == NodePath("position:x"), "a repeat call agrees")
	track.property = "modulate:a"
	_check(track.get_property_path() == NodePath("modulate:a"), "changing the property rebuilds it")


## Regression: _time grew without bound, so `looped` could only ever fire on the
## first crossing and get_time() reported nonsense on a looping timeline.
func _test_player_loops_every_cycle() -> void:
	var timeline := MotionTimeline.new()
	timeline.duration = 1.0
	timeline.loop_mode = MotionTimeline.LoopMode.LOOP

	var root := Node2D.new()
	get_root().add_child(root)
	var player := MotionPlayer.new()
	root.add_child(player)
	player.root_node = NodePath("..")
	player.timeline = timeline

	var loops := [0]
	player.looped.connect(func() -> void: loops[0] += 1)
	player.play()
	# ~4.1 timeline-seconds. Wrapping leaves a sub-step residue, so a cycle takes
	# 11 steps of 0.1 rather than 10 — hence a range, not an exact count. The
	# regression this guards is "1, ever", which no tolerance can hide.
	for i in range(41):
		player._process(0.1)

	_check(loops[0] >= 3 and loops[0] <= 4,
		"a looping timeline emits `looped` once per cycle (got %d over ~4 cycles)" % loops[0])
	_check(player.get_time() <= timeline.duration,
		"get_time stays inside the timeline (got %f)" % player.get_time())

	# Ping-pong counts one cycle per full there-and-back.
	_check(timeline.get_cycle(0.5) == 0, "cycle 0 before the first wrap")
	_check(timeline.get_cycle(1.5) == 1, "cycle 1 after one loop")
	timeline.loop_mode = MotionTimeline.LoopMode.PING_PONG
	_check(timeline.get_cycle(1.5) == 0, "ping-pong is still mid-cycle on the way back")
	_check(timeline.get_cycle(2.5) == 1, "ping-pong completes a cycle on return")
	timeline.loop_mode = MotionTimeline.LoopMode.NONE
	_check(timeline.get_cycle(99.0) == 0, "a non-looping timeline has no cycles")

	root.queue_free()


## Regression: finishing parked the playhead on `duration`, and seek clamped to
## it — both ignoring an active loop region, so the player came to rest outside
## the range it had just played.
func _test_player_respects_play_range() -> void:
	var timeline := MotionTimeline.new()
	timeline.duration = 10.0
	timeline.loop_region_enabled = true
	timeline.loop_region_start = 2.0
	timeline.loop_region_end = 4.0

	var root := Node2D.new()
	get_root().add_child(root)
	var player := MotionPlayer.new()
	root.add_child(player)
	player.root_node = NodePath("..")
	player.timeline = timeline

	var done := [0]
	player.finished.connect(func() -> void: done[0] += 1)
	player.play(2.0)
	for i in range(40):
		player._process(0.1)

	_check(done[0] == 1, "the region-limited timeline finishes once")
	_close(player.get_time(), 4.0, "it comes to rest on the region end")
	_check(not player.is_playing(), "and stops playing")

	player.seek(9.0)
	_close(player.get_time(), 4.0, "seek clamps to the region end")
	player.seek(0.0)
	_close(player.get_time(), 2.0, "seek clamps to the region start")
	player.stop()
	_close(player.get_time(), 2.0, "stop rewinds to the region start")

	# Without a region the old behaviour is unchanged.
	timeline.loop_region_enabled = false
	player.seek(0.0)
	_close(player.get_time(), 0.0, "no region means seek still reaches zero")
	player.seek(99.0)
	_close(player.get_time(), 10.0, "no region means seek still clamps to duration")

	root.queue_free()


## Counts calls, so a trigger track has something to fire at that is not an
## AudioStreamPlayer — the point is the firing rule, not the audio.
class TriggerSpy extends Node:
	var hits: Array = []

	func cue() -> void:
		hits.append(null)

	func cue_with(value: Variant) -> void:
		hits.append(value)


## The half-open window is the whole mechanism: a closed interval re-fires the
## key under the playhead every frame the playhead does not move, and an open
## one drops keys landing exactly on a frame boundary — which, with snapping on,
## is where keys land essentially always.
func _test_trigger_windows() -> void:
	var track := MotionTrack.new()
	track.mode = MotionTrack.Mode.TRIGGER
	track.property = "cue"
	track.set_key(0.0, null)
	track.set_key(1.0, null)
	track.set_key(2.0, null)

	_check(track.collect_triggers(-0.001, 0.0).size() == 1, "a key at zero is inside the opening window")
	_check(track.collect_triggers(0.0, 0.0).is_empty(), "a still playhead fires nothing")
	_check(track.collect_triggers(0.0, 1.0).size() == 1, "the upper bound is inclusive")
	_check(track.collect_triggers(1.0, 2.0).size() == 1, "the lower bound is exclusive")
	_check(track.collect_triggers(0.5, 2.5).size() == 2, "a wide window collects every key inside it")
	_check(track.collect_triggers(2.0, 0.5).is_empty(), "a backwards window collects nothing")

	# time_offset has to be applied here exactly as sample() applies it, or a
	# staggered trigger track fires on a different beat than it is drawn at.
	track.time_offset = 0.5
	_check(track.collect_triggers(0.4, 0.6).size() == 1, "time_offset shifts the firing beat")
	_check(track.collect_triggers(-0.1, 0.1).is_empty(), "and shifts it away from the unoffset time")

	# Kind and curve behaviour follow the mode, not the property name.
	_check(track.get_kind() == MotionTrack.Kind.TRIGGER, "a trigger track reports Kind.TRIGGER")
	_check(not track.is_curve_editable(), "a trigger track is not curve-editable")
	_check(track.sample(1.0) == null, "sampling a trigger track yields no value")
	_check(track.duplicate_track().mode == MotionTrack.Mode.TRIGGER, "duplicate_track carries the mode")


func _test_trigger_firing() -> void:
	var root := Node2D.new()
	get_root().add_child(root)
	var spy := TriggerSpy.new()
	spy.name = "Spy"
	root.add_child(spy)

	var player := MotionPlayer.new()
	root.add_child(player)
	player.root_node = player.get_path_to(root)

	var timeline := MotionTimeline.new()
	timeline.duration = 4.0
	var track := timeline.get_or_create_track(root.get_path_to(spy), "cue")
	track.mode = MotionTrack.Mode.TRIGGER
	track.set_key(1.0, null)
	track.set_key(2.0, null)
	player.timeline = timeline

	var fired: Array = []
	player.trigger_fired.connect(func(_t: MotionTrack, k: MotionKey) -> void: fired.append(k.time))

	player.apply_at(0.5)
	_check(spy.hits.is_empty(), "nothing fires before the first cue")
	player.apply_at(1.0)
	_check(spy.hits.size() == 1, "crossing a cue fires it")
	_check(fired.size() == 1, "and emits trigger_fired")
	player.apply_at(1.0)
	_check(spy.hits.size() == 1, "holding on a cue does not re-fire it")
	player.apply_at(1.5)
	_check(spy.hits.size() == 1, "advancing past a fired cue does not re-fire it")
	player.apply_at(3.0)
	_check(spy.hits.size() == 2, "a later cue fires when crossed")

	# A seek is a jump, not a traversal. Replaying every cue it flew over is the
	# behaviour that makes a scrubbable timeline unusable with sound on it.
	spy.hits.clear()
	player.seek(0.0)
	player.seek(4.0)
	_check(spy.hits.is_empty(), "seeking across cues fires none of them")

	# ...but playback from the new position still works, which is the thing a
	# naive "never fire after a seek" guard would break.
	player.apply_at(0.0)
	spy.hits.clear()
	player.play(0.5)
	player.apply_at(1.0)
	_check(spy.hits.size() == 1, "playback after a seek still fires")

	# Starting exactly on a cue must sound it, and starting past one must not.
	spy.hits.clear()
	player.play(1.0)
	player.apply_at(1.0)
	_check(spy.hits.size() == 1, "playing from exactly a cue fires it once")
	spy.hits.clear()
	player.play(1.5)
	player.apply_at(1.6)
	_check(spy.hits.is_empty(), "playing from past a cue skips it")

	# Stop rewinds, and a cue parked at the start must not sound on the rewind.
	track.set_key(0.0, null)
	spy.hits.clear()
	player.stop()
	_check(spy.hits.is_empty(), "stop rewinds without firing the cue at zero")

	# The mute/solo rules come free from get_active_tracks, but only if triggers
	# actually route through it.
	spy.hits.clear()
	track.enabled = false
	player.play(0.0)
	player.apply_at(1.5)
	_check(spy.hits.is_empty(), "a disabled trigger track fires nothing")
	track.enabled = true

	# Arity: the key's value is passed only where the method has room for it.
	# Calling a zero-argument method with one is a hard error, not a warning.
	var arg_track := timeline.get_or_create_track(root.get_path_to(spy), "cue_with")
	arg_track.mode = MotionTrack.Mode.TRIGGER
	arg_track.set_key(1.0, "payload")
	spy.hits.clear()
	player.play(0.0)
	player.apply_at(1.0)
	_check(spy.hits.has("payload"), "a one-argument method receives the key value")

	root.queue_free()


## The picker has to offer methods rather than properties in trigger mode, and
## a list dominated by `set_*`/`get_*` noise is not a picker anyone can use.
func _test_trigger_method_picker() -> void:
	var speaker := AudioStreamPlayer.new()
	var methods := AddTrackDialog.collect_triggerable_methods(speaker)

	_check(methods.size() > 0, "an AudioStreamPlayer offers triggerable methods")
	_check(methods[0] == "play", "'play' is the default offer for a sound cue")
	_check(methods.has("stop"), "'stop' is offered")
	for name in methods:
		_check(not name.begins_with("set_"), "no setters in the trigger list (%s)" % name)
		break
	_check(not methods.has("set_stream"), "setters are filtered out")
	_check(not methods.has("seek"), "methods needing a required argument are filtered out")
	speaker.free()
