extends SceneTree
## The stage's draws in the GS's order of writes (docs/formats/stage-geometry.md 3.2 "Draw sections", 4.1 "Layers that read the
## frame"): StageUnder's pictures and layers, the shadows' among them (docs/05 3 "Shadows"; drawn: render_shadow_floor.gd), the opaque draws that wait for a blend (DrawLayers.late_copy) and the depth writes
## of the blended draws by section (StageTex `_depths`, the env passes over an alpha-tested base).

const O := BaseMaterial3D.TRANSPARENCY_DISABLED
const B := BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS      # as the importer brings glTF's BLEND in
const S := BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
const STATE := {"program": 0, "mode": 4, "flags": 0x81, "ambient": [1.0, 1.0, 1.0, 1.0], "diffuse": null, "spec": null}

var failed := 0


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	_late()
	_depths()
	_env_depths()
	_alpha_layer()
	_far_depth()
	_sub_layer()
	_shadow_depths()
	_real()
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failed += 1
		print("FAIL: " + what)


## A stage node `name` under `root` with one surface per [material name, transparency, blend mode].
static func node(root: Node, name: String, kinds: Array) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for i in kinds.size():
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, i, 0), Vector3(1, i, 0), Vector3(0, i, 1)])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var m := StandardMaterial3D.new()
		m.resource_name = kinds[i][0]
		m.transparency = kinds[i][1]
		m.blend_mode = kinds[i][2] if kinds[i].size() > 2 else BaseMaterial3D.BLEND_MODE_MIX
		mesh.surface_set_material(i, m)
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	root.add_child(mi)
	return mi


static func order(root: Node, nodes: Array) -> void:
	BoutViewer.order_stage_nodes(root, {"nodes": nodes})


## What a half float of the picture under a layer keeps of `v`.
static func half(v: float) -> float:
	var b := PackedByteArray()
	b.resize(2)
	b.encode_half(0, v)
	return b.decode_half(0)


## The depth an alpha layer compares with the opaque scene's: the view distance, which a half float keeps to 1 / 1024 as far as
## the skies stand.  Regression: it was the depth buffer's value, 1.7e-5 for 0750's sky (2 999.8 m off, near plane 0.05), where a
## half float's step is 0.36 %: whole rows of the sky's haze counted as behind the picture 4.4 m further, and the clouds over
## them were drawn in full, as bright dashed lines on the ranking screen.
func _far_depth() -> void:
	check(StageShade.WRITE_ALPHA.contains("-VERTEX.z") and not StageShade.WRITE_ALPHA.contains("FRAGCOORD"), "the distance is written")
	var lost := 0
	var worst := 0.0
	for i in 400:
		var d := 2990.0 + 0.1 * i
		lost += int(half(TitleView.NEAR / d) < TitleView.NEAR / (d + 4.4) * StageShade.DEPTH_SLACK)
		check(not StageShade.behind(half(d), d + 4.4), "0750's haze at %.1f m is before the sky behind it" % d)
	for i in 200:
		var d := 0.05 * pow(1.069, i)                       # 0.05 .. 30 000 m, the cameras' range
		worst = maxf(worst, absf(half(d) / d - 1.0))
		check(not StageShade.behind(half(d), d) and StageShade.behind(half(d * 1.01), d), "at one depth it shows, 1 %% behind not (%.2f m)" % d)
	check(lost > 0 and worst < 1.0 / 1024.0, "%d of 400 rows lost by the depth buffer's value, the distance to %.5f" % [lost, worst])


static func mat_of(mi: Node, s := 0) -> BaseMaterial3D:
	return (mi as MeshInstance3D).mesh.surface_get_material(s) as BaseMaterial3D


static func code_of(mi: Node, s := 0) -> String:
	return ((mi as MeshInstance3D).get_surface_override_material(s) as ShaderMaterial).shader.code


