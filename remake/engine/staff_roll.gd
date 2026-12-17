class_name StaffRoll
extends RefCounted
## The staff roll, scene 0x2f (sc3_scene2f_update_staffroll [B03 0x1ffd18], docs/03 2.4 "The staff roll"): the credits' script
## (a2/0303), laid out by FUN_001ffef8 and interpreted every frame by FUN_00200338, scrolls up a black screen over a slide show
## of twelve pictures (a2/0305 .. 0316, two slide tasks FUN_002013a8 alternating, each picture a 640 x 448 sprite FUN_001fe840
## whose update FUN_001fe628 fades it in and out over DAT_00398f5f << 2 frames and drifts its depth) with the namco logo of the
## script's kind 0x10 between the last lines.
##
## The script is a list of records {kind u16, size u16 (the next record at size & 0xfffe), the payload from +4}; a kind 0 ends it:
##   1 a name (centred, white, small font), 2 a heading (medium font), 3 a sub-heading (small, the colour of index 9 or the
##   style of the last kind 4), 4 the style (a palette) of the next kind 3, 5 a skip of `value` lines (0: 20), 6 a gap (the
##   computed gap between the blocks), 7 a role (medium, 0.85; its palette by the case of its letters), 8 two strings on either
##   side of x = 320, 9 two names at x = 200 and 440, 0xa the script's length in seconds, 0xb the layout's end (the height of
##   the rest, `value` + 256), 0xc the title line, 0xd the start (seconds), 0xe the tail (seconds), 0xf the rest (the layout's
##   remainder after the gaps), 0x10 a logo (its sprite at `value`).  Kinds 4, 8, 9, 0xb, 0xc and 0xf are not in the shipped
##   script (a2/0303 holds 1, 2, 3, 5, 6, 7, 0xa, 0xd, 0xe and 0x10); they follow the code [L].
##
## One frame (`step`) is the game's: the roll's update (the clock, Start, the picture schedule, the lines), the two slide tasks and
## the sprites' updates, in that order [C: capture work/captures/staff_roll1.json].  All arithmetic is float32 as the EE's
## (add.s / sub.s, the quotients and the products rounded toward zero).  The pictures' loads are the game's DVD reads (the
## capture's slide tasks wait 5 frames between the read and the sprite); the port keeps that wait (LOAD_FRAMES).
##
## The frame's pictures are in `items` (far to near, the game's draw order by depth): {kind: PICTURE / LOGO / BOX, z, at, size,
## ...}; its texts in `runs` (SysFont runs, the caller draws them on the letters' view).

const ASSETS := "res://assets/staff_roll.glb"
const SECONDS := 60                        # DAT_00398f5f [B03 0x398f5f]: the frames of a script second
const SCROLL := 2.0                        # DAT_004e4b04, set to 2.0 by the scene's init (FUN_001ffb00): pixels a frame
const SCREEN_BOTTOM := 480.0               # the first line enters here
const SCREEN_HEIGHT := 448.0               # the frame's height
const CULL_TOP := -20.0                    # a line above this is not drawn
const ROW := 20.0                          # a line's height
const TEXT_X := 320.0
const DEFAULT_LENGTH := 0x1a4              # seconds of the length when no kind 0xa sets it (FUN_001ffef8: 60 x 0x1a4 frames)
const FIRST_DUE := 600                     # the first picture is due 600 frames after the start
const SCHEDULE_STEPS := 13                 # the pictures' interval: (length - 600) / 13
const PICTURES := 12                       # the pictures shown (the schedule's `next` runs to 12)
const FIRST_SLOT := 0x131                  # a2 slot of the first picture (0x13d for modes 0x15 / 0x16, 0x149 for mode 0xf)
const MODE_STANDARD := 1                   # DAT_0041971e: the mode the arcade reaches the roll in
const MODE_BOUT_ONLY := 0xf
const SLIDES := 2                          # the slide tasks (0x60 / 0x64 of the object)
const LOAD_FRAMES := 5                     # a slide task's wait between the read and the sprite: the emulator's DVD read of a picture (the
                                           # capture: 5 frames for eleven pictures, 7 for the last [L: the same 288288 bytes])
