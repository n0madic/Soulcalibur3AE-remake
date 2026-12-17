extends SceneTree
## The weapon trails' blend, drawn (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --script res://tests/render_trail.gd
## A trail draws with ALPHA_2 = WeaponTrail.ALPHA_REGS[a8] (docs/formats/motion-commands.md 5): entry 0 = 0x48, Cs As + Cd, entry
## 5 = 0x44, (Cs - Cd) As + Cd, As = the texel's alpha x the vertex alpha (alpha x scale x fade).  This scene draws two bands of
## one colour over a grey background, one at the fade's alpha 1 and one at 0.25, under each entry, and reads them back.
## Regression: the trails' shader drew Cs x 108 / 128 + Cd and never read the vertex alpha, so a frozen trail kept its full
## brightness through its fade (it hung in the air, then vanished) and entry 5 was not drawn at all.

const BG := Color(0.2, 0.2, 0.2)          # the background (GS values)
const CS := Color(0.5, 0.25, 0.125)       # the band's colour (texel 1 x vertex colour)
const TOLERANCE := 3.0 / 255.0       # the 8-bit sRGB read back (a step is ~0.0075 near 0.7)
const ALPHAS := [1.0, 0.25]               # the fade's alpha of the two bands (shown_alpha)
const ENTRIES := [0, 5]


func _init() -> void:
	_run.call_deferred()


## A trail band from x0 to x1 at height y .. y + 1 in the plane z: two points, rim A on top, centre B below, kind 0's palette
## variant `tex`, ALPHA entry `entry`, its colours CS with alpha 1, drawn at fade alpha `alpha`.
static func _band(parent: Node, tex: Texture2D, entry: int, alpha: float, x0: float, x1: float, y: float, z: float) -> WeaponTrail:
	var tr := WeaponTrail.new()
	tr.rim = PackedVector3Array([Vector3(x0, y + 1.0, z), Vector3(x1, y + 1.0, z)])
	tr.centre = PackedVector3Array([Vector3(x0, y, z), Vector3(x1, y, z)])
	tr.arc = PackedFloat32Array([0.0, 1.0])
	tr.colours = [CS, CS, CS, CS]
	tr.shown_alpha = alpha
	tr.alpha_reg = WeaponTrail.ALPHA_REGS[entry]
	tr.draw(parent, {}, {WeaponTrail.KIND_SPRITE[0][0]: [tex]})
	return tr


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
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BG.linear_to_srgb()   # Godot takes the background colour as sRGB
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	var bands: Array = []
	for i in ENTRIES.size():                 # entry 0 on the left, 5 on the right; alpha 1 above, 0.25 below
		for k in ALPHAS.size():
			bands.append(_band(vp, tex, ENTRIES[i], ALPHAS[k], -4.0 + 5.0 * i, -1.0 + 5.0 * i, 1.0 - 3.0 * k, -5.0))
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var im := vp.get_texture().get_image()
	var failed := 0
	for i in ENTRIES.size():
		var blend := WeaponTrail.blend_of(WeaponTrail.ALPHA_REGS[ENTRIES[i]])
		for k in ALPHAS.size():
			var a_s: float = ALPHAS[k]
			var s: Vector2 = blend[0]
			var d: Vector2 = blend[1]
			var want := Color(CS.r * (s.x + s.y * a_s) + BG.r * (d.x + d.y * a_s), CS.g * (s.x + s.y * a_s) + BG.g * (d.x + d.y * a_s),
					CS.b * (s.x + s.y * a_s) + BG.b * (d.x + d.y * a_s))
			var x := -2.5 + 5.0 * i
			var y := 1.5 - 3.0 * k
			var px := im.get_pixel(int((x + 5.0) * 10.0), int((5.0 - y) * 10.0)).srgb_to_linear()
			var ok := absf(px.r - want.r) <= TOLERANCE and absf(px.g - want.g) <= TOLERANCE and absf(px.b - want.b) <= TOLERANCE
			failed += int(not ok)
			print("%s entry %d (0x%x), alpha %.2f: (%.3f, %.3f, %.3f), want (%.3f, %.3f, %.3f)" % ["ok  " if ok else "FAIL",
					ENTRIES[i], WeaponTrail.ALPHA_REGS[ENTRIES[i]], a_s, px.r, px.g, px.b, want.r, want.g, want.b])
	var bg := im.get_pixel(50, 95).srgb_to_linear()
	var bg_ok := absf(bg.r - BG.r) <= TOLERANCE
	failed += int(not bg_ok)
	print("%s the background: %.3f" % ["ok  " if bg_ok else "FAIL", bg.r])
	for tr: WeaponTrail in bands:
		tr.free_mesh()
	print("OK" if failed == 0 else "FAILED: %d" % failed)
	quit(1 if failed else 0)
