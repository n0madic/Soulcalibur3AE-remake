class_name BoutHud
extends Node2D
## The battle HUD of scene 8 (docs/05 4.4), drawn in the game's 640 x 448 frame from the sprite pack a2/0005 chunk 3
## (`hud.glb`, `extras.sc3_hud`: 19 textures; a sprite's UVs are in units of the texture's GS size, its power-of-two width and
## height) and the system fonts (SysFont).  `step` runs once a game frame on the bout's memory, `_draw` draws the frame's state.
## Ported from B03 (the controller FUN_002df1e0 / FUN_002df680: the top anchor (320, 36), the offsets DAT_0043793c .. 48 are 0):
## * the frame `Frame` (FUN_002da7b0 / FUN_002da9e0): a mirrored pair of sprites in three passes, the centre crest of texture 1,
##   the bars' frames and their ends of texture 0;
## * the life bars `Life` (FUN_002dabf0, FUN_002db0a0 / FUN_002daea0): a slanted strip of 4 vertices from 55.5 px off the centre,
##   214 px x the bar `+0x3a18` / 240 long (P1 to the left), fed while the HUD flag DAT_00419818 (RoundFlow.G_HUD) is set
##   (FUN_001ddc58); its colour the gradient of FUN_001ea6c0 by the life per 240 `+0x3a00`, in Legend under 10 s the trailing
##   side's bar hue 0.375 in the timer's red half (FUN_002dcb30 -> FUN_002dfb28 / FUN_002dfb50, HSV at value 0.9);
## * the chips of a drop of kind 3 (HitReact.G_BAR_KIND, the lowest bit of +0x3a1c): FUN_002db2e8 spawns the lost length as a
##   red piece that falls and fades (FUN_002dbb28: 50 frames), shakes, slides or flies by its kind (the fighter's states at the
##   drop), with a white slash (FUN_002dbd00) and a burst of texture 2 (class 0x4bb5d8, 5 frames);
## * the round marks `Point` (FUN_002dd020 / FUN_002dd310): the rounds to win (+0x39cc, above 8 one in modes 1, 3, 0xb, 0xd,
##   0x12, 0x19, 0x1a: FUN_001b1060) as gems 20 px apart, red for the rounds won (+0x39c8); a new win draws its gem red at
##   alpha 0.15 t under the empty one until the next round and starts the glow of texture 4 (FUN_002dd968, update
##   FUN_0038b190: 300 frames);
## * the timer `Timer` (FUN_002dcb30): the round clock in the large system font, scale (0.5, 0.65) (0.4 wide above 99, at most
##   999), the letter spacing -5, centred on the anchor; under 10 s it blinks red (colour code 2, else 0xe) at a phase that
##   advances by (10 - t) / 60 a frame; a negative clock shows the infinity glyphs 0x90 0x91 at (0.8, 0.55);
## * the names `Name` (FUN_002ddd20): the fighter's upper-case name (sc3_profile_name_upper, Roster.name_of) in the small font,
##   colour code 14, proportional, scale (0.7, 1.1) squeezed to 105.7 px, at 320 - 244 (P1) / 320 + 246 - width, 9 px below
##   the anchor, over two blue bars (FUN_00123a60); in Legend the computer's side shows its record's name (FUN_002de0c0 ->
##   FUN_002ffac8, the ranks 1 .. 4);
## * the recoverable chips of kind 2 (FUN_002dc108, update FUN_002dc718, draw FUN_002dca10): the stored loss as a red strip from
##   the bar's end, the newest only (a new loss or a kind-3 chip ends it), its far end shaking under a hit class above 1, shrinking
##   back over 20 frames once the fighter's hit count +0x3a58 is 0 (or 90 frames after a K.O.), with two puffs of the smoke sheet
##   (class 0x4bb5a8, update FUN_0038b0d0: 7 frames);
## * the trophy counts `Trophy` (FUN_002de120, update FUN_002de2f8, draw FUN_002de370): a side's versus streak (RoundFlow.trophy,
##   FUN_001e5aa8) as a chess piece (FUN_002da6a0) at (320 -/+ 280, 416) and its number in the medium font, colour code 8;
## * the Legend panel `Karman` (mode 0x1b; FUN_002de5e8, update FUN_002de890, draw FUN_002dec28; `legend`): Lv. and a band
##   under the bar on both sides, the run's eight battle dots on the human's (the current one blinking white, a glow on it at
##   phase 3, class 0x4bb548 / FUN_0038b368), the medal and the record's `PK` trophy on the computer's.
## The draw order follows the sprites' priorities (the negated +0x38 / +0x78: frame, marks, trophies and panel 0.3, life and the
## kind-2 chips 0.5, falling chips 0.7, glows, burst and smoke 0.9, drawn upward), the font's on top; textures 2, 3 and 4 (black
## backgrounds, mode 0x48) add, the others blend.  The HUD's slide in / out (FUN_002df860 / FUN_002df8f8 / FUN_002dfa78) has no
## caller and its swapped sides (+0x85) are mode 0x12's (FUN_002df1e0's argument), which the arcade never sets: not ported.

const PATH := "res://assets/hud.glb"
const SCREEN := Vector2(640, 448)
const WIDE_ART := 1.2443748712539673         # B03 0x391f9c (`widened`)
const TOP := Vector2(320, 36)                # FUN_002df1e0: 320 + DAT_0043793c, 36 + DAT_00437940

# a sprite's anchor mode (FUN_00110128: its flags >> 4 & 3)
const FROM_LEFT := 1                         # 0x10: from the anchor to the right
const FROM_RIGHT := 2                        # 0x20: from the anchor to the left
const CENTRED := 0                           # 0 / 0x30: the size is the half extent, one more pixel right and down

const TEX_FRAME := 0
const TEX_CREST := 1                         # the crescent and the colour strips
const TEX_BURST := 2
const TEX_GLOW := 4

# Frame: [texture, UV rectangle (GS units), offset of the right sprite (the left one mirrored), size]
const FRAME_PASSES := [
	[TEX_CREST, Rect2(0.015625, 0.0, 0.71875, 1.0), Vector2(0, -30), Vector2(46, 64)],
	[TEX_FRAME, Rect2(0.0, 0.0, 0.533203125, 1.0), Vector2(38, -25), Vector2(273, 32)],
	[TEX_FRAME, Rect2(0.537109375, 0.0, 0.099609375, 1.0), Vector2(240, 5), Vector2(54, 32)],
]

# Life (FUN_002dabf0 / FUN_002daea0): the strip's corner offsets (top inner, top outer, bottom inner, bottom outer) before the
# length, from the centre's 55.5 px and 8 px above the anchor
const LIFE_IN := 55.5
const LIFE_UP := -8.0
const LIFE_SLANT := 12.0
const LIFE_LONG := 214.0
const LIFE_UV := [Vector2(0.78125, 0.625), Vector2(0.78125, 0.625), Vector2(0.78125, 0.8125), Vector2(0.78125, 0.8125)]
const LIFE_STOPS := [1.0, 1.1999999, 1.41, 1.6199999, 1.8299999, 2.04, 2.25, 2.5]  # DAT_004c4738: life per 240 thresholds
const LIFE_RGB := [Vector3(0, 230, 0), Vector3(48, 192, 144), Vector3(32, 32, 255), Vector3(32, 128, 240),
		Vector3(128, 160, 192), Vector3(176, 192, 224), Vector3(240, 240, 248), Vector3(240, 240, 248)]   # DAT_00429f90
const LEGEND_HUE := 0.375
const HSV_VALUE := 0.9

