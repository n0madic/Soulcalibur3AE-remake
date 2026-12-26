class_name StageLights
extends RefCounted
## The engine's light list and light evaluation (docs/formats/root-a4.md 4.1; A10 addresses): light objects (0xf0 bytes,
## FUN_00142248; kept here as byte arrays in the engine layout), their per-frame update (FUN_001447e8 -> FUN_00144228 and the
## kind updates FUN_00143160 / FUN_001422e8 / FUN_00142f68 / FUN_00142eb8), the channel lists (FUN_00144c98: sorted by the u32
## at +0x34, so by the priority byte +0x37) and the per-channel evaluation FUN_00145378 into a 0xc0-byte block: +0x00 the
## specular direction, +0x10..+0x40 four diffuse directions, +0x50 the specular colour, +0x60..+0x90 the diffuse colours, +0xa0
## the ambient, +0xb0 the constant colour.  The evaluator object (the light list object 0x39bb70 = 0x39bb74) is a byte array in
## the engine layout as well (+0x600 channel points, +0x910 blocks, +0x1690 per-channel state ...), so captures
## (tools/light_capture.py) load into it directly.  Vectors are (x, y, z, w) with the engine's row-vector matrices; angles in
## turns.  The light tasks that rewrite lights (the lightning's LgtLight, the meteor's MeteoSun) run here too; the faders
## (LigtCtrl, FUN_00144118: light +0xc = 1) draw from the port's generators (GameRng), so they flicker like the game's without
## matching it frame by frame.

const CHANNELS := 16
const LIGHT_SIZE := 0xf0
const EVAL_SIZE := 0x1a00
const BLOCK := 0x910                    # + 0xc0 ch
const BLOCK_SIZE := 0xc0
const POINTS := 0x600                   # + 0x10 ch: the channel points (sum, count in w)
const CUR_POINT := 0x700
const SHADOW_DIR := 0x710               # + 0x10 ch
const SPEC_STATE := 0x810               # + 0x10 ch
const SHADOW_COL := 0x1510              # + 0x10 ch
const DOM := 0x1690                     # + 0x20 ch: dominant node, flag, fade, elevation, yaw, level, step, view dot
const STAMPS := 0x18d4                  # + 4 ch: the frame a channel was evaluated
const LEVELS := 0x1894                  # + 4 ch
const FACTOR_DIM := 0x8c                # + 4 ch: the channel's factor of an effect's dimming (FUN_00144570)
const FACTOR_FADE := 0xcc               # + 4 ch: the select's previews and stage coming out of the dark (FUN_001445d0)
const FACTOR_LEVEL := 0x10c             # + 4 ch: the level the sines take (FUN_00144630): the meteor's flash, LightZones' for the fighters
const SLOT_STATE := 0x174               # + 0x30 ch: 4 x {main node, weight, step}
const HUE_LUMA := [0.509804, 0.972549, 0.862745, 0.894118, 0.27451, 0.568627, 0.509804]   # 0x3926f0
const ATTENUATION := [Vector3(0.25, 0.5, 1.0), Vector3(0.175, 0.375, 1.0), Vector3(0.125, 0.25, 1.0)]   # 0x39bbb0
const SHADOW_CURVE := [0.0, 0.11914, 0.26259, 0.42062998, 0.52274996, 0.56650996, 0.59325, 0.61026996, 0.61999995, 0.61999995]  # 0x4be6f8
const PRIORITY := [0, 1, 3, 4, 5, 6, 3, 3, 3, 3, 2]   # 0x39bb90[kind]: AMBIENT 6, CONSTANT 5, lights 3, A-SPEC 1
const BG_MASK := 0x80000001             # the background's lights (bgLight)
const FIGHTER_MASK := 0x80000006        # the fighters' (huLight), channels 1 and 2

var lights: Array[PackedByteArray] = []
## The evaluator's light list +0x40 as indices into `lights`: FUN_00144c98 puts a light at its head when it gets its first
## channel, FUN_00144eb0 takes it off when it loses its last; FUN_001447e8 updates the lights in this order (a kind-10 light
## copies its kind-9 partner, which the loader links after it, so the partner is updated first).
var order: Array[int] = []
var chans: Array = []                   # per channel: [{light, prio, flag2, w4, w8, wc, w10, grp, col, link}] in list order
var ev := PackedByteArray()
var frame := 0
## Context (render context of FUN_001050e8's frame): the scene rotation ctx+0x414 (null = none), the view matrix ctx+0x44c
## (16 floats, row vectors), the camera position ctx+0x480, the view direction 0x398a40, the vector 0x39bb80, the camera
## pitch / yaw (ctx+0x590 +0x40 / +0x44) and the pause flag (*0x70000034).
var scene_rot: Variant = null           # ctx+0x414 = the instance motion's M^-1 (FUN_00162cc8), PackedFloat32Array(16) or null
var scene_inv: Variant = null           # ctx+0x418 = its M (spots and points with +0x48 bit 10 take their point through it)
var view := PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
var cam_pos := Vector4(0, 0, 0, 1)
var view_dir := Vector4(0, 0, 1, 1)
var sun := Vector4.ZERO
var cam_pitch := 0.0
var cam_yaw := 0.0
var paused := false
var _amb_hsv := Vector4.ZERO              # uStack_730: the ambient's HSV of the evaluation in progress
var faders := {}                        # light index -> LigtCtrl state {s98, s9c, sa0, sa4, sa8, h60, p70} (the task's +0x98 ..)
## STG_MDL (DAT_004196b4 [B03]) lives: FUN_00144118 makes a light's LigtCtrl (its child) only then, else leaves +0x18 at 0 and the
## list's next update asks again.  A flow bout's viewer holds it off until its stage load's case 3 (BoutViewer._stage_in).
var stage_model := true
var rng := GameRng.seeded(0)          # its own until the host's (`share`)
var game_paused := false                # DAT_0039955b
var _free: Array[int] = []              # slots of removed task lights (remove_light)
var generation := 0                     # reset()'s count: a task light's index taken before the last reset is stale


func _init() -> void:
	ev.resize(EVAL_SIZE)
	for c in CHANNELS:
		chans.append([])


# ------------------------------------------------------------------------------------------------ byte access
static func gf(b: PackedByteArray, o: int) -> float:
	return b.decode_float(o)


static func sf(b: PackedByteArray, o: int, v: float) -> void:
	b.encode_float(o, v)


static func gv(b: PackedByteArray, o: int) -> Vector4:
	return Vector4(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8), b.decode_float(o + 12))


static func sv(b: PackedByteArray, o: int, v: Vector4) -> void:
	b.encode_float(o, v.x)
	b.encode_float(o + 4, v.y)
	b.encode_float(o + 8, v.z)
	b.encode_float(o + 12, v.w)


static func gi(b: PackedByteArray, o: int) -> int:
	return b.decode_s32(o)


# ------------------------------------------------------------------------------------------------ math helpers
static func sin_t(t: float) -> float:
	return sin(t * TAU)


static func cos_t(t: float) -> float:
	return cos(t * TAU)


static func atan2_t(a: float, b: float) -> float:
	return atan2(a, b) / TAU


static func clampf3(x: float, lo: float, hi: float) -> float:   # FUN_0012f658
	return lo if x < lo else (hi if x > hi else x)


static func xyz(v: Vector4, s: float) -> Vector4:              # FUN_00102ed0: x, y, z scaled, w kept
	return Vector4(v.x * s, v.y * s, v.z * s, v.w)


static func add_keep(a: Vector4, b: Vector4) -> Vector4:       # FUN_00102df0: a + b, w of a
	return Vector4(a.x + b.x, a.y + b.y, a.z + b.z, a.w)


static func sub_keep(a: Vector4, b: Vector4) -> Vector4:       # FUN_00102e38
	return Vector4(a.x - b.x, a.y - b.y, a.z - b.z, a.w)


static func dot3(a: Vector4, b: Vector4) -> float:             # FUN_00102e60
	return a.x * b.x + a.y * b.y + a.z * b.z


static func len3(a: Vector4) -> float:                         # FUN_001030b0
	return sqrt(dot3(a, a))


static func norm3(a: Vector4) -> Vector4:                      # FUN_00103000: x, y, z normalised, w kept
	var l := len3(a)
	return Vector4(a.x / l, a.y / l, a.z / l, a.w) if l > 0.0 else a


static func max0(a: Vector4) -> Vector4:                       # FUN_00103300(0, ..)
	return Vector4(maxf(a.x, 0.0), maxf(a.y, 0.0), maxf(a.z, 0.0), maxf(a.w, 0.0))


static func lerp4(t: float, a: Vector4, b: Vector4) -> Vector4:   # FUN_00103050
	return a - a * t + b * t


static func rot3(m: PackedFloat32Array, v: Vector4) -> Vector4:    # FUN_00102f60: v x M (3 x 3), w kept
	return Vector4(v.x * m[0] + v.y * m[4] + v.z * m[8], v.x * m[1] + v.y * m[5] + v.z * m[9],
			v.x * m[2] + v.y * m[6] + v.z * m[10], v.w)


static func xform(m: PackedFloat32Array, v: Vector4) -> Vector4:   # FUN_00102ef0: v x M (4 x 4)
	return Vector4(v.x * m[0] + v.y * m[4] + v.z * m[8] + v.w * m[12], v.x * m[1] + v.y * m[5] + v.z * m[9] + v.w * m[13],
			v.x * m[2] + v.y * m[6] + v.z * m[10] + v.w * m[14], v.x * m[3] + v.y * m[7] + v.z * m[11] + v.w * m[15])


static func point(m: PackedFloat32Array, v: Vector4) -> Vector4:   # FUN_00102f28: (x, y, z, 1) x M
	return xform(m, Vector4(v.x, v.y, v.z, 1.0))


## FUN_0011b098: (hue in sixths, saturation, value, w) -> RGB, w clamped to 0..2; no upper clamp.
static func hsv2rgb(h: Vector4) -> Vector4:
	var i := int(h.x)
	var f := h.x - float(i)
	var c := Vector3.ZERO
	match i:
		0: c = Vector3(1.0, f, 0.0)
		1: c = Vector3(1.0 - f, 1.0, 0.0)
		2: c = Vector3(0.0, 1.0, f)
		3: c = Vector3(0.0, 1.0 - f, 1.0)
		4: c = Vector3(f, 0.0, 1.0)
		5: c = Vector3(1.0, 0.0, 1.0 - f)
	var s := clampf3(h.y, 0.0, 1.0)
	c = (c * s + Vector3.ONE * (1.0 - s)) * maxf(h.z, 0.0)
	return Vector4(maxf(c.x, 0.0), maxf(c.y, 0.0), maxf(c.z, 0.0), clampf3(h.w, 0.0, 2.0))


## FUN_0011aed0: the same with the hue wrapped mod 6 and RGB clamped to 0..1.
static func hsv2rgb_clamped(h: Vector4) -> Vector4:
	var hh := h.x
	if int(hh) >= 6:
		hh = fmod(hh, 6.0)
	var c := hsv2rgb(Vector4(hh, h.y, h.z, h.w))
	return Vector4(minf(c.x, 1.0), minf(c.y, 1.0), minf(c.z, 1.0), c.w)


## FUN_0011b260: RGB -> (hue in sixths, saturation, value, w clamped 0..2).
static func rgb2hsv(c: Vector4) -> Vector4:
	var w := clampf3(c.w, 0.0, 2.0)
	var idx := 1
	var mx := c.x
	if c.x < c.y:
		idx = 2
		mx = c.y
	if mx < c.z:
		idx = 0
		mx = c.z
	if mx == 0.0:
		return Vector4(0, 0, 0, w)
	var mn := c.z if c.z <= c.x else c.x
	if c.y < mn:
		mn = c.y
	var s := 1.0 - mn * (1.0 / mx)
	var k := 1.0 / (mx - mn) if mx - mn != 0.0 else 1.0
	var h := 0.0
	if idx == 1:
		h = (c.y - c.z) * k
		if h < 0.0:
			h += 6.0
	elif idx == 0:
		h = 4.0 + (c.x - c.y) * k
	else:
		h = 2.0 + (c.z - c.x) * k
	return Vector4(h, s, mx, w)


