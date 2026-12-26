class_name HitSparks
extends RefCounted
## The hit sparks (docs/formats/motion-commands.md 5 "Hit effects"; B03 addresses, A10 in brackets; [C code] unless marked):
## the dispatcher FUN_001dc878 [0x1dc898], which the defender's 2ND task (HitReact.on_sparks) calls, visits the defender's 19
## contact codes (+0x3bc4 + c) in an order picked by the attack record's +0x34 bit 3 and the screen order (FUN_001a6560: the
## camera's left / right of the fighters, FUN_0022c5b0, unless the heaviest sub-camera is of type 2 / 3), and runs per code:
## * 1 / 9 (FUN_00212490): at most n calls a dispatch (n by the frame load FUN_00213ba0: 4, the load being always
##   0); in a combo (+0x237e, +0x3a58 >= 2) only the first.  Weak (+0x3a68 < 2 and +0x3d6c == 0): spark kind 0 and
##   light 0x5284a0; strong: the shock wave, kind 1 / 9 by HIT COLOR (DAT_0055b766: NORMAL / MILD), light 0x5284b0 / c0 and
##   sound 0x30 -- these on the first call only; the wave (FUN_002ab300) moves the point 1/4 along the direction turned to
##   face the opponent, in place, so the sparks, the light and the burst start there [quirk, EffectObjects.wave_frame]; then
##   a class-0xd burst of 2 particles (in a combo 1 while +0x3a58 < 4, none from 4), colour 0xd (weak) / 0xc (strong).  The
##   defender's fighter id 0x31: its own spark mesh on a bone and sound 0xf2 (first call).
## * 2 (FUN_00212c48): reversed direction, kind 3, light 0x528460.  4 (FUN_00212d68): reversed, class 6 x 1 and 7 x 16,
##   light 0x528470.  3 (FUN_00212ed0): reversed, the spark mesh (FUN_002a5740, which scales the direction by -0.0005 in
##   place, so the bursts get that [quirk]), class 0x34 x 1 and 0x35 x 16, light 0x528480.  5
##   (FUN_00213068): kind 3, light 0x528490.
## * 6 / 7 (FUN_00212978, v = the attacker's +0x2594): v 0 nothing; colour 9 (reversed, light 0x5284d0) when v - 0x31 > 0x25
##   unsigned, else 10 (light 0x5284e0); scale 0.7222, sound 0x1c; v in SPECIAL: colour 11, light 0x5284f0, scale 0.9, sound
##   0x1d and the defender's side's dim flash (FUN_00204500 (12, 20, 100, 0.7, 1.0)); class 0x26 x 2 and 0x25 x 3 (that colour
##   and scale), light kind 1, class 0xb x 3 and 5 x 16.
## * In game mode 0x1b the first effect of codes 1 / 9 / 6 / 7 also runs FUN_002fc550: the contact point into 0x482200
##   [0x482800] for a fighter that is not the human.
## Every effect starts from FUN_00211d30 [0x212218]: the point = the mean of the defender's shapes of layer c (FUN_001b9620 on
## +0x3df0), the direction = the movement of the attacker's shapes of the layer its contact bits name (0x100000 .. 0x4000000
## -> 0x14 .. 0x1a, 0x20000 -> 0x11, 0x40000 -> 0x12; none: the defender's own), normalised (FUN_00213d98: random (2r - 1)
## per axis when shorter than 1e-7); codes 1 / 9 also stop the attacker's weapon trail of the hit layer (FUN_00215e28,
## `on_trail_hit`).  The sparks (FUN_00208e10's kinds and the bursts FUN_0020c140) are FighterSprites groups of the shared
## effect group 2 (`sprites`); the lights, the wave, the mesh, the dim flash and the sounds are `requests` for their consumers
## (the viewer: EffectLights, EffectObjects).  While the K.O. replay records (DAT_00419748 == 1) each function writes
## FUN_00219048's record {kind, side, contact, value} (`on_replay`, KoReplay.event); the playback FUN_00219088 runs the same
## function again (`replay`): kind 0 codes 1 / 9 with the call's index, 1 code 2, 2 codes 6 / 7 with the word, 4 code 4,
## 5 code 3, 6 code 5, 7 FUN_00212320 (`flash`: the battle rules 0x15 / 0x53's sparks, which the arcade never sets), 3 nothing.

