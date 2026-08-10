# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.2] — 2026-08-09

### Fixed

- **Running a scene did not show what the scene actually is.** `project.godot`
  had no `[display]` section at all, so Godot's defaults applied: a 1152×648
  viewport with stretch mode `disabled`. The peregrine demo is a `Control` at
  `anchors_preset = 0` with `offset_right = 1920`, `offset_bottom = 1080`, and
  everything under it is absolutely positioned for that frame — so F5/F6 showed
  the top-left 1152×648 pixels of a 1920×1080 composition at 1:1. Cropped, not
  scaled.

  The project now declares a 1920×1080 viewport with a 1280×720 window override
  and `canvas_items` / `keep` stretch, so the whole frame scales to the window
  and letterboxes rather than cropping. This also fixes the editor's 2D frame
  rect, which is drawn from `viewport_width`/`height` and was outlining the
  wrong box — anything spilling past it is now genuinely off-frame — and it is
  what an export will render at.

  A composition-sized viewport is not optional for this kind of project: with
  absolute layout there is no anchor to rescue a mismatched frame.
- **Opening a track's context menu threw.** `PopupMenu` has no
  `set_item_hidden()`, and the trigger-only "Add Cue at Playhead" entry was
  calling it on every right-click. It has no `move_item()` either, so hiding and
  reordering are both unavailable — the menu is now rebuilt from
  `_build_track_menu(with_cue)` each time it opens, and the cue entry is simply
  not added for value tracks. `id_pressed` is connected to the menu rather than
  per-item, so `clear()` leaves it intact.

## [1.2.1] — 2026-08-09

Two bugs reported against the 1.2.0 demo, both in the editor layer. The editor
probe is 67 assertions (was 58); both fixes were confirmed caught by it.

### Fixed

- **The bottom panel pushed the editor's docks off the screen.** An
  `HBoxContainer` reports the *sum* of its children as its minimum width, a
  bottom panel's minimum width propagates up to the editor's dock splitter, and
  the two toolbars together demanded **1666px**. On any display narrower than
  that, the right-hand dock column — the inspector — was shoved off the edge,
  maximised or not.

  Present since v1.0 and invisible until now: it only bites when the toolbar is
  wider than the screen, and the readouts that tipped it over are sized by user
  data. `_title_label` shows a timeline's name *and* its resource path, and a
  plain `Label` reports its full untruncated text as its minimum width.

  The toolbars are now `HFlowContainer`s — minimum width is the widest single
  child rather than the sum, so they wrap onto a second line when the panel is
  narrow — and the four readouts trim with an ellipsis instead of growing.
  Panel minimum width is **1666px → 480px**, and the editor's dock splitter
  dropped from 2072px to 1047px, the remainder being Godot's own built-in docks.
- **Editor playback did not fire trigger tracks.** `fire_triggers_in_editor`
  gated *all* editor firing, so pressing Play in the panel silently dropped
  every cue — indistinguishable from broken audio, and exactly how the peregrine
  demo's nine sound cues read.

  Playback and scrubbing are now distinguished, as in any NLE. Play arms
  triggers for the duration of the preview via
  `MotionPlayer.set_editor_triggers_armed()`; Pause disarms them. The window
  opens just behind the resume position, so playing from exactly a cue sounds it
  without reaching back over cues deliberately scrubbed past.

  `fire_triggers_in_editor` now means only "fire while *scrubbing* too" and
  stays off by default — a dope sheet full of cues still should not turn a drag
  of the playhead into a burst of overlapping one-shots.
- Switching the panel to a different `MotionPlayer` mid-preview left the
  outgoing player's triggers armed, with nothing that would ever disarm them.
  `edit_player()` now stops the preview first.

## [1.2.0] — 2026-08-09

Trigger tracks, and a second demo large enough to prove the plugin can carry a
real motion graphic. The runtime suite is 333 assertions (was 302) and the
editor probe 58 (was 45).

### Added

