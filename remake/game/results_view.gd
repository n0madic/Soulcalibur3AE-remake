class_name ResultsView
extends Control
## The results scene 0x36's sprites and windows (docs/03 2.4 "The results"), on the game's 640 x 448 frame centred in the
## window as the other screens: the results task's title window (GameFlow.results_title, ResultsScreen.title_window) and, in
## Legend, the summary's diagram (LegendSummary, ResultsScreen.diagram_*: the results pack's diamond, the stats' polygon and the
## crowns) and its hint window, and the summary's name entry (LegendNameEntry: the sheet a2/0030, the ornament, the glyphs'
## halves), drawn over the parchment (game/arcade.gd's picture) and under the texts and triangles (the flow's scene_draws on its
## BattleTextView).

const RESULTS_UI := "res://assets/results_ui.glb"

static var _sprites: Array[Texture2D] = []
static var _loaded := false

var flow: Object                           # the GameFlow, or game/legend_flow.gd's LegendFlow on its own: its `summary` and `results_title`
var sf: SysFont


func _init(f: Object) -> void:
	flow = f
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	sf = SysFont.shared()


## The results pack's sprites (results_ui.glb extras.sc3_results, tools/convert.py 'results_ui') by the game's index, once.
static func sprites() -> Array[Texture2D]:
	if not _loaded:
		_loaded = true
		if ResourceLoader.exists(RESULTS_UI):
			var ui := (load(RESULTS_UI) as PackedScene).instantiate()
			_sprites = SelectView2D.png_textures(SelectView3D._root_extras(ui).get("sc3_results", []))
			ui.free()
		else:
			push_warning("results: no %s (make import); the Legend diagram has no sprites" % RESULTS_UI)
	return _sprites


## The windows of the frame, in the order they are drawn (one depth, the later-made first: LIFO [L]).
func windows() -> Array[GameWindow]:
	var out: Array[GameWindow] = []
	if flow.summary and flow.summary.hint:
		out.append(flow.summary.hint)
	if flow.results_title:
		out.append(flow.results_title)
	return out


func _draw() -> void:
	var r := BoutHud.fit_rect(size)
	var xf := Transform2D(0, r.size / BoutHud.SCREEN, 0, r.position)
	draw_set_transform_matrix(xf)
	if flow.summary:
		draw_diagram(self, flow.summary.diagram_at(), flow.summary.run.record.stats, sprites())
		if flow.summary.entry:
			draw_entry(self, xf, flow.summary.entry, sf)
	for w in windows():
		w.draw(self, sf)
	draw_set_transform_matrix(Transform2D.IDENTITY)


## Legend's name entry's sprites (LegendNameEntry.sprites of its last draws) under `xf` (`draw_sprites`).
static func draw_entry(c: CanvasItem, xf: Transform2D, e: LegendNameEntry, font: SysFont) -> void:
	draw_sprites(c, xf, e.sprites, font)


## Sprites ({sheet, index, at, half, colour, turn, flip, uv}: LegendNameEntry's, LegendResult's, LegendChange's) under `xf`: the
## sheet a2/0030's (LoadScreen.sheet), the results pack's and the large font's glyph halves (page 0), each turned by its turn
## and mirrored by its flip (1 across, 2 upside down [L]) about its centre, a `wide` one (unturned) widened and cut to the frame; the GS's alpha past 1 is cut (blend 0x44).
static func draw_sprites(c: CanvasItem, xf: Transform2D, list: Array, font: SysFont) -> void:
	var sheet := LoadScreen.sheet(LegendNameEntry.SHEET)
	var pack := sprites()
	for s in list:
		var tex: Texture2D = null
		var src := Rect2()
		var i := int(s.get("index", 0))
		match int(s.sheet):
			LegendNameEntry.SHEET_ENTRY:
				tex = sheet[i] if i < sheet.size() else null
			LegendNameEntry.SHEET_RESULTS:
				tex = pack[i] if i < pack.size() else null
			LegendNameEntry.SHEET_FONT:
				tex = font.page(0) if font.ok else null
				src = s.uv
		if tex == null:
			continue
		if src.size == Vector2.ZERO:
			src = Rect2(Vector2.ZERO, tex.get_size())
		var col: Color = s.colour
		col.a = minf(col.a, 1.0)
		if s.get("wide", false):
			var q := BoutHud.on_screen(BoutHud.widened(BoutHud.sprite_rect(s.at, s.half, BoutHud.CENTRED)), src)
			c.draw_set_transform_matrix(xf)
			c.draw_texture_rect_region(tex, q[0], q[1], col)
			continue
		var flip := int(s.get("flip", 0))
		var mirror := Vector2(-1.0 if flip & 1 else 1.0, -1.0 if flip & 2 else 1.0)
		c.draw_set_transform_matrix(xf * Transform2D(TAU * float(s.get("turn", 0.0)), mirror, 0.0, s.at))
		c.draw_texture_rect_region(tex, BoutHud.sprite_rect(Vector2.ZERO, s.half, BoutHud.CENTRED), src, col)
	c.draw_set_transform_matrix(xf)


## The Diagram at `at` (ResultsScreen.diagram_*): the diamond (sprite 0, FUN_002c28d8), the stats' polygon (FUN_002c2f18) and
## the crowns of the stats at 100 and more (sprite 2, FUN_002c2b10 / FUN_002c2d50), in that order [L: the sprites' layers]; at the
## scale `scale` (the Diagram's +0x58: the diamond's half 96 x it, FUN_002c28d8; the corners and the crowns' places x it, the
## crowns' half 16 whatever it).
static func draw_diagram(c: CanvasItem, at: Vector2, values: PackedByteArray, tex: Array[Texture2D], scale := 1.0) -> void:
	var diamond := ResultsScreen.DIAGRAM_SPRITE
	if diamond < tex.size() and tex[diamond]:
		c.draw_texture_rect(tex[diamond], BoutHud.sprite_rect(at, Vector2.ONE * ResultsScreen.DIAGRAM_HALF * scale,
				BoutHud.CENTRED), false)
	for t in diagram_triangles(at, values, scale):
		c.draw_polygon(t[0], t[1])
	var crown := ResultsScreen.DIAGRAM_CROWN
	if crown < tex.size() and tex[crown]:
		for i in ResultsScreen.LEGEND_STATS.size():
			if ResultsScreen.crowned(values, i):
				c.draw_texture_rect(tex[crown], BoutHud.sprite_rect(ResultsScreen.crown_at(at, i, scale),
						Vector2.ONE * ResultsScreen.DIAGRAM_CROWN_HALF, BoutHud.CENTRED), false)


## The polygon's fan (FUN_00125128) as [points, colours] triangles, one a corner pair: the centre's alpha 0 up to the corners' 1.
static func diagram_triangles(at: Vector2, values: PackedByteArray, scale := 1.0) -> Array:
	var p := ResultsScreen.diagram_points(at, values, scale)
	var n := ResultsScreen.DIAGRAM_COLOURS.size()
	var out := []
	for i in n:
		var j := (i + 1) % n
		out.append([PackedVector2Array([p[0], p[i + 1], p[j + 1]]), PackedColorArray([ResultsScreen.gs(ResultsScreen.DIAGRAM_CENTRE_COLOUR),
				ResultsScreen.gs(ResultsScreen.DIAGRAM_COLOURS[i]), ResultsScreen.gs(ResultsScreen.DIAGRAM_COLOURS[j])])])
	return out
