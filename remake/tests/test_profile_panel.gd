extends SceneTree
## Tests of remake/engine/profile_panel.gd (ProfilePanel: the attract's PROFILE / PROFILEK tasks, A10 FUN_001ebcb0 / FUN_001ebdc0
## / FUN_001ec3b8, docs/09 9.1 "The PROFILE panel") and of its schedule in remake/engine/attract_director.gd.
##
##   godot --headless --path remake --script res://tests/test_profile_panel.gd
##
## Without assets: the profile index FUN_001b1a80 (the ids up to the fighter's, 10 only below the table's first); the slides'
## states against the save states' counters (the creation frame's update, 44 updates in, the hold, the slide out at update 369
## (0.82, 0.235, 0) and the death); PROFILE's name, line and rows at their places (English: x 192 and the small font) and their
## slide; PROFILEK's record name, fighter name, line in the rank's colour, boxes, "Lv. n", wins, medal, trophy and Diagram; the
## director's tasks (P2 at phase 2's frame 480 for 300, P1 at phase 5's frame 0 for 600, PROFILEK only with the Legend rank and
## +0x22c6 1, forgotten at phase 1's frame 0) and Bout.attract_sides.  Without select/text_bank.glb the texts are the test's own
## (the game's strings are its executable's).

var failures := 0


func _initialize() -> void:
	if not TextBank.shared().ok:          # a clone without assets: without a bank PROFILE's values are empty, no rows
		TextBank.swap(_bank())
	_index()
	_slides()
	_profile_layout()
	_profilek_layout()
	_director()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## A bank of the test's own: the labels and "Lv." as the port's fallbacks, every other text a name of its index.
