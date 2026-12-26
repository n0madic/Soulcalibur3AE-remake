class_name FxDraw
extends RefCounted
## The draws of the motion scripts' effects (CommandFx) in the order of the game's ordering table: sprites (draw types 3 / 5,
## FUN_00112028 / FUN_00110d30) and textured strips and fans (types 9 / 20, FUN_00113388 / FUN_00113f40) of the effect set's
## sheets, lines and discs without a texture (B03 addresses; docs/formats/motion-commands.md 5 "The effect commands 5000 .. 6015").
##
## A frame's draws are collected (`begin`, `sprite`, `strip`, `line`), sorted by the table's bucket (FUN_0010d868: 0.12 x the key x
## 8168, the far ones first, in a bucket the last linked first; the key 1 / w x the scale of a sprite, 1 / a strip's mean depth) and
## written (`flush`) as runs of one sheet and blend: a mesh each, sorted by Godot at its draws' 1 / key.  The Z is the GS's
## (GsDepth), a colour's 1 is the GS's 0x80: up to 255 / 128 a channel, x the texel, at most 1.

const ADD := 0x48                         # ALPHA_1: Cs As + Cd
const SUB := 0x42                         # Cd - Cs As
const MIX := 0x44                         # (Cs - Cd) As + Cd
const LIGHT := 0x49                       # Cd As + Cd: the frame lit up, whatever the colour
## LIGHT in Godot's premultiplied blend ALBEDO + Cd (1 - ALPHA): ALPHA = -As.
const BLENDS := {ADD: "blend_add", SUB: "blend_sub", MIX: "blend_mix", LIGHT: "blend_premul_alpha"}
const COLOUR_MAX := 255.0 / 128.0
const KEY_SCALE := 0.12
const BUCKETS := 8168.0
const KEY_MAX := 12.5                     # FUN_0010d868 drops a draw above it
const NEAR_W := 0.08
## The UV tables' cells (columns x rows): 0x439f60 a whole sheet, 0x43a020 2 x 2, 0x43b620 4 x 2, 0x43a520 8 x 8.
const WHOLE := Vector2i(1, 1)
const CELLS_2X2 := Vector2i(2, 2)
const CELLS_4X2 := Vector2i(4, 2)
const CELLS_8X4 := Vector2i(8, 4)         # 0x43b820
const CELLS_8X8 := Vector2i(8, 8)
## A sheet: the sprite id, + PALETTE x (p + 1) on its CLUT p (FUN_00119240); BLANK: no texture.
const PALETTE := 0x100
const BLANK := -1
const CLIP_SPAN := 2040.0                 # pixels from the frame's centre: FUN_00113f40 cuts a lost vertex' triangles here (FUN_001079d8)
const CLIP_NEAR := 0.08 * 1.01
const TURN_BACK := 1e-4                   # the least step between two runs' depths
const DISC_SIDES := 12
const DISC_LEAST := 0.0009999999          # FUN_00123a98 draws none smaller

const SHADER := """
shader_type spatial;
render_mode unshaded, BLEND, depth_draw_never, cull_disabled;
uniform sampler2D tex : filter_linear, repeat_disable;
varying vec4 tint_w;                      // the vertex colour x its w, and that w (GsDepth.funcs)
varying float over_w;
GS_DEPTH_FUNCS
void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = gs_at_depth(PROJECTION_MATRIX, vec4(c + vec3(CUSTOM1.xy, 0.0), 1.0), gs_scaled_w(-c.z, CUSTOM1.z));
	vec4 colour = clamp(CUSTOM0, vec4(0.0), vec4(COLOUR_MAX));
	if (CUSTOM1.w > 0.5) {
		colour.a *= min(-c.z / NEAR_FADE_W, 1.0);
	}
	over_w = gs_clip_w(PROJECTION_MATRIX, vec4(c, 1.0));
	tint_w = colour * over_w;
}
void fragment() {
	vec4 t = texture(tex, UV);
	vec4 o = GS_OUT(t, tint_w / over_w);
	ALBEDO = o.rgb;
	ALPHA = o.a;
	LIGHT_ONLY
}
"""
const LIGHT_CODE := "ALBEDO = vec3(0.0); ALPHA = -ALPHA;"
const OUTS := {ADD: "gs_added", SUB: "gs_taken", MIX: "gs_mixed", LIGHT: "gs_mixed"}   # GsDepth.funcs


## One draw.
class Item:
	var bucket := 0
	var index := 0
	var sheet := 0                         # the effect set's sprite id
	var blend := ADD
	var w := 0.0                           # 1 / its key, about its view depth
	var verts := PackedVector3Array()      # world: a sprite's centre for each corner, a strip's vertices; triangles
	var uvs := PackedVector2Array()
	var colours := PackedFloat32Array()    # RGBA
	var extra := PackedFloat32Array()      # a sprite's turned corner (right, up), the Z scale, the near fade


