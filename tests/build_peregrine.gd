extends SceneTree

## Regenerates the peregrine demo: scene, card data and timeline.
##
##   godot --headless --path . --script res://tests/build_peregrine.gd
##
## Same reasoning as `build_demo.gd`, more so: this scene carries 32 tracks and
## roughly 60 keys, and a `.tscn` holding that many hand-written sub-resources is
## a place where one typo looks exactly like a broken plugin. The generated files
## are committed; re-run this after changing the layout or the beats.
##
## This is a port of the Remotion composition at
## `motion/src/compositions/species-stat-card/` in the Nola On The Wing channel
## workspace. Layout numbers below are its Tailwind classes resolved to pixels at
## 1920x1080, and the timing comes from `peregrineHeroDefaults`.

const SCENE_PATH := "res://demo/peregrine/peregrine.tscn"
const TIMELINE_PATH := "res://demo/peregrine/peregrine_timeline.tres"
const DATA_PATH := "res://demo/peregrine/peregrine_card.tres"

const FONT_DIR := "res://demo/peregrine/assets/fonts"
const SHADER_DIR := "res://demo/peregrine/shaders"
const IMAGE := "res://demo/peregrine/assets/images/peregrine-falcon.jpg"

const DISPLAY := FONT_DIR + "/barlow-condensed-latin-800-normal.woff2"
const DISPLAY_BOLD := FONT_DIR + "/barlow-condensed-latin-700-normal.woff2"
const SERIF := FONT_DIR + "/cormorant-garamond-latin-500-italic.woff2"
const DATA := FONT_DIR + "/ibm-plex-mono-latin-500-normal.woff2"

const FRAME := Vector2(1920, 1080)
const FPS := 30

# -- layout, in pixels ---------------------------------------------------------
# Tailwind's default spacing scale is 4px per step, so `mb-10` is 40px and
# `-bottom-55` is -220px. Every constant below is one of those resolved.

const COLUMN_ORIGIN := Vector2(128, 152)
const COLUMN_WIDTH := 820.0
const BADGE_SIZE := Vector2(300, 46)
const TITLE_Y := 86.0          # badge height 46 + mb-10
const TITLE_RULE_H := 3.0
const TITLE_NAME_Y := 35.0     # rule 3 + mb-8
const TITLE_NAME_SIZE := 128
const TITLE_LINE_H := 101      # leading-[0.79]
const TITLE_SCI_SIZE := 48

const PANEL_ORIGIN := Vector2(1139, 154)   # right-[106px], 1920 - 106 - 675
const PANEL_SIZE := Vector2(675, 770)
const PANEL_PAD := Vector2(64, 58)
const CONTENT_WIDTH := 547.0               # 675 - 2*64
const RADAR_SIZE := Vector2(600, 600)
const RADAR_ORIGIN := Vector2(195, 390)    # -right-30 / -bottom-55, clipped

const STATS_Y := 134.0         # header block 86 + mb-12
const ROW_PITCH := 100.0       # row height 55 + gap-[45px]
const ROW_HEIGHT := 55.0
const BAR_Y := 46.0
const BAR_H := 9.0
const DIVIDER_Y := 544.0       # stats block 355 + mt-[55px]
const INDEX_Y := 573.0         # divider 1 + pt-7

const FOOTER_ORIGIN := Vector2(128, 1006)
const FOOTER_WIDTH := 1682.0   # to right-[110px]

# -- motion --------------------------------------------------------------------
# Every spring in the Remotion source is OVERDAMPED — damping ratio
# c / (2*sqrt(k*m)) is 1.40, 1.68, 1.82 and 1.47 for the badge, title, panel and
# stat rows respectively. None of them overshoot. `Expo Out` is the bezier with
# that shape: fast departure, long settle, no overshoot. Reaching for `Back Out`
# because "spring" sounds bouncy is the mistake the earlier port made.
const ENTRY_PRESET := "Expo Out"

const BADGE_DUR := 1.4         # spring durationInFrames 42 / 30
const TITLE_DUR := 2.0         # 60 / 30
const PANEL_DUR := 2.4         # 72 / 30
const ROW_DUR := 1.7333        # 52 / 30