## FUN_0011b7f8 on an HSV colour: the perceived level of a hue, saturation and value.
static func hsv_luma(h: Vector4) -> float:
	var i := clampi(int(h.x), 0, 5)
	var f := h.x - float(i)
	return ((HUE_LUMA[i] * (1.0 - f) + HUE_LUMA[i + 1] * f) * h.y + (1.0 - h.y)) * h.z


static func luma(c: Vector4) -> float:                          # FUN_0011b860
	return hsv_luma(rgb2hsv(c))


## FUN_00144690 / FUN_00144720 (PTR_FUN_0039bbe0): the direction of (elevation, yaw), turned by the scene rotation.
func dir_of(e: float, y: float, rotate := true) -> Vector4:
	var d := Vector4(cos_t(y) * cos_t(e), sin_t(e), sin_t(y) * cos_t(e), 1.0)
	return rot3(scene_rot, d) if rotate and scene_rot != null else d


# ------------------------------------------------------------------------------------------------ lists
## Light object helpers (offsets of FUN_00142248 / FUN_0022bbc0).
## FUN_00162cc8's hand-off of the stage's instance motion (StageAnim's pair as Godot transforms): context +0x414 = `M^-1` (the
## directions, the bit-10 point lights), +0x418 = `M` (the bit-10 spots).
func set_scene(m: Transform3D, m_inv: Transform3D) -> void:
	scene_rot = rows(m_inv)
	scene_inv = rows(m)


## A Godot transform as the engine's row-vector matrix: the basis columns as rows, the origin last.
static func rows(t: Transform3D) -> PackedFloat32Array:
	var b := t.basis
	return PackedFloat32Array([b.x.x, b.x.y, b.x.z, 0, b.y.x, b.y.y, b.y.z, 0, b.z.x, b.z.y, b.z.z, 0,
			t.origin.x, t.origin.y, t.origin.z, 1])


static func kind_of(l: PackedByteArray) -> int:
	return l[0x35]


static func prio_of(l: PackedByteArray) -> int:
	return l[0x37]


static func enabled(l: PackedByteArray) -> bool:
	return l.decode_u16(0xe) & 1 != 0


## FUN_00144c98: link light `li` into every channel of `mask` it is not on yet, before the first node whose u32 +0x34 is not
## above its own (the key's top byte is the priority); the lights of priority 2 / 3 take +0x36 = ~(+0x58).
func link(li: int, mask: int) -> void:
	var l := lights[li]
	l[0x36] = (~l[0x58]) & 0xff if prio_of(l) == 2 or prio_of(l) == 3 else 0
	var key := l.decode_u32(0x34)
	mask &= ~l.decode_u16(0x8) & 0xffff
	for c in CHANNELS:
		if mask & (1 << c) == 0:
			continue
		var list: Array = chans[c]
		var at := 0
		while at < list.size() and key < lights[list[at].light].decode_u32(0x34):
			at += 1
		list.insert(at, {light = li, prio = prio_of(l), flag2 = 0, w4 = 0, w8 = 0.0, wc = 0.0, w10 = 0.0, grp = 0,
				col = Vector4.ZERO, link = null})
	var m := l.decode_u16(0x8)
	l.encode_u16(0x8, m | (mask & 0xffff))
	if m == 0 and mask & 0xffff != 0:
		order.push_front(li)


## The host's generators from now on (the game's one state of each, stage-geometry.md 3.1 "Random numbers"): the faders', the
## light tasks' and MeteoSun's draws.
func share(shared: GameRng) -> void:
	rng = shared


# ------------------------------------------------------------------------------------------------ the stage's table
## FUN_00144a58 / FUN_001480f0 (with FUN_00144a20 the first time): an empty list and a fresh evaluator.  The lights on the list
## lose their channel bits +0x8 and their byte +0xc: a task's own light object (a MeteoSun copy, an effect light) comes out of
## the reset off every channel.
func reset() -> void:
	for li in order:
		lights[li].encode_u16(0x8, 0)
		lights[li][0xc] = 0
	lights.clear()
	order.clear()
	_free.clear()
	generation += 1
	chans.clear()
	for c in CHANNELS:
		chans.append([])
	faders.clear()
	ev = PackedByteArray()
	ev.resize(EVAL_SIZE)
	ev.encode_u32(0x58, 0x1713ad07)
	sf(ev, 0x60, 10000.0)
	sf(ev, 0x64, 10000.0)
	sv(ev, 0x540, rgb2hsv(Vector4.ZERO))
	for c in CHANNELS:
		for o in [FACTOR_DIM, FACTOR_FADE, FACTOR_LEVEL]:                           # the per-channel factors
			sf(ev, o + 4 * c, 1.0)
		sv(ev, SHADOW_DIR + 0x10 * c, Vector4(0, 1, 0, 0))
		sf(ev, 0x1650 + 4 * c, 1.0)
		sf(ev, LEVELS + 4 * c, 1.0)                             # as every sc3_frame leaves them before an evaluation
		for o in [0x8, 0x14, 0x18, 0x1c]:
			sf(ev, DOM + 0x20 * c + o, 1.0)
	sf(ev, 0x15c, 0.39999998)
	sf(ev, 0x170, 1.0)


## A light object as FUN_00142248 clears it.
static func new_light() -> PackedByteArray:
	var l := PackedByteArray()
	l.resize(LIGHT_SIZE)
	for o in [0x38, 0x3c, 0x64, 0x68, 0x6c]:
		sf(l, o, 1.0)
	return l


static func _on(l: PackedByteArray) -> void:                     # object +8 | 1 << 49
	l[0xe] |= 2


func _add(l: PackedByteArray, mask: int) -> void:
	lights.append(l)
	link(lights.size() - 1, mask)


## FUN_00144c98 for the light object of a task (the effect lights, engine/effect_lights.gd): into the slot a removed light
## left, else a new one, linked on `mask`'s channels.  Returns its index.
func add_light(l: PackedByteArray, mask: int) -> int:
	var li: int = _free.pop_back() if not _free.is_empty() else lights.size()
	if li == lights.size():
		lights.append(l)
	else:
		lights[li] = l
	link(li, mask)
	return li


## FUN_00144f48 at the task's end: light `li` off the channels of `mask`; its slot is free for the next add_light.
func remove_light(li: int, mask: int) -> void:
	unlink(li, mask)
	lights[li] = new_light()                                    # on no channel and off: the updates pass it by
	faders.erase(li)                                            # +0x18 0 on the new object: no fader on a reused slot
	_free.append(li)


## A channel factor of the channels of `mask` (bit 31 set: a mask of the low 16 bits; else one channel): FACTOR_DIM
## (FUN_00144570: an effect's dimming), FACTOR_FADE (FUN_001445d0: the select's previews and stage, which come out of the
## dark by it) or FACTOR_LEVEL (FUN_00144630).  The first two scale the channel's lights, its brightness and channel 0's the
## fog; the level bends the evaluated lights (`_curves`) and the brightness.
func set_factor(v: float, mask: int, word := FACTOR_DIM) -> void:
	if mask & 0x80000000:
		for c in CHANNELS:
			if mask & (1 << c):
				sf(ev, word + 4 * c, v)
	elif mask < CHANNELS:
		sf(ev, word + 4 * mask, v)


## FUN_0022b770 / FUN_0022bbc0: the stage's light table (a4 chunk 2, root-a4.md 4.1) into light objects on their channels
## (`fighters`: the mask the fighters' lights take, 0x80000006 unless a caller passes its own).  `registry` keeps what the
## loader registers at 0x44c2d8 for the light tasks: the ambient and directional light of the background (0) and fighters (1).
var registry := {}


func load_table(t: PackedByteArray, fighters := FIGHTER_MASK) -> void:
	reset()
	registry = {}
	ev.encode_s16(0x8a, 1)
	if t.size() < 0x50 or t[1] != 2:
		return
	_load_fog(t)
	var amb := [false, false]
	var spec := [false, false]
	var r := 0
	for i in range(t[0] - 1, -1, -1):                               # last record first
		r = 0x50 + 0xb0 * i
		var mask := t.decode_u32(r + 0x20)
		var grp := 1 if mask & 6 else 0
		var k: int = t[r + 0x24]
		var l := new_light()
		for o in 0x10:
			l[0xa0 + o] = t[r + 0x10 + o]                           # HSV colour
		for o in 0xc:
			l[0x90 + o] = t[r + 0x30 + o]                           # position (kind 1: a direction)
		sf(l, 0x9c, 1.0)
		l[0x35] = k
		l[0x37] = PRIORITY[k] if k < PRIORITY.size() else 0
		l[0x49] = (l[0x49] & 0xfc) | (t[r + 0x26] & 3)
		for o in 4:
			l[0x38 + o] = t[r + 0x84 + o]
			l[0x3c + o] = t[r + 0x88 + o]
			l[0x80 + o] = t[r + 0x8c + o]
		l[0xc] = t[r + 0x28]
		l[0xd] = 1 if t[r + 0x29] != 0 else 0
		var a := _frac(gf(t, r))
		var y := _frac(gf(t, r + 4))
		var flag := t.decode_u32(r + 0x5c)
		match k:
			1:
				spec[grp] = true
				l[0x37] = PRIORITY[1]
				l[0x34] = 0xff
				l[0x35] = 1
				for o in 4:
					l[0x4c + o] = t[r + 0x50 + o]
				sf(l, 0x44, 1.0)
				_on(l)
				if flag == 0:
					l.encode_u32(0x58, 0)
					sf(l, 0x50, a)
					sf(l, 0x54, y)
				else:                                               # a direction of its own: +0x48 = 1
					sf(l, 0x54, 0.0)
					l[0x48] = 1
					sf(l, 0x50, 0.0)
					l.encode_u32(0x58, 1)
				if mask & 6:                                        # the fighters': one copy per fighter channel
					var c := l.duplicate()
					c.encode_u16(0x4a, 1)
					_add(l, 0x80000002)
					_add(c, 0x80000004)
				else:
					_add(l, mask)
			2, 6:
				if flag == 0:
					registry["dir%d" % grp] = lights.size()
				l[0x37] = PRIORITY[k]
				l[0x36] = (~t[r + 0x5c]) & 0xff
				if k == 2:
					l[0x34] = 0x80
				sf(l, 0x4c, 1.0)
				sf(l, 0x50, a)
				sf(l, 0x54, y)
				_on(l)
				l.encode_u32(0x58, t[r + 0x5c])
				sf(l, 0x44, 1.0)
				if k == 2:
					l[0x49] = t[r + 0x26]
				else:                                               # camera-relative: +0x48 bits 8..9 = 1, +0x4c / +0x4d bytes
					l[0x49] = 1
					l[0x4c] = 1 if t[r + 0x50] != 0 else 0
					l[0x4d] = 1 if t[r + 0x51] != 0 else 0
				_add(l, mask)
			4, 5:
				if k == 5:
					amb[grp] = true
					registry["amb%d" % grp] = lights.size()
				l[0x34] = 0x80
				sf(l, 0x44, 1.0)
				_on(l)
				_add(l, mask)
			7:
				l[0x49] = (l[0x49] & 0xf8) | 4
				l[0x36] = (~t[r + 0x5c]) & 0xff
				sf(l, 0x44, 1.0)
				sf(l, 0x50, a)
				sf(l, 0x54, y)
				for o in 4:
					l[0x4c + o] = t[r + 0x50 + o]
				_on(l)
				l.encode_u32(0x58, t[r + 0x5c])
				for o in 0x10:
					l[0x60 + o] = t[r + 0x64 + o]                   # the cone
				_add(l, mask)
			8:
				l.encode_u32(0x58, t[r + 0x5c])
				l[0x49] = (l[0x49] & 0xf8) | 6
				l[0x36] = (~t[r + 0x5c]) & 0xff
				sf(l, 0x44, 1.0)
				for o in 4:
					l[0x4c + o] = t[r + 0x50 + o]
					l[0x5c + o] = t[r + 0x60 + o]
				sf(l, 0x9c, 1.0)
				_on(l)
				sf(l, 0x50, 0.0)
				_add(l, mask)
			9:                                                      # FUN_00142e00: a view light and its linked kind-10 light
				var m := new_light()
				l[0x37] = PRIORITY[9]
				_view_pair(l, a, y, 0)
				sf(l, 0x74, gf(t, r + 0x60))
				m[0x35] = 10
				m[0x37] = PRIORITY[10]
				_view_pair(m, a, y, 1)
				lights.append(l)                                    # the record's object from the pool first, its partner
				var li := lights.size() - 1                         # next (FUN_0022b1f8 twice), the partner linked first
				lights.append(m)
				var mi := lights.size() - 1
				l.encode_u32(0x70, mi + 1)                          # the links hold light index + 1
				m.encode_u32(0x70, li + 1)
				link(mi, mask)
				link(li, mask)
	for g in 2:                                                     # defaults: AMBIENT (1, 1, 1) and an A-SPEC of hue 4
		var made: Variant = null
		if not amb[g]:
			made = new_light()
			registry["amb%d" % g] = lights.size()
			made[0x37] = PRIORITY[5]
			made[0x34] = 0x80
			_on(made)
			made[0x35] = 5
			sf(made, 0x44, 1.0)
			sv(made, 0xa0, Vector4(1, 1, 1, 1))
			lights.append(made)
		if not spec[g]:
			made = new_light()
			made[0x34] = 0xff
			made[0x37] = PRIORITY[1]
			_on(made)
			made[0x35] = 1
			made.encode_u32(0x58, 1)
			sf(made, 0x4c, 10.0)
			sf(made, 0x44, 1.0)
			made[0x48] = 1
			sv(made, 0xa0, Vector4(4, 1, 1, 1))
			lights.append(made)
		if made != null:                                            # only the last one made is linked [C: lVar20]
			link(lights.size() - 1, BG_MASK if g == 0 else fighters)


