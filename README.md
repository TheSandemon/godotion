# Godotion

A motion-graphics timeline editor for Godot 4, built as an `EditorPlugin`.

Scene nodes become tracks. Each track drives one property of one node, keyed on
a drawn timeline that sits in the editor's bottom panel and borrows the editor's
own icons and theme so it reads as part of Godot rather than bolted onto it.

> **Status: v1.2.1.** Verified on **Godot 4.7-stable**: clean import, plugin
> loads, **333 headless assertions** over the runtime core, and **67 assertions
> driven against a live editor** covering keying, re-keying, auto-key arming,
> the clipboard, track reordering, locking, markers, the loop region, the curve
> editor and trigger tracks. Both suites run in CI on every push.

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

Or clone this repository and open it directly — it *is* a Godot project. The
demo scene under `demo/` is a staggered three-card entrance: fade, scale with a
`Back Out` overshoot, and a rise, each card offset a beat behind the last using
per-track `time_offset` rather than three sets of shifted keys. Its timeline is
a plain `.tres` at `demo/demo_timeline.tres`, so it doubles as a worked example
of the saved format. Run `tests/build_demo.gd` to regenerate both files.

There is a second, much larger demo under `demo/peregrine/` — a full 1920x1080
motion graphic ported from a Remotion composition, with 32 tracks and 9 sound
cues on one timeline. See [`demo/peregrine/README.md`](demo/peregrine/README.md).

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
change you make yourself counts. Locked tracks never capture. A selected key
only absorbs edits while it sits *at* the playhead — the toolbar's `● REC`
marker tells you when that is true.

> **Previewing writes to your scene.** Scrubbing and playback pose the animated
> nodes, and Stop rewinds to the start and poses them there rather than
> restoring what they looked like before you pressed Play. That is deliberate:
> with always-on auto-key, restoring would undo edits auto-key had just
> captured. Treat the scene's saved pose as "wherever the playhead last was".

### Curve editing

Toggle **Curves** to swap the dope sheet for a value graph. Numeric tracks are
drawn as the curve the runtime will actually produce — the view samples the
track rather than re-deriving the maths, so the picture cannot drift from
playback.

Drag a key to move it: horizontally in time, vertically to change its value.
Hold <kbd>Shift</kbd> to pin the value and move in time only. The graph's
vertical axis is held still for the duration of a drag, so the key does not
chase the cursor as the range it is scaled to changes underneath it.

Select a key set to `BEZIER` and its handles become draggable. Handles are
constrained to their own side of the key, since a handle that crosses over makes
the bezier X solve non-monotonic. The **Preset** dropdown applies CSS-style
easing curves (`Ease`, `Expo Out`, `Anticipate`, ...) to the selected keys.

**Norm** scales every curve to its own value range instead of one shared axis.
Without it a `modulate:a` track (0–1) is a flat line next to a `position:y`
track (260–300); with it both are readable, and each track's real span is
printed beside its name in the gutter.

Non-numeric tracks — vectors, colors, booleans — cannot be graphed. The curve
view says how many it hid rather than silently omitting them. The **Filter**
box applies to both views, so switching between them never changes what you are
looking at.

### Timeline controls

| Gesture | Action |
| --- | --- |
| Drag the ruler | Scrub the playhead |
| Drag a key | Move it in time (snaps to frames); in the curve view, vertically to change its value |
| <kbd>Shift</kbd> while dragging in the curve view | Pin the value, move in time only |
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

Both views also carry ordinary scrollbars, which double as an indication of how
much timeline is off-screen.

### Shortcuts

Active only while the panel has focus, so they never steal from the script
editor. The panel takes focus when it opens, and text fields inside it keep
their own <kbd>Ctrl</kbd>+<kbd>A</kbd> and <kbd>Ctrl</kbd>+<kbd>C</kbd>.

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
| Trigger | pink | any track in `TRIGGER` mode |

Override the inference per track by setting `kind_override` on the `MotionTrack`.
`Trigger` is the exception — it follows the track's `mode`, not its name.

### Trigger tracks

A property track answers "what value now?". Some things have no value — a sound
cue, a particle burst, a screen shake. They happen *once*, when the playhead
crosses them.

Set a track's **Track type** to **Trigger** in the Add Track dialog. `Property`
then names a **method** rather than a property, and the picker lists the node's
callable methods instead (`play` first, since a sound cue is what this is
overwhelmingly for). Each key is a cue: as the playhead crosses it, the method
is called and `MotionPlayer.trigger_fired` is emitted.

```gdscript
var track := timeline.get_or_create_track(^"Audio/Whoosh", "play")
track.mode = MotionTrack.Mode.TRIGGER
track.set_key(2.6, 0.0)     # AudioStreamPlayer.play(from_position)
```

