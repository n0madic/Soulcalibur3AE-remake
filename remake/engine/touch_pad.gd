class_name TouchPad
extends RefCounted
## The on-screen controls of touch screens (the remake's own; game/touch_view.gd draws them and feeds them the fingers): a stick
## on the left half (it centres where the finger lands, eight directions past a dead zone), the four buttons on the right in the
## pad's diamond (Square A left, Triangle B top, Circle K right, Cross G bottom, as Pad.JOY_BUTTONS; a touch between two
## neighbours presses both), START above them (in a letterbox's bottom bar its middle), the select's variant and weapon steps
## (PREV, WEAPON) between the two, the macro buttons of the settings in the top corners and the pause button in the screen's
## top right one (`corner`: the window's, past the viewport in a letterbox's top bar, where it stays: drawn inside the bar
## where it has room, never moved under the life bars).  Their pad bits (`bits`) are P1's (Pad.touch); the pause button holds no bit, its
## press opens the pause menu (`press` returns PAUSE).
## Each finger works on its own.  The stick has one finger, the first down in its zone; it keeps its centre STICK_KEEP_MS after
## the finger lifts, so a direction tapped twice (the steps, the dashes) starts the second tap where the first one left.  A finger
## on the buttons slides from one to another.  In a menu (`four_way`) the stick gives the nearer axis only, and START is not
## laid out (`start`: the menus' A, B and K choose, and its place over the diamond would lie on their items).
## The layout scales with the safe area's shorter side, the size setting and a cap (TouchView: a physical size on a phone) and
## keeps inside the safe area; on screens wider than 4:3 the stick's rest, the buttons, the macros and the pause button lie on
## the sides, off the game's 4:3 frame (BoutHud.fit_rect) where the margin is wide enough.  Pure logic: the times come in as
## arguments, so the tests run it headless.

enum Kind { BUTTON, MACRO, START, SHOULDER, PAUSE }
enum Mode { FULL, PLAYBACK, PAUSE_ONLY }        # every control; START and the pause button; the pause button only
enum Hit { NONE, TAKEN, PAUSE }                 # what a finger down did: nothing, a control or the stick, the pause button

const UNIT_SHARE := 0.085                       # the layout unit as a share of the safe area's shorter side
const MIN_UNIT := 28.0
const UNIT_MM := 7.0                            # the unit's cap on a phone (`unit_cap`): the controls' physical size on a large screen
const DEAD_ZONE := 0.35                         # of the unit
const STICK_RADIUS := 1.3                       # units
const STICK_KEEP_MS := 250                      # the stick's centre after its finger lifts
const STICK_HINT := 2.6                         # units from the safe area's bottom left corner to the stick's rest
const BUTTON_RADIUS := 0.78
const BUTTON_SPREAD := 1.35                     # the diamond's buttons from its centre
const FACE_INSET := Vector2(2.5, 3.0)           # the diamond's centre from the safe area's bottom right corner
const HIT_SLACK := 1.25                         # a round control takes touches this far out (of its radius)
const PAIR_RATIO := 1.3                         # a touch this near to a neighbour of the nearest button (its distances' ratio) presses both
const RECT_SLACK := 0.2                         # units a rectangle takes touches around it
const EDGE := 0.3                               # units between the controls and the safe area's edges
const GAP := 0.3                                # units between neighbouring controls
const MACRO_RADIUS := 0.55
const PAUSE_RADIUS := 0.45
const START_SIZE := Vector2(1.9, 0.75)
const SHOULDER_SIZE := Vector2(1.5, 0.75)
const FACE := [Pad.A, Pad.B, Pad.K, Pad.G]      # round the diamond: left, top, right, bottom
const FACE_OFFSETS := [Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0), Vector2(0, 1)]
const FACE_LABELS := {Pad.A: "A", Pad.B: "B", Pad.K: "K", Pad.G: "G"}
## The macro sets of the settings (DeviceSettings.touch_macros): none, the throws, the throws and A+K, A+B+K.
const MACRO_SETS := [[], [Pad.A | Pad.G, Pad.B | Pad.G], [Pad.A | Pad.G, Pad.B | Pad.G, Pad.A | Pad.K, Pad.A | Pad.B | Pad.K]]
const DIRECTIONS := [Pad.RIGHT, Pad.RIGHT | Pad.DOWN, Pad.DOWN, Pad.DOWN | Pad.LEFT, Pad.LEFT, Pad.LEFT | Pad.UP, Pad.UP,
	Pad.UP | Pad.RIGHT]