const BADGE_SLIDE := -36.0
const TITLE_RISE := 52.0
const TITLE_RULE_W := 152.0
const PANEL_SLIDE := 760.0
const ROW_RISE := 30.0
const RADAR_FROM := -38.0
const RADAR_TO := 74.0
const RADAR_OPACITY := 0.85

var _data: PeregrineCardData


func _initialize() -> void:
	_data = _build_data()
	var err := ResourceSaver.save(_data, DATA_PATH)
	if err != OK:
		printerr("Failed to save the card data: %d" % err)
		quit(1)
		return
	_data = load(DATA_PATH)

	var root := _build_scene()
	var timeline := _build_timeline(root)

	err = ResourceSaver.save(timeline, TIMELINE_PATH)
	if err != OK:
		printerr("Failed to save the timeline: %d" % err)
		quit(1)
		return
	# Re-load so the scene references the saved resource by path rather than
	# embedding a second copy of it.
	(root.get_node("MotionPlayer") as MotionPlayer).timeline = load(TIMELINE_PATH)
	(root as PeregrineStatCard).card_data = _data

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

	print("Wrote %s, %s and %s" % [SCENE_PATH, TIMELINE_PATH, DATA_PATH])
	print("%d tracks (%d trigger), %d markers, %.2fs @ %d fps" % [
		timeline.get_valid_tracks().size(), _count_triggers(timeline),
		timeline.get_valid_markers().size(), timeline.duration, timeline.fps])
	root.free()
	quit(0)


func _count_triggers(timeline: MotionTimeline) -> int:
	var n := 0
	for track in timeline.get_valid_tracks():
		if track.is_trigger():
			n += 1
	return n


# -- data ----------------------------------------------------------------------

func _build_data() -> PeregrineCardData:
	var data := PeregrineCardData.new()
	data.image = load(IMAGE)
	var rows := [
		["Top diving speed", "389 km/h", 0.97],
		["Visual acuity", "8× human", 0.86],
		["Aerial agility", "94 / 100", 0.94],
		["Hunting efficiency", "47%", 0.72],
	]
	var stats: Array[PeregrineStatItem] = []
	for row in rows:
		var stat := PeregrineStatItem.new()
		stat.label = row[0]
		stat.value = row[1]
		stat.progress = row[2]
		stat.sfx = "digital-beeping-3.wav"
		stats.append(stat)
	data.stats = stats
	return data


# -- fonts ---------------------------------------------------------------------

## Godot has no letter-spacing on [Label]; tracking is a font-level concern here.
## [param tracking_em] is the CSS value, converted against the pixel size the
## same way `em` resolves in the browser.
static func _font(path: String, size_px: int, tracking_em: float = 0.0) -> FontVariation:
	var variation := FontVariation.new()
	variation.base_font = load(path)
	if not is_zero_approx(tracking_em):
		variation.set_spacing(TextServer.SPACING_GLYPH, roundi(tracking_em * size_px))
	return variation


static func _label(parent: Control, owner_node: Node, node_name: String, font: FontVariation,
		size_px: int, color: Color, pos: Vector2, width: float = 0.0,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.name = node_name
	label.position = pos
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size_px)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = align
	if width > 0.0:
		label.size = Vector2(width, size_px * 1.3)
	# Labels never animate their own rect here, so mouse handling is pure cost
	# and would swallow clicks meant for the node behind them.
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	label.owner = owner_node
	return label


static func _shader_rect(parent: Control, owner_node: Node, node_name: String, shader: String,
		pos: Vector2, rect_size: Vector2) -> ColorRect:
	var rect := ColorRect.new()
	rect.name = node_name
	rect.position = pos
	rect.size = rect_size
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = load("%s/%s.gdshader" % [SHADER_DIR, shader])
	rect.material = material
	parent.add_child(rect)
	rect.owner = owner_node
	return rect


# -- scene ---------------------------------------------------------------------

func _build_scene() -> PeregrineStatCard:
	var root := PeregrineStatCard.new()
	root.name = "PeregrineCard"
	root.size = FRAME

	_build_backdrop(root)
	_build_left_column(root)
	_build_panel(root)
	_build_footer(root)
	_build_audio(root)

	var player := MotionPlayer.new()
	player.name = "MotionPlayer"
	player.root_node = NodePath("..")
	player.autoplay = true
	# Off by default: nine cues turn every drag of the playhead into a burst of
	# overlapping one-shots. Flip it on to audition cue placement.
	player.fire_triggers_in_editor = false
	root.add_child(player)
	player.owner = root
	return root


