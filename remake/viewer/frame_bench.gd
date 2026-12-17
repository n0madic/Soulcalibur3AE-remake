class_name FrameBench
extends Node
## A bout's frame times, measured in the running game (remake/README.md "Speed"; `make bench`, `make bench-release`).  Opt-in:
## with the environment's SC3_BENCH=<drawn frames to sample> BoutViewer makes one in its _ready (`from_env`) and marks the
## parts of its _process (`begin`, `ticks`, `lap`, `end`).  This node is first in the frame's process order and opens each
## drawn frame, its `Tail` is last and closes the nodes' part, and the renderer's signals bracket the main thread's draw.
## Only the fight phase's frames count (RoundFlow.active, the viewer not paused), after SC3_BENCH_WARMUP of them (default WARMUP: the pipelines'
## compiles); once SC3_BENCH frames are in, the report goes to the output and the game quits.  Vertical sync is off for the
## run, so that a frame shows its own cost, unless SC3_BENCH_VSYNC is set.
##
## The report's rows, in ms (`Times`): `frame` a drawn frame start to start, also by the VM ticks it ran (the viewer runs 0 ..
## BoutViewer.MAX_TICKS game frames a drawn one, so the game's speed holds while a one-tick frame fits a game frame, 16.68 ms);
## `nodes` every node's _process; `viewer` BoutViewer's own, and its parts: `vm tick` and `springs` per tick, `camera, glare`,
## the stage's and the lights' steps (`shown`: the frame's last, which also sets what the picture shows); `engine` the rest of
## the frame after the nodes (the renderer, or with `--render-thread separate` the wait for it, and the engine's own steps);
## `draw` the renderer's part of it between its frame signals (not with a render thread apart, whose signals reach the main
## thread late and out of step); `gpu` and `render cpu` the root viewport's measured render times (the renderer's timestamps,
## a frame or two late: a phone's GPU share of the frame; 0 on macOS, whose Metal driver gives Godot 4.7.2 no timestamps).
## `..., by quarter`: the medians of some rows over the run's four quarters in order (a phone slowing as it heats).

const WARMUP := 180
## A bench build's own run (the export presets' feature sc3_bench; project.godot overrides these and the main scene under it): the
## drawn frames to sample and the viewer's flags, as SC3_BENCH and the command line give them on a desktop.
const BUILD_FRAMES := "sc3/bench/frames"
const BUILD_ARGS := "sc3/bench/args"
const HEAD := -1000000                     # process priorities: before and after every other node
const TAIL := 1000000

var viewer: BoutViewer
var times := Times.new()
var counts := {"draw calls": [], "primitives": []}   # the renderer's counters of each counted frame
var want := 0
var warmup := WARMUP
var fought := 0                            # fight-phase frames seen
var done := false
var separate := false                      # the render thread is apart (`_note_thread`)