const PLAYBACK_BITS := Pad.START                # the bits PLAYBACK leaves
## The HUD's top band on the game's 640 x 448 frame: the life bars, the names and the round marks (BoutHud).
const HUD_BAND := Rect2(8, 0, 624, 72)
## The credit overlay's lines on the frame (CreditPrompts: the attract line at y 334 .. 408, the continue at 400): START keeps off.
const CREDIT_BAND := Rect2(0, 326, 640, 106)


## A control on the screen: its kind, the pad bits it holds, its centre and radius (round ones) or rectangle.
class Control2:
	var kind := Kind.BUTTON
	var bits := 0
	var centre := Vector2.ZERO
	var radius := 0.0
	var rect := Rect2()
	var label := ""

	func round() -> bool:
		return rect.size == Vector2.ZERO


var bits := 0                                   # the pad bits of the fingers down now (masked by the mode)
var held := 0                                   # .. unmasked (the controls drawn pressed)
var mode := Mode.FULL
var macros := 1                                 # MACRO_SETS' index
var shoulders := false                          # the select's PREV / WEAPON shown
var four_way := false                           # the stick's nearer axis only (a menu's: a thumb pushed a little off is no diagonal)
var start := true                               # START laid out (not in a menu)
var controls: Array[Control2] = []
var stick_zone := Rect2()
var area := Rect2()                             # the safe area
var corner := Rect2()                           # the screen's safe area (the window's, past the viewport in a letterbox's bars)
var frame := Rect2()                            # the game's 4:3 frame (BoutHud.fit_rect)
var unit := MIN_UNIT
var face_centre := Vector2.ZERO
var stick_origin := Vector2.INF                 # the stick's centre while a finger holds it
var stick_at := Vector2.ZERO
var _fingers := {}                              # touch index -> {"stick": true} / {"bits": int, "kind": Kind} / {} (ignored)
var _kept_origin := Vector2.INF                 # the stick's last centre ..
var _kept_until := -1                           # .. until this time (ms)
var _size := Vector2.ZERO
var _safe := Rect2()
var _screen := Rect2()
var _scale := 1.0
var _max_unit := INF


## Places the controls for a screen of `size` with the safe area `safe` (Rect2() the whole screen), the size setting `scale`
## (1 the default), the unit's cap `max_unit` (pixels) and the window `screen` in the viewport's pixels (Rect2() the viewport;
## a letterbox's: the bars past its top and bottom, the pause button in the top one).
func layout(size: Vector2, safe := Rect2(), scale := 1.0, max_unit := INF, screen := Rect2()) -> void:
	_size = size
	_safe = safe
	_screen = screen
	_scale = scale
	_max_unit = max_unit
	_layout()


## The controls' mode: PAUSE_ONLY lets every finger go; FULL and PLAYBACK keep them (a button held through a cut scene into
## the round is still held), PLAYBACK only masks their bits and shows START and the pause button.
func set_mode(m: Mode) -> void:
	if m == mode:
		return
	var relayout := Mode.PAUSE_ONLY in [m, mode]
	mode = m
	if m == Mode.PAUSE_ONLY:
		reset()
	if relayout:
		_layout()
	else:
		_update()


func set_macros(i: int) -> void:
	macros = clampi(i, 0, MACRO_SETS.size() - 1)
	_layout()


func set_four_way(on: bool) -> void:
	if on != four_way:
		four_way = on
		_update()


func set_shoulders(on: bool) -> void:
	if on != shoulders:
		shoulders = on
		_layout()


func set_start(on: bool) -> void:
	if on != start:
		start = on
		_layout()


