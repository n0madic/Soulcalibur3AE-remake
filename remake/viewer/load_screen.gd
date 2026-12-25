class_name LoadScreen
extends Control
## The battle load's screen (BattleLoad, docs/03 2.4.1 "The battle load"): the VS picture of the load (`BattleLoad.picture`, the
## a2 slot from `screens.glb` extras.sc3_screens, tools/convert.py 'screens') on the game's 640 x 448 frame, a 4:3 picture centred
## in the viewport (as BoutHud._fit), art for a 16:9 screen drawn 1.2444 times as wide, its sides cut (the task SHTTERBG's bits
## +0x6f 0x80 and +0xba 0x40, FUN_001eae28 [B03]; BoutHud.widened), black around it and without the picture; NOW LOADING right-aligned at (608, 400)
## (NowLoading.RIGHT: FUN_00192280) while `BattleLoad.loading_text` holds, its pulse counted by the frames it shows (restarted
## after a gap of 21 frames).  [C code for the picture's choice and the text]
## From the VS set-up on (BattleLoad.posed) the picture stands behind the posed fighters (the viewer's backdrop quad) and this
## screen draws only the black outside the 4:3 frame and the text.  screens.glb also carries the VS light table a2/0003
## (`vs_lights`, extras.sc3_lights) and the a2 sprite sheets the screens draw by descriptor (`sheet`, extras.sc3_sheets: the mode
## select's a2/0022).

const PATH := "res://assets/screens.glb"
const SCREEN := Vector2(640, 448)
const BACK := Color.BLACK
const TEXT_AT := Vector2(608, 400)        # FUN_00192280(608.0, 400.0, 0)

static var _pictures := {}                # a2 slot -> Texture2D (screens.glb, once)
static var _vs_lights := PackedByteArray()  # a2/0003: the VS light table (extras.sc3_lights.table)
static var _sheets := {}                  # a2 slot -> Array[Texture2D] by descriptor (extras.sc3_sheets)
static var _loaded := false

var slot := -1                            # the picture shown, -1 none (black)
var text_on := false
var behind := false                       # the picture behind the fighters (BattleLoad.posed): only the bars and the text here
var text_frames := 0                      # the pulse's frames (DAT_00398f88 - DAT_003dd110)
var _pulse := NowLoading.new()
var _frame := 0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The full-screen pictures of screens.glb by a2 slot (empty without the file).
static func pictures() -> Dictionary:
	if not _loaded:
		_loaded = true
		if ResourceLoader.exists(PATH):
			var sc := (load(PATH) as PackedScene).instantiate()
			for c in [sc] + sc.find_children("*", "", true, false):
				var e = c.get_meta("extras") if c.has_meta("extras") else null
				if e is Dictionary and e.has("sc3_screens"):
					_vs_lights = Marshalls.base64_to_raw(str(e.get("sc3_lights", {}).get("table", "")))
					var sh: Dictionary = e.get("sc3_sheets", {})
					for k in sh:
						_sheets[int(k)] = SelectView2D.png_textures(sh[k])
					for k in (e.sc3_screens as Dictionary):
						var img := Image.new()
						if img.load_png_from_buffer(Marshalls.base64_to_raw(str(e.sc3_screens[k]))) == OK:
							_pictures[int(k)] = ImageTexture.create_from_image(img)
					break
			sc.free()
	return _pictures


## The sprite sheet of a2 slot `slot` in screens.glb: its textures by descriptor (null where one did not decode), empty without it
## (an older export).
static func sheet(slot: int) -> Array[Texture2D]:
	pictures()
	var out: Array[Texture2D] = []
	out.assign(_sheets.get(slot, []))
	return out


## The VS light table (a2/0003, FUN_001ea6a8(1)) of screens.glb, empty without it (an older export).
static func vs_lights() -> PackedByteArray:
	pictures()
	return _vs_lights


## One frame of the load: the picture `pic` (-1 none), whether NOW LOADING is drawn, whether the picture stands behind the
## fighters (drawn by the host).
func show_frame(pic: int, text: bool, posed := false) -> void:
	behind = posed
	_frame += 1
	if text:
		text_frames = _pulse.frames(_frame)
	slot = pic
	text_on = text
	queue_redraw()


## FUN_00192280(608.0, 400.0, 0): NOW LOADING right-aligned at TEXT_AT of the 640 x 448 frame `r` on `ci` at its pulse frame `t`.
static func draw_loading(ci: CanvasItem, r: Rect2, t: int) -> void:
	ci.draw_set_transform_matrix(Transform2D(0, r.size / SCREEN, 0, r.position))
	NowLoading.draw(ci, SysFont.shared(), TEXT_AT, NowLoading.RIGHT, t)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw() -> void:
	var size := get_viewport_rect().size
	var r := BoutHud.fit_rect(size)
	if behind:                                    # the bars around the 4:3 frame
		for bar in [Rect2(0, 0, r.position.x, size.y), Rect2(r.end.x, 0, size.x - r.end.x, size.y),
				Rect2(0, 0, size.x, r.position.y), Rect2(0, r.end.y, size.x, size.y - r.end.y)]:
			if bar.size.x > 0.0 and bar.size.y > 0.0:
				draw_rect(bar, BACK)
	else:
		draw_rect(Rect2(Vector2.ZERO, size), BACK)
		var tex: Texture2D = pictures().get(slot)
		if tex:
			BoutHud.draw_picture(self, tex, r, true)
	if text_on:
		draw_loading(self, r, text_frames)