# chips (FUN_002db2e8 / FUN_002dbb28 / FUN_002dbd00)
const CHIP_KIND := 3                         # the bar kind that spawns a falling piece
const CHIP_STORE := 2                        # the bar kind that stores the loss for a recoverable piece
const CHIP_UV := [Vector2(0.765625, 0.625), Vector2(0.765625, 0.625), Vector2(0.859375, 0.8125), Vector2(0.859375, 0.8125)]
const CHIP_COLOUR := Color(0.98399997, 0.203, 0.175)
const CHIP_FALL := 4                         # the chip's motions: a plain fall
const CHIP_FLY := 6                          # (+0x2390) flies outward and spins
const CHIP_SLIDE := 7                        # (+0x2383) slides down and in
const CHIP_JOLT := 0xd                       # (the lowest hit bit 0) shakes
const CHIP_SHAKE := 0xe                      # (other bits, guard break +0x25cc 0x1a, +0x23b1, +0x2384) shakes
const BURST_FRAMES := 5
const BURST_XY := [Vector2(-24, 33), Vector2(76, 18), Vector2(-24, -14), Vector2(26, -37)]
const BURST_UV := [Vector2(1, 0), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)]

# the recoverable chip of kind 2 (FUN_002dc108 / FUN_002dc718) and its smoke (class 0x4bb5a8, FUN_0038b0d0)
const KEEP_SHAKE_T := 0.049999997            # +0x178 a frame
const KEEP_SHRINK := 0.5                     # +0x17c at the start of the shrink, then + 0.15 a frame
const KEEP_SHRINK_STEP := 0.14999999
const KEEP_FADE := 0.59999996                # the vertices' alpha while it shrinks (0x3f199999)
const KEEP_WAIT := 90.0                      # frames after a K.O. (life below the KO line +0x3a14) before it shrinks
const KEEP_CLASS := 1                        # it shakes while the fighter's hit class +0x3a68 is above this
const SMOKE_FRAMES := 7                      # +0x26
const SMOKE_HALF := Vector2(20, 20)
const SMOKE_JITTER := 6.0                    # each point + (6 r - 3)
const SMOKE_GAP := Vector2(12, -12)          # the second puff's offset (x outward)
const SMOKE_DRIFT := 5.0                     # x outward a frame; y +1 / -1
const SMOKE_CELLS := 4                       # texture 3: a 4 x 4 sheet (the UV table 0x43a120)
const TEX_SMOKE := 3

# Trophy (FUN_002de120 / FUN_002de370)
const BOTTOM := Vector2(320, 416)            # FUN_002df1e0's bottom anchor: 320 + DAT_00437944, 416 + DAT_00437948
const TROPHY_X := 280.0                      # the sprite's offset, -280 for P1
const TROPHY_HALF := Vector2(16, 20)
const TROPHY_MAX := 999
const TROPHY_STEPS := [3, 5, 10, 25, 50, 100]   # FUN_002da6a0: the pieces 5 (pawn) .. 11 (king) by the count
const TEX_PAWN := 5
const TROPHY_HIDDEN_MODE := 0xf
const TROPHY_MATCH_MODES := [3, 0x19]        # FUN_002de2f8: shown on the match code 0xe outside the replay state 3
const TROPHY_MATCH_CODE := 0xe
const TROPHY_REPLAY := 3
const NUMBER_MEASURE := "$m$b1#z#M%d"        # 0x4d8428
const NUMBER_CODE := "$m$b1#c"               # 0x4d8438, with the colour code 8
const NUMBER_DRAW := "#X#Y#z#A#M%d"          # 0x4d8388
const NUMBER_PALETTE := 8
const NUMBER_SCALE := 0.799999952                    # 0x3f4ccccc (0.6428 under a 16:9 OSD screen type)
const NUMBER_SPACING := -1.0

# Karman (FUN_002de5e8 / FUN_002de890 / FUN_002dec28)
const KARMAN_UP := -335.0                    # its sprite's offset y (x as the trophy's)
const MEDAL_HALF := Vector2(16, 32)
const TEX_MEDAL := 11                        # + the rank 1 .. 3: textures 12 .. 14
const DOT_HALF := Vector2(8, 8)
const DOTS := 8
const DOT_STEP := 12.0                       # dot i: x (12 i - 19) outward, y -13; from i = 4 also 54 back inward, y -1
const DOT_START := -19.0
const DOT_ROW2 := 54.0
const DOT_UP := [-13.0, -1.0]
const TEX_DOT_TO_COME := 15
const TEX_DOT_WON := 16                      # frame 0x11, red: the battle's rounds-lost word is 0 [C code + picture]
const TEX_DOT_LOST := 17                     # frame 0x12, blue
const TEX_DOT_NOW := 18
const DOT_BLINK := 0.012499999              # the current dot's alpha 0.55 - 0.25 cos(+0x28 x this), in turns
const LV_X := 37.0                           # the Lv. text: x 37 outward from the sprite's point (right-aligned on P2's), y 9 below
const LV_Y := 9.0
const LV_MEASURE := "$m$b1#z#MLv. %d"        # 0x4d8448
const LV_DRAW := "#X#Y#z#A#MLv. %d"          # 0x4d8458
const BAND_X := [[0.0, 135.0, 175.0], [640.0, 505.0, 465.0]]   # the band's strip, x of its three vertex pairs by side
const BAND_Y := [79.0, 88.0]
const BAND_COLOURS := [0x90000000, 0x90000000, 0]              # DAT_004d8470: ABGR words, the pairs' colour
const RANK_BANDS := [0xcc0000a5, 0xcca56000, 0xcc00a500]       # FUN_002dec28: the computer's band for the ranks 1 / 2 / 3
const GLOW_PHASE := 3                        # FUN_002de890: the dot's glow at phase 3, frame 2 (class 0x4bb548)
const GLOW_AT := 2
const DOT_GLOW_COLOURS := [[Color(0.75, 0.75, 1.0), Color(1.0, 0.25, 0.25)], [Color(0.25, 0.25, 1.0), Color(1.0, 0.65, 0.65)]]

# Point (FUN_002dd020 / FUN_002dd310)
const MARK_X := 40.0
const MARK_STEP := 20.0                      # 16.072325 under a 16:9 OSD screen type (FUN_0012cfb8); the arcade's is 4:3
const MARK_Y := 5.0
const MARK_SIZE := Vector2(18, 32)
const GEM_WON := Rect2(0.6640625, 0.0, 0.03515625, 1.0)
const GEM_EMPTY := Rect2(0.69921875, 0.0, 0.03515625, 1.0)
const MARK_FADE := 0.14999999
const MARK_CAP := 8
const MARK_CAP_MODES := [1, 3, 0xb, 0xd, 0x12, 0x19, 0x1a]
const GLOW_COLOURS := [Color(0.75, 0.75, 1.0), Color(1.0, 0.25, 0.25)]
const GLOW_SPIN := [1.0 / 75.0, -1.0 / 110.0]
const GLOW_HALF := 18.0
const GLOW_FRAMES := 300.0

# Timer (FUN_002dcb30)
const TIMER_SCALE := Vector2(0.5, 0.65)
const TIMER_WIDE := 0.39999998
const TIMER_INF_SCALE := Vector2(0.79999995, 0.54999995)
const TIMER_INF := "\u0090\u0091"
const TIMER_SPACING := -5.0
const TIMER_MAX := 999
const TIMER_PALETTE := 0xe
const TIMER_RED := 2
const TIMER_BLINK := 10.0

# Name (FUN_002ddd20)
const NAME_SCALE := Vector2(0.7, 1.0999999)
const NAME_FIT := 105.69994
const NAME_PALETTE := 14
const NAME_X := [-244.0, 246.0]
const NAME_Y := 9.0
const NAME_BAR_Y := 7.0
const NAME_BARS := [0xcccc3030, 0x80cc3030]      # ABGR words, the lower bar's and the upper's
const MODE_NO_NAMES := 0xf