## The accounting, on the caller's clock (microseconds): a frame's marks, closed into the rows when the next frame opens.
class Times extends RefCounted:
	const ORDER := ["frame", "nodes", "viewer", "vm tick", "springs", "camera, glare", "stage, step", "stage, shown step",
			"light, step", "light, shown step", "engine", "draw"]
	const QUARTERS := 4
	const QUARTER_ROWS := ["frame", "viewer", "vm tick", "engine", "gpu"]

	var rows := {}                         # name -> Array of ms
	var tick_frames := {}                  # VM ticks of a drawn frame -> frames
	var _start := -1                       # the open frame: its start (-1: none), whether it counts, its marks
	var _sampled := false
	var _ticks := 0
	var _mark := 0
	var _begin := 0
	var _nodes_end := -1
	var _draw_begin := -1
	var _draw_end := -1

	func add(name: String, ms: float) -> void:
		if not rows.has(name):
			rows[name] = []
		(rows[name] as Array).append(ms)

	## A drawn frame starts at `t`; the frame before is closed (true when it counted): its length under `frame` and
	## under its own tick count, its nodes' part, the engine's after them and its draw.
	func open(t: int, sample: bool) -> bool:
		var closed := _start >= 0 and _sampled
		if closed:
			var ms := (t - _start) / 1000.0
			add("frame", ms)
			add("frame, %d tick(s)" % _ticks, ms)
			tick_frames[_ticks] = int(tick_frames.get(_ticks, 0)) + 1
			if _nodes_end >= _start:
				add("nodes", (_nodes_end - _start) / 1000.0)
				add("engine", (t - _nodes_end) / 1000.0)
			if _draw_begin >= _start and _draw_end >= _draw_begin:
				add("draw", (_draw_end - _draw_begin) / 1000.0)
		_start = t
		_sampled = sample
		_ticks = 0
		_mark = t
		_begin = t
		_nodes_end = -1
		_draw_begin = -1
		_draw_end = -1
		return closed

	## The viewer's _process starts.
	func begin(t: int) -> void:
		_mark = t
		_begin = t

	## The part since the last mark, `per` units of it (a part of no unit, as the VM's in a frame without a tick, is left out).
	func lap(name: String, t: int, per := 1) -> void:
		if _sampled and per > 0:
			add(name, (t - _mark) / 1000.0 / per)
		_mark = t

	func ticks(n: int) -> void:
		_ticks = n

	## The viewer's _process ends.
	func end(t: int) -> void:
		if _sampled:
			add("viewer", (t - _begin) / 1000.0)

	func nodes_end(t: int) -> void:
		_nodes_end = t

	func draw_begin(t: int) -> void:
		_draw_begin = t

	func draw_end(t: int) -> void:
		_draw_end = t

	## Closed frames that counted.
	func sampled() -> int:
		return (rows.get("frame", []) as Array).size()

	## {mean, median, p90, max, n, sum} of a row.
	static func stat(a: Array) -> Dictionary:
		var s := a.duplicate()
		s.sort()
		var n := s.size()
		if n == 0:
			return {mean = 0.0, median = 0.0, p90 = 0.0, max = 0.0, n = 0, sum = 0.0}
		var sum := 0.0
		for x: float in s:
			sum += x
		return {mean = sum / n, median = s[n / 2], p90 = s[mini(n - 1, int(n * 0.9))], max = s[n - 1], n = n, sum = sum}

	## Drawn frames and game frames (VM ticks) a second over the frames that counted.
	func rates() -> Dictionary:
		var st := stat(rows.get("frame", []))
		var ticks_run := 0
		for k: int in tick_frames:
			ticks_run += maxi(k, 0) * int(tick_frames[k])
		var seconds: float = st.sum / 1000.0
		return {drawn = st.n / seconds if seconds > 0.0 else 0.0, ticks = ticks_run / seconds if seconds > 0.0 else 0.0}

	## The rows' names: ORDER's (the frame's tick counts after `frame`), then the others.
	func names() -> Array:
		var out := []
		for name: String in ORDER:
			if rows.has(name):
				out.append(name)
			if name == "frame":
				var by_ticks := rows.keys().filter(func(k: String) -> bool: return k.begins_with("frame, "))
				by_ticks.sort()
				out.append_array(by_ticks)
		var rest := rows.keys().filter(func(k: String) -> bool: return not out.has(k))
		rest.sort()
		return out + rest

	## The medians of a row's four quarters in the order they came (a phone's heat shows as a rise over the run).
	func quarters(name: String) -> Array:
		var a: Array = rows.get(name, [])
		var out := []
		for q in QUARTERS:
			out.append(stat(a.slice(a.size() * q / QUARTERS, a.size() * (q + 1) / QUARTERS)).median)
		return out

	func table() -> PackedStringArray:
		var out := PackedStringArray(["%-24s %8s %8s %8s %8s %6s" % ["ms", "mean", "median", "p90", "max", "n"]])
		for name: String in names():
			var st := stat(rows[name])
			out.append("%-24s %8.3f %8.3f %8.3f %8.3f %6d" % [name, st.mean, st.median, st.p90, st.max, st.n])
		return out


class Tail extends Node:
	var bench: FrameBench

	func _process(_delta: float) -> void:
		bench.times.nodes_end(Time.get_ticks_usec())


## The viewer's benchmark when the environment asks for one (SC3_BENCH = the drawn frames to sample) or the build is a bench
## build (BUILD_FRAMES: a phone has no environment to set), else null.
static func from_env(v: BoutViewer) -> FrameBench:
	var frames := OS.get_environment("SC3_BENCH").to_int()
	if frames <= 0:
		frames = int(build_setting(BUILD_FRAMES, 0))
	if frames <= 0:
		return null
	var b := FrameBench.new()
	b.viewer = v
	b.want = frames
	if OS.has_environment("SC3_BENCH_WARMUP"):
		b.warmup = maxi(OS.get_environment("SC3_BENCH_WARMUP").to_int(), 0)
	v.add_child(b)
	return b