static func _bank() -> TextBank:
	var texts := range(0x220).map(func(i: int) -> String: return "T%d" % i)
	for e in ProfilePanel.LABELS + [ProfilePanel.K_LV]:
		texts[e[0] - TextBank.ID_BASE] = e[1]
	var bank := TextBank.new()
	bank.set_data({"ja": texts, "en": texts})
	return bank


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A font of 10-pixel cells and advances, its three faces alike (tests/test_legend_load.gd's).
static func _font() -> SysFont:
	var rects := []
	var widths := []
	for c in 256:
		rects.append_array([0, 0, 1, 1])
		widths.append_array([0, 10])
	var d := {cell = [10, 12], rects = rects, widths = widths}
	var f := SysFont.new()
	f.set_data([], [d, d, d])
	return f


## FUN_001b1a80: the count of the table's ids from 0 to the fighter's less 1, 10 only when that is negative.
func _index() -> void:
	var got := []
	for id in [0, 1, 2, 9, 10, 11, 36, 37, 48, 50]:
		got.append(ProfilePanel.index_of(id))
	check(got == [10, 0, 1, 8, 8, 9, 24, 25, 26, 26], "the profile index by id (%s)" % [got])


## The update count +0x58 and the hold +0x5c the save states show (state 798: 172 / 172 at the phase timer 651, the task made at
## 480), the slide out (state 1003: update 369) and the death once all three are 0.
func _slides() -> void:
	var p := ProfilePanel.new(9, 300)
	check(p.state == ProfilePanel.START and p.draws(_font()).is_empty(), "made in state 0, nothing drawn before its update")
	p.step()
	check(p.state == ProfilePanel.SLIDE_IN and p.count == 1 and p.a == EeMem.f(0.03) and p.b == 0.0, "the first update slides a")
	var full := -1
	while p.state == ProfilePanel.SLIDE_IN and p.count < 100:
		p.step()
		if p.state == ProfilePanel.HOLD and full < 0:
			full = p.count
	check(full == 44 and p.a == 1.0 and p.b == 1.0 and p.c == 1.0, "all three in after 44 updates (%d)" % full)
	while p.count < 172:
		p.step()
	check(p.state == ProfilePanel.HOLD and p.hold == 172, "update 172: the hold 172 (state 798: %d)" % p.hold)
	while p.count < 369:
		p.step()
	check(p.state == ProfilePanel.SLIDE_OUT and absf(p.a - 0.82) < 1e-5 and absf(p.b - 0.235) < 1e-5 and p.c == 0.0,
			"update 369: sliding out at (0.82, 0.235, 0) (state 1003: %s)" % [[p.a, p.b, p.c]])
	while not p.dead and p.count < 500:
		p.step()
	check(p.dead and p.count == 397 and p.draws(_font()).is_empty(), "dead at update 397 (%d), nothing drawn" % p.count)
	var n := p.count
	p.step()
	check(p.count == n, "a dead task does not update")


static func _texts(d: Array) -> Array:
	return d.filter(func(e: Dictionary) -> bool: return e.has("text") and not e.text.quads.is_empty())


static func _at(e: Dictionary) -> Vector2:
	return e.text.quads[0][0].position


## The pen x of `t` right-aligned on x with the panel's formats before it (FUN_00191018).
static func _right(f: SysFont, x: float, fmt: String, args: Array, t: String) -> float:
	var st := SysFont.State.new()
	f.apply(st, "#C", [ProfilePanel.GREY])
	f.apply(st, ProfilePanel.SETUP, ProfilePanel.SETUP_ARGS)
	f.apply(st, fmt, args)
	return x - f.advance(st, t).x


func _profile_layout() -> void:
	var f := _font()
	var p := ProfilePanel.new(9, 300)
	while p.state != ProfilePanel.HOLD:
		p.step()
	var d := p.draws(f)
	var t := _texts(d)
	var bank := TextBank.shared()
	var name := f.kern(ProfilePanel.fighter_name(9))
	var cw := ProfilePanel.colour_word(ProfilePanel.TINT, 1.0)
	check(cw == 0xffffffff, "the tint (1, 1, 1.15) at 1 is white (%x)" % cw)
	check(_at(t[0]) == Vector2(_right(f, 320.0, ProfilePanel.NAME_FMT, [cw], name), 232.0),
			"the name right-aligned on (320, 232) (%s)" % _at(t[0]))
	var reading := bank.text(ProfilePanel.READING + ProfilePanel.TEXT_STEP * ProfilePanel.index_of(9), "")
	var rows := t.slice(1 if reading == "" else 2)
	check(rows.size() == 6, "three labels and three values (%d)" % rows.size())
	var at := rows.map(_at)
	check(at == [Vector2(32, 296), Vector2(32, 328), Vector2(32, 360), Vector2(192, 296), Vector2(192, 328), Vector2(192, 360)],
			"the labels at x 32, the values at x 192 (English), rows 296 / 328 / 360 (%s)" % [at])
	var tris := d.filter(func(e: Dictionary) -> bool: return e.has("tri"))
	check(tris.size() == 4, "the line: its outline and itself, two triangles each (%d)" % tris.size())
	if tris.size() == 4:
		check(tris[0].tri.points[0] == Vector2(-1, 263) and tris[0].tri.colors[0] == LegendNameEntry._box_colour(0xff404040)
				and tris[2].tri.points[0] == Vector2(0, 264) and tris[2].tri.points[2] == Vector2(320, 266)
				and tris[2].tri.colors[0] == Color(1, 1, 1, 1), "the outline (1 out, grey 0x40) under the line 320 x 2 at (0, 264)")
	var jp := ProfilePanel.new(9, 300, false, 0, {}, 0)
	while jp.state != ProfilePanel.HOLD:
		jp.step()
	var jt := _texts(jp.draws(f))
	check(_at(jt[-1]).x == 128.0, "with the language 0 the values at x 128 (%s)" % _at(jt[-1]))
	var s := ProfilePanel.new(9, 300)
	s.step()                                                 # a 0.03, b and c 0
	var st := _texts(s.draws(f))
	var xa := EeMem.f(EeMem.f(1.0 - EeMem.f(0.03)) * -320.0)
	check(is_equal_approx(_at(st[0]).x, _right(f, EeMem.f(xa + 320.0), ProfilePanel.NAME_FMT,
			[ProfilePanel.colour_word(ProfilePanel.TINT, s.a)], name)), "the name slides in from 320 (1 - a) left")
	var rs := st.slice(st.size() - 6)
	check(_at(rs[0]).x == 32.0 - 160.0 and _at(rs[3]).x == 192.0 - 32.0, "b and c at 0: the labels 160 and the values 32 left")
	check(rs[0].text.modulate.a == 0.0 and st[0].text.modulate.a > 0.0, "the rows' alphas are b / c (0), the name's a")


func _profilek_layout() -> void:
	var f := _font()
	var rec := {"id": 9, "name": "PLAYER", "lv": 12, "wins": 7, "stats": PackedByteArray([100, 50, 20, 10])}
	var p := ProfilePanel.new(9, 600, true, 2, rec)
	check(p.sprites().is_empty() and not p.diagram_shown(), "no children before its first update")
	while p.state != ProfilePanel.HOLD:
		p.step()
	var d := p.draws(f)
	var t := _texts(d)
	var cw := ProfilePanel.colour_word(ProfilePanel.TINT, 1.0)
	check(_at(t[0]) == Vector2(_right(f, 320.0, ProfilePanel.K_NAME_FMT, [cw], f.kern("PLAYER")), 232.0)
			and t[0].text.palette == 14, "the record's name right-aligned on (320, 232), colour code 14")
	check(_at(t[1]) == Vector2(_right(f, 320.0, ProfilePanel.K_FIGHTER_FMT, [cw], ProfilePanel.fighter_name(9)), 274.0)
			and t[1].text.palette == 0, "the fighter's name at y 274, code 0")
	check(_at(t[2]) == Vector2(96, 312) and t[2].text.quads.size() == "Lv.12".length(), "Lv. 12 at (96, 312)")
	check(_at(t[3]) == Vector2(88, 360) and t[3].text.quads.size() == 1, "the wins 7 at (88, 360)")
	var labels := ResultsScreen.diagram_texts(f, Vector2(512, 320), rec.stats, 0.75)
	check(d.slice(d.size() - labels.size()) == labels, "then the Diagram's texts at (512, 320), scale 0.75")
	var tris := d.filter(func(e: Dictionary) -> bool: return e.has("tri"))
	check(tris.size() == 4 and tris[2].tri.colors[0] == LegendNameEntry._box_colour(ProfilePanel.colour_word(Color(0.25, 0.25, 1.0), 1.0)),
			"the line in rank 2's blue")
	check(p.boxes(f).size() == 2 * 3 * 2, "two slanted boxes of three quads (%d triangles)" % p.boxes(f).size())
	var sp := p.sprites()
	check(sp.size() == 2 and sp[0].index == 5 and sp[0].at == Vector2(64, 328) and sp[0].half == Vector2(16, 32)
			and sp[1].hud == RankingView.trophy_of(7) and sp[1].at == Vector2(64, 372), "rank 2's medal 5 and 7 wins' trophy (%s)" % [sp])
	check(p.diagram_shown() and p.diagram_at() == Vector2(512, 320) and p.stats() == rec.stats, "the Diagram in place")
	var none := ProfilePanel.new(9, 600, true, 1, {"name": "X", "lv": 1, "wins": 0})
	none.step()
	var nd := none.draws(f)
	var own := nd.slice(0, nd.size() - ResultsScreen.diagram_texts(f, none.diagram_at(), none.stats(), 0.75).size())
	check(none.sprites().size() == 1 and none.sprites()[0].index == 4 and none.boxes(f).size() == 6
			and _texts(own).size() == 3, "rank 1, no wins: medal 4, one box, no trophy nor count")
	check(none.diagram_at().x == EeMem.f(EeMem.f(1.0 * 320.0) + 512.0), "c at 0: the Diagram 320 right")
	for r in [[3, 6], [4, 7], [0, 7]]:
		var q := ProfilePanel.new(9, 1, true, r[0], {})
		q.step()
		check(q.sprites()[0].index == r[1], "rank %d: medal %d" % r)


func _vm() -> MotionVM:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.P2, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x424a90 - 0x419c80)
	var vm := MotionVM.new(m)
	return vm