## FUN_00142d78: the shared fields of a kind-9 view light and its kind-10 partner.
static func _view_pair(l: PackedByteArray, a: float, y: float, flag: int) -> void:
	l[0x36] = (~flag) & 0xff
	l[0x49] &= 0xfc
	sf(l, 0x44, 1.0)
	l.encode_u32(0x58, flag)
	sf(l, 0x54, y)
	sf(l, 0x50, a)
	if l[0x35] < 6:
		l[0x34] = 0x80
	_on(l)


## FUN_00144f48: take light `li` off every channel of `mask` (its +0x8 channel bits too).
func unlink(li: int, mask: int) -> void:
	var l := lights[li]
	for c in CHANNELS:
		if mask & (1 << c) == 0:
			continue
		var list: Array = chans[c]
		for i in list.size():
			if int(list[i].light) == li:
				list.remove_at(i)
				break
	var m := l.decode_u16(0x8)
	l.encode_u16(0x8, m & ~(mask & 0xffff))
	if m != 0 and l.decode_u16(0x8) == 0:
		order.erase(li)                                         # FUN_00144eb0


func linked(li: int, mask: int) -> bool:
	return lights[li].decode_u16(0x8) & mask & 0xffff != 0


# ------------------------------------------------------------------------------------------------ the lightning's LgtLight
## The lightning's light task `LgtLight` (FUN_00159780 init, FUN_001598f0 + FUN_00159990 update, FUN_00159c48 end; one per
## lightning stage, docs/formats/stage-geometry.md 3.3): it takes the background's two directional lights (kind 2, groups 0 / 1,
## channel 0) and the fighters' view light (kind 9, channel 1), keeps their colours and angles, and every frame lights the
## background's group-1 light at its own colour x the level; while a record flashes (LgtCtrl: `lgt_flash`) that light takes
## group 0's colour and the record's angles and the fighters' view light joins channels 1 / 2 with the record's angles; the
## group-0 light and (outside the flashes) the view light stay off the lists.  The level follows the flash (flash / 4) and
## otherwise rises to 1 by dt a frame (from 0 when the stage starts).
var lgt := {}                           # {a, b, c: light index or -1, saved: [[h, s, v, e, y] x 3], flag, count, angles, half, level}


func lgt_create() -> void:
	lgt = {a = -1, b = -1, c = -1, saved = [[], [], []], flag = 1, count = 0, angles = Vector2.ZERO, half = 0.0, level = 0.0}


## What an enabled LgtCtrl writes in its flash states (FUN_00158328: +0xa0 / +0xa4 = the angles of the record's point 0 second
## vector, +0x50 = 0, +0xa8 = flash / 2; 0 when the flash ends).
func lgt_flash(angles: Vector2, half: float) -> void:
	if lgt.is_empty():
		return
	lgt.angles = angles
	lgt.flag = 0
	lgt.half = half


## FUN_001597b8: the light the task holds in slot `k` while it has `kind`, else the `nth` of `kind` (kind 2: of group `grp`) on
## the first channel of `mask`, its colour and angles saved; a new search clears the flash word.
func _lgt_find(k: int, mask: int, kind: int, grp: int, nth: int) -> void:
	var cur: int = [lgt.a, lgt.b, lgt.c][k]
	if cur >= 0 and kind_of(lights[cur]) == kind:
		return
	lgt.half = 0.0
	var ch := 0
	while mask & (1 << ch) == 0:
		ch += 1
	var found := -1
	var i := 0 if (chans[ch] as Array).size() > 0 else -1
	while i >= 0:
		var li: int = chans[ch][i].light
		var l := lights[li]
		if kind_of(l) == kind and (kind != 2 or gi(l, 0x58) == grp):
			if nth == 0:
				found = li
				break
			nth -= 1
		i = next_node(ch, i)
	if found >= 0:
		var l := lights[found]
		lgt.saved[k] = [gf(l, 0xa0), gf(l, 0xa4), gf(l, 0xa8), gf(l, 0x50), gf(l, 0x54)]
	match k:
		0: lgt.a = found
		1: lgt.b = found
		2: lgt.c = found


static func _fmod6(x: float) -> float:                         # FUN_0012f688: positive fmod
	var r := fmod(x, 6.0)
	return r + 6.0 if r < 0.0 else r


func _lgt_paint(li: int, hue: float, sat: float, val: float, e: float, y: float) -> void:
	var l := lights[li]
	sf(l, 0xa0, _fmod6(hue))
	sf(l, 0xa4, sat)
	sf(l, 0xa8, val)
	sf(l, 0x50, _frac(e))
	sf(l, 0x54, _frac(y))


## One frame of LgtLight, before the light update: FUN_001598f0 (the level) then FUN_00159990 (the lights).
func lgt_step(dt: float) -> void:
	if lgt.is_empty():
		return
	if int(lgt.flag) == 0:
		if float(lgt.half) != 0.0:
			lgt.count = 0
			lgt.level = float(lgt.half) * 0.5
			_lgt_apply()
			return
		lgt.count += 1
		if int(lgt.count) >= 4:
			lgt.flag = 1
	if int(lgt.flag) <= 1 and float(lgt.level) < 1.0:
		lgt.level = minf(float(lgt.level) + dt, 1.0)
	_lgt_apply()


func _lgt_apply() -> void:
	_lgt_find(0, BG_MASK, 2, 0, 0)
	_lgt_find(1, BG_MASK, 2, 1, 0)
	_lgt_find(2, 0x80000002, 9, 0, 0)
	var a: int = lgt.a
	var b: int = lgt.b
	var c: int = lgt.c
	if a >= 0 and linked(a, BG_MASK):
		unlink(a, BG_MASK)
	if c >= 0 and linked(c, FIGHTER_MASK):
		unlink(c, FIGHTER_MASK)
		unlink(gi(lights[c], 0x70) - 1, FIGHTER_MASK)
	var lv := float(lgt.level)
	if b >= 0:
		var sb: Array = lgt.saved[1]
		_lgt_paint(b, sb[0], sb[1], sb[2] * lv, sb[3], sb[4])
	if int(lgt.flag) != 1:
		var ang: Vector2 = lgt.angles
		if b >= 0 and not (lgt.saved[0] as Array).is_empty():
			var sa: Array = lgt.saved[0]
			_lgt_paint(b, sa[0], sa[1], sa[2] * lv, ang.x, ang.y)
		if c >= 0:
			link(c, FIGHTER_MASK)
			link(gi(lights[c], 0x70) - 1, FIGHTER_MASK)
			var l := lights[c]
			sf(l, 0x50, _frac(ang.x))
			sf(l, 0x54, _frac(ang.y))
			sf(l, 0xa8, float(lgt.saved[2][2]) * lv)


# ------------------------------------------------------------------------------------------------ the meteor's MeteoSun
## The meteor's light task `MeteoSun` (vtable 0x4b2430: init FUN_0016ab30, update FUN_0016ac80, per light FUN_0016af88;
## docs/formats/stage-geometry.md 3.3 "Meteor strike"), the child task the meteor's init FUN_0016b4c8 makes, over the meteor `m`
## StageFx runs (fields named after its offsets): the first kind-9 light of channel 0 and of channel 1, each with a parameter
## block P (FUN_0016a9e8 / FUN_0016ab78), and while it holds both and has no child task (+0x30) an AMBIENT copy per channel
## (child tasks, vtable 0x4b2460, FUN_0016a978: a dark kind-5 light object of their own, value x the block's blend P[7]).
## The slots are light objects of the pool FUN_0022b690: a light table loaded again refills the pool in the table's order, so the
## stage's own table puts its lights back at the slots (here: the same indices) and MeteoSun keeps them [C code].
var meteo := {}                         # {slots: [li, li], blocks: [P, P] (24 floats), state, copies: [Copy], factor}


## A task's own light object and where the list holds it.
class Held:
	extends RefCounted
	var obj: PackedByteArray            # the light object, the task's own: a reset unlinks it, it stays the task's
	var li := -1                        # its index in `lights` while `gen` is the list's generation
	var gen := -1
	var mask := BG_MASK                 # its channels


## A dark copy of a stage's ambient light: MeteoSun's child tasks (vtable 0x4b2460) and ClipLights' (0x4b1c20 [B03]).
class Copy:
	extends Held
	var value := 0.0                    # task +0x68: the source's value
	var k := 0                          # MeteoSun's block: task +0x58 = MeteoSun +0x8c / +0xec (P[7] of block k)


static func dark_copy(src: PackedByteArray, channels: int, block := 0) -> Copy:
	var cp := Copy.new()
	cp.obj = dark_ambient(gv(src, 0xa0))
	cp.mask = channels
	cp.value = gf(src, 0xa8)
	cp.k = block
	return cp


## The ambient light object (kind 5) of a task that takes light away: enabled, dark (+0xd), its colour the HSV `hsv`.
static func dark_ambient(hsv: Vector4) -> PackedByteArray:
	var l := new_light()
	l.encode_u16(0x4a, 1)
	_on(l)
	l[0x37] = PRIORITY[5]
	l[0x35] = 5
	sf(l, 0x44, 1.0)
	l[0x34] = 0x40
	sv(l, 0xa0, hsv)
	l[0xd] = 1
	return l


## The light tasks of the scene besides LgtLight and MeteoSun (ClipLights, AbyssLights), each with `step(lights)`: `step` runs
## them after the draws' channel points and before the update [C capture light_abyss0236.json].  They keep no reference to the
## list: it holds them.
var tasks: Array = []


## A task's light back on its channels whenever it is off them (each task's update starts so); true when it was off.
func hold(h: Held) -> bool:
	if h.gen != generation:
		h.li = add_light(h.obj, h.mask)
		h.gen = generation
		return true
	if not linked(h.li, h.mask):
		link(h.li, h.mask)
		return true
	return false


## A task's end: its light off the list.
func drop(h: Held) -> void:
	if h.gen == generation:
		remove_light(h.li, h.mask)
	h.gen = -1