The key's value is passed as the method's first argument where it has one, and
dropped where it does not — calling a zero-argument method with an argument is a
hard error in GDScript, so the arity is probed once per track rather than
discovered by crashing.

Cues fire **once**, on the crossing:

- Holding still does not re-fire the cue under the playhead.
- **Seeking does not fire anything.** A jump is not a traversal; replaying every
  cue you scrubbed past is what makes a timeline with sound on it unusable.
- Under `LOOP`, wrapping flushes the rest of the cycle and then opens the next.
  `PING_PONG` reverses rather than wraps, so backwards movement there is silent.
- Pressing **Play** in the panel sounds cues for the duration of the preview.
  Scrubbing does not — set `MotionPlayer.fire_triggers_in_editor` to fire while
  dragging the playhead too, at the cost of a burst of one-shots per drag.

Because the Key button acts on the selection and a selection is made of keys, an
empty trigger track cannot be reached that way. Right-click the row and choose
**Add Cue at Playhead** for the first one.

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

`looped` fires once per cycle — for `PING_PONG`, once per full there-and-back —
and `get_time()` always returns a position inside the timeline, never an
ever-growing total. With a loop region active, `seek()`, `stop()` and the end of
playback all resolve against the region rather than the full duration.

Interpolation modes per key: `CONSTANT`, `LINEAR`, `EASE_IN`, `EASE_OUT`,
`EASE_IN_OUT`, `BEZIER`. The three eases are cubic curves and are labelled
**Cubic In / Out / In-Out** in the UI, so they do not read as synonyms of the
bezier presets named after the CSS timing functions — those are a different
thing, applied through the **Preset** dropdown. Bezier segments use the outgoing
handle of the left key and the incoming handle of the right one, solved for X by
bisection so flat handles behave.

Values interpolate by type — floats, ints, `Vector2/3/4`, `Vector2i/3i/4i`
(rounded), `Rect2`, `Color`, `Quaternion` (slerp), `Basis` (slerp),
`Transform2D/3D`. Anything else snaps at the segment midpoint.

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
addons/godotion_probe/   dev-only editor test harness — not part of the plugin
demo/
  demo.tscn              staggered card entrance, generated by tests/build_demo.gd
  demo_timeline.tres     the same timeline as a standalone resource
tests/
  test_core.gd           headless runtime suite
  build_demo.gd          regenerates the demo scene and timeline
  diagnose.gd            explains why a given scene is not animating
```

Do not copy `addons/godotion_probe/` into your own project — it exists to drive
this plugin's editor layer in CI, and is inert without its command-line flag.

`core/` never references `EditorInterface`, so exported builds carry only the
runtime. `editor/godotion_theme.gd` deliberately has no `class_name` to keep it
out of the global class table at runtime.

## Version support

Developed, tested and verified against **Godot 4.7-stable**, which is also what
`project.godot` declares under `config/features`. It is written against the
Godot 4 plugin API, which has been stable across the 4.x series, so earlier 4.x
releases are likely to work — but that is an expectation, not a claim: no other
version is tested, and none is supported.

## Tests

The runtime core has a headless suite covering easing curves and presets, the
bezier solver, track sampling and sorting, key removal, per-type interpolation,
kind inference, track offsets, solo/enable precedence, markers, the loop region,
track reordering, loop/ping-pong time wrapping, and the player writing into a
live scene tree.

```bash
godot --headless --path . --import && godot --headless --path . --script res://tests/test_core.gd
```

The editor layer needs a real editor: `EditorUndoRedoManager`, the inspector and
built-in `res://scene.tscn::Id` sub-resource paths have no headless `SceneTree`
equivalent, and every serious defect in this plugin's history lived there. So it
is driven by a probe `EditorPlugin` that boots the editor headless, opens the
demo, and calls the panel's own handlers exactly as a click would:

```bash
godot --headless --editor --path . -- --godotion-probe
```

That covers keying, re-keying, auto-key arming (including that scrubbing does
*not* corrupt a selected key), the clipboard, reordering under an active filter,
lock and solo, markers, the loop region, curve-handle and value dragging, and
trigger tracks. The probe is inert without the flag, so having it enabled costs
a normal editor session nothing.

Both suites exit non-zero on failure and run on every push — see
`.github/workflows/tests.yml`. `tests/diagnose.gd` runs there too, against both
demos, so a demo that has quietly stopped animating fails the build:

```bash
godot --headless --path . --script res://tests/diagnose.gd -- res://your_scene.tscn
```

Run it against your own scene to get the real contents of every timeline plus a
named reason for each track that would visibly do nothing.

## Contributing

Issues and PRs welcome. Keep `core/` free of editor dependencies, route every
user-facing edit through `EditorUndoRedoManager`, and make sure `test_core.gd`
still passes.

## License

MIT — see [LICENSE](LICENSE).
