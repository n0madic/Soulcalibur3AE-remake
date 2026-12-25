class_name StageUnder
extends Node
## The stage layers that read the frame under them in a way Godot's blends cannot (docs/formats/stage-geometry.md 4.1 "Layers
## that read the frame"; tools/sc3_gltf.py `stage_under`, `extras.sc3_stage_under`):
## * C = Ad: `Cs x Ad + Cd` (0014, 0021, 0028, 0310, 0750) and `(Cs - Cd) Ad + Cd` (0291's floor) scale by the alpha the draws
##   before them left in the frame, As of the last one on the pixel: 0310's lava sheets by the lava's texture alpha, 0291's
##   floor by the discs its type-9 rings draw around the two fighters on a sheet of alpha 0 (the floor shows in those alone);
## * `Cd - Cs x As` (0074, 0102, 0216, 0223, 0428, 0792): the GS clamps every draw's result to 0 .. 255 (COLCLAMP), the port's
##   float frame once at its end (GammaFrame), so what a later layer adds went to fill the overshoot (0792: up to 150 levels).
## Godot has no blend by the destination's alpha, and its screen texture holds the opaque scene without an alpha.  So the draws
## under such a layer (`under`) are drawn once more, before the frame, by a camera of their own in a SubViewport of the main
## view's size (a visual layer of its own, which no other camera shows): for an alpha layer as grey As over white (the fill's full alpha),
## the last one on a pixel standing; for a subtracting one their blends collected as `C + (1 - A) x` what lies under them, which
## the layer's shader puts over the screen texture's opaque scene: the frame before the layer.  The shaders are StageShade's of
## the same materials with another end (StageShade `USE_*`), so they move, fade and light with their sources.
## A third picture is for the shadows (`_add_depths`): the draws that write their z among the blended ones (section 0's blends and
## the opaque draws after them, StageTex `_depths`, DrawLayers `late_copy`), which Godot's depth texture does not hold, as their view
## distance; ShadowPass's mask is taken on the nearer of it and the opaque scene, as the game's End tests its z buffer (docs/05 3).
## Drawn while the frame casts shadows.
## Left out [L]: a draw that is not listed (its box at rest away from the layer's), and the alpha one such layer writes for
## another over it (none overlap at rest).
## Regression: the alpha layers took their own As (1): 0310's lava glowed at two to four times the game's addition, and 0291's
## whole floor was lit.

const FIRST_LAYER := 20                 # the groups' visual layers from here on: past the 20 a Camera3D shows unless told
const GROUPS := 32 - FIRST_LAYER        # as many as there are layers
const COPY_META := "under_copy"         # a copy's node meta: none of the frame's own draws (StageGlow.mark)
const ALPHA := "alpha"
const DEPTH := "depth"                  # `reads` of the shadows' picture
const WRITES := {ALPHA: StageShade.USE_WRITE_ALPHA, DEPTH: StageShade.USE_WRITE_Z}   # what a copy writes; the others collect their blend
const SEEN_MARGIN := 0.5                # m around a layer's box for `_seen`

var groups: Array = []                  # [{key, reads, vp: SubViewport, cam, layers: [MeshInstance3D], copies: [{of, node, fade, offset: what the copy holds, whole: it draws the source's own mesh}], subs: a layer that subtracts among them}]


## The layers `list` (extras.sc3_stage_under) of the stage under `root`, bound by `shade` and `tex` (after their `bind`); null
## without any.
static func bind(root: Node, list: Array, shade: StageShade, tex: StageTex = null) -> StageUnder:
	if root == null or shade == null:
		return null
	var u := StageUnder.new()
	u.name = "stage_under"
	for e in list:
		u._add(root, e, shade, tex)
	u._add_depths(root, shade)
	if u.groups.is_empty():
		u.free()
		return null
	root.add_child(u)
	return u


func _enter_tree() -> void:
	RenderingServer.frame_pre_draw.connect(sync)


func _exit_tree() -> void:
	RenderingServer.frame_pre_draw.disconnect(sync)
	for g in groups:
		if g.reads == DEPTH:
			ShadowPass.drop_blends((g.vp as SubViewport).get_texture())