func meteo_create(m: Dictionary) -> void:
	var pts: Array = m.points
	var blocks := []
	for k in 2:
		var bp := PackedFloat32Array()
		bp.resize(0x18)
		var tgt: Vector4 = pts[1 + 2 * k]
		var sw: Vector4 = pts[2 + 2 * k]
		bp[0x14] = tgt.x
		bp[0x15] = tgt.y
		bp[0x16] = tgt.z
		bp[2] = sw.x * 0.0027777776
		bp[0xb] = sw.y
		bp[8] = sw.z
		bp[9] = 1.0 / float(pts[5].x)                         # x DAT_00399570 (1 a frame [L])
		bp[0xa] = pts[5].y
		blocks.append(bp)
	blocks[0][0xe] = pts[5].z
	blocks[0][0xc] = rng.mrg_float()                          # FUN_00155298
	blocks[0][0xd] = rng.taus_float()                         # FUN_001551c0
	blocks[1][0xc] = rng.tt_float()                           # FUN_00155078
	blocks[1][0xd] = rng.pm_float()                           # FUN_00154f98
	meteo = {slots = [-1, -1], blocks = blocks, state = 0, copies = [], factor = float(pts[5].z) != 0.0}


## FUN_0016ab78: the first kind-9 light on the first channel of `mask`, its HSV into P[0x10..] and its angles into P[0] / P[1]
## (the yaw kept at 0 or above).
func _meteo_find(mask: int, bp: PackedFloat32Array) -> int:
	var ch := 0
	while mask & (1 << ch) == 0:
		ch += 1
	for nd in chans[ch]:
		var l := lights[nd.light]
		if kind_of(l) == 9:
			for i in 4:
				bp[0x10 + i] = gf(l, 0xa0 + 4 * i)
			bp[0] = gf(l, 0x50)
			bp[1] = gf(l, 0x54)
			if bp[1] < 0.0:
				bp[1] += 1.0
			return nd.light
	return -1


## FUN_0016a898 / FUN_001651f0 [B03]: the first kind-5 light of the mask's channel that is the table's, no task's (+0x4a == 0).
func table_ambient(mask: int) -> int:
	var ch := 0
	while mask & (1 << ch) == 0:
		ch += 1
	for nd in chans[ch]:
		var l := lights[nd.light]
		if kind_of(l) == 5 and l.decode_u16(0x4a) == 0:
			return nd.light
	return -1


## FUN_0016ac50: the slot's light while it is on the list (+0x1c, the ring of its channel nodes, 0 off every channel) and of kind
## 9, else none.  An index past the list's lights is a pool object the list's last reset (FUN_00144a58) took off [C code].
func _meteo_held(li: int) -> bool:
	return li < lights.size() and linked(li, 0xffff) and kind_of(lights[li]) == 9


## One frame of MeteoSun after the meteor's update (FUN_0016ac80), then the AMBIENT copies' tasks (FUN_0016a978).  A slot without
## a light searches (FUN_0016ab78, saving the light's colour and angles), a held one is only checked (FUN_0016ac50), so a light
## lost this frame is searched for the next.  Without both lights the task ends its children, not itself (FUN_00129118(task, 0):
## the copies' exit FUN_0016a948 takes their lights off the list) and still runs the light it holds and the factor [C code].
## `hidden`: the tasks carry 0x800 (a battle load before its stage is shown), and FUN_0016a978 returns at once: the copies are
## there, on no channel [C code; C capture `load_tasks0324.json`: the copies' lights join the lists at step 171].
func meteo_step(m: Dictionary, hidden := false) -> void:
	if meteo.is_empty():
		return
	var masks := [BG_MASK, 0x80000002]
	for k in 2:
		var li: int = meteo.slots[k]
		if li < 0:
			li = _meteo_find(masks[k], meteo.blocks[k])
		elif not _meteo_held(li):
			li = -1
		meteo.slots[k] = li
	if int(meteo.slots[0]) < 0 or int(meteo.slots[1]) < 0:
		for cp: Copy in meteo.copies:                             # FUN_00128ed8 on each child: its exit at once, +0x30 - 1
			drop(cp)
		meteo.copies.clear()
	elif meteo.copies.is_empty():                                 # no child task (+0x30): the AMBIENT copies
		for k in 2:
			var src := table_ambient(masks[k])
			if src >= 0:
				meteo.copies.append(dark_copy(lights[src], BG_MASK if k == 0 else FIGHTER_MASK, k))
	for k in 2:
		if int(meteo.slots[k]) >= 0:
			_meteo_light(m, meteo.slots[k], meteo.blocks[k])
	if meteo.factor:                                              # FUN_00144630: the background's level factor
		for c in CHANNELS:
			if BG_MASK & (1 << c):
				sf(ev, FACTOR_LEVEL + 4 * c, float(meteo.blocks[0][0xe]) + 1.0)
	if hidden:
		return
	for cp: Copy in meteo.copies:                                 # FUN_0016a978: back on its channels whenever it is off them
		hold(cp)
		sf(cp.obj, 0xa8, cp.value * float(meteo.blocks[cp.k][7]))


## FUN_0016af88: one light `li` with its block `bp` under the meteor.
func _meteo_light(m: Dictionary, li: int, bp: PackedFloat32Array) -> void:
	var l := lights[li]
	var f7 := 0.0
	var f12 := 0.0
	var sw := bp[2]
	var elev := float(m.elev)
	var head := float(m.heading)
	var d := float(m.t6c) - head
	if int(meteo.state) == 2 or d <= 0.0:
		if d <= 0.0:
			meteo.state = 0
		bp[7] = 0.0
		bp[3] = 0.0
		for i in 4:
			sf(l, 0xa0 + 4 * i, bp[0x10 + i])
		sf(l, 0x50, _frac(bp[0]))
		sf(l, 0xa8, gf(l, 0xa8) * float(m.level))
		bp[0xc] = _frac(bp[0xc] + rng.tt_float() * 0.14142135)
		bp[0xd] = _frac(bp[0xd] + rng.pm_float() * 0.022360679)
		f7 = (sin_t(bp[0xc]) + sin_t(bp[0xd])) * 0.0027777776
	else:
		var t := clampf3(d * (1.0 / (float(m.t6c) - float(m.t74))), 0.0, bp[8])
		bp[3] = t
		bp[7] = t
		var hsv := _hsv_blend(t, Vector4(bp[0x10], bp[0x11], bp[0x12], bp[0x13]), Vector4(bp[0x14], bp[0x15], bp[0x16], bp[0x17]))
		sv(l, 0xa0, hsv)
		var fl := float(m.flash)
		if int(meteo.state) == 1 or 0.0 < fl:
			meteo.state = 1
			f12 = clampf3(fl, 0.0, bp[8])
			bp[7] = f12
			var p4 := bp[4]
			var p6 := bp[6]
			bp[4] = _fmod1(p4 + rng.pm_float() * 0.36999997)
			bp[5] = _fmod1(p4 + rng.pm_float() * 0.22999999)
			bp[6] = _fmod1(p6 + bp[9] + rng.pm_float() * bp[0xa])
			var a9 := sin_t(bp[4]) * 0.019444443 * fl
			f12 = sin_t(bp[5]) * 0.008333333 * fl
			var s5 := sin_t(fl * 0.25)
			var s8 := sin_t(bp[6])
			var k := 0.125 if 0.0 < s8 * s5 else 0.25
			sf(l, 0xa4, clampf3(gf(l, 0xa4) + s8 * s5 * k, 0.0, 1.0))
			var v := gf(l, 0xa8)
			s5 = 0.0 if s5 == 0.0 else exp(log(s5) * 0.765)       # FUN_00100e58 / FUN_00100d88
			sf(l, 0xa8, v * s5)
			f7 = a9
			if fl == 0.0:
				meteo.state = 2
				bp[4] = 0.0
				bp[5] = 0.0
				bp[6] = 0.0
				m.level = 0.0
				f7 = (bp[1] + 0.5) - gf(l, 0x54)
				f12 = 0.22999999 - gf(l, 0x50)
				for i in 4:
					sf(l, 0xa0 + 4 * i, bp[0x10 + i])
				sf(l, 0xa8, 0.0)
				sf(l, 0x50, _frac(bp[0]))
		var e := (elev + sw) * bp[3] + bp[0] * (1.0 - bp[3]) + f12 * bp[0xb]
		sf(l, 0x50, _frac(e))
	var y := 0.0
	if head - bp[1] < 0.027777776:
		y = (head + f7) * 0.25 + gf(l, 0x54) * 0.75
	else:
		y = bp[1] + f7
	sf(l, 0x54, _frac(y))


## FUN_0011b8e0: HSV a -> b by t, the hue along the shorter way round the six sectors.
static func _hsv_blend(t: float, a: Vector4, b: Vector4) -> Vector4:
	var hb := _fmod6(b.x)
	var ha := _fmod6(a.x)
	var dh := 0.0
	if hb < ha:
		dh = (hb + 6.0) - ha
		if ha - hb < dh:
			dh = -(ha - hb)
	else:
		dh = hb - ha
		var alt := (ha + 6.0) - hb
		if alt < dh:
			dh = -alt
	var out := a + (b - a) * t
	out.x = _fmod6(ha + dh * t)
	return out


## FUN_001451c8 over a channel list: the next node whose light is enabled.
func next_node(c: int, i: int) -> int:
	var list: Array = chans[c]
	var j := i + 1
	while j < list.size() and not enabled(lights[list[j].light]):
		j += 1
	return j if j < list.size() else -1


# ------------------------------------------------------------------------------------------------ per-frame update
## FUN_001447e8 -> FUN_00144228 for every light of the list +0x40 (`order`): the current values, the colour and the direction.
func update_lights() -> void:
	if ev.decode_s16(0x8a) >= 0:
		ev.encode_s16(0x8a, ev.decode_s16(0x8a) - 1)
	for i in faders.keys():                                 # the LigtCtrl tasks: STG_MDL's children, not the list's walk
		_fader_run(i)
	for li in order.duplicate():
		_update_light(lights[li], li)
	sf(ev, 0x164, 0.099999994)


func _update_light(l: PackedByteArray, li: int) -> void:
	match kind_of(l):
		6:
			_update_camera_light(l)
		8:                                  # FUN_001422e8: a scene-bound point light moves its rest position by M (ctx+0x418)
			if l.decode_u32(0x48) & 0x400 and l.decode_u32(0x50) != 0 and scene_inv != null:
				sf(l, 0x9c, 1.0)
				sv(l, 0x90, point(scene_inv, gv(l, 0x90)))
		9:
			_update_view_light(l)
		10:
			_update_mirror_light(l)
	if l[0xa] == 0:                     # +0x20.. := the rest values +0x4c..
		for o in range(0, 0x14, 4):
			l.encode_u32(0x20 + o, l.decode_u32(0x4c + o))
	l[0xa] = 0
	l[0xe] = (l[0xe] & 0xfe) | ((l[0xe] >> 1) & 1)   # object +8 bit 48 (enabled) := bit 49 (the request the loader sets)
	var p := prio_of(l)
	var directional := p >= 2 and p <= 3
	_fader_own(li)
	if l.decode_u32(0x18) == 0:         # no fader: the current colour and position are the rest ones
		sv(l, 0xd0, gv(l, 0xa0))
		sv(l, 0xc0, gv(l, 0x90))
	sv(l, 0xe0, hsv2rgb(gv(l, 0xd0)))
	if directional:
		var mode := (l.decode_u32(0x48) >> 8) & 3
		var d := dir_of(gf(l, 0x24), gf(l, 0x28), mode != 1)
		sv(l, 0xb0, d)
	var level := hsv_luma(gv(l, 0xa0)) if l[0xc] == 0 else gf(l, 0x40)
	sf(l, 0x40, level * absf(gf(l, 0x44)))
	sv(l, 0xe0, gv(l, 0xe0) * gf(l, 0x44))   # FUN_00102eb0: the colour, w too, x the level factor (signed)



