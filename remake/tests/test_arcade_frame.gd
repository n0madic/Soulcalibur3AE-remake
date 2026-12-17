extends SceneTree
## Tests of game/arcade.gd's covers over the scenes in the frame a bout's viewer leaves.
##
##   godot --headless --path remake --script res://tests/test_arcade_frame.gd
##
## Regression: a flow's bout returns from its own frame (BoutViewer._flow_return, the match over: the viewer leaves the tree at
## once), after the arcade had set that frame's covers with the bout on screen (the dark background hidden).  That frame drew no
## scene at all, so the window showed the engine's grey clear colour: at every bout's end (the attract's, the demonstrations'),
## and in a Standard run between a won battle's YOU WIN and the next battle's VS screen.  The arcade now covers that frame at its
## end (Arcade._viewer_left: the bout's last picture, or the dark background where no picture was taken, as here).  Checked
## each frame from its start (a headless run draws nothing to look at): a frame whose viewer was not in the tree at its end left
## a cover on.  Needs the viewer assets (make import).

const ENTRY := "res://game/arcade.tscn"
const WAIT := 900                          # frames: the viewer's load included
const AFTER := 8                           # frames checked after the viewer's return

var failures := 0
var frames := 0
var stage := 0
var viewer: Node                           # the bout's viewer while it runs
var returned := -1                         # the frame its return was first seen
var checked := 0


func _initialize() -> void:
	if SelectModel.new().bout_files(1, 0, 0, func() -> float: return 0.5, false).is_empty():
		print("arcade frame checks skipped (run make import)")
		quit(0)
		return
	change_scene_to_file(ENTRY)


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)


func _process(_delta: float) -> bool:
	if stage == 3:                                          # draining the sounds before the quit
		return false
	frames += 1
	if frames > WAIT:
		check(false, "the bout's return was reached (stage %d)" % stage)
		return _end()
	var arc := root.get_node_or_null("Arcade")
	if arc == null or arc.flow == null:
		return false
	var f: GameFlow = arc.flow
	match stage:
		0:                                                  # a Standard battle as a player's start
			f.player = 0
			f.in_game = true
			f.start_mode(GameFlow.MODE_STANDARD)
			for _i in GameFlow.FADE + 1:
				f.step(PackedInt32Array([0, 0]))
			f.take_launch()
			var h := SelectModel.new().bout_files(1, 0, 0, func() -> float: return 0.5, false)
			h.id = 1
			h.k = 0
			h.w = 0
			f.select_done({"human": h})
			stage = 1
		1:                                                  # the bout's first frame: the match over, its next tick returns
			if current_scene is BoutViewer and (current_scene as BoutViewer).bout:
				viewer = current_scene
				(viewer as BoutViewer).bout.round.match_over = true
				stage = 2
		2:
			var drawn := is_instance_valid(viewer) and viewer.is_inside_tree()
			if not drawn:
				if returned < 0:
					returned = frames
				if f.scene == GameFlow.BATTLE:
					checked += 1
					check(arc._bg.visible or arc._held.visible, "frame %d after the viewer's return (scene 8, no bout drawn): a cover"
							% (frames - returned) + " (the bout's last frame or the dark background), not the engine's clear colour")
			if returned >= 0 and frames - returned >= AFTER:
				check(checked > 0, "frames without the bout were checked (%d)" % checked)
				return _end()
	return false


## The arcade's and the bout's sounds let go first (a playback alive at the quit leaks), then the result.
func _end() -> bool:
	stage = 3
	_finish()
	return false


func _finish() -> void:
	check(await BoutHarness.drain_sounds(self, root), "the sounds let go")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