# The battle start's texts (RoundFlow.stage_intro / _skip; docs/03 2.4.1 "The battle start"), drawn whatever the HUD flag
const TITLE_RIGHT := 620.0                   # the music title, its right edge (620 - FUN_0011fa78's width), format "$s$P1#C#X#Y"
const TITLE_Y := 380.0                       # DAT_004c1ef8 (a double)
const TITLE_NOTE := "\u00b5"                 # the format's byte 0xb5 before the title: the system font's note glyph
const TITLE_COLOUR := Color(0.0, 1.0, 0.0)   # #C 0xff00ff00 (its bytes / 255)
const SKIP_CENTRE := Vector2(320.0, 420.0)   # PRESS START BUTTON TO SKIP (FUN_0011f6c8 centred, "$P0$s#C", #C -1)
const SKIP_BLINK := 0x10                     # drawn while the frame counter DAT_00398f88 has this bit
const REPLAY_RIGHT := Vector2(600.0, 40.0)   # "REPLAY" (the K.O. replay, phase 4: RoundFlow.replay_text), its right edge
const REPLAY_COLOUR := Color(0xe0 / 255.0, 0xe0 / 255.0, 0xe0 / 255.0)   # FUN_00190990's #C 0xffe0e0e0; "$m" font 1, the reset's
                                             # fixed pitch, FUN_00191018 right-aligned (docs/06 2) [C code]
const TEXT_PALETTE := 0                      # the formats set no $c [L]

var tex: Array = []                          # Texture2D by index (null: missing)
var gs: Array = []                           # Vector2: each texture's GS size
var sf: SysFont
var shown := false
var rate := [0.0, 0.0]                       # the bars' rates (+0x138)
var colour := [Color(), Color()]
var marks := [0, 0]
var won := [0, 0]
var seen := [0, 0]                           # the rounds-won word as last read: one FUN_002dfc40 a win, past the marks too
var mark_t := [0.0, 0.0]                     # +0x16c: frames since the newest win, 0 none
var stored := [0.0, 0.0]                     # the life object's +0x13c: the loss of kind-2 drops not yet shown
var chips: Array = []
var bursts: Array = []
var glows: Array = []
var keeps: Array = []                        # the recoverable chips of kind 2 (the newest lives)
var smokes: Array = []
var round_flow: RoundFlow                    # the bout's round (its trophy counts, RoundFlow.trophy), null: none
var rng := GameRng.seeded(0)                 # libc rand: the chips' bursts and smokes (A10 FUN_002db8a0 / FUN_002dc6c0);
                                             # `step` takes the bout's
var trophy := [0, 0]
var legend := {}                             # the Legend panel's data (LegendFlow.hud_panel), {} outside Legend
var karman_t := 0                            # Karman's +0x28: frames in the mode, 0 in phase 1
var dot_glows: Array = []
var sides := [-1, -1]                        # the computer's and the human's side (DAT_00419d15 / 0x419d16), -1 none
var phase_now := 0                           # the round's phase and its frame (DAT_00419d28 / 0x419d2c)
var phase_frame := 0
var battle := 0                              # the run's battle n (DAT_00419d20)
var won_now := false                         # the human's rounds-lost word is 0 (the dot of phase 3: red; a draw too) [C code]
var match_code := 0
var replay_state := 0
var clock := 0.0
var blink := 0.0                             # the timer's +0x2c
var phase := 0.0                             # the blink phase this frame's timer is drawn with
var names := ["", ""]
var mode := 0
var music_title := ""                        # this frame's music title (RoundFlow.music_title through TextBank), "" none
var skip_prompt := ""                        # this frame's skip prompt (RoundFlow.skip_prompt), "" none
var skip_y := RoundFlow.SKIP_PROMPT_Y        # its y (RoundFlow.skip_prompt_y: lower under the K.O. replay's freeze)
var replay_text := false                     # "REPLAY" this frame
var frame := 0                               # the game's frame counter (the prompt's blink)
var _add: Node2D
var _text: Node2D
var bands: Array = []                    # Rect2s of the 640 x 448 screen drawn black as wide as the window (start_texts): the K.O.
                                          # replay's RoundFlow.REPLAY_BANDS, the attract intro's AttractDirector.BANDS


func _ready() -> void:
	if tex.is_empty():
		load_textures()
	if sf == null:
		sf = SysFont.shared()
	_add = _layer(true)
	_text = _layer(false)
	_add.draw.connect(_draw_add)
	_text.draw.connect(_draw_text)
	get_viewport().size_changed.connect(_fit)
	_fit()


func _layer(additive: bool) -> Node2D:
	var n := Node2D.new()
	if additive:
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		n.material = mat
	add_child(n)
	return n


## The game's 640 x 448 frame on a 4:3 picture centred in the viewport.
func _fit() -> void:
	var r := fit_rect(get_viewport_rect().size)
	scale = r.size / SCREEN
	position = r.position


## The rectangle of that 4:3 picture in a viewport of `size` (the HUD's, the battle load's screen LoadScreen and the select's
## 2D half SelectView2D).
static func fit_rect(size: Vector2) -> Rect2:
	var w := minf(size.x, size.y * 4.0 / 3.0)
	var h := w * 0.75
	return Rect2((size - Vector2(w, h)) * 0.5, Vector2(w, h))


## The pack's textures from hud.glb (tools/convert.py 'hud').
func load_textures() -> void:
	tex.clear()
	gs.clear()
	if not ResourceLoader.exists(PATH):
		push_warning("bout_hud: no %s (make import); the battle HUD is off" % PATH)
		return
	var n := (load(PATH) as PackedScene).instantiate()
	var list := []
	for c in [n] + n.find_children("*", "", true, false):
		var e = c.get_meta("extras") if c.has_meta("extras") else null
		if e is Dictionary and e.has("sc3_hud"):
			list = e.sc3_hud.get("textures", [])
			break
	n.free()
	set_textures(list)


## Textures from PNG data (base64 strings; tests pass their own).
func set_textures(pngs: Array) -> void:
	tex.clear()
	gs.clear()
	for b in pngs:
		var img := Image.new()
		var ok: bool = b is String and img.load_png_from_buffer(Marshalls.base64_to_raw(b)) == OK
		tex.append(ImageTexture.create_from_image(img) if ok else null)
		gs.append(Vector2(_pot(img.get_width()), _pot(img.get_height())) if ok else Vector2.ONE)


static func _pot(n: int) -> int:
	var p := 1
	while p < n:
		p <<= 1
	return p


# ---------------------------------------------------------------- the frame's state

