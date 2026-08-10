extends SceneTree

## Explains why a timeline is not animating.
##
## Run against a scene containing a MotionPlayer:
##   godot --headless --path . --script res://tests/diagnose.gd -- res://your_scene.tscn
##
## With no argument it uses the project's main scene. Prints the real contents
## of every timeline it finds and names each reason a track would visibly do
## nothing, rather than leaving you to infer it from a still viewport.

var _problems := 0


func _initialize() -> void:
	var path := _target_scene()
	print("Godotion diagnostic")
	print("scene: %s" % path)
	print("")

	if not ResourceLoader.exists(path):
		print("!! No such scene. Pass one after `--`, e.g.")
		print("   ... --script res://tests/diagnose.gd -- res://demo/demo.tscn")
		quit(1)
		return

	var packed: PackedScene = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
	var root := packed.instantiate()
	get_root().add_child(root)

	var players: Array[MotionPlayer] = []
	_collect(root, players)
	if players.is_empty():
		print("!! No MotionPlayer in this scene. Nothing to animate.")
		quit(1)
		return

	for player in players:
		_report_player(player, root)

	print("")
	if _problems == 0:
		print("No problems found. Every track has keys that differ and a reachable node.")
		print("If it still looks static, the issue is in the editor session rather than")
		print("the data — say so and include this output.")
	else:
		print("%d problem%s found above." % [_problems, "" if _problems == 1 else "s"])
	quit(1 if _problems > 0 else 0)


func _target_scene() -> String:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		return args[0]
	return ProjectSettings.get_setting("application/run/main_scene", "")


func _collect(node: Node, out: Array[MotionPlayer]) -> void:
	if node is MotionPlayer:
		out.append(node)
	for child in node.get_children():
		_collect(child, out)


func _flag(text: String) -> void:
	_problems += 1
	print("   !! %s" % text)


func _report_player(player: MotionPlayer, scene_root: Node) -> void:
	print("MotionPlayer '%s'" % player.name)
	print("  autoplay=%s  speed=%.2f  apply_when_stopped=%s" % [
		str(player.autoplay), player.speed_scale, str(player.apply_when_stopped)])

	var timeline := player.timeline
	if timeline == null:
		_flag("No timeline assigned. Nothing can animate.")
		return

	var root := player.get_node_or_null(player.root_node) if not player.root_node.is_empty() else player
	print("  root_node='%s' -> %s" % [str(player.root_node), "(unresolved)" if root == null else root.name])
	if root == null:
		_flag("root_node does not resolve. Every track path is measured from it, so nothing is found.")
		return

	print("  duration=%.2fs  fps=%d  loop=%d" % [timeline.duration, timeline.fps, timeline.loop_mode])
	if timeline.loop_region_enabled:
		var r := timeline.get_play_range()
		print("  loop region ACTIVE: %.2f..%.2f (time outside this never plays)" % [r.x, r.y])

	var tracks := timeline.get_valid_tracks()
	print("  tracks: %d valid, %d active" % [tracks.size(), timeline.get_active_tracks().size()])
	if tracks.is_empty():
		_flag("Timeline has no tracks.")
		return
	if timeline.has_solo():
		print("  NOTE: a track is soloed, so non-soloed tracks are silent by design.")

	var active := timeline.get_active_tracks()
	for track in tracks:
		_report_track(track, root, active.has(track))
		_check_reachable(track, timeline)


## A key past the end of the play range is never crossed, so the property clamps
## to whatever came before and a cue simply never fires. Silent in both cases,
## and invisible in the dope sheet unless you notice the ruler ends first.
func _check_reachable(track: MotionTrack, timeline: MotionTimeline) -> void:
	var keys := track.get_valid_keys()
	if keys.is_empty():
		return
	var end := timeline.get_play_range().y
	var last: float = keys[keys.size() - 1].time + track.time_offset
	if last > end + 0.0001:
		var what := "cue" if track.is_trigger() else "key"
		_flag("Last %s is at %.2fs but the timeline ends at %.2fs, so it is never reached."
			% [what, last, end])


