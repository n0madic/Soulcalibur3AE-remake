extends SceneTree
## Tests of remake/engine/battle_text.gd (BattleText) and the text engine's codes of remake/engine/sys_font.gd (docs/05 4.1,
## 4.5).
##
##   godot --headless --path remake --script res://tests/test_battle_text.gd
##
## Without assets: the scheduler (priority order, a child visited in its parent's frame, sleep, the timed end, the orphan
## end, a subtree's end, the dying state), the sprites' UV orders, the letters' split, the code parser's state, the round
## call's sounds and tasks to its end, the K.O. text's banner, sound and life, the result texts' sounds (WINS, YOU WIN, YOU
## LOSE, DRAW) and their banner's frame, the draws' order and RoundFlow's hooks.  With select/sys_font.glb (make import):
## the kerning of BATTLE 1, FIGHT!! and DRAW and the round call's drawn text.  Without select/text_bank.glb the texts are the
## test's own (the game's strings are its executable's).

const P1 := MotionVM.P1
const P2 := MotionVM.P2

var failures := 0
var bouts: Array[Bout] = []               # every bout made, disposed at the end


func _initialize() -> void:
	if not TextBank.shared().ok:          # a clone without assets: the K.O. and DRAW banners need a text each
		TextBank.swap(_bank())
	_scheduler()
	_uvs()
	_letters()
	_codes()
	_round_call()
	_final_round()
	_ko()
	_results()
	_profile_name()
	_order()
	_round_hooks()
	_kerning()
	_links()
	_challenger()
	if OS.has_environment("SC3_CHALLENGER_CAPTURE"):
		_challenger_capture(OS.get_environment("SC3_CHALLENGER_CAPTURE"))
	for b in bouts:
		b.dispose()
	bouts.clear()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## A bank of the test's own: every text a name of its number, DRAW's four letters.
static func _bank() -> TextBank:
	var texts := range(0x200).map(func(i: int) -> String: return "T%d" % (i + 1))
	texts[BattleText.TEXT + BattleText.T_DRAW - TextBank.ID_BASE] = "ABCD"
	var bank := TextBank.new()
	bank.set_data({"ja": texts, "en": texts})
	return bank


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _pair(mode: int, humans := [true, false]) -> Bout:
	var b := Bout.new()
	b.add({}, Vector3(-1, 0, 0), 0.25)
	b.add({}, Vector3(1, 0, 0), 0.75)
	b.set_mode(mode)
	b.set_humans(humans)
	b.legs_on = false
	bouts.append(b)
	return b


## A task that logs its visits.
class Probe:
	extends BattleText.Task
	var log: Array
	var name := ""
	var kids := []                         # [Probe, prio] made in its first step

	func _init(l: Array, n: String) -> void:
		log = l
		name = n

	func init(_bt: BattleText) -> void:
		log.append(name + ".init")

	func step(bt: BattleText) -> void:
		log.append(name)
		for k in kids:
			bt.spawn(k[0], k[1])
		kids = []


func _text() -> BattleText:
	var b := _pair(1)
	return BattleText.new(b.vm, b.round.fighters)


func _scheduler() -> void:
	var bt := _text()
	var log := []
	var a := Probe.new(log, "a")
	var c := Probe.new(log, "c")
	bt.create(bt.root, a)
	bt.create(bt.root, c, 5)
	var low := Probe.new(log, "a2")
	var high := Probe.new(log, "a1")
	a.kids = [[low, 9], [high, 3]]
	bt.step()
	check(log == ["a.init", "a", "a1.init", "a1", "a2.init", "a2", "c.init", "c"],
		"children by priority after their parent, visited in its frame: %s" % [log])
	check(high.index == 1 and low.index == 0 and a.children == 2, "+0x33 the parent's count at the creation")
	# sleep: +0x25 = 5 with the counter 2: two visits skipped, the third runs
	log.clear()
	var s := Probe.new(log, "s")
	bt.create(bt.root, s)
	s.end = BattleText.SLEEP
	s.counter = 2
	for i in 3:
		bt.step()
	check(log.count("s.init") == 1 and log.count("s") == 1, "asleep two visits: %s" % [log])
	# the timed end: 3 visits
	var t := Probe.new([], "t")
	bt.create(bt.root, t)
	t.end = BattleText.END_TIMED
	t.counter = 3
	for i in 3:
		check(not t.dead, "timed task alive before its visit %d" % i)
		bt.step()
	check(t.dead, "the timed end at the counter's 0")
	# the subtree ends with its root; the parent's count
	var n := a.children
	bt.kill(high)
	check(high.dead and a.children == n - 1, "a killed task leaves its parent's count")
	bt.kill(a)
	bt.step()
	check(low.dead and not bt.tasks.has(a) and not bt.tasks.has(low), "a subtree ends with its root")
	# the orphan end
	var o := Probe.new([], "o")
	bt.create(bt.root, o)
	o.end = BattleText.END_ORPHAN
	bt.step()
	check(o.dead, "the orphan end without children")
	# the dying state
	var d := Probe.new([], "d")
	bt.create(bt.root, d)
	bt.step()
	d.state = BattleText.DYING
	bt.step()
	check(d.dead, "the dying state ends at the next visit")