const CONTACTS := 0x3bc4                   # fighter + c: the 19 contact codes (0 none)
const CONTACT_COUNT := 19
const RECORD := 0x3b50                     # the attack record that hit (+0x34 bit 3: ORDER_FLAG)
const ORDER_FLAG := 8
const F_COMBO := 0x237e
const F_COMBO_COUNT := 0x3a58
const F_HIT_CLASS := 0x3a68
const F_STRONG := 0x3d6c
const F_FIGHTER_ID := 0x2320
const F_WEAPON_KIND := 0x2594              # the attacker's word of codes 6 / 7
const MESH_FIGHTER := 0x31
## FUN_001dc878's visiting orders (B03 0x429ae0 / 0x429af8 / 0x429b10 / 0x429b28 [A10 + 0x600]).
const ORDER_A := [20, 3, 6, 14, 12, 7, 15, 13, 2, 8, 10, 4, 9, 11, 5, 0, 16, 17, 18]
const ORDER_B := [20, 3, 7, 15, 13, 6, 14, 12, 2, 9, 11, 5, 8, 10, 4, 0, 16, 17, 18]
const ORDER_C := [20, 0, 2, 3, 8, 10, 4, 9, 11, 5, 12, 14, 6, 13, 15, 7, 16, 17, 18]
const ORDER_D := [20, 0, 2, 3, 9, 11, 5, 8, 10, 4, 13, 15, 7, 12, 14, 6, 16, 17, 18]
## FUN_00213ba0's load thresholds (>= 1: 1 call, >= 0.9: 2, >= 0.8: 3, else 4); the load itself (FUN_00148818 x 16.67, five
## words the game only clears) is always 0: FRAME_LOAD [C code; C state].
const LOAD_STEPS := [1.0, 0.9, 0.79999995]
const FRAME_LOAD := 0.0
## FUN_00211d30: the contact bits -> the attacker's layer (direction) and trail slot (codes 1 / 9).
const LAYER_BITS := [[0x100000, 0x14], [0x200000, 0x15], [0x400000, 0x16], [0x800000, 0x17], [0x1000000, 0x18],
	[0x2000000, 0x19], [0x4000000, 0x1a], [0x20000, 0x11], [0x40000, 0x12]]
const TRAIL_BITS := [[0x300000, 0], [0xc00000, 1], [0x20000, 0x14], [0x40000, 0x17]]
const DIR_MIN := 9.9999994e-08
## The light colours (HSV with the hue in sixths, saturation, value, alpha; FUN_00213bd0 and the functions' first calls).
const LIGHT_WEAK := Vector4(0.65, 1.0, 1.0, 1.0)            # 0x5284a0
const LIGHT_STRONG := Vector4(0.015, 1.0, 1.0, 1.0)         # 0x5284b0
const LIGHT_MILD := Vector4(4.2999997, 1.0, 1.0, 1.0)       # 0x5284c0
const LIGHT_2 := Vector4(3.8, 0.75, 0.765, 1.0)             # 0x528460
const LIGHT_4 := Vector4(0.0, 0.0, 1.0, 1.0)                # 0x528470
const LIGHT_3 := Vector4(4.7999997, 0.75, 0.765, 1.0)       # 0x528480
const LIGHT_5 := Vector4(3.0, 1.0, 1.0, 1.0)                # 0x528490
const LIGHT_6_9 := Vector4(2.5, 1.0, 1.0, 1.0)              # 0x5284d0
const LIGHT_6_10 := Vector4(3.0, 1.0, 1.0, 1.0)             # 0x5284e0
const LIGHT_6_11 := Vector4(0.0, 1.0, 1.0, 1.0)             # 0x5284f0
const LIGHT_LIFE := 16
## FUN_00208e10 (table 0x4ce8e0): kind -> [[class, count], ...] (time 1, scale 1, the class's colour, no flags).
const KINDS := {0: [[2, 1]], 1: [[0x15, 1]], 2: [[0xb, 3], [5, 12]], 3: [[0xb, 3], [5, 12]], 9: [[0x16, 1]]}
const SOUND_STRONG := 0x30
const SOUND_MESH := 0xf2
const SOUND_6 := 0x1c
const SOUND_6_SPECIAL := 0x1d
const SCALE_6 := 0.722199976               # 0x3f38e219
const SCALE_6_SPECIAL := 0.9               # 0x3f666666
const SPECIAL := [0x1d, 0x22, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f, 0x30, 0x41, 0x46]
const DIM_FLASH := [12.0, 20.0, 100.0, 0.7, 1.0]   # FUN_00204500 (down, hold, back, low, high)
const MODE_LEGEND := 0x1b
const G_LEGEND_POINT := 0x482800           # B03 0x482200: FUN_002fc550's contact point
## FUN_00219048's record kinds (the K.O. replay) per code function.
const REPLAY_STRIKE := 0
const REPLAY_2 := 1
const REPLAY_6 := 2
const REPLAY_4 := 4
const REPLAY_3 := 5
const REPLAY_5 := 6
const REPLAY_FLASH := 7