func _layout() -> void:
	var full := Rect2(Vector2.ZERO, _size)
	var whole := _screen if _screen.has_area() else full
	area = _safe.intersection(full) if _safe.has_area() else full
	corner = _safe.intersection(whole) if _safe.has_area() else whole
	unit = clampf(minf(area.size.x, area.size.y) * UNIT_SHARE * _scale, MIN_UNIT, maxf(MIN_UNIT, _max_unit * _scale))
	frame = BoutHud.fit_rect(_size)
	var u := unit
	controls.clear()
	var pause_c := _round(Kind.PAUSE, 0, Vector2(corner.end.x - (EDGE + PAUSE_RADIUS) * u,
			corner.position.y + (EDGE + PAUSE_RADIUS) * u), PAUSE_RADIUS * u)
	var barred := corner.position.y < area.position.y - 0.5   # a letterbox's top bar: the corner's, off the game's picture
	if barred:                              # drawn inside the bar where it has room, else at the screen's top edge
		pause_c.centre.y = clampf(area.position.y - pause_c.radius, corner.position.y + pause_c.radius, pause_c.centre.y)
	stick_zone = Rect2()
	if mode != Mode.PAUSE_ONLY:             # PLAYBACK has the same controls (its fingers stay), `shown` and `bits` leave START
		face_centre = area.end - FACE_INSET * u
		var top := face_centre.y - (BUTTON_SPREAD + BUTTON_RADIUS * HIT_SLACK + RECT_SLACK + GAP) * u   # over the diamond's reach
		var right := area.end.x - EDGE * u
		for i in FACE.size():
			var b := _round(Kind.BUTTON, FACE[i], face_centre + (FACE_OFFSETS[i] as Vector2) * BUTTON_SPREAD * u,
					BUTTON_RADIUS * u)
			b.label = FACE_LABELS[FACE[i]]
		if shoulders:                         # the select's L / R: PREV and WEAPON side by side over the diamond
			var sh := SHOULDER_SIZE * u
			var half := (GAP * 0.5 + RECT_SLACK) * u
			for i in 2:
				var x := face_centre.x - half - sh.x if i == 0 else face_centre.x + half
				_rect(Kind.SHOULDER, Pad.PREV if i == 0 else Pad.WEAPON, Rect2(Vector2(x, top - sh.y), sh), "L" if i == 0 else "R")
			top -= sh.y + (GAP + 2.0 * RECT_SLACK) * u
		var r := MACRO_RADIUS * u
		var step := (2.0 * MACRO_RADIUS * HIT_SLACK + GAP) * u   # the macros' touch areas a GAP apart
		var macro_set: Array = MACRO_SETS[macros]
		var left_x := area.position.x + (EDGE * u + r)
		var right_x := pause_c.centre.x - (PAUSE_RADIUS * HIT_SLACK + GAP + MACRO_RADIUS * HIT_SLACK) * u
		var rows: Array[Array] = [[], []]     # the top left's macros, the top right's
		for i in macro_set.size():            # alternating: the first one in the top left corner, the next in the top right
			var at := Vector2(left_x, area.position.y + (EDGE * u + r))
			if i % 2 == 0:
				left_x += step
			else:
				at.x = right_x
				right_x -= step
			var m := _round(Kind.MACRO, macro_set[i], at, r)
			m.label = macro_label(macro_set[i])
			rows[i % 2].append(m)
		if not barred and _hits_hud([pause_c]):   # the pause button under the life bars: every top control with it on one line
			_off_hud([pause_c] + rows[0] + rows[1])
		else:                                 # else it keeps its corner (its place the same on every screen), the macros on one line
			_off_hud(rows[0] + rows[1])
		var left_y: float = rows[0][0].centre.y if rows[0].size() else area.position.y + EDGE * u + r
		var top_row := left_y + r + (EDGE + GAP) * u - area.position.y
		stick_zone = Rect2(area.position + Vector2(0, top_row), Vector2(area.size.x * 0.5, area.size.y - top_row))
		if start:
			_rect(Kind.START, Pad.START, _start_rect(top, right), "START")
	elif not barred:
		_off_hud([pause_c])
	_rebind()


## One of the round controls `row` would reach the HUD's top band (HUD_BAND): a screen whose sides leave it no room beside the
## frame's life bars.
func _hits_hud(row: Array) -> bool:
	var hud := hud_band()
	for c: Control2 in row:
		if reach(c).intersects(hud):
			return true
	return false


## The top corners' round controls `row` under the HUD's top band when one of them would reach it, all on one line (the
## larger of the macros' and the pause button's reach under it, so that the pause button's place is the same with or without
## macros).
func _off_hud(row: Array) -> void:
	if not _hits_hud(row):
		return
	var y := hud_band().end.y + (GAP + maxf(MACRO_RADIUS, PAUSE_RADIUS) * HIT_SLACK) * unit
	for c: Control2 in row:
		c.centre.y = y


## START's place (placed last): in a letterbox's bottom bar that holds its drawing, the screen's bottom middle (off the game's
## picture, its bottom EDGE over the screen's edge where the bar has room); else the first of: over the diamond (and the
## select's L / R: `top` their top, `right` the right edge); at the bottom left of the diamond; over the credit lines; each
## tried in place, then a quarter of its width at a time further left.  The first whose touch area keeps off the credit lines
## (CREDIT_BAND), the stick's half and the other controls, inside the safe area.
func _start_rect(top: float, right: float) -> Rect2:
	var u := unit
	var st := START_SIZE * u
	if corner.end.y - area.end.y >= st.y:
		var y := minf(maxf(corner.end.y - EDGE * u - st.y, area.end.y), corner.end.y - st.y)
		return Rect2(Vector2(corner.get_center().x - st.x * 0.5, y), st)
	var over := Rect2(Vector2(minf(right, face_centre.x + st.x * 0.5) - st.x, top - st.y), st)
	var x := face_centre.x - (BUTTON_SPREAD + BUTTON_RADIUS * HIT_SLACK + GAP + RECT_SLACK) * u - st.x
	var band := frame_rect(CREDIT_BAND)
	var tries := [over, Rect2(Vector2(x, area.end.y - EDGE * u - st.y), st),
		Rect2(Vector2(over.position.x, band.position.y - (RECT_SLACK + GAP) * u - st.y), st)]
	for base: Rect2 in tries:
		var r := base
		while r.position.x - RECT_SLACK * u >= area.get_center().x:
			if _start_clear(r.grow(RECT_SLACK * u), band):
				return r
			r.position.x -= st.x * 0.25
	return over