## One game frame: the HUD flag, the bars, chips, marks, glows, timer and names from the bout's memory.
func step(vm: MotionVM, fighters: PackedInt32Array) -> void:
	rng = vm.rng
	var m := vm.m
	var was := shown
	shown = vm.gs16(RoundFlow.G_HUD) != 0
	mode = vm.gs16(HitReact.G_MODE_ID)
	for s in 2:
		var f := fighters[s]
		var bar := m.f32(f + RoundFlow.BAR) / 240.0
		var wins := m.s16(f + RoundFlow.WINS)
		marks[s] = mark_count(m.s32(f + RoundFlow.NEEDED), mode)
		if was and mark_t[s] > 0.0:              # FUN_002dd310 advances it after drawing the mark
			mark_t[s] += 1.0
		if shown and not was:                    # the round set-up FUN_001b13e8: the bar and the won marks set, no chip
			rate[s] = maxf(bar, 0.0)
			won[s] = mini(wins, marks[s])
			seen[s] = wins
			mark_t[s] = 0.0
			stored[s] = 0.0
		elif shown:
			_feed(vm, s, f, bar)
			# sc3_add_round_win's calls, read off the word: won is capped at the marks, the word is not (training)
			for i in maxi(wins - seen[s], 0):
				_win(s)
			if wins < seen[s]:                     # a negative count: FUN_002dd940 sets won to the word, uncapped, and t 0
				won[s] = wins
				mark_t[s] = 0.0
			seen[s] = wins
		colour[s] = life_colour(m.f32(f + AttractDirector.LIFE_PER_UNIT))
		names[s] = Roster.name_of(m.s16(f + MotionVM.F_ID))
	sides = [_side(vm.gs8(Bout.G_COMPUTER_SIDE)), _side(vm.gs8(Bout.G_HUMAN_SIDE))]
	if str(legend.get("name", "")) != "" and sides[0] >= 0:   # FUN_002de0c0: the record's name on the computer's side
		names[sides[0]] = legend.name
	phase_now = vm.gs32(RoundFlow.G_PHASE)
	phase_frame = vm.gs32(RoundFlow.G_PHASE_TIME)
	battle = vm.gs16(RoundFlow.G_BATTLE)
	match_code = vm.gs8(RoundFlow.G_MATCH_CODE)
	replay_state = vm.gs16(MotionVM.G_REPLAY)
	won_now = sides[1] >= 0 and vm.gs8(RoundFlow.G_WINNER) != sides[0]   # the human's rounds-lost word stays 0 (FUN_002fc410)
	if round_flow:
		trophy = [round_flow.trophy[0], round_flow.trophy[1]]
	clock = float(vm.gs32(RoundFlow.G_SECONDS))
	_timer_step(vm)
	_chips_step()
	_keeps_step(m, fighters)
	_glows_step()
	_karman_step()
	queue_redraw()
	if _add:
		_add.queue_redraw()
		_text.queue_redraw()


## The marks a side shows (FUN_001b1060): the rounds to win, one where some modes need more than 8.
static func mark_count(needed: int, game_mode: int) -> int:
	return 1 if needed > MARK_CAP and game_mode in MARK_CAP_MODES else needed


## FUN_001ea6c0: the bar's colour by the life per 240 (+0x3a00), the gradient DAT_00429f90 between the thresholds DAT_004c4738
## (1.0 or below: the first colour's line extended; above 2.5 the last).
static func life_colour(per: float) -> Color:
	var i := 0
	if per != 1.0:
		for k in 7:
			if LIFE_STOPS[k] < per and per < LIFE_STOPS[k + 1]:
				i = k
				break
		if per > LIFE_STOPS[7]:
			i = 7
	var lo: float = LIFE_STOPS[i]
	var hi: float = LIFE_STOPS[i + 1] if i < 7 else LIFE_STOPS[7] + 1.0
	var t := (per - lo) / (hi - lo)
	var a: Vector3 = LIFE_RGB[i]
	var b: Vector3 = LIFE_RGB[mini(i + 1, 7)]
	var c := (a + (b - a) * t) / 255.0
	return Color(clampf(c.x, 0.0, 1.0), clampf(c.y, 0.0, 1.0), clampf(c.z, 0.0, 1.0))


## FUN_002dfb50 -> FUN_0011aed0: (hue mod 6, saturation, value 0.9) to RGB; a negative hue is grey.
static func hsv(hue: float, sat: float) -> Color:
	var h := fmod(hue, 6.0) if hue >= 0.0 else 0.0
	var s := sat if hue >= 0.0 else 0.0
	var k := int(h)
	var f := h - k
	var pure: Vector3 = [Vector3(1, f, 0), Vector3(1 - f, 1, 0), Vector3(0, 1, f), Vector3(0, 1 - f, 1), Vector3(f, 0, 1),
			Vector3(1, 0, 1 - f)][clampi(k, 0, 5)]
	var c := (pure * s + Vector3.ONE * (1.0 - s)) * HSV_VALUE
	return Color(c.x, c.y, c.z)


## FUN_002db0a0: the new rate; a drop of kind 3 spawns a falling chip of the lost length and the length stored before
## (FUN_002db2e8), a drop of kind 2 stores its length for the recoverable chip.
func _feed(vm: MotionVM, s: int, f: int, bar: float) -> void:
	var new := maxf(bar, 0.0)
	var old: float = rate[s]
	rate[s] = new
	if new >= old:
		return
	var at := MotionVM.g(HitReact.G_BAR_KIND) + 4 * s
	var kind := chip_kind(vm.m, f, vm.m.s32(at) if vm.m.has(at, 4) else 0)
	var drop := (old - new) * LIFE_LONG
	if kind == CHIP_KIND:
		var start := TOP + Vector2((LIFE_IN + new * LIFE_LONG) * side_sign(s), LIFE_UP + LIFE_SLANT)
		_chip(vm.m, s, f, drop + stored[s], start)
		stored[s] = 0.0
	elif kind == CHIP_STORE:
		stored[s] += drop
		var start := TOP + Vector2((LIFE_IN + new * LIFE_LONG) * side_sign(s), LIFE_UP + LIFE_SLANT)
		_keep(s, stored[s], start)


static func _side(b: int) -> int:
	return b if b == 0 or b == 1 else -1


## FUN_002dc108: a recoverable chip of the stored length from the bar's end, and its smoke (two puffs, the second 12 px out and
## up; each point jittered by 6 r - 3).
func _keep(s: int, length: float, at: Vector2) -> void:
	keeps.append({side = s, length = length, at = at, shrink = 0.0, wait = 0.0, t = 0.0, n = 0, alpha = 1.0,
			ys = [-LIFE_SLANT, -LIFE_SLANT, 0.0, 0.0], drawn = length, dead = false})
	var p := []
	for i in 2:
		var j := Vector2(rng.libc_float() * SMOKE_JITTER - SMOKE_JITTER * 0.5, rng.libc_float() * SMOKE_JITTER - SMOKE_JITTER * 0.5)
		p.append(at + j + (Vector2(SMOKE_GAP.x * side_sign(s), SMOKE_GAP.y) if i == 1 else Vector2.ZERO))
	smokes.append({side = s, pos = p, frame = 0, life = SMOKE_FRAMES})


## FUN_002dc718 (each recoverable chip's frame) and FUN_0038b0d0 (the smoke's).
func _keeps_step(m: EeMem, fighters: PackedInt32Array) -> void:
	for c in keeps:
		var f := fighters[c.side]
		if c.shrink > 0.0:
			c.shrink += KEEP_SHRINK_STEP
		elif stored[c.side] != c.length:         # a newer loss or a kind-3 chip took the stored length
			c.dead = true
			continue
		elif float(m.s32(f + 0x3a58)) == 0.0 or c.wait > KEEP_WAIT:
			c.shrink = KEEP_SHRINK
			stored[c.side] = 0.0
			c.alpha = KEEP_FADE
			c.ys[1] = c.ys[0]
			c.ys[3] = c.ys[2]
		if m.f32(f + 0x3a0c) < m.f32(f + 0x3a14):
			c.wait += 1.0
		c.t += KEEP_SHAKE_T
		if m.s32(f + 0x3a68) > KEEP_CLASS:
			if c.n & 1 == 0:
				var ct: float = c.t
				var d := 1.0 / (ct * ct * 24.0 + 1.0) * 8.0
				d = -d if c.n & 3 == 0 else d
				c.ys[1] = c.ys[0] + d
				c.ys[3] = c.ys[2] + d
			else:
				c.ys[1] = c.ys[0]
				c.ys[3] = c.ys[2]
		var k: float = c.shrink
		c.drawn = (1.0 - k * k * k * 0.0256) * c.length
		if c.drawn < 0.0:
			c.dead = true
		c.n += 1
	keeps = keeps.filter(func(c): return not c.dead)
	for p in smokes:
		p.life -= 1
		p.frame += 1
		for i in 2:
			p.pos[i] += Vector2(SMOKE_DRIFT * side_sign(p.side), 1.0 if i == 0 else -1.0)
	smokes = smokes.filter(func(p): return p.life > 0)


