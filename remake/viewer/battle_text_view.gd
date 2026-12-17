class_name BattleTextView
extends Node2D
## The battle's big texts on screen (BattleText, docs/05 4.5): each frame's draws in the screen's order (BattleText.ordered),
## the runs of one blend batched on one canvas item: the text engine's blends (DAT_00392f40: 0x44 mix, 0x48 additive, 0x42
## subtractive, SysFont.BLEND_*), the sprites' additive 0x48 on the effect set's textures (fx_0000.glb) and the untextured
## triangles (`tri`, their own blend) and the second text engine's glyphs (`kanji`: KanjiFont.pieces' runs, mixed).  The GS's
## alpha goes up to 2 (0xff over 0x80): an additive or subtractive draw above 1 is drawn ceil(alpha) times at alpha / parts, a
## mixed one is cut to 1 (the GS's (Cs - Cd) As + Cd past 1 overshoots, which Godot's blend cannot; exact for black, the bands'
## and boxes' colour); a triangle whose vertex alphas cross 1 is split on the line where the interpolated alpha is 1, so the part
## below keeps its gradient (`split_tri`).  The game's 640 x 448 frame on a 4:3 picture as BoutHud's.

var font: SysFont
var fx_sprites := {}                       # the effect set's sprites by id (FighterFx.fx_sprites)
var _layers: Array[Layer] = []


## One canvas item of one blend and its draws.
class Layer:
	extends Node2D
	var blend := SysFont.BLEND_MIX
	var items := []
	var view: BattleTextView

	func _draw() -> void:
		for d in items:
			if d.has("sprite"):
				view.draw_sprite(self, d.sprite)
			elif d.has("tri"):
				view.draw_tri(self, d.tri)
			elif d.has("kanji"):
				view.draw_kanji(self, d.kanji)
			else:
				view.draw_text(self, d.text, blend)


func _ready() -> void:
	if font == null:
		font = SysFont.shared()
	get_viewport().size_changed.connect(_fit)
	_fit()


func _fit() -> void:
	var r := BoutHud.fit_rect(get_viewport_rect().size)
	scale = r.size / BoutHud.SCREEN
	position = r.position


## This frame's draws of `text` (null: none).
func show_frame(text: BattleText) -> void:
	var batches := []
	if text:
		for d in text.ordered():
			var b: int = SysFont.BLEND_ADD if d.has("sprite") else int(d.tri.blend) if d.has("tri") \
					else SysFont.BLEND_MIX if d.has("kanji") else int(d.text.blend)
			if batches.is_empty() or batches[-1][0] != b:
				batches.append([b, []])
			batches[-1][1].append(d)
	while _layers.size() < batches.size():
		var l := Layer.new()
		l.view = self
		add_child(l)
		_layers.append(l)
	for i in _layers.size():
		var l := _layers[i]
		l.visible = i < batches.size()
		l.items = batches[i][1] if l.visible else []
		if l.visible and (l.material == null or l.blend != batches[i][0]):
			l.blend = batches[i][0]
			l.material = blend_material(l.blend)
		l.queue_redraw()


static func blend_material(blend: int) -> CanvasItemMaterial:
	var mat := CanvasItemMaterial.new()
	match blend:
		SysFont.BLEND_ADD:
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		SysFont.BLEND_SUB:
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_SUB
		_:
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_MIX
	return mat


## The passes of a draw of `alpha` under `blend` and each pass's alpha.
static func passes(alpha: float, blend: int) -> Vector2:
	if blend == SysFont.BLEND_MIX:
		return Vector2(1, minf(alpha, 1.0))
	var n := maxi(ceili(alpha), 1)
	return Vector2(n, alpha / n)


func draw_text(ci: CanvasItem, r: Dictionary, blend: int) -> void:
	var m: Color = r.modulate
	var p := passes(m.a, blend)
	m.a = p.y
	for k in int(p.x):
		font.draw_run(ci, r, m)


## An untextured Gouraud triangle (FUN_00124bb8: the colours x 255, the alpha x 128, so 1 is the GS's 0x80) of its batch's blend,
## split where its alpha crosses 1 and cut to 1 above (`split_tri`).
func draw_tri(ci: CanvasItem, t: Dictionary) -> void:
	for piece in split_tri(t.points, t.colors):
		ci.draw_polygon(piece[0], piece[1])


## The polygon `pts` with its vertex colours `cols` split on the line where the interpolated alpha is 1 (Sutherland-Hodgman on
## alpha - 1): [[points, colours]] of the part below 1 and of the part above, the latter's alpha set to 1.  Without a vertex
## above 1 the polygon as it is.
static func split_tri(pts: PackedVector2Array, cols: PackedColorArray) -> Array:
	var over := false
	for c in cols:
		over = over or c.a > 1.0
	if not over:
		return [[pts, cols]]
	var out := []
	for high in [false, true]:
		var p := PackedVector2Array()
		var c := PackedColorArray()
		var n := pts.size()
		for i in n:
			var j := (i + 1) % n
			var fi := cols[i].a - 1.0
			var fj := cols[j].a - 1.0
			var in_i := fi >= 0.0 if high else fi <= 0.0
			var in_j := fj >= 0.0 if high else fj <= 0.0
			if in_i:
				p.append(pts[i])
				c.append(cols[i])
			if in_i != in_j and fi != fj:
				var t := fi / (fi - fj)
				p.append(pts[i].lerp(pts[j], t))
				c.append(cols[i].lerp(cols[j], t))
		if p.size() >= 3:
			if high:
				for k in c.size():
					c[k].a = 1.0
			out.append([p, c])
	return out


## The second engine's glyph run (KanjiFont.pieces: {quads, colour, scale}): its black copies and glyphs.
func draw_kanji(ci: CanvasItem, k: Dictionary) -> void:
	KanjiFont.shared().draw_glyphs(ci, k.quads, k.colour, k.scale)


func draw_sprite(ci: CanvasItem, s: Dictionary) -> void:
	var tex: Texture2D = fx_sprites.get(s.tex)
	if tex == null:
		return
	var c: PackedVector2Array = s.corners
	var uv: PackedVector2Array = s.uvs
	var m: Color = s.modulate
	var p := passes(m.a, SysFont.BLEND_ADD)
	m.a = p.y
	var pts := PackedVector2Array([c[0], c[1], c[3], c[2]])
	var uvs := PackedVector2Array([uv[0], uv[1], uv[3], uv[2]])
	var cols := PackedColorArray([m, m, m, m])
	for k in int(p.x):
		ci.draw_polygon(pts, cols, uvs, tex)
