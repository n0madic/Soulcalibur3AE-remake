extends SceneTree
## The effects and the models at the edge of the GS's coordinates, drawn (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --script res://tests/render_frame_edge.gd
## A sprite with a corner 2048 pixels or more from the frame's centre is not drawn, and a strip's triangle with such a vertex or one
## nearer than 0.08 m neither (GsDepth.SPAN, docs/formats/motion-commands.md 5 "The frame's edge").  Each effect shader draws a sheet
## over the whole frame twice: once just inside the limit and once past it.
## Regression: the port drew both (20 of 352 of command 5000's sprites on 15 save states have no packet in the game).
## So do a fighter's triangles, its env pass's and those of a stage's culled programs and skinned packets; a stage's others the EE cuts
## at the limits and draws (GsDepth.CORNER_GLSL).  The vertex colours lie over the picture without perspective: `_slope`, `_cut`.
## Regressions: they were interpolated with it, and the fighters' triangles past the limit drawn; then a stage's were lost too (a hole in
## 0372's floor, states_stages/s0372_900).

const HALF_TAN := 0.35
const DEPTH := 2.0
const INSIDE := 0.97                       # of GsDepth.reach
const OUTSIDE := 1.03
const TICKS := 3
const SLOPE := [1.0, 0.2]                  # the vertex colours of a sheet from FAR_NEAR[0] to FAR_NEAR[1] before the eye
const FAR_NEAR := [1.0, 20.0]
const MODELS := ["stage", "stage culled", "stage skinned", "fighter", "stage alpha", "fighter alpha", "env alpha", "fighter env alpha"]
const CUT := ["stage", "stage alpha", "env alpha"]      # the draws the EE cuts at the limits
const FLAGS := {"stage culled": 1.0, "stage skinned": GsDepth.DROPPED}   # UV2.y of the rest of a stage's

var failed := 0
var vp := SubViewport.new()
var cam := Camera3D.new()
var tex: ImageTexture


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		print("FAIL: ", what)


## Whether the frame's centre is lit after `make` built its draw under a node of its own.
func _lit(make: Callable) -> bool:
	var host := Node3D.new()
	vp.add_child(host)
	make.call(host)
	for i in TICKS:
		await process_frame
	var img := vp.get_texture().get_image()
	host.queue_free()
	await process_frame
	return img.get_pixel(vp.size.x / 2, vp.size.y / 2).r > 0.2


## The material of a model's draw: a stage's (StageShade) or a fighter's (FighterLight) solid one or additive layer, or an env pass
## scaled by its base's vertex alpha (StageTex), a white texture on all.
func _model(kind: String) -> ShaderMaterial:
	var alpha := kind.ends_with("alpha")
	if kind.begins_with("stage"):
		var src := StandardMaterial3D.new()
		src.albedo_texture = tex
		if alpha:
			src.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			src.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		var shade := StageShade.new({"states": [{}]})
		var mat: ShaderMaterial = shade.material_for(src, StageShade.USE_DRAW)
		mat.set_meta(&"shade", shade)
		return mat
	var mat := ShaderMaterial.new()
	var values := {tex = tex, program = 0, ambient = Vector3.ONE, clamp_max = FighterLight.CLAMP}
	if kind.contains("env"):
		mat.shader = StageTex.new({})._env_shader(StageTex.ENV_ADD)
		values = {env_tex = tex, base_tex = tex, dest_alpha = StageTex.AD_BASE, edge_lost = kind.begins_with("fighter")}
	else:
		mat.shader = FighterLight.shader(FighterLight.ADD if alpha else FighterLight.OPAQUE, false, alpha)
	for k: String in values:
		mat.set_shader_parameter(k, values[k])
	return mat