## The viewer's flags: the command line's, then a bench build's own (BUILD_ARGS).
static func user_args() -> PackedStringArray:
	return OS.get_cmdline_user_args() + str(build_setting(BUILD_ARGS, "")).split(" ", false)


## The project setting `name` under the build's feature tags (get_setting leaves the overrides out: regression, the bench build
## ran the plain viewer with no report), `default` without it.
static func build_setting(name: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting_with_override(name) if ProjectSettings.has_setting(name) else default


func _ready() -> void:
	process_priority = HEAD
	var tail := Tail.new()
	tail.bench = self
	tail.process_priority = TAIL
	add_child(tail)
	if not OS.has_environment("SC3_BENCH_VSYNC"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	RenderingServer.frame_pre_draw.connect(_pre_draw)
	RenderingServer.frame_post_draw.connect(_post_draw)
	RenderingServer.call_on_render_thread(_note_thread)


func _note_thread() -> void:
	separate = OS.get_thread_caller_id() != OS.get_main_thread_id()


func _pre_draw() -> void:
	times.draw_begin(Time.get_ticks_usec())


func _post_draw() -> void:
	times.draw_end(Time.get_ticks_usec())


func _process(_delta: float) -> void:
	var fighting := viewer.bout != null and viewer.bout.round.phase() == 2 and not viewer.paused   # a paused bout runs no tick
	if fighting:
		fought += 1
	if times.open(Time.get_ticks_usec(), fighting and fought > warmup):
		(counts["draw calls"] as Array).append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		(counts["primitives"] as Array).append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		var rid := get_viewport().get_viewport_rid()
		times.add("gpu", RenderingServer.viewport_get_measured_render_time_gpu(rid))
		times.add("render cpu", RenderingServer.viewport_get_measured_render_time_cpu(rid))
	if times.sampled() >= want:
		finish()


func _exit_tree() -> void:
	if times.sampled() > 0:                # the bout went before the frames were in (a flow's match end)
		finish()


func begin() -> void:
	times.begin(Time.get_ticks_usec())


## The frame's VM ticks, after them: their part per tick.
func ticks(n: int) -> void:
	times.ticks(n)
	times.lap("vm tick", Time.get_ticks_usec(), n)


func lap(name: String, per := 1) -> void:
	times.lap(name, Time.get_ticks_usec(), per)


func end() -> void:
	times.end(Time.get_ticks_usec())


## The report, once, and the game's end.
func finish() -> void:
	if done:
		return
	done = true
	for line in report():
		print(line)
	get_tree().quit()


func report() -> PackedStringArray:
	if separate:
		times.rows.erase("draw")           # the frame signals bracket nothing then
	var out := PackedStringArray(["frame bench: %d drawn frames of the fight; %s; %s build, render thread %s, vsync %s" % [
			times.sampled(), scene(), "debug" if OS.is_debug_build() else "release", "separate" if separate else "safe",
			"on" if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED else "off"]])
	out.append_array(times.table())
	for name: String in Times.QUARTER_ROWS:
		if times.rows.has(name):
			out.append("%-24s %s" % [name + ", by quarter", " ".join(times.quarters(name).map(func(x: float) -> String:
				return "%8.3f" % x))])
	out.append(", ".join(counts.keys().map(func(k: String) -> String:
		var st := Times.stat(counts[k])
		return "%s a frame: median %d, max %d" % [k, st.median, st.max])))
	var r := times.rates()
	var by_ticks := times.tick_frames.keys()
	by_ticks.sort()
	out.append("drawn frames a second %.1f, game frames a second %.1f; drawn frames by their VM ticks: %s" % [r.drawn, r.ticks,
			", ".join(by_ticks.map(func(k: int) -> String: return "%d: %d" % [k, times.tick_frames[k]]))])
	return out


## The bout's files, by name.
func scene() -> String:
	var other := viewer.p2_path if viewer.p2_path != "" else viewer.fighter_path
	return "%s, %s vs %s" % [viewer.stage_path.get_file().get_basename(), viewer.fighter_path.get_file().get_basename(),
			other.get_file().get_basename()]
