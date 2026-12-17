extends SceneTree
## A process whose first project class is GameFlow (as the title's and the mode select's views load it): `make test-godot`
## fails when it leaves scripts alive at its exit.
##
##   godot --headless --path remake --script res://tests/test_load_order.gd
##
## Regression: reference cycles among a script's inner classes (BattleText's sprites casting their parent to TextTask, which
## makes them; WinnerTask's parent as ResultTask; LetterTask calling BattleText.split_letters by the class name) kept
## sys_font.gd and its classes alive at the exit when GameFlow loaded first (test_mode_select_view, 266 objects).
## remake/README.md "Scripts that stay alive at exit".

var failures := 0


func _initialize() -> void:
	var flow: GDScript = GameFlow                       # the first project class of the process
	check(flow != null and flow.can_instantiate(), "GameFlow loads")
	check(BattleText.TextVars != null and BattleText.ResultVars != null, "the sprites' parent bases exist")
	check(BattleText.LetterTask.split_letters("AB") == ["A", "B"], "LetterTask's own split")
	check(BattleText.WinnerTask.long_wait(-1) == false, "WinnerTask's own wait rule")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)
