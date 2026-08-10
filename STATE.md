# Project State

Canonical handoff file. Append a dated entry when concluding a work session.

## Invariants

- `addons/godotion/core/` must never reference `EditorInterface`, `EditorPlugin`
  or anything else editor-only. It ships in exported games.
- `addons/godotion/editor/godotion_theme.gd` intentionally has **no**
  `class_name` — it touches `EditorInterface` and must stay out of the global
  class table. Editor scripts `preload()` it instead.
- Neither canvas (`timeline_canvas.gd`, `curve_canvas.gd`) performs an undoable
  mutation. They move keys and handles live during a drag for feedback, then
  emit a gesture signal so `timeline_panel.gd` can register a single symmetrical
  undo step (`commit_action(false)` — the do side is already applied).
- Both canvases share one `timeline_view_state.gd`. Never duplicate zoom, pan,
  playhead or selection into a canvas member; toggling views would lose it.
- Any `preload`ed script without a `class_name` must be stored in a typed
  member (`var view: ViewState`), never left bare. GDScript cannot infer `:=`
  through an untyped dynamic member, and the errors surface far from the cause.
- `MotionTrack.get_kind()` returns `int`, not the `Kind` enum: GDScript rejects
  casting a stored integer back into an enum type.
- `MotionTrack.keys` must stay sorted by time. Use `add_key` / `set_key` /
  `sort_keys` rather than mutating the array directly. `sort_keys()` is also
  what re-subscribes to key `changed` signals, so every mutator must call it.
- `MotionTrack.sample()` applies `time_offset` itself. Callers pass timeline
  time and must not pre-subtract it; key times are track-local.
- Which tracks are live is `MotionTimeline.get_active_tracks()` (solo beats
  enable). Preview and runtime must both go through it or they will disagree.
- A `TRIGGER` track is evaluated by *crossing*, never by sampling.
  `MotionTrack.sample()` returns `null` for one on purpose, so any new caller is
  correct by default. Firing lives in `collect_triggers()` on the track — a
  half-open `(from, to]` window — not in the player, so it stays testable
  headlessly.
- `project.godot` must keep its `[display]` block at the composition size
  (1920×1080, `canvas_items` + `keep`). The demos lay out absolutely, so there
  is no anchor to rescue a mismatched frame: a wrong viewport size silently
  crops rather than scales, and it also mis-sizes the editor's 2D frame rect.
- `demo/peregrine/` has no `Container` nodes anywhere, on purpose. Containers
  overwrite `position` every layout pass and would silently kill the tracks that
  drive it. Do not "tidy" the absolute positioning into a VBox.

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

## 2026-08-07 — v1.0.0

Built the full editor. Design decisions and milestones are in
`docs/superpowers/specs/2026-08-07-godotion-v1-design.md`.

**Structure changed.** The editor layer was one 600-line panel and one 540-line
canvas; v1 roughly triples the surface, so it split:

- `timeline_view_state.gd` — zoom, pan, playhead, snap and selection, shared by
  both views. This is the piece that makes the curve view possible without the
  two canvases trying to mirror each other.
- `curve_canvas.gd` — value graph. Draws curves by *sampling the track*, not by
  re-deriving bezier maths, so the drawn curve cannot drift from playback.
- `add_track_dialog.gd`, `key_clipboard.gd` — extracted whole.

**Auto-key.** The user chose always-on (no armed Record button). The hazard is
that preview writes `node ← key` while auto-key writes `key ← node`, so a naive
implementation would overwrite the selected key on every scrub. Resolved by
comparing against a baseline that is re-snapshotted after every preview apply,
playhead move and selection change — only a difference *from the baseline*
counts as a user edit. `_suppress_autokey` brackets the preview write itself.
Undo actions use `MERGE_ENDS` so a continuous viewport drag is one step.

**Traps hit, worth remembering:**

- `var view` left untyped broke `:=` inference across both canvases — the same
  `preload`-without-`class_name` trap already recorded above. Typing it as the
  preloaded `ViewState` const fixed every error at once.
- Four editor icon names guessed from Godot's own UI do not exist in 4.7
  (`Rewind`, `FastForward`, `TrackBezier`, `BookmarkAdd`). `GodotionTheme.icon()`
  used to substitute a generic Node glyph for unknown names, which silently
  produced wrong-looking buttons. It now returns null and `_make_button` falls
  back to text. Probe the theme with `has_icon` before using a name.
- Adding a `class_name` (`MotionMarker`) requires a `--import` pass before
  `--script` runs, or the global class table has not caught up and every
  reference is a parse error.

**Verification.** 195 headless core assertions, plus a 30-assertion editor probe
covering keying, re-keying, auto-key (including that scrubbing does *not*
corrupt a selected key), clipboard, select-all/invert, interp dropdown, presets,
solo, lock-refuses-edits, time offset, reorder, delete, markers, loop region,
curve toggle and handle dragging. Both green.