## The mesh nodes of the draw node `node` that draw the material `material`: [[instance, surface]] (the node's own surfaces and
## its layers, DrawLayers.split).
static func surfaces(root: Node, node: String, material: String) -> Array:
	var out := []
	var mi := root.find_child(node, false, false) as MeshInstance3D
	if mi == null:
		return out
	for n: Node in [mi] + mi.get_children():
		var m := n as MeshInstance3D
		if m == null or m.mesh == null or n != mi and not m.has_meta(DrawLayers.SURFACE_META):
			continue
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s)
			if mat and mat.resource_name == material:
				out.append([m, s])
	return out


func _add(root: Node, e: Dictionary, shade: StageShade, tex: StageTex) -> void:
	var layers := surfaces(root, e.node, e.material)
	if layers.is_empty():
		push_error("StageUnder: no surface of %s draws %s" % [e.node, e.material])
		return
	var g := _group(root, e, shade, tex, layers[0][0])
	var use := StageShade.USE_SUB if e.reads != ALPHA else StageShade.USE_SOLID if e.get("solid", false) else StageShade.USE_BY_ALPHA
	var made := {}
	for l in layers:
		var mi: MeshInstance3D = l[0]
		var src := mi.mesh.surface_get_material(l[1]) as BaseMaterial3D
		if not made.has(src):
			made[src] = shade.material_for(src, use)
			(made[src] as ShaderMaterial).set_shader_parameter("under", (g.vp as SubViewport).get_texture())
			(made[src] as ShaderMaterial).set_shader_parameter("full", not g.subs)
		mi.set_surface_override_material(l[1], made[src])
		g.layers.append(mi)


## The viewport of a layer's `under` list, shared by the layers of one list.
func _group(root: Node, e: Dictionary, shade: StageShade, tex: StageTex, layer: MeshInstance3D) -> Dictionary:
	var key := JSON.stringify([e.reads, e.under])
	for g in groups:
		if g.key == key:
			return g
	var g := _picture(key, e.reads)
	for p in e.under:
		var found := surfaces(root, p[0], p[1])
		if found.is_empty():
			push_error("StageUnder: no surface of %s draws %s" % p)
		for f in found:
			var of: MeshInstance3D = f[0]
			if p[0] == e.node and of.sorting_offset > layer.sorting_offset:
				continue                                # drawn again after the layer
			_copy(g, of, f[1], shade, tex)
			g.subs = g.subs or (of.mesh.surface_get_material(f[1]) as BaseMaterial3D).blend_mode == BaseMaterial3D.BLEND_MODE_SUB
			if e.get("solid", false):
				of.layers = 0                           # black under a layer that writes z: seen through its alpha alone
	return g


## The shadows' picture: the surfaces that write their z among the blended ones, but for the env passes, which lie on their base
## draw's own z.
func _add_depths(root: Node, shade: StageShade) -> void:
	var g := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.has_meta(DrawLayers.SECTION_META) or mi.has_meta(COPY_META):
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			var over := mi.get_surface_override_material(s) as ShaderMaterial
			if mat == null or not writes_late(mat) or over != null and not shade.mats.any(func(m: Dictionary) -> bool: return m.sm == over):
				continue
			if g.is_empty():
				g = _picture(DEPTH, DEPTH)
			_copy(g, mi, s, shade, null)
			if not g.layers.has(mi):
				g.layers.append(mi)


## Whether a source material's draw writes its z with the blended ones, after Godot's depth texture was taken.
static func writes_late(mat: BaseMaterial3D) -> bool:
	return mat.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_ALWAYS and not mat.no_depth_test \
			and mat.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS]


## A new group: its viewport and camera, on a visual layer of its own.
func _picture(key: String, reads: String) -> Dictionary:
	assert(groups.size() < GROUPS)
	var vp := SubViewport.new()
	vp.name = "under_%d" % groups.size()
	vp.use_hdr_2d = true                             # the values as they are written
	vp.positional_shadow_atlas_size = 0
	vp.mesh_lod_threshold = 0.0
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var env := Environment.new()
	if reads == ALPHA:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color.WHITE
	else:
		vp.transparent_bg = true
	var cam := Camera3D.new()
	cam.cull_mask = 1 << (FIRST_LAYER + groups.size())
	cam.environment = env
	vp.add_child(cam)
	add_child(vp)
	var g := {key = key, reads = reads, vp = vp, cam = cam, layers = [], copies = [], subs = false}
	groups.append(g)
	return g