## START's touch area `reach` keeps off the credit lines `band` and every other control's, inside the safe area.
func _start_clear(reach: Rect2, band: Rect2) -> bool:
	if reach.intersects(band) or not area.encloses(reach):
		return false
	for c in controls:
		if reach.intersects(reach_of(c, GAP * unit)):
			return false
	return true


## Control `c`'s touch area grown by `gap`.
func reach_of(c: Control2, gap: float) -> Rect2:
	return reach(c).grow(gap)


## The unit's cap for a screen of `dpi` dots an inch (UNIT_MM), INF for an unknown one.
static func unit_cap(dpi: int) -> float:
	return UNIT_MM * dpi / 25.4 if dpi > 0 else INF


## A macro's text: its buttons joined by "+".
static func macro_label(b: int) -> String:
	var names := PackedStringArray()
	for f in [Pad.A, Pad.B, Pad.K, Pad.G]:
		if b & f:
			names.append(FACE_LABELS[f])
	return "+".join(names)


func _round(kind: Kind, b: int, centre: Vector2, radius: float) -> Control2:
	var c := Control2.new()
	c.kind = kind
	c.bits = b
	c.centre = centre
	c.radius = radius
	controls.append(c)
	return c


func _rect(kind: Kind, b: int, rect: Rect2, label: String) -> Control2:
	var c := Control2.new()
	c.kind = kind
	c.bits = b
	c.rect = rect
	c.label = label
	controls.append(c)
	return c


## The fingers after a layout: a finger on a control no longer shown lets go, the stick's lets go without a stick zone.
func _rebind() -> void:
	for index in _fingers.keys():
		var f: Dictionary = _fingers[index]
		if f.has("stick"):
			if not stick_zone.has_area():
				_fingers.erase(index)
				stick_origin = Vector2.INF
		elif f.has("kind") and not controls.any(func(c: Control2) -> bool: return c.kind == f.kind):
			_fingers.erase(index)
	_update()


## The control at `at` (null none): the pause button, a rectangle, a macro, else the diamond's nearest button.
func control_at(at: Vector2) -> Control2:
	for c in controls:
		if c.kind == Kind.PAUSE and at.distance_to(c.centre) < c.radius * HIT_SLACK:
			return c
	for c in controls:
		if not c.round() and c.rect.grow(RECT_SLACK * unit).has_point(at):
			return c
	for c in controls:
		if c.kind == Kind.MACRO and at.distance_to(c.centre) < c.radius * HIT_SLACK:
			return c
	var best: Control2 = null
	for c in controls:
		if c.kind == Kind.BUTTON and at.distance_to(c.centre) < c.radius * HIT_SLACK \
				and (best == null or at.distance_to(c.centre) < at.distance_to(best.centre)):
			best = c
	return best


## The control drawn at `at` (null none): `at` inside its circle or rectangle, not only in its touch area's slack (HIT_SLACK,
## RECT_SLACK).  A menu's item under a control's slack is the menu's (TouchView).
func drawn_at(at: Vector2) -> Control2:
	for c in controls:
		if c.rect.has_point(at) if not c.round() else at.distance_to(c.centre) < c.radius:
			return c
	return null


## The diamond's bits at `at` (0 off it): its nearest button, with the neighbour next to it when the touch lies between the two.
func face_bits(at: Vector2) -> int:
	var buttons := controls.filter(func(c: Control2) -> bool: return c.kind == Kind.BUTTON)
	if buttons.is_empty():
		return 0
	var d := []
	for c in buttons:
		d.append(at.distance_to(c.centre))
	var i := 0
	for k in d.size():
		if d[k] < d[i]:
			i = k
	if d[i] >= buttons[i].radius * HIT_SLACK:
		return 0
	var b: int = buttons[i].bits
	for j in [posmod(i - 1, 4), posmod(i + 1, 4)]:
		if d[j] < d[i] * PAIR_RATIO:
			b |= buttons[j].bits
	return b