var vm: MotionVM
var m: EeMem
var sprites: FighterSprites                # the shared effect group 2 (FUN_0020c140's fighter 0)
var requests: Array = []                   # this frame's {kind, ...} for the lights, wave, mesh, dim, sounds and replay
var on_trail_hit := Callable()             # (fighter, slot): FUN_00215e28 on the attacker's trail (FighterFx.trail_hit)
var on_replay := Callable()                # (record): FUN_00219048's record of the K.O. replay's stream (KoReplay.event)
var eye := Callable()                      # () -> Vector3: the camera's eye (FUN_0022c5b0), else the views root's
var camera_type := Callable()              # () -> int: the heaviest sub-camera's type (FUN_00136290(0x394040)), else 0
var frame_load := FRAME_LOAD


func _init(machine: MotionVM, seed_value := 0) -> void:
	vm = machine
	m = machine.m
	sprites = FighterSprites.new(seed_value)
	if seed_value == 0:
		sprites.share(machine.rng)                 # the game's one state (a test's seed keeps a generator of its own)


## FUN_001dc878 [0x1dc898]: the effects of the defender `f`'s contact codes this frame.
func dispatch(f: int) -> void:
	var n := calls(frame_load)
	var strikes := 0
	var legend := false
	for c: int in order(f):
		var code := m.u8(f + CONTACTS + c)
		var hooked := false
		match code:
			1, 9:
				if strikes < n:
					_strike(f, c, strikes)
					strikes += 1
					hooked = true
			2:
				_simple(f, c, true, 3, [], LIGHT_2, REPLAY_2)
			3:
				_simple(f, c, true, -1, [[0x34, 1], [0x35, 16]], LIGHT_3, REPLAY_3, true)
			4:
				_simple(f, c, true, -1, [[6, 1], [7, 16]], LIGHT_4, REPLAY_4)
			5:
				_simple(f, c, false, 3, [], LIGHT_5, REPLAY_5)
			6, 7:
				_guard(f, c, m.u16(m.u32(f + MotionVM.F_OPP) + F_WEAPON_KIND))
				hooked = true
		if hooked and vm.gs16(HitReact.G_MODE_ID) == MODE_LEGEND and not legend:
			legend = true
			if f != vm.gs32(MotionVM.G_HUMAN):             # FUN_002fc550
				var at := MotionVM.g(G_LEGEND_POINT)
				if m.has(at, 12):
					var p: Vector3 = shape_means(m, f + HitShapes.OWNER, c)[0]
					for k in 3:
						m.wf(at + 4 * k, p[k])


## FUN_00213ba0's call limit of codes 1 / 9 for a frame load.
static func calls(load: float) -> int:
	for k in LOAD_STEPS.size():
		if load >= float(LOAD_STEPS[k]):
			return k + 1
	return LOAD_STEPS.size() + 1


## FUN_001dc878's visiting order of the contacts of `f`.
func order(f: int) -> Array:
	var rec := m.u32(f + RECORD)
	if rec == 0 or not m.has(rec + 0x34, 2):
		return ORDER_A
	var own := screen_side() == m.s8(f + MotionVM.F_SLOT)
	if m.u16(rec + 0x34) & ORDER_FLAG:
		return ORDER_A if own else ORDER_B
	return ORDER_C if own else ORDER_D


