class_name LegendKarmaHud
extends Node2D
## KARMANBO's texts (engine/legend_karma.gd; B03 FUN_002fd4a8), a child of the battle HUD (BoutHud: the game's 640 x 448 frame).
## Each text: a black band behind the name (FUN_00124f60, mode 0x44: y + 6 .. y + 18 across the name's width x -0.2, 0.3, 0.7
## and 1.2, alpha 0 / 204 x alpha / 204 x alpha / 0), the value's black copy at (x + 2, y + 22), the value at (x, y + 20) and
## the name at (x, y), the small system font at the fixed pitch scaled (0.7, 1), white and black at the text's alpha.  The
## game's later draws of a frame lie behind: the band under the shadow under the texts, newer texts under older ones.  Not drawn
## under the result lock DAT_00419d4c.  [C code; L: the older text tasks draw first]

const VALUE_DROP := 20.0
const SHADOW := Vector2(2, 2)
const BAND_Y := [6.0, 18.0]
const BAND_X := [-0.19999999, 0.29999998, 0.7, 1.1999999]
const BAND_ALPHA := 204.0

var sf: SysFont
var items: Array = []                     # this frame's texts (LegendKarma.texts)


func _ready() -> void:
	if sf == null:
		sf = SysFont.shared()


## One game frame: `karma`'s texts, none under the result lock (`locked`).
func step(karma: LegendKarma, locked: bool) -> void:
	items = [] if locked else karma.texts.duplicate(true)
	queue_redraw()


## The band's strip: the corners (each x top then bottom) and their colour words' alphas (black).
static func band(x: float, y: float, width: float, alpha: float) -> Array:
	var points := PackedVector2Array()
	var colours := PackedColorArray()
	var inner := BoutHud.abgr(int(alpha * BAND_ALPHA) << 24)
	for k in 4:
		for dy in BAND_Y:
			points.append(Vector2(x + width * BAND_X[k], y + dy))
			colours.append(inner if k == 1 or k == 2 else Color(0, 0, 0, 0))
	return [points, colours]


func _draw() -> void:
	if sf == null or sf.page(0) == null:
		return
	for i in range(items.size() - 1, -1, -1):
		var t: Dictionary = items[i]
		var width := sf.measure(t.name, SysFont.SMALL, false, LegendKarma.SCALE).x
		var b := band(t.x, t.y, width, t.alpha)
		var p: PackedVector2Array = b[0]
		var c: PackedColorArray = b[1]
		for k in p.size() - 2:
			draw_polygon(PackedVector2Array([p[k], p[k + 1], p[k + 2]]), PackedColorArray([c[k], c[k + 1], c[k + 2]]))
		var value := str(t.value)
		var at := Vector2(t.value_x, t.y + VALUE_DROP)
		sf.draw(self, value, at + SHADOW, SysFont.SMALL, false, 0, Color(0, 0, 0, t.alpha), LegendKarma.SCALE, true)
		sf.draw(self, value, at, SysFont.SMALL, false, 0, Color(1, 1, 1, t.alpha), LegendKarma.SCALE, true)
		sf.draw(self, t.name, Vector2(t.x, t.y), SysFont.SMALL, false, 0, Color(1, 1, 1, t.alpha), LegendKarma.SCALE, true)
