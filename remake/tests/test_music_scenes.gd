extends SceneTree
## The music over the scene changes (GameFlow._scene_sounds, `select_done`, `challenge`; Bgm.play_memory's read; docs/05 5.1 "The
## music outside the battle") frame by frame against the game.
##
##   SC3_MUSIC_CAPTURE=<absolute path of work/captures/music_scenes3.json> godot --headless --path remake --script res://tests/test_music_scenes.gd
##
## The capture (`tools/sound_capture.py music`) holds the first stream's words on every VBlank of the attract, a training game to its
## results and the ranking screen, and a Standard bout which a challenger stops.  Each scene change of it is played again on a flow
## of its own, set to the captured words of the frame before, and the words that follow are compared: the level, the ramp's step,
## the stop, the track, the stream's status and the read of the track in memory.  The frames from a change's request (the scene
## manager's next word) to the scene's first are compared too (`_wait`), with the tasks the manager waits for (music_scenes3.json on:
## `_lists`).  Without the capture nothing is checked here: the
## same rules on made-up scenes are test_game_flow.gd's `_music` .. `_music_scenes` and test_bgm.gd's `_prepare`.
##
##   SC3_CONTINUE_CAPTURE=<absolute path of work/captures/music_continue1.json> ...
##
## A Standard run with CHARACTER CHANGE AT CONTINUE on, lost again and again (`tools/sound_capture.py music --continues`): every
## CONTINUE? with its captured starts, into the select (`_continues`).

const FRAMES := 40                         # compared after a scene's first frame
const IDLE := [0, 0]
const TORN := 2                            # a CONTINUE?'s rows read before the frame's sound step, at most
const READ_EARLY := 1                      # the emulated drive's read of the select's track ends up to this many frames before Bgm.LOAD_FRAMES'
const COPIED := 0x2741a0                   # the update of FUN_00274660's task: a sound whose sample is copied to the sound chip first
const BOOT := 1                            # the scene before the DVD's check
const DUMMY := [0, 4, 0x35]                # the system sound of FUN_0027c860's stops: bank, sub-bank, entry

var failures := 0
var frames: Array = []


func _initialize() -> void:
	var ran := false
	for c in [["SC3_MUSIC_CAPTURE", "hold", [_attract, _menus, _results, _challenge, _lists]], ["SC3_CONTINUE_CAPTURE", "offer", [_continues]]]:
		var path := OS.get_environment(c[0])
		if path == "":
			continue
		ran = true
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		frames = data if data is Array else []
		if frames.is_empty() or not frames[0].has(c[1]):
			check(false, "%s: a capture with the word %s (%s)" % [c[0], c[1], path])
			continue
		for part: Callable in c[2]:
			part.call()
	print("FAILED (%d)" % failures if failures else "OK" if ran else "OK (no SC3_MUSIC_CAPTURE, no SC3_CONTINUE_CAPTURE)")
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
		check(int(r.children) == int(f.key_on > 0), "%s: frame %d of the wait: %d tasks in the manager's list" % [what, n, r.children])
		if r.has("keyed"):
			check(_sounds(r) == ([[COPIED] + DUMMY] if f.key_on > 0 else []), "%s: frame %d waits for the sound 0x35 alone (%s)"
					% [what, n, r.keyed])
	check(n + 1 == i - asked, "%s: %d frames from the request to the scene (port %d)" % [what, i - asked, n + 1])
	print("%s: the scene starts %d frames after its request" % [what, n + 1])


## The key-ons' tasks of a captured frame: [update, bank, sub-bank, entry] each.
static func _sounds(r: Dictionary) -> Array:
	return (r.keyed as Array).map(func(t: Array) -> Array: return [int(t[0]), int(t[2]), int(t[3]), int(t[4])])


## The scene manager's list on every frame of the capture: the scene's own task and the key-ons of the sounds asked for in it, nothing
## else, so only a sound can hold a change back once the scene's task has ended: 0x35's copy at the two changes of `_wait`, and the
## boot's (BOOT) one, whose scene the port does not have.
func _lists() -> void:
	if not frames[0].has("keyed"):
		return
	var held := {}                                         # the scene left -> the frames a sound alone stood in the list
	for r: Dictionary in frames:
		if r.children == null:                              # the first read, before the manager's address is known
			continue
		var others: int = int(r.children) - (r.keyed as Array).size()
		if others == 0 and int(r.children) > 0:
			held[int(r.scene)] = held.get(int(r.scene), 0) + 1
		if others < 0 or others > 1 or others == 0 and int(r.next) == int(r.scene):
			check(false, "frame %d: %d tasks in the manager's list, %d of them sounds'" % [r.frame, r.children, (r.keyed as Array).size()])
			return
	held.erase(BOOT)
	check(held == {GameFlow.TITLE: GameFlow.KEY_ON_FRAMES, GameFlow.BATTLE: GameFlow.KEY_ON_FRAMES}, "a sound alone holds the list %s" % held)
	print("the manager's list: the scene's task and its sounds' on %d frames, a sound's alone (by scene) on %s" % [frames.size(), held])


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
		f._sound_frame()                               # the select's own frame, the last choice's
		check(f.bgm.status != Bgm.STOPPED, "the choice's own frame: the music goes on")
		f.step(PackedInt32Array(IDLE))                 # the exit's first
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


