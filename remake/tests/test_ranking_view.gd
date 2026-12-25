extends SceneTree
## Tests of remake/game/ranking_view.gd (RankingView: the ranking screen's sprites and texts, docs/03 2.4 "The ranking screen")
## and the panorama of remake/game/title_view.gd.
##
##   godot --headless --path remake --script res://tests/test_ranking_view.gd
##
## Without assets: the face map FUN_00284628, the trophies FUN_002da6a0, the places' suffixes, the schedule (three rows 18 frames
## apart, then one each 75 at 40), the set-up's two sprites, a row's slide (60 frames to the face at x 120), its rest, its moves
## (2 px a frame after FUN_0035c728's rounding, snapping on the next slot), the third slot's fade (7 a frame) and death, the
## children placed from the row (band, line, trophy at 0.9), the flare's quadrants and the glare from the child's frame 60,
## the page's last three rows resting on slots 0 .. 2, the LIFO order.  With SC3_B03_IMAGE: the slot tables 0x4d5cd0 / 0x4d5bd8,
## the formats, the suffixes, the name scale 0x4d5cb8 and the usage page's fallback ids 0x4d5d18.  With the assets
## (make import): the sheet's 65 sprites have the sizes of `sprite_size`, the HUD's trophies 32 x 64, the texts draw, and a
## stage's panorama drives the title view's camera from its track's keys, on a moving stage as the game's.

const MOVING := 2                                    # the stage code of 0040
const MOVING_EYES := {1: Vector3(-0.0139856, 1.5, -3.8530784), 55: Vector3(0.2964773, 1.500826, -3.8182619), 898: Vector3(3.3889115, 2.784936, 0.1686966)}

var failures := 0


func _initialize() -> void:
	_tables()
	_setup()
	_slide_and_rest()
	_moves_and_death()
	_children()
	_page_end()
	_image()
	_assets()
	await process_frame                                # the root enters the tree after _initialize returns
	_panorama()
	_arcade()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _view(page := 5) -> RankingView:
	var v := RankingView.new(page, Rankings.new(), false)
	root.add_child(v)
	return v


func _drop(v: RankingView) -> void:
	root.remove_child(v)
	v.free()


func _rows(v: RankingView) -> Array:
	return v.sprites.filter(func(s: RankingView.Spr) -> bool: return s.row)


func _tables() -> void:
	check(RankingView.face_of(1, 0) == 0 and RankingView.face_of(1, 1) == 27 and RankingView.face_of(0x30, 2) == 26
			and RankingView.face_of(0x24, 0) == 24 and RankingView.face_of(0x19, 0) == 0x12 and RankingView.face_of(0x1e, 3) == 21 + 27,
			"FUN_00284628: the id's face, + 27 for an odd k, 0x12 for an unknown id")
	var tro := [[0, 6], [2, 6], [3, 7], [4, 7], [5, 8], [9, 8], [10, 9], [24, 9], [25, 10], [49, 10], [50, 11], [99, 11], [100, 12], [999, 12]]
	check(tro.all(func(t: Array) -> bool: return RankingView.trophy_of(t[0]) == t[1]), "FUN_002da6a0: the trophy by the wins")
	var suf := [[0, "st"], [1, "nd"], [2, "rd"], [3, "th"], [9, "th"], [10, "th"], [11, "th"], [12, "th"], [20, "st"], [21, "nd"],
		[22, "rd"], [26, "th"]]
	check(suf.all(func(t: Array) -> bool: return RankingView.suffix(t[0]) == t[1]), "the places' suffixes: 1st .. 3rd, 11th .. 13th, 21st")
	var made := []
	var row := 9
	for c in range(1, 400):
		if RankingView.spawns(c, row, 9):
			made.append(c)
			row -= 1
	check(made.slice(0, 5) == [18, 36, 54, 115, 190], "three rows 18 frames apart, then one each 75 frames at 40 (%s)" % [made])
	check(RankingView.round_half(352.5666) == 353.0 and RankingView.round_half(2.5) == 3.0 and RankingView.round_half(2.4) == 2.0,
			"FUN_0035c728: to the nearest, halves up")