func _uvs() -> void:
	var g := BattleText.sprite_uvs(true, 5, 0)
	check(g[0].is_equal_approx(Vector2(0.25, 0.25)) and g[3].is_equal_approx(Vector2(0.5, 0.5)), "grid cell 5: %s" % [g])
	var m := BattleText.sprite_uvs(false, 0, 1)
	check(m[0] == Vector2(1, 0) and m[1] == Vector2(0, 0) and m[2] == Vector2(1, 1), "order 1 mirrors across: %s" % [m])
	var v := BattleText.sprite_uvs(false, 0, 3)
	check(v[0] == Vector2(1, 1) and v[3] == Vector2(0, 0), "order 3 turns it round: %s" % [v])


func _letters() -> void:
	var l := BattleText.LetterTask.split_letters("D$l4RA$l7W")
	check(l == ["D", "$l4R", "A", "$l7W"], "the letters keep their kerning codes: %s" % [l])
	check(BattleText.LetterTask.split_letters("$l3/1A") == ["$l3/1", "A"], "a code before a digit")


func _codes() -> void:
	var f := SysFont.new()
	var st := SysFont.State.new()
	f.apply(st, "$l$P1#c%C#z$b2$p3", [8, Color(1, 0.5, 0.25, 0.75), 2.0, 3.0])
	check(st.font == SysFont.LARGE and st.prop and st.code == 8 and st.blend == 2 and st.priority == 3,
		"codes: font, pitch, palette, blend, priority")
	check(st.colour.is_equal_approx(Color(1, 0.5, 0.25, 0.75)) and st.scale == Vector2(2, 3), "codes: colour, scale")
	f.apply(st, "$m")
	check(st.font == SysFont.MEDIUM and st.scale == Vector2.ONE, "a font change resets the scale")
	f.apply(st, "#c#C", [3, -1])
	check(st.code == 3 and st.colour == Color(1, 1, 1, 1), "#C -1 is white")
	f.apply(st, "$p0")
	check(st.priority == SysFont.PRIORITY, "$p0 is the default priority")
	st.pen = Vector2(100, 0)
	f.apply(st, "$l12/$X40/")
	check(st.font == SysFont.MEDIUM and is_equal_approx(st.pen.x, 40.0), "$l with a number moves the pen, $X sets it")
	st.reset()
	check(st.font == SysFont.SMALL and st.pen == Vector2(SysFont.PEN_X, 0) and st.priority == SysFont.PRIORITY, "the reset")
	check(SysFont.rgbaq(Color(1.5, 2.5, 0.5, 0.25), 0) == Color(1.5, 255.0 / 128.0, 0.5, 1.0), "RGBAQ clamps, alpha 1 under blend 0")
	check(SysFont._number("3/1", 0) == [3.0, 2], "a literal number, its slash eaten")
	# FUN_0011ca28's tenth is 0x3dcccccc and its steps are the EE's: "0.5" is 0x3effffff
	var half: Array = SysFont._number("0.5/", 0)
	check(half[0] == VuTrig.word(0x3effffff) and half[1] == 4 and SysFont._number("-0.5", 0)[0] == half[0], "\"0.5\" is %.9f, below 0 too" % half[0])
	var neg: Array = SysFont._number("-2.5x", 0)
	check(neg[0] == VuTrig.word(0xc01fffff) and neg[1] == 4, "\"-2.5\" goes away from 0: %.9f" % neg[0])
	check(SysFont._number("0.12345678912/", 0)[1] == 14, "the decimals past the seventh are skipped")


