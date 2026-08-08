@tool
@icon("res://addons/godotion/icons/motion_player.svg")
class_name MotionPlayer
extends Node

## Runtime evaluator for a [MotionTimeline].
##
## Add one to your scene, assign a timeline, and every frame it resolves each
## track's node path relative to [member root_node] and writes the sampled
## value. Node resolution is cached; call [method invalidate_cache] if you
## reparent or rename animated nodes at runtime.

signal started()
signal finished()
signal looped()
## Emitted whenever the playhead moves, including editor scrubbing.
signal time_changed(time: float)

@export var timeline: MotionTimeline:
	set(v):
		if timeline == v:
			return
		timeline = v
		invalidate_cache()
		_time = 0.0
		update_configuration_warnings()

## Nodes in the timeline are resolved relative to this node. Defaults to the
## MotionPlayer's own parent, matching how AnimationPlayer behaves in practice.
@export var root_node: NodePath = NodePath(".."):
	set(v):
		root_node = v
		invalidate_cache()

## Play as soon as the node enters the tree (not in the editor).
@export var autoplay: bool = false

@export_range(0.0, 8.0, 0.01, "or_greater") var speed_scale: float = 1.0

## Apply values while stopped too. Useful for scrub-driven scenes.
@export var apply_when_stopped: bool = true

var _time: float = 0.0
var _playing: bool = false
var _node_cache: Dictionary = {}
var _warned_paths: Dictionary = {}
## Properties already probed for existence, successes included, so a healthy
## track costs no extra lookup after the first frame.
var _probed_paths: Dictionary = {}
## Tracks already checked for a layout conflict, so the warning fires once.
var _checked_tracks: Dictionary = {}


func _ready() -> void:
	if Engine.is_editor_hint():
		set_process(false)
		return
	if autoplay and timeline != null:
		play()
	set_process(_playing)


func _process(delta: float) -> void:
	if not _playing or timeline == null:
		return
	_time += delta * speed_scale

	if timeline.is_finished(_time):
		# The end of the *play range*, which is the loop region when one is set —
		# parking on `duration` left the playhead outside the range it just played.
		_time = timeline.get_play_range().y
		apply_at(_time)
		stop(false)
		time_changed.emit(_time)
		finished.emit()
		return

	# Wrapping is done here, not only inside apply_at: leaving _time to grow
	# without bound made get_time() meaningless on a looping timeline and let
	# `looped` fire only on the first crossing, never once per cycle.
	var cycle := timeline.get_cycle(_time)
	_time = timeline.wrap_time(_time)
	apply_at(_time)
	time_changed.emit(_time)
	if cycle > 0:
		looped.emit()


## Current playhead position in seconds.
func get_time() -> float:
	return _time


func is_playing() -> bool:
	return _playing


func play(from: float = -1.0) -> void:
	if timeline == null:
		push_warning("MotionPlayer '%s' has no timeline assigned." % name)
		return
	# Clamped into the play range so a loop region cannot start out of bounds,
	# which would otherwise register as a completed cycle on the first frame.
	var range_ := timeline.get_play_range()
	_time = clampf(from if from >= 0.0 else _time, range_.x, range_.y)
	_playing = true
	set_process(true)
	started.emit()


func pause() -> void:
	_playing = false
	set_process(false)


## Stops playback. [param reset] rewinds to the start of the play range — the
## loop region's start when one is active, not necessarily zero.
func stop(reset: bool = true) -> void:
	_playing = false
	set_process(false)
	if reset:
		_time = timeline.get_play_range().x if timeline != null else 0.0
		if apply_when_stopped:
			apply_at(_time)


## Moves the playhead without changing the play state. Clamped to the play
## range, so seeking on a region-limited timeline cannot land outside it.
func seek(time: float, apply: bool = true) -> void:
	if timeline == null:
		return
	var range_ := timeline.get_play_range()
	_time = clampf(time, range_.x, range_.y)
	if apply and (apply_when_stopped or _playing):
		apply_at(_time)
	time_changed.emit(_time)