var items: Array[Item] = []
var camera := Transform3D.IDENTITY        # Godot's camera of the frame
var eye := Vector3.ZERO                   # the eye that the effects sum themselves (CommandFx.eye), else the camera's
var half_tan := 0.5                       # the tangent of half its vertical angle
var _nodes: Array[MeshInstance3D] = []
var _white: ImageTexture
var _materials := {}                      # [sheet, blend] -> ShaderMaterial


func begin(cam: Transform3D, tan_half := 0.5, own_eye := Vector3.INF) -> void:
	items.clear()
	camera = cam
	eye = own_eye if own_eye.is_finite() else cam.origin
	half_tan = tan_half


func _seen(p: Vector3) -> Vector3:
	return camera.basis.orthonormalized().transposed() * (p - camera.origin)


func _depth(p: Vector3) -> float:
	return (camera.origin - p).dot(camera.basis.z.normalized())


## A sprite record: the sheet's cell `cell` of `grid` on a quad of half sizes `half` in the view's plane at `at`, turned by `turn`
## turns, `flips` 1 mirrors u, 2 v; `z` its +0x38; draw type 5 fades it nearer than 1 m (`fade`), type 3 does not.
func sprite(sheet: int, blend: int, at: Vector3, half: Vector2, colour: Color, z := 1.0, turn := 0.0, grid := WHOLE,
		cell := 0, flips := 0, fade := true) -> void:
	var w := _depth(at)
	if w <= NEAR_W or not GsDepth.on_frame(_seen(at), GsDepth.reach(half_tan), GsDepth.turned_box(half, turn)):
		return                                                # a corner off the GS's coordinates: no packet
	var it := Item.new()
	_add(it, sheet, blend, z / w)
	var c := cos(turn * TAU)
	var s := sin(turn * TAU)
	var size := Vector2.ONE / Vector2(grid)
	var from := Vector2(cell % grid.x, cell / grid.x) * size
	for k: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1)]:
		var q := k * half
		var t := Vector2(0.5 + 0.5 * k.x, 0.5 - 0.5 * k.y)
		if flips & 1:
			t.x = 1.0 - t.x
		if flips & 2:
			t.y = 1.0 - t.y
		it.verts.append(at)
		it.uvs.append(from + t * size)
		it.colours.append_array([colour.r, colour.g, colour.b, colour.a])
		it.extra.append_array([q.x * c - q.y * s, q.x * s + q.y * c, z, 1.0 if fade else 0.0])


## A line (FUN_00121e70, FUN_00121d50: PRIM 1, no texture; its colour x 255, its alpha x 128, FUN_0011a9c8) between two world points,
## one row of the frame thick.
func line(blend: int, a: Vector3, b: Vector3, from: Color, to: Color) -> void:
	var wa := _depth(a)
	var wb := _depth(b)
	if wa <= NEAR_W or wb <= NEAR_W:
		return
	var it := Item.new()
	_add(it, BLANK, blend, (1.0 / wa + 1.0 / wb) * 0.5)
	var along := camera.basis.inverse() * ((b - camera.origin) / wb - (a - camera.origin) / wa)
	var side := Vector2(-along.y, along.x).normalized() * (half_tan / GsDepth.FRAME_ROWS)
	if side == Vector2.ZERO:
		side = Vector2(0.0, half_tan / GsDepth.FRAME_ROWS)
	for k: Array in [[a, wa, from, 1.0], [b, wb, to, 1.0], [a, wa, from, -1.0], [a, wa, from, -1.0], [b, wb, to, 1.0], [b, wb, to, -1.0]]:
		var c: Color = k[2]
		it.verts.append(k[0])
		it.uvs.append(Vector2(0.5, 0.5))
		it.colours.append_array([c.r, c.g, c.b, c.a])
		it.extra.append_array([side.x * k[3] * k[1], side.y * k[3] * k[1], 1.0, 0.0])


## A disc (FUN_00123e68, FUN_00123a98: a fan of twelve triangles, no texture, the line's colours) of radius `size` around `at`, `centre` in
## the middle to `rim`: a circle in the frame's pixels, size x the context's +0x380 / w both ways, without the sprites' +0x388 / +0x38c.
func disc(blend: int, at: Vector3, size: float, centre: Color, rim: Color, z := 1.0) -> void:
	var w := _depth(at)
	var lim := GsDepth.reach(half_tan)
	var seen := _seen(at)
	if size < DISC_LEAST or w <= NEAR_W or not GsDepth.on_frame(seen, lim):
		return
	var it := Item.new()
	for i in DISC_SIDES:
		var ends := []
		for k in [i, i + 1]:
			var sc := VuTrig.sincos(float(k % DISC_SIDES) / DISC_SIDES)
			ends.append(Vector2(sc.y, -sc.x) * size / GsDepth.CONTEXT_ASPECT)          # the frame's y runs down
		if ends.any(func(q: Vector2) -> bool: return not GsDepth.on_frame(seen + Vector3(q.x, q.y, 0.0), lim)):
			continue                                              # a rim vertex off the GS's coordinates
		for c: Array in [[Vector2.ZERO, centre], [ends[0], rim], [ends[1], rim]]:
			var q: Vector2 = c[0]
			var tone: Color = c[1]
			it.verts.append(at)
			it.uvs.append(Vector2(0.5, 0.5))
			it.colours.append_array([tone.r, tone.g, tone.b, tone.a])
			it.extra.append_array([q.x, q.y, z, 0.0])
	if not it.verts.is_empty():
		_add(it, BLANK, blend, z / w)