func _sheet(parent: Node, mat: Material, v: Array, c: Array, flag := 0.0) -> void:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array(v)
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arr[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2(0, flag), Vector2(0, flag), Vector2(0, flag), Vector2(0, flag)])
	arr[Mesh.ARRAY_COLOR] = PackedColorArray(c)
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 2, 3, 1] if flag > 0.5 else [0, 1, 2, 2, 1, 3])   # a culled draw's front
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	(mi.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	parent.add_child(mi)


## The frame's centre under a sheet that falls away from the eye, its place there halfway up the picture: halfway between the two
## colours, though the sheet's middle lies behind (with perspective 0.96).
func _slope(kind: String) -> void:
	await _slope_of(kind, func(p: Node, v: Array) -> void:
		_sheet(p, _model(kind), v, _slope_colours(kind.ends_with("alpha")), FLAGS.get(kind, 0.0)))


func _slope_colours(alpha: bool) -> Array:
	return [SLOPE[1], SLOPE[0], SLOPE[1], SLOPE[0]].map(func(x: float) -> Color:
		return Color(1, 1, 1, x) if alpha else Color(x, x, x))


## `make`(parent, the corners) draws the sheet.
func _slope_of(kind: String, make: Callable) -> void:
	var y: float = 0.8 * HALF_TAN
	var v := [Vector3(-1, y, -1) * FAR_NEAR[1], Vector3(-1, -y, -1) * FAR_NEAR[0], Vector3(1, y, -1) * FAR_NEAR[1], Vector3(1, -y, -1) * FAR_NEAR[0]]
	var host := Node3D.new()
	vp.add_child(host)
	make.call(host, v)
	for i in TICKS:
		await process_frame
	var got := vp.get_texture().get_image().get_pixel(vp.size.x / 2, vp.size.y / 2).srgb_to_linear().r      # no GammaFrame: sRGB out
	host.queue_free()
	await process_frame
	var per_row: float = (SLOPE[0] - SLOPE[1]) / (0.8 * vp.size.y)
	check(absf(got - 0.5 * (SLOPE[0] + SLOPE[1])) < per_row + 0.01, "%s: %.3f at the middle of the picture" % [kind, got])


## The frame's centre under a floor that runs from `far` before the eye to a metre behind it, height `h` below, cut by the EE at the
## frame's limit: the colour there within CUT_OFF of the vertices' difference of the one the cut triangle's own corners give.
const CUT_OFF := 0.05
const HALF := 0.2                          # m: so narrow that it leaves the frame's limit at the bottom alone

func _cut(kind: String) -> void:
	var h := 0.5
	var far := 20.0
	var back := -1.0
	var tilt := Basis(Vector3.RIGHT, -0.15)              # the eye looks down, the floor's horizon above the centre
	var v := [Vector3(-HALF, -h, -far), Vector3(HALF, -h, -far), Vector3(-HALF, -h, -back), Vector3(HALF, -h, -back)].map(
			func(p: Vector3) -> Vector3: return tilt.inverse() * p)
	var c := [SLOPE[1], SLOPE[1], SLOPE[0], SLOPE[0]].map(func(x: float) -> Color:
		return Color(1, 1, 1, x) if kind.ends_with("alpha") else Color(x, x, x))
	var host := Node3D.new()
	vp.add_child(host)
	_sheet(host, _model(kind), v, c)
	for i in TICKS:
		await process_frame
	var got := vp.get_texture().get_image().get_pixel(vp.size.x / 2, vp.size.y / 2).srgb_to_linear().r
	host.queue_free()
	await process_frame
	# along the floor's middle line: the corner far off and the one the EE makes where the line comes to the limit
	var rows := func(p: Vector3) -> float: return p.y / -p.z
	var a: Vector3 = (v[0] + v[1]) * 0.5
	var b: Vector3 = (v[2] + v[3]) * 0.5
	var reach := GsDepth.CLIP_SPAN / (0.5 * GsDepth.FRAME_ROWS) * HALF_TAN
	var s := 0.0
	var lo := 0.0
	var hi := 1.0
	for i in 60:                                            # the share of the line at the limit, by halving
		s = 0.5 * (lo + hi)
		var p := a.lerp(b, s)
		if -p.z > 0.0 and absf(rows.call(p)) < reach:
			lo = s
		else:
			hi = s
	var edge := a.lerp(b, s)
	var t: float = -rows.call(a) / (rows.call(edge) - rows.call(a))        # of the way on the screen from the far corner to it
	var want := lerpf(SLOPE[1], lerpf(SLOPE[1], SLOPE[0], s), t)
	check(absf(got - want) < CUT_OFF * (SLOPE[0] - SLOPE[1]) + 0.01, "%s: %.3f on the cut floor, the game's %.3f" % [kind, got, want])


## A quad's corners at DEPTH that reach `k` of the limit upward and cover the centre: top left, bottom left, top right, bottom right.
func _corners(k: float) -> Array:
	var y := GsDepth.reach(HALF_TAN).y * DEPTH * k
	return [Vector3(-y, y, -DEPTH), Vector3(-y, -1, -DEPTH), Vector3(y, y, -DEPTH), Vector3(y, -1, -DEPTH)].map(
			func(v: Vector3) -> Vector3: return Vector3(v.x * 0.5, v.y, v.z))


func _tri_mesh(parent: Node, code: String, v: Array, c := [Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = GsDepth.with_funcs(code)
	mat.set_shader_parameter("tex", tex)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array(v)
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1)])
	arr[Mesh.ARRAY_COLOR] = PackedColorArray(c)
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 2, 1, 3])
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	(mi.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	parent.add_child(mi)


func _trail(parent: Node, k: float) -> void:
	var c := _corners(k)
	var tr := WeaponTrail.new()
	tr.rim = PackedVector3Array([c[0], c[2]])
	tr.centre = PackedVector3Array([c[1], c[3]])
	tr.arc = PackedFloat32Array([0.0, 1.0])
	tr.colours = [Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]
	tr.shown_alpha = 1.0
	tr.alpha_reg = WeaponTrail.ALPHA_REGS[0]
	tr.draw(parent, {}, {WeaponTrail.KIND_SPRITE[0][0]: [tex]})


## A square of half size `half` turned by an eighth: its corners lie sqrt(2) x half from the centre.
func _sprite(parent: Node, half: float) -> void:
	var fx := StageFx.new({})
	var mi := fx.billboards(parent, tex, 1, false)
	mi.multimesh.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3(0, 0, -DEPTH)))
	mi.multimesh.set_instance_color(0, Color.WHITE)
	mi.multimesh.set_instance_custom_data(0, Color(half, half, 0.125, 0))


