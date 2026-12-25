extends SceneTree
## Section 0 under the stage, drawn (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --script res://tests/render_section0.gd
## The game draws buffer set 0 (the fighters' section 0, the models in the order P1's weapon, P2's weapon, P1's body, P2's body)
## right after the frame background and before the stage, every section-0 draw writing z (docs/formats/model.md 2.2 "Draw
## sections"), so a section-0 blend lies over the earlier models' surfaces even where a stage surface stands between them, and
## hides that stage surface.  FighterLight's SET0 redraw does it in Godot's passes: this scene puts P1's body's blend (blue,
## alpha 0.5) in front of a stage sheet (green) on the left and of P2's weapon (yellow, earlier in set 0) and P2's body (red,
## later) behind both.  Regression: where the stage stood between the blend and P2's weapon the port showed the blend over the
## background colour (the weapon's place never reached the stencil); the background's colour under the blend, the later
## model hidden by the blend's z and the blend behind the stage keep their checks.
## Then the shadows (`_shadows`): the game's End tests its z buffer, where the blend stands, so a volume at the blend darkens the
## whole pixel, the late layers over the blend and the surfaces under it too, and a volume behind it nothing there (docs/05 3
## "Shadows").  Regression: Godot's depth texture lacked the blend (FighterLight EARLY_Z), so the late layers over it took the mask of
## the scene behind: a dark sheet beside the end of Rock's braid on 0428 that the game does not show.

const BG := Color(0.2, 0.2, 0.2)          # the frame background (GS values)
const TOLERANCE := 1.5 / 255.0
const SHADE := Vector4(0.1, 0.02, 0.05, 0.6)     # the shadow's S (gamma), A
const BLEND_Z := -3.0


func _init() -> void:
	_run.call_deferred()


## A quad of one colour and alpha in the plane z, named for its material (the op key FighterLight binds).
static func _quad(name: String, x0: float, x1: float, y0: float, y1: float, z: float, col: Color, blend: bool) -> MeshInstance3D:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(x0, y0, z), Vector3(x1, y0, z), Vector3(x1, y1, z),
			Vector3(x0, y0, z), Vector3(x1, y1, z), Vector3(x0, y1, z)])
	var cols := PackedColorArray()
	cols.resize(6)
	cols.fill(col)
	a[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var m := StandardMaterial3D.new()
	m.resource_name = name
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if blend else BaseMaterial3D.TRANSPARENCY_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, m)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	return mi


## Every bound material unlit: c = the vertex colour (program 0, ambient 1).
static func _unlit(fl: FighterLight) -> void:
	for m in fl.mats:
		(m.sm as ShaderMaterial).set_shader_parameter("program", 0)
		(m.sm as ShaderMaterial).set_shader_parameter("ambient", Vector3.ONE)


func _run() -> void:
	await process_frame
	var vp := SubViewport.new()
	vp.size = Vector2i(100, 100)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.mesh_lod_threshold = 0.0                      # every model whole, as the root viewport (project.godot)
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 10.0
	cam.near = 0.1
	cam.far = 20.0
	vp.add_child(cam)
	var bg := StageBackground.new(PackedByteArray())
	bg.above = BG
	var env := Environment.new()
	bg.bind(env)
	bg.update(cam.global_transform)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	# the stage: an opaque sheet over the left half, between the blend and P2's models
	var stage := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(5, 10)
	stage.mesh = q
	stage.position = Vector3(-2.5, 0, -4)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_color = Color(0, 1, 0)
	stage.material_override = sm
	vp.add_child(stage)
	# P2: its body (red, lower half) and its weapon (yellow, upper half) behind the stage's plane
	var p2 := Node3D.new()
	vp.add_child(p2)
	var body := _quad("f_body", -2, 1, -5, 0, -5, Color(1, 0, 0), false)
	var weapon := _quad("f_weapon", -2, 1, 0, 5, -5, Color(1, 1, 0), false)
	weapon.set_meta(WeaponAttach.PART, 0)
	p2.add_child(body)
	p2.add_child(weapon)
	var fl2 := FighterLight.new()
	fl2.background = bg
	fl2.bind(p2, {f_body = {section = 0}, f_weapon = {section = 0}}, 1)
	# P1: its body's section-0 blend in front of everything, and a second one behind the stage
	var p1 := Node3D.new()
	vp.add_child(p1)
	p1.add_child(_quad("b_front", -4, 4, -2, 2, BLEND_Z, Color(0, 0, 1, 0.5), true))
	for x: float in [-3.8, 0.6, 3.2]:                       # its late layer over the stage, P2's weapon and nothing behind the blend
		p1.add_child(_quad("b_late", x, x + 0.3, 0.3, 0.7, BLEND_Z + 0.1, Color(1, 1, 1, 0.5), true))
	p1.add_child(_quad("b_back", -1.5, -0.5, 3, 4, -4.5, Color(1, 0, 1, 0.5), true))
	var fl1 := FighterLight.new()
	fl1.background = bg
	fl1.bind(p1, {b_front = {section = 0}, b_back = {section = 0}, b_late = {section = 1}}, 0)
	var sl := StageLights.new()
	sl.reset()
	for fl in [fl1, fl2]:
		(fl as FighterLight).update(sl.block(1), 1.0, Vector3.ZERO, Vector3.ZERO)
		_unlit(fl)
	vp.add_child(FighterLight.reset_pass())
	var pass_ := ShadowPass.new()
	vp.add_child(pass_)
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var im := vp.get_texture().get_image()
	var mix := func(c: Color) -> Color: return Color(0, 0, 1).lerp(c, 0.5)
	var cases := [
		[-1.0, 1.0, mix.call(Color(1, 1, 0)), "the blend over P2's weapon with the stage between (the weapon is drawn before it)"],
		[0.5, 1.0, mix.call(Color(1, 1, 0)), "the blend over P2's weapon"],
		[-1.0, -1.0, mix.call(BG), "the blend over the background, P2's body behind the stage (a later model: hidden by its z)"],
		[0.5, -1.0, mix.call(BG), "the blend over the background, P2's body behind it (a later model)"],
		[-3.0, 0.0, mix.call(BG), "the blend over the background, the stage behind it hidden"],
		[2.5, 0.0, mix.call(BG), "the blend over nothing: the background"],
		[-1.0, -3.0, Color(0, 1, 0), "the stage in front of P2's body"],
		[0.5, -3.0, Color(1, 0, 0), "P2's body alone"],
		[0.5, 3.0, Color(1, 1, 0), "P2's weapon alone"],
		[-1.0, 3.5, Color(0, 1, 0), "a blend behind the stage: the stage drawn after it covers it"],
		[3.0, 3.0, BG, "nothing: the background"],
	]
	var failed := 0
	for c in cases:
		var px := im.get_pixel(int((float(c[0]) + 5.0) * 10.0), int((5.0 - float(c[1])) * 10.0)).srgb_to_linear()
		var want: Color = c[2]
		var ok := absf(px.r - want.r) <= TOLERANCE and absf(px.g - want.g) <= TOLERANCE and absf(px.b - want.b) <= TOLERANCE
		failed += int(not ok)
		print("%s %s: (%.3f, %.3f, %.3f), want (%.3f, %.3f, %.3f)" % ["ok  " if ok else "FAIL", c[3], px.r, px.g, px.b,
				want.r, want.g, want.b])
	failed += await _shadows(vp, pass_, im)
	print("OK" if failed == 0 else "FAILED: %d" % failed)
	quit(1 if failed else 0)