**Deliberately not done:** restoring pre-preview poses on Stop. It was on the
M4 list, but it directly conflicts with the always-on auto-key the user chose —
Stop would undo edits auto-key had just captured. Stop still rewinds to 0 and
applies, which is predictable. Revisit only if auto-key gains an armed mode.

## 2026-08-07 — the actual "no interpolation" cause

Reported workflow: key, scrub, move the object, key — no interpolation, plus
"I don't see any of the keyframe values anywhere". Two real defects, both found
only after reproducing the sequence *with a key selected*, which the user would
naturally do while hunting for its value.

**1. Auto-key wrote into the selected key regardless of the playhead.** Clicking
a key to inspect it armed it. Scrubbing elsewhere and moving the object then
overwrote that key with a pose from a different moment — so both keys ended up
identical and the animation went flat. Reproduced exactly:

    B: first key CLICKED   after move: t=0.0 v=600.0   <- wrong key
                           after Key:  t=0 v=600  t=1 v=600  -> sample = flat

Auto-key now only captures into a selected key whose time is within
`AUTOKEY_EPSILON` of the playhead, which is what every other editor does.
Same sequence now yields `t=0 v=100, t=1 v=600`, sample(0.5) = 350.

**2. Key values were invisible everywhere.** `value` was `@export_storage`,
which grants STORAGE usage but *not* EDITOR usage (`usage=135170`: no bit 4).
It round-tripped through `.tres` perfectly and could never be seen or edited —
including via the inspector push added in v1.0. `_validate_property()` now ORs
the editor flag back on, and the toolbar carries a live readout of the selected
key (`position:x = 900.000 @ 1.000s Linear ● REC`), so values are legible
without leaving the panel. `● REC` marks that the key is at the playhead and
will absorb viewport moves — the armed state is now visible rather than implied.

Also added `tests/diagnose.gd`: run it against any scene to get the real
contents of every timeline plus a named reason for each track that would
visibly do nothing. Built after three rounds of diagnosing against a wrong
mental model — start there next time instead of guessing.

Lesson worth keeping: every earlier probe drove the panel *without a selection*,
so it passed. The bug lived entirely in the state a real user creates by
clicking on things. Probe the gestures users actually perform, not the minimal
path to the feature.

## 2026-08-08 — v1.1.0, review pass

A full read of every file for completeness, usefulness and logical defects,
then all of it implemented. Details are in `CHANGELOG.md`; what matters for the
next session is below.

**The editor probe is committed.** `addons/godotion_probe/` is the throwaway
harness from two earlier sessions, kept this time. It is an `EditorPlugin`
enabled in `project.godot` that returns immediately from `_enter_tree` unless
`--godotion-probe` appears in `OS.get_cmdline_user_args()`, so a normal editor
session pays nothing for it. Run:

    .\Godot_v4.7-stable_win64_console.exe --headless --editor --path . -- --godotion-probe

45 assertions, exit code 1 on failure (verified by deliberately breaking one —
worth re-verifying if the harness ever changes, because a probe that cannot fail
makes CI worse than useless). It waits `WARMUP_FRAMES` before touching anything:
plugins enter the tree before the editor has built the bottom panel, and a
single `call_deferred` is too early.

**Traps hit again, both already recorded above and both still worth the ink:**

- The `preload`-without-`class_name` inference trap, third occurrence. The probe
  typed its panel reference as `Node`, so every `:=` reaching through
  `_panel._canvas` was a parse error pointing at the wrong line. Fixed by
  preloading `timeline_panel.gd` / `timeline_canvas.gd` / `curve_canvas.gd` as
  consts and typing the members with them — which also let `_find_panel` match
  on `is TimelinePanel` instead of duck-typing on method names.
- A parse error in an `EditorPlugin` script makes the headless editor hang with
  *no output at all* rather than reporting the error, because nothing ever
  reaches the code that calls `quit()`. Always run with `--quit-after N` as a
  safety net while iterating on a probe; without it the symptom is
  indistinguishable from an infinite loop.

**Don't call `Control._draw()` directly from a probe.** The engine rejects every
draw call outside a real `NOTIFICATION_DRAW`. Call the state-building helper
(`curve_canvas._refresh_ranges()`) instead — hit-testing needs the ranges, not
the pixels.

**Commit semantics worth remembering when writing probes:** the canvases move
things live and the panel registers the undo step with `commit_action(false)`,
so a probe that calls a panel handler *without* first applying the change the
way the canvas would will assert against an unchanged value. Mimic the gesture,
not just the handler.

