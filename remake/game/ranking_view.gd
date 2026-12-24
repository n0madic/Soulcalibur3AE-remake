class_name RankingView
extends Control
## The ranking screen's sprites and texts (scene 0x0a, docs/03 2.4 "The ranking screen"; its stage under the panorama camera is a
## TitleView, `TitleView.play_panorama`).  `_init` is FUN_00285ac8's page set-up and FUN_00285be8's first frame once the sheet
## a2 SHEET and the stage are in (the title frame 0x3d and the logo 0x3c); `tick` is FUN_00285be8 on the frames after it (the
## page title letter by letter, a row made on the schedule `spawns`) and the tasks' steps FUN_00284ba8: a row's face slides in
## from x 2200 at 35 a frame, rests, moves one slot down at 1.5666666 a frame (its y rounded to the pixel every frame) when a row
## comes, and past the third slot fades and dies; its children follow it (the blue band 0x36, the line 0x39, the VS page's
## trophy of the HUD pack, the flare 0x3e / 0x3f in four quadrants and the glare 0x40, both added), and its step draws its
## place, name and value.  The flow's RANKING scene places it (GameFlow.ranking_time).
## [C code; L: the tasks' order in a frame (the scene's update, then each row before its children, a row made this frame
## stepping in it), the quadrants mirrored by +0xbd, a sprite one pixel larger than its size (FUN_00110128's, as the other
## screens) and the texts drawn over the sprites]

const SHEET := 0x76                        # a2/0118 chunk 0 (tools/convert.py RANKING_SHEET)
const SCREEN := Vector2(640, 448)
const TOP_LONG := 0x1a                     # FUN_00285ac8: DAT_0053e830 / DAT_0053e828, the top row index of pages 0, 3, 4
const TOP_SHORT := 9
const LONG_PAGES := [0, 3, 4]
## FUN_00284980: the depth argument less 0.3 orders the sprite (+0xa8; nearer below), float32.
const DEPTH_OFFSET := 0.29999998211860657
const FRAME := [0x3d, Vector2(0, 0), 0.14999999105930328]      # the title frame: sprite, top-left, depth
const LOGO := [0x3c, Vector2(406, 10), 0.139999986]                # 0x3e0f5c28
const ROW_X := 2200.0                      # 0x45098000: a face's top-left x when it is made
const CHILD_X := 2080.0                    # 0x45020000
const ROW_DEPTH := 0.0899999961          # 0x3db851eb
const BAND_DEPTH := 0.14999999105930328    # 0x3e199999
const SLOT_Y := [126.0, 220.0, 314.0]      # 0x4d5cd0: a row's y by its slot when it is made (the face 5 lower)
const TARGET_Y := [220.0, 314.0, 500.0]    # 0x4d5bd8: where a moving row of that slot stops
const FIRST_EVERY := 18                    # the first three rows: one each 18 frames
const EVERY := 75                          # then one each 75 frames, at 40
const EVERY_AT := 40
const FACE_LEFT := 120.0                   # the face's top-left less (120, 5) is the row's origin (fx, fy)
const FACE_TOP := 5.0
const SLIDE := 35.0
const DROP := 1.5666666030883789
const FADE_STEP := 7
const SLIDING := 0x80000                   # +0xc4 | the slot
const RESTING := 0x40000
const BAND := 0x36
const LINE := 0x39
const LINE_Y := 46.0
const FLARE := [0x3f, 0x3e]                # four quadrants each, +0xbd 0 .. 3
const GLARE := 0x40
const FLARE_START := 60
const FLARE_RATE := 0.17499999701976776
const FLARE_MAX := 1.75
const FLARE_FADE := 17.5
const FLARE_AT := Vector2(68, 22)          # x absolute, y below the row's origin + its half height
const GLARE_AT := Vector2(64, 54)
const ADD_DEPTH := -0.59999996423721313    # 0xbf199999
const TROPHY_OFFSET := Vector2(200, 34)
const TROPHY_SCALE := 0.89999997615814209  # 0x3f666666
## The sprites' sizes (FUN_00117d58 on the descriptors of a2/0118 chunk 0 and the HUD pack a2/0005 chunk 3): the faces 128 x 64,
## the bands 640 x 128, the line 640 x 32, 512 x 32 (58, 59), the logo 256 x 128, the title frame 640 x 128, the flare quadrants
## 64 x 64, the glare 128 x 64; the HUD's trophies 32 x 64.
const TROPHY_SIZE := Vector2(32, 64)
## FUN_00284628: a fighter id's face (+ 27 for an odd k), DEFAULT_FACE for any other id.
const FACE_OF := {1: 0, 2: 1, 3: 2, 4: 3, 5: 4, 6: 5, 7: 6, 8: 7, 9: 8, 0xb: 9, 0xc: 10, 0xd: 11, 0xe: 12, 0xf: 13, 0x11: 14,
	0x12: 15, 0x14: 16, 0x15: 17, 0x16: 18, 0x17: 19, 0x1a: 20, 0x1e: 21, 0x22: 22, 0x23: 23, 0x24: 24, 0x25: 25, 0x30: 26}