## FUN_001a6560 [0x1a6520]: 0 under a camera of type 2 / 3 (FUN_00136290; the free and the player-watch cameras, which no bout
## of the arcade has [C code]), else FUN_0022c5b0 of P1 and P2.
func screen_side() -> int:
	var t: int = camera_type.call() if camera_type.is_valid() else 0
	if t == 2 or t == 3:
		return 0
	return 1 if screen_order(m, camera_eye(m, eye)) else 0


## The camera's eye: `eye_of()` when valid, else the views root's (DAT_00445230 [0x445830] +0x10).
static func camera_eye(mem: EeMem, eye_of: Callable) -> Vector3:
	if eye_of.is_valid():
		return eye_of.call()
	var at := MotionVM.g(BoutCamera.VIEWS_ROOT)
	var root := mem.u32(at) if mem.has(at, 4) else 0
	if root != 0 and mem.has(root + 0x10, 12):
		return Vector3(mem.f32(root + 0x10), mem.f32(root + 0x14), mem.f32(root + 0x18))
	return Vector3.ZERO


## FUN_0022c5b0 (P1, P2): whether P1 lies left of the line from P2 toward the eye `e` on the floor plane (the fighters'
## bodies +0x4450 / +0x4458).
static func screen_order(mem: EeMem, e: Vector3) -> bool:
	var ax := mem.f32(MotionVM.P1 + BoutCamera.F_BODY)
	var az := mem.f32(MotionVM.P1 + BoutCamera.F_BODY + 8)
	var bx := mem.f32(MotionVM.P2 + BoutCamera.F_BODY)
	var bz := mem.f32(MotionVM.P2 + BoutCamera.F_BODY + 8)
	return (ax - bx) * (e.z - bz) - (az - bz) * (e.x - bx) > 0.0


## FUN_001b9620: the mean of an owner's hit shapes of layer `layer`: [this frame's, last frame's] (spheres +0x30 / +0x40,
## capsules and triangles the middle of the end-point pair DAT_00424484 [0x424a84] picks / of the other pair).
static func shape_means(mem: EeMem, owner: int, layer: int) -> Array:
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var n := 0
	var t := mem.u32(MotionVM.g(HitTest.TOGGLE)) & 1 if mem.has(MotionVM.g(HitTest.TOGGLE), 4) else 0
	var s := mem.u32(owner + HitShapes.HIT) if mem.has(owner + HitShapes.HIT, 4) else 0
	var guard := 0
	while s != 0 and mem.has(s, 0x90) and guard < 0x100:
		guard += 1
		if mem.u8(s + 0xf) == layer:
			if mem.u8(s + 0xe) == HitTest.SPHERE:
				a += _v3(mem, s + 0x30)
				b += _v3(mem, s + 0x40)
			else:
				a += (_v3(mem, s + 0x40 + 0x20 * t) + _v3(mem, s + 0x50 + 0x20 * t)) * 0.5
				b += (_v3(mem, s + 0x40 + 0x20 * (t ^ 1)) + _v3(mem, s + 0x50 + 0x20 * (t ^ 1))) * 0.5
			n += 1
		s = mem.u32(s + 0x10)
	if n != 0:
		a *= 1.0 / n
		b *= 1.0 / n
	return [a, b]


static func _v3(mem: EeMem, a: int) -> Vector3:
	return Vector3(mem.f32(a), mem.f32(a + 4), mem.f32(a + 8))


## The script commands whose sparks go to the shared group, run as the script asks (`script`): they read the hit shapes and the
## matrix arrays as the command finds them.
const SCRIPT_DRAG := 1001
const SCRIPT_HIT := 1017
const SCRIPT_COMMANDS := [SCRIPT_DRAG, SCRIPT_HIT]
const SCRIPT_TRAILS := {0x14: 0, 0x16: 1, 0x11: 0x14, 0x12: 0x17}   # FUN_00212438: the attacker's layer -> its trail's slot
const DRAG_SLOTS := [17, 21]              # FUN_00209198: both ankles
const DRAG_BURSTS := 16