func _setup() -> void:
	var v := _view()
	check(v.top == 9 and v.next_row == 9 and v.frames == 1, "STANDARD: the top row 9, the counter past the set-up")
	check(v.sprites.size() == 2 and v.sprites[0].tex == 0x3d and v.sprites[0].centre == Vector2(320, 64)
			and v.sprites[1].tex == 0x3c and v.sprites[1].centre == Vector2(406 + 128, 10 + 64),
			"the set-up's title frame at the top-left and the logo at (406, 10), centres + half")
	check(is_equal_approx(v.sprites[0].depth, -0.15) and is_equal_approx(v.sprites[1].depth, -0.16), "their depths less 0.3")
	_drop(v)
	v = _view(0)
	check(v.top == 0x1a, "LEGEND CHARACTERS: the top row 0x1a")
	_drop(v)


## The first row: made at frame 18 on slot 2 (y 314), the face at x 2200; 35 a frame until the face rests at x 120.
func _slide_and_rest() -> void:
	var v := _view()
	for _i in 17:
		v.tick()
	check(_rows(v).is_empty(), "no row before frame 18")
	v.tick()
	var rows := _rows(v)
	check(rows.size() == 1 and rows[0].idx == 9 and rows[0].flags == 2 | RankingView.SLIDING, "frame 18 makes row 9 on slot 2")
	var face: RankingView.Spr = rows[0]
	check(face.centre == Vector2(2200 + 64 - 35, 314 + 5 + 32), "made at (2200, 319) and stepped once in its frame (%s)" % [face.centre])
	var steps := 1
	while face.flags & RankingView.SLIDING and steps < 100:
		v.tick()
		steps += 1
	check(steps == 60 and face.centre.x == 120 + 64 and face.flags == 2 | RankingView.RESTING, "60 frames to rest at x 120 (%d)" % steps)
	_drop(v)


## Frame 115 makes the fourth row; the three resting rows move down a slot: 2 px a frame (y rounded), the third slot's row
## fading 7 a frame and dying at y 500.
func _moves_and_death() -> void:
	var v := _view()
	for _i in 114:
		v.tick()
	var rows := _rows(v)
	check(rows.size() == 3 and rows.all(func(s: RankingView.Spr) -> bool: return s.flags & RankingView.RESTING),
			"three rows rest before frame 115")
	var low: RankingView.Spr = rows[0]
	var mid: RankingView.Spr = rows[1]
	v.tick()
	check(_rows(v).size() == 4 and low.flags == 2 and mid.flags == 1, "frame 115: the resting rows start moving (no step yet)")
	check(low.centre.y == 314 + 5 + 32 and low.alpha == 255 - 7, "the third slot's row starts fading in the same frame")
	v.tick()
	check(low.centre.y == 316 + 5 + 32 and mid.centre.y == 222 + 5 + 32, "2 px a frame: 1.5666666 rounded (%s %s)" % [low.centre, mid.centre])
	# fy = 220 + 2 n reaches 314 at n 47, the next step snaps (target - 1.5666666 <= fy); the leaving row's 314 + 2 n
	# reaches 500 at n 93 and dies on the next step.
	var n := 1
	while not mid.flags & RankingView.RESTING and n < 100:
		v.tick()
		n += 1
	check(mid.centre.y == 314 + 5 + 32 and mid.flags == 2 | RankingView.RESTING and n == 48, "the middle row snaps on slot 2 (%d frames)" % n)
	check(low.alpha == 0 and low in v.sprites, "the leaving row is faded out, still alive")
	while low in v.sprites and n < 200:
		v.tick()
		n += 1
	check(not low in v.sprites and n == 94 and v.sprites.all(func(s: RankingView.Spr) -> bool: return s.parent != low),
			"it dies at y 500 with its children (%d frames)" % n)
	_drop(v)