## The round call in mode 1 round 1: the system sound 0 now, the number 0x24 frames on, 0xe 80 frames on; the task asleep 9
## visits; FIGHT!! from its frame 61; everything gone by frame 300.
func _round_call() -> void:
	var b := _pair(1)
	var bt := BattleText.new(b.vm, b.round.fighters)
	bt.round_call()
	check(bt.sounds == [Vector3i(BattleText.SOUND_SYSTEM, 0, 0), Vector3i(BattleText.SOUND_NUMBER, 1, 0x24),
		Vector3i(BattleText.SOUND_SYSTEM, 0xe, 80)], "the round call's sounds: %s" % [bt.sounds])
	var r: BattleText.RoundTask = bt.tasks[0]
	check(r.kind == 1 and r.counter == 9, "BATTLE 1 asleep 9 visits")
	var inited := -1
	var fight := -1
	var empty := -1
	for frame in 400:
		bt.step()
		if inited < 0 and r.inited:
			inited = frame
		if fight < 0 and bt.tasks.any(func(t): return t is BattleText.FightTask):
			fight = frame
		if bt.tasks.is_empty():
			empty = frame
			break
	check(inited == 9, "the round task's init at its 10th visit: %d" % inited)
	check(fight == 9 + 60, "FIGHT!! when its time passes 60 (1 at its init's visit): %d" % fight)
	check(empty > fight and empty < 300, "the round call's tasks end: %d" % empty)


func _final_round() -> void:
	var b := _pair(1)
	for f in b.round.fighters:
		b.m.w32(f + RoundFlow.NEEDED, 2)
		b.m.w16(f + RoundFlow.WINS, 1)
	var bt := BattleText.new(b.vm, b.round.fighters)
	check(bt.final_round(), "both one win short: the final round")
	bt.round_call()
	check(bt.sounds[0] == Vector3i(BattleText.SOUND_SYSTEM, BattleText.ROUND_SOUND_FINAL, 0) and bt.sounds.size() == 2,
		"the final round's sound 0xc, no number: %s" % [bt.sounds])
	b.set_mode(8)
	check(not bt.final_round(), "mode 8 has no final round")
	b.set_mode(1)
	b.m.w8(MotionVM.g(BattleText.G_EXTRA), 1)
	bt.sounds.clear()
	bt.round_call()
	check(bt.sounds[0].y == BattleText.ROUND_SOUND_EXTRA, "the extra battle's sound 0x33")


func _ko() -> void:
	var b := _pair(1)
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_COPY), 1)
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE), 3)
	var bt := BattleText.new(b.vm, b.round.fighters)
	bt.ko_text()
	bt.step()
	var ks := bt.take_sounds()
	check(ks == [Vector3i(BattleText.SOUND_SYSTEM, 0xf, 0)], "K.O.'s system sound 0xf: %s" % [ks])
	var banner := -1
	var life := 0
	for frame in 400:
		bt.step()
		life = frame + 2
		if banner < 0 and bt.tasks.any(func(t): return t is BattleText.Banner):
			banner = frame + 1
		if bt.tasks.is_empty():
			break
	check(banner == 12, "the banner when its time passes 12: %d" % banner)
	check(life == BattleText.KO_LIFE, "the K.O. task lives 300 visits: %d" % life)
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_COPY), 5)
	bt.ko_text()
	bt.step()
	ks = bt.take_sounds()
	check(ks == [Vector3i(BattleText.SOUND_NARRATOR, 5, 0)], "result 5: the narrator's line 5: %s" % [ks])


