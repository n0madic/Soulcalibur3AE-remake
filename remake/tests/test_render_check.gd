extends SceneTree
## Tests of remake/engine/render_check.gd (RenderCheck) and the arcade's screen for a device that cannot draw the game.
##
##   godot --headless --path remake --script res://tests/test_render_check.gd
##
## Without assets: the reasons from the renderer in use and the effects' failures, nothing reported in a headless run (the tests
## have no device), and Arcade.show_render_problem's screen over everything with the game stopped.

var failures := 0


func _initialize() -> void:
	_reasons()
	_headless()
	await process_frame                    # the autoloads join the tree
	_screen()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _reasons() -> void:
	check(RenderCheck.problem_of("forward_plus", PackedStringArray()) == "", "Forward+ without failures: no problem")
	var mobile := RenderCheck.problem_of("mobile", PackedStringArray())
	check(mobile.contains("mobile") and mobile.contains("Forward+"), "another renderer: named (%s)" % mobile)
	var both := RenderCheck.problem_of("gl_compatibility", PackedStringArray(["StageGlow shader: error"]))
	check(both.contains("gl_compatibility") and both.contains("StageGlow shader: error"), "the renderer and a failure: both (%s)" % both)
	check(RenderCheck.problem_of("forward_plus", PackedStringArray(["no rendering device"])) == "no rendering device",
			"an effect's failure under Forward+")
	check(RenderCheck.message("no rendering device").contains("no rendering device"), "the screen's text names the reason")


## The tests run headless: no device, no picture, nothing to report (so no test arcade shows the screen).
func _headless() -> void:
	check(RenderCheck.headless(), "this run is headless")
	RenderCheck.fail("a test failure")
	check(RenderCheck.failures().is_empty() and RenderCheck.problem() == "", "headless: nothing recorded, no problem")


func _screen() -> void:
	var arc := root.get_node_or_null("Arcade")
	check(arc != null, "the Arcade autoload")
	if arc == null:
		return
	check(arc.render_problem_text() == "", "no screen before a problem")
	arc._check_render()
	check(arc.render_problem_text() == "" and not paused, "headless: the check shows nothing")
	arc.show_render_problem("the renderer is mobile, not Forward+")
	var text: String = arc.render_problem_text()
	check(text.contains("CANNOT DRAW") and text.contains("the renderer is mobile"), "the screen names the reason: %s" % text)
	check(paused, "the game stops under the screen")
	var top := (arc._render_problem as Control).get_parent() as CanvasLayer
	check(top.layer == arc.RENDER_PROBLEM_LAYER and top.layer > arc.LAYER and top.process_mode == Node.PROCESS_MODE_ALWAYS,
			"over every layer, drawn while paused")
	top.free()
	arc._render_problem = null
	paused = false
