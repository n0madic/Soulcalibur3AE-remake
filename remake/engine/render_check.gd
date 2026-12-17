class_name RenderCheck
## Whether the device draws the port's picture.  The port needs Godot's Forward+ renderer on a rendering device: its shaders
## write the GS's frame-buffer values into the RGBA16F colour buffer, and compute effects on that buffer decode it (GammaFrame),
## glow (StageGlow) and distort it (StageHaze).  Without them the picture is wrong but nothing fails: each effect without a device
## or whose shader did not build reports it here (`fail`), and the arcade puts the reason on the screen instead of the game
## (Arcade._check_render).  A headless run (the tests) has no device and no picture: nothing to report.

const NEEDED := "forward_plus"

static var _failures := PackedStringArray()
static var _lock := Mutex.new()            # the effects build on the render thread, which may be apart


## An effect's failure `what` (each reason once; none in a headless run).
static func fail(what: String) -> void:
	if headless():
		return
	_lock.lock()
	if not _failures.has(what):
		_failures.append(what)
		push_error("RenderCheck: " + what)
	_lock.unlock()


static func failures() -> PackedStringArray:
	_lock.lock()
	var out := _failures.duplicate()
	_lock.unlock()
	return out


static func headless() -> bool:
	return DisplayServer.get_name() == "headless"


## Why the picture cannot be right on this device, "" when it can (and in a headless run): the renderer in use and the effects'
## failures.
static func problem() -> String:
	return "" if headless() else problem_of(RenderingServer.get_current_rendering_method(), failures())


static func problem_of(method: String, failed: PackedStringArray) -> String:
	var why := PackedStringArray()
	if method != NEEDED:
		why.append("the renderer is %s, not Forward+" % method)
	why.append_array(failed)
	return "; ".join(why)


## The screen's text for `problem`.
static func message(problem_text: String) -> String:
	return "THIS DEVICE CANNOT DRAW THE GAME\n\n%s.\n\nThe game needs Godot's Forward+ renderer (Vulkan or Metal) with compute shaders." % problem_text