- **Trigger tracks.** `MotionTrack.mode` selects between `PROPERTY` (write a
  sampled value every frame, the existing behaviour) and `TRIGGER` (call the
  method named by `property` once, as the playhead crosses each key). This is
  the one thing a sampled track could not express: a sound cue, a particle
  burst, a screen shake — things that happen rather than things that are.
  `MotionPlayer` emits `trigger_fired(track, key)` alongside the call.

  Firing is edge-detected over a half-open interval, which is what makes a cue
  fire exactly once. A closed interval re-fires the key under a stationary
  playhead every frame; an open one drops keys landing exactly on a frame
  boundary, which with snapping on is where keys land essentially always.

  Seeking is silent in both directions — a jump is not a traversal, and
  replaying every cue you scrubbed past is what makes a timeline with sound on
  it unusable. Under `LOOP`, wrapping flushes the remainder of the cycle and
  then opens the next; `PING_PONG` reverses rather than wraps, so backwards
  movement there fires nothing.

  The key's value is passed as the method's first argument only where the method
  has one. Calling a zero-argument method with an argument is a hard error in
  GDScript, so arity is probed once per track rather than discovered by crashing.
- `MotionPlayer.fire_triggers_in_editor`, off by default. Nine cues turn every
  drag of the playhead into a burst of overlapping one-shots; turn it on to
  audition cue placement.
- **Add Cue at Playhead** on the track context menu, shown for trigger rows only.
  The Key button acts on the selection and a selection is made of keys, so an
  empty trigger track was otherwise unreachable — the same closed-loop shape as
  the re-keying bug fixed in 1.0.
- A **Track type** selector in the Add Track dialog. In trigger mode the picker
  lists the node's *methods* rather than its properties, filtered to those with
  no required arguments and no more than one argument total, with the accessor
  noise (`set_*`, `get_*`, `is_*`, `has_*`) removed and `play` offered first.
- `MotionTrack.Kind.TRIGGER`, drawn pink, with a pennant glyph rather than an
  interpolation diamond — a cue has no interpolation to encode, and reading one
  as "linear" would be misleading. Trigger rows also draw no span bar: nothing
  is interpolated between two cues, and a bar joining them would claim otherwise.
- **`demo/peregrine/`** — a 1920x1080, nine-second motion graphic ported from a
  Remotion composition, with 32 tracks and 9 sound cues on a single timeline, and
  every value from the original's schema exposed as an inspector property. See
  its README. Generated by `tests/build_peregrine.gd`; stills for comparison
  against the reference come from `tests/capture_peregrine.gd`.
- `tests/diagnose.gd` understands trigger tracks, and reports an
  `AudioStreamPlayer` with no stream assigned — a cue that is wired correctly,
  fires on the beat, and makes no sound is otherwise invisible to every other
  check. It also now flags any key or cue sitting past the end of the play range,
  where the playhead never reaches it.

### Changed

- `MotionTrack.sample()` returns `null` for trigger tracks, and
  `is_curve_editable()` returns `false`. Both keep existing callers — player,
  preview, curve view — correct by default rather than by remembering to check
  the mode.
- `AddTrackDialog.tracks_requested` carries the track mode as a third argument.

## [1.1.0] — 2026-08-08

A review pass over every file, and everything it turned up. Each defect below
was reproduced before being fixed and now has a regression test: the runtime
suite is 302 assertions (was 246) and the editor probe, previously built and
thrown away twice, is committed at 45 assertions and runs in CI.

### Fixed

- **Reordering a track moved the wrong one.** The dope sheet reported a *row*
  index — into the filtered, null-free view — and the panel handed it to
  `move_track()`, which indexes the raw `tracks` array. The two only agree when
  no filter is set and the array has no holes. Dropping a track on a row with a
  hole ahead of it, or with anything typed in the Filter box, landed it in the
  wrong slot. Reordering is now expressed as "put this track before that one",
  resolved by `MotionTimeline.resolve_move_target()`.
