# Godotion

A motion-graphics timeline editor for Godot 4, built as an `EditorPlugin`.

Scene nodes become tracks. Each track drives one property of one node, keyed on
a drawn timeline that sits in the editor's bottom panel and borrows the editor's
own icons and theme so it reads as part of Godot rather than bolted onto it.

> **Status: v1.0.0.** Verified on **Godot 4.7-stable**: clean import, plugin
> loads, 195 headless assertions over the runtime core, and 30 assertions driven
> against a live editor covering keying, auto-key, the clipboard, tracks,
> markers and the curve editor.

## Why not AnimationPlayer?

Godot's `AnimationPlayer` is built for gameplay animation. Motion-graphics work
wants a different shape: per-clip time remapping, staggered offsets across many
nodes, and easing authored per segment. Godotion uses its own `MotionTimeline`
resource so those features have somewhere to live, and its own `MotionPlayer`
node to evaluate them — identically in the editor preview and at runtime.

## Install

1. Copy `addons/godotion/` into your project's `addons/` folder.
2. **Project → Project Settings → Plugins**, enable **Godotion**.
3. A **Godotion** tab appears in the bottom panel.

Or clone this repository and open it directly — it *is* a Godot project, with a
small demo scene under `demo/`.

## Usage

1. Add a **MotionPlayer** node to your scene.
2. In the inspector, create a new **MotionTimeline** resource on its `Timeline`
   property. Set `Root Node` to the node your animated nodes live under
   (defaults to the MotionPlayer's parent).
3. Select the MotionPlayer — the Godotion panel binds to it.
4. Press **Add Track**. The dialog shows your scene tree: pick the node to
   animate (Ctrl-click for several), then pick the property. Vector and color
   components are listed individually, so you can key `position:x` or
   `modulate:a` on their own.
5. Scrub the ruler, pose your nodes in the viewport, and press **Key** to insert
   keyframes at the playhead from the nodes' current values. Pressing **Key**
   again on an existing key re-records it, so you can fix a pose in place.

If nodes are already selected in the Scene dock when you press **Add Track**,
the dialog starts on them — but it never requires that.

### Auto-key

Select a key and move its node in the viewport: the key absorbs the new value
immediately. There is no armed Record button — selection *is* the arm.

Capture is measured against a baseline that is re-snapshotted after every
preview write, so scrubbing past a selected key never overwrites it. Only a
change you make yourself counts. Locked tracks never capture.

### Curve editing

Toggle **Curves** to swap the dope sheet for a value graph. Numeric tracks are
drawn as the curve the runtime will actually produce — the view samples the
track rather than re-deriving the maths, so the picture cannot drift from
playback.

Select a key set to `BEZIER` and its handles become draggable. Handles are
constrained to their own side of the key, since a handle that crosses over makes
the bezier X solve non-monotonic. The **Preset** dropdown applies CSS-style
easing curves (`Ease`, `Expo Out`, `Anticipate`, ...) to the selected keys.

Non-numeric tracks — vectors, colors, booleans — cannot be graphed. The curve
view says how many it hid rather than silently omitting them.

### Timeline controls

| Gesture | Action |
| --- | --- |
| Drag the ruler | Scrub the playhead |
| Drag a key | Move it in time (snaps to frames) |
| Hold <kbd>Ctrl</kbd> while dragging | Bypass frame snapping |
| Drag empty lane space | Box-select keys |
| <kbd>Shift</kbd> + click a key | Add to / remove from the selection |
| Click a track name | Select all of that track's keys |
| Drag a track name | Reorder the track |
| Right-click a track name | Track menu: offset, duplicate, clear, delete |
| Double-click a key | Cycle its interpolation mode |
| Drag a marker | Move it; double-click to rename |
| Drag a loop-region edge | Resize the play range |
| <kbd>Delete</kbd> | Delete selected keys |
| <kbd>&larr;</kbd> / <kbd>&rarr;</kbd> | Nudge selected keys one frame (<kbd>Shift</kbd> for ten) |
| Mouse wheel | Scroll tracks vertically |
| <kbd>Ctrl</kbd> + wheel | Zoom time |
| <kbd>Shift</kbd> + wheel | Pan time |
| Middle-drag | Pan both axes |

### Shortcuts

Active only while the panel has focus, so they never steal from the script
editor.

| Key | Action |
| --- | --- |
| <kbd>K</kbd> | Key at the playhead |
| <kbd>Space</kbd> | Play / pause preview |
| <kbd>Ctrl</kbd>+<kbd>C</kbd> / <kbd>X</kbd> / <kbd>V</kbd> | Copy / cut / paste keys |
| <kbd>Ctrl</kbd>+<kbd>D</kbd> | Duplicate selected keys |
| <kbd>Ctrl</kbd>+<kbd>A</kbd> | Select all keys |
| <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>A</kbd> | Invert selection |

Copy/paste keeps relative timing: the earliest copied key anchors to the
playhead and the rest keep their offsets from it.

### Track controls

Each gutter row carries three toggles: **enable** (mute), **S** (solo) and
**L** (lock).

- **Solo** beats enable. While any track is soloed, only soloed tracks are
  written — the standard mixer convention, and the editor preview and runtime
  resolve it through the same `get_active_tracks()` call so they cannot disagree.
- **Lock** still plays the track but refuses every edit: dragging, deleting,
  keying and auto-key capture.
- **Time offset** (right-click → Set Time Offset) shifts a track in time without
  moving its keys, which is what staggering a set of otherwise identical tracks
  needs.

### Markers and the loop region

Markers are named landmarks on the ruler. They carry no behaviour in the editor,
but game code can read them back:

```gdscript
var marker := timeline.get_marker_at(1.5)
if marker != null:
    print(marker.name)
```

The loop region restricts playback to a sub-range. It is honoured by
`wrap_time()` and `is_finished()`, so it applies at runtime too, not just in the
preview.

Every edit goes through `EditorUndoRedoManager`, so <kbd>Ctrl</kbd>+<kbd>Z</kbd>
works as expected.

### Track colours

Track kind is inferred from the property name and drives the accent colour of
the row marker, key diamonds and span bar. The node's own class icon — pulled
live from the editor theme — sits next to it.

| Kind | Colour | Matches |
| --- | --- | --- |
| Transform | blue | `position`, `offset`, `transform`, `skew` |
| Rotation | purple | `rotation`, `quaternion` |
| Scale | green | `scale` |
| Color | orange | `modulate`, `*color*` |
| Opacity | yellow | `modulate:a`, `*alpha`, `*opacity` |
| Custom | grey | everything else |

Override the inference per track by setting `kind_override` on the `MotionTrack`.

## Runtime API

```gdscript
var player: MotionPlayer = $MotionPlayer

player.play()             # from the current position
player.play(0.0)          # from a specific time
player.pause()
player.stop()             # stop and rewind
player.seek(1.5)          # move the playhead, keep the play state
player.apply_at(1.5)      # sample and write without touching playback state

player.started.connect(...)
player.finished.connect(...)
player.looped.connect(...)
player.time_changed.connect(func(t: float) -> void: print(t))
```

Interpolation modes per key: `CONSTANT`, `LINEAR`, `EASE_IN`, `EASE_OUT`,
`EASE_IN_OUT`, `BEZIER`. Bezier segments use the outgoing handle of the left key
and the incoming handle of the right one, solved for X by bisection so flat
handles behave.

Values interpolate by type — floats, ints, `Vector2/3/4`, `Color`, `Quaternion`
(slerp), `Transform2D/3D`. Anything else snaps at the segment midpoint.

## Layout

```
addons/godotion/
  plugin.cfg
  plugin.gd              EditorPlugin: bottom panel, selection routing
  core/                  runtime — no editor dependencies
    motion_key.gd        one keyframe
    motion_track.gd      one property of one node; sampling + interpolation
    motion_timeline.gd   tracks + duration/fps/loop; the saved resource
    motion_player.gd     Node that evaluates a timeline into the scene
    motion_easing.gd     easing curves and the bezier solver
    motion_marker.gd     a named point on the timeline
  editor/                editor-only — never loaded at runtime
    timeline_panel.gd    toolbar, dialogs, all undoable mutations
    timeline_canvas.gd   the dope sheet and its input handling
    curve_canvas.gd      the value graph and bezier handle editing
    timeline_view_state.gd  zoom/pan/playhead/selection, shared by both views
    add_track_dialog.gd  node + property picker
    key_clipboard.gd     copy/paste buffer
    godotion_theme.gd    editor theme bridge + track accent palette
  icons/
demo/                    scratch scene for exercising the plugin
```

`core/` never references `EditorInterface`, so exported builds carry only the
runtime. `editor/godotion_theme.gd` deliberately has no `class_name` to keep it
out of the global class table at runtime.

## Version support

Developed and verified against **Godot 4.7-stable**. Written against the Godot 4
plugin API, which has been stable across the 4.x series, so earlier 4.x should
work — `config/features` declares `4.4` — but only 4.7 is tested.

## Tests

The runtime core has a headless suite covering easing curves and presets, the
bezier solver, track sampling and sorting, key removal, per-type interpolation,
kind inference, track offsets, solo/enable precedence, markers, the loop region,
track reordering, loop/ping-pong time wrapping, and the player writing into a
live scene tree.

```bash
godot --headless --path . --script res://tests/test_core.gd
```

Exits non-zero if any assertion fails, so it drops straight into CI.

The editor layer needs a real editor. It is verified with a throwaway
`EditorPlugin` that boots `--headless --editor`, opens the demo scene, drives the
panel's own handlers and asserts on the result — see `STATE.md` for the
technique. That is how auto-key, the clipboard, solo/lock, markers and the curve
handles were checked.

## Contributing

Issues and PRs welcome. Keep `core/` free of editor dependencies, route every
user-facing edit through `EditorUndoRedoManager`, and make sure `test_core.gd`
still passes.

## License

MIT — see [LICENSE](LICENSE).