func _build_backdrop(root: PeregrineStatCard) -> void:
	var backdrop := PeregrineBackdrop.new()
	backdrop.name = "Backdrop"
	backdrop.size = FRAME
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(backdrop)
	backdrop.owner = root

	var photo := TextureRect.new()
	photo.name = "Photo"
	photo.size = FRAME
	photo.texture = load(IMAGE)
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	# Ken Burns scales about the focal point, so the crop drifts toward the
	# subject rather than away from it. Centre pivot would push the falcon out.
	photo.pivot_offset = Vector2(FRAME.x * 0.52, FRAME.y * 0.43)
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grade := ShaderMaterial.new()
	grade.shader = load(SHADER_DIR + "/image_grade.gdshader")
	photo.material = grade
	backdrop.add_child(photo)
	photo.owner = root

	_shader_rect(backdrop, root, "Scrim", "background_overlay", Vector2.ZERO, FRAME)

	# The hairline at left-[92px], at the reference's `via-[var(--sky)]/16`. A
	# flat rect rather than a vertical gradient texture: the scrim is already
	# near-opaque at this x, so the gradient's faded ends are indistinguishable
	# from its middle. At 6% it was invisible outright.
	var guide := ColorRect.new()
	guide.name = "GuideLine"
	guide.position = Vector2(92, 0)
	guide.size = Vector2(1, FRAME.y)
	guide.color = Color(Color("87ceeb"), 0.16)
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(guide)
	guide.owner = root


func _build_left_column(root: PeregrineStatCard) -> void:
	var column := Control.new()
	column.name = "LeftColumn"
	column.position = COLUMN_ORIGIN
	column.size = Vector2(COLUMN_WIDTH, 600)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(column)
	column.owner = root

	var badge := PeregrineBadge.new()
	badge.name = "Badge"
	badge.size = BADGE_SIZE
	badge.modulate = Color(1, 1, 1, 0)
	column.add_child(badge)
	badge.owner = root
	_label(badge, root, "Text", _font(DATA, 18, 0.19), 18, Color("e9f7ff"),
		Vector2(52, (BADGE_SIZE.y - 24) * 0.5))

	var title := PeregrineHeroTitle.new()
	title.name = "HeroTitle"
	title.position = Vector2(0, TITLE_Y)
	title.size = Vector2(COLUMN_WIDTH, 400)
	title.modulate = Color(1, 1, 1, 0)
	title.line_width = 0.0
	column.add_child(title)
	title.owner = root

	var name_label := _label(title, root, "CommonName", _font(DISPLAY, TITLE_NAME_SIZE, -0.045),
		TITLE_NAME_SIZE, Color("f4f2ed"), Vector2(0, TITLE_NAME_Y), COLUMN_WIDTH)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	name_label.size = Vector2(COLUMN_WIDTH, TITLE_LINE_H * 2)
	# leading-[0.79] on a 128px face is a 101px line box, which Godot expresses
	# as a negative extra spacing rather than as a multiplier.
	name_label.add_theme_constant_override("line_spacing", TITLE_LINE_H - TITLE_NAME_SIZE)

	_label(title, root, "ScientificName", _font(SERIF, TITLE_SCI_SIZE, 0.02),
		TITLE_SCI_SIZE, Color("d8d9d7"),
		Vector2(0, TITLE_NAME_Y + TITLE_LINE_H * 2 + 32), COLUMN_WIDTH)