const FADE_FRAMES := 240                   # a picture's fade in and out (DAT_00398f5f << 2)
const RELOAD_WAIT := 4                     # FUN_002013a8 state 4: frames from the sprite's end to the next read
const Z_DRIFT := 0.0049999994              # a picture's depth a frame (FUN_002013a8 state 2: 0.005 as the float it is)
const PICTURE_AT := Vector3(320.0, 224.0, 2.0)
const PICTURE_SIZE := Vector2(640.0, 448.0)
const GONE_LEAD := 0.5                     # a picture is told to fade out half a step before the one after next is due
const END_NONE := 0
const END_ROLL := 1                        # t > start + length + tail
const END_SKIP := 2                        # Start: 60 frames of fade out, then the end
const KIND_NAME := 1
const KIND_HEADING := 2
const KIND_SUB := 3
const KIND_STYLE := 4
const KIND_SKIP := 5
const KIND_GAP := 6
const KIND_ROLE := 7
const KIND_PAIR_SIDES := 8
const KIND_PAIR_NAMES := 9
const KIND_LENGTH := 0xa
const KIND_END := 0xb
const KIND_TITLE := 0xc
const KIND_START := 0xd
const KIND_TAIL := 0xe
const KIND_REST := 0xf
const KIND_LOGO := 0x10
const ITEM_PICTURE := 0
const ITEM_LOGO := 1
const ITEM_BOX := 2

## DAT_004c8848 [B03]: the logos' sizes (w, h), one entry for each sprite of a2/0304.
const LOGO_SIZES := [Vector2(352, 48), Vector2(116, 48), Vector2(96, 64), Vector2(64, 64), Vector2(224, 48), Vector2(0, 0),
		Vector2(160, 160), Vector2(96, 32)]
const LOGO_X := 320.0
const LOGO_Z := 1.0
const LOGO_BOX_Z := 1.2                    # 0x3f999999
const LOGO_BOX_MARGIN := 12.0
const LOGO_BOX_RADIUS := 16.0

## The text formats (the strings of B03 0x4c8560 ..), their arguments in the comment.
const FMT_MEASURE := "$s$P1%s"             # 0x4c85b0: text
const FMT_NAME := "#C$s$P1$c0%s"           # 0x4c85b8: colour, text
const FMT_NAME_SHADOW := "$b3#C$s$P1$c0%s$b0"   # 0x4c85c8
const FMT_SUB_STYLE := "#C$s#c$P1%s"       # 0x4c8638: colour, style, text
const FMT_SUB_STYLE_SHADOW := "$b3#C$s#c$P1%s$b0"   # 0x4c8648
const FMT_SUB := "#C$s$c0$I9$P1%s"         # 0x4c8660: colour, text
const FMT_SUB_SHADOW := "$b3#C$s$c0$I9$P1%s$b0"    # 0x4c8670
const FMT_HEADING := "#C$c0$m$P1%s"        # 0x4c8688
const FMT_HEADING_SHADOW := "$b3#C$c0$m$P1%s$b0"   # 0x4c8698
const FMT_HEADING_MEASURE := "$m$P1%s"     # 0x4c86b0
const FMT_ROLE := "#C$m$z0.85/0.85#c#I$P1%s"       # 0x4c86b8: colour, palette, colour index, text
const FMT_ROLE_SHADOW := "$b3#C$m$z0.85/0.85$c12$P1%s$b0"   # 0x4c86d8
const FMT_ROLE_MEASURE := "$m$z0.85/0.85$P1%s"     # 0x4c86f8
const FMT_SIDES_MEASURE := "$s$P1/%s"      # 0x4c85e0
const FMT_SIDES := "#Y#C$s$P1$c0$I9#X%s$X340/$I0$c0/%s"   # 0x4c85f0: y, colour, x, text, text
const FMT_SIDES_SHADOW := "$b3#Y#C$s$P1$c0#X%s$X341/%s$b0"   # 0x4c8618
const FMT_WIDTH := "$P1%s"                 # 0x4c8560
const FMT_TITLE := "$P1$z%f/%f/%s"         # 0x4c8710
const WHITE := -1                          # the colour word 0xffffffff
const SHADOW := 0x60ffffff                 # the shadows' colour word: alpha 0x60, subtracted ($b3)
const SHADOW_AT := Vector2(0.5, 3.0)       # a shadow's offset (FUN_0011f6c8 at x + 0.5, y + 3)
const NAME_PAIR_X := [200.0, 440.0]        # kind 9
const SIDES_X := 300.0                     # kind 8: the left string ends here, the right begins at 340 (box: 340 + w / 2)
const SIDES_RIGHT := 340.0
const ROLE_PALETTE := 0xf                  # kind 7: the palette and the colour index of an all-capital role
const ROLE_PALETTE_MIXED := 7              # ... of a role with a lower-case letter after at most one capital
const ROLE_INDEX_MIXED := 9
const TITLE_WIDTH := 576.0                 # kind 0xc: the title line's width (the layout's: 560)
const TITLE_LAYOUT_WIDTH := 560.0