- **`duplicate_track()` dropped `time_offset`, `locked` and `solo`.** Staggering
  a duplicate is the main reason to duplicate a track, and `time_offset` is the
  field that does the staggering — so Duplicate Track silently discarded exactly
  what the feature is for.
- **`looped` fired once per playback, not once per cycle.** `_time` was never
  wrapped — only `apply_at()` wrapped, locally — so the "crossed the end" test
  could only ever be true on the first crossing. Three cycles of a one-second
  timeline emitted `looped` once. The same bug made `get_time()` return
  unbounded monotonic time, so nothing could display it.
- **Finishing a region-limited timeline parked the playhead outside the region.**
  `is_finished()` correctly tested the play range, but the branch handling it
  set `_time = duration`. A `[2, 4]` region on a ten-second timeline came to
  rest reporting `10.0`. `seek()` and `stop()` had the same blind spot and now
  resolve against the play range too.
- **Bezier handles never emitted `changed`.** `in_handle` and `out_handle` were
  the only key members without a setter, so an inspector-side handle edit
  changed the curve and repainted nothing — the one propagation gap left open on
  the two properties the curve view exists to edit.
- **Stale signal subscriptions.** Removing a key, track or marker left it
  connected, so it kept repainting a collection it no longer belonged to and
  stayed alive as long as that collection did.
- **`Ctrl`+`A` in the panel's own text fields selected every key** instead of
  the text, because the shortcut handler only checked that focus was somewhere
  inside the panel.

### Added

- **Value editing in the curve view.** Dragging a key vertically changes its
  value — the gesture a value graph exists for, and the one it did not have.
  `Shift` pins the value for a time-only drag. The vertical axis is held still
  during a drag so the key does not chase the cursor.
- **Per-track curve normalisation (`Norm`).** One shared axis drew a
  `modulate:a` track (0–1) as a flat line beside a `position:y` track (260–300).
  Each track can now be scaled to its own range, with its real span printed
  beside its name.
- **Scrollbars** on both views, which also show how much timeline is off-screen.
- **A status line in the toolbar.** Save on a built-in sub-resource does the
  right thing — mark the scene dirty, since `ResourceSaver` cannot write a
  `scene.tscn::Id` path — and used to do it in complete silence, which read as a
  dead button. Skipped nodes in a multi-node Add Track say so there too, rather
  than only in the Output dock.
- **Preview speed** (0.25×–2×), independent of the player's own `speed_scale`,
  which is scene data and must not be rewritten by scrubbing.
- **A real demo.** `demo.tscn` previously contained an empty timeline and an
  unused resource reference: opening the project showed a static card. It is now
  a staggered three-card entrance — fade, `Back Out` scale overshoot and rise,
  each card a beat behind the last via `time_offset` — generated by
  `tests/build_demo.gd` and shipped alongside `demo/demo_timeline.tres` as a
  worked example of the saved format.
- **CI** running the import pass, the runtime suite, the editor probe and
  `diagnose.gd` against the demo on every push.
- Interpolation for `Vector2i`, `Vector3i`, `Vector4i`, `Rect2` and `Basis`,
  which previously fell through to the discrete branch and snapped at the
  midpoint. The Add Track picker offers components for every type that has them,
  including `Vector4` and `Quaternion`.

### Changed

- The `EASE_IN` / `EASE_OUT` / `EASE_IN_OUT` interpolation modes are labelled
  **Cubic In / Out / In-Out** in the UI. They are cubic curves, and their old
  labels collided word-for-word with the CSS-named bezier presets one dropdown
  along — same words, different curves, no way to tell which you were getting.
  The enum identifiers are unchanged, so saved data and existing code are not
  affected.
- The **Filter** box applies to the curve view as well as the dope sheet.
- The panel takes focus when it opens, so its shortcuts work without first
  having to click a canvas.