const DEFAULT_FACE := 0x12
const FACES := 27
## The page titles by DAT_0041a08c and the rows' words (TextBank; the English copies stand in without text_bank.glb).
const TITLE_IDS := [0x60001a6, 0x60001a7, 0x60001a4, 0x60001a6, 0x60001a5, 0x60001a3]
const TITLE_TEXTS := ["LEGEND CHARACTERS", "LEGEND MODE RANKINGS", "VS RANKINGS", "LEGEND CHARACTERS", "CHARACTER USAGE",
	"STANDARD MODE RANKINGS"]
const WORDS := {"time": [0x6000219, "CLEAR TIME:"], "wins": [0x600021a, "WINS"], "rate": [0x600021b, "RATE:"],
	"lv": [0x600021c, "Lv."], "soul": [0x600021d, "SOUL POINTS"]}
const TITLE_AT := Vector2(36, 28)
const TITLE_FADE := 30                     # letter i's alpha: (frame - 30) / (8 i)
const TITLE_STEP := 8.0
const BIG := "$l$P1#C#c#z"                 # 0x4d5c88 with (-1, 0xe, 0.5, 0.5): the title's letters and the places
const BIG_ARGS := [-1, 0xe, 0.5, 0.5]
const TEXT_AT := Vector2(235, 48)          # the value's pen from the row's origin
const NAME_AT := Vector2(204, 8)
const NAME_FMT := "$l$P1#C#z"              # 0x4d5c50 with (-1, 0.7, 0.7)
const NAME_SCALE := 0.699999988079071      # DAT_004d5cb8
const NAME_LEN := 11
const PLACE_X := Vector2(-0.46875, 60)     # the place centred at (fx x -0.46875 + 60, fy + 38)
const PLACE_Y := 38.0
const SUFFIXES := ["th", "st", "nd", "rd"]
const GREY := 0xffe0e0e0                   # FUN_00190990's `#C`

## A sprite task of class 0x4b1190 (FUN_00284980) and what FUN_00284ba8 keeps in it.
class Spr:
	var tex := 0                           # +0x68: the sprite of its pack
	var hud := false                       # the HUD pack's (DAT_0041aa24 chunk 3, the trophy), else the sheet's
	var centre := Vector2.ZERO             # +0x70 / +0x74
	var half := Vector2.ZERO               # +0xa0 / +0xa4
	var scale := Vector2.ONE               # +0xb0 / +0xb4
	var depth := 0.0                       # +0xa8
	var alpha := 255                       # +0x93
	var add := false                       # +0x50 = 0x48 (Cs As + Cd)
	var piece := 0                         # +0xbd
	var parent: Spr                        # null: the page's (the title frame, the logo, the rows)
	var row := false                       # a row's face (its step draws the row's texts)
	var frames := 0                        # +0x28
	var idx := 0                           # +0xc0: the row (place - 1)
	var flags := 0                         # +0xc4: the slot | SLIDING / RESTING
	var rate := 0.0                        # +0xcc (CHARACTER USAGE)
	var id := 0                            # +200 (CHARACTER USAGE)
	var dead := false                      # +0x25
	var serial := 0

var ok := false
var page := 0                              # DAT_0041a08c
var top := TOP_SHORT                       # DAT_0053e830
var next_row := TOP_SHORT                  # DAT_0053e828
var frames := 0                            # the page task's +0x28
var spawned := false                       # DAT_0053e82c
var sprites: Array[Spr] = []
var runs := []                             # this frame's text runs (SysFont), drawn over the sprites
var rankings: Rankings
var sheet: Array[Texture2D] = []
var hud_tex: Array = []
var sf: SysFont
var _serial := 0
var _add_layer: Control
var _text_layer: Control