func _at_frame(vm: MotionVM, d: AttractDirector, phase: int, t: int) -> void:
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE), phase)
	vm.m.w32(MotionVM.g(RoundFlow.G_PHASE_TIME), t)
	d.step()


func _director() -> void:
	var vm := _vm()
	var d := AttractDirector.new(vm)
	vm.m.w16(MotionVM.P1 + MotionVM.F_ID, 9)
	vm.m.w16(MotionVM.P2 + MotionVM.F_ID, 3)
	vm.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 2)
	vm.m.w8(MotionVM.P1 + 0x22c6, 1)
	vm.m.w8(MotionVM.P2 + 0x22c6, 2)
	vm.m.w8(MotionVM.g(RoundFlow.G_LEGEND_RANK), 2)
	d.legend_record = {"name": "PLAYER", "lv": 3, "wins": 1}
	_at_frame(vm, d, 2, 479)
	check(d.panel == null, "nothing before phase 2's frame 480")
	_at_frame(vm, d, 2, 480)
	check(d.panel and d.panel.id == 3 and not d.panel.legend and d.panel.hold == 300 and d.panel.count == 1,
			"frame 480: P2's PROFILE for 300 (its +0x22c6 2), updated in the frame that makes it")
	for t in range(481, 652):
		_at_frame(vm, d, 2, t)
	check(d.panel and d.panel.count == 172 and d.panel.hold == 172, "the phase timer 651: updates 172, hold 172 (state 798)")
	for t in range(652, 1100):
		_at_frame(vm, d, 2, t)
	check(d.panel == null, "the director forgets it once dead")
	_at_frame(vm, d, 2, 480)
	var old := d.panel
	_at_frame(vm, d, 5, 0)
	check(d.panel and d.panel != old and d.panel.id == 9 and d.panel.legend and d.panel.rank == 2 and d.panel.hold == 600
			and d.panel.record.name == "PLAYER", "phase 5's frame 0: the earlier killed, P1's PROFILEK for 600 with the record")
	_at_frame(vm, d, 1, 0)
	check(d.panel == null, "phase 1's frame 0 forgets the task")
	vm.m.w8(MotionVM.g(RoundFlow.G_LEGEND_RANK), 0)
	_at_frame(vm, d, 5, 0)
	check(d.panel and not d.panel.legend and d.panel.record.is_empty(), "no Legend rank: P1's PROFILE")
	vm.m.w8(MotionVM.g(RoundFlow.G_SPECIAL), 0)
	_at_frame(vm, d, 1, 0)
	check(d.panel != null, "outside the demo the director (and its child) stand still")
	# Bout.attract_sides: FUN_001b16c0's 1 / 2 and the boss bout's rank and record
	var b := Bout.new()
	b.attract_sides(3, {"name": "R"})
	check(b.m.u8(b.round.fighters[0] + 0x22c6) == 1 and b.m.u8(b.round.fighters[1] + 0x22c6) == 2
			and b.vm.gs8(RoundFlow.G_LEGEND_RANK) == 3 and b.director.legend_record.name == "R", "Bout.attract_sides")
	b.dispose()