func _smoke(parent: Node, half: float) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = GsDepth.with_funcs(SelectSmoke.SHADER)
	mat.set_shader_parameter("tex", tex)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = MultiMesh.new()
	mi.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mi.multimesh.use_colors = true
	mi.multimesh.use_custom_data = true
	mi.multimesh.mesh = QuadMesh.new()
	mi.multimesh.instance_count = 1
	mi.multimesh.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3(0, 0, -DEPTH)))
	mi.multimesh.set_instance_color(0, Color.WHITE)
	mi.multimesh.set_instance_custom_data(0, Color(half, half, 0.125, 0))
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	parent.add_child(mi)


func _command_sprite(parent: Node, half: float) -> void:
	var d := FxDraw.new()
	d.begin(cam.global_transform, HALF_TAN)
	d.sprite(1, FxDraw.ADD, Vector3(0, 0, -DEPTH), Vector2(half, half), Color.WHITE, 1.0, 0.125)
	d.flush(parent, {1: tex}, {})


func _command_strip(parent: Node, v: Array) -> void:
	var d := FxDraw.new()
	d.begin(cam.global_transform, HALF_TAN)
	d.strip(1, FxDraw.ADD, PackedVector3Array(v), PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]),
			PackedColorArray(_slope_colours(false)))
	d.flush(parent, {1: tex}, {})