## The page `page_index` (DAT_0041a08c) of `rk`: FUN_00285ac8 and the set-up frame.  `textures`: load the sheet and the HUD's.
func _init(page_index := 0, rk: Rankings = null, textures := true) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	page = page_index
	rankings = rk if rk else Rankings.new()
	top = TOP_LONG if page in LONG_PAGES else TOP_SHORT
	next_row = top
	sf = SysFont.shared()
	if textures:
		sheet = LoadScreen.sheet(SHEET)
		var hud := BoutHud.new()
		hud.load_textures()
		hud_tex = hud.tex.duplicate()
		hud.free()
		ok = sheet.size() > GLARE
		if not ok:
			push_warning("ranking: no sheet a2/%04d in %s (make assets, make import); the ranking screen is text" % [SHEET, LoadScreen.PATH])
	for s in [FRAME, LOGO]:                    # FUN_00285be8's first frame (flags 2, no step)
		_make(s[1], s[2], false, s[0], null)
	frames = 1
	for l in 2:
		var c := Control.new()
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if l == 0:
			var mat := CanvasItemMaterial.new()
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			c.material = mat
			c.draw.connect(_draw_layer.bind(true))
			_add_layer = c
		else:
			c.draw.connect(_draw_texts)
			_text_layer = c
		add_child(c)


## A sprite's size by its pack (the descriptors' w / h, FUN_00117d58).
static func sprite_size(hud: bool, i: int) -> Vector2:
	if hud:
		return TROPHY_SIZE
	if i < 54 or i == GLARE:
		return Vector2(128, 64)
	if i <= 56 or i == 61:
		return Vector2(640, 128)
	match i:
		57:
			return Vector2(640, 32)
		58, 59:
			return Vector2(512, 32)
		60:
			return Vector2(256, 128)
	return Vector2(64, 64)


## FUN_00284628: the face sprite of fighter `id`, variant `k`.
static func face_of(id: int, k: int) -> int:
	return int(FACE_OF.get(id, DEFAULT_FACE)) + (FACES if k & 1 else 0)


## FUN_002da6a0: the trophy of a win count (the HUD pack's sprites 6 .. 12).
static func trophy_of(wins: int) -> int:
	for t in [[3, 6], [5, 7], [10, 8], [25, 9], [50, 10], [100, 11]]:
		if wins < t[0]:
			return t[1]
	return 12


## The place's suffix (11th .. 13th take th).
static func suffix(idx: int) -> String:
	var n := (idx + 1) % 10
	if n >= 1 and n <= 3 and idx != 9 + n:
		return SUFFIXES[n]
	return SUFFIXES[0]


## FUN_00285be8's schedule: whether frame `c` makes a row while the next row is `row` of a page whose top row is `top_row`.
static func spawns(c: int, row: int, top_row: int) -> bool:
	if top_row - 3 < row:
		return c % FIRST_EVERY == 0
	return c > EVERY_AT and c % EVERY == EVERY_AT


## FUN_0035c728: to the nearest whole number, halves up.
static func round_half(v: float) -> float:
	return floorf(v + 0.5)


static func f(x: float) -> float:
	return EeMem.f(x)


func _make(top_left: Vector2, depth: float, hud: bool, sprite: int, parent: Spr, piece := 0) -> Spr:
	var s := Spr.new()
	s.tex = sprite
	s.hud = hud
	s.half = sprite_size(hud, sprite) * 0.5
	s.centre = top_left + s.half
	s.depth = f(depth - DEPTH_OFFSET)
	s.parent = parent
	s.piece = piece
	s.serial = _serial
	_serial += 1
	sprites.append(s)
	return s


## One frame after the set-up: FUN_00285be8 (the title, a row by the schedule), then the tasks' steps, each row before its children.
func tick() -> void:
	runs.clear()
	spawned = false
	var c := frames
	_title(c)
	spawned = spawns(c, next_row, top)
	if spawned and next_row >= 0:
		_spawn()
	frames += 1
	for s in sprites.duplicate():
		if s.dead or (s.parent != null and s.parent.dead):
			continue
		if s.row:
			_step_row(s)
		elif s.parent != null:
			_step_child(s)
	sprites = sprites.filter(func(s: Spr) -> bool: return not s.dead and not (s.parent != null and s.parent.dead))
	queue_redraw()
	if _add_layer:
		_add_layer.queue_redraw()
		_text_layer.queue_redraw()