## The soft dark boxes behind the lines (FUN_00126b50, docs/05 "The staff roll's boxes"): a rounded outline of 17 points, the
## angles (turns) of DAT_004bd3a8 [B03]; the inner polygon (inset by the radius) a triangle fan from the centre, the ring between it and
## the outline a strip whose alpha falls to 0.
const BOX_ANGLES := [0.0166666657, 0.049999997, 0.0833333284, 0.166666657, 0.416666657, 0.449999988, 0.483333319, 0.5, 0.516666651,
		0.549999952, 0.583333313, 0.75, 0.916666627, 0.949999988, 0.98333329, 0.0, 0.0166666657]
const BOX_Z := 0.2                         # 0x3e4ccccc
const BOX_RADIUS := 6.0
const BOX_FACTOR := 0.5                    # the alpha factor of the rim (FUN_00126b50's 7th float)
const BOX_ALPHA := 0.875                   # 0x3f600000: the colour's alpha, black
const BOX_PAD := Vector2(20.0, 8.0)        # a text's box: the width + 20, the height + 8

## One sprite (FUN_001fe840's, updated by FUN_001fe628).
class Sprite:
	var logo := -1                         # the logo's index, -1 for a picture
	var slot := 0                          # a picture's a2 slot
	var pos := Vector3(1000.0, 1000.0, 1.0)    # +0x70 .. 0x78
	var target := Vector3(1000.0, 1000.0, 1.0) # +0xd0 .. 0xd8: where the update moves it
	var offset := Vector2.ZERO             # +0x80 / +0x84: the rectangle's centre less pos
	var size := Vector2.ZERO
	var alpha := 255                       # +0x93
	var vis := true                        # +0xbc
	var mode := 0                          # +0xc0: 0 shown, 1 hidden, 2 kill, 3 fade in, 4 fade out and hide, 5 fade out and kill
	var count := 0                         # +0xe4
	var limit := 0                         # +0xe6
	var dead := false
	var commands := []                     # FUN_00129538's queue for this task: [code, limit]

	## FUN_001fe628.
	@warning_ignore("integer_division")
	func update() -> void:
		if not commands.is_empty():
			var c: Array = commands.pop_front()
			match c[0]:
				1:
					mode = 0
				2:
					mode = 1
				3:
					mode = 2
				4, 5, 6:
					limit = c[1]
					mode = c[0] - 1
					count = 0
		match mode:
			0:
				vis = true
				alpha = 255
			1:
				vis = false
			2:
				dead = true
				return
			3:
				vis = true
				if count < limit:
					alpha = mini(255, (count * 255) / limit)
				else:
					mode = 0
					alpha = 255
				count += 1
			4, 5:
				if count < limit:
					alpha = maxi(0, 255 - (count * 255) / limit)
					vis = true
				else:
					if mode != 4:
						dead = true
						return
					alpha = 0
					mode = 1
					vis = false
				count += 1
		if vis:
			pos = target

	func centre() -> Vector2:
		return Vector2(pos.x, pos.y) + offset


