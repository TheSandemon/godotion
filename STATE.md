# Project State

Canonical handoff file. Append a dated entry when concluding a work session.

## Invariants

- `addons/godotion/core/` must never reference `EditorInterface`, `EditorPlugin`
  or anything else editor-only. It ships in exported games.
- `addons/godotion/editor/godotion_theme.gd` intentionally has **no**
  `class_name` — it touches `EditorInterface` and must stay out of the global
  class table. Editor scripts `preload()` it instead.
- The canvas (`timeline_canvas.gd`) never performs undoable mutations. It moves
  keys live during a drag for feedback, then emits `keys_dragged` so
  `timeline_panel.gd` can register a single symmetrical undo step
  (`commit_action(false)` — the do side is already applied).
- `MotionTrack.get_kind()` returns `int`, not the `Kind` enum: GDScript rejects
  casting a stored integer back into an enum type.
- `MotionTrack.keys` must stay sorted by time. Use `add_key` / `set_key` /
  `sort_keys` rather than mutating the array directly.

## Environment

- Godot **4.7-stable** (`5b4e0cb0f`) lives at `Godot_v4.7-stable_win64.exe` in
  this folder, and also at `C:\Users\Sand\Desktop\Coding\Godot\`. Use the
  `_console.exe` variant for headless runs — the plain exe detaches stdout.
- The binaries are gitignored (`Godot_v*.exe`).
- Verify with:
  `.\Godot_v4.7-stable_win64_console.exe --headless --path . --import`
  then `... --script res://tests/test_core.gd` (exits non-zero on failure).

## 2026-08-07 — v0.1.0 scaffold

Built the full plugin from empty: data model, runtime player, easing, bottom
panel, drawn timeline canvas, theme bridge, demo project, docs, MIT license.
Repo created on GitHub under `TheSandemon/godotion` (public).

**Verified on 4.7-stable**: clean `--import`, editor boots with the plugin
loaded and the panel constructed (`--editor --quit`), and `test_core.gd` passes
61/61.

A review pass before running caught: an invalid `as Kind` enum cast, an
`Array.filter` result assigned to a typed `Array[Dictionary]`, misuse of
`command_or_control_autoremap` instead of `is_command_or_control_pressed()`,
and `TYPE_RECT2` offered as keyable with no interpolation path. The 4.7 parser
then caught two more: `_canvas` was typed `Control`, so `:=` could not infer
types off dynamic member access. Fixed by typing it as the preloaded
`TimelineCanvas` script — worth remembering, since the same trap applies to any
`preload`ed script without a `class_name`.

## 2026-08-07 — keyframe gestures fixed

First real-editor drive of the UI (the previous session's open item). Built a
throwaway `addons/probe_driver` EditorPlugin that boots `--headless --editor`,
opens the demo scene, selects the player and calls the panel's own handlers,
then deleted it. That technique is worth repeating: it exercises the real
`EditorUndoRedoManager` and real built-in sub-resource paths, which no headless
`SceneTree` script can reach.

**Verified working**: Add Track, Key insertion, sampling, `apply_at`, undo
history binding (the timeline lands in the *scene's* history, id 1, not the
global one, so Ctrl+Z and the scene dirty flag both behave), and `.tres` /
sub-resource round-trips (`@export_storage var value: Variant` does persist).

**Two bugs found and fixed:**

1. `MotionTrack.remove_key` dropped the key from `keys` but never rebuilt
   `_valid_keys`, so the removed key kept drawing and kept being sampled until
   some unrelated mutation happened to call `sort_keys`. This broke both the
   Delete button *and* the undo side of "Insert Keys" — the two gestures that
   most read as "keyframes don't work". Now calls `sort_keys()`.
2. `_on_save_pressed` treated an empty `resource_path` as the only "built-in"
   case. A built-in sub-resource actually carries `res://scene.tscn::Id`, which
   `ResourceSaver` cannot write, so Save always failed with error 15 on the
   demo setup and never reached `mark_scene_as_unsaved()`. Now also matches
   paths containing `::`.

Regression coverage added as `_test_key_removal()`.

### Then: "keys don't retain anything" — re-keying was impossible

Reported workflow: key at t=0, move playhead, key again, select the second key,
move the object, scrub — nothing animates. Reproduced verbatim in the editor
probe. Three compounding causes, only the last of which was a real defect:

1. Scrubbing applies the preview, which writes the sampled value back into the
   node. So arriving at t=1 snaps the object back to the t=0 pose *before* you
   get to pose it, and the second Key press records an identical value.
2. Selecting a key does not arm it for recording. There is no auto-key, and
   nothing anywhere writes a scene change into an existing key.
3. **The bug**: `_on_key_pressed` did `if track.find_key_at(time) != null:
   continue`, so pressing Key again at an existing key was a silent no-op.
   Since the panel has no other value-editing affordance, a key's value was
   permanently unchangeable once created — a closed loop with no exit.

Fixed by making a second press re-record the pose onto the existing key
(undoably, skipping tracks whose value is unchanged so no-op undo steps never
stack). `MotionTrack.set_key` already did update-in-place; the panel just
refused to call that path.

Two related propagation gaps surfaced while fixing it:

- `MotionKey.value` had no setter, so it never emitted `changed` — unlike
  `time` and `interp`. Added one.
- `MotionTrack` never subscribed to its keys' `changed`, even though
  `MotionTimeline` does exactly that for its tracks. So *no* inspector-side key
  edit (value, time, interp, handles) ever repainted the panel. `sort_keys()`
  now re-subscribes on every rebuild, mirroring `_rebuild_valid_tracks()`.

Suite is 92/92.

### Next session should

1. Pick up the v0.2 candidates: bezier handle editing on the canvas,
   box-select, copy/paste keys, per-track time offset (stagger), and a
   `MotionTimeline` inspector plugin for editing key values numerically.
2. Consider auto-key: a record toggle that writes viewport changes onto the key
   at the playhead. The re-key fix makes "pose, then press Key" work, which is
   the AnimationPlayer workflow, but "select a key and move the object" is what
   users reach for first and it still does nothing.
3. Consider whether editor preview should restore pre-preview property values
   on Stop. Right now `apply_at` writes straight into the edited scene, so
   scrubbing then saving bakes the scrubbed pose into the `.tscn`. That is how
   `AnimationPlayer` behaves without its own reset track, so it may be
   intentional — but it surprised the probe run.