## FUN_002da6a0: the trophy's chess piece by its count.
static func trophy_texture(n: int) -> int:
	var t := TEX_PAWN
	for k in TROPHY_STEPS:
		if n >= k:
			t += 1
	return t


## FUN_002de2f8: the trophies show with the HUD (hidden in mode 0xf), and in the modes 3 / 0x19 on the match code 0xe outside
## the replay's state 3.
func trophy_shown() -> bool:
	if mode == TROPHY_HIDDEN_MODE:
		return false
	return shown or mode in TROPHY_MATCH_MODES and match_code == TROPHY_MATCH_CODE and replay_state != TROPHY_REPLAY


## FUN_002de890 (Karman's update, mode 0x1b): its count, 0 in phase 1; on the human's panel at phase 3's frame 2 a glow on the
## current battle's dot (class 0x4bb548); FUN_0038b368 (the glows, while phase 3 lasts, 300 frames at most).
func _karman_step() -> void:
	if mode == Legend.MODE:
		karman_t += 1
		if phase_now == 1:
			karman_t = 0
		var h: int = sides[1]
		if h >= 0 and phase_now == GLOW_PHASE and phase_frame == GLOW_AT and battle >= 1:
			dot_glows.append({side = h, centre = dot_centre(h, battle - 1), t = 0.0, a = 1.0, half = 10.0,
					cols = DOT_GLOW_COLOURS[0 if won_now else 1], spin = [0.0, 0.0]})
	for g in dot_glows:
		g.t += 1.0
		var t: float = g.t
		if t < 60.0:
			var fade := t * 0.19999999 if t < 5.0 else 1.0
			g.a = (-cos(TAU * t * 0.016666666) * 0.25 + 0.5) * fade
			g.half = g.a * 60.0 + 15.0
		else:
			g.half = g.a * 60.0 * 0.7 + 19.5
			g.a = -cos(TAU * t * 0.016666666) * 0.125 + 0.375
		g.spin = [t * 0.013333333, -t * 0.009090909]
	dot_glows = dot_glows.filter(func(g): return phase_now == GLOW_PHASE and g.t <= GLOW_FRAMES)


## The point of side `s`'s panel sprite (FUN_002de5e8: the bottom anchor, x -/+ 280, y - 335).
static func panel_point(s: int) -> Vector2:
	return BOTTOM + Vector2(TROPHY_X * side_sign(s), KARMAN_UP)


## Battle dot `i` (0 .. 7) of side `s`'s panel (FUN_002dec28): x (12 i - 19) outward, y -13; the second four 54 back, y -1.
static func dot_centre(s: int, i: int) -> Vector2:
	var sign := side_sign(s)
	var x := (i * DOT_STEP + DOT_START) * sign
	if i >= 4:
		x -= sign * DOT_ROW2
	return panel_point(s) + Vector2(x, DOT_UP[0] if i < 4 else DOT_UP[1])


## FUN_002db0a0's kind: the life update's word (HitReact.G_BAR_KIND), 3 while the fighter is in a guard break (+0x25cc 0x1a)
## or one of the states +0x2384 / +0x23b1 / +0x2594, then by the lowest hit bit (HitReact.low_bit): 0 and 3 give 3, 4 .. 8 give 0.
static func chip_kind(m: EeMem, f: int, word: int) -> int:
	var k := word
	if m.u8(f + 0x2384) != 0 or m.u8(f + 0x23b1) != 0 or m.s16(f + 0x25cc) == 0x1a or m.s16(f + 0x2594) != 0:
		k = CHIP_KIND
	var low := HitReact.low_bit(m.u32(f + 0x3a1c))
	if low == 3:
		k = CHIP_KIND
	if low > 3:
		k = 0
	if low == 0:
		k = CHIP_KIND
	return k


static func side_sign(s: int) -> float:
	return -1.0 if s == 0 else 1.0


## FUN_002db2e8: the chip's motion by the fighter's states at the drop, its burst unless it shakes.
func _chip(m: EeMem, s: int, f: int, length: float, at: Vector2) -> void:
	var low := HitReact.low_bit(m.u32(f + 0x3a1c))
	var k := CHIP_FALL
	if low != 1:
		k = CHIP_SHAKE
	if m.s16(f + 0x25cc) == 0x1a:
		k = CHIP_SHAKE
	if m.u8(f + 0x2383) != 0:
		k = CHIP_SLIDE
	if m.u8(f + 0x2390) != 0:
		k = CHIP_FLY
	if m.u8(f + 0x23b1) != 0 or m.u8(f + 0x2384) != 0:
		k = CHIP_SHAKE
	if low == 0:
		k = CHIP_JOLT
	if m.s16(f + 0x2594) != 0:
		k = CHIP_FALL
	chips.append({side = s, length = length, pos = at, start = at, t = 0.0, vy = -2.0 if k == CHIP_FLY else 0.0, spin = 0.0,
			kind = k, big = m.u32(f + 0x3a68) >= 2, n = 0})
	if k != CHIP_JOLT and k != CHIP_SHAKE:
		var j := []
		for i in 8:
			j.append(rng.libc_float() * 6.0 - 3.0)
		var v := PackedVector2Array()
		for i in 4:
			v.append(Vector2(BURST_XY[i].x * side_sign(s) + j[i], BURST_XY[i].y + j[4 + i]))
		bursts.append({pos = at, v = v, life = BURST_FRAMES})


## FUN_002dbb28 (one frame of each chip) and the burst's fade (0x38b000: alpha = frames left x 0.2).
func _chips_step() -> void:
	for c in chips:
		c.t += 0.049999997
		c.vy += c.t * 0.02
		c.pos.y += c.vy
		if c.kind == CHIP_FLY:
			c.spin += c.t * 0.0019999999 * (1.0 / (c.length * 0.049999997))
			c.pos.x += side_sign(c.side)
			c.vy += 0.099999994
		c.n += 1
	chips = chips.filter(func(c): return chip_alpha(c.t) >= 0.0)
	for b in bursts:
		b.life -= 1
	bursts = bursts.filter(func(b): return b.life > 0)


static func chip_alpha(t: float) -> float:
	return 1.0 - t * t * t * t * 0.0256


## FUN_002dfc40 -> FUN_002dd968 / FUN_002ddc60: one more mark won, its fade from frame 1 and its glow.
func _win(s: int) -> void:
	won[s] = mini(won[s] + 1, marks[s])
	mark_t[s] = 1.0
	if marks[s] > 0:
		var x: float = MARK_SIZE.x * 0.5 + MARK_X + (won[s] - 1) * MARK_STEP
		glows.append({side = s, centre = TOP + Vector2(x * side_sign(s), MARK_Y + MARK_SIZE.y * 0.5), t = 0.0, a = 1.0,
				half = GLOW_HALF, spin = [0.0, 0.0]})