**New core seam.** `MotionTimeline.resolve_move_target(track, before)` converts
"put this track before that one" into the raw index `move_track` wants. Reorder
logic lives there, not in the UI, specifically so it is reachable from the
headless suite.

**Still deliberately not done:** restoring pre-preview poses on Stop. Unchanged
reasoning — it conflicts with always-on auto-key. It is now at least documented
in the README instead of being a surprise.

## 2026-08-09 — v1.2.0, trigger tracks and the peregrine demo

Ported the Remotion `species-stat-card` composition (in the Nola On The Wing
channel workspace, `motion/src/compositions/species-stat-card/`) into
`demo/peregrine/` as a fully timeline-driven scene. Details in `CHANGELOG.md`.

**Why it needed a new track kind.** Everything in the composition mapped onto
property tracks except the nine sound cues. Keying `AudioStreamPlayer.playing`
does not work — setting it true while already playing restarts the stream every
frame. So `MotionTrack.mode` gained `TRIGGER`, evaluated by edge detection in
`MotionPlayer` rather than by `sample()`.

The seam that matters is `MotionTrack.collect_triggers(from, to)`: it returns
keys in the **half-open** interval, applies `time_offset` the same way `sample()`
does, and returns empty when `to <= from`. Putting it on the track rather than in
the player is what makes it reachable from the headless suite — the player-side
logic is then just window bookkeeping.

**A prior Godot port of this graphic exists** at
`Nola On The Wing - Media Channel/godotion/bird-stat-card/`. It is visually
faithful but has no Godotion in it at all: a 209-line `_evaluate_frame(t)`
recomputes every ease from hard-coded durations. It is superseded by this demo,
not shared with it. Two things it gets wrong are worth not repeating:

1. It animates `StatRow.position:y` on a `VBoxContainer` inside a
   `VBoxContainer`. That is the documented container-conflict no-op — the
   stat slide-up almost certainly does nothing there today.
2. It uses `_ease_out_back` on the stat rows. **Every spring in the Remotion
   source is overdamped** — damping ratios `c/(2*sqrt(k*m))` are 1.40, 1.68,
   1.82 and 1.47 — so none of them overshoot. `Expo Out` is the right family.
   "Spring" suggesting bounce is a trap; compute the ratio.

**The peregrine scene contains no `Container` nodes at all.** Deliberate, and
the thing most likely to be "helpfully" undone by a later session. Absolute
positioning inside plain `Control`s is what keeps all 32 tracks reachable.

**Traps hit:**

- `is_inside_tree()` is **false** inside a `SceneTree` script's `_initialize()`,
  even after `get_root().add_child()`. A guard on it in the demo's `_apply()`
  meant the generator's own apply pass silently did nothing and every
  `AudioStreamPlayer` shipped with no stream. `_ready` never runs to correct it
  either. Guard on the individual `get_node_or_null` results instead.
  Found only because `diagnose.gd` gained the "no stream assigned" check in the
  same session — nothing else in the pipeline would ever have mentioned it.
- The `preload`-without-`class_name` inference trap, **fourth** occurrence, this
  time in `test_core.gd` (`load()`ing `add_track_dialog.gd` into a `var`). Same
  fix as always: `const X := preload(...)` at file scope.
- Calling `reset_size()` on a full-width right-aligned `Label` collapses the
  width the alignment depends on, so all three footer strings stacked at x=0.

**Verification.** 333 core assertions, 58 editor-probe assertions, `--import`
clean, and `diagnose.gd` reporting zero problems against *both* demos — the
peregrine one is now a CI step, since 32 tracks over 9 nodes is where a layout
conflict would surface first. Both suites were confirmed able to fail by
deliberately breaking the half-open interval (4 failures) and the duplicate-cue
guard (3 failures).

**Not done, by decision:** export. The user wants several export options but
explicitly not in this pass. Nothing in the design blocks it — the generator
emits a plain scene and a `MotionPlayer`, so `--write-movie` plus an ffmpeg mux
driven off the trigger cue times drops in later.
`tests/capture_peregrine.gd` already grabs stills and cannot run `--headless`
(the dummy rasteriser produces no image); an exporter will have the same
constraint.

## 2026-08-09 — v1.2.1, two editor-layer bugs from the demo

Both reported by the user against the 1.2.0 peregrine demo. Details in
`CHANGELOG.md`; what matters next time is below.

**A bottom panel's minimum width reaches the editor's dock splitter.** The two
toolbars were `HBoxContainer`s, which report the *sum* of their children, and
together demanded 1666px — so on any narrower display the inspector dock was
pushed off the screen entirely. The symptom names the wrong culprit: it looks
like an inspector problem, and the inspector's own minimum was 198px.