## One slide task (FUN_002013a8): reads a picture, shows it, fades it out, waits, repeats.
class Slide:
	var state := 0                         # +0x68
	var request := -1                      # +0x70: the a2 slot to read next
	var slot := -1                         # the slot being read
	var age := 0                           # the frames since the read began
	var wait := 0                          # +0x78
	var sprite: Sprite = null              # +0x74

static var _assets := {}
static var _assets_loaded := false

var records: Array = []                    # the script's records {kind, size, value, svalue, text, text2}
var mode := MODE_STANDARD
var t := 0.0                               # +0x74: the clock
var start := 0.0                           # +0x78
var length := 0.0                          # +0x7c
var tail := 0.0                            # +0x80
var gap := 0.0                             # +0x6c
var rest := 0.0                            # +0x70
var style := -1                            # +0x84: the palette of the next kind 3
var slot0 := FIRST_SLOT                    # +0x88
var next := 0                              # +0x8a: the next picture to read
var gone := 0                              # +0x8c: the next picture to fade out
var due := 0.0                             # +0x90
var skip_flag := false                     # +0x94
var skip_t := 0                            # +0x98
var finished := END_NONE
var skipped := false                       # true on the frame Start was taken (the fades and music out begin)
var load_delay := {}                       # a2 slot -> the frames its read takes, where it is not LOAD_FRAMES (a replay of a capture)
var slides: Array = []
var sprites: Array = []                    # the live sprites in creation order (the logos first)
var items: Array = []                      # this frame's pictures, logo and boxes, far to near
var runs: Array = []                       # this frame's texts


func _init(script_records: Array, game_mode := MODE_STANDARD) -> void:
	records = script_records
	mode = game_mode
	for _i in SLIDES:
		slides.append(Slide.new())
	for i in LOGO_SIZES.size():                # FUN_001ffef8: the eight logo sprites, out of sight
		var s := Sprite.new()
		s.logo = i
		s.size = LOGO_SIZES[i]
		s.offset = Vector2(0.0, s.size.y * 0.5)
		s.mode = 1
		sprites.append(s)
	_layout()


## staff_roll.glb's `extras.sc3_staff` ({script: a2/0303 base64, logos: PNG base64 x 8, pictures: {a2 slot: PNG base64}}, tools/convert.py
## 'staff_roll'), loaded once; empty without the file.
static func assets() -> Dictionary:
	if not _assets_loaded:
		_assets_loaded = true
		if ResourceLoader.exists(ASSETS):
			var n := (load(ASSETS) as PackedScene).instantiate()
			for c in [n] + n.find_children("*", "", true, false):
				var e = c.get_meta("extras") if c.has_meta("extras") else null
				if e is Dictionary and e.has("sc3_staff"):
					_assets = e.sc3_staff
					break
			n.free()
		else:
			push_warning("staff_roll: no %s (make assets, make import); the staff roll ends at once" % ASSETS)
	return _assets


## The shipped script's records (a2/0303); empty without the glb.
static func shipped_script() -> Array:
	return parse(Marshalls.base64_to_raw(str(assets().get("script", ""))))


## The script's records from the bytes of a2/0303.
static func parse(b: PackedByteArray) -> Array:
	var out := []
	var o := 0
	while o + 4 <= b.size():
		var kind := b.decode_u16(o)
		if kind == 0:
			break
		var size := b.decode_u16(o + 2)
		var rec := {kind = kind, size = size, value = 0, svalue = 0, text = "", text2 = ""}
		if o + 6 <= b.size():
			rec.value = b.decode_u16(o + 4)
			rec.svalue = b.decode_s16(o + 4)
		var s1 := _cstring(b, o + 4)
		rec.text = s1[0]
		rec.text2 = _cstring(b, s1[1])[0]
		out.append(rec)
		if size & 0xfffe == 0:
			break
		o += size & 0xfffe
	return out


## The NUL-ended string at `o` as Latin-1 and the index after its NUL.
static func _cstring(b: PackedByteArray, o: int) -> Array:
	var s := ""
	while o < b.size() and b[o] != 0:
		s += String.chr(b[o])
		o += 1
	return [s, o + 1]