func _build_panel(root: PeregrineStatCard) -> void:
	var panel := PeregrineStatPanel.new()
	panel.name = "StatPanel"
	panel.position = PANEL_ORIGIN
	panel.size = PANEL_SIZE
	panel.modulate = Color(1, 1, 1, 0)
	# overflow-hidden. Without it the radar reticle, which is deliberately larger
	# than the card and hangs off two edges, draws over the whole frame.
	panel.clip_contents = true
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	panel.owner = root

	_shader_rect(panel, root, "Glass", "glassmorphism", Vector2.ZERO, PANEL_SIZE)

	var radar := PeregrineRadarReticle.new()
	radar.name = "RadarReticle"
	radar.position = RADAR_ORIGIN
	radar.size = RADAR_SIZE
	radar.rotation_angle = RADAR_FROM
	radar.modulate = Color(1, 1, 1, 0)
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(radar)
	radar.owner = root

	var content := Control.new()
	content.name = "Content"
	content.position = PANEL_PAD
	content.size = Vector2(CONTENT_WIDTH, PANEL_SIZE.y - PANEL_PAD.y * 2)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(content)
	content.owner = root

	_label(content, root, "Eyebrow", _font(DATA, 16, 0.18), 16,
		Color(Color("87ceeb"), 0.85), Vector2.ZERO)
	_label(content, root, "Heading", _font(DISPLAY_BOLD, 54, -0.02), 54,
		Color("f4f2ed"), Vector2(0, 32))

	# A Panel with a fully-rounded StyleBoxFlat rather than a scripted _draw:
	# the disc needs no animation, and a style box is directly editable in the
	# inspector, which is the whole premise of the demo.
	var monogram := Panel.new()
	monogram.name = "Monogram"
	monogram.position = Vector2(CONTENT_WIDTH - 58, 0)
	monogram.size = Vector2(58, 58)
	monogram.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var disc := StyleBoxFlat.new()
	disc.bg_color = Color(Color("ff6f43"), 0.10)
	disc.border_color = Color(Color("ff6f43"), 0.38)
	disc.set_border_width_all(1)
	disc.set_corner_radius_all(29)
	monogram.add_theme_stylebox_override("panel", disc)
	content.add_child(monogram)
	monogram.owner = root
	_label(monogram, root, "Text", _font(DATA, 17), 17, Color("ffd2c5"),
		Vector2(0, 19), 58, HORIZONTAL_ALIGNMENT_CENTER)

	var stats := Control.new()
	stats.name = "Stats"
	stats.position = Vector2(0, STATS_Y)
	stats.size = Vector2(CONTENT_WIDTH, ROW_PITCH * _data.stats.size())
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(stats)
	stats.owner = root

	for i in range(_data.stats.size()):
		_build_stat_row(root, stats, i)

	var divider := ColorRect.new()
	divider.name = "Divider"
	divider.position = Vector2(0, DIVIDER_Y)
	divider.size = Vector2(CONTENT_WIDTH, 1)
	divider.color = Color(1, 1, 1, 0.12)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(divider)
	divider.owner = root

	_label(content, root, "IndexLabel", _font(DATA, 14, 0.15), 14,
		Color("a7aaac"), Vector2(0, INDEX_Y))
	_label(content, root, "IndexCode", _font(DATA, 14, 0.08), 14,
		Color(Color("87ceeb"), 0.85), Vector2(0, INDEX_Y), CONTENT_WIDTH,
		HORIZONTAL_ALIGNMENT_RIGHT)


## Rows sit at fixed offsets inside a plain [Control], not in a [VBoxContainer].
## A container would rewrite `position` every layout pass and the reveal tracks
## would silently do nothing — see the note on [PeregrineStatPanel].
func _build_stat_row(root: PeregrineStatCard, host: Control, index: int) -> void:
	var stat := _data.stats[index]
	var row := PeregrineStatRow.new()
	row.name = "StatRow%d" % (index + 1)
	row.position = Vector2(0, index * ROW_PITCH)
	row.size = Vector2(CONTENT_WIDTH, ROW_HEIGHT)
	row.modulate = Color(1, 1, 1, 0)
	row.label_text = stat.label
	row.value_text = stat.value
	row.progress_fill = 0.0
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(row)
	row.owner = root

	_label(row, root, "Label", _font(DISPLAY_BOLD, 28, 0.055), 28,
		Color("e8e9e7"), Vector2.ZERO)
	_label(row, root, "Value", _font(DATA, 25, -0.035), 25,
		Color("bfeaff"), Vector2.ZERO, CONTENT_WIDTH, HORIZONTAL_ALIGNMENT_RIGHT)
	_shader_rect(row, root, "Bar", "progress_bar", Vector2(0, BAR_Y),
		Vector2(CONTENT_WIDTH, BAR_H))