- Both canvases cache their row/track lists, the curve view computes its value
  ranges once per draw instead of once per plotted pixel, `get_active_tracks()`
  caches, and the player no longer re-probes a healthy property or rebuilds its
  `NodePath` every frame.

### Documentation

- The README's assertion count, version and `config/features` claim were all
  stale, and it never mentioned that previewing writes to your scene. All fixed.

## [1.0.1] — 2026-08-07

### Fixed

- **The Add Track picker defaulted to `process_mode`.** Properties were listed
  in `get_property_list()` order, which puts engine bookkeeping first for every
  node type in existence — `process_mode`, `process_priority`,
  `physics_interpolation_mode` and friends. Accepting the dialog's default
  selection therefore produced a track that cannot move anything on screen, and
  the resulting "keyframes do nothing" is indistinguishable from a broken
  plugin. Those properties are now excluded outright, and the list leads with
  `position`, `rotation`, `scale`, `size`, `modulate`.

- **Auto-key wrote into the selected key regardless of the playhead.** Clicking
  a key to inspect it armed it; scrubbing elsewhere and posing the object then
  overwrote that key with a value from a different moment, leaving two identical
  keys and a flat curve. The natural "key, scrub, move, key" workflow broke as
  soon as you had clicked a key. Auto-key now records only into a selected key
  sitting at the playhead, as every other editor does.
- **Keyframe values were invisible.** `MotionKey.value` was declared
  `@export_storage`, which grants storage usage but not editor usage, so the
  value saved and loaded correctly yet could never be seen or edited anywhere in
  Godot — including through the inspector. `_validate_property()` restores the
  editor flag.
- A `Control` inside a `Container` has its position and size rewritten every
  layout pass, so a position track was applied and immediately undone with no
  error and no warning. `MotionPlayer` now warns once per track.

### Added

- A readout of the selected key in the toolbar — property, value, time,
  interpolation — plus a `● REC` marker when the key sits at the playhead and
  will absorb viewport moves. The armed state is now visible rather than implied
  by the selection.
- `tests/diagnose.gd`: run it against any scene to dump every timeline's real
  contents and name each reason a track would visibly do nothing — unresolved
  paths, a single key, keys that all hold the same value, all-CONSTANT segments,
  disabled or soloed tracks, an active loop region, container conflicts.

## [1.0.0] — 2026-08-07

A complete timeline editor. The v0.1 scaffold could create keys but not edit
them; this release closes that loop and fills in the rest of the surface.

### Added

- **Auto-key.** Selecting a key arms it: moving its node in the viewport writes
  the new value onto the key. Capture is diff-based against a baseline that is
  re-snapshotted after every preview write, so scrubbing past a selected key
  never overwrites it. Continuous drags collapse into one undo step.
- **Curve editor.** A view toggle swaps the dope sheet for a value graph with
  draggable bezier handles. Curves are drawn by sampling the track, so the
  picture cannot drift from what the runtime produces.
- **Easing presets** — eleven CSS-style curves applied to the selected keys.
- **Interpolation dropdown** acting on the selection, replacing the blind
  double-click cycle as the discoverable path. Key glyphs now encode the mode,
  so it is readable without clicking.
- **Clipboard**: copy, cut, paste and duplicate keys. Paste preserves relative
  timing by anchoring the earliest copied key to the playhead.
- **Box select** by dragging empty lane space, plus select-all, invert, and
  arrow-key nudging by one frame (ten with Shift).
- **Track solo and lock.** Solo beats enable, resolved through a single
  `get_active_tracks()` so preview and runtime cannot disagree. Locked tracks
  play but refuse every edit.
- **Per-track time offset** for staggering, applied inside `sample()` so every
  caller staggers identically.
- **Track reorder** by dragging the gutter, plus a context menu for offset,
  duplicate, clear keys and delete.
- **Markers** — named landmarks, draggable and renameable, readable at runtime
  via `MotionTimeline.get_marker_at()`.
