class_name TrainingHud
extends Node2D
## The training task's overlay (game mode 0x1a, engine/training.gd; docs/03 2.4.1 "Training"; B03 FUN_002f9f38), a child of the
## battle HUD (BoutHud: the game's 640 x 448 frame): the CPU mode's text ("$s#X#Y#Z#C%i": the small system font at the fixed pitch,
## colour code 0) at (380, 63), at (60, 63) when the human plays the right side (DAT_00419d16), with a black copy at (x - 1, 65);
## white, or orange (0xff1999ff) while the flash counter +0x6c has bit 4 in the 60 frames after a change; while the human holds
## Start the arrows 0x94 / 0x96 of the medium font at y 62, 20 px left of the text and right of its width, swinging out by
## 8 - (20 - n % 20)^3 x 0.000125 x 8 px (n the frame counter DAT_00398f90); the arrows have no shadow, and the game's later
## calls lie under its earlier ones (the shadow and arrows under the text) [C code].  The pitch is the global text state's:
## the fixed one, set by the credit overlay that runs before it (docs/03 2.4) [C code].
## The hit labels (the label tasks FUN_002faee0, Training.labels): the small font at their x and scale, centred on the line of
## y = 63 + half the height of "COMBO" at scale 1 (FUN_002faca8), white with a black copy at (x - 1, y + 2) under it, both at the
## label's alpha (blend 1); newer ones under older ones (the later draws of a frame lie behind) [C code; L: the older label tasks
## draw first].

## The damage numbers (Training.step_numbers): the large proportional font, a hit's at 0.65 with the colour code 0, a running combo's
## with 8, no shadow; behind the texts [L: they never meet].

const POS := [Vector2(380, 63), Vector2(60, 63)]
const SHADOW := Vector2(-1, 2)
const FLASH_COLOUR := Color8(0xff, 0x99, 0x19)
const ARROW_Y := 62.0
const ARROW_GAP := 20.0
const ARROWS := ["\u0094", "\u0096"]
const SWING := 0x14
const SWING_SIZE := 8.0
const SWING_RATE := 0.00012499999
const LABEL_Y := 63.0
const LABEL_LINE := "COMBO"                # the text whose height sets the labels' centre line

var sf: SysFont
var text := ""
var at := Vector2.ZERO
var colour := Color.WHITE
var arrows := false
var swing := 0.0
var numbers: Array = []                    # this frame's damage numbers (Training.step_numbers)
var labels: Array = []                     # this frame's labels: {text, x, alpha, scale}


func _ready() -> void:
	if sf == null:
		sf = SysFont.shared()


## One game frame: `t` the training, `start` whether the human holds Start, `frames` the frame counter.
func step(t: Training, start: bool, frames: int) -> void:
	text = Training.CPU_NAMES[t.cpu_mode]
	at = POS[1 if t.human_side() == 1 else 0]
	colour = FLASH_COLOUR if t.flashing() else Color.WHITE
	arrows = start
	var i := SWING - frames % SWING
	swing = SWING_SIZE - float(i * i * i) * SWING_RATE * SWING_SIZE
	if sf == null:
		sf = SysFont.shared()
	if not t.measure.is_valid():
		t.measure = label_width
	if not t.measure_total.is_valid():
		t.measure_total = number_size
	numbers = t.step_numbers()
	labels = []
	for l in t.labels:
		if not l.draw.is_empty():
			labels.append({"text": Training.label_text(l), "x": l.draw.x, "alpha": l.draw.alpha, "scale": l.draw.scale})
	queue_redraw()


## The width of `s` in the labels' font at `scale` (Training.measure).
func label_width(s: String, scale: float) -> float:
	return sf.measure(s, SysFont.SMALL, false, Vector2(scale, scale)).x if sf and sf.ok else 0.0


## The size of a damage number at scale 1 (Training.measure_total).
func number_size(s: String) -> Vector2:
	return sf.measure(s, SysFont.LARGE, true, Vector2.ONE) if sf and sf.ok else Vector2.ZERO


## Where a label of `s` at `scale` and `x` is drawn.
func label_at(s: String, x: float, scale: float) -> Vector2:
	var line := sf.measure(LABEL_LINE, SysFont.SMALL, false, Vector2.ONE).y
	var h := sf.measure(s, SysFont.SMALL, false, Vector2(scale, scale)).y
	return Vector2(x, line * 0.5 + LABEL_Y - h * 0.5)


func _draw() -> void:
	if sf == null or sf.page(0) == null or text == "":
		return
	for n: Dictionary in numbers:
		var c: int = n.colour
		sf.draw(self, str(n.value), Vector2(n.x, n.y), SysFont.LARGE, true, n.palette, Color8(c & 0xff, c >> 8 & 0xff, c >> 16 & 0xff, c >> 24 & 0xff),
				Vector2(n.scale, n.scale), true)
	for k in range(labels.size() - 1, -1, -1):
		var l: Dictionary = labels[k]
		var size := Vector2(l.scale, l.scale)
		var p := label_at(l.text, l.x, l.scale)
		sf.draw(self, l.text, p + SHADOW, SysFont.SMALL, false, 0, Color(0, 0, 0, l.alpha), size, true)
		sf.draw(self, l.text, p, SysFont.SMALL, false, 0, Color(1, 1, 1, l.alpha), size, true)
	sf.draw(self, text, at + SHADOW, SysFont.SMALL, false, 0, Color.BLACK, Vector2.ONE)
	sf.draw(self, text, at, SysFont.SMALL, false, 0, colour, Vector2.ONE)
	if not arrows:
		return
	var w := sf.measure(text, SysFont.SMALL, false, Vector2.ONE).x
	sf.draw(self, ARROWS[0], Vector2(at.x - ARROW_GAP - swing, ARROW_Y), SysFont.MEDIUM, false, 0, colour, Vector2.ONE)
	sf.draw(self, ARROWS[1], Vector2(at.x + w + swing, ARROW_Y), SysFont.MEDIUM, false, 0, colour, Vector2.ONE)
