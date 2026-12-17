class_name SettingsHint
extends Control
## The remake's own start-up hint: "PRESS F2 FOR GAME OPTIONS" (SettingsMenu.OPEN_KEY) in the game's small system font (SysFont,
## docs/05 4.1: the bout's skip prompt's) at the foot of the game's 640 x 448 frame, held HOLD game frames from the arcade's start,
## then faded out over FADE.  Not the game's: the arcade has no such text.  The arcade (game/arcade.gd) steps it once a game frame
## and ends it when the menu opens.  Without sys_font.glb it falls back to Godot's default font.

const TEXT := "PRESS F2 FOR GAME OPTIONS"
const HOLD := 300                          # game frames shown at full strength (about 5 s at 59.94 Hz)
const FADE := 60                           # game frames of the fade-out
const CENTRE := Vector2(320, 424)          # on the 640 x 448 frame (BoutHud.SCREEN): at its foot, under the start line (y 334 .. 408)
const PALETTE := 0                         # the palette of the game's plain hints (BoutHud.TEXT_PALETTE, the help title's)
const COLOUR := Color(0.88, 0.88, 0.88)    # the help title's `#C` 0xffe0e0e0
const SHADOW := Color(0, 0, 0)
const FALLBACK_SIZE := 13

var frame := 0                             # game frames since the start


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The hint's strength this frame: 1 while held, falling to 0 over the fade.
func alpha() -> float:
	return clampf(1.0 - float(frame - HOLD) / FADE, 0.0, 1.0)


func done() -> bool:
	return frame >= HOLD + FADE


## One game frame.
func step() -> void:
	if done():
		return
	frame += 1
	visible = not done()
	queue_redraw()


## Gone at once (the menu opened: the hint has served).
func finish() -> void:
	frame = HOLD + FADE
	visible = false


func _draw() -> void:
	var a := alpha()
	if a <= 0.0:
		return
	var r := BoutHud.fit_rect(size)
	draw_set_transform_matrix(Transform2D(0, r.size / BoutHud.SCREEN, 0, r.position))
	var sf := SysFont.shared()
	if sf.ok:
		sf.draw_centred(self, TEXT, CENTRE + Vector2.ONE, SysFont.SMALL, true, PALETTE, Color(SHADOW, a), Vector2.ONE, true)
		sf.draw_centred(self, TEXT, CENTRE, SysFont.SMALL, true, PALETTE, Color(COLOUR, a), Vector2.ONE, true)
	else:
		var font := ThemeDB.fallback_font
		var w := font.get_string_size(TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, FALLBACK_SIZE).x
		var at := CENTRE + Vector2(-w * 0.5, FALLBACK_SIZE * 0.5)
		draw_string(font, at + Vector2.ONE, TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, FALLBACK_SIZE, Color(SHADOW, a))
		draw_string(font, at, TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, FALLBACK_SIZE, Color(COLOUR, a))
	draw_set_transform_matrix(Transform2D.IDENTITY)
