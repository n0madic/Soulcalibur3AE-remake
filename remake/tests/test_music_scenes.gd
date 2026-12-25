extends SceneTree
## The music over the scene changes (GameFlow._scene_sounds, `select_done`, `challenge`; Bgm.play_memory's read; docs/05 5.1 "The
## music outside the battle") frame by frame against the game.
##
##   SC3_MUSIC_CAPTURE=<absolute path of work/captures/music_scenes2.json> godot --headless --path remake --script res://tests/test_music_scenes.gd
##
## The capture (`tools/sound_capture.py music`) holds the first stream's words on every VBlank of the attract, a training game to its
## results and the ranking screen, and a Standard bout which a challenger stops.  Each scene change of it is played again on a flow
## of its own, set to the captured words of the frame before, and the words that follow are compared: the level, the ramp's step,
## the stop, the track, the stream's status and the read of the track in memory.  The frames from a change's request (the scene
## manager's next word) to the scene's first are compared too (`_wait`).  Without the capture nothing is checked here: the
## same rules on made-up scenes are test_game_flow.gd's `_music` .. `_music_scenes` and test_bgm.gd's `_prepare`.

const FRAMES := 40                         # compared after a scene's first frame
const IDLE := [0, 0]

var failures := 0
var frames: Array = []


func _initialize() -> void:
	var path := OS.get_environment("SC3_MUSIC_CAPTURE")
	if path == "":
		print("OK (no SC3_MUSIC_CAPTURE)")
		quit()
		return
	frames = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(frames.size() > 0 and frames[0].has("hold"), "the capture is read, with the held picture's words (not in music_scenes1.json)")
	if failures:
		quit(1)
		return
	_attract()
	_menus()
	_results()
	_challenge()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## The indices of the captured frames where the scene word turns from `was` to `now`.
func _changes(was: int, now: int) -> Array:
	return range(1, frames.size()).filter(func(i: int) -> bool:
		return int(frames[i].scene) == now and int(frames[i - 1].scene) == was)


## A flow in `scene` with the captured music of frame `i`; `file` what the stream plays.
func _flow(scene: int, i: int, file := Bgm.NONE) -> GameFlow:
	var f := GameFlow.new(GameRng.seeded(1))
	f.scene = scene
	f.previous = scene
	f.next_scene = -1
	f.frame = 100
	f._words()
	var r: Dictionary = frames[i]
	var b := f.bgm
	b.volume = EeMem.f(r.level[0])
	b.target = EeMem.f(r.level[1])
	b.previous = EeMem.f(r.level[2])
	b.step_size = EeMem.f(r.level[3])
	b.stop_at_end = int(r.stop) != 0
	b.track = int(r.track)
	b.status = int(r.status)
	b.file = file
	return f


## The frame scene change `i` was asked for: the first with the manager's next word at the new scene.
func _asked(i: int) -> int:
	var k := i
	while int(frames[k - 1].next) == int(frames[i].scene):
		k -= 1
	return k


## Steps `f` from its goto to the frame before the next scene's first, against the capture: as many frames, the bright picture held,
## the music going on.
func _wait(f: GameFlow, i: int, what: String) -> void:
	var asked := _asked(i)
	var was := f.scene
	var n := 0
	while f.key_on > 0 and f.fade_frame == 0 and n < 100:
		f.step(PackedInt32Array(IDLE))
		n += 1
		var r: Dictionary = frames[asked + n]
		check(f.scene == was and f.fade_frame == 0 and f.screen.hold and f.screen.brightness == 1.0 and int(r.hold) == 1
				and float(r.bright) == 1.0 and f.bgm.volume == EeMem.f(r.level[0]) and f.bgm.status == int(r.status),
				"%s: frame %d of the wait holds the bright picture, the music goes on" % [what, n])
	check(n + 1 == i - asked, "%s: %d frames from the request to the scene (port %d)" % [what, i - asked, n + 1])
	print("%s: the scene starts %d frames after its request" % [what, n + 1])


## Steps `f` along the captured frames from `i` on, `n` of them, and compares its music; the level's words of the first frame may
## still be the ones before the scene's set-up, which a long first frame reaches late (the poll reads between).
func _compare(f: GameFlow, i: int, n: int, what: String, late := true) -> void:
	var off := 0
	var slips := 0
	var first := ""
	for k in n:
		f.step(PackedInt32Array(IDLE))
		var r: Dictionary = frames[i + k]
		if k > 0 and int(r.frame) != int(frames[i + k - 1].frame) + 1:
			check(false, "%s: the capture has every frame (%d)" % [what, r.frame])
			return
		if k == 0 and late:
			continue
		var b := f.bgm
		var same := b.volume == EeMem.f(r.level[0]) and b.step_size == EeMem.f(r.level[3]) and int(b.stop_at_end) == int(r.stop) \
				and b.track == int(r.track)
		var loads := b.loading != Bgm.NONE
		if b.loading != Bgm.NONE:
			same = same and int(r.memory[1]) == b.loading
		var last := loads and b.load_frame == Bgm.LOAD_FRAMES      # the read is over in this frame, before the poll or after it
		same = same and (last or loads == (int(r.memory[1]) >= 0 and int(r.memory[2]) == 0))
		if not same:
			off += 1
			if first == "":
				first = "frame %d: level %f / %f, step %f / %f, track %x / %x, reading %s / %s" % [r.frame, b.volume, r.level[0], b.step_size,
						r.level[3], b.track, r.track, loads, r.memory]
		if b.status != int(r.status):
			slips += 1
			if first == "":
				first = "frame %d: status %d / %d" % [r.frame, b.status, r.status]
	check(off == 0 and slips == 0, "%s: %d of %d frames off, %d statuses (%s)" % [what, off, n, slips, first])
	print("%s: %d frames equal but %d, %d statuses off" % [what, n, off, slips])