## A strip (PRIM 4) or fan (`fan`, PRIM 5) of world vertices with their UVs and colours; `z` its record's +0x28, its last `hidden`
## vertices sent without their triangles.  A vertex behind the near plane or off the GS's coordinates takes its triangles with it (its
## own and, in a fan too, the next two); draw type 20 (`clipped`) draws those instead one by one, always as a strip's, cut to a wider frame.
## A fan about a vertex off the coordinates goes on about the point its 16 bits give (GsDepth.wrapped); about one behind the near plane the
## game writes the low bits of the view's matrix (the last VU0 vf5) for a point, another one every frame: left out.
func strip(sheet: int, blend: int, verts: PackedVector3Array, uvs: PackedVector2Array, colours: PackedColorArray, z := 1.0,
		fan := false, clipped := false, hidden := 0) -> void:
	var n := verts.size()
	var seen := PackedVector3Array()                       # pixels from the frame's centre x w, w
	var drawn := PackedByteArray()
	var lost := PackedInt32Array()
	var count := -1.0                                      # both sums start at -1 (vf20 = 0 - vf0.w)
	var sum := -1.0
	var skip := 0
	for k in n:
		var p := _pixels(verts[k])
		seen.append(p)
		if p.z >= NEAR_W and absf(p.x) < GsDepth.SPAN * p.z and absf(p.y) < GsDepth.SPAN * p.z:
			count += 1.0
			sum += p.z
			if k >= n - hidden:
				skip = maxi(skip, 1)
			drawn.append(0 if skip else 1)
			skip = maxi(skip - 1, 0)
		else:
			lost.append(k)
			drawn.append(0)
			skip = 2
	if not clipped:
		sum += z * count
	var it := Item.new()
	if sum > 0.0 and (not fan or seen[0].z >= NEAR_W):
		var at := verts
		if fan and not lost.is_empty() and lost[0] == 0:
			at = verts.duplicate()
			at[0] = camera.orthonormalized() * GsDepth.wrapped(_seen(verts[0]), GsDepth.reach(half_tan))
		for i in range(2, n):
			if drawn[i]:
				_triangle(it, [0 if fan else i - 2, i - 1, i], at, uvs, colours, z)
	if not it.verts.is_empty():
		_add(it, sheet, blend, count / sum)
	if not clipped:
		return
	var last := -1
	for k in lost:
		for i in range(maxi(k - 2, last + 1), mini(k + 1, n - 2)):
			var key := _cut_key([seen[i], seen[i + 1], seen[i + 2]])
			if key > 0.0:
				var one := Item.new()
				_triangle(one, [i, i + 1, i + 2], verts, uvs, colours, z)
				_add(one, sheet, blend, key)
		last = k


func _triangle(it: Item, picks: Array, verts: PackedVector3Array, uvs: PackedVector2Array, colours: PackedColorArray, z: float) -> void:
	for k: int in picks:
		var c := colours[k]
		it.verts.append(verts[k])
		it.uvs.append(uvs[k])
		it.colours.append_array([c.r, c.g, c.b, c.a])
		it.extra.append_array([0.0, 0.0, z, 0.0])


## (x w, y w, w) of a world point, x and y in the game's pixels from the frame's centre.
func _pixels(p: Vector3) -> Vector3:
	var v := _seen(p)
	var focal := 0.5 * GsDepth.FRAME_ROWS / half_tan
	return Vector3(v.x * focal * GsDepth.CONTEXT_ASPECT.x / GsDepth.CONTEXT_ASPECT.y, v.y * focal, -v.z)