## Command `args` of fighter `f`'s script; true for the ones of SCRIPT_COMMANDS.
func script(f: int, args: PackedInt32Array) -> bool:
	match args[0]:
		SCRIPT_DRAG:
			_drag(f)
		SCRIPT_HIT:                                # whatever the count: the packs always pass two
			_script_hit(m.u32(f + MotionVM.F_OPP), args[1] if args.size() > 1 else 0, args[2] if args.size() > 2 else 0)
		_:
			return false
	return true


## FUN_00209198 (1001; its one script 0x3091 waits for event flag 0x24, which the arcade never raises): 16 bursts of class 8 at random
## points between the ankles of the current array, their direction against the ankles' mean move since the previous one.
func _drag(f: int) -> void:
	var now: Array[Vector3] = []
	var back := Vector3.ZERO
	for slot: int in DRAG_SLOTS:
		var at := WorldStep.SLOT * slot + 0x30
		now.append(_v3(m, m.u32(f + 0xb94) + at))
		back += (_v3(m, m.u32(f + 0xb98) + at) - now[-1]) * 0.5
	for k in DRAG_BURSTS:
		sprites.start_burst(FighterSprites.DRAG_CLASS, 1.0, 1.0, FighterSprites.DRAG_COUNT, -1, back,
				now[0].lerp(now[1], sprites.rng.taus_float()))


## FUN_00212560 (1017: a blow of a throw, FUN_00212438 its point and direction): the sparks of a hit on the thrown fighter `f` at the
## mean of its shapes of layer `on`, along the move of its opponent's shapes of layer `by`, whose trail stops.  No sound and no combo
## test, and the replay takes the command, not a record.  Not ported: the coins of battle rule 72 (the arcade never sets it).
func _script_hit(f: int, by: int, on: int) -> void:
	var o := m.u32(f + MotionVM.F_OPP)
	if SCRIPT_TRAILS.has(by) and on_trail_hit.is_valid():
		on_trail_hit.call(o, int(SCRIPT_TRAILS[by]))
	var hit: Array = shape_means(m, o + HitShapes.OWNER, by)
	var dir := _direction(hit[0] - hit[1])
	var weak := m.s32(f + F_HIT_CLASS) < 2
	var point := _impact(f, shape_means(m, f + HitShapes.OWNER, on)[0], dir, weak)
	sprites.start_burst(0xd, 1.0, 1.0, 2, 0xd if weak else 0xc, dir, point)


## FUN_00213d98 [B03; A10 FUN_00214280]: `d` normalised, a shorter one taus88's 2 r - 1 x 3.
func _direction(d: Vector3) -> Vector3:
	if d.length() >= DIR_MIN:
		return d.normalized()
	var r := sprites.rng
	return Vector3(r.taus_float() * 2.0 - 1.0, r.taus_float() * 2.0 - 1.0, r.taus_float() * 2.0 - 1.0)


## The sparks and the light of a hit on `f` at `point` along `dir`, a strong one's shock wave by HIT COLOR before them; the point,
## which the wave (FUN_002ab300) moves.
func _impact(f: int, point: Vector3, dir: Vector3, weak: bool) -> Vector3:
	if weak:
		kind_sparks(0, point, dir)
		_light(f, point, LIGHT_WEAK, 0)
		return point
	var mild := vm.gs8(OperatorSettings.G_HIT_COLOUR) != 0
	var wf := EffectObjects.wave_frame(_pos(f), _pos(m.u32(f + MotionVM.F_OPP)), point, dir)
	point = wf[0]
	_request("wave", f, {point = point, basis = wf[1], mild = mild})
	kind_sparks(9 if mild else 1, point, dir)
	_light(f, point, LIGHT_MILD if mild else LIGHT_STRONG, 0)
	return point


