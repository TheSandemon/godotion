# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