func _results() -> void:
	var cases := [
		# [no human start, human fighter, winner, result, sounds expected]
		[0, P1, 0, 1, [Vector3i(BattleText.SOUND_SYSTEM, RoundFlow.RESULT_WIN_SOUND, 0)], "YOU WIN"],
		[0, P1, 1, 1, [Vector3i(BattleText.SOUND_SYSTEM, RoundFlow.RESULT_LOSE_SOUND, 0)], "YOU LOSE"],
		[1, P1, 1, 1, [Vector3i(BattleText.SOUND_OWN, 1, RoundFlow.RESULT_VOICE_ENTRY)], "WINS"],
		[0, P1, 0, 0xb, [Vector3i(BattleText.SOUND_SYSTEM, BattleText.DRAW_SOUND, 0)], "DRAW"],
	]
	for c in cases:
		var b := _pair(1)
		b.m.w8(MotionVM.g(RoundFlow.G_NO_HUMAN_START), c[0])
		b.m.w32(MotionVM.g(MotionVM.G_HUMAN), c[1])
		b.m.w8(MotionVM.g(RoundFlow.G_WINNER), c[2])
		b.m.w16(MotionVM.g(RoundFlow.G_RESULT), c[3])
		b.m.w32(MotionVM.g(RoundFlow.G_PHASE), 5)
		var bt := BattleText.new(b.vm, b.round.fighters)
		bt.result()
		bt.step()
		var rs := bt.take_sounds()
		check(rs == c[4], "%s's sounds: %s" % [c[5], rs])
		var first := -1
		var late := -1
		for frame in 120:
			bt.step()
			if first < 0 and bt.tasks.any(func(t): return t is BattleText.Banner):
				first = frame + 1
			if late < 0 and bt.take_sounds().has(Vector3i(BattleText.SOUND_SYSTEM, BattleText.RESULT_LATE_SOUND, 0)):
				late = frame + 1
		if c[5] == "DRAW":
			check(first == 12, "the DRAW letters' first banner at 12: %d" % first)
			check(bt.tasks.filter(func(t): return t is BattleText.Banner).size() == 4, "the DRAW letters' four banners")
		else:
			check(first == 24, "%s's banner when the result task's time passes 24: %d" % [c[5], first])
		check(late == (52 if c[5] == "WINS" else -1), "%s's late 0x18 in the task's 53rd visit: %d" % [c[5], late])
		b.m.w32(MotionVM.g(RoundFlow.G_PHASE), 10)
		bt.step()
		bt.step()
		check(bt.tasks.is_empty(), "%s: the result task ends out of phase 5" % c[5])


## FUN_001f0b20: the winner's name in "<NAME> WINS" is the profile record's hand-kerned one; an id without a record kerns its
## roster name (regression: the port kerned the roster's name for every fighter).
func _profile_name() -> void:
	var sf := SysFont.new()
	sf.names = ["", "AB$l2C$l3DE"]
	check(sf.profile_name(1, "ABCDE") == "AB$l2C$l3DE", "id 1: the record's hand-kerned name")
	check(sf.profile_name(0, "XYZ") == "XYZ" and sf.profile_name(0x60, "LEGEND") == "LEGEND",
			"no record: the fallback, kerned (an unloaded font keeps it as it is)")
	var b := _pair(1)
	b.m.w8(MotionVM.g(RoundFlow.G_NO_HUMAN_START), 1)
	b.m.w32(MotionVM.g(MotionVM.G_HUMAN), P1)
	b.m.w8(MotionVM.g(RoundFlow.G_WINNER), 1)
	b.m.w16(MotionVM.g(RoundFlow.G_RESULT), 1)
	b.m.w32(MotionVM.g(RoundFlow.G_PHASE), 5)
	var id := b.m.s16(b.round.fighters[1] + MotionVM.F_ID)
	sf.names.resize(SysFont.PROFILE_IDS)
	sf.names.fill("")
	sf.names[id] = "N$l2AME"
	var bt := BattleText.new(b.vm, b.round.fighters, sf)
	bt.result()
	bt.step()
	var w := bt.tasks.filter(func(t): return t is BattleText.WinnerTask)
	check(w.size() == 1 and str(w[0].text).begins_with("N$l2AME "), "the winner's banner text from the record: %s"
			% [w.map(func(t): return t.text)])