## The logos' jingle (Project Soul's frame 0, after its dim), the title's reset and the ranking screen's after an attract bout.
func _attract() -> void:
	var at := _changes(GameFlow.ADX, GameFlow.PSOUL)
	check(at.size() == 1, "one Project Soul logo")
	for i in at:
		var f := _flow(GameFlow.ADX, i - 1)
		f.goto(GameFlow.PSOUL, GameFlow.ADX_FADE)
		_compare(f, i, 2 * FRAMES, "ADX -> Project Soul, its jingle")
	for i in _changes(GameFlow.PSOUL, GameFlow.TITLE):
		var f := _flow(GameFlow.PSOUL, i - 1, Bgm.JINGLE_FILE)
		f.goto(GameFlow.TITLE)
		_compare(f, i, FRAMES, "Project Soul -> title")
	var ends := _changes(GameFlow.BATTLE, GameFlow.RANKING)
	check(ends.size() >= 1, "an attract bout's end")
	for i in ends:
		var f := _flow(GameFlow.BATTLE, i - 1)
		f.goto(GameFlow.RANKING)
		_wait(f, i, "an attract bout -> ranking")
		_compare(f, i, FRAMES, "an attract bout -> ranking")
	var bouts := _changes(GameFlow.TITLE, GameFlow.BATTLE)
	check(bouts.size() == 1, "one attract bout")
	for i in bouts:
		var f := _flow(GameFlow.TITLE, _asked(i))
		f.attract_bout()
		_wait(f, i, "title -> attract bout")


## The mode select's music from the ranking screen, the select keeping it, and the select's exit.
func _menus() -> void:
	var joins := _changes(GameFlow.RANKING, GameFlow.MODE_SELECT)
	check(joins.size() == 2, "two joins")
	for i in joins:
		var f := _flow(GameFlow.RANKING, i - 1)
		f.goto(GameFlow.MODE_SELECT)
		_compare(f, i, FRAMES, "ranking -> mode select", false)
	for i in _changes(GameFlow.MODE_SELECT, GameFlow.LOAD):
		var f := _flow(GameFlow.MODE_SELECT, i - 1, GameFlow.SELECT_TRACK)
		f.goto(GameFlow.LOAD)
		_compare(f, i, FRAMES, "mode select -> select")
	var starts := _changes(GameFlow.LOAD, GameFlow.BATTLE)
	check(starts.size() == 2, "two selects' ends")
	for i in starts:
		var stop: int = i
		while int(frames[stop - 1].status) == Bgm.STOPPED:
			stop -= 1
		var game := int(frames[i].frame) - int(frames[stop].frame)
		var f := _flow(GameFlow.LOAD, stop - 1, GameFlow.SELECT_TRACK)
		f.mode = GameFlow.MODE_VERSUS
		f.select_done({"stage": 6})
		f._sound_frame()                               # the select's own frame, whose exit the scene's step sees next
		var n := 0
		while f.scene == GameFlow.LOAD and n < 100:
			check(f.bgm.status == Bgm.STOPPED, "the exit keeps the music stopped")
			f.step(PackedInt32Array(IDLE))
			n += 1
		check(n == game, "the select's exit: the music stops %d frames before scene 8 (port %d)" % [game, n])


## The training game's results, whose music starts with the dim, and the ranking screen after scene 0x10.
func _results() -> void:
	var at := _changes(GameFlow.BATTLE, GameFlow.RESULTS)
	check(at.size() == 1, "one results screen")
	for i in at:
		var f := _flow(GameFlow.BATTLE, _asked(i), 3)
		f.mode = GameFlow.MODE_TRAINING
		f.training = Training.new(GameFlow.new(GameRng.seeded(1)).training_time)
		f.bout_done({"winner": -1})
		_wait(f, i, "a training game -> results")
		_compare(f, i, FRAMES, "a training game -> results", false)
	for i in _changes(GameFlow.PASSWORD, GameFlow.RANKING):
		var f := _flow(GameFlow.PASSWORD, i - 1, GameFlow.PASSWORD_TRACKS[0])
		f.goto(GameFlow.RANKING)
		_compare(f, i, FRAMES, "scene 0x10 -> ranking")


## A challenger stops the bout: its window's track, then the versus' select, whose set-up drops the fade out and lets the window's
## track play on until its own is in memory.
func _challenge() -> void:
	var at := _changes(GameFlow.BATTLE, GameFlow.LOAD)
	check(at.size() == 1, "one challenger")
	for i in at:
		var w: int = i
		while int(frames[w - 1].track) == Bgm.CHALLENGER:
			w -= 1
		var f := _flow(GameFlow.BATTLE, w - 1, 0xc)
		f.mode = GameFlow.MODE_STANDARD
		f.player = 0
		f.in_game = true
		f.challenger = 1
		f.challenge_frame = 0
		check(i - w == GameFlow.CHALLENGE_FRAMES, "the window's %d frames" % (i - w))
		_compare(f, w, i - w + FRAMES, "a challenger's window -> select", false)