## Writes every enabled track's sampled value into the scene.
func apply_at(time: float) -> void:
	if timeline == null:
		return
	var root := _resolve_root()
	if root == null:
		return
	var local_time := timeline.wrap_time(time)
	# get_active_tracks resolves solo-over-enable, so the editor preview and the
	# runtime cannot disagree about which tracks are live.
	for track in timeline.get_active_tracks():
		var value: Variant = track.sample(local_time)
		if value == null:
			continue
		var node := _resolve_node(root, track.node_path)
		if node == null:
			continue
		_apply_value(node, track, value)


func _apply_value(node: Node, track: MotionTrack, value: Variant) -> void:
	# set_indexed handles both plain properties and sub-paths like "position:x".
	# It fails silently on unknown paths, so we probe once and warn.
	#
	# "Once" means once: the cache used to record only failures, so a healthy
	# track re-ran get_indexed every frame forever. The path is cached on the
	# track for the same reason — building it here allocated per track per frame.
	var path := track.get_property_path()
	if not _probed_paths.has(track.property):
		_probed_paths[track.property] = true
		if node.get_indexed(path) == null:
			_warned_paths[track.property] = true
			push_warning("Godotion: node '%s' has no property '%s'." % [node.name, track.property])
	if _warned_paths.has(track.property):
		return
	if not _checked_tracks.has(track):
		_checked_tracks[track] = true
		var conflict := describe_layout_conflict(node, track.property)
		if not conflict.is_empty():
			push_warning("Godotion: %s" % conflict)
	node.set_indexed(path, value)


## Properties a [Container] overwrites on its children every layout pass.
const CONTAINER_MANAGED := ["position", "size", "offset_left", "offset_top",
	"offset_right", "offset_bottom", "global_position"]


## Explains why a track will visibly do nothing, or returns an empty string when
## there is no conflict.
##
## The case that matters: a [Control] parented to a [Container] has its position
## and size rewritten by the parent on every sort. Writing them from a track is
## not an error — the value lands and is then immediately overwritten — so it
## looks exactly like "the keyframes do nothing" with no message anywhere.
static func describe_layout_conflict(node: Node, property: String) -> String:
	var control := node as Control
	if control == null:
		return ""
	var base := property.get_slice(":", 0)
	if not CONTAINER_MANAGED.has(base):
		return ""
	var parent := control.get_parent() as Container
	if parent == null:
		return ""
	return ("'%s' is a Control inside %s '%s', which overwrites '%s' every layout pass. "
		+ "The track is being applied but the container immediately undoes it. "
		+ "Animate a wrapper node, or use scale/rotation/modulate instead.") % [
			control.name, parent.get_class(), parent.name, base]


func _resolve_root() -> Node:
	if root_node.is_empty():
		return self
	var node := get_node_or_null(root_node)
	if node == null and not _warned_paths.has("__root__"):
		_warned_paths["__root__"] = true
		push_warning("Godotion: MotionPlayer '%s' cannot resolve root_node '%s'." % [name, root_node])
	return node


func _resolve_node(root: Node, path: NodePath) -> Node:
	if _node_cache.has(path):
		var cached: Node = _node_cache[path]
		if is_instance_valid(cached):
			return cached
		_node_cache.erase(path)
	var node: Node = root if path.is_empty() else root.get_node_or_null(path)
	if node == null:
		if not _warned_paths.has(path):
			_warned_paths[path] = true
			push_warning("Godotion: cannot resolve animated node '%s' under '%s'." % [path, root.name])
		return null
	_node_cache[path] = node
	return node


## Drops cached node lookups. Call after reparenting animated nodes.
func invalidate_cache() -> void:
	_node_cache.clear()
	_warned_paths.clear()
	_probed_paths.clear()
	_checked_tracks.clear()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if timeline == null:
		warnings.append("Assign a MotionTimeline resource to animate anything.")
	elif timeline.get_valid_tracks().is_empty():
		warnings.append("The assigned MotionTimeline has no tracks yet.")
	if root_node.is_empty():
		warnings.append("root_node is empty; animated node paths will resolve against the MotionPlayer itself.")
	elif get_node_or_null(root_node) == null:
		warnings.append("root_node '%s' does not resolve to a node." % root_node)
	return warnings