func _children() -> void:
	var v := RankingView.new(2, Rankings.new(), false)
	root.add_child(v)
	for _i in 18:
		v.tick()
	var face: RankingView.Spr = _rows(v)[0]
	var kids := v.sprites.filter(func(s: RankingView.Spr) -> bool: return s.parent == face)
	check(kids.size() == 4 + 4 + 1 + 1 + 1 + 1, "a VS row's children: 8 flare quadrants, the glare, the trophy, the line, the band")
	var tro: Array = kids.filter(func(s: RankingView.Spr) -> bool: return s.hud)
	var fx := face.centre.x - 64 - 120
	var fy := face.centre.y - 32 - 5
	check(tro.size() == 1 and tro[0].tex == RankingView.trophy_of(Rankings.DEFAULT_WINS[9]) and tro[0].scale.x == RankingView.TROPHY_SCALE
			and tro[0].centre == Vector2(fx + 16 + 200, fy + 32 + 34), "the trophy of the 10th's wins at the row + (200, 34), 0.9")
	var band: RankingView.Spr = kids.filter(func(s: RankingView.Spr) -> bool: return s.tex == RankingView.BAND and not s.hud)[0]
	var line: RankingView.Spr = kids.filter(func(s: RankingView.Spr) -> bool: return s.tex == RankingView.LINE and not s.hud)[0]
	check(band.centre == Vector2(fx + 320, fy + 64) and line.centre == Vector2(fx + 320, fy + 16 + 46), "band and line follow the row")
	for _i in 70:                                       # the step with the child's frame 70 (its counter 71 after it)
		v.tick()
	var q := kids.filter(func(s: RankingView.Spr) -> bool: return s.tex == 0x3f)
	var open := func(s: RankingView.Spr) -> bool: return s.add and s.scale.x == RankingView.FLARE_MAX and s.alpha == int(255.0 - 10 * 17.5)
	check(q.size() == 4 and q[0].frames == 71 and q.all(open), "the flare at its child frame 70: 1.75, alpha 80, added")
	fy = face.centre.y - 32 - 5
	check(q[0].centre == Vector2(68 - 56, fy + 54 - 56) and q[3].centre == Vector2(68 + 56, fy + 54 + 56),
			"its quadrants open from (68, the row + 54) (%s %s)" % [q[0].centre, q[3].centre])
	var glare: RankingView.Spr = kids.filter(func(s: RankingView.Spr) -> bool: return s.tex == RankingView.GLARE)[0]
	check(glare.centre == Vector2(64, fy + 54) and glare.alpha == 175 and glare.add, "the glare at (64, the row + 54), alpha 17.5 a frame")
	var order := v.ordered()
	check(order[-1].add and order[0].depth >= order[1].depth, "far to near, the added sprites nearest")
	_drop(v)


## Past the last spawn the page's first three rows rest on slots 0 .. 2, every other row gone.
func _page_end() -> void:
	var v := _view()
	for _i in GameFlow.RANKING_SHORT:
		v.tick()
	var rows := _rows(v)
	rows.sort_custom(func(a: RankingView.Spr, b: RankingView.Spr) -> bool: return a.idx < b.idx)
	check(v.next_row == -1 and rows.size() == 3 and rows.all(func(s: RankingView.Spr) -> bool:
			return s.idx == s.flags & 0xff and s.flags & RankingView.RESTING and s.centre.y == RankingView.SLOT_Y[s.idx] + 37),
			"rows 0 .. 2 rest on their slots at the page's end")
	_drop(v)


