extends SceneTree

## Regenerates the demo scene and its timeline.
##
##   godot --headless --path . --script res://tests/build_demo.gd
##
## The demo is authored here rather than by hand because a .tscn carrying a
## multi-track timeline is a lot of hand-written sub-resources, and one typo in
## it looks exactly like a broken plugin. Re-run this after changing the demo;
## the generated files are committed.

const SCENE_PATH := "res://demo/demo.tscn"
const TIMELINE_PATH := "res://demo/demo_timeline.tres"


func _initialize() -> void:
	var root := _build_scene()
	var timeline := _build_timeline(root)

	var err := ResourceSaver.save(timeline, TIMELINE_PATH)
	if err != OK:
		printerr("Failed to save the timeline: %d" % err)
		quit(1)
		return
	# Re-load so the scene references the saved resource by path rather than
	# embedding a second copy of it.
	(root.get_node("MotionPlayer") as MotionPlayer).timeline = load(TIMELINE_PATH)

	var packed := PackedScene.new()
	err = packed.pack(root)
	if err != OK:
		printerr("Failed to pack the scene: %d" % err)
		quit(1)
		return
	err = ResourceSaver.save(packed, SCENE_PATH)
	if err != OK:
		printerr("Failed to save the scene: %d" % err)
		quit(1)
		return

	print("Wrote %s and %s" % [SCENE_PATH, TIMELINE_PATH])
	print("%d tracks, %d markers, %.1fs" % [
		timeline.get_valid_tracks().size(), timeline.get_valid_markers().size(), timeline.duration])
	root.free()
	quit(0)


## Three cards and a title, parented to a plain Node2D — deliberately not a
## Container, which would overwrite the positions being animated.
func _build_scene() -> Node2D:
	var root := Node2D.new()
	root.name = "Demo"

	var background := ColorRect.new()
	background.name = "Background"
	background.offset_right = 1152.0
	background.offset_bottom = 648.0
	background.color = Color("14181f")
	root.add_child(background)
	background.owner = root

	var title := Label.new()
	title.name = "Title"
	title.text = "Godotion"
	title.offset_left = 80.0
	title.offset_top = 96.0
	title.offset_right = 600.0
	title.offset_bottom = 150.0
	title.modulate = Color(1, 1, 1, 0)
	root.add_child(title)
	title.owner = root

	var colors := [Color("5fb2ff"), Color("c58bff"), Color("55d6a0")]
	for i in range(3):
		var card := ColorRect.new()
		card.name = "Card%d" % (i + 1)
		card.offset_left = 80.0 + i * 200.0
		card.offset_top = 260.0
		card.offset_right = card.offset_left + 160.0
		card.offset_bottom = 420.0
		card.pivot_offset = Vector2(80, 80)
		card.color = colors[i]
		card.scale = Vector2(0.6, 0.6)
		card.modulate = Color(1, 1, 1, 0)
		root.add_child(card)
		card.owner = root

	var player := MotionPlayer.new()
	player.name = "MotionPlayer"
	player.root_node = NodePath("..")
	player.autoplay = true
	root.add_child(player)
	player.owner = root
	return root


## A staggered card entrance: each card fades and scales up a beat after the
## last, using `time_offset` rather than three sets of shifted keys — which is
## the feature the demo exists to show.
func _build_timeline(root: Node2D) -> MotionTimeline:
	var timeline := MotionTimeline.new()
	timeline.timeline_name = "Card Entrance"
	timeline.duration = 4.0
	timeline.fps = 60
	timeline.loop_mode = MotionTimeline.LoopMode.PING_PONG

	for i in range(3):
		var card := root.get_node("Card%d" % (i + 1))
		var path := root.get_path_to(card)
		var stagger := i * 0.35

		var fade := timeline.get_or_create_track(path, "modulate:a")
		fade.time_offset = stagger
		fade.set_key(0.0, 0.0, MotionKey.Interp.LINEAR)
		fade.set_key(0.8, 1.0, MotionKey.Interp.LINEAR)

		# Bezier on the scale, so the curve view has something shaped to show
		# and the Preset dropdown has something to have been applied to.
		var pop := timeline.get_or_create_track(path, "scale")
		pop.time_offset = stagger
		var handles := MotionEasing.preset("Back Out")
		var from := pop.set_key(0.0, Vector2(0.6, 0.6), MotionKey.Interp.BEZIER)
		from.out_handle = handles[0]
		var to := pop.set_key(0.9, Vector2(1.0, 1.0), MotionKey.Interp.LINEAR)
		to.in_handle = handles[1]

		# position:y rather than offset_top: offsets move one edge and stretch
		# the rect, and a single float track is also what the curve view can
		# graph — next to modulate:a it is the case the Norm toggle exists for.
		var rise := timeline.get_or_create_track(path, "position:y")
		rise.time_offset = stagger
		rise.set_key(0.0, 300.0, MotionKey.Interp.EASE_OUT)
		rise.set_key(0.9, 260.0, MotionKey.Interp.LINEAR)

	var title_path := root.get_path_to(root.get_node("Title"))
	var title_fade := timeline.get_or_create_track(title_path, "modulate:a")
	title_fade.set_key(1.4, 0.0, MotionKey.Interp.EASE_IN_OUT)
	title_fade.set_key(2.2, 1.0, MotionKey.Interp.LINEAR)

	var cards_in := MotionMarker.new()
	cards_in.name = "Cards In"
	cards_in.time = 0.0
	timeline.add_marker(cards_in)

	var title_in := MotionMarker.new()
	title_in.name = "Title In"
	title_in.time = 1.4
	title_in.color = Color("5fb2ff")
	timeline.add_marker(title_in)

	var settled := MotionMarker.new()
	settled.name = "Settled"
	settled.time = 2.2
	settled.color = Color("55d6a0")
	timeline.add_marker(settled)
	return timeline
