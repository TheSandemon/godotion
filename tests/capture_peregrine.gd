extends SceneTree

## Renders stills of the peregrine demo at chosen times.
##
##   godot --path . --script res://tests/capture_peregrine.gd -- 0.5 2.0 4.0 6.0 9.0
##
## Cannot run --headless: the dummy rasteriser produces no image. It opens a
## window, waits for the frame to actually draw, then grabs the viewport.
##
## Exists because layout is the one thing no assertion covers — `diagnose.gd`
## proves every track reaches its property, not that the result looks like the
## reference.

const SCENE := "res://demo/peregrine/peregrine.tscn"
const OUT_DIR := "res://demo/peregrine/out"

var _times: Array[float] = []
var _index := 0
var _card: Node
var _player: MotionPlayer
var _settle := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		_times.append(float(arg))
	if _times.is_empty():
		_times = [0.5, 2.0, 3.5, 5.0, 6.5, 9.0]

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_card = (load(SCENE) as PackedScene).instantiate()
	get_root().add_child(_card)
	_player = _card.get_node("MotionPlayer")
	# Autoplay would advance time under us between grabs.
	_player.autoplay = false
	_player.stop(false)


func _process(_delta: float) -> bool:
	if _index >= _times.size():
		return true
	# Two frames per grab: one to apply and lay out, one for the shader passes
	# to land. Grabbing on the apply frame catches the previous pose.
	if _settle == 0:
		_player.seek(_times[_index])
	_settle += 1
	if _settle < 3:
		return false

	var image := get_root().get_texture().get_image()
	var path := "%s/frame_%05.2fs.png" % [OUT_DIR, _times[_index]]
	image.save_png(ProjectSettings.globalize_path(path))
	print("wrote %s" % path)
	_index += 1
	_settle = 0
	return false