## FUN_00211d30 [0x212218]: [point, direction] of contact c of the defender `f` (`reverse`: the direction the other way),
## with `trail` the attacker's trail of the hit layer stopped.
func contact(f: int, c: int, reverse: bool, trail: bool) -> Array:
	var o := m.u32(f + MotionVM.F_OPP)
	var bits := m.u64(f + HitShapes.OWNER + 8 * c)
	if trail:
		for tb: Array in TRAIL_BITS:
			if bits & int(tb[0]):
				if on_trail_hit.is_valid():
					on_trail_hit.call(o, int(tb[1]))
				break
	var layer := -1
	for lb: Array in LAYER_BITS:
		if bits & int(lb[0]):
			layer = lb[1]
			break
	var d := Vector3.ZERO
	if layer >= 0:
		var ab: Array = shape_means(m, o + HitShapes.OWNER, layer)
		d = (ab[1] - ab[0]) if reverse else (ab[0] - ab[1])
	var own: Array = shape_means(m, f + HitShapes.OWNER, c)
	if layer < 0:
		d = (own[1] - own[0]) if reverse else (own[0] - own[1])
	return [own[0], _direction(d)]


## FUN_00208e10: the spark kind `kind` at `point` toward `dir`.
func kind_sparks(kind: int, point: Vector3, dir: Vector3) -> void:
	for b: Array in KINDS.get(kind, []):
		sprites.start_burst(b[0], 1.0, 1.0, b[1], -1, dir, point)


func _request(kind: String, f: int, extra := {}) -> void:
	var r := {kind = kind, fighter = f}
	r.merge(extra)
	requests.append(r)


## FUN_00204860 [0x204d48] (life 16; its float argument is unused): an effect light of the fighter's effect group.
func _light(f: int, point: Vector3, colour: Vector4, light_kind: int) -> void:
	_request("light", f, {point = point, colour = colour, life = LIGHT_LIFE, light_kind = light_kind})


## The fighter's position +0x4420.
func _pos(f: int) -> Vector3:
	return Vector3(m.f32(f + MotionVM.F_POS), m.f32(f + MotionVM.F_POS + 4), m.f32(f + MotionVM.F_POS + 8))


## DAT_00419748 == 1: the K.O. replay records (FUN_00219048 gets the effect).
func _recording() -> bool:
	return vm.gs16(MotionVM.G_REPLAY) == KoReplay.RECORDING


## FUN_00212490 [0x212978]: codes 1 / 9, the `index`-th call this dispatch.
func _strike(f: int, c: int, index: int) -> void:
	var combo := m.u8(f + F_COMBO) != 0 and m.s32(f + F_COMBO_COUNT) >= 2
	if combo and index >= 1:
		return
	var pd: Array = contact(f, c, false, true)
	var point: Vector3 = pd[0]
	var dir: Vector3 = pd[1]
	var weak := m.s32(f + F_HIT_CLASS) < 2 and m.s32(f + F_STRONG) == 0
	if index == 0:
		point = _impact(f, point, dir, weak)
		if not weak:
			_request("sound", f, {id = SOUND_STRONG, point = point})
	var count := 2
	if combo:
		count = 1 if m.s32(f + F_COMBO_COUNT) < 4 else 0
	if count > 0:
		sprites.start_burst(0xd, 1.0, 1.0, count, 0xd if weak else 0xc, dir, point)
	if m.s16(f + F_FIGHTER_ID) == MESH_FIGHTER and index == 0:
		_request("mesh", f, {point = point, dir = dir, contact = c})
		_request("sound", f, {id = SOUND_MESH, point = point})
	_record(REPLAY_STRIKE, f, c, index)


## FUN_00212c48 / FUN_00212d68 / FUN_00212ed0 / FUN_00213068: the contact (reversed or not), spark kind `kind` (-1 none) or
## the bursts `bursts` ([class, count]: time 1, scale 1, the class's colour), with `mesh` the spark mesh, the light (life 16,
## kind 0) and the replay's record.
func _simple(f: int, c: int, reverse: bool, kind: int, bursts: Array, colour: Vector4, replay: int, mesh := false) -> void:
	var pd: Array = contact(f, c, reverse, false)
	var point: Vector3 = pd[0]
	var dir: Vector3 = pd[1]
	if mesh:
		_request("mesh", f, {point = point, dir = dir, contact = -1})
		dir = EffectObjects.mesh_dir(dir)                 # FUN_002a5740 scales the caller's direction
	if kind >= 0:
		kind_sparks(kind, point, dir)
	for b: Array in bursts:
		sprites.start_burst(b[0], 1.0, 1.0, b[1], -1, dir, point)
	_light(f, point, colour, 0)
	_record(replay, f, c, 0)