## FUN_001ffef8: the script's start, length and tail, the gap between the blocks and the rest, the first picture's due time.
func _layout() -> void:
	var span := float(SECONDS * DEFAULT_LENGTH)
	var y := 0.0
	var fixed := false                         # past a kind 0xb nothing more is counted
	var gaps := 0
	for r in records:
		match r.kind:
			KIND_NAME, KIND_SUB, KIND_PAIR_SIDES, KIND_PAIR_NAMES, KIND_HEADING, KIND_ROLE:
				if not fixed:
					y += ROW
			KIND_SKIP:
				if not fixed:
					y += ROW if r.svalue == 0 else float(r.value)
			KIND_GAP:
				if not fixed:
					gaps += 1
			KIND_LENGTH:
				span = float(r.value * SECONDS)
				length = span
			KIND_END:
				if not fixed:
					y += float(r.svalue + 0x100)
					fixed = true
			KIND_TITLE:
				y += _title_height()
			KIND_START:
				start = float(r.value * SECONDS)
			KIND_TAIL:
				tail = float(r.value * SECONDS)
			KIND_LOGO:
				if not fixed:
					y += _logo_size(r.value).y + ROW
	span *= SCROLL
	if gaps > 0:
		gap = float(int(StageAnim.chop((span - y) / float(gaps))))
		rest = StageAnim.f32(span - (y + gap * float(gaps)))
	due = StageAnim.fpu_add(start, float(FIRST_DUE))
	slot0 = first_slot(mode)


## The a2 slot of the first picture by game mode (FUN_001ffef8's end).
static func first_slot(game_mode: int) -> int:
	if game_mode == MODE_BOUT_ONLY:
		return 0x149
	if game_mode == 0x15 or game_mode == 0x16:
		return 0x13d
	return FIRST_SLOT


static func _logo_size(i: int) -> Vector2:
	return LOGO_SIZES[i] if i >= 0 and i < LOGO_SIZES.size() else Vector2.ZERO


## Kind 0xc's height: the title's advance scaled to fit TITLE_LAYOUT_WIDTH (0 without the font).
func _title_height() -> float:
	var f := SysFont.shared()
	if not f.ok:
		return 0.0
	var a := f.advance(SysFont.State.new(), FMT_WIDTH, [GameFlow.COPYRIGHT])
	return a.y * minf(TITLE_LAYOUT_WIDTH / a.x, 1.0) if a.x > 0.0 else 0.0


## The picture schedule's step: (length - 600) / 13, rounded toward zero.
func step_frames() -> float:
	return StageAnim.chop((length - float(FIRST_DUE)) / float(SCHEDULE_STEPS))


## One game frame: the roll's update, the slide tasks, the sprites (the tasks' order in the capture).  `f` and `st` are the text
## engine's font and state, `start_pressed` is Start's edge of the player in the roll.
func step(f: SysFont, st: SysFont.State, start_pressed: bool) -> void:
	roll(f, st, start_pressed)
	if finished != END_NONE:
		return
	slide_tasks()
	sprite_tasks()
	collect()


## The roll task's update, FUN_00200338: the clock, the end, Start, the picture schedule and the script's lines.
func roll(f: SysFont, st: SysFont.State, start_pressed: bool) -> void:
	items = []
	runs = []
	skipped = false
	if finished != END_NONE:
		return
	t = StageAnim.fpu_add(t, 1.0)
	var y := SCREEN_BOTTOM
	if t >= start:
		y = SCREEN_BOTTOM - (t - start) * SCROLL if t < start + length else SCREEN_BOTTOM - length * SCROLL
	if start + length + tail < t:
		finished = END_ROLL
		return
	if not skip_flag:
		if t > start and t < start + length and start_pressed:
			skip_flag = true
			skip_t = 0
			skipped = true
	else:
		var n := skip_t
		skip_t += 1
		if n >= SECONDS:
			finished = END_SKIP
			return
	_schedule()
	_lines(f, st, y)


## The two slide tasks' updates (FUN_002013a8).
func slide_tasks() -> void:
	for s in slides:
		_slide(s)