func _order() -> void:
	var bt := _text()
	bt.draws = [{text = {priority = 3, id = 0}}, {sprite = {id = 1}}, {text = {priority = 2, id = 2}}, {text = {priority = 2, id = 3}},
			{sprite = {id = 4}}, {tri = {id = 5}}]
	var ids := bt.ordered().map(func(d): return d.text.id if d.has("text") else (d.sprite.id if d.has("sprite") else d.tri.id))
	# regression: the port drew the sprites behind the texts [H]; their entry 0x1ffe is above the texts' 0x1ff3 .. 0x1ff6
	check(ids == [5, 3, 2, 0, 4, 1], "triangles, priority 2 (the later first), 3, then the sprites (the later first): %s" % [ids])


## RoundFlow: phase 1's frame 0 calls the round (not in mode 7), phase 3's frame 0 the K.O. text, the sounds reach `keyons`.
func _round_hooks() -> void:
	var b := _pair(1)
	var r := b.round
	r.set_phase(1)
	r.step()
	check(r.system_ids() == [0, 0xe] and r.keyons.has(Vector3i(RoundFlow.KEY_ENTRY, 2, 0x24)),
		"the round call's key-ons: %s" % [r.keyons])
	var d := _pair(7)
	d.round.set_phase(1)
	d.round.step()
	check(d.round.keyons.is_empty() and d.round.text.tasks.is_empty(), "no round call in mode 7")
	r.set_phase(3)
	b.m.w32(MotionVM.g(RoundFlow.G_RESULT_COPY), 4)
	r.step()
	check(r.system_ids() == [0x12], "TIME'S UP's sound: %s" % [r.system_ids()])


func _kerning() -> void:
	var f := SysFont.shared()
	if not f.ok:
		print("skip: no sys_font.glb (make import)")
		return
	check(f.kern("BATTLE 1") == "B$l3A$l12TT$l2L$l4E 1", "BATTLE 1: %s" % f.kern("BATTLE 1"))
	check(f.kern("FIGHT!!") == "FIGH$l3T!!", "FIGHT!!: %s" % f.kern("FIGHT!!"))
	check(f.kern("DRAW") == "D$l4RA$l7W", "DRAW: %s" % f.kern("DRAW"))
	var b := _pair(1)
	var bt := BattleText.new(b.vm, b.round.fighters, f)
	bt.round_call()
	var drawn := false
	for frame in 40:
		bt.step()
		drawn = drawn or bt.draws.any(func(d): return d.has("text") and d.text.quads.size() > 0)
	check(drawn, "the round call draws its text")
	bt.clear()


## Regression: the round task keeps its child plate (+0x74), whose parent is the round task: a cycle that leaked every bout's
## texts.  An ended task and `clear` (Bout.dispose) drop the links, so the texts free with their owner.
func _links() -> void:
	var b := _pair(1)
	var bt := BattleText.new(b.vm, b.round.fighters)
	bt.round_call()
	for frame in 12:
		bt.step()
	var round_task := bt.tasks[0]
	check(round_task is BattleText.RoundTask and (round_task as BattleText.RoundTask).plate != null, "the round task made its plate")
	var w: WeakRef = weakref(round_task)
	var wb: WeakRef = weakref(bt)
	round_task = null
	bt.clear()
	bt = null
	check(wb.get_ref() == null and w.get_ref() == null, "the texts and the round task free once cleared")
	var c := BattleText.new(b.vm, b.round.fighters)
	var parent := BattleText.Task.new()
	var child := BattleText.Task.new()
	c.create(c.root, parent)
	c.create(parent, child)
	c.kill(parent)
	check(parent.parent == null and child.parent == null, "a killed subtree drops its parent links")


## NEW CHALLENGER!! (BattleText.ChallengerBanner, FUN_001f7f30 / FUN_001f8038 / FUN_001f8240): the side from the incumbent, the
## life by the scene, the ribbon's reach in 48 frames, the text's slide to the centre in 18, four subtractive triangles from the
## challenger's edge, the text at priority 4 blinking between the palettes 0xe and 7 every 4 frames.
## SC3_CHALLENGER_CAPTURE=<work/captures/challenger1.json>: the task's words at the visits read, counted by its life +0x26.
const BANNER_WORDS := {0x90: "reach_t", 0x94: "slide", 0xa0: "x0", 0xac: "reach", 0xb0: "offset", 0xb4: "near_h", 0xb8: "far_h", 0xbc: "sweep",
	0xc0: "far", 0xc4: "width", 0xcc: "trail", 0xd0: "last_t", 0xd4: "x", 0xd8: "wave", 0xdc: "pulse", 0xe4: "seconds"}