func _build_footer(root: PeregrineStatCard) -> void:
	var footer := PeregrineFooterMeta.new()
	footer.name = "FooterMeta"
	footer.position = FOOTER_ORIGIN
	footer.size = Vector2(FOOTER_WIDTH, 22)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(footer)
	footer.owner = root

	var mono := _font(DATA, 14, 0.14)
	_label(footer, root, "Left", mono, 14, Color(Color("b7b9ba"), 0.7), Vector2.ZERO)
	_label(footer, root, "Right", mono, 14, Color(Color("b7b9ba"), 0.7), Vector2(320, 0))
	_label(footer, root, "Corner", mono, 14, Color(1, 1, 1, 0.45), Vector2.ZERO,
		FOOTER_WIDTH, HORIZONTAL_ALIGNMENT_RIGHT)


func _build_audio(root: PeregrineStatCard) -> void:
	var bus := Node.new()
	bus.name = "Audio"
	root.add_child(bus)
	bus.owner = root

	var names := ["Ambient", "Badge", "Title", "Panel", "Outro"]
	for i in range(_data.stats.size()):
		names.append("Stat%d" % (i + 1))
	for player_name in names:
		var player := AudioStreamPlayer.new()
		player.name = player_name
		bus.add_child(player)
		player.owner = root


# -- timeline ------------------------------------------------------------------

func _build_timeline(root: PeregrineStatCard) -> MotionTimeline:
	var timeline := MotionTimeline.new()
	timeline.timeline_name = "Peregrine Hero Stat Card"
	timeline.duration = _data.total_duration()
	timeline.fps = FPS
	timeline.loop_mode = MotionTimeline.LoopMode.NONE

	_build_backdrop_tracks(root, timeline)
	_build_badge_tracks(root, timeline)
	_build_title_tracks(root, timeline)
	_build_panel_tracks(root, timeline)
	_build_stat_tracks(root, timeline)
	_build_audio_tracks(root, timeline)
	_build_markers(timeline)
	return timeline


## Two keys with the [constant ENTRY_PRESET] bezier between them. The preset sets
## the departing handle on the first key and the arriving handle on the second,
## which is the pairing [MotionEasing.PRESETS] is authored for.
func _eased(track: MotionTrack, t0: float, v0: Variant, t1: float, v1: Variant) -> void:
	var handles := MotionEasing.preset(ENTRY_PRESET)
	var from := track.set_key(t0, v0, MotionKey.Interp.BEZIER)
	from.out_handle = handles[0]
	var to := track.set_key(t1, v1, MotionKey.Interp.LINEAR)
	to.in_handle = handles[1]


func _track(root: Node, timeline: MotionTimeline, node: Node, property: String) -> MotionTrack:
	return timeline.get_or_create_track(root.get_path_to(node), property)


## Ken Burns. Linear on purpose: Remotion drives both of these with a bare
## `interpolate()` over the full duration, not with a spring, and easing them
## would make the drift visibly accelerate against the reference.
func _build_backdrop_tracks(root: PeregrineStatCard, timeline: MotionTimeline) -> void:
	var photo := root.get_node("Backdrop/Photo")
	var end := timeline.duration

	var zoom := _track(root, timeline, photo, "scale")
	zoom.set_key(0.0, Vector2.ONE, MotionKey.Interp.LINEAR)
	zoom.set_key(end, Vector2(_data.zoom, _data.zoom), MotionKey.Interp.LINEAR)

	var drift := _track(root, timeline, photo, "position:x")
	drift.set_key(0.0, 0.0, MotionKey.Interp.LINEAR)
	drift.set_key(end, _data.drift_x, MotionKey.Interp.LINEAR)


func _build_badge_tracks(root: PeregrineStatCard, timeline: MotionTimeline) -> void:
	var badge := root.get_node("LeftColumn/Badge")
	var t0 := _data.badge_at
	var t1 := t0 + BADGE_DUR
	_eased(_track(root, timeline, badge, "modulate:a"), t0, 0.0, t1, 1.0)
	_eased(_track(root, timeline, badge, "position:x"), t0, BADGE_SLIDE, t1, 0.0)