## Regression: an opaque draw behind a section-0 blend, drawn before it in Godot, showed through the blend's edges.
func _late() -> void:
	var root := Node3D.new()
	var mi := node(root, "node_0000", [["blend", B], ["wall", O], ["leaf", S], ["floor", O]])
	var wall := mat_of(mi, 1)
	mat_of(mi, 2).alpha_scissor_threshold = 3.0 / 128.0
	order(root, [{"name": "node_0000", "section": 0, "late": ["wall", "leaf"]}])
	check(mi.mesh.get_surface_count() == 1 and mat_of(mi).resource_name == "floor", "the other opaque draw stays with the opaque scene")
	var l := mi.get_children()
	check(l.size() == 3 and l.map(func(c: Node) -> String: return mat_of(c).resource_name) == ["blend", "wall", "leaf"],
			"the late ones are layers in the stream's order")
	var late := mat_of(l[1])
	check(late != wall and wall.transparency == O and not wall.has_meta(DrawLayers.LATE_META), "a copy: other nodes share the material")
	check(late.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and late.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_ALWAYS
			and late.has_meta(DrawLayers.LATE_META), "drawn among the blends, its z written")
	check(StageShade.opaque(late) and StageShade.opaque(wall) and StageShade.opaque(mat_of(mi)) and not StageShade.opaque(mat_of(l[0])),
			"it still replaces the frame")
	check(is_equal_approx(StageShade.alpha_cutoff(mat_of(l[2])), 3.0 / 128.0), "the alpha-tested one keeps its test")
	StageTex.new({}).bind(root)
	check(mat_of(l[1]) == late and late.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "its depth mode is its own")
	var shade := StageShade.new({"states": [STATE]})
	shade.bind(root)
	check(code_of(l[1]).contains(StageShade.LATE_ALPHA) and code_of(l[1]).contains("depth_draw_always")
			and code_of(l[1]).contains("sdw_masked(SCREEN_UV"),
			"its shader: the fade alone for its alpha, under the shadows' mask (the shadow pass ran before it)")
	check((l[1] as MeshInstance3D).get_surface_override_material(0).render_priority == 0
			and mi.get_surface_override_material(0).render_priority < 0, "it takes no place in the opaque scene's order")
	root.free()


## Regression: a section-0 blend wrote the z of its opaque texels alone, a section-1 one too.
func _depths() -> void:
	var root := Node3D.new()
	var a := node(root, "node_0000", [["fence", B], ["trunk", O]])
	var b := node(root, "node_0001", [["fence", B], ["glow", B, BaseMaterial3D.BLEND_MODE_ADD]])
	var c := node(root, "node_0002", [["hidden", B]])
	var d := node(root, "node_0003", [["sheet", B, BaseMaterial3D.BLEND_MODE_ADD], ["shade", B, BaseMaterial3D.BLEND_MODE_SUB]])
	b.mesh.surface_set_material(0, mat_of(a, 0))          # one glTF material in both sections
	order(root, [{"name": "node_0000", "section": 0}, {"name": "node_0001", "section": 1}, {"name": "node_0002", "section": 0},
			{"name": "node_0003", "section": 0}])
	StageTex.new({"no_z": ["hidden"]}).bind(root)
	var w := mat_of(a.get_child(0))
	var r := mat_of(b.get_child(0))
	check(w != r and w.resource_name == "fence" and r.resource_name == "fence", "a material of both sections: a copy for section 0")
	check(w.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_ALWAYS and w.transparency == B,
			"section 0 (ZMSK 0): every fragment's z, its opaque texels' before the shadow pass")
	# regression: a pre-pass of the opaque texels hid the opaque scene an additive sheet adds to (0750's clouds lay on black)
	check(d.get_child_count() == 2, "both sheets are layers")
	for l: Node in d.get_children():
		check(mat_of(l).depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_ALWAYS and mat_of(l).transparency == BaseMaterial3D.TRANSPARENCY_ALPHA,
				"%s keeps what is behind it: its z when it draws" % l.name)
	for l: Node in b.get_children() + c.get_children():
		check(mat_of(l).depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_DISABLED and mat_of(l).transparency == BaseMaterial3D.TRANSPARENCY_ALPHA,
				"%s: section 1 (ZMSK 1), or TEST_1 0x53001's RGB_ONLY: no z" % mat_of(l).resource_name)
	check(mat_of(a).depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY, "an opaque draw as it was")
	var shade := StageShade.new({"states": [STATE]})
	shade.bind(root)
	var own := code_of(a.get_child(0))
	check(own.contains("depth_draw_always") and own.contains("depth_prepass_alpha") and code_of(b.get_child(0)).contains("depth_draw_never"),
			"the depth modes in the shaders")
	for code: String in [own, code_of(b.get_child(0))]:
		check(code.contains(FighterLight.MASK_SHADE % FighterLight.SHADED[FighterLight.BLEND]), "one mask for both: of the z the pixel holds")
	root.free()