## FUN_00144228's part for light `i` of the list +0x40 (FUN_00144118 / FUN_001441b8): a light without a fader whose +0xc is
## set asks for one, which only type 1 gets and only while STG_MDL lives (`stage_model`; else +0x18 stays 0 and the next update
## asks again); +0xc cleared, or changed from the last update's (+0xb), ends it (FUN_001441b8: the task's state 4, +0x18 = 0) and a
## changed one asks again; the reset (FUN_00144a58) ends every list light's [C code, B03 0x144228 / 0x144118 / 0x1441b8 /
## 0x144a58].  The new fader's task runs from the next frame.
## Regression: every light of the port's pool with +0xc = 1 got a fader at once, also outside the list and before STG_MDL.
func _fader_own(i: int) -> void:
	var l := lights[i]
	var t := l[0xc]
	if faders.has(i) and (t == 0 or t != l[0xb]):
		faders.erase(i)
		l.encode_u32(0x18, 0)
	if not faders.has(i) and t == 1 and stage_model:
		faders[i] = _fader_new(l)
		l.encode_u32(0x18, 1)
	l[0xb] = t


## The LigtCtrl task (vtable 0x4b1500 [B03]): init FUN_001435d0 (+ FUN_00143700 kinds 2 / 7, FUN_00143a20 kind 6, FUN_00143dd0
## kind 8).  It draws from the port's generators: the game's churn between frames (`03` 4.1) leaves no value to match.
func _fader_new(l: PackedByteArray) -> Dictionary:
	var f := {s98 = rng.pm_float(), s9c = rng.mt_float(), sa0 = 0.0, sa4 = 0.0, sa8 = 0.0, h60 = gv(l, 0xa0),
			p70 = gv(l, 0x90)}
	if kind_of(l) == 8:
		f.sa0 = rng.tt_float()
		f.sa4 = rng.taus_float()
	else:
		f.sa0 = rng.taus_float()
		f.sa4 = rng.mrg_float()
	return f


## The LigtCtrl task's update: FUN_00143760 / FUN_00143ac0 / FUN_00143e58.
func _fader_run(i: int) -> void:
	var l := lights[i]
	var f: Dictionary = faders[i]
	match kind_of(l):
		2, 7:
			_flicker(l, f, false)
		6:
			if not game_paused:
				_flicker(l, f, true)
		8:
			_flicker_point(l, f)


static func _fmod1(x: float) -> float:                   # FUN_0012f688(x, 1)
	if x >= 0.0:
		return x - floorf(x) if x >= 1.0 else x
	x = -x
	return 1.0 - (x - floorf(x)) if x >= 1.0 else 1.0 - x


static func _frac(x: float) -> float:
	return x - float(int(x))


## The flicker's amplitude: every update reads the light's +0x80 (the table's +0x8c) into the task's +0xa8 [C code, B03 0x143760 /
## 0x143ac0 / 0x143e58; C capture light_meteor0324.json: the faders' swings on 0324 follow it, 0.27 .. 0.69].
## Regression: the port took the task's +0x80, the copy of the light's +0x4c the init makes (1.0 on a directional light), so
## 0270's stage light (A 0.24) swung about four times as far as the game's, in pulses of a fraction of a second, and the
## torches (+0x4c 4.5 .. 100 against A 0.1 .. 0.35) flew about.
const AMPLITUDE := 0x80


## FUN_00143760 (kinds 2 / 7) and FUN_00143ac0 (kind 6, through its rest angles and FUN_00143160).
func _flicker(l: PackedByteArray, f: Dictionary, camera: bool) -> void:
	var r50 := gf(l, 0x50)
	var r54 := gf(l, 0x54)
	if not camera:
		l[0xa] = 1
	for o in range(0, 0x14, 4):
		l.encode_u32(0x20 + o, l.decode_u32(0x4c + o))
	sv(l, 0xc8 - 8, Vector4(gf(l, 0x90), gf(l, 0x94), gf(l, 0x98), gf(l, 0x9c)))
	f.sa8 = gf(l, AMPLITUDE)
	f.s98 = _fmod1(float(f.s98) + rng.taus_float() * 0.043478258)
	var x := sin_t(f.s98)
	if camera:
		sf(l, 0x50, _frac(r50 + x * 0.01111111 * float(f.sa8)))
		sf(l, 0x40, hsv_luma(gv(l, 0xa0)))
		f.s9c = _fmod1(float(f.s9c) + rng.mt_float() * 0.111111104)
	else:
		sf(l, 0x24, _frac(r50 + x * 0.02222222 * float(f.sa8)))
		f.s9c = _fmod1(float(f.s9c) + rng.mt_float() * 0.111111104)
		sf(l, 0x40, hsv_luma(gv(l, 0xa0)))
	f.sa0 = _fmod1(float(f.sa0) + rng.mt_float() * 0.5)
	f.sa4 = _fmod1(float(f.sa4) + rng.taus_float() * 0.016666666)
	var s4 := sin_t(float(f.sa0) + float(f.s98))
	var s2 := sin_t(float(f.sa4) + float(f.s9c))
	var f7 := s2 * 0.049999997 * float(f.sa8) + 1.0
	sf(l, 0xd0, fposmod(gf(l, 0xa0), 6.0))
	var sat := (s4 * 0.099999994 * float(f.sa8) + 0.9) if camera else (s4 * 0.14999999 * float(f.sa8) + 0.84999996)
	sf(l, 0xd4, clampf3(gf(l, 0xa4) * sat, 0.0, 1.0))
	sf(l, 0xd8, gf(l, 0xa8) * f7)
	sf(l, 0xdc, gf(l, 0xac))
	var y := (sin_t(f.s9c) + s4 * 0.25 + s2 * 0.25) * float(f.sa8)
	if camera:
		sf(l, 0x54, _frac(r54 + y * 0.041666664))
		l[0xa] = 0
		_update_camera_light(l)
		sf(l, 0x50, _frac(r50))
		sf(l, 0x54, _frac(r54))
	else:
		sf(l, 0x28, _frac(r54 + y * 0.037037034))


## FUN_00143e58 (kind 8): the position wobbles about its rest, the colour pulses.
func _flicker_point(l: PackedByteArray, f: Dictionary) -> void:
	sf(l, 0x40, hsv_luma(f.h60))
	f.s98 = _fmod1(float(f.s98) + rng.taus_float() * 0.090909086)
	f.s9c = _fmod1(float(f.s9c) + rng.mt_float() * 0.19999999)
	f.sa0 = _fmod1(float(f.sa0) + rng.pm_float() * 0.07692307)
	f.sa8 = gf(l, AMPLITUDE)
	var d := dot3(rot3(view, gv(l, 0xb0)), view_dir)
	f.sa8 = float(f.sa8) * ((d + 1.0) * 0.5 + 1.0)
	var up := sin_t(f.s98) * 25.0 * 0.01 * float(f.sa8)
	var k := float(f.sa8) * 0.19999999
	var p70: Vector4 = f.p70
	sf(l, 0xc0, p70.x + sin_t(f.sa0) * k)
	sf(l, 0xc4, p70.y + up)
	sf(l, 0xc8, p70.z + cos_t(f.sa0) * k)
	var w := sin_t(f.s9c) * float(f.sa8)
	var bright := clampf3(w * (0.75 if w < 0.0 else 0.125) + 1.0, 0.0, 8.0)
	var sat := w * (-0.125 if 0.0 < w else -0.5) + sin_t(f.sa0) * 0.049999997 + 1.0
	sf(l, 0xd0, fposmod(gf(l, 0xa0), 6.0))
	sf(l, 0xd4, clampf3(gf(l, 0xa4) * sat, 0.0, 1.0))
	sf(l, 0xd8, gf(l, 0xa8) * bright)
	sf(l, 0xdc, gf(l, 0xac))

## FUN_00143160 (kind 6): the rest angles plus the camera's (bytes +0x4c / +0x4d) or the scene rotation's (+0x5f0 / +0x5f4).
func _update_camera_light(l: PackedByteArray) -> void:
	if l[0xa] != 0:
		return
	var e := cam_pitch if l[0x4c] != 0 else gf(ev, 0x5f0)
	var y := 0.25 - cam_yaw if l[0x4d] != 0 else gf(ev, 0x5f4)
	y += gf(l, 0x54)
	e += gf(l, 0x50)
	l[0xa] = 1
	sf(l, 0x28, y - float(int(y)))
	sf(l, 0x24, e - float(int(e)))


## FUN_00142f68 (kind 9): the direction leans towards the view and dims the channels it is on (+0x74).
func _update_view_light(l: PackedByteArray) -> void:
	var d := dir_of(gf(l, 0x50), gf(l, 0x54))
	l[0xa] = 1
	var s := point(view, sun)
	var q := sub_keep(point(view, d), s)
	q.y = 0.0
	q = norm3(q)
	var c := clampf3(dot3(Vector4(0, 0, -1, 1), q), -1.0, 1.0)   # DAT_004be090: the view's back axis
	if c < 0.0:
		var k := c * 0.1783611
		var y := gf(l, 0x54) + k
		sf(l, 0x78, k)
		sf(l, 0x44, 1.0 - c * 0.19999999)
		sf(l, 0x24, gf(l, 0x50) - float(int(gf(l, 0x50))))
		sf(l, 0x28, y - float(int(y)))
	else:
		sf(l, 0x78, 0.0)
		sf(l, 0x44, 1.0)
		sf(l, 0x28, gf(l, 0x54) - float(int(gf(l, 0x54))))
		sf(l, 0x24, gf(l, 0x50) - float(int(gf(l, 0x50))))
	var add := gf(l, 0x74) * (1.0 - c) * 0.5          # FUN_00148010: onto the channels' levels
	var mask := l.decode_u16(0x8)
	for ch in CHANNELS:
		if mask & (1 << ch):
			sf(ev, LEVELS + 4 * ch, gf(ev, LEVELS + 4 * ch) + add)


## FUN_00142eb8 (kind 10): the partner of a view light (+0x70, light index + 1) mirrored: its yaw turned the other way by
## the lean (+0x78), its elevation, level factor, level, colours and +0xd copied.
func _update_mirror_light(l: PackedByteArray) -> void:
	var pa := gi(l, 0x70) - 1
	if pa < 0:
		return
	var p := lights[pa]
	l[0xa] = 1
	var y := gf(p, 0x54)
	sf(l, 0x54, y - float(int(y)))
	y -= gf(p, 0x78)
	sf(l, 0x28, y - float(int(y)))
	var e := gf(p, 0x24) - float(int(gf(p, 0x24)))
	sf(l, 0x24, e)
	sf(l, 0x50, e)
	sf(l, 0x44, gf(p, 0x44))
	sf(l, 0x40, gf(p, 0x40))
	sv(l, 0xa0, gv(p, 0xa0))
	sv(l, 0xe0, gv(p, 0xe0))
	l[0xd] = 1 if p[0xd] != 0 else 0


## FUN_00147cc0 / FUN_00147d68: accumulate a point into a channel, and its mean.
func add_point(ch: int, p: Vector3) -> void:
	var v := gv(ev, POINTS + 0x10 * ch)
	sv(ev, POINTS + 0x10 * ch, Vector4(v.x + p.x, v.y + p.y, v.z + p.z, v.w + 1.0))
	ev.encode_u32(0x1890, ev.decode_u32(0x1890) | (1 << ch))


func channel_point(ch: int) -> Vector4:
	var v := gv(ev, POINTS + 0x10 * ch)
	if v.w > 1.0:
		var r := Vector4(v.x / v.w, v.y / v.w, v.z / v.w, 1.0)
		sv(ev, CUR_POINT, r)
		return r
	return v


# ------------------------------------------------------------------------------------------------ light weights
## FUN_00145250: kind 7 (spot, FUN_00142528) and kind 8 (point, FUN_00142440) weights at `p`; 1 for the others.
func weight(l: PackedByteArray, p: Vector4) -> float:
	match kind_of(l):
		7:
			var q := p
			if scene_rot != null and scene_inv != null and l.decode_u32(0x48) & 0x400:
				q = point(scene_inv, Vector4(p.x, 0.0, p.z, 1.0))   # (x, 0, z, 1) x M (ctx+0x418), then the cone's frame
			return _spot(gf(l, 0x4c), gv(l, 0x60), gv(l, 0xc0), q)
		8:
			var pos := gv(l, 0xc0)
			if scene_rot != null and l.decode_u32(0x48) & 0x400:  # FUN_00142330: the position through ctx+0x414 (M^-1)
				sf(l, 0xcc, 1.0)
				pos = point(scene_rot, pos)
			var d := pos - p
			var d2 := d.x * d.x + d.y * d.y + d.z * d.z
			var n := norm3(Vector4(d.x, d.y, d.z, 0.0))
			sv(l, 0xb0, Vector4(n.x, n.y, n.z, d.w))
			var a: Vector3 = ATTENUATION[clampi(gi(l, 0x30), 0, 2)]
			return clampf3(gf(l, 0x20) / (a.x * d2 + a.y * sqrt(d2) + a.z), 0.0, 8.0)
	return 1.0