const BANNER_TOL := 1e-5                  # of the word: the EE's chopped sums and its exp / log, under 0.01 pixel


func _challenger_capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var bt := BattleText.new(null)
	var side := 1 if (cap.frames[0][1] as String).hex_decode().decode_float(0xa0) > 0.0 else 0
	var a := bt.challenger_banner(BattleText.ChallengerBanner.SELECT_SCENE, side ^ 1)
	var visits := 0
	var equal := 0
	for r in cap.frames:
		var b := (r[1] as String).hex_decode()
		var at := BattleText.ChallengerBanner.LIFE_SELECT - b.decode_u16(0x26)
		while visits < at:
			bt.step()
			visits += 1
		var off := PackedStringArray()
		for o in BANNER_WORDS:
			var want := b.decode_float(o)
			var got: float = a.get(BANNER_WORDS[o])
			if absf(got - want) > maxf(absf(want), 1.0) * BANNER_TOL:
				off.append("%s %s for %s" % [BANNER_WORDS[o], got, want])
		check(off.is_empty(), "the challenger's text at visit %d: %s" % [at, ", ".join(off)])
		equal += int(off.is_empty())
	print("%s: %d of %d visits equal, the last %d" % [path.get_file(), equal, cap.frames.size(), visits])


func _challenger() -> void:
	var bt := BattleText.new(null)
	var a := bt.challenger_banner(0xb, 0)
	bt.step()
	check(a.side == 1 and a.x0 == 640.0 and a.counter == BattleText.ChallengerBanner.LIFE_SELECT - 1, "incumbent 0: from the right, 180 visits on the select")
	check(a.x > 320.0 and a.reach_t > 0.0 and a.trail == a.x, "it slides in from the right (%s)" % a.x)
	var tris := bt.draws.filter(func(d): return d.has("tri"))
	check(tris.size() == 4 and tris.all(func(d): return d.tri.blend == SysFont.BLEND_SUB), "four subtractive triangles")
	check(tris[0].tri.points[0] == Vector2(640, BattleText.ChallengerBanner.Y - a.near_h), "from the challenger's edge")
	var runs := bt.draws.filter(func(d): return d.has("text"))
	check(runs.all(func(d): return d.text.priority == 4), "the text at priority 4")
	var ordered := bt.ordered()
	check(ordered.is_empty() or ordered[0].has("tri"), "the ribbon before the text")
	for _i in 17:
		bt.step()
	check(is_equal_approx(a.slide, 1.0) and absf(a.x - 320.0) < 1e-3, "the text at the centre after 18 frames (%s)" % a.x)
	for _i in 30:
		bt.step()
	check(a.reach_t < 1.0 and a.reach_t > 0.9999999, "48 steps of the float 1/48 stay just under 1 (%s)" % a.reach_t)
	bt.step()
	check(a.reach == 960.0 and is_equal_approx(a.far, 1.0) and is_equal_approx(a.far_h, 26.0), "the ribbon's full reach at the 49th")
	var n := 49
	while not a.dead and n < 400:
		bt.step()
		n += 1
	check(n == BattleText.ChallengerBanner.LIFE_SELECT, "it lives 180 visits on the select (%d)" % n)
	var c := BattleText.new(null)
	var d := c.challenger_banner(8, 1)
	c.step()
	check(d.side == 0 and d.x0 == 0.0 and d.x < 320.0 and d.counter == BattleText.ChallengerBanner.LIFE - 1, "incumbent 1: from the left, 1200 visits")
	check(BattleText.new(null).challenger_banner(8, -1).side == 1, "no incumbent (-1 ^ 1 = -2): the right")
	if not SysFont.shared().ok:
		print("challenger text checks skipped (run make import)")
		return
	var pals := []
	for _i in 8:
		c.step()
		pals.append(c.st.code)
	check(pals.has(7) and pals.has(0xe), "the palettes 7 and 0xe by the blink (%s)" % [pals])