## FUN_0038b190: a glow's growth, pulse and spin; it ends after 300 frames.
func _glows_step() -> void:
	for g in glows:
		g.t += 1.0
		var t: float = g.t
		if t < 60.0:
			var fade := t * 0.19999999 if t < 5.0 else 1.0
			g.a = (-cos(TAU * t / 60.0) * 0.25 + 0.25 + 0.35) * fade
			g.half = g.a * 24.0 * 5.0
		else:
			var size: float = g.a * 24.0 * 5.0
			g.half = minf(size * 0.5 + 20.0, size + (t - 60.0) * 2.0)
			g.a = -cos(TAU * t / 60.0) * 0.125 + 0.125 + 0.35
		g.spin = [t * 0.013333333, -t * 0.009090909]
	glows = glows.filter(func(g): return g.t <= GLOW_FRAMES)


## FUN_002dcb30's blink phase as it draws: back to 0 at exactly 10 s; under 10 s the colour by the phase, then the phase on by
## (10 - t) / 60.
func _timer_step(vm: MotionVM) -> void:
	if not shown:
		return
	if clock == TIMER_BLINK:
		blink = 0.0
	phase = blink
	if clock >= 0.0 and clock < TIMER_BLINK:
		if mode == Legend.MODE:
			_legend_flash(vm)
		blink += (TIMER_BLINK - clock) * 0.016666666


## In Legend under 10 s the bars take their gradient colours again and, in the blink's red half, the bar of the side behind
## the hue 0.375: the human's side (DAT_00419d16) when the human's life x rate (DAT_00419dd0) is below the computer's
## (DAT_00419dcc), else the computer's (DAT_00419d15) (FUN_002dcb30, B03 0x2dcd00 .. 0x2dcd28: c.lt.s, bc1fl).
func _legend_flash(vm: MotionVM) -> void:
	var h := vm.gs32(MotionVM.G_HUMAN)
	var c := vm.gs32(MotionVM.G_COMPUTER)
	if h == 0 or c == 0 or not timer_red(blink):
		return
	var m := vm.m
	var behind := h if EeMem.f(m.f32(h + 0x3a0c) * m.f32(h + 0x3a00)) < EeMem.f(m.f32(c + 0x3a0c) * m.f32(c + 0x3a00)) else c
	colour[clampi(m.s8(behind + MotionVM.F_SLOT), 0, 1)] = hsv(LEGEND_HUE, 1.0)


## FUN_002dcb30: red while the sine (in turns) of the blink phase is not negative.
static func timer_red(phase: float) -> bool:
	return sin(TAU * phase) >= 0.0


# ---------------------------------------------------------------- geometry

## The life strip of side `s` at rate `r` (FUN_002db028 / FUN_002daea0): the GS strip's vertices top inner, top outer,
## bottom inner, bottom outer.
static func life_strip(s: int, r: float) -> PackedVector2Array:
	var sign := side_sign(s)
	var len := r * LIFE_LONG
	var xs := [LIFE_SLANT, len + LIFE_SLANT, 0.0, len]
	var ys := [0.0, 0.0, LIFE_SLANT, LIFE_SLANT]
	var v := PackedVector2Array()
	for i in 4:
		v.append(TOP + Vector2((xs[i] + LIFE_IN) * sign, ys[i] + LIFE_UP))
	return v


## A sprite's rectangle (FUN_00110128) from its anchor point `p`, size and anchor mode.
static func sprite_rect(p: Vector2, size: Vector2, anchor: int) -> Rect2:
	match anchor:
		FROM_LEFT:
			return Rect2(p, size)
		FROM_RIGHT:
			return Rect2(p.x - size.x, p.y, size.x, size.y)
	return Rect2(p - size, size * 2.0 + Vector2.ONE)


## `r` of art for a 16:9 screen on the game's 4:3 one (FUN_00110128: the sprite record's flags 0xc0 under its task's +0x6f bit
## 0x80): `by` times as wide about the screen's middle.
static func widened(r: Rect2, by := WIDE_ART) -> Rect2:
	var mid := SCREEN.x * 0.5
	return Rect2(mid + (r.position.x - mid) * by, r.position.y, r.size.x * by, r.size.y)


## The part of `r` on the screen and the part of the texture region `src` it shows, [rect, source]; the rect empty off the screen.
static func on_screen(r: Rect2, src: Rect2) -> Array:
	var cut := r.intersection(Rect2(Vector2.ZERO, SCREEN))
	if not cut.has_area():
		return [Rect2(), Rect2()]
	var k := src.size / r.size
	return [cut, Rect2(src.position + (cut.position - r.position) * k, cut.size * k)]


## A full-screen picture `tex` on the frame `r` of the canvas item `ci`; `wide`: art for a 16:9 screen, its sides cut (`widened`).
static func draw_picture(ci: CanvasItem, tex: Texture2D, r: Rect2, wide: bool) -> void:
	var texels := Rect2(Vector2.ZERO, tex.get_size())
	ci.draw_texture_rect_region(tex, r, on_screen(widened(Rect2(Vector2.ZERO, SCREEN)), texels)[1] if wide else texels)


## Mark `i` of side `s` (FUN_002dd310): P1's are mirrored from the right.
static func mark_rect(s: int, i: int) -> Rect2:
	var p := TOP + Vector2((MARK_X + i * MARK_STEP) * side_sign(s), MARK_Y)
	return sprite_rect(p, MARK_SIZE, FROM_RIGHT if s == 0 else FROM_LEFT)


## The timer's text, scale and colour code (FUN_002dcb30).
static func timer_text(t: float, phase: float) -> Dictionary:
	var n := mini(int(t), TIMER_MAX)
	if n < 0:
		return {text = TIMER_INF, scale = TIMER_INF_SCALE, palette = TIMER_PALETTE}
	var sc := Vector2(TIMER_WIDE if n > 99 else TIMER_SCALE.x, TIMER_SCALE.y)
	var red := t >= 0.0 and t < TIMER_BLINK and timer_red(phase)
	return {text = str(n), scale = sc, palette = TIMER_RED if red else TIMER_PALETTE}


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if tex.is_empty():
		return
	if trophy_shown():
		for s in 2:
			_draw_trophy(s, trophy[s])
	if not shown:
		return
	if mode == Legend.MODE:
		for s in 2:
			_draw_panel(s)
	for pass_ in FRAME_PASSES:
		for s in 2:
			var p: Vector2 = TOP + pass_[2] * Vector2(side_sign(s), 1.0)
			var r := sprite_rect(p, pass_[3], FROM_RIGHT if s == 0 else FROM_LEFT)
			_sprite(self, pass_[0], r, pass_[1], s == 0, Color.WHITE)
	for s in 2:
		for i in marks[s]:
			var r := mark_rect(s, i)
			var flip := s == 0
			# the newest win: the red gem at alpha 0.15 t, then the empty one over it (both opaque discs; the packets go out in
			# order, FUN_0010ee48), so it shows grey under its glow until t returns to 0 with the next round's HUD [C code; L screen]
			if i == won[s] - 1 and mark_t[s] > 0.0:
				_sprite(self, TEX_FRAME, r, GEM_WON, flip, Color(1, 1, 1, clampf(mark_t[s] * MARK_FADE, 0.0, 1.0)))
				_sprite(self, TEX_FRAME, r, GEM_EMPTY, flip, Color.WHITE)
			else:
				_sprite(self, TEX_FRAME, r, GEM_WON if i < won[s] else GEM_EMPTY, flip, Color.WHITE)
	for s in 2:
		_strip(self, TEX_CREST, life_strip(s, rate[s]), LIFE_UV, colour[s])
	for c in keeps:                              # FUN_002dca10: the strip mirrored for P1, from the bar's end
		var sign := side_sign(c.side)
		var xs := [LIFE_SLANT, c.drawn + LIFE_SLANT, 0.0, c.drawn]
		var v := PackedVector2Array()
		for i in 4:
			v.append(c.at + Vector2(xs[i] * sign, c.ys[i]))
		_strip(self, TEX_CREST, v, LIFE_UV, Color(CHIP_COLOUR, c.alpha))
	for c in chips:
		_draw_chip(c)