## FUN_00142528: a spot's cone in the ground plane: `prm` = (turn, x scale, z scale, cone), `pos` its position.
static func _spot(reach: float, prm: Vector4, pos: Vector4, p: Vector4) -> float:
	var c := cos_t(-prm.x)
	var s := sin_t(-prm.x)
	# rows of rotY(-turn) x diag(1 / x scale, 1, 1 / z scale) (FUN_001012b0, FUN_00101110)
	var m := PackedFloat32Array([c / prm.y, 0, -s / prm.z, 0, 0, 1, 0, 0, s / prm.y, 0, c / prm.z, 0, 0, 0, 0, 1])
	var t := rot3(m, pos)
	m[12] = -t.x
	m[13] = -t.y
	m[14] = -t.z
	var q := point(m, Vector4(p.x, 0.0, p.z, 1.0))
	var a := atan2_t(q.z, q.x)
	if a < 0.0:
		a += 1.0
	var r := sqrt(q.x * q.x + q.z * q.z)
	var f6 := 1.0
	if prm.w < a:
		var f5 := (1.0 - prm.w) * 0.5
		f5 = absf((prm.w + f5) - a) / f5
		var f4 := minf(f5 * f5 * 0.7 + 0.29999998, 1.0)
		reach *= f4
		f6 = f4
	if reach <= r:
		return maxf(1.0 - (r - reach) / (f6 - reach), 0.0)
	return 1.0


# ------------------------------------------------------------------------------------------------ evaluation
## FUN_00145378 for channel `ch` into its block (ev + 0x910 + 0xc0 ch).
func evaluate(ch: int) -> void:
	var mask := 0x80000000 | (1 << ch)
	var smooth := false                                     # pcStack_f0: FUN_00145340 (lerp) or FUN_00145360 (copy)
	if ev.decode_s16(0x8a) < 0:
		smooth = frame - gi(ev, STAMPS + 4 * ch) <= 6
	ev.encode_s32(STAMPS + 4 * ch, frame)
	var blk := BLOCK + BLOCK_SIZE * ch
	var f30 := gf(ev, 0xcc + 4 * ch)
	var f26 := gf(ev, 0x8c + 4 * ch)
	var f35 := gf(ev, FACTOR_LEVEL + 4 * ch)
	var p := channel_point(ch)
	var list: Array = chans[ch]
	for n in list:
		n.link = null
	# --- every node: colour, levels, the dark (+0xd) lights as shadow entries
	var shadows := []
	var i := 0 if list.size() > 0 else -1
	while i >= 0:
		var n: Dictionary = list[i]
		var l := lights[n.light]
		var nx := next_node(ch, i)
		var f23 := f30
		var f33 := f30
		if l[0x48] == 0:
			f23 = f30 * f26
			f33 = f23
			if int(n.grp) == 2:
				f33 = f23 * 0.25
		n.wc = gf(l, 0x40) * f23
		n.w4 = l.decode_u32(0x34)
		n.col = xyz(gv(l, 0xe0), f23)
		n.grp = gi(l, 0x58)
		if l[0xd] == 0:
			n.w8 = gf(l, 0x40) * f33
		else:
			var w := weight(l, p)
			f33 = gf(l, 0x40) * f33
			n.w8 = f33 * 0.0009765625
			if prio_of(l) == 3 and 0.015625 < f33 and shadows.size() < 16:
				n.col = (n.col as Vector4) * w
				shadows.append({dir = gv(l, 0xb0), col = n.col, grp = n.grp})
		i = nx
	# --- ambient (priority 6) into +0xa0, constant (priority 5) into +0xb0
	var amb_hsv := Vector4.ZERO
	var acc := Vector4.ZERO
	var j := 0 if list.size() > 0 else -1
	while j >= 0 and int(list[j].prio) > 6:
		j = next_node(ch, j)
	var have_amb := false
	if j >= 0:
		if not enabled(lights[list[j].light]):
			j = next_node(ch, j)
		if j >= 0 and int(list[j].prio) == 6:
			have_amb = true
			var l := lights[list[j].light]
			amb_hsv = gv(l, 0xa0)
			acc = list[j].col
			if l[0xd] != 0:
				acc = xyz(acc, -1.0)
			j = next_node(ch, j)
			while j >= 0 and int(list[j].prio) == 6:
				l = lights[list[j].light]
				amb_hsv = gv(l, 0xa0)
				acc = add_keep(acc, list[j].col) if l[0xd] == 0 else sub_keep(acc, list[j].col)
				j = next_node(ch, j)
			acc = max0(acc)
			if acc.x >= 0.0039215684 or acc.y >= 0.0039215684 or acc.z >= 0.0039215684:
				amb_hsv = rgb2hsv(acc)
			else:
				amb_hsv.z = 0.0
			sv(ev, blk + 0xa0, acc)
	_amb_hsv = amb_hsv
	if not have_amb:
		var k := 0 if list.size() > 0 else -1
		while k >= 0 and int(list[k].prio) > 6:
			k = next_node(ch, k)
		sv(ev, blk + 0xa0, Vector4(0.099999994, 0.099999994, 0.099999994, 1.0))
		j = next_node(ch, k) if k >= 0 else -1
	var top := -1                                           # iStack_dc
	var have_const := false
	while j >= 0:
		if int(list[j].prio) < 6:
			if not enabled(lights[list[j].light]):
				j = next_node(ch, j)
			if j >= 0 and prio_of(lights[list[j].light]) == 5:
				have_const = true
				var c: Vector4 = list[j].col
				var cnt := 0
				j = next_node(ch, j)
				while j >= 0 and int(list[j].prio) == 5:
					cnt += 1
					c = add_keep(c, list[j].col)
					j = next_node(ch, j)
				if cnt != 0:
					var r := 1.0 / float(cnt + 1)
					c = Vector4(c.x * r, c.y * r, c.z * r, c.w)
				c = max0(c)
				sv(ev, blk + 0xb0, Vector4(c.x, c.y, c.z, 0.0))
				top = j
			break
		j = j + 1 if j + 1 < list.size() else -1           # the raw link +0x18
	if not have_const:
		sv(ev, blk + 0xb0, Vector4(1.0, 1.0, 1.0, 0.0))
		top = j
	# --- the lights: weight at the point, dimmed by the shadow entries of their group, sorted by weight (+0x3c)
	var head: Variant = null
	var count := 0
	if top >= 0 and int(list[top].prio) > 1:
		head = list[top]
		var k := top
		while true:
			var n: Dictionary = list[k]
			var l := lights[n.light]
			if l[0xd] == 0:
				var w := weight(l, p)
				if not shadows.is_empty():
					var found := false
					var sum := 0.0
					var sacc := Vector4.ZERO
					for e in shadows:
						if int(e.grp) != int(n.grp):
							continue
						var d := gv(l, 0xb0) if kind_of(l) != 9 else dir_of(gf(l, 0x50), gf(l, 0x54))
						var dd := dot3(d, e.dir)
						if 0.0 < dd:
							var t: Vector4 = (e.col as Vector4) * dd
							sacc = sacc + t if found else t
							found = true
							sum += dd
					if found:
						var lum := luma(sacc)
						var f := clampf3(clampf3(sum, 0.0, 1.0) * lum, 0.0, 1.0)
						n.col = (n.col as Vector4) - sacc
						w *= 1.0 - f
						n.col = max0(n.col)
				var w8: float = float(n.w8) * w
				n.w10 = w
				n.w8 = w8
				n.wc = float(n.wc) * w
				if count == 0:
					n.link = null
					head = n
				else:
					var prev: Variant = null
					var m: Variant = head
					var placed := false
					while m != null:
						var f: float = m.w8
						if int(m.flag2) == 0:
							f *= 1.1999999
						if f <= w8:
							if prev == null:
								n.link = m
								head = n
							else:
								n.link = prev.link
								prev.link = n
							placed = true
							break
						prev = m
						m = m.link
					if not placed:
						prev.link = n
						n.link = null
				count += 1
			k = next_node(ch, k)
			if k < 0 or int(list[k].prio) < 2:
				break
	_slots(ch, blk, head, smooth, f35)


## The four diffuse slots (lights grouped by +0x58), the dominant light and shadow, the specular light, the level curves.
func _slots(ch: int, blk: int, head: Variant, smooth: bool, f35: float) -> void:
	var back := Vector4.ZERO                                # uStack_3f0
	var has9 := false                                       # uStack_c8
	var f26 := gf(ev, 0x15c)
	var slot_o := SLOT_STATE + 0x30 * ch
	var cc := 1.0                                           # fStack_cc
	var d0 := 1.0                                           # fStack_d0
	var maxes := [0.0, 0.0, 0.0, 0.0]                        # afStack_3d0: the slots' largest +0x38
	var main_dir := Vector4.ZERO                            # uStack_420
	var f23 := 1.0
	for s in 4:
		var dir_o := blk + 0x10 * (s + 1)
		var col_o := blk + 0x60 + 0x10 * s
		var st := slot_o + 0xc * s                          # {main node, weight, step}
		var f33 := 0.0
		f23 = 1.0
		var no_main := true                                 # iStack_c4
		var adir := Vector4.ZERO                            # uStack_410
		var acol := Vector4.ZERO                            # uStack_400
		var inv := 0.0                                      # fVar30 = 1 / main weight
		if head != null and int(head.prio) > 1:
			var n: Variant = head
			while n != null:
				var l := lights[n.light]
				if int(n.grp) != s:
					n = n.link
				elif l[0xd] != 0:
					n = n.link
				else:
					if kind_of(l) == 9:
						has9 = true
					sv(l, 0xb0, norm3(gv(l, 0xb0)))
					var dl := gv(l, 0xb0)
					f33 = maxf(f33, gf(l, 0x38))
					if not no_main:
						var f29 := clampf3(float(n.wc) * inv, 0.0, 1.0)
						var f27 := dot3(dl, main_dir)
						f23 = (f23 + (1.0 - f29)) * 0.5
						if f27 < 0.0:
							back = add_keep(back, xyz(n.col, -f27 * 0.5 * float(n.wc)))
						else:
							f29 = sin_t(f27 * 0.25) * float(n.w10) * f29
							adir = add_keep(adir, xyz(dl, f29))
							acol = add_keep(acol, xyz(n.col, f29))
							n.flag2 = 1
						n = n.link
					else:
						var prev_main := gi(ev, st)
						var id := int(n.light) + 1                 # a node's identity: its light index + 1
						if prev_main != id:
							ev.encode_s32(st, id)
							sf(ev, st + 8, 0.049999997)
							if l[0x48] == 0:
								sf(ev, st + 4, 0.0)
								if prev_main != 0:
									var pd := dot3(dl, gv(lights[prev_main - 1], 0xb0))
									var f29 := clampf3(gf(l, 0x40) * 0.25 + 1.0, 0.0, 1.5)
									if f29 <= pd + 1.0:
										sf(ev, st + 8, (pd + 1.0) * 0.023958331 + 0.0020833332)
									else:
										sf(ev, st + 4, 0.0)
										sf(ev, st + 8, -0.049999997)
							else:
								sf(ev, st + 4, 1.0)
						main_dir = dl
						no_main = false
						inv = 0.0
						adir = dl
						acol = (n.col as Vector4) * float(n.w10)
						n.flag2 = 0
						if float(n.wc) != 0.0:
							inv = 1.0 / float(n.wc)
						n = n.link
				if n != null and int(n.prio) < 2:
					break
		if no_main:
			main_dir = Vector4(0, -1, 0, 1)
			adir = Vector4(0, -1, 0, 0)
			acol = Vector4.ZERO
		acol = max0(acol)
		adir = norm3(adir)
		var lum := luma(acol)
		adir.w = 0.0
		var f32 := 1.0
		if s < 2:
			f32 = maxf(f23 * f23 * f23, 0.099999994)
			f23 = f32
		var f29 := 1.0
		if smooth:
			f29 = gf(ev, st + 8)
		else:
			sf(ev, st + 8, 1.0)
		var col := gv(ev, col_o)
		if f29 >= 0.0:
			f32 = clampf3(f32 * gf(ev, st + 4), 0.0020833332, 1.0)
			sf(ev, st + 4, clampf3(gf(ev, st + 4) + f29, 0.0, 1.0))
			if f29 < 0.041666664:
				sf(ev, st + 8, f29 + (0.041666664 - f29) * 0.01)
			var t := f32 if smooth else 1.0
			sv(ev, dir_o, lerp4(t, gv(ev, dir_o), adir))
			col = lerp4(t, col, acol)
			if f32 < cc:
				cc = f32
			col.w = lum
		else:
			var f27 := gf(ev, st + 4) - f29
			var cl := luma(col)
			if f27 >= 1.0 or cl <= 0.03125:
				sf(ev, st + 4, 0.0)
				sf(ev, st + 8, 0.020833332)
				col = Vector4(0, 0, 0, 1)
				sv(ev, dir_o, adir)
			else:
				sf(ev, st + 4, f27)
				col = xyz(col, 1.0 - f27 * 0.5)
			col.w = lum
		sv(ev, col_o, col)
		if len3(gv(ev, dir_o)) == 0.0:
			sv(ev, dir_o, Vector4(0.0, 0.0000099999997, 0.0, 0.0))
			sv(ev, col_o, Vector4.ZERO)
		d0 = minf(d0, f23)
		maxes[s] = f33
	_dominant(ch, blk, head, smooth, f35, back, has9, f26, cc, d0, maxes, main_dir)


