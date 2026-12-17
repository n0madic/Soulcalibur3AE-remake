class_name DeviceSettings
extends RefCounted
## The remake's own settings of the device it runs on, not the operator's (OperatorSettings): the touch controls (TouchView,
## TouchPad) and their macros, size and vibration, and the picture's frame and 3D scale (ScreenFit).  Kept in user://device.cfg;
## the pause menu's DEVICE OPTIONS (SettingsMenu on DEVICE_LAYOUT) changes them on a touch screen (elsewhere they are not used).  ITEMS has OperatorSettings.ITEMS' form: [property, its values] ([] a flag).
## The statics say what the device has: a touch screen (`touch_screen`; --touch gives a desktop one, the mouse's touches) and a
## keyboard whose keys' names the prompts may name (`keyboard`: the desktops; "PRESS F2 FOR GAME OPTIONS", "ESC: BACK").

const PATH := "user://device.cfg"
const SECTION := "device"

enum { TOUCH_AUTO, TOUCH_ON, TOUCH_OFF }
enum { FRAME_WIDE, FRAME_4_3 }

const TOUCH_MODES := ["AUTO", "ON", "OFF"]
const MACRO_SETS := ["NONE", "THROWS", "ALL"]    # TouchPad.MACRO_SETS
const SIZES := [70, 80, 90, 100, 110, 120, 130]  # % of TouchPad's unit
const FRAMES := ["WIDE", "4:3"]
const SCALES_3D := [50, 60, 70, 80, 90, 100]     # % of the viewport's width and height (50: a quarter of its pixels)
const ITEMS := [["touch_controls", [TOUCH_AUTO, TOUCH_ON, TOUCH_OFF]], ["touch_macros", [0, 1, 2]], ["touch_size", SIZES],
	["vibration", []], ["frame", [FRAME_WIDE, FRAME_4_3]], ["scale_3d", SCALES_3D]]

static var touch_screen := DisplayServer.is_touchscreen_available()
static var keyboard := OS.has_feature("pc")

## The touch controls: AUTO on a touch screen, hidden while a joypad plays P1 (until the next touch); ON always, a joypad then
## playing P2 (Pad.displaced: versus on one phone); OFF hidden (the pause button stays).
var touch_controls := TOUCH_AUTO
var touch_macros := 1                      # TouchPad.MACRO_SETS' index: the throws
var touch_size := 100                      # %
var vibration := true                      # a short buzz on a button's press (Input.vibrate_handheld)
## The picture: WIDE the 3D on beside the game's 4:3 frame where the screen is wider (as on a desktop), 4:3 those sides black.
var frame := FRAME_WIDE
var scale_3d := 100                        # % of the viewport's width and height the 3D is drawn at (the 2D at the screen's own)


func save_to(path := PATH) -> Error:
	var c := ConfigFile.new()
	for it in ITEMS:
		c.set_value(SECTION, it[0], get(it[0]))
	return c.save(path)


## The settings from `path`: each listed value that is in its item's list (a flag: a bool); the others keep their defaults.
## Returns the file's error (ERR_FILE_NOT_FOUND without one: every default kept).
func load_from(path := PATH) -> Error:
	var c := ConfigFile.new()
	var err := c.load(path)
	if err != OK:
		return err
	for it in ITEMS:
		if not c.has_section_key(SECTION, it[0]):
			continue
		var v: Variant = c.get_value(SECTION, it[0])
		var values: Array = it[1]
		if values.is_empty():
			if v is bool:
				set(it[0], v)
		elif (v is int) and v in values:
			set(it[0], v)
	return OK