## A cut triangle's key (FUN_00108390): the mean 1 / w of the corners it has before the near plane and in the wider frame, 0 when none is.
static func _cut_key(poly: Array) -> float:
	for plane: Vector3 in [Vector3(0, 0, 1), Vector3(0, 1, CLIP_SPAN), Vector3(0, -1, CLIP_SPAN), Vector3(1, 0, CLIP_SPAN), Vector3(-1, 0, CLIP_SPAN)]:
		var least := CLIP_NEAR if plane.z == 1.0 else 0.0
		var out := []
		for i in poly.size():
			var a: Vector3 = poly[i]
			var b: Vector3 = poly[(i + 1) % poly.size()]
			var da := a.dot(plane) - least
			var db := b.dot(plane) - least
			if da >= 0.0:
				out.append(a)
			if (da >= 0.0) != (db >= 0.0):
				out.append(a.lerp(b, da / (da - db)))
		poly = out
	if poly.size() < 3:
		return 0.0
	return poly.reduce(func(sum: float, p: Vector3) -> float: return sum + 1.0 / p.z, 0.0) / poly.size()


func _add(it: Item, sheet: int, blend: int, key: float) -> void:
	if key > KEY_MAX:
		return
	it.bucket = int(minf(KEY_SCALE * key, 1.0) * BUCKETS)
	it.index = items.size()
	it.sheet = sheet
	it.blend = blend
	it.w = 1.0 / maxf(key, 1e-6)
	items.append(it)


## The frame's draws in the table's order, neighbours of one sheet and blend together: [[Item]].
func runs() -> Array:
	var order := items.duplicate()
	order.sort_custom(func(a: Item, b: Item) -> bool: return a.bucket < b.bucket or a.bucket == b.bucket and a.index > b.index)
	var out := []
	for it: Item in order:
		if not out.is_empty() and (out[-1][0] as Item).sheet == it.sheet and (out[-1][0] as Item).blend == it.blend:
			out[-1].append(it)
		else:
			out.append([it])
	return out


## The texture of `sheet` (BLANK: white), null when the pack has none.
func texture(sheet: int, sheets: Dictionary, palettes: Dictionary) -> Texture2D:
	if sheet == BLANK:
		if _white == null:
			var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
			img.fill(Color.WHITE)
			_white = ImageTexture.create_from_image(img)
		return _white
	if sheet < PALETTE:
		return sheets.get(sheet)
	var on: Array = palettes.get(sheet % PALETTE, [])
	var p := sheet / PALETTE - 1
	return on[p] if p < on.size() else null


## Draw the frame under `parent` with the effect set's `sheets` (sprite id -> Texture2D) and `palettes` (id -> [Texture2D per CLUT]).
func flush(parent: Node, sheets: Dictionary, palettes := {}) -> void:
	var used := 0
	var ahead := -camera.basis.z.normalized()
	var last := INF
	for run: Array in runs():
		var first: Item = run[0]
		var tex := texture(first.sheet, sheets, palettes)
		if tex == null:
			continue
		if used == _nodes.size():
			_nodes.append(_node(parent))
		var mi := _nodes[used]
		used += 1
		var w := 0.0
		for it: Item in run:
			w += it.w
		last = minf(w / run.size(), last - TURN_BACK)          # the runs of one bucket in its order
		var origin := camera.origin + ahead * last
		var verts := PackedVector3Array()
		var uvs := PackedVector2Array()
		var colours := PackedFloat32Array()
		var extra := PackedFloat32Array()
		for it: Item in run:
			verts.append_array(it.verts)
			uvs.append_array(it.uvs)
			colours.append_array(it.colours)
			extra.append_array(it.extra)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = Transform3D(Basis.IDENTITY, -origin) * verts
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_CUSTOM0] = colours
		arrays[Mesh.ARRAY_CUSTOM1] = extra
		var am := mi.mesh as ArrayMesh
		am.clear_surfaces()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
				Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
				| Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
		mi.material_override = _material(first.sheet, first.blend, tex)
		mi.global_transform = Transform3D(Basis.IDENTITY, origin)
		mi.visible = true
	for i in range(used, _nodes.size()):
		_nodes[i].visible = false


## The end of its owner: the runs' nodes go.
func release() -> void:
	for mi in _nodes:
		if is_instance_valid(mi):
			mi.queue_free()
	_nodes.clear()


func _node(parent: Node) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	mi.sorting_use_aabb_center = false                     # Godot sorts the runs by their origins, the draws' depth
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _material(sheet: int, blend: int, tex: Texture2D) -> ShaderMaterial:
	var key := [sheet, blend]
	if not _materials.has(key):
		var sh := Shader.new()
		sh.code = GsDepth.with_funcs(SHADER.replace("BLEND", BLENDS[blend]).replace("COLOUR_MAX", "%.7f" % COLOUR_MAX)
				.replace("LIGHT_ONLY", LIGHT_CODE if blend == LIGHT else "").replace("GS_OUT", OUTS[blend]).replace("NEAR_FADE_W", "%.1f" % GsDepth.NEAR_FADE))
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.render_priority = StageFx.EFFECT_PRIORITY
		_materials[key] = mat
	(_materials[key] as ShaderMaterial).set_shader_parameter("tex", tex)
	return _materials[key]
