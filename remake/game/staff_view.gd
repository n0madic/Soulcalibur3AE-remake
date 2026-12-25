class_name StaffView
extends Control
## The staff roll's pictures (scene 0x2f, engine/staff_roll.gd, docs/03 2.4 "The staff roll"), on the game's 640 x 448 frame
## centred in the window as the other screens: the slide show's pictures (a2/0305 .. 0316, fading in and out), the namco logo
## between the last lines and the translucent boxes behind the lines of text, from the far to the near by depth as the game draws
## them (`StaffRoll.items`); the sprites are art for a 16:9 screen (FUN_001ffef8 / FUN_002013a8: BoutHud.widened).  The texts are the flow's (GameFlow.scene_draws on its BattleTextView), over all of this.

static var _logos: Array[Texture2D] = []
static var _pictures := {}                 # a2 slot -> Texture2D
static var _loaded := false

var flow: Object                           # the GameFlow: `staff` is the roll while the scene runs


func _init(f: Object) -> void:
	flow = f
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The textures of staff_roll.glb (the logos by their index, the pictures by their a2 slot), once; empty without the file.
static func load_textures() -> void:
	if _loaded:
		return
	_loaded = true
	var e := StaffRoll.assets()
	_logos = SelectView2D.png_textures(e.get("logos", []))
	var pics: Dictionary = e.get("pictures", {})
	for k in pics:
		var one := SelectView2D.png_textures([pics[k]])
		if one[0]:
			_pictures[int(k)] = one[0]


## The picture of a2 slot `slot` (null without it).
static func picture(slot: int) -> Texture2D:
	load_textures()
	return _pictures.get(slot)


## The logo `i`'s texture (null without it: logo 5 has no picture).
static func logo(i: int) -> Texture2D:
	load_textures()
	return _logos[i] if i >= 0 and i < _logos.size() else null


## Whether the glb is there (the roll has its pictures to draw).
static func available() -> bool:
	load_textures()
	return not _pictures.is_empty() or not _logos.is_empty()


func _draw() -> void:
	var roll: StaffRoll = flow.staff
	if roll == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)          # the roll's clear colour (the arcade's backdrop is the others')
	var r := BoutHud.fit_rect(size)
	draw_set_transform_matrix(Transform2D(0, r.size / BoutHud.SCREEN, 0, r.position))
	for it in roll.items:
		match int(it.kind):
			StaffRoll.ITEM_PICTURE:
				_sprite(picture(int(it.slot)), it)
			StaffRoll.ITEM_LOGO:
				_sprite(logo(int(it.logo)), it)
			StaffRoll.ITEM_BOX:
				for t in StaffRoll.box_triangles(it.at, it.size, it.radius):
					draw_polygon(t.points, t.colours)
	draw_set_transform_matrix(Transform2D.IDENTITY)


## A sprite's picture centred on its place, widened and cut to the frame, fading by its alpha byte (0 .. 255) [L: the GS blend of the alpha past 0x80 is checked
## on the captured shots].
func _sprite(tex: Texture2D, it: Dictionary) -> void:
	if tex == null or it.size.x <= 0.0 or it.size.y <= 0.0:
		return
	var q := sprite_place(it, tex.get_size())
	if q[0].has_area():
		draw_texture_rect_region(tex, q[0], q[1], Color(1, 1, 1, float(it.alpha) / 255.0))


## The item `it`'s rectangle on the frame and its texels of the `texels` picture (BoutHud.on_screen).
static func sprite_place(it: Dictionary, texels: Vector2) -> Array:
	return BoutHud.on_screen(BoutHud.widened(Rect2(it.at - it.size * 0.5, it.size)), Rect2(Vector2.ZERO, texels))