func _run() -> void:
	await process_frame
	vp.size = Vector2i(64, 48)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	cam.fov = rad_to_deg(2.0 * atan(HALF_TAN))
	cam.near = 0.01
	cam.far = 3.0 * GsDepth.FAR
	vp.add_child(cam)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	tex = ImageTexture.create_from_image(img)

	check(not await _lit(func(_p: Node) -> void: pass), "an empty frame is dark")
	var meshes := {rain = StageFx.RAIN_SHADER, streak = FighterSprites.STREAK_SHADER, glare = WeaponGlare.SHADER, lightning = StageFx.LGT_SHADER,
			trail = WeaponTrail.SHADER, wave = EffectObjects.WAVE_SHADER}
	for name: String in meshes:
		await _slope_of(name, func(p: Node, v: Array) -> void: _tri_mesh(p, meshes[name], v, _slope_colours(false).map(GsDepth.stored)))
	await _slope_of("a command's strip", _command_strip)
	for name: String in ["rain", "streak", "glare", "lightning"]:
		var code: String = meshes[name]
		check(await _lit(func(p: Node) -> void: _tri_mesh(p, code, _corners(INSIDE))), "%s: a sheet inside the limit" % name)
		check(not await _lit(func(p: Node) -> void: _tri_mesh(p, code, _corners(OUTSIDE))), "%s: a sheet past it" % name)
		var near := _corners(0.5)
		near[0] = Vector3(-0.01, 0.01, -0.07)
		near[2] = Vector3(0.01, 0.01, -0.07)
		check(not await _lit(func(p: Node) -> void: _tri_mesh(p, code, near)), "%s: a sheet that starts at the eye" % name)
	var white := [Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]
	for kind: String in MODELS:
		var mat := _model(kind)
		var near := _corners(0.5)
		near[0] = Vector3(-0.01, 0.01, -0.07)
		near[2] = Vector3(0.01, 0.01, -0.07)
		var behind := _corners(0.5)
		behind[0] = Vector3(-1, 1, 1)
		var flag: float = FLAGS.get(kind, 0.0)
		var cut := kind in CUT
		check(await _lit(func(p: Node) -> void: _sheet(p, mat, _corners(INSIDE), white, flag)), "%s: inside the limit" % kind)
		check(cut == await _lit(func(p: Node) -> void: _sheet(p, mat, _corners(OUTSIDE), white, flag)), "%s: past it" % kind)
		check(cut == await _lit(func(p: Node) -> void: _sheet(p, mat, near, white, flag)), "%s: starts at the eye" % kind)
		check(await _lit(func(p: Node) -> void: _sheet(p, mat, behind, white, flag)), "%s: the triangle without the vertex behind the eye" % kind)
		var far := _corners(0.5).map(func(v: Vector3) -> Vector3: return v / DEPTH * 1.03 * GsDepth.FAR)
		check(not await _lit(func(p: Node) -> void: _sheet(p, mat, far, white, flag)), "%s: past the z field's end" % kind)
		await _slope(kind)
		if cut:
			await _cut(kind)
	check(await _lit(func(p: Node) -> void: _trail(p, INSIDE)), "a trail inside the limit")
	check(not await _lit(func(p: Node) -> void: _trail(p, OUTSIDE)), "a trail past it")
	# the narrower limit is the width's
	var edge := GsDepth.reach(HALF_TAN).x * DEPTH / sqrt(2.0)
	for name: String in ["a sprite", "a command's sprite", "the select's smoke"]:
		var draw: Callable = {"a sprite": _sprite, "a command's sprite": _command_sprite, "the select's smoke": _smoke}[name]
		check(await _lit(func(p: Node) -> void: draw.call(p, edge * INSIDE)), name + " inside the limit")
		check(not await _lit(func(p: Node) -> void: draw.call(p, edge * OUTSIDE)), name + " with a corner past it")
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)