## A finger `index` down at `at` (time `now_ms`): a control, the stick zone (the stick's first finger; another one there, a
## resting palm, is taken and does nothing), or nothing.
func press(index: int, at: Vector2, now_ms: int) -> Hit:
	if _fingers.has(index):
		release(index, now_ms)                  # a lost lift: the finger starts anew
	var c := control_at(at)
	if c != null and c.kind == Kind.PAUSE:
		return Hit.PAUSE
	if c != null and c.kind == Kind.BUTTON:
		_fingers[index] = {"bits": face_bits(at), "kind": Kind.BUTTON}
	elif c != null:
		_fingers[index] = {"bits": c.bits, "kind": c.kind}
	elif stick_zone.has_point(at):
		if stick_origin != Vector2.INF:
			_fingers[index] = {}
		else:
			_fingers[index] = {"stick": true}
			var kept := now_ms <= _kept_until and at.distance_to(_kept_origin) <= STICK_RADIUS * unit
			stick_origin = _kept_origin if kept else at
			stick_at = at
	else:
		return Hit.NONE
	_update()
	return Hit.TAKEN


## Finger `index` is one of the controls' (pressed on them and not yet lifted).
func holds(index: int) -> bool:
	return _fingers.has(index)


## Finger `index` moved to `at`: the stick follows it, a finger on the diamond slides between its buttons.
func move(index: int, at: Vector2) -> void:
	if not _fingers.has(index):
		return
	var f: Dictionary = _fingers[index]
	if f.has("stick"):
		stick_at = at
	elif f.get("kind", -1) == Kind.BUTTON:
		var b := face_bits(at)
		if b:
			f.bits = b
	_update()


## Finger `index` lifted at `now_ms`.
func release(index: int, now_ms: int) -> void:
	if not _fingers.has(index):
		return
	var f: Dictionary = _fingers[index]
	_fingers.erase(index)
	if f.has("stick"):
		_kept_origin = stick_origin
		_kept_until = now_ms + STICK_KEEP_MS
		stick_origin = Vector2.INF
	_update()


## Every finger lifted (the controls hidden, the app left): nothing held, the stick's centre forgotten.
func reset() -> void:
	_fingers.clear()
	stick_origin = Vector2.INF
	_kept_until = -1
	bits = 0
	held = 0


## The stick's direction bits for an offset from its centre: one of eight, of four with `four_way`.
func stick_bits(offset: Vector2) -> int:
	if offset.length() < DEAD_ZONE * unit:
		return 0
	if four_way:
		return DIRECTIONS[posmod(roundi(offset.angle() / (TAU / 4.0)) * 2, 8)]
	return DIRECTIONS[posmod(roundi(offset.angle() / (TAU / 8.0)), 8)]


func _update() -> void:
	var b := 0
	for index in _fingers:
		var f: Dictionary = _fingers[index]
		if f.has("stick"):
			b |= stick_bits(stick_at - stick_origin)
		else:
			b |= int(f.get("bits", 0))
	held = b
	bits = b & PLAYBACK_BITS if mode == Mode.PLAYBACK else b if mode == Mode.FULL else 0


## The controls drawn in the mode: all of them, in PLAYBACK START and the pause button.
func shown() -> Array[Control2]:
	var out: Array[Control2] = []
	for c in controls:
		if mode == Mode.FULL or c.kind in [Kind.START, Kind.PAUSE]:
			out.append(c)
	return out


## The controls of `kind`.
func of_kind(kind: Kind) -> Array[Control2]:
	var out: Array[Control2] = []
	for c in controls:
		if c.kind == kind:
			out.append(c)
	return out


## A control's touch area: its rectangle grown by RECT_SLACK, a round one's square of radius x HIT_SLACK.
func reach(c: Control2) -> Rect2:
	if not c.round():
		return c.rect.grow(RECT_SLACK * unit)
	var r := c.radius * HIT_SLACK
	return Rect2(c.centre - Vector2(r, r), Vector2(r, r) * 2.0)


## The stick's rest (its hint when no finger holds it).
func stick_rest() -> Vector2:
	return Vector2(stick_zone.position.x + STICK_HINT * unit, stick_zone.end.y - STICK_HINT * unit)


## The HUD's top band (HUD_BAND) on the screen.
func hud_band() -> Rect2:
	return frame_rect(HUD_BAND)


## A rectangle of the game's 640 x 448 frame on the screen.
func frame_rect(r: Rect2) -> Rect2:
	var s := frame.size / BoutHud.SCREEN
	return Rect2(frame.position + r.position * s, r.size * s)