## A trigger track fires a method on each key. What can go wrong is different
## from a property track: the method may not exist, the cue may sit past the end
## of the timeline where the playhead never reaches it, or two cues may collide.
func _report_trigger(track: MotionTrack, node: Node, keys: Array[MotionKey]) -> void:
	if not node.has_method(track.property):
		_flag("'%s' has no method '%s' to call. The cue fires nothing." % [
			node.name, track.property])
		return
	if keys.is_empty():
		_flag("No keys. A trigger track with no keys never fires.")
		return

	var times := PackedStringArray()
	for key in keys:
		times.append("%.2fs" % (key.time + track.time_offset))
	print("     fires at %s" % "  ".join(times))
	if not is_zero_approx(track.time_offset):
		print("     time_offset=%+.2fs" % track.time_offset)

	# An AudioStreamPlayer with no stream is the silent-failure case: the track
	# is correct, the method exists, it is called on the beat, and nothing is
	# heard. Nothing else in the pipeline would ever mention it.
	var speaker := node as AudioStreamPlayer
	if speaker != null and speaker.stream == null:
		_flag("'%s' has no stream assigned, so play() makes no sound." % node.name)


func _report_track(track: MotionTrack, root: Node, is_active: bool) -> void:
	var keys := track.get_valid_keys()
	print("")
	print("  - '%s' . '%s'%s   keys=%d%s" % [
		String(track.node_path), track.property,
		"  [trigger]" if track.is_trigger() else "", keys.size(),
		"" if is_active else "   [INACTIVE]"])

	var node: Node = root if track.node_path.is_empty() else root.get_node_or_null(track.node_path)
	if node == null:
		_flag("Node '%s' not found under '%s'. Track writes nowhere." % [String(track.node_path), root.name])
		return
	if track.property.is_empty():
		_flag("Track has no property set.")
		return

	# Triggers are judged by different rules end to end: the property names a
	# method, one key is a complete cue rather than a static pose, and sampling
	# yields nothing by design. Running them through the property checks below
	# reports four healthy tracks as broken.
	if track.is_trigger():
		_report_trigger(track, node, keys)
		return

	if node.get_indexed(NodePath(track.property)) == null:
		_flag("'%s' has no property '%s'." % [node.name, track.property])
		return

	if not is_active:
		if track.locked:
			print("     locked (still plays; edits refused)")
		if not track.enabled:
			_flag("Track is disabled, so it is never written.")
	if not is_zero_approx(track.time_offset):
		print("     time_offset=%+.2fs" % track.time_offset)

	# The headline case: keys exist but nothing changes between them.
	if keys.is_empty():
		_flag("No keys. A track with no keys has no opinion and writes nothing.")
		return
	if keys.size() == 1:
		_flag("Only ONE key. A single key holds one value forever — that is a static "
			+ "pose, not an animation. Add a second key at a different time WITH A "
			+ "DIFFERENT VALUE.")
		return

	var values := PackedStringArray()
	for key in keys:
		values.append("%.2fs=%s" % [key.time, str(key.value)])
	print("     %s" % "  ".join(values))

	var all_same := true
	for i in range(1, keys.size()):
		if typeof(keys[i].value) != typeof(keys[0].value) or keys[i].value != keys[0].value:
			all_same = false
			break
	if all_same:
		_flag("Every key holds the SAME value (%s), so the property never changes. "
			% str(keys[0].value)
			+ "This is the usual cause: scrubbing re-applies the keyed pose, so if you "
			+ "scrub first and press Key second you record the value you already had. "
			+ "Move the object FIRST, then press Key.")
		return

	var constants := 0
	for i in range(keys.size() - 1):
		if keys[i].interp == MotionKey.Interp.CONSTANT:
			constants += 1
	if constants == keys.size() - 1:
		_flag("Every segment is CONSTANT interpolation, which holds and snaps by "
			+ "design — no in-between motion. Select the keys and pick Linear.")

	var conflict := MotionPlayer.describe_layout_conflict(node, track.property)
	if not conflict.is_empty():
		_flag(conflict)

	if not track.is_curve_editable():
		print("     (non-numeric values: interpolates, but cannot be graphed)")

	# Show what the track actually produces, which settles it either way.
	var span := keys[keys.size() - 1].time + track.time_offset
	var row := PackedStringArray()
	for i in range(9):
		var t: float = span * float(i) / 8.0
		row.append(str(track.sample(t)))
	print("     sampled: %s" % "  ".join(row))