## The dominant light (+0x1690 + 0x20 ch), the shadow direction (+0x710) and colour (+0x1510).
func _dominant(ch: int, blk: int, head: Variant, smooth: bool, f35: float, back: Vector4, has9: bool, f26: float, cc: float,
		d0: float, maxes: Array, _main_dir: Vector4) -> void:
	var dm := DOM + 0x20 * ch
	var best_w := -999.0
	var best := Vector4.ZERO
	var f23 := -999.0
	var f33 := 0.0
	var all_lights := true                                  # iVar22
	var old_flag := gi(ev, dm + 4)
	var cands := []
	var n: Variant = head
	while n != null and int(n.prio) > 1:
		var l := lights[n.light]
		var f32 := 0.0
		var cand := Vector4.ZERO
		if gf(l, 0x3c) > 0.0:
			var marked := l[0x48] != 0
			match kind_of(l):
				2, 6:
					if all_lights or marked:
						if gi(l, 0x58) == 0:
							cand = gv(l, 0xb0)
							f32 = 1.0
				7, 8:
					if all_lights or marked:
						var f29: float = n.wc
						f32 = 1.0
						if f29 <= 1.0:
							f32 = sin_t(f29 * 0.25 + 0.75) + 1.0
						if 0.0 < f32 and marked and int(n.grp) == 2 and all_lights:
							best_w = -999.0
							all_lights = false
							cands.clear()
							f23 = -999.0
						cand = gv(l, 0xb0)
				9:
					if all_lights or marked:
						f32 = 1.0
						cand = dir_of(gf(l, 0x50), gf(l, 0x54))
						f33 = gf(l, 0x74)
						n.wc = float(n.wc) * 1.5
		if 0.0 < f32 and cands.size() < 32:
			var f29: float = n.wc
			f32 = f29 * gf(l, 0x3c) * f32
			if 0.0 < f32:
				if cands.is_empty():
					_track_dominant(dm, n, l, old_flag)
				cand.w = f32
				cands.append(cand)
				if best_w < f32:
					best = cand
					best_w = f32
					f23 = f29
		n = n.link
	var lv_o := 0x1650 + 4 * ch
	var g := f26
	if not all_lights:
		g = 0.765
		sf(ev, lv_o, 0.0)
	else:
		if old_flag == 0:
			g = 1.0
			if gf(ev, dm + 8) == 0.0 and 0.01 < gf(ev, SHADOW_COL + 0xc + 0x10 * ch):
				sf(ev, dm + 8, -0.5)
				sf(ev, lv_o, 1.0)
		elif d0 < g:
			g = d0
		g = clampf3(g, 0.099999994, 1.0)
		sf(ev, lv_o, clampf3(gf(ev, lv_o) + 0.041666668, 0.0, 1.0))
	g *= gf(ev, dm + 0x14)
	var acc := Vector4.ZERO
	if not cands.is_empty():
		var inv := 1.0 / best_w if 0.0 < best_w else 0.0
		acc = cands[0]
		var up := 0.0 <= best.y
		for k in range(1, cands.size()):
			var c: Vector4 = cands[k]
			c.y = absf(c.y) if up else -absf(c.y)
			var f24: float = c.w * inv
			if f24 < 1.0:
				f24 = (cos_t(f24 * 0.5 - 0.5) + 1.0) * 0.5
			acc = add_keep(acc, xyz(c, f24))
		acc.w = 1.0
	var yaw := atan2_t(-acc.z, -acc.x)
	var el := atan2_t(-acc.y, sqrt(acc.x * acc.x + acc.z * acc.z))
	el = minf(-absf(el), -0.04722222)
	var prev_yaw := gf(ev, dm + 0x10)
	if 0.5 < absf(yaw - prev_yaw):
		var f27 := 1.0 - absf(yaw - prev_yaw)
		if prev_yaw < 0.0:
			yaw = prev_yaw - f27 if 0.0 < yaw else prev_yaw + f27
		else:
			yaw = prev_yaw + f27
	var fade := gf(ev, dm + 8)
	var f24 := sin_t(fade)
	var f28 := f24 + 1.0
	var f34 := gf(ev, 0x170) * f28
	var f27 := g
	if fade != 0.0:
		if -0.25 <= fade:
			sf(ev, dm + 8, clampf3(fade + 0.041666668, -1.0, 0.0))   # [L] the upper bound is a register leftover
			f27 = -f24 + g * f28
		else:
			f27 = 0.0
			sf(ev, dm + 8, fade + 0.02777778)
			if all_lights and -0.25 <= gf(ev, dm + 8):
				sf(ev, dm + 8, 0.0)
				sf(ev, lv_o, 0.0)
	ev.encode_s32(dm + 4, 1 if all_lights else 0)
	if 0.5 < yaw:
		yaw -= 1.0
	elif yaw < -0.5:
		yaw += 1.0
	if not paused:
		sf(ev, dm + 0xc, el)
		sf(ev, dm + 0x10, yaw)
	else:
		el = gf(ev, dm + 0xc)
		yaw = gf(ev, dm + 0x10)
	sf(ev, 0x16c, (sin_t(el) * 0.75 + 1.0) * 1.5999999)
	var sdir := dir_of(el, yaw, false)
	var so := SHADOW_DIR + 0x10 * ch
	sv(ev, so, lerp4(f27, gv(ev, so), sdir) if smooth else sdir)
	var neg := Vector4(-sdir.x, -sdir.y, -sdir.z, 0.0)
	sf(ev, 0x160, 0.0)
	var vd := clampf3(dot3(view_dir, rot3(view, neg)), -0.95, 1.0)
	sf(ev, dm + 0x1c, vd)
	var f29 := 0.84999996 - vd * 0.74999994 * vd if vd < 0.0 else 0.84999996
	f29 = clampf3((-0.14999999 - sdir.y) * 0.58823526 + f29, 0.0, 0.9)
	if ch > 0 and gf(ev, 0x164) < f29:
		sf(ev, 0x164, f29)
	sf(ev, 0x168, gf(ev, 0x164) - gf(ev, 0x160))
	var f23s := _shadow_colour(ch, f33, f23, all_lights, f35, f34, g, smooth)
	_specular(ch, blk, neg, el, yaw, g, smooth, f35, f23s, back, has9, cc, maxes)


## The first candidate of a frame: which light is dominant and how fast its shadow fades in (+0x1690..+0x16a8).
func _track_dominant(dm: int, n: Dictionary, l: PackedByteArray, old_flag: int) -> void:
	var id := int(n.light) + 1
	var prev := gi(ev, dm)
	var f27 := 0.0
	if prev == id:
		f27 = gf(ev, dm + 0x14)
	else:
		var pl: Variant = lights[prev - 1] if prev > 0 else null
		var b := (1 if l[0x48] != 0 else 0) | (2 if pl != null and pl[0x48] != 0 else 0)
		sf(ev, dm + 0x18, 0.0555555522)
		match b:
			1:
				if gf(ev, dm + 8) == 0.0 and old_flag != 0:
					sf(ev, dm + 8, -0.5)
				f27 = 1.0
				sf(ev, dm + 0x14, 1.0)
				ev.encode_s32(dm, id)
			0:
				sf(ev, dm + 0x14, 0.0)
				if pl != null:
					var d := dot3(gv(l, 0xb0), gv(pl, 0xb0))
					sf(ev, dm + 0x18, (d + 1.0) * 0.022916665 + 0.0041666664)
				f27 = 0.0
				ev.encode_s32(dm, id)
			2:
				f27 = 1.0
				sf(ev, dm + 0x14, 1.0)
				ev.encode_s32(dm, id)
			3:
				var f24 := gf(ev, dm + 0x14)
				if 0.5 < f24:
					sf(ev, dm + 0x14, 0.5)
					f27 = 0.5
				else:
					f27 = f24
				ev.encode_s32(dm, id)
	sf(ev, dm + 0x14, clampf3(f27 + gf(ev, dm + 0x18), 0.0, 1.0))


func _shadow_colour(ch: int, f33: float, f23: float, all_lights: bool, f35: float, f34: float, g: float, smooth: bool) -> float:
	var amb := _amb_hsv
	amb.z = clampf3(amb.z + f33, 0.0, 0.19999999)
	var c := hsv2rgb_clamped(amb)
	c = Vector4(c.x * 0.79999995, c.y * 0.79999995, c.z * 0.79999995, c.w)
	var mn := minf(minf(c.x, c.y), c.z)
	var f := clampf3(f23, 0.0, 2.0)
	if not all_lights:
		f = clampf3(f * 8.0, 0.0, 1.0)
	else:
		f *= gf(ev, 0x1650 + 4 * ch)
	var x := f * 4.0
	var i := clampi(int(x), 0, 8)
	var fr := x - float(i)
	var k: float = SHADOW_CURVE[i + 1] * fr + SHADOW_CURVE[i] * (1.0 - fr)
	if f35 < 1.0:
		k = 0.0 if f35 == 0.0 else k * pow(f35, 1.5)
	var sc := Vector4(c.x - mn, c.y - mn, c.z - mn, k * f34)
	var so := SHADOW_COL + 0x10 * ch
	sv(ev, so, lerp4(g, gv(ev, so), sc) if smooth else sc)
	return f