## The sprites' updates (FUN_001fe628), the logos' first.
func sprite_tasks() -> void:
	for s in sprites.duplicate():
		s.update()
		if s.dead:
			sprites.erase(s)


## The picture schedule (FUN_00200338 from LAB_00200614).
func _schedule() -> void:
	var step := step_frames()
	if due <= t:
		if next < PICTURES:
			var s: Slide = slides[next % SLIDES]
			s.request = next + slot0
			due = StageAnim.fpu_add(due, step)
		else:
			due = StageAnim.fpu_add(due, step)
		next += 1
	elif due <= StageAnim.fpu_add(t, StageAnim.chop(step * GONE_LEAD)):
		var n := next - 2
		if n == gone:
			_end_picture(slides[n % SLIDES])
			gone += 1


## FUN_00201600: a slide task told to end its picture.
func _end_picture(s: Slide) -> void:
	if s.state == 2:
		s.state = 5
	elif s.state == 1:
		s.state = 4
		s.wait = RELOAD_WAIT


## FUN_002013a8.
func _slide(s: Slide) -> void:
	match s.state:
		0:
			if s.request >= 0:
				s.slot = s.request
				s.request = -1
				s.age = 0
				s.state = 1
		1:
			s.age += 1
			if s.age < load_delay.get(s.slot, LOAD_FRAMES):
				return
			var sp := Sprite.new()
			sp.slot = s.slot
			sp.pos = PICTURE_AT
			sp.target = PICTURE_AT
			sp.size = PICTURE_SIZE
			sp.mode = 3
			sp.limit = FADE_FRAMES
			sp.count = 0
			s.sprite = sp
			sprites.append(sp)
			s.state = 2
		2:
			if s.request < 0:
				s.sprite.target.z = StageAnim.fpu_add(s.sprite.target.z, Z_DRIFT)
			else:
				_fade_out(s)
		3:
			if s.sprite.mode == 1:
				s.sprite.dead = true
				sprites.erase(s.sprite)
				s.sprite = null
				s.state = 4
				s.wait = RELOAD_WAIT
		4:
			s.wait -= 1
			if s.wait < 0:
				s.state = 0
		5:
			_fade_out(s)


func _fade_out(s: Slide) -> void:
	s.sprite.commands.append([5, FADE_FRAMES])
	s.state = 3


## The lines of the script from the top of the screen: the interpreter's loop of FUN_00200338.
func _lines(f: SysFont, st: SysFont.State, top: float) -> void:
	var y := top
	var i := 0
	while i < records.size():
		var r: Dictionary = records[i]
		var visible := y < SCREEN_BOTTOM and CULL_TOP < y
		match r.kind:
			KIND_NAME:
				if visible:
					_text_line(f, st, Vector2(TEXT_X, y), FMT_NAME, FMT_NAME_SHADOW, [], [r.text], FMT_MEASURE, 1.0)
				y += ROW
			KIND_HEADING:
				if visible:
					_text_line(f, st, Vector2(TEXT_X, y), FMT_HEADING, FMT_HEADING_SHADOW, [], [r.text], FMT_HEADING_MEASURE, 0.0)
				y += ROW
			KIND_SUB:
				if visible:
					if style < 0:
						_text_line(f, st, Vector2(TEXT_X, y), FMT_SUB, FMT_SUB_SHADOW, [], [r.text], FMT_MEASURE, 1.0)
					else:
						_text_line(f, st, Vector2(TEXT_X, y), FMT_SUB_STYLE, FMT_SUB_STYLE_SHADOW, [style], [r.text], FMT_MEASURE, 1.0)
				style = -1
				y += ROW
			KIND_STYLE:
				style = r.value
			KIND_SKIP:
				y += ROW if r.svalue == 0 else float(r.value)
			KIND_GAP:
				y += gap
			KIND_ROLE:
				if visible:
					var palette := ROLE_PALETTE
					var index := 0
					if _mixed_case(r.text):
						palette = ROLE_PALETTE_MIXED
						index = ROLE_INDEX_MIXED
					_role_line(f, st, y, r.text, palette, index)
				y += ROW
			KIND_PAIR_SIDES:
				if y < SCREEN_BOTTOM and CULL_TOP < y:
					_sides_line(f, st, y, r.text, r.text2)
				y += ROW
			KIND_PAIR_NAMES:
				if visible:
					_pair_line(f, st, y, r.text, r.text2)
				y += ROW
			KIND_TITLE:
				y += _title_line(f, st, y)
			KIND_REST:
				y += rest
			KIND_LOGO:
				y += _logo_line(r.value, y)
		var edge := y + rest if rest < 0.0 else y
		if SCREEN_BOTTOM < edge:
			return
		i += 1