## FUN_00212978 [0x212e60]: codes 6 / 7 with the attacker's word `v`.
func _guard(f: int, c: int, v: int) -> void:
	if v == 0:
		return
	var nine := ((v - 0x31) & 0xffffffff) > 0x25
	var colour := 9 if nine else 10
	var light := LIGHT_6_9 if nine else LIGHT_6_10
	var scale := SCALE_6
	var sound := SOUND_6
	if v in SPECIAL:
		colour = 11
		light = LIGHT_6_11
		scale = SCALE_6_SPECIAL
		sound = SOUND_6_SPECIAL
		_request("dim", f, {side = m.s8(f + MotionVM.F_SLOT), flash = DIM_FLASH})
	var pd: Array = contact(f, c, nine, false)
	var point: Vector3 = pd[0]
	var dir: Vector3 = pd[1]
	sprites.start_burst(0x26, 1.0, scale, 2, colour, dir, point)
	sprites.start_burst(0x25, 1.0, scale, 3, colour, dir, point)
	_light(f, point, light, 1)
	_request("sound", f, {id = sound, point = point})
	sprites.start_burst(0xb, 1.0, 1.0, 3, -1, dir, point)
	sprites.start_burst(5, 1.0, 1.0, 16, -1, dir, point)
	_record(REPLAY_6, f, c, v)


## FUN_00219048 while recording: {kind, the fighter's side byte, contact, value as s16}.
func _record(kind: int, f: int, c: int, v: int) -> void:
	if _recording() and on_replay.is_valid():
		on_replay.call([KoReplay.EV_SPARKS, kind, m.u8(f + MotionVM.F_SLOT), c, EeMem.s16v(v)])


## FUN_00219088: a record of kind `kind` played back on fighter `f` (contact or slot `c`, value `v`).
func replay(kind: int, f: int, c: int, v: int) -> void:
	match kind:
		REPLAY_STRIKE:
			_strike(f, c, v)
		REPLAY_2:
			_simple(f, c, true, 3, [], LIGHT_2, REPLAY_2)
		REPLAY_6:
			_guard(f, c, v)
		REPLAY_4:
			_simple(f, c, true, -1, [[6, 1], [7, 16]], LIGHT_4, REPLAY_4)
		REPLAY_3:
			_simple(f, c, true, -1, [[0x34, 1], [0x35, 16]], LIGHT_3, REPLAY_3, true)
		REPLAY_5:
			_simple(f, c, false, 3, [], LIGHT_5, REPLAY_5)
		REPLAY_FLASH:
			flash(f, c)


## FUN_00212320 [0x212808]: spark kind 0 at the current matrix array's slot `slot` toward a random direction (taus88's 2 r - 1
## x 3, the sprites' generator), the light 0x528450 (= LIGHT_WEAK), and its record.
func flash(f: int, slot: int) -> void:
	var at := f + WorldStep.ARRAYS + WorldStep.ARRAY_STRIDE * m.s32(f + 0xb90) + WorldStep.SLOT * slot + 0x30
	var point := _v3(m, at) if m.has(at, 12) else Vector3.ZERO
	var r := sprites.rng
	var dir := Vector3(r.taus_float() * 2.0 - 1.0, r.taus_float() * 2.0 - 1.0, r.taus_float() * 2.0 - 1.0)
	kind_sparks(0, point, dir)
	_light(f, point, LIGHT_WEAK, 0)
	_record(REPLAY_FLASH, f, slot, 0)


## The requests of the frame, cleared.
func take_requests() -> Array:
	var out := requests
	requests = []
	return out


## One frame of the shared sparks (no bone sets: identity matrices, no bone vectors).
func step(ground: Callable) -> void:
	var none := func(_slot: int) -> Transform3D: return Transform3D.IDENTITY
	sprites.step(none, none, ground, func(_slot: int) -> Array: return [])


func clear() -> void:
	sprites.clear()
	requests.clear()