## The same picture under volumes at the blend, behind it and in front, against `plain`: the shade once on every pixel whose z
## buffer's point lies in the volume; returns the failures.
func _shadows(vp: SubViewport, pass_: ShadowPass, plain: Image) -> int:
	var s: Vector3 = ShadowPass.packed(SHADE)[0]
	var a: float = ShadowPass.packed(SHADE)[1]
	# [x, y, the z of the pixel's nearest z writer, name]
	var places := [[-3.65, 0.5, BLEND_Z, "a late layer over the blend, the stage behind"], [0.75, 0.5, BLEND_Z, "one with P2's weapon behind"],
		[3.35, 0.5, BLEND_Z, "one with nothing behind"], [-3.0, 0.0, BLEND_Z, "the blend, the stage behind"],
		[-1.0, 1.0, BLEND_Z, "the blend over P2's weapon behind the stage"], [0.5, 1.0, BLEND_Z, "the blend over P2's weapon"],
		[0.5, -1.0, BLEND_Z, "the blend before P2's body"], [2.5, 0.0, BLEND_Z, "the blend with nothing behind"],
		[-1.0, -3.0, -4.0, "the stage"], [0.5, 3.0, -5.0, "P2's weapon"], [3.0, 3.0, -INF, "nothing"]]
	var failed := 0
	for v: Array in [["at the blend", BLEND_Z - 0.05, BLEND_Z + 0.05], ["behind the blend", -5.5, BLEND_Z - 0.5],
			["at its late layers alone", BLEND_Z + 0.07, BLEND_Z + 0.2]]:
		var box := Transform3D(Basis(Vector3(40, 0, 0), Vector3(0, 0, v[2] - v[1]), Vector3(0, -40, 0)), Vector3(0, 0, v[1]))
		pass_.show_volumes([{matrix = box, kind = 0, sign = 1}], SHADE)
		for i in 4:
			await RenderingServer.frame_post_draw
		var im := vp.get_texture().get_image()
		for p: Array in places:
			var at := Vector2i(int((float(p[0]) + 5.0) * 10.0), int((5.0 - float(p[1])) * 10.0))
			var was := plain.get_pixelv(at).srgb_to_linear()
			var got := im.get_pixelv(at).srgb_to_linear()
			var shadowed: bool = p[2] > v[1] and p[2] < v[2]
			var want := Vector3(was.r, was.g, was.b)
			if shadowed:
				want += (s - want) * a
			var ok := absf(got.r - want.x) <= TOLERANCE and absf(got.g - want.y) <= TOLERANCE and absf(got.b - want.z) <= TOLERANCE
			failed += int(not ok)
			print("%s a volume %s, %s: (%.3f, %.3f, %.3f), want (%.3f, %.3f, %.3f)%s" % ["ok  " if ok else "FAIL", v[0], p[3],
					got.r, got.g, got.b, want.x, want.y, want.z, " in the shadow" if shadowed else ""])
	return failed