## A copy of surface `s` of `of` in the picture `g`: a mesh of one surface (every layer's) drawn as it is, which follows a skinned
## node's, rebuilt every frame (`sync`).
func _copy(g: Dictionary, of: MeshInstance3D, s: int, shade: StageShade, tex: StageTex) -> void:
	var whole := of.mesh.get_surface_count() == 1
	var c := MeshInstance3D.new()
	c.name = "under_%d" % s
	if whole:
		c.mesh = of.mesh
	else:
		var m := ArrayMesh.new()
		DrawLayers.copy_surface(of.mesh, s, m)
		c.mesh = m
	var env := tex.collect_material(of.get_surface_override_material(s)) if tex and g.reads != ALPHA else null
	c.material_override = env if env else shade.material_for(of.mesh.surface_get_material(s), WRITES.get(g.reads, StageShade.USE_COLLECT))
	c.layers = (g.cam as Camera3D).cull_mask
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.sorting_use_aabb_center = false
	c.set_meta(DrawLayers.META, true)                 # not split again
	c.set_meta(COPY_META, true)
	of.add_child(c)
	c.transparency = of.transparency
	c.sorting_offset = of.sorting_offset
	g.copies.append({of = of, node = c, fade = c.transparency, offset = c.sorting_offset, whole = whole})


## Before each frame is drawn: every group's camera on the main view's, its size the view's, its copies' fades and order their
## sources'; a group none of whose layers can be seen is not drawn, nor the shadows' picture in a frame without them.
func sync() -> void:
	var view := get_viewport()
	var cam := view.get_camera_3d() if view else null
	if cam == null:
		return
	var size := Vector2i(view.get_texture().get_size() * view.scaling_3d_scale).maxi(2)
	var planes := cam.get_frustum()
	for g in groups:
		var vp: SubViewport = g.vp
		var on: bool = (g.reads != DEPTH or ShadowPass.casting()) and g.layers.any(func(l: MeshInstance3D) -> bool: return _seen(l, planes))
		if g.reads == DEPTH:
			ShadowPass.set_blends(vp.get_texture(), on)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
		if not on:
			continue
		if vp.size != size:
			vp.size = size
		var c: Camera3D = g.cam
		c.global_transform = cam.global_transform
		c.force_update_transform()                  # flushed before this signal for the main view's
		for p in [&"keep_aspect", &"projection", &"fov", &"size", &"near", &"far", &"h_offset", &"v_offset", &"frustum_offset"]:
			if c.get(p) != cam.get(p):
				c.set(p, cam.get(p))
		for k: Dictionary in g.copies:                # few of them change (0216 holds 373): each write goes to the renderer
			var of: MeshInstance3D = k.of
			if k.whole and of.mesh != (k.node as MeshInstance3D).mesh:
				(k.node as MeshInstance3D).mesh = of.mesh
			var fade := of.transparency
			if fade != k.fade:
				k.fade = fade
				(k.node as MeshInstance3D).transparency = fade
			var offset := of.sorting_offset
			if offset != k.offset:
				k.offset = offset
				(k.node as MeshInstance3D).sorting_offset = offset


## Whether a layer's box can be in the view: shown, not faded out, no plane of the frustum (their normals outward) before it.
static func _seen(l: MeshInstance3D, planes: Array[Plane]) -> bool:
	if not l.is_visible_in_tree() or l.transparency >= 1.0 or l.mesh == null:
		return false
	var box := l.global_transform * l.mesh.get_aabb().grow(SEEN_MARGIN)
	for p in planes:
		var over := true
		for i in 8:
			if not p.is_point_over(box.get_endpoint(i)):
				over = false
				break
		if over:
			return false
	return true