## FUN_002de370's sprite: the chess piece of count `n` (none below 1) at (320 -/+ 280, 416), P1's U flipped.
func _draw_trophy(s: int, n: int) -> void:
	if n < 1:
		return
	var r := sprite_rect(BOTTOM + Vector2(TROPHY_X * side_sign(s), 0.0), TROPHY_HALF, CENTRED)
	_sprite(self, trophy_texture(mini(n, TROPHY_MAX)), r, Rect2(0, 0, 1, 1), s == 0, Color.WHITE)


## FUN_002dec28's sprites: the band; on the computer's side (DAT_00419d15) the medal of the ranks 1 .. 3 and the record's PK
## trophy (ranks 1 .. 4); on the other the run's eight battle dots, the current one first in white at its blink's alpha, then
## the grey dot over it (both opaque discs, drawn in order) until phase 3's frame 2, from which it shows its result.
func _draw_panel(s: int) -> void:
	var rank := int(legend.get("rank", 0))
	var computer: bool = s == sides[0]
	_band(s, rank if computer else 0)
	var flip := s == 0
	if not computer:
		var now := 1 if phase_now == GLOW_PHASE and phase_frame >= GLOW_AT else 0
		var res: Array = legend.get("results", [])
		for i in DOTS:
			var r := sprite_rect(dot_centre(s, i), DOT_HALF, CENTRED)
			if now == 0 and i == battle - 1:
				var a := 0.25 - cos(TAU * karman_t * DOT_BLINK) * 0.25 + 0.29999998
				_sprite(self, TEX_DOT_NOW, r, Rect2(0, 0, 1, 1), flip, Color(1, 1, 1, a))
			var t := TEX_DOT_TO_COME
			if i < battle + now - 1:
				var won: bool = won_now if i == battle - 1 else (bool(res[i]) if i < res.size() else false)
				t = TEX_DOT_WON if won else TEX_DOT_LOST
			_sprite(self, t, r, Rect2(0, 0, 1, 1), flip, Color.WHITE)
		return
	if rank >= 1 and rank <= 3:
		_sprite(self, TEX_MEDAL + rank, sprite_rect(panel_point(s), MEDAL_HALF, CENTRED), Rect2(0, 0, 1, 1), flip, Color.WHITE)
	if rank >= 1 and rank <= 4:
		_draw_trophy(s, int(legend.get("pk", 0)))


## The panel's band (FUN_00124f60: a 6-vertex strip, untextured, mode 0x44) under the bar from the screen's edge: black at alpha
## 0x90 to 135 px, fading out by 175 px; on the computer's side red / blue / green for the ranks 1 / 2 / 3.
func _band(s: int, rank: int) -> void:
	var words: Array = BAND_COLOURS
	if rank >= 1 and rank <= 3:
		var w: int = RANK_BANDS[rank - 1]
		words = [w, w, w & 0xffffff]
	var v := PackedVector2Array()
	var cols := PackedColorArray()
	for k in 3:
		for y in BAND_Y:
			v.append(Vector2(BAND_X[s][k], y))
			cols.append(abgr(words[k]))
	for k in 4:
		draw_polygon(PackedVector2Array([v[k], v[k + 1], v[k + 2]]), PackedColorArray([cols[k], cols[k + 1], cols[k + 2]]))


## A GS vertex colour word (A B G R bytes, red lowest) of an untextured primitive: the RGB bytes / 255, the alpha (A + 1) >> 1
## over 0x80 (FUN_00124f60).
static func abgr(w: int) -> Color:
	return Color((w & 0xff) / 255.0, (w >> 8 & 0xff) / 255.0, (w >> 16 & 0xff) / 255.0, minf(((w >> 24 & 0xff) + 1 >> 1) / 128.0, 1.0))


func _draw_chip(c: Dictionary) -> void:
	var sign := side_sign(c.side)
	var t: float = c.t
	var at: Vector2 = c.pos
	if c.big or c.kind == CHIP_JOLT or c.kind == CHIP_SHAKE:
		if c.n & 1 == 0:
			var jolt := 1.0 / (t * t * 24.0 + 1.0) * 8.0
			at.y += -jolt if c.n & 3 == 0 else jolt
		else:
			at.y = c.pos.y
	if c.kind == CHIP_SLIDE:
		var d := 6.0 - 1.0 / (t * t * 32.0 + 1.0) * 6.0
		at = c.pos + Vector2(-d * sign, d)
	var xs := [LIFE_SLANT, c.length + LIFE_SLANT, 0.0, c.length]
	var ys := [-LIFE_SLANT, -LIFE_SLANT, 0.0, 0.0]
	var turn := Transform2D(TAU * c.spin, Vector2.ZERO)
	var v := PackedVector2Array()
	for i in 4:
		v.append(at + turn * Vector2(xs[i] * sign, ys[i]))
	_strip(self, TEX_CREST, v, CHIP_UV, Color(CHIP_COLOUR, chip_alpha(t)))
	if c.kind != CHIP_JOLT and c.kind != CHIP_SHAKE and t * 3.0 < 1.0:   # the white slash, shrinking to its end
		var a: Vector2 = c.start + Vector2(sign * 18.0, -18.0)
		var b: Vector2 = c.start + Vector2(-sign * 6.0, 6.0)
		var from := a.lerp(b, t * 3.0)
		draw_line(b, from, Color.WHITE)
		draw_line(b + Vector2(sign, 0), from + Vector2(sign, 0), Color.WHITE)


func _draw_add() -> void:
	if not shown or tex.is_empty():
		return
	for g in glows:
		for k in 2:
			var r := sprite_rect(g.centre, Vector2.ONE * g.half, CENTRED)
			var col: Color = GLOW_COLOURS[k]
			_sprite(_add, TEX_GLOW, r, Rect2(0, 0, 1, 1), g.side == 0, Color(col, g.a), TAU * g.spin[k], g.centre)
	for g in dot_glows:
		for k in 2:
			var r := sprite_rect(g.centre, Vector2.ONE * g.half, CENTRED)
			var col: Color = g.cols[k]
			_sprite(_add, TEX_GLOW, r, Rect2(0, 0, 1, 1), g.side == 0, Color(col, g.a), TAU * g.spin[k], g.centre)
	for p in smokes:                             # the sheet's cell by the frame (the UV table 0x43a120)
		var cell := Vector2(p.frame % SMOKE_CELLS, p.frame / SMOKE_CELLS) / SMOKE_CELLS
		for i in 2:
			_sprite(_add, TEX_SMOKE, sprite_rect(p.pos[i], SMOKE_HALF, CENTRED), Rect2(cell, Vector2.ONE / SMOKE_CELLS), false,
					Color.WHITE)
	for b in bursts:
		var v := PackedVector2Array()
		for p in b.v:
			v.append(b.pos + p)
		_strip(_add, TEX_BURST, v, BURST_UV, Color(1, 1, 1, b.life * 0.19999999))


## The battle start's texts of this frame (RoundFlow): the music title's text id (0 none) and whether the skip prompt shows, in
## the bank's language (TextBank, its English copy without the bank: none).
func start_texts(title_id: int, prompt: bool, frame_count: int, replay := false, prompt_y := RoundFlow.SKIP_PROMPT_Y,
		black_bands: Array = []) -> void:
	var bank := TextBank.shared()
	bands = black_bands
	music_title = bank.text(title_id) if title_id != 0 else ""
	skip_prompt = bank.text(RoundFlow.SKIP_PROMPT) if prompt else ""
	skip_y = prompt_y
	replay_text = replay
	frame = frame_count
	if _text:
		_text.queue_redraw()