func _image() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path == "" or not FileAccess.file_exists(path):
		print("image checks skipped (set SC3_B03_IMAGE)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	var at := func(a: int) -> int: return a - 0x100000
	var cstr := func(a: int) -> String:
		var o: int = at.call(a)
		var e := img.find(0, o)
		return img.slice(o, e).get_string_from_ascii()
	var bad := []
	for i in 3:
		if img.decode_float(at.call(0x4d5cd0) + 4 * i) != RankingView.SLOT_Y[i] or img.decode_float(at.call(0x4d5bd8) + 4 * i) != RankingView.TARGET_Y[i]:
			bad.append(i)
	check(bad.is_empty(), "SLOT_Y / TARGET_Y = 0x4d5cd0 / 0x4d5bd8")
	check(cstr.call(0x4d5c88) == RankingView.BIG and cstr.call(0x4d5c50) == RankingView.NAME_FMT and cstr.call(0x4d5be8) == "$m#C"
			and cstr.call(0x4d5c60) == "#X#Y%i" and cstr.call(0x4d5c98) == "%d%s" and cstr.call(0x4d5c30) == "#X#Y%%",
			"the formats of FUN_00285be8 / FUN_00284ba8")
	check([0x4d5c68, 0x4d5c70, 0x4d5c78, 0x4d5c80].map(func(a: int) -> String: return cstr.call(a)) == RankingView.SUFFIXES, "th st nd rd")
	check(img.decode_double(at.call(0x4d5cb8)) == RankingView.NAME_SCALE, "the name's scale 0x4d5cb8")
	var ids := []
	for i in 27:
		ids.append(img[at.call(0x4d5d18) + i])
	check(ids == Rankings.ROSTER, "FUN_00284738's ids 0x4d5d18 = the roster order")


func _assets() -> void:
	var sheet := LoadScreen.sheet(RankingView.SHEET)
	if sheet.size() < 65:
		print("asset checks skipped (no sheet a2/0118 in screens.glb: make assets, make import)")
		return
	var bad := []
	for i in 65:
		if sheet[i] == null or sheet[i].get_size() != RankingView.sprite_size(false, i):
			bad.append(i)
	check(bad.is_empty(), "the sheet's sprites have sprite_size's sizes (%s)" % [bad])
	var v := RankingView.new(2, Rankings.new(), true)
	root.add_child(v)
	check(v.ok and v.hud_tex.size() > 12 and (v.hud_tex[6] as Texture2D).get_size() == RankingView.TROPHY_SIZE, "the HUD's trophies")
	for _i in 40:
		v.tick()
	check(not v.sf.ok or v.runs.size() > 0, "the title and the row draw texts")
	_drop(v)


## The panorama: the stage glb's track (a4 slot K + 3) on the director's track slot; the camera at the track's eye.
func _panorama() -> void:
	var path := TitleView.stage_path(0)
	if path == "":
		print("panorama check skipped (no stage_0000.glb: make import)")
		return
	var v := TitleView.new("", 0)
	root.add_child(v)
	var raw := Marshalls.base64_to_raw(str((v.stage.get("ex", {}) as Dictionary).get("sc3_panorama_track", "")))
	check(raw.size() > 0x48 and v.play_panorama(), "stage 0's glb carries its panorama track and plays it")
	check((v.stage.run as StageRun).fx.phase not in Petals.ROUND_START, "the bout's stage: no petals of a round's start")
	if raw.size() > 0x48:
		for _i in 10:
			v.tick()
		var base := 0x48 + 0x20 + 24 * 10                 # the 11th key's eye (one key a frame, the set-up's step the first)
		var eye := Vector3(raw.decode_float(base), maxf(raw.decode_float(base + 4), 0.0), raw.decode_float(base + 8))
		# regression (2026-12-22): the first tick played the set-up's frame count again, the whole panorama a frame late
		check(v.camera.transform.origin.distance_to(eye) < 1e-5, "the camera follows the track's eye (%s vs %s)" % [v.camera.transform.origin, eye])
	root.remove_child(v)
	v.free()


## The panorama on a stage with an instance motion (0040): the track's keys through the scene's M^-1 of the same frame, the stage's
## tasks RANKING_LEAD frames and its model RANKING_SHOWN frames ahead of the track's frame 0 [C capture track_ranking1.json, the
## MotionCamera's eye with frames 1, 55 and 898 of the track played].  At the page's end the next GameCamera takes its side from the
## plain key of the track's next frame, the stage gone with the scene [C capture, five titles].
## Regression: the track stood in the world, the stage started with the page and the side came from the views' eye after the dim.
func _moving_stage(arc: Node, f: GameFlow) -> void:
	if TitleView.stage_path(MOVING) == "":
		print("moving stage check skipped (no stage_0040.glb: make import)")
		return
	var word := f.stage_word
	f.page = 1                                          # LEGEND MODE: the short page
	f.stage_word = MOVING
	f.scene = GameFlow.RANKING
	f.frame = 0
	var before := BoutViewer.parked
	BoutViewer.parked = {eye = Vector3.ZERO}
	var off := 0.0
	var steps := []
	while f.frame <= f.ranking_frames() + 1:
		arc._title_frame()
		var v: TitleView = arc._title
		if f.frame == 0:
			steps = [(v.stage.anim as StageAnim).flock_frame, v.shown_steps]
		if MOVING_EYES.has(f.frame):
			off = maxf(off, v.camera.position.distance_to(MOVING_EYES[f.frame]))
		f.frame += 1
	check(steps == [GameFlow.RANKING_LEAD, GameFlow.RANKING_SHOWN], "the stage's tasks and model lead the page (%s)" % [steps])
	check(off < 2e-5, "the panorama turns with the stage (off by %.6f)" % off)
	var raw := Marshalls.base64_to_raw(str(((arc._title as TitleView).stage.ex as Dictionary).get("sc3_panorama_track", "")))
	var at := 0x48 + 0x20 + 24 * (f.ranking_frames() + 1)
	var key := Vector3(raw.decode_float(at), raw.decode_float(at + 4), raw.decode_float(at + 8))
	for _i in 30:                                       # the goto's dim: the panorama goes on
		arc._title_frame()
		f.frame += 1
	check(BoutViewer.parked.eye.distance_to(key) < 1e-5, "the next camera's side from the plain key %s (%s)" % [key, BoutViewer.parked.eye])
	f.scene = GameFlow.NAMCO
	arc._title_frame()
	check(BoutViewer.parked.eye.distance_to(key) < 1e-5, "and the drop leaves it")
	BoutViewer.parked = before
	f.stage_word = word


## The arcade (game/arcade.gd _title_frame) makes the stage under the panorama and the page at the set-up (ranking_time 0), steps
## both once a frame after it and drops them with the scene; its text without the art lists every page's rows.
func _arcade() -> void:
	var arc: Node = (load("res://game/arcade.gd") as GDScript).new()
	root.add_child(arc)
	arc.start()
	var f: GameFlow = arc.flow
	f.scene = GameFlow.RANKING
	f.page = 2
	f.frame = 0
	arc._title_frame()
	var view: RankingView = arc._rank
	var stage: TitleView = arc._title
	check(view != null and view.page == 2 and view.frames == 1 and stage != null and stage.stage_id == f.ranking_stage()
			and (stage.track_mem != null or not stage.ok), "the set-up makes the page and the last bout's stage under the panorama")
	f.frame += 1
	arc._title_frame()
	check(arc._rank == view and view.frames == 2 and arc._title == stage and (stage.frames == 1 or not stage.ok), "both step once a frame")
	f.scene = GameFlow.NAMCO
	arc._title_frame()
	check(arc._rank == null and arc._title == null, "both dropped with the scene")
	# regression: a view whose panorama cannot play (no stage glb, or an export without the track) was made anew every frame
	f.scene = GameFlow.RANKING
	f.frame = 0
	var bare := TitleView.new("res://no_assets.glb", f.ranking_stage())
	check(not bare.play_panorama(), "no stage, no panorama")
	arc.add_child(bare)
	arc._title = bare
	arc._title_frame()
	check(arc._title == bare, "the view without a panorama stays")
	f.scene = GameFlow.NAMCO
	arc._title_frame()
	_moving_stage(arc, f)
	f.rankings = Rankings.new()                         # the defaults, not a saved table
	var bad := []
	for p in GameFlow.PAGES.size():
		f.page = p
		var lines: PackedStringArray = arc.ranking_text(f).split("\n")
		if lines.size() != 2 + arc.RANKING_ROWS or lines[0] != GameFlow.PAGE_TITLES[GameFlow.PAGES[p]] or not lines[2].begins_with(" 1st"):
			bad.append(p)
	f.page = 2
	var vs: String = arc.ranking_text(f).split("\n")[2]
	f.page = 5
	var std: String = arc.ranking_text(f).split("\n")[3]
	check(bad.is_empty() and Rankings.default_name(0) in vs and vs.ends_with(" 5 WINS") and std.begins_with(" 2nd") and std.ends_with("21'00\"00"),
			"the text lists every page's rows (%s | %s | %s)" % [bad, vs, std])
	root.remove_child(arc)
	arc.free()
