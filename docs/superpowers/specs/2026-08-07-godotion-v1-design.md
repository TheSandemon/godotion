# Godotion v1.0 — design

Takes the v0.1 scaffold to a complete timeline editor. Four milestones, each
landing green against `tests/test_core.gd` and a real-editor probe.

## Decisions

| Question | Choice |
| --- | --- |
| Sequencing | Four milestones, no review gate between them |
| Curve editing | Dope-sheet ⇄ curve-view toggle, draggable bezier handles |
| Auto-key | Always on for the selected key; no armed Record button |
| Key value editing | Push the `MotionKey` into Godot's own inspector on selection |

## Architecture

`core/` stays free of editor dependencies. The editor layer splits, because
`timeline_panel.gd` and `timeline_canvas.gd` already carry more than one job
each and this work roughly triples them.

```
core/
  motion_key.gd        + value setter emits changed
  motion_track.gd      + time_offset, locked, solo; relays key changes
  motion_timeline.gd   + markers, loop region
  motion_marker.gd     NEW — named point on the timeline
  motion_player.gd     + solo/lock-aware evaluation, per-track offset
  motion_easing.gd     + preset table
editor/
  timeline_panel.gd    panel shell, toolbar, every undoable mutation
  timeline_canvas.gd   dope sheet: lanes, keys, gutter, playhead, input
  curve_canvas.gd      NEW — value graph with bezier handle dragging
  add_track_dialog.gd  NEW — extracted from the panel
  key_clipboard.gd     NEW — copy/paste buffer, timeline-independent
  godotion_theme.gd    unchanged
```

The canvas keeps its existing contract: it never performs undoable mutations,
it reports gestures upward and the panel wraps them in `EditorUndoRedoManager`
actions. `curve_canvas.gd` follows the same rule.

## Auto-key

The hazard is that preview writes `node ← key` on every scrub while auto-key
writes `key ← node`. Without care, scrubbing away from a selected key produces
an immediate value difference and silently overwrites it.

Resolution: capture is **diff-based against a baseline**, not against the key.

1. The panel snapshots the tracked property value whenever the baseline could
   legitimately change: after any preview apply, after a playhead move, and on
   any selection change.
2. Each editor frame, while at least one key is selected, it re-reads the
   property. Only a difference *from the snapshot* counts as a user edit.
3. On a real difference it writes the value into every selected key on that
   track and re-snapshots.

Undo actions use `UndoRedo.MERGE_ENDS` so a continuous viewport drag collapses
into one step rather than one per frame.

Locked tracks never capture.

## Milestones

**M1 — Authoring.** Auto-key. Copy/paste/duplicate keys. Box select. Arrow-key
nudge, select-all, invert. Delete track from the gutter context menu. Selecting
a key pushes it into Godot's inspector.

**M2 — Curves.** View toggle. Curve canvas drawing one polyline per track plus
draggable in/out handles. Interpolation dropdown acting on the selection,
replacing the blind double-click cycle. Easing presets.

**M3 — Tracks and timeline.** Track reorder by dragging the gutter. Solo and
lock. Per-track time offset (stagger). Markers. Loop region. Track filter.

**M4 — Playback and polish.** Frame step, go to start/end, loop preview, pose
restore on stop, frames-vs-seconds display. Docs, changelog, tests.

## Testing

`tests/test_core.gd` covers every `core/` change — offsets, solo/lock
precedence, marker lookup, loop region wrapping, easing presets. The editor
layer is verified with the throwaway probe-driver technique recorded in
`STATE.md`: an `EditorPlugin` that boots `--headless --editor`, drives the real
panel handlers, asserts, and is deleted afterwards.