## A section-0 env pass writes the z of every fragment: over an alpha-tested base (a5/0158, 0160, 0162) its holes' too.
func _env_depths() -> void:
	for e: Array in [[S, 0, true], [O, 0, false], [S, 1, false]]:
		var root := Node3D.new()
		var mi := node(root, "body", [["base", e[0]], ["env", B, BaseMaterial3D.BLEND_MODE_ADD]])
		mat_of(mi, 1).albedo_texture = ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
		StageTex.new({"env": [{"material": "env", "scale": [1.0, 1.0], "dest_alpha": false, "base": "base", "base_env": false,
				"add": true, "section": e[1]}]}).bind(root)
		check(code_of(mi, 1).contains("depth_draw_always" if e[2] else "depth_draw_never")
				and not code_of(mi, 1).contains("depth_draw_never" if e[2] else "depth_draw_always"),
				"an env pass of section %d over a base of transparency %d %s" % [e[1], e[0], "writes z" if e[2] else "writes none"])
		root.free()


func _alpha_layer() -> void:
	var root := Node3D.new()
	root.name = "stage"
	var ground := node(root, "node_0000", [["rock", O], ["sheet", B], ["lava", B, BaseMaterial3D.BLEND_MODE_ADD]])
	var pool := node(root, "node_0001", [["pool", B, BaseMaterial3D.BLEND_MODE_ADD]])
	var far := node(root, "node_0002", [["pool", B, BaseMaterial3D.BLEND_MODE_ADD]])
	far.mesh.surface_set_material(0, mat_of(pool))
	order(root, [{"name": "node_0000"}, {"name": "node_0001"}, {"name": "node_0002"}])
	var shade := StageShade.new({"states": [STATE]})
	shade.bind(root)
	check(StageUnder.bind(root, [], shade) == null, "nothing without a list")
	var under := [["node_0000", "rock"], ["node_0000", "sheet"]]
	var u := StageUnder.bind(root, [{"node": "node_0001", "material": "pool", "reads": "alpha", "under": under},
			{"node": "node_0002", "material": "pool", "reads": "alpha", "under": under},
			{"node": "node_0000", "material": "lava", "reads": "alpha", "solid": true, "under": [["node_0000", "rock"], ["node_0000", "lava"]]}], shade)
	check(u != null and u.groups.size() == 2, "a picture for each list of draws, shared by its layers")
	var g: Dictionary = u.groups[0]
	check(g.layers.size() == 2 and g.copies.size() == 2, "two layers, a copy of each draw under them (%d, %d)" % [g.layers.size(), g.copies.size()])
	check((g.cam as Camera3D).cull_mask == 1 << StageUnder.FIRST_LAYER and (u.groups[1].cam as Camera3D).cull_mask == 2 << StageUnder.FIRST_LAYER,
			"a visual layer a picture")
	var other := Camera3D.new()
	check(g.copies.all(func(c: Dictionary) -> bool: return c.node.layers == (g.cam as Camera3D).cull_mask)
			and other.cull_mask & (g.cam as Camera3D).cull_mask == 0, "which no other camera shows")
	other.free()
	check((g.cam as Camera3D).environment.background_color == Color.WHITE, "the fill's alpha is full")
	var draws: Array = g.copies.map(func(c: Dictionary) -> String: return ((c.node as MeshInstance3D).material_override as ShaderMaterial).shader.code)
	check(draws.all(func(c: String) -> bool: return c.contains(StageShade.WRITE_ALPHA)), "the copies write their alpha")
	check(draws[0].contains("depth_draw_always") and draws[1].contains("depth_draw_never"), "an opaque one its z too")
	var layer := pool.get_child(0)
	check(code_of(layer).contains("blend_add") and code_of(layer).contains(StageShade.BY_ALPHA)
			and not code_of(layer).contains("ALPHA *= t.a"), "the layer adds Cs x that alpha, not its own")
	var sm := (layer as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
	check(sm.get_shader_parameter("under") == (g.vp as SubViewport).get_texture(), "read from the picture")
	check((far.get_child(0) as MeshInstance3D).get_surface_override_material(0) != null, "the second layer too")
	# solid: the draws under a layer that writes z are seen through its alpha alone
	check(code_of(ground.get_child(1)).contains(StageShade.SOLID) and ground.layers == 0, "a solid layer hides the draws under it")
	check(u.groups[1].copies.size() == 2, "a node's own draws under the layer")
	var glow := StageGlow.from_filters([{"type": 1, "cfg": [128, 0, 72, 2], "params": [0.0, 0.0, 1.0]}])
	glow.mark(root, {})
	check(g.copies.all(func(c: Dictionary) -> bool: return c.node.get_children().all(func(p: Node) -> bool: return not p.has_meta(StageGlow.PASS_META))),
			"the glow marks no copy")
	glow.sync()
	# each frame: the copies fade with their sources, the camera follows; a picture nothing reads is not drawn
	get_root().add_child(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 33.0
	cam.transform = Transform3D(Basis.IDENTITY, Vector3(0.3, 0.3, 6.0))
	cam.make_current()
	(g.copies[1].of as MeshInstance3D).transparency = 0.25
	u.sync()
	check((g.cam as Camera3D).fov == 33.0 and (g.cam as Camera3D).global_transform == cam.global_transform, "the main view's camera")
	check((g.vp as SubViewport).size == Vector2i(get_root().get_texture().get_size()).maxi(2), "and size")
	check((g.copies[1].node as MeshInstance3D).transparency == 0.25, "a copy fades with its source")
	(g.copies[1].of as MeshInstance3D).transparency = 0.0
	(g.copies[1].of as MeshInstance3D).sorting_offset += 1.0
	u.sync()
	check((g.copies[1].node as MeshInstance3D).transparency == 0.0
			and (g.copies[1].node as MeshInstance3D).sorting_offset == (g.copies[1].of as MeshInstance3D).sorting_offset, "and back, and sorts with it")
	check((g.vp as SubViewport).render_target_update_mode == SubViewport.UPDATE_ALWAYS, "drawn while a layer is in view")
	cam.rotation.y = PI
	u.sync()
	check((g.vp as SubViewport).render_target_update_mode == SubViewport.UPDATE_DISABLED, "and not behind the camera")
	root.free()


## Regression: a subtracting layer's overshoot below 0 stayed in the float frame and took from what later layers add (0792).
func _sub_layer() -> void:
	var root := Node3D.new()
	root.name = "stage"
	node(root, "node_0000", [["rock", O], ["mist", B], ["dark", B, BaseMaterial3D.BLEND_MODE_SUB]])
	var top := node(root, "node_0001", [["dark2", B, BaseMaterial3D.BLEND_MODE_SUB]])
	order(root, [{"name": "node_0000"}, {"name": "node_0001"}])
	var shade := StageShade.new({"states": [STATE]})
	shade.bind(root)
	var u := StageUnder.bind(root, [{"node": "node_0000", "material": "dark", "reads": "colour", "under": [["node_0000", "rock"], ["node_0000", "mist"]]},
			{"node": "node_0001", "material": "dark2", "reads": "colour", "under": [["node_0000", "rock"], ["node_0000", "dark"]]}], shade)
	check(u.groups.size() == 2 and (u.groups[0].vp as SubViewport).transparent_bg, "the blends collected over nothing")
	var c: Array = u.groups[0].copies.map(func(k: Dictionary) -> String: return ((k.node as MeshInstance3D).material_override as ShaderMaterial).shader.code)
	check(c[0].contains(StageShade.HIDE) and c[1].contains(StageShade.COLLECT[BaseMaterial3D.BLEND_MODE_MIX]), "the opaque draw hides, the blend is collected")
	check(code_of(top.get_child(0)).contains(StageShade.SUB_OUT) and code_of(top.get_child(0)).contains("blend_sub"), "the layer: no more than what is there")
	var first := (root.get_node("node_0000").get_child(1) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
	var second := (top.get_child(0) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
	check(first.get_shader_parameter("full") == true and second.get_shader_parameter("full") == false,
			"over another such layer the excess above 1 is gone already")
	root.free()


## The draws that write their z among the blended ones, which Godot's depth texture does not hold: their distance goes into a picture
## the shadows' mask reads, in the frames that cast a shadow and can show them.  Regression: 0414's light and shade on its carpets
## were tested at the ground below them and stood lit in the fighters' shadows.
func _shadow_depths() -> void:
	var root := Node3D.new()
	root.name = "stage"
	var a := node(root, "node_0000", [["rock", O], ["floor", B], ["wall", O]])
	node(root, "node_0001", [["light", B]])
	order(root, [{"name": "node_0000", "section": 0, "late": ["wall"]}, {"name": "node_0001", "section": 1}])
	StageTex.new({}).bind(root)
	var shade := StageShade.new({"states": [STATE]})
	shade.bind(root)
	var u := StageUnder.bind(root, [], shade)
	check(u != null and u.groups.size() == 1 and u.groups[0].reads == StageUnder.DEPTH, "a picture of its own, without a list")
	if u == null:
		root.free()
		return
	var g: Dictionary = u.groups[0]
	check(g.copies.map(func(c: Dictionary) -> String: return mat_of(c.of).resource_name) == ["floor", "wall"],
			"the section-0 blend and the opaque draw after it, not the ground nor section 1")
	for c: Dictionary in g.copies:
		var code := ((c.node as MeshInstance3D).material_override as ShaderMaterial).shader.code
		check(code.contains(StageShade.WRITE_Z) and code.contains("depth_draw_always") and code.contains("a < cutoff") and not code.contains("sdw_"),
				"a copy writes its distance where its alpha test passes, the nearest one's")
	# a skinned node's layer draws a mesh rebuilt every frame (StageAnim): the copy follows it
	get_root().add_child(root)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0.3, 0.3, 6.0)
	cam.make_current()
	var vols := ShadowPass.new()
	root.add_child(vols)
	var on := func() -> Array:
		u.sync()
		return [(g.vp as SubViewport).render_target_update_mode == SubViewport.UPDATE_ALWAYS, ShadowPass.globals[&"sdw_blended"]]
	check(on.call() == [false, false], "no shadow cast: not drawn, not read")
	vols.show_volumes([{matrix = Transform3D.IDENTITY, kind = 0, sign = 1}], Vector4(0.1, 0.1, 0.1, 0.5))
	check(on.call() == [true, true], "drawn and read under a shadow")
	var other := ArrayMesh.new()
	DrawLayers.copy_surface((a.get_child(0) as MeshInstance3D).mesh, 0, other)
	(a.get_child(0) as MeshInstance3D).mesh = other
	u.sync()
	check((g.copies[0].node as MeshInstance3D).mesh == other, "a copy draws its source's mesh of the frame")
	cam.rotation.y = PI
	check(on.call() == [false, false], "none of them in the view")
	cam.rotation.y = 0.0
	on.call()
	root.free()
	check(ShadowPass.globals[&"sdw_blended"] == false, "the stage's leaving takes its picture with it")


## The stages whose exports list such layers, bound as the viewer binds them (assets of `make import`, when there).
func _real() -> void:
	for e: Array in [["0310", "alpha"], ["0291", "alpha"], ["0792", "colour"], ["0428", "colour"]]:
		var path := "res://assets/stage_%s.glb" % e[0]
		if not ResourceLoader.exists(path):
			print("%s: skipped (no asset)" % path)
			continue
		var stage := (load(path) as PackedScene).instantiate()
		var root: Node = stage if stage.name == "stage" else stage.find_child("stage", true, false)
		var ex: Dictionary = root.get_meta("extras")
		BoutViewer.apply_gs_blend(stage)
		BoutViewer.order_stage_nodes(root, ex.sc3_stage_anim)
		StageAnim.new(ex.sc3_stage_anim).bind(root)
		var tex := StageTex.new(ex.sc3_stage_tex)
		tex.bind(root)
		BoutViewer.shade_stage(root, ex, tex)
		var u := root.get_node_or_null("stage_under") as StageUnder
		check(u != null and u.groups.any(func(g: Dictionary) -> bool: return g.reads == e[1] and not g.copies.is_empty()),
				"%s: its layers read the %s under them" % [e[0], e[1]])
		stage.free()