## CONTINUE? from its phase's change on (the jingle's end has just given the track back, RoundFlow._jingle_step) to the select's dim:
## the phase's frame, the count, the offer's start and the music on every frame.  A start up to the phase's frame 10 does nothing; a
## later one changes the scene in its own frame, the frames just after a number's call too (regressions: a start taken at once; a
## wait for the number's task).
func _continues() -> void:
	var taken := []
	var ignored := []
	for i in _changes(GameFlow.BATTLE, GameFlow.LOAD):
		var a: int = i
		while int(frames[a - 1].scene) == GameFlow.BATTLE and int(frames[a - 1].phase) == GameFlow.PHASE_CONTINUE:
			a -= 1
		check(a < i and int(frames[a].timer) == -1, "CONTINUE? from its phase's change on")
		var f := _flow(GameFlow.BATTLE, a, Bgm.JINGLE_FILE)
		f.mode = GameFlow.MODE_STANDARD
		f.player = 0
		f.in_game = true
		f.free_play = true
		f.character_change = true
		f.run = StandardRun.new(func() -> float: return 0.0)
		f._set_phase(GameFlow.PHASE_CONTINUE)
		f.bgm.restart(RoundFlow.JINGLE_BACK)
		f._sound_frame()                               # the change's own frame
		check(f.bgm.step_size == EeMem.f(frames[a].level[3]) and f.bgm.status == int(frames[a].status), "the track comes back after the jingle")
		var off := 0
		var torn := 0                                  # rows read before the frame's sound step: the level of the frame before
		var level := f.bgm.volume
		var first := ""
		for k in range(a + 1, i + 1):
			var r: Dictionary = frames[k]
			check(int(r.frame) == int(frames[k - 1].frame) + 1, "the capture has every frame (%d)" % r.frame)
			var start: int = r.press if r.get("press") else 0
			f.step(PackedInt32Array([start, 0]))
			if k == i:
				check(f.next_scene == GameFlow.LOAD and f.fade_frame == 1 and f.screen.hold and f.screen.brightness < 1.0,
						"a start past the phase's frame %d: the select's dim begins in its frame" % frames[k - 1].timer)
				check([f.cont.count, f.cont.frames] == [int(r.count[0]), int(r.count[1])], "... and the count is not stepped")
				taken.append(int(frames[k - 1].timer))
				continue
			if start:
				ignored.append(int(frames[k - 1].timer))
			var port := [f.phase, f.next_scene, f.phase_frame - 1, f.cont.count, f.cont.frames, f.bgm.volume, f.bgm.step_size, f.bgm.status, f.bgm.track]
			var game := [int(r.phase), int(r.next), int(r.timer), int(r.count[0]), int(r.count[1]), EeMem.f(r.level[0]), EeMem.f(r.level[3]),
					int(r.status), int(r.track)]
			if port != game:
				port[5] = level
				if port == game:
					torn += 1
				else:
					off += 1
					if first == "":
						first = "frame %d: %s / %s" % [r.frame, port, game]
			level = f.bgm.volume
		check(off == 0 and torn <= TORN, "CONTINUE? %d: %d of %d frames off, %d torn (%s)" % [frames[a].frame, off, i - a, torn, first])
		print("CONTINUE? %d: %d frames equal but %d, %d read before their sound step" % [frames[a].frame, i - a, off, torn])
		_select_music(f, i, "CONTINUE? %d -> select" % frames[a].frame)
	check(taken == [93, 11, 91, 95] and ignored == [2, 9, 10], "the starts taken after the phase's frames %s, ignored %s" % [taken, ignored])


## The select's music from the frame after the request `i` on: the level, its step, the stop and the track of every frame, the stream's
## statuses in the game's order.  How long the disc reads the track is the emulated drive's (docs/05 5.1 "The track's read"): counted
## in the scene manager's steps, the game's own frames, the stream plays in the port's frame or up to READ_EARLY before it.
func _select_music(f: GameFlow, i: int, what: String) -> void:
	var off := 0
	var port := [f.bgm.status]
	var game := [int(frames[i].status)]
	var port_at := 0
	var game_at := 0
	for k in range(1, FRAMES):
		f.step(PackedInt32Array(IDLE))
		var r: Dictionary = frames[i + k]
		if f.bgm.volume != EeMem.f(r.level[0]) or f.bgm.step_size != EeMem.f(r.level[3]) or int(f.bgm.stop_at_end) != int(r.stop) \
				or f.bgm.track != int(r.track):
			off += 1
		if port[-1] != f.bgm.status:
			port.append(f.bgm.status)
			port_at = k
		if game[-1] != int(r.status):
			game.append(int(r.status))
			game_at = int(r.steps)
	check(off == 0 and port == game and port_at >= game_at and port_at - game_at <= READ_EARLY,
			"%s: %d of %d frames off, the statuses %s / %s, playing in frame %d / %d" % [what, off, FRAMES, port, game, port_at, game_at])
	print("%s: %d frames equal but %d, playing in frame %d, the game's %d" % [what, FRAMES, off, port_at, game_at])