## One centred line: the white text, its shadow and the box behind it (measured with `measure`, `box_dy` lower than the line).
func _text_line(f: SysFont, st: SysFont.State, at: Vector2, fmt: String, shadow: String, pre: Array, post: Array,
		measure: String, box_dy: float) -> void:
	_runs(f.centred(st, at, fmt, [WHITE] + pre + post))
	_runs(f.centred(st, at + SHADOW_AT, shadow, [SHADOW] + pre + post))
	_box(Vector2(at.x, at.y + box_dy), f.advance(st, measure, post))


## Kind 7's line: the role, always the box after its text.
func _role_line(f: SysFont, st: SysFont.State, y: float, text: String, palette: int, index: int) -> void:
	var at := Vector2(TEXT_X, y)
	_runs(f.centred(st, at, FMT_ROLE, [WHITE, palette, index, text]))
	_runs(f.centred(st, at + SHADOW_AT, FMT_ROLE_SHADOW, [SHADOW, text]))
	_box(at, f.advance(st, FMT_ROLE_MEASURE, [text]))


## Kind 8: the pen's position at x = 300 - the left string's width (the integers of FUN_0036bb30), each side's box.
func _sides_line(f: SysFont, st: SysFont.State, y: float, left: String, right: String) -> void:
	var a := f.advance(st, FMT_SIDES_MEASURE, [left])
	var x := SIDES_X - a.x
	var top := y - a.y * 0.5
	_runs(f.apply(st, FMT_SIDES, [int(top), WHITE, int(x), left, right]))
	_runs(f.apply(st, FMT_SIDES_SHADOW, [int(top + SHADOW_AT.y), SHADOW, int(x + 1.0), left, right]))
	if a.x > 0.0:
		_box(Vector2(SIDES_X - a.x * 0.5, y + 1.0), Vector2(a.x, a.y))
	var b := f.advance(st, FMT_MEASURE, [right])
	if b.x > 0.0:
		_box(Vector2(b.x * 0.5 + SIDES_RIGHT, y + 1.0), b)


## Kind 9: two names at x = 200 and 440.
func _pair_line(f: SysFont, st: SysFont.State, y: float, left: String, right: String) -> void:
	var names := [left, right]
	for k in 2:
		var at := Vector2(NAME_PAIR_X[k], y)
		_runs(f.centred(st, at, FMT_NAME, [WHITE, names[k]]))
		_runs(f.centred(st, at + SHADOW_AT, FMT_NAME_SHADOW, [SHADOW, names[k]]))
	for k in 2:
		_box(Vector2(NAME_PAIR_X[k], y + 1.0), f.advance(st, FMT_MEASURE, [names[k]]))


## Kind 0xc: the title line, the copyright scaled to TITLE_WIDTH; its height.
func _title_line(f: SysFont, st: SysFont.State, y: float) -> float:
	if not (y < SCREEN_BOTTOM):
		return 0.0
	var a := f.advance(st, FMT_WIDTH, [GameFlow.COPYRIGHT])
	var k := minf(TITLE_WIDTH / a.x, 1.0) if a.x > 0.0 else 1.0
	_runs(f.centred(st, Vector2(TEXT_X, y), FMT_TITLE, [k, k, GameFlow.COPYRIGHT]))
	_box(Vector2(TEXT_X, y + 1.0), a * k)
	return a.y * k