func _build_title_tracks(root: PeregrineStatCard, timeline: MotionTimeline) -> void:
	var title := root.get_node("LeftColumn/HeroTitle")
	var t0 := _data.title_at
	var t1 := t0 + TITLE_DUR
	_eased(_track(root, timeline, title, "modulate:a"), t0, 0.0, t1, 1.0)
	_eased(_track(root, timeline, title, "position:y"), t0, TITLE_Y + TITLE_RISE, t1, TITLE_Y)
	_eased(_track(root, timeline, title, "line_width"), t0, 0.0, t1, TITLE_RULE_W)


func _build_panel_tracks(root: PeregrineStatCard, timeline: MotionTimeline) -> void:
	var panel := root.get_node("StatPanel")
	var radar := root.get_node("StatPanel/RadarReticle")
	var t0 := _data.panel_at
	var t1 := t0 + PANEL_DUR

	_eased(_track(root, timeline, panel, "modulate:a"), t0, 0.0, t1, 1.0)
	_eased(_track(root, timeline, panel, "position:x"),
		t0, PANEL_ORIGIN.x + PANEL_SLIDE, t1, PANEL_ORIGIN.x)

	# The reticle fades in with the panel at 85%, then sweeps for the whole nine
	# seconds — the only track here with no beat of its own, which is what makes
	# it read as ambient rather than as an event.
	_eased(_track(root, timeline, radar, "modulate:a"), t0, 0.0, t1, RADAR_OPACITY)
	var sweep := _track(root, timeline, radar, "rotation_angle")
	sweep.set_key(0.0, RADAR_FROM, MotionKey.Interp.LINEAR)
	sweep.set_key(timeline.duration, RADAR_TO, MotionKey.Interp.LINEAR)


## Three tracks per row, staggered with `time_offset` rather than four sets of
## shifted keys. Retiming the whole cascade is then one number per row, and the
## keys stay readable as "the reveal" rather than as absolute positions.
func _build_stat_tracks(root: PeregrineStatCard, timeline: MotionTimeline) -> void:
	var t0 := _data.stats_at
	var t1 := t0 + ROW_DUR
	for i in range(_data.stats.size()):
		var row := root.get_node("StatPanel/Content/Stats/StatRow%d" % (i + 1))
		var rest_y := i * ROW_PITCH
		var stagger := i * _data.stagger

		var fade := _track(root, timeline, row, "modulate:a")
		fade.time_offset = stagger
		_eased(fade, t0, 0.0, t1, 1.0)

		var rise := _track(root, timeline, row, "position:y")
		rise.time_offset = stagger
		_eased(rise, t0, rest_y + ROW_RISE, t1, rest_y)

		var fill := _track(root, timeline, row, "progress_fill")
		fill.time_offset = stagger
		_eased(fill, t0, 0.0, t1, _data.stats[i].progress)


## One trigger track per player. `play` takes an optional `from_position`, so the
## key's value is passed as that — the default 0.0 starts each cue at its head.
func _build_audio_tracks(root: PeregrineStatCard, timeline: MotionTimeline) -> void:
	var cues := {
		"Ambient": 0.0,
		"Badge": _data.badge_at,
		"Title": _data.title_at,
		"Panel": _data.panel_at,
		"Outro": timeline.duration - _data.outro_lead,
	}
	for i in range(_data.stats.size()):
		cues["Stat%d" % (i + 1)] = _data.stats_at + i * _data.stagger

	for player_name in cues:
		var player := root.get_node("Audio/%s" % player_name)
		var track := _track(root, timeline, player, "play")
		track.mode = MotionTrack.Mode.TRIGGER
		track.set_key(cues[player_name], 0.0, MotionKey.Interp.CONSTANT)


func _build_markers(timeline: MotionTimeline) -> void:
	var beats := [
		["Badge", _data.badge_at, Color("ff5f8f")],
		["Title", _data.title_at, Color("5fb2ff")],
		["Panel", _data.panel_at, Color("c58bff")],
		["Stats", _data.stats_at, Color("55d6a0")],
		["Outro", timeline.duration - _data.outro_lead, Color("ffd166")],
	]
	for beat in beats:
		var marker := MotionMarker.new()
		marker.name = beat[0]
		marker.time = beat[1]
		marker.color = beat[2]
		timeline.add_marker(marker)
