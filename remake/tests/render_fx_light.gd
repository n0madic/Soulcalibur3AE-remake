extends SceneTree
## FxDraw's ALPHA 0x49 (Cd As + Cd, command 6027's tear) drawn (run with a display, not headless; exits 1 on a failure):
##   /Applications/Godot.app/Contents/MacOS/Godot --path remake --script res://tests/render_fx_light.gd
## Godot has no such blend mode: the shader gives the premultiplied blend an alpha below 0 (`FxDraw.LIGHT_CODE`), so the frame behind a disc
## comes out 1 + As times itself, whatever the disc's colour.

const BACK := Color(0.4, 0.2, 0.1)
const HALF_TAN := 0.35
const TICKS := 3

var failed := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var vp := SubViewport.new()
	vp.size = Vector2i(64, 48)
	vp.use_hdr_2d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.fov = rad_to_deg(2.0 * atan(HALF_TAN))
	cam.near = 0.01
	vp.add_child(cam)
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = BACK
	vp.add_child(we)
	var plain := Color.BLACK
	for a: float in [0.0, 0.25, 0.5, 1.0]:
		var host := Node3D.new()
		vp.add_child(host)
		var d := FxDraw.new()
		d.begin(cam.global_transform, HALF_TAN)
		d.disc(FxDraw.LIGHT, Vector3(0, 0, -2), 1.0, Color(0.0, 0.5, 1.0, a), Color(0.0, 0.5, 1.0, a))
		d.flush(host, {}, {})
		for i in TICKS:
			await process_frame
		var got := vp.get_texture().get_image().get_pixel(26, 20)
		host.queue_free()
		await process_frame
		if a == 0.0:
			plain = got
			continue
		for k in 3:
			if plain[k] <= 0.0 or absf(got[k] / plain[k] - (1.0 + a)) > 0.02:
				failed += 1
				print("FAIL: alpha %.2f gives %s on %s" % [a, got, plain])
				break
	print("OK" if failed == 0 else "FAILED (%d)" % failed)
	quit(1 if failed else 0)
