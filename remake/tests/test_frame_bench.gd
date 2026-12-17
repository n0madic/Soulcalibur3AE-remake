extends SceneTree
## FrameBench.Times (remake/viewer/frame_bench.gd): the frame benchmark's accounting on synthetic clocks.
##
##   godot --headless --path remake --script res://tests/test_frame_bench.gd
##
## Regression: the first measurements filed a frame's length under the tick count of the frame before it, so the one-tick
## frames' cost read as the no-tick frames' and the other way round; a frame closes under its own ticks.  Regression: a bench
## build read its frames and flags with get_setting, which leaves the feature tags' overrides out, and ran the plain viewer
## with no report; `build_setting` takes them (checked on a `.pc` override, this run's tag).

var failures := 0


func _init() -> void:
	_frames()
	_unsampled()
	_stats()
	_names()
	_opt_in()
	_build()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _near(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if absf(float(a[i]) - float(b[i])) > 1e-9:
			return false
	return true


## Three drawn frames of 1, 0 and 2 VM ticks (times in microseconds).
static func _three() -> FrameBench.Times:
	var t := FrameBench.Times.new()
	t.open(0, true)                        # 17 ms: one tick of 11 ms, springs 1 ms, the nodes until 13.5 ms, a draw of 1.4 ms
	t.begin(10)
	t.ticks(1)
	t.lap("vm tick", 11010, 1)
	t.lap("springs", 12010, 1)
	t.lap("stage, shown step", 12510)
	t.end(13000)
	t.nodes_end(13500)
	t.draw_begin(13600)
	t.draw_end(15000)
	t.open(17000, true)                    # 2 ms: no tick
	t.begin(17000)
	t.ticks(0)
	t.lap("vm tick", 17100, 0)
	t.lap("springs", 17100, 0)
	t.end(17200)
	t.nodes_end(17300)
	t.draw_begin(17400)
	t.draw_end(18900)
	t.open(19000, true)                    # 33 ms: two ticks of 11 ms each, springs 2 ms each
	t.begin(19000)
	t.ticks(2)
	t.lap("vm tick", 41000, 2)
	t.lap("springs", 45000, 2)
	t.lap("stage, step", 45600)
	t.lap("stage, shown step", 46600)
	t.end(47000)
	t.nodes_end(47500)
	t.draw_begin(48000)
	t.draw_end(50000)
	t.open(52000, false)                   # closes the third
	return t


func _frames() -> void:
	var t := _three()
	check(t.sampled() == 3 and _near(t.rows["frame"], [17.0, 2.0, 33.0]), "each frame's length, start to start (%s)" % [t.rows["frame"]])
	check(_near(t.rows["frame, 1 tick(s)"], [17.0]) and _near(t.rows["frame, 0 tick(s)"], [2.0])
			and _near(t.rows["frame, 2 tick(s)"], [33.0]), "a frame's length under its own tick count")
	check(t.tick_frames == {1: 1, 0: 1, 2: 1}, "the frames by their ticks (%s)" % t.tick_frames)
	check(_near(t.rows["vm tick"], [11.0, 11.0]), "the VM's part per tick, the frame without a tick left out (%s)" % [t.rows["vm tick"]])
	check(_near(t.rows["springs"], [1.0, 2.0]), "the springs per tick (%s)" % [t.rows["springs"]])
	check(_near(t.rows["stage, shown step"], [0.5, 1.0]) and _near(t.rows["stage, step"], [0.6]), "the stage's steps, the shown one apart")
	check(_near(t.rows["viewer"], [12.99, 0.2, 28.0]), "the viewer's _process, begin to end (%s)" % [t.rows["viewer"]])
	check(_near(t.rows["nodes"], [13.5, 0.3, 28.5]), "the nodes' part from the frame's start (%s)" % [t.rows["nodes"]])
	check(_near(t.rows["engine"], [3.5, 1.7, 4.5]), "the engine's part from the nodes' end to the next frame (%s)" % [t.rows["engine"]])
	check(_near(t.rows["draw"], [1.4, 1.5, 2.0]), "the draw between the renderer's signals (%s)" % [t.rows["draw"]])
	var r := t.rates()
	check(is_equal_approx(r.drawn, 3 / 0.052) and is_equal_approx(r.ticks, 3 / 0.052), "3 drawn frames and 3 ticks in 52 ms (%s)" % r)


## Frames outside the fight or in the warm-up leave no row, and a frame without the renderer's signals no draw.
func _unsampled() -> void:
	var t := FrameBench.Times.new()
	check(not t.open(0, false), "nothing to close before the first frame")
	t.begin(0)
	t.ticks(1)
	t.lap("vm tick", 9000, 1)
	t.end(9500)
	t.nodes_end(9600)
	check(not t.open(10000, true) and t.rows.is_empty() and t.tick_frames.is_empty(), "a frame that does not count leaves nothing")
	t.begin(10000)
	t.ticks(1)
	t.lap("vm tick", 21000, 1)
	t.end(21500)
	check(t.open(27000, false) and _near(t.rows["frame"], [17.0]) and not t.rows.has("draw") and not t.rows.has("nodes")
			and not t.rows.has("engine"), "a counted frame closes; without the tail's or the renderer's marks, no nodes, engine or draw row")
	t.draw_end(26000)                      # a signal of the frame before, alone
	check(not t.open(30000, false) and t.sampled() == 1, "sampled counts the closed frames that counted")


func _stats() -> void:
	var s := FrameBench.Times.stat([5.0, 1.0, 3.0, 2.0, 4.0, 10.0, 6.0, 7.0, 8.0, 9.0])
	check(is_equal_approx(s.mean, 5.5) and s.median == 6.0 and s.p90 == 10.0 and s.max == 10.0 and s.n == 10 and is_equal_approx(s.sum, 55.0),
			"mean, median, p90 and max of a row (%s)" % s)
	check(FrameBench.Times.stat([]).n == 0 and FrameBench.Times.new().rates().drawn == 0.0, "an empty row")
	var t := FrameBench.Times.new()
	for x in [1.0, 2.0, 3.0, 11.0, 12.0, 13.0, 21.0, 22.0, 31.0, 32.0, 33.0, 34.0]:
		t.add("frame", x)
	check(t.quarters("frame") == [2.0, 12.0, 22.0, 33.0], "the medians of the run's quarters in order (%s)" % [t.quarters("frame")])
	check(t.quarters("none") == [0.0, 0.0, 0.0, 0.0], "a missing row: zeros")


func _names() -> void:
	var t := _three()
	t.add("another part", 0.3)
	check(t.names() == ["frame", "frame, 0 tick(s)", "frame, 1 tick(s)", "frame, 2 tick(s)", "nodes", "viewer", "vm tick", "springs",
			"stage, step", "stage, shown step", "engine", "draw", "another part"], "the report's rows in order (%s)" % [t.names()])
	check(t.table().size() == t.names().size() + 1, "a line a row under the header")


func _opt_in() -> void:
	if not OS.has_environment("SC3_BENCH"):
		check(FrameBench.from_env(null) == null, "no benchmark unless the environment asks")


## A bench build's settings (project.godot `sc3/bench/*`): the overrides of the build's feature tags, the plain value without one.
func _build() -> void:
	check(FrameBench.build_setting(FrameBench.BUILD_FRAMES, -1) == 0 and FrameBench.build_setting(FrameBench.BUILD_ARGS, "x") == "",
			"no sc3_bench tag here: no frames, no flags")
	check(FrameBench.build_setting("sc3/no_such_setting", 7) == 7, "a missing setting: the default")
	ProjectSettings.set_setting("sc3/test_bench", 0)
	ProjectSettings.set_setting("sc3/test_bench.pc", 900)
	check(FrameBench.build_setting("sc3/test_bench", -1) == 900, "a tag's override wins (get_setting gives the plain 0)")
	ProjectSettings.set_setting("sc3/test_bench.pc", null)
	ProjectSettings.set_setting("sc3/test_bench", null)
	if not OS.has_environment("SC3_BENCH"):
		check(FrameBench.user_args() == OS.get_cmdline_user_args(), "the flags: the command line's alone without the tag")