## The page title, letter i at the alpha (c - 30) / (8 i), each at the pen of the last one's width.
func _title(c: int) -> void:
	if not sf.ok:
		return
	var t := TextBank.shared().text(TITLE_IDS[page], TITLE_TEXTS[page])
	var x := TITLE_AT.x
	var st := SysFont.State.new()
	for i in t.length():
		_reset(st)
		_apply(st, BIG, BIG_ARGS)
		_alpha(st, float(c - TITLE_FADE) / (float(i) * TITLE_STEP))
		_at(st, Vector2(x, TITLE_AT.y), "%c", [t.unicode_at(i)])
		x = f(x + sf.advance(st, "%c", [t.unicode_at(i)]).x)


## The row `next_row` on its slot: the face, the children, then the next row.
func _spawn() -> void:
	var slot := maxi(next_row - top + 2, 0)
	var y: float = SLOT_Y[slot]
	var who := row_data(next_row)
	var face := _make(Vector2(ROW_X, y + 5.0), ROW_DEPTH, false, face_of(who.id, who.k), null)
	face.row = true
	face.idx = next_row
	face.flags = slot | SLIDING
	if page == 4:
		face.rate = who.rate
		face.id = who.id
	for t in FLARE:
		for p in 4:
			_make(Vector2(CHILD_X, y), ROW_DEPTH, false, t, face, p)
	_make(Vector2(CHILD_X, y), ROW_DEPTH, false, GLARE, face)
	if page == 2:
		_make(Vector2(CHILD_X, y), BAND_DEPTH, true, trophy_of(mini(int(who.wins), 999)), face)
	_make(Vector2(CHILD_X, y + LINE_Y), BAND_DEPTH, false, LINE, face)
	_make(Vector2(CHILD_X, y), BAND_DEPTH, false, BAND, face)
	next_row -= 1


## Row `i` of the page's list: {id, k, ...} (CHARACTER USAGE: FUN_00284758, Rankings.usage_row).
func row_data(i: int) -> Dictionary:
	return page_row(rankings, page, i)


## Row `i` of page `pg`'s list (the flow's page index, GameFlow.PAGES) in `rk`.
static func page_row(rk: Rankings, pg: int, i: int) -> Dictionary:
	match pg:
		0, 3:
			return rk.characters[i]
		1:
			return rk.legend[i]
		2:
			return rk.vs[i]
		4:
			return rk.usage_row(i)
	return rk.standard[i]


## FUN_00284ba8 on a row's face: slide in, rest, move down a slot (rounded), fade past the third slot; then its texts.
func _step_row(s: Spr) -> void:
	var fx := f(f(s.centre.x - s.half.x) - FACE_LEFT)
	var fy := f(f(s.centre.y - s.half.y) - FACE_TOP)
	var slot := s.flags & 0xff
	if s.flags & SLIDING:
		if fx <= SLIDE:
			fx = 0.0
			s.flags = s.flags & ~SLIDING | RESTING
		else:
			fx = f(fx - SLIDE)
	elif s.flags & RESTING:
		if spawned and s.idx != slot:
			s.flags &= ~RESTING
	else:
		var target: float = TARGET_Y[slot]
		if f(target - DROP) <= fy:
			if slot > 1:
				s.dead = true
			s.flags = (s.flags + 1) | RESTING
			fy = target
		else:
			fy = f(fy + DROP)
	s.centre.x = f(f(fx + FACE_LEFT) + s.half.x)
	s.centre.y = round_half(f(f(fy + FACE_TOP) + s.half.y))
	if s.flags & 0xff >= 2 and s.flags & (SLIDING | RESTING) == 0:
		s.alpha = maxi(s.alpha - FADE_STEP, 0)
	_row_texts(s)
	s.frames += 1