## Kind 0x10: the logo's sprite put at (320, y) while any of it is on the screen, with its box; the line's height.
func _logo_line(index: int, y: float) -> float:
	var size := _logo_size(index)
	for s in sprites:
		if s.logo == index:
			if SCREEN_BOTTOM <= y or y <= -size.y:
				s.mode = 1
			else:
				s.target = Vector3(LOGO_X, y, LOGO_Z)
				s.mode = 0
	if size.x > 0.0 and size.y > 0.0 and box_visible(y + size.y * 0.5, size.y + LOGO_BOX_MARGIN):
		items.append({kind = ITEM_BOX, z = LOGO_BOX_Z, at = Vector2(LOGO_X, y + size.y * 0.5),
				size = size + Vector2.ONE * LOGO_BOX_MARGIN, radius = LOGO_BOX_RADIUS})
	return size.y + ROW


## The box behind a text of advance `a` centred on `at`.
func _box(at: Vector2, a: Vector2) -> void:
	if a.x > 0.0 and box_visible(at.y, a.y + BOX_PAD.y):
		items.append({kind = ITEM_BOX, z = BOX_Z, at = at, size = a + BOX_PAD, radius = BOX_RADIUS})


## FUN_00126b50's cull: a box of height `h` centred at `y` is drawn while y + h >= 0 and y - h <= 448.
static func box_visible(y: float, h: float) -> bool:
	return y + h >= 0.0 and y - h <= SCREEN_HEIGHT


func _runs(r: Array) -> void:
	runs.append_array(r)


## Kind 7's palette rule (FUN_00200338): all capitals except that a lower-case letter reached after at most one capital makes the
## mixed-case palette.
static func _mixed_case(s: String) -> bool:
	var caps := 0
	for i in s.length():
		var c := s.unicode_at(i)
		if c >= 0x41 and c <= 0x5a:
			caps += 1
		elif c >= 0x61 and c <= 0x7a:
			return caps <= 1
	return false


## The frame's drawn sprites in the items, far to near.
func collect() -> void:
	for s in sprites:
		if not s.vis:
			continue
		if s.logo >= 0:
			items.append({kind = ITEM_LOGO, z = s.pos.z, at = s.centre(), size = s.size, alpha = s.alpha, logo = s.logo})
		else:
			items.append({kind = ITEM_PICTURE, z = s.pos.z, at = s.centre(), size = s.size, alpha = s.alpha, slot = s.slot})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.z > b.z)


## FUN_00126b50's geometry for a box at `at` of `size` with corner `radius`: the triangles {points, colours} of the fan (the
## inner polygon: the centre's alpha BOX_ALPHA, the rim's BOX_ALPHA x BOX_FACTOR) and of the strip to the outline (alpha to 0),
## black.  A point (cos, sin) of an angle of BOX_ANGLES goes to x = at.x + cos x half width, y = clamp(at.y + sin x 2 x half
## height, at.y -+ half height).
static func box_triangles(at: Vector2, size: Vector2, radius: float) -> Array:
	var hw := size.x * 0.5
	var hh := size.y * 0.5
	var iw := hw - radius
	var ih := hh - radius
	var core := Color(0, 0, 0, BOX_ALPHA * BOX_FACTOR)
	var clear := Color(0, 0, 0, 0)
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	for a in BOX_ANGLES:
		var c := cos(a * TAU)
		var s := sin(a * TAU)
		inner.append(Vector2(at.x + c * iw, clampf(at.y + s * ih * 2.0, at.y - ih, at.y + ih)))
		outer.append(Vector2(at.x + c * hw, clampf(at.y + s * hh * 2.0, at.y - hh, at.y + hh)))
	var out := []
	var mid := Color(0, 0, 0, BOX_ALPHA)
	for i in inner.size() - 1:
		out.append({points = PackedVector2Array([at, inner[i], inner[i + 1]]), colours = PackedColorArray([mid, core, core])})
	for i in inner.size() - 1:
		out.append({points = PackedVector2Array([inner[i], outer[i], inner[i + 1]]), colours = PackedColorArray([core, clear, core])})
		out.append({points = PackedVector2Array([outer[i], outer[i + 1], inner[i + 1]]), colours = PackedColorArray([clear, clear, core])})
	return out