func _draw_start_texts() -> void:
	if music_title != "":
		var t := TITLE_NOTE + music_title
		var w := sf.measure(t, SysFont.SMALL, true, Vector2.ONE).x
		sf.draw(_text, t, Vector2(TITLE_RIGHT - w, TITLE_Y), SysFont.SMALL, true, TEXT_PALETTE, TITLE_COLOUR, Vector2.ONE)
	if skip_prompt != "" and frame & SKIP_BLINK:
		sf.draw_centred(_text, skip_prompt, Vector2(SKIP_CENTRE.x, skip_y), SysFont.SMALL, false, TEXT_PALETTE, Color.WHITE, Vector2.ONE)
	if replay_text:
		var w := sf.measure("REPLAY", SysFont.MEDIUM, false, Vector2.ONE).x
		sf.draw(_text, "REPLAY", Vector2(REPLAY_RIGHT.x - w, REPLAY_RIGHT.y), SysFont.MEDIUM, false, TEXT_PALETTE, REPLAY_COLOUR, Vector2.ONE)


func _draw_text() -> void:
	if not bands.is_empty():                            # the K.O. replay's (FUN_001a1fd0) or the attract intro's bands, under the
		var x0 := -position.x / scale.x                 # texts, as wide as the window (the game's frame is the whole 4:3 screen)
		var wide := get_viewport_rect().size.x / scale.x
		for r: Rect2 in bands:
			_text.draw_rect(Rect2(x0, r.position.y, wide, r.size.y), Color.BLACK)
	if sf == null or not sf.ok:
		return
	_draw_start_texts()
	if trophy_shown():
		for s in 2:
			if trophy[s] >= 1:
				_number(s, _trophy_text_x(s), BOTTOM.y + TROPHY_HALF.y + 1.0, NUMBER_MEASURE, NUMBER_DRAW, mini(trophy[s], TROPHY_MAX))
	if not shown:
		return
	if mode == Legend.MODE:
		var rank := int(legend.get("rank", 0))
		var lv: Array = legend.get("levels", [0, 0])
		for s in 2:
			var computer: bool = s == sides[0]
			if computer and rank >= 1 and rank <= 4 and int(legend.get("pk", 0)) >= 1:
				_number(s, _trophy_text_x(s), BOTTOM.y + TROPHY_HALF.y + 1.0, NUMBER_MEASURE, NUMBER_DRAW,
						mini(int(legend.pk), TROPHY_MAX))
			var p := panel_point(s)
			_number(s, p.x - LV_X * side_sign(s), p.y + LV_Y, LV_MEASURE, LV_DRAW, int(lv[1] if computer else lv[0]))
	var tt := timer_text(clock, phase)
	var size := sf.measure(tt.text, SysFont.LARGE, false, tt.scale, TIMER_SPACING)
	var at := Vector2(TOP.x - size.x * 0.5, TOP.y - 3.0 - size.y * 0.5 + 2.0)
	sf.draw(_text, tt.text, at, SysFont.LARGE, false, tt.palette, Color.WHITE, tt.scale, true, TIMER_SPACING)
	if mode == MODE_NO_NAMES:
		return
	for s in 2:
		_draw_name(s)


## The trophy's number: x one past the piece's half width outward from its point.
static func _trophy_text_x(s: int) -> float:
	return BOTTOM.x + (TROPHY_X - TROPHY_HALF.x - 1.0) * side_sign(s)


## FUN_002de370 / FUN_002dec28's numbers from the reset state (FUN_0011fc88(0)): measured with `measure` (scale 0.8 x 1, the
## letter spacing -1), at `x` (less the width on P2's side) and `bottom` less the height, colour code 8 (`$m$b1#c`), then drawn
## with `draw_fmt` at alpha 1.
func _number(s: int, x: float, bottom: float, measure: String, draw_fmt: String, n: int) -> void:
	var st := SysFont.State.new()
	var size := sf.advance(st, measure, [NUMBER_SCALE, 1.0, NUMBER_SPACING, n])
	if s == 1:
		x -= size.x
	sf.apply(st, NUMBER_CODE, [NUMBER_PALETTE])
	for r in sf.apply(st, draw_fmt, [x, bottom - size.y, NUMBER_SCALE, 1.0, 1.0, NUMBER_SPACING, n]):
		sf.draw_run(_text, r, r.modulate)


## The two bars behind a name at `x`, `w` wide in a font `h` high (FUN_00123a60 -> FUN_001234e0, blend 0x44), [rectangle, colour]:
## see-through, 0.8 and 0.5 of the GS's full alpha.
static func name_bars(x: float, w: float, h: float) -> Array:
	var y := TOP.y + NAME_BAR_Y + h * 0.59999996
	return [[Rect2(x, y, w, h * 0.19999999), abgr(NAME_BARS[0])],
			[Rect2(x, y - (h * 0.099999994 + 1.0), w, h * 0.099999994), abgr(NAME_BARS[1])]]


func _draw_name(s: int) -> void:
	var text: String = names[s]
	var size := sf.measure(text, SysFont.SMALL, true, NAME_SCALE)
	var sx := NAME_SCALE.x
	var w := size.x
	if w > NAME_FIT:
		sx = NAME_SCALE.x * NAME_FIT / w
		w = NAME_FIT
	var x: float = TOP.x + NAME_X[s] - (w if s == 1 else 0.0)
	var h := size.y
	for bar in name_bars(x, w, h):
		_text.draw_rect(bar[0], bar[1])
	sf.draw(_text, text, Vector2(x, TOP.y + NAME_Y), SysFont.SMALL, true, NAME_PALETTE, Color.WHITE, Vector2(sx, NAME_SCALE.y))


## A sprite of texture `t` over `r`, its UV rectangle in GS units, the U flipped for `flip`, turned by `turn` radians around `pivot`.
func _sprite(ci: CanvasItem, t: int, r: Rect2, uv: Rect2, flip: bool, col: Color, turn := 0.0, pivot := Vector2.ZERO) -> void:
	if t >= tex.size() or tex[t] == null:
		return
	var u0 := uv.position.x
	var u1 := uv.end.x
	if flip:
		var k := u0
		u0 = u1
		u1 = k
	var corners := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end])
	if turn != 0.0:
		var x := Transform2D(turn, Vector2.ZERO)
		for i in 4:
			corners[i] = pivot + x * (corners[i] - pivot)
	var uvs := [Vector2(u0, uv.position.y), Vector2(u1, uv.position.y), Vector2(u0, uv.end.y), Vector2(u1, uv.end.y)]
	_strip(ci, t, corners, uvs, col)


## A GS triangle strip of four vertices (v0 v1 v2, v1 v2 v3) of texture `t`, UVs in GS units.
func _strip(ci: CanvasItem, t: int, v: PackedVector2Array, uv_gs: Array, col: Color) -> void:
	if t >= tex.size() or tex[t] == null:
		return
	var texture: Texture2D = tex[t]
	var k: Vector2 = gs[t] / texture.get_size()
	var uvs := PackedVector2Array()
	for u in uv_gs:
		uvs.append(u * k)
	var cols := PackedColorArray([col, col, col])
	ci.draw_polygon(PackedVector2Array([v[0], v[1], v[2]]), cols, PackedVector2Array([uvs[0], uvs[1], uvs[2]]), texture)
	ci.draw_polygon(PackedVector2Array([v[1], v[3], v[2]]), cols, PackedVector2Array([uvs[1], uvs[3], uvs[2]]), texture)