## FUN_00284ba8 on a row's child: placed from the row's origin each frame.
func _step_child(s: Spr) -> void:
	var p := s.parent
	var fx := f(f(p.centre.x - p.half.x) - FACE_LEFT)
	var fy := f(f(p.centre.y - p.half.y) - FACE_TOP)
	if s.hud:
		s.centre = Vector2(f(f(fx + s.half.x) + TROPHY_OFFSET.x), f(f(fy + s.half.y) + TROPHY_OFFSET.y))
		s.scale = Vector2(TROPHY_SCALE, TROPHY_SCALE)
		s.alpha = p.alpha
	elif s.tex == LINE:
		s.centre = Vector2(f(fx + s.half.x), f(f(fy + s.half.y) + LINE_Y))
		s.alpha = p.alpha
	elif s.tex == BAND:
		s.centre = Vector2(f(fx + s.half.x), f(fy + s.half.y))
		s.alpha = p.alpha
	elif s.tex in FLARE:
		var k := clampf(f(float(s.frames - FLARE_START) * FLARE_RATE), 0.0, FLARE_MAX)
		var sx := -1.0 if s.piece == 0 or s.piece == 2 else 1.0
		var sy := -1.0 if s.piece < 2 else 1.0
		s.centre = Vector2(f(f(s.half.x * k * sx) + FLARE_AT.x), f(f(f(fy + s.half.y) + FLARE_AT.y) + f(s.half.y * k * sy)))
		s.alpha = clampi(int(255.0 - float(s.frames - FLARE_START) * FLARE_FADE), 0, 255)
		s.add = true
		s.depth = ADD_DEPTH
		s.scale = Vector2(k, k)
	elif s.tex == GLARE:
		s.centre = Vector2(GLARE_AT.x, f(fy + GLARE_AT.y))
		var a := clampf(float(s.frames - FLARE_START) * FLARE_FADE, 0.0, 255.0)
		s.alpha = int(minf(a, float(p.alpha)))
		s.add = true
		s.depth = ADD_DEPTH
	s.frames += 1


## The row's texts at its alpha: the value (by page), the name (kerned, at 0.7) and the place.
func _row_texts(s: Spr) -> void:
	if not sf.ok:
		return
	var a := float(s.alpha) / 255.0
	var ox := f(f(s.centre.x - s.half.x) - FACE_LEFT)
	var oy := f(f(s.centre.y - s.half.y) - FACE_TOP)
	var x := f(ox + TEXT_AT.x)
	var y := f(oy + TEXT_AT.y)
	var st := SysFont.State.new()
	_reset(st)
	_apply(st, "$m#C", [-1])
	_alpha(st, a)
	var r := row_data(s.idx)
	var name := ""
	match page:
		0, 3:
			var lv := _word("lv")
			_apply(st, "$P1")
			var w := sf.advance(st, "%s", [lv]).x
			_at(st, Vector2(x, y), "%s", [lv])
			_apply(st, "$P0")
			_at(st, Vector2(f(x + w), y), "%d", [int(r.lv)])
			name = r.name
		1:
			_apply(st, "$P0")
			var w := sf.advance(st, "%d", [int(r.value)]).x
			_at(st, Vector2(x, y), "%d", [int(r.value)])
			_apply(st, "$P1")
			_at(st, Vector2(f(x + w), y), " %s", [_word("soul")])
			name = r.name
		2:
			var wins := mini(int(r.wins), 999)
			_apply(st, "$P0")
			var w := sf.advance(st, "%d", [wins]).x
			_at(st, Vector2(x, y), "%d", [wins])
			_apply(st, "$P1")
			_at(st, Vector2(f(x + w), y), "%s", [_word("wins")])
			name = r.name
		4:
			var whole := int(s.rate)
			var hundredths := int(f(s.rate * 100.0)) % 100
			for part in [["$P1", "%s ", _word("rate")], ["$P0", "%2d", whole], ["$P1", ".", 0], ["$P0", "%02d", hundredths]]:
				_apply(st, part[0])
				var w := sf.advance(st, part[1], [part[2]]).x
				_at(st, Vector2(x, y), part[1], [part[2]])
				x = f(x + w)
			_runs(sf.apply(st, "#X#Y%%", [x, y]))
			name = Roster.name_of(s.id)
		_:                                       # STANDARD: the hundredths at the quote's x plus their own width (as the game)
			for part in [["$P1", "%s ", _word("time")], ["$P0", "%2d", int(r.m)], ["$P1", "'", 0], ["$P0", "%02d", int(r.s)]]:
				_apply(st, part[0])
				var w := sf.advance(st, part[1], [part[2]]).x
				_at(st, Vector2(x, y), part[1], [part[2]])
				x = f(x + w)
			_apply(st, "$P1")
			_at(st, Vector2(x, y), "\"")
			_apply(st, "$P0")
			var w := sf.advance(st, "%02d", [int(r.cs)]).x
			_at(st, Vector2(f(x + w), y), "%02d", [int(r.cs)])
			name = r.name
	_reset(st)
	_apply(st, NAME_FMT, [-1, NAME_SCALE, NAME_SCALE])
	_alpha(st, a)
	_runs(sf.apply(st, "#X#Y%i", [f(ox + NAME_AT.x), f(oy + NAME_AT.y), sf.kern(name.left(NAME_LEN))]))
	_reset(st)
	_apply(st, BIG, BIG_ARGS)
	_alpha(st, a)
	_runs(sf.centred(st, Vector2(f(f(ox * PLACE_X.x) + PLACE_X.y), f(oy + PLACE_Y)), "%d%s", [s.idx + 1, suffix(s.idx)]))


