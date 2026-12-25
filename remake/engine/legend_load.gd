class_name LegendLoad
extends RefCounted
## The Legend bout's load screen (mode 0x1b): FUN_001a6b20 at the load counter's frame 0 (scene 8's step FUN_001a7e70 [A10
## 0x1a7e30] case 2, beside the VS set-up and LoadHelp) starts the task of class 0x4d74a8 (FUN_002bb7e8, vtable 0x4b6c20: init
## FUN_002bc790, update FUN_002bc998, draw FUN_002bca18) with both sides' levels (FUN_003004d8(side != the human's side
## DAT_00419716): the run's, the opponent's record's) and their four stats (FUN_002ff1d0).  Its first update (state 1 -> 2,
## FUN_002bc7d8 -> FUN_002bc808) makes two Diagrams as its children (FUN_002bb5f8 under the current task: ResultsScreen.diagram_*,
## the results pack's diamond, the stats' polygon and the crowns) at (200, 280) and (520, 280) at the scale 0.75; it dies once the
## memory profile DAT_00419702 leaves 2 (the load's end), its children with it [L: the kill reaches the children].  Its draw: "Lv."
## (0x6000066) at (50, 324) and (370, 324) and the levels at x 96 and 416 ("%d"), through FUN_00190bd8 (black 3 pixels lower
## right, then grey) on the reset with "$P1#F#Z" (proportional, font 1, depth 0.081), the numbers at "$P0" (fixed pitch); then the
## Diagrams' labels (FUN_002c2da0).
## docs/05 4.6 "The load's intro".  [C code; B03 addresses]

const DIAGRAM_AT := [Vector2(200, 280), Vector2(520, 280)]
const DIAGRAM_SCALE := 0.75
const LV := [0x6000066, "Lv."]
const LV_AT := [Vector2(50, 324), Vector2(370, 324)]
const LV_VALUE_X := [96.0, 416.0]
const TEXT_SETUP := "$P1#F#Z"              # 0x4d7578 with 1 and DAT_004d7590 (0.081)
const TEXT_ARGS := [1, 0.08099999]
const VALUE_SETUP := "$P0"                 # 0x4d7580
const VALUE := "%d"                        # 0x4d7588

var levels := [1, 1]                       # +0x60 / +0x64: the sides' levels
var stats := [PackedByteArray(), PackedByteArray()]   # +0x68 .. +0x87: the sides' STR, DEX, VIT, LUC
var state := 1                             # +0x5c: 1 until the first update makes the Diagrams, then 2
var dead := false                          # +0x25


## FUN_002bb7e8: side 0's and side 1's levels and stats.
func _init(lv: Array, st: Array) -> void:
	for s in 2:
		levels[s] = int(lv[s]) if s < lv.size() else 1
		stats[s] = PackedByteArray(st[s]) if s < st.size() else PackedByteArray([0, 0, 0, 0])


## FUN_001a6b20's: the levels and stats [the run's, the opponent's] of a bout whose human is side `human`.
static func of_human(human: int, lv: Array, st: Array) -> LegendLoad:
	return LegendLoad.new([lv[1], lv[0]], [st[1], st[0]]) if human == 1 else LegendLoad.new(lv, st)


## FUN_002bc998 with the memory profile `profile`.
func step(profile: int) -> void:
	if dead:
		return
	if state == 1:
		state = 2                              # FUN_002bc7d8: the Diagrams
	if profile != BattleLoad.PROFILE_LOAD:
		dead = true


## The Diagrams exist (from the first update until the task dies).
func diagrams_shown() -> bool:
	return not dead and state == 2


## The frame's draws: FUN_002bca18, then the Diagrams' labels.
func draws(f: SysFont) -> Array:
	if dead:
		return []
	var w := ResultsScreen._Writer.new(f)
	var st := SysFont.State.new()
	w.apply(st, "#C", [ResultsScreen.GREY])        # FUN_00190990
	w.apply(st, TEXT_SETUP, TEXT_ARGS)
	var lv := TextBank.shared().text(LV[0], LV[1])
	for s in 2:
		w.text(st, LV_AT[s], lv)
	w.apply(st, VALUE_SETUP)
	for s in 2:
		w.text(st, Vector2(LV_VALUE_X[s], LV_AT[s].y), VALUE % levels[s])
	var out: Array = w.out
	if diagrams_shown():
		for s in 2:
			out.append_array(ResultsScreen.diagram_texts(f, DIAGRAM_AT[s], stats[s], DIAGRAM_SCALE))
	return out
