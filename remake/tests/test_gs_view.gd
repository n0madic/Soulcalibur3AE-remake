extends SceneTree
## The port's cameras on the GS's pixel grid (BoutCamera.set_gs_fov, docs/05 3.1 "The projection"): the GS draws and samples the
## pixel (i, j) at the integer point (i, j) of the projection and shows it over [i, i + 1), Godot samples a pixel at its centre,
## so the frustum is moved by half a game pixel right and down; the game's own screen tests (BoutCamera.gs_screen) and the 2D
## layers' centre (screen_centre) stay on the projection without the shift.
##
##   godot --headless --path remake --script res://tests/test_gs_view.gd
##
## Regression: the port's frame lay half a game pixel up and left of the GS's (0778's glow mask: every edge pixel of the alpha
## write's blobs off by 0.5 .. 0.75 of a pixel).

const SIZE := Vector2i(640, 448)
const EPS := 1e-3

var failures := 0


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _initialize() -> void:
	_run.call_deferred()                    # the root is in the tree from the first frame on (unproject_position)


func _run() -> void:
	var vp := SubViewport.new()
	vp.size = SIZE
	root.add_child(vp)
	var cam := Camera3D.new()
	vp.add_child(cam)
	cam.near = 0.05
	cam.far = 500.0
	var fov := BoutCamera.fov_of(BoutCamera.PROJECTION)
	var fy := BoutCamera.SCREEN_HALF / tan(deg_to_rad(fov) * 0.5)
	var view := Vector2(SIZE)
	# square pixels (x focal = y focal) on a 640 x 448 frame: the port's pixels are the game's
	BoutCamera.set_gs_fov(cam, fov, 1.0)
	check(cam.projection == Camera3D.PROJECTION_FRUSTUM and is_equal_approx(cam.fov, fov), "a frustum, the field kept for its readers")
	for p in [Vector3(0, 0, -3), Vector3(0.7, -0.4, -2.5), Vector3(-1.3, 0.9, -6.0)]:
		var game := Vector2(320.0 + fy * p.x / -p.z, 224.0 - fy * p.y / -p.z)   # 2048 - XYOFFSET + the focal's projection
		var shown := cam.unproject_position(p)
		check(shown.distance_to(game + BoutCamera.GS_PIXEL_SHIFT) < EPS,
				"the point %s lies on the port's frame half a pixel right and down of the projection: %s against %s" % [p, shown, game])
		check(BoutCamera.gs_screen(cam, p, view).distance_to(game) < EPS, "gs_screen gives the game's screen point of %s" % p)
	var c := cam.unproject_position(BoutCamera.screen_centre(cam, 7.0))
	check(c.distance_to(view * 0.5) < EPS, "the 2D layers' centre lies on the frame's middle (%s)" % c)
	# the render context's pair: half an x pixel of the x focal fy x 1.1 / 1.0266667
	BoutCamera.set_gs_fov(cam, fov)
	var fx := fy * GsDepth.CONTEXT_ASPECT.x / GsDepth.CONTEXT_ASPECT.y
	check(is_equal_approx(cam.frustum_offset.x, -0.5 * cam.near / fx) and is_equal_approx(cam.frustum_offset.y, 0.5 * cam.near / fy),
			"the shift: half a game pixel of each focal at the near plane (%s)" % cam.frustum_offset)
	check(is_equal_approx(cam.size, 2.0 * cam.near * BoutCamera.SCREEN_HALF / fy), "the frustum's height: the 448 lines at the near plane")
	# a camera without the shift: the game's screen point is its place on the frame
	var plain := Camera3D.new()
	vp.add_child(plain)
	plain.fov = fov
	var q := Vector3(0.2, 0.3, -4.0)
	check(BoutCamera.gs_screen(plain, q, view).distance_to(plain.unproject_position(q)) < EPS, "no shift to take off a perspective camera")
	check(BoutCamera.screen_centre(plain, 2.0) == Vector3(0, 0, -2), "its centre: the view axis")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)