func _word(key: String) -> String:
	return TextBank.shared().text(WORDS[key][0], WORDS[key][1])


## FUN_00190990: the reset and the grey.
func _reset(st: SysFont.State) -> void:
	st.reset()
	_apply(st, "#C", [GREY])


func _apply(st: SysFont.State, fmt: String, args := []) -> void:
	_runs(sf.apply(st, fmt, args))


## FUN_00190a00: `fmt` at the pen `at`.
func _at(st: SysFont.State, at: Vector2, fmt: String, args := []) -> void:
	_apply(st, "#X#Y", [at.x, at.y])
	_apply(st, fmt, args)


## FUN_002847e8: `#C` white at the alpha a (clamped 0 .. 1, below 0 or NaN 0) and `#b#A` 1, a.
func _alpha(st: SysFont.State, a: float) -> void:
	var v := 0.0
	if a >= 0.0:
		v = 1.0 if a > 1.0 else a
	_apply(st, "#C", [(int(v * 255.0) << 24) | 0xffffff])
	_apply(st, "#b#A", [1, v])


func _runs(r: Array) -> void:
	runs.append_array(r)


## The sprites far to near ({tex, hud, centre, half (x the scale), alpha, add, piece}); at one depth the later-made first (the
## OT's LIFO bucket) [L].
func ordered() -> Array[Spr]:
	var out: Array[Spr] = sprites.duplicate()
	out.sort_custom(func(a: Spr, b: Spr) -> bool:
		return a.depth > b.depth or a.depth == b.depth and a.serial > b.serial)
	return out


func _draw() -> void:
	_draw_layer(false)


func _draw_layer(add: bool) -> void:
	if not ok:
		return
	var ci: CanvasItem = _add_layer if add else self
	var r := BoutHud.fit_rect(size)
	ci.draw_set_transform_matrix(Transform2D(0, r.size / SCREEN, 0, r.position))
	for s in ordered():
		if s.add != add or s.alpha <= 0:
			continue
		var tex: Texture2D = null
		if s.hud:
			tex = hud_tex[s.tex] if s.tex < hud_tex.size() else null
		elif s.tex < sheet.size():
			tex = sheet[s.tex]
		if tex == null:
			continue
		var q := BoutHud.sprite_rect(s.centre, s.half * s.scale, BoutHud.CENTRED)
		var pts := PackedVector2Array([q.position, Vector2(q.end.x, q.position.y), q.end, Vector2(q.position.x, q.end.y)])
		var u0 := 1.0 if s.piece == 1 or s.piece == 3 else 0.0    # +0xbd: the quadrant's mirror [L]
		var v0 := 1.0 if s.piece >= 2 else 0.0
		var uvs := PackedVector2Array([Vector2(u0, v0), Vector2(1.0 - u0, v0), Vector2(1.0 - u0, 1.0 - v0), Vector2(u0, 1.0 - v0)])
		ci.draw_colored_polygon(pts, Color(1, 1, 1, s.alpha / 255.0), uvs, tex)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_texts() -> void:
	if not ok or not sf.ok:
		return
	var r := BoutHud.fit_rect(size)
	_text_layer.draw_set_transform_matrix(Transform2D(0, r.size / SCREEN, 0, r.position))
	for run in runs:
		sf.draw_run(_text_layer, run, run.modulate)
	_text_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