## The specular (A-SPEC, priority 1) light, the ambient's level and view corrections and the level curves of +0x10c.
func _specular(ch: int, blk: int, neg: Vector4, el: float, yaw: float, g: float, smooth: bool, f35: float, f23: float,
		back: Vector4, has9: bool, cc: float, maxes: Array) -> void:
	var list: Array = chans[ch]
	var lvl := gf(ev, LEVELS + 4 * ch)
	var sp := 0 if list.size() > 0 else -1
	while sp >= 0 and prio_of(lights[list[sp].light]) >= 2:
		sp = next_node(ch, sp)
	if sp >= 0:
		var l := lights[list[sp].light]
		if gi(l, 0x2c) == 0:
			sf(l, 0x20, gf(l, 0x4c))
			var mode := (l.decode_u32(0x48) >> 8) & 3
			sv(l, 0xb0, norm3(gv(l, 0xb0)) if mode == 2 else dir_of(gf(l, 0x24), gf(l, 0x28)))
			sv(ev, blk, gv(l, 0xb0))
			sv(ev, blk + 0x50, gv(l, 0xe0) * gf(l, 0x20))
		else:
			var sunv := point(view, sun)
			var v := sub_keep(point(view, Vector4(neg.x, neg.y, neg.z, 1.0)), sunv)
			v.y = 0.0
			v = norm3(v)
			var f24 := clampf3(dot3(Vector4(0, 0, 1, 1), v), -1.0, 1.0)
			var f27 := minf(g, 0.39999998)
			var e := el
			var y := yaw
			var f29 := gf(l, 0x4c)
			if 0.0 < f24:
				e *= clampf3(1.0 - (f24 + f24), 0.049999997, 1.0)
				y += clampf3(f24, 0.0, 0.19999999)
				var d := dir_of(e, y)
				neg = Vector4(-d.x, -d.y, -d.z, 0.0)
				sf(l, 0x6c, f24)
				f29 = gf(l, 0x4c) * (f24 * 0.25 + 1.0)
			sf(l, 0x20, f29)
			sf(l, 0x64, y)
			sf(l, 0x60, e)
			sv(l, 0x90, neg)
			var f30 := clampf3((dot3(gv(l, 0xb0), neg) + 1.0) * 0.6666666, 0.0, 1.0)   # [L] the upper bound is a register leftover
			if len3(gv(l, 0xb0)) < 0.00001:
				sv(l, 0xb0, neg)
			var b0 := norm3(lerp4(f27, gv(l, 0xb0), neg) if smooth else neg)
			sv(l, 0xb0, b0)
			sv(ev, blk, b0)
			var c0 := gv(ev, blk + 0x60)
			var c2 := gv(ev, blk + 0x80)
			var l0 := luma(c0) * float(maxes[0])
			var l2 := luma(c2) * float(maxes[2])
			var sc := c0
			var f32 := l0
			var gg := f27
			if l0 < l2:
				sc = c2
				f32 = l2
				gg = maxf(g, f27)
			if 1.0 < f32:
				f32 = clampf3(f32, 1.0, 9.0)
				var h := rgb2hsv(sc)
				h.y *= 1.0 - (f32 - 1.0) * 0.125
				sc = hsv2rgb_clamped(h)
			if f35 < 1.0 and (absf(sc.x - sc.y) > 0.0039999997 or absf(sc.x - sc.z) > 0.0039999997):
				var h := rgb2hsv(sc)
				h.y = clampf3(h.y * (2.0 - minf(f35, 1.0)), 0.0, 1.0)
				sc = hsv2rgb_clamped(h)
			sc = sc * (gf(l, 0x20) * f30)
			var so := SPEC_STATE + 0x10 * ch
			var spec := lerp4(gg, gv(ev, so), sc) if smooth else sc
			sv(ev, blk + 0x50, spec)
			sv(ev, so, spec)
			sv(l, 0xe0, Vector4(sc.x, sc.y, sc.z, 1.0))
		sf(ev, blk + 0xc, 0.0)
		sf(ev, blk + 0x5c, 0.0)
	if lvl != 1.0:
		var h := _amb_hsv
		h.z = h.z + lvl - 1.0
		sv(ev, blk + 0xa0, hsv2rgb(h))
	var amb := gv(ev, blk + 0xa0)
	var target := amb + back
	amb = lerp4(cc, amb, target) if smooth else target
	sv(ev, blk + 0xa0, amb)
	var p := channel_point(ch)
	var cam_d := Vector3(p.x - cam_pos.x, p.y - cam_pos.y, p.z - cam_pos.z).length()
	if ev.decode_u32(0x154) & (1 << ch):
		var a2 := Vector4.ZERO
		for k in 4:
			var f := dot3(xform(view, gv(ev, blk + 0x10 * (k + 1))), view_dir)
			if 0.0 < 1.0 - f:
				a2 = a2 + gv(ev, blk + 0x60 + 0x10 * k) * (1.0 - f)
		a2 = a2 * 0.5
		a2.w = 1.0
		var la := luma(a2)
		if cam_d < 2.0:
			var tv := rot3(view, neg)
			tv.w = 1.0
			var f33 := dot3(tv, view_dir)
			f33 = sin_t((f33 + 1.0) * 0.16666666) * 0.16 + 0.049999997 if f33 < 0.5 else 0.21
			f33 = pow(f33, 0.88) if f33 != 0.0 else 0.0
			var f32 := luma(amb)
			if 0.9 < cam_d:
				f33 *= 1.0 - (cam_d - 0.9) * 0.9090909
			if 0.0 < f32:
				var h := rgb2hsv(amb)
				h.z *= la * f33 / f32 + 1.0
				h.y *= 1.0 - (f33 + f33)
				sv(ev, blk + 0xa0, hsv2rgb(h))
			else:
				var f := la * f33
				sv(ev, blk + 0xa0, Vector4(f, f, f, amb.w))
			for k in 2:
				var h := rgb2hsv(gv(ev, blk + 0x60 + 0x10 * k))
				h.z *= 1.0 - f33
				sv(ev, blk + 0x60 + 0x10 * k, hsv2rgb(h))
	_curves(blk, f35, f23, cam_d, has9)
	for k in 5:
		sv(ev, blk + 0x10 * k, norm3(gv(ev, blk + 0x10 * k)))
	for o in [0x6c, 0x9c, 0x8c, 0x7c]:
		sf(ev, blk + o, 0.0)


## The level curves of the channel's +0x10c factor (dimming below 0.99, brightening above 1.01).
func _curves(blk: int, f35: float, f23: float, cam_d: float, has9: bool) -> void:
	if f35 < 0.98999995:
		f35 *= 1.010101
		if 1.0 < f23:
			if f35 < 0.5:
				f35 /= f23
			else:
				f35 = 0.5 / f23 + (1.0 - 0.5 / f23) * sin_t((f35 - 0.5) * 0.5)
		var d := clampf3(cam_d, 3.0, 8.0)
		var k := 0.0 if f35 == 0.0 else pow(f35, (d - 3.0) * 0.19999999 + 1.0)
		_scale(blk + 0x60, k)
		if has9:
			_scale(blk + 0x70, k)
		var u := sin_t(k * 0.25 + 0.75)
		_scale(blk + 0x50, 0.0 if u + 1.0 == 0.0 else pow(u + 1.0, 1.75))
		if f35 < 0.5:
			var u2 := sin_t(f35 * 0.5)
			if not has9:
				_scale(blk + 0x70, u2)
			_scale(blk + 0x80, u2)
			_scale(blk + 0x90, u2)
			_scale(blk + 0xb0, u2)
		var s := sin_t(f35 * 1.25)
		_scale(blk + 0xa0, s if f35 * 1.25 <= 0.25 else (1.0 - s) * 0.14999999 + 1.0)
	elif 1.01 < f35:
		f35 = minf(f35, 2.0)
		var t := (f35 * 0.990099 - 1.0) * 0.25
		_scale(blk + 0x50, sin_t(t) + 1.0)
		var k := sin_t(t + 0.75) + 2.0
		_scale(blk + 0x60, k)
		if has9:
			_scale(blk + 0x70, k)
		var m := (0.0 if k - 1.0 == 0.0 else pow(k - 1.0, 3.0)) + 1.0
		if not has9:
			_scale(blk + 0x70, m)
		_scale(blk + 0x80, m)
		_scale(blk + 0x90, m)
		_scale(blk + 0xb0, m)
		_scale(blk + 0xa0, m)


func _scale(o: int, k: float) -> void:
	sv(ev, o, xyz(gv(ev, o), k))


## One frame: the scene's light tasks, the light updates, then every channel marked in +0x1890 (FUN_00147e70), then what
## sc3_frame resets after the draws: the marks, the levels (1), the points (FUN_00145190) and the view-correction marks (+0x154).
func step() -> void:
	frame += 1
	for t in tasks.duplicate():
		t.step(self)
	update_lights()
	var m := ev.decode_u32(0x1890) & 0xffff
	for ch in CHANNELS:
		if m & (1 << ch):
			evaluate(ch)
	ev.encode_u32(0x1890, 0x80000000)
	for ch in CHANNELS:
		sf(ev, LEVELS + 4 * ch, 1.0)
		sv(ev, POINTS + 0x10 * ch, Vector4.ZERO)
	ev.encode_u32(0x154, 0)


## FUN_00148080: a model drawn by FUN_00115d70 (the fighters) marks its channel for the view correction of the evaluation
## (the ambient lifted and the first two diffuse colours dimmed when the camera is within 2 of the channel point).
func mark_view(ch: int) -> void:
	ev.encode_u32(0x154, ev.decode_u32(0x154) | (1 << ch))


## The block of channel `ch` as {dirs: [5 x Vector3], cols: [5 x Color], ambient, constant}.
func block(ch: int) -> Dictionary:
	var b := BLOCK + BLOCK_SIZE * ch
	var dirs := []
	var cols := []
	for k in 5:
		var d := gv(ev, b + 0x10 * k)
		var c := gv(ev, b + 0x50 + 0x10 * k)
		dirs.append(Vector3(d.x, d.y, d.z))
		cols.append(Color(c.x, c.y, c.z))
	var a := gv(ev, b + 0xa0)
	var k := gv(ev, b + 0xb0)
	return {dirs = dirs, cols = cols, ambient = Color(a.x, a.y, a.z), constant = Color(k.x, k.y, k.z), fog = fog()}



## FUN_00115b08: the brightness the stage model's draw queues for its channel 0 (render-context entry 8, clamped 0 .. 1 there):
## sin(+0x10c / 4) x +0x8c x +0xcc (sin in turns; the fighters' curve is FighterLight.brightness).  It scales the ambient of
## every op 0xb and the constant colour of the env passes.  Regression: the port held it at 1, so an effect's dimming left the
## layers without diffuse lights at full brightness (0372's tents and sky, 1.2 x the game's).
func stage_brightness() -> float:
	return clampf(sin(gf(ev, 0x10c) * 0.25 * TAU) * gf(ev, 0x8c) * gf(ev, 0xcc), 0.0, 1.0)


## FUN_00252158: the table's fog (GsFog) into the evaluator: +0x540 its colour's HSV, +0x5c on, +0x60 near, +0x64 far, the colour's
## shares at the far and near distance as 0 .. 255 (+0x68, +0x6c) and 0 .. 1 (+0x80, +0x84).
func _load_fog(t: PackedByteArray) -> void:
	for o in 0x10:
		ev[0x540 + o] = t[4 + o]
	var near := gf(t, 0x14)
	var far := gf(t, 0x18)
	var on: bool = t.decode_u16(2) != 0 and (near >= GsFog.TABLE_MIN or far >= GsFog.TABLE_MIN)
	ev.encode_u32(0x5c, int(on))
	if not on:
		return
	sf(ev, 0x60, clampf3(near, GsFog.NEAR_MIN, GsFog.FAR_MAX))
	sf(ev, 0x64, clampf3(far, GsFog.NEAR_MIN, GsFog.FAR_MAX))
	for i in 2:
		var share := clampf3(gf(t, 0x1c + 4 * i), 0.0, 1.0)
		sf(ev, 0x80 + 4 * i, share)
		sf(ev, 0x68 + 4 * i, share * 255.0)


## FUN_00147df0: the frame's fog (GsFog.OFF without): its colour x channel 0's factors +0x8c / +0xcc, as FOGCOL holds it (whole
## 255ths, FUN_0010a940; render context entry type 5 caps it at 1), and `span` = near, far, F_near / 255, F_far / 255.
func fog() -> Dictionary:
	if ev.decode_u32(0x5c) == 0:
		return GsFog.OFF
	var c := hsv2rgb(gv(ev, 0x540)) * (gf(ev, 0x8c) * gf(ev, 0xcc))
	return {colour = Vector3(floorf(minf(c.x, 1.0) * 255.0), floorf(minf(c.y, 1.0) * 255.0), floorf(minf(c.z, 1.0) * 255.0)) / 255.0,
			span = Vector4(gf(ev, 0x60), gf(ev, 0x64), gf(ev, 0x6c) / 255.0, gf(ev, 0x68) / 255.0)}