Diagnosed by throwing a temporary `EditorPlugin` into `addons/_widthprobe/` that
opened the scene and walked `EditorInterface.get_base_control()` printing
`get_combined_minimum_size().x` per control. That technique is worth repeating
for any "the editor layout is wrong" report — it took one run to go from four
wrong theories to the exact node. Deleted afterwards, as with the original
Godotion probe.

Fixed with `HFlowContainer` (minimum is the widest child, so toolbars wrap) plus
ellipsis-trimming readouts. **A plain `Label` reports its full untruncated text
as minimum width** — any Label in an editor toolbar showing user data needs
`clip_text` and `text_overrun_behavior`, or user data sets your panel's width.
Now 480px, asserted in the probe against a 700px ceiling and against a
450-character timeline name.

**Editor preview did not fire triggers.** `fire_triggers_in_editor` gated all
editor firing, so Play dropped every cue — which reads as broken audio, not as a
setting. Playback and scrubbing are now separate: `set_editor_triggers_armed()`
is called from the panel's `_set_previewing()`, the one funnel both Play/Pause
and the auto-stop-at-end path already went through. The export now means only
"fire while scrubbing too".

Worth remembering: the runtime path was correct the whole time, and an
instrumented headless run confirmed all nine cues firing on the right beats
before any code changed. **Verify which side of the editor/runtime split a bug
is on before touching either** — the scene data, the WAV levels and the firing
logic were all fine, and the entire bug was one boolean in the editor gate.

### Next session should

1. **Drive the panel by hand in a real editor.** Still the outstanding item, and
   now the only one that no automated pass can reach: layout and hit-zone
   ergonomics. The gutter packs three 12px toggles plus an icon into 248px, and
   no human has dragged a bezier handle — or the new vertical value drag — with
   a mouse. The scrollbars added in v1.1.0 are likewise unverified against a
   real cursor.
2. Reconsider whether always-on auto-key is the right default at all. Restricting
   it to the playhead removed the footgun, but an armed Record button would make
   the state explicit rather than inferred from a selection.
3. Consider onion-skinning and a ripple/time-scale edit for the selection. Those
   are the obvious remaining motion-graphics gaps. Dragging a key between tracks
   is another: the dope sheet only moves keys horizontally.
4. `_process` on the panel runs every editor frame to poll auto-key. It early-
   returns when nothing is selected, but if the editor ever feels sluggish with
   a large timeline open, that poll is the first thing to look at. The other
   per-frame costs (row lists, curve value ranges, active-track lists, the
   player's property probe) were all cached in v1.1.0.

## 2026-08-09 — v1.2.2, the viewport and a menu crash

Reported as "the scene doesn't look right when I play it, and the Godotion
preview shows things outside the frame." Both were true, and neither was an
animation bug.

**The project had no `[display]` section.** Godot's defaults are a 1152×648
viewport with stretch `disabled`, and `peregrine.tscn` is a `Control` at
`anchors_preset = 0` sized 1920×1080 with everything under it absolutely
positioned. So F6 rendered the top-left 1152×648 pixels at 1:1 — cropped, not
scaled — and the editor's blue 2D frame rect, drawn from the same setting, was
outlining a box the scene was never designed against. Fixed by declaring a
1920×1080 viewport, a 1280×720 window override and `canvas_items` / `keep`.

Worth remembering: **check `[display]` before believing anything about how a
scene looks.** Four different things — the running window, the editor frame
rect, the panel preview and a future export — all read from that one block, and
with absolute layout a mismatch is invisible as a *cause* and obvious as a
*symptom*. The scene was correct the entire time.

**`PopupMenu.set_item_hidden()` does not exist**, and the track context menu
called it on every right-click. Neither does `move_item()` — that was the first
replacement attempted and it failed the same way, so hiding *and* reordering are
both off the table. The menu is now rebuilt by `_build_track_menu(with_cue)` on
open. `id_pressed` is connected to the menu, not per-item, so `clear()` is safe.

Both fixes verified headlessly against 4.7: the display settings by reading them
back through `ProjectSettings`, the menu by exercising the rebuild across a
value/value/trigger/trigger/value sequence and asserting the cue entry's index.
`test_core.gd` is 333 passed, 0 failed. Note that `--script` needs a prior
`--headless --import` in a fresh worktree, or every `class_name` fails to
resolve and the suite reports hundreds of bogus parse errors.

### Next session should

1. **Clip the Godotion panel preview to the frame rect.** Still outstanding, and
   now the visible discrepancy: F6 correctly hides off-frame elements (slide-in
   start positions, scrim overflow) and the panel still shows them.
2. Everything from the v1.2.1 list is unchanged — driving the panel by hand in a
   real editor remains the item no automated pass can reach.
3. `addons/godotion/plugin.cfg` still says `version="1.1.0"`. It has not been
   bumped since, and was left alone here rather than drive-by edited; decide
   whether it should track the changelog or be removed as a version source.