- **Loop region** restricting playback to a sub-range, honoured by `wrap_time()`
  and `is_finished()` so it applies at runtime too.
- Frame stepping, go-to-start/end, a loop toggle for the preview, a
  frames-vs-seconds ruler, a track filter box, and zoom-to-selection.
- Keyboard shortcuts, scoped to the panel so they never steal from the script
  editor.
- `MotionMarker` resource.
- Headless test suite (`tests/test_core.gd`) — 195 assertions with a CI-usable
  exit code.

### Changed

- **Add Track now picks the node itself.** The dialog shows the scene hierarchy
  with each node's editor icon; multi-select with Ctrl. Previously it silently
  required a prior Scene dock selection and warned if you had none, with nothing
  on screen explaining why. A Scene dock selection still seeds the dialog when
  present, but is no longer required.
- The editor layer split into focused files: `timeline_view_state.gd` holds the
  zoom, pan, playhead and selection shared by both views; the curve view, the
  Add Track dialog and the clipboard each moved to their own script.
- `GodotionTheme.icon()` returns null for an unknown name instead of
  substituting a generic Node glyph. A wrong icon on a toolbar button reads as a
  bug; a missing one just falls back to the button's text.

### Fixed

- **Re-keying was impossible.** The Key button skipped any track that already
  had a key at the playhead, so a second press was a silent no-op — and since
  the panel exposed no other value-editing affordance, a key's value could never
  be changed once created. Pressing Key now re-records the pose.
- **`remove_key` left the sampling view stale.** A removed key kept drawing and
  kept being sampled, breaking both the Delete button and the undo side of key
  insertion.
- **Key edits never repainted.** `MotionKey.value` had no setter and never
  emitted `changed`, and `MotionTrack` never subscribed to its keys' `changed`
  the way `MotionTimeline` does for its tracks.
- **Save always failed for a built-in timeline.** Those carry a
  `res://scene.tscn::Id` path, which `ResourceSaver` cannot write, so the
  path-less check never reached its mark-scene-unsaved branch.
- Null entries created by inspector array editing crashed the panel's draw loop
  every frame. `MotionTimeline` and `MotionTrack` now expose null-free views
  (`get_valid_tracks()` / `get_valid_keys()`) while the raw exported arrays keep
  their holes for the inspector.
- Selecting a timeline sub-resource in the inspector unbound the MotionPlayer,
  producing a spurious "assign a valid root_node" warning.
- Track edits now propagate to the timeline's `changed` signal, so inspector
  edits repaint the panel.
- `timeline_panel.gd` failed to parse on Godot 4.7: `_canvas` was typed as
  `Control`, so `:=` could not infer types from dynamic member access. It is now
  typed as the preloaded `TimelineCanvas` script.

## [0.1.0] — 2026-08-07

Initial scaffold. Verified against Godot 4.7-stable.

### Added

- `MotionTimeline`, `MotionTrack`, `MotionKey` resources — the saved data model.
- `MotionPlayer` node with play/pause/stop/seek, loop and ping-pong modes,
  cached node resolution and configuration warnings.
- `MotionEasing` with constant/linear/ease/bezier curves; bezier X solved by
  bisection so flat handles do not diverge.
- Type-aware value interpolation for float, int, `Vector2/3/4`, `Color`,
  `Quaternion` (slerp) and `Transform2D/3D`.
- Bottom-panel editor with a drawn timeline: gutter with live editor class
  icons, frame ruler, track lanes, draggable keys, playhead and editor preview
  playback.
- Track accent palette keyed to inferred track kind, layered over the editor
  theme.
- Add Track dialog that expands vector and color components into keyable paths.
- Undo/redo coverage for every mutation via `EditorUndoRedoManager`.

[Unreleased]: https://github.com/TheSandemon/godotion/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/TheSandemon/godotion/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/TheSandemon/godotion/releases/tag/v1.0.0
[0.1.0]: https://github.com/TheSandemon/godotion/releases/tag/v0.1.0
