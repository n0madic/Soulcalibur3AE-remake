class_name HallReverb
extends RefCounted
## The SPU2's reverb with the sound library's Hall preset, which the game's bus 1 feeds (docs/05-rendering-audio-ui.md 5.1 "The
## voices"): the arithmetic alone, a block of frames in, as many wet frames out (engine/hall_room.gd plays it).
## Each channel runs through two one-pole filters that feed back half of their output, inverted, 170 ms later: one its own (the same
## side), one the other channel's (the cross side); four taps of the two are summed, the first 41 ms after the sound, and pass two
## all-pass filters.  The chip runs it at 24 kHz, half its output's rate, between two 39-tap half-band filters, and holds every
## stored value to 16 bits: 1.0 here is that top.  At another rate the delays keep their times and the filters their pole.
## Checked in the game's own sound memory [C state]: in 145 save states the newest frames of every line follow from the older ones
## by these taps, delays and volumes within 4 of 32768, and the lines' place moves 24,000 frames a second (tools/spu_state.py).

## The preset's registers as the PlayStation's sound hardware documentation lists them (psx-spx, "SPU Reverb Examples", Hall) [C code:
## the library module the game loads holds the same 32 words]: delays in units of 4 frames, volumes in 1 / 0x8000.
const PRESET: Array[int] = [0x01a5, 0x0139, 0x6000, 0x5000, 0x4c00, 0xb800, 0xbc00, 0xc000, 0x6000, 0x5c00, 0x15ba, 0x11bb, 0x14c2,
		0x10bd, 0x11bc, 0x0dc1, 0x11c0, 0x0dc3, 0x0dc0, 0x09c1, 0x0bc4, 0x07c1, 0x0a00, 0x06cd, 0x09c2, 0x05c1, 0x05c0, 0x041a,
		0x0274, 0x013a, 0x8000, 0x8000]
## Its registers by name (psx-spx): the all-passes' delays, the volumes (filter, taps 1 .. 4, feedback, all-passes), then the places.
enum { APF1, APF2, V_IIR, V_COMB1, V_COMB2, V_COMB3, V_COMB4, V_WALL, V_APF1, V_APF2, L_SAME, R_SAME, L_COMB1, R_COMB1, L_COMB2,
		R_COMB2, DL_SAME, DR_SAME, L_DIFF, R_DIFF, L_COMB3, R_COMB3, L_COMB4, R_COMB4, DL_DIFF, DR_DIFF, L_APF1, R_APF1, L_APF2,
		R_APF2, V_LIN, V_RIN }
const RATE := 24000.0
## The half-band filter (psx-spx, "Reverb Buffer Resampling"): the middle tap 0x4000, these on both sides of it at the odd distances.
const HALF_BAND: Array[int] = [0x2806, -0xb90, 0x534, -0x268, 0x10a, -0x67, 0x23, -0x0a, 0x02, -0x01]
const SPAN := 38                          # frames of the full rate before the newest one that it reads
const LATE := SPAN - 1                    # frames of the full rate that both filters delay a sound by
const UNIT := 4                           # frames of a place
const FIRST_ECHO := (0x15ba - 0x14c2) * UNIT / RATE      # s: the left channel's first tap, the earliest of all
const TAIL := 2.0                         # s: 60 dB below its start by then
const BLOCK := 512                        # wet frames at once at most

var rate: float                           # the network's frames a second, half of the frames in and out
var _tap := PackedFloat32Array()          # HALF_BAND in 1
var _in: PackedVector2Array               # the newest SPAN frames in
var _wet: PackedVector2Array              # the network's newest SPAN / 2 frames
var _lead: int                            # frames the wet sound comes early
var _pole: float                          # what the filters keep of themselves a frame
var _back := PackedInt32Array()           # the feedbacks' delays: left and right same, the cross ones read from right and left
var _taps := PackedInt32Array()           # the combs': left 1 .. 4, right 1 .. 4
var _apf := PackedInt32Array()            # the all-passes'
var _held: int                            # frames of history each line keeps
var _sl: PackedFloat32Array               # the lines: the same-side filters, the cross ones, the all-passes'
var _sr: PackedFloat32Array
var _dl: PackedFloat32Array
var _dr: PackedFloat32Array
var _a1l: PackedFloat32Array
var _a1r: PackedFloat32Array
var _a2l: PackedFloat32Array
var _a2r: PackedFloat32Array


## For sound of `frames_per_second`; the wet sound `lead` seconds early (at most FIRST_ECHO): the time its way to the speaker takes.
func _init(frames_per_second := 2.0 * RATE, lead := 0.0) -> void:
	rate = frames_per_second / 2.0
	for t in HALF_BAND:
		_tap.append(t / 32768.0)
	_lead = roundi(clampf(lead, 0.0, FIRST_ECHO) * rate)
	_pole = pow(1.0 - volume(V_IIR), RATE / rate)
	_back = [_between(L_SAME, DL_SAME), _between(R_SAME, DR_SAME), _between(R_DIFF, DR_DIFF), _between(L_DIFF, DL_DIFF)]
	_taps = [_between(L_SAME, L_COMB1), _between(L_SAME, L_COMB2), _between(L_DIFF, L_COMB3), _between(L_DIFF, L_COMB4),
			_between(R_SAME, R_COMB1), _between(R_SAME, R_COMB2), _between(R_DIFF, R_COMB3), _between(R_DIFF, R_COMB4)]
	for k in _taps.size():
		_taps[k] = maxi(_taps[k] - _lead, 0)
	_apf = [_frames(PRESET[APF1]), _frames(PRESET[APF2])]
	for d: int in Array(_back) + Array(_taps) + Array(_apf):
		_held = maxi(_held, d)
	clear()


## A register's volume, 1 = 0x8000.
static func volume(reg: int) -> float:
	var v := PRESET[reg]
	return (v - 0x10000 if v >= 0x8000 else v) / 32768.0


func _frames(units: int) -> int:
	return roundi(units * UNIT * rate / RATE)


## The delay between the place a line is written at and one it is read at.
func _between(written: int, read: int) -> int:
	return _frames(PRESET[written] - PRESET[read])


## Silence in every line.
func clear() -> void:
	_in = PackedVector2Array()
	_in.resize(SPAN)
	_wet = PackedVector2Array()
	_wet.resize(SPAN / 2)
	var line := PackedFloat32Array()
	line.resize(_held)
	line.fill(0.0)
	_sl = line
	_sr = line.duplicate()
	_dl = line.duplicate()
	_dr = line.duplicate()
	_a1l = line.duplicate()
	_a1r = line.duplicate()
	_a2l = line.duplicate()
	_a2r = line.duplicate()


## The wet frames of the frames `dry`, an even number of them.
func process(dry: PackedVector2Array) -> PackedVector2Array:
	assert(dry.size() % 2 == 0)
	var out := PackedVector2Array()
	for at in range(0, dry.size(), 2 * BLOCK):
		out.append_array(_double(network(_halve(dry.slice(at, at + 2 * BLOCK)))))
	return out


## The frames at half the rate through the half-band filter.
func _halve(dry: PackedVector2Array) -> PackedVector2Array:
	var x := _in + dry
	_in = x.slice(-SPAN)
	var out := PackedVector2Array()
	out.resize(dry.size() / 2)
	var top := Vector2.ONE
	var h0 := _tap[0]
	var h1 := _tap[1]
	var h2 := _tap[2]
	var h3 := _tap[3]
	var h4 := _tap[4]
	var h5 := _tap[5]
	var h6 := _tap[6]
	var h7 := _tap[7]
	var h8 := _tap[8]
	var h9 := _tap[9]
	var j := SPAN / 2 + 1
	for i in out.size():
		out[i] = (x[j] * 0.5 + (x[j - 1] + x[j + 1]) * h0 + (x[j - 3] + x[j + 3]) * h1 + (x[j - 5] + x[j + 5]) * h2
				+ (x[j - 7] + x[j + 7]) * h3 + (x[j - 9] + x[j + 9]) * h4 + (x[j - 11] + x[j + 11]) * h5 + (x[j - 13] + x[j + 13]) * h6
				+ (x[j - 15] + x[j + 15]) * h7 + (x[j - 17] + x[j + 17]) * h8 + (x[j - 19] + x[j + 19]) * h9).clamp(-top, top)
		j += 2
	return out


## The network's frames at the full rate: silent frames between them, the same filter twice as loud.
func _double(wet: PackedVector2Array) -> PackedVector2Array:
	var w := _wet + wet
	_wet = w.slice(-SPAN / 2)
	var out := PackedVector2Array()
	out.resize(wet.size() * 2)
	var top := Vector2.ONE
	var h0 := 2.0 * _tap[0]
	var h1 := 2.0 * _tap[1]
	var h2 := 2.0 * _tap[2]
	var h3 := 2.0 * _tap[3]
	var h4 := 2.0 * _tap[4]
	var h5 := 2.0 * _tap[5]
	var h6 := 2.0 * _tap[6]
	var h7 := 2.0 * _tap[7]
	var h8 := 2.0 * _tap[8]
	var h9 := 2.0 * _tap[9]
	var n := SPAN / 4 + 1
	for i in wet.size():
		out[2 * i] = ((w[n] + w[n - 1]) * h0 + (w[n + 1] + w[n - 2]) * h1 + (w[n + 2] + w[n - 3]) * h2 + (w[n + 3] + w[n - 4]) * h3
				+ (w[n + 4] + w[n - 5]) * h4 + (w[n + 5] + w[n - 6]) * h5 + (w[n + 6] + w[n - 7]) * h6 + (w[n + 7] + w[n - 8]) * h7
				+ (w[n + 8] + w[n - 9]) * h8 + (w[n + 9] + w[n - 10]) * h9).clamp(-top, top)
		out[2 * i + 1] = w[n]
		n += 1
	return out


## The reverb itself, at `rate`.
func network(dry: PackedVector2Array) -> PackedVector2Array:
	var count := dry.size()
	var out := PackedVector2Array()
	out.resize(count)
	# each line: its history, then the block's frames; the arrays are locals as every access of a member costs a look-up
	var h := _held
	var sl := _sl
	var sr := _sr
	var dl := _dl
	var dr := _dr
	var a1l := _a1l
	var a1r := _a1r
	var a2l := _a2l
	var a2r := _a2r
	for line: PackedFloat32Array in [sl, sr, dl, dr, a1l, a1r, a2l, a2r]:
		line.resize(h + count)
	var in_l := volume(V_LIN)
	var in_r := volume(V_RIN)
	var pole := _pole
	var iir := 1.0 - pole
	var wall := volume(V_WALL)
	var c1 := volume(V_COMB1)
	var c2 := volume(V_COMB2)
	var c3 := volume(V_COMB3)
	var c4 := volume(V_COMB4)
	var g1 := volume(V_APF1)
	var g2 := volume(V_APF2)
	var b0 := h - _back[0]
	var b1 := h - _back[1]
	var b2 := h - _back[2]
	var b3 := h - _back[3]
	var l1 := h - _taps[0]
	var l2 := h - _taps[1]
	var l3 := h - _taps[2]
	var l4 := h - _taps[3]
	var r1 := h - _taps[4]
	var r2 := h - _taps[5]
	var r3 := h - _taps[6]
	var r4 := h - _taps[7]
	var p1 := h - _apf[0]
	var p2 := h - _apf[1]
	var fsl := sl[h - 1]
	var fsr := sr[h - 1]
	var fdl := dl[h - 1]
	var fdr := dr[h - 1]
	for i in count:
		var x := dry[i]
		var xl := x.x * in_l
		var xr := x.y * in_r
		fsl = clampf((xl + sl[b0 + i] * wall) * iir + fsl * pole, -1.0, 1.0)
		fsr = clampf((xr + sr[b1 + i] * wall) * iir + fsr * pole, -1.0, 1.0)
		fdl = clampf((xl + dr[b2 + i] * wall) * iir + fdl * pole, -1.0, 1.0)
		fdr = clampf((xr + dl[b3 + i] * wall) * iir + fdr * pole, -1.0, 1.0)
		var n := h + i
		sl[n] = fsl
		sr[n] = fsr
		dl[n] = fdl
		dr[n] = fdr
		var t := a1l[p1 + i]
		var v := clampf(sl[l1 + i] * c1 + sl[l2 + i] * c2 + dl[l3 + i] * c3 + dl[l4 + i] * c4 - t * g1, -1.0, 1.0)
		a1l[n] = v
		v = v * g1 + t
		t = a2l[p2 + i]
		v = clampf(v - t * g2, -1.0, 1.0)
		a2l[n] = v
		var wl := v * g2 + t
		t = a1r[p1 + i]
		v = clampf(sr[r1 + i] * c1 + sr[r2 + i] * c2 + dr[r3 + i] * c3 + dr[r4 + i] * c4 - t * g1, -1.0, 1.0)
		a1r[n] = v
		v = v * g1 + t
		t = a2r[p2 + i]
		v = clampf(v - t * g2, -1.0, 1.0)
		a2r[n] = v
		out[i] = Vector2(clampf(wl, -1.0, 1.0), clampf(v * g2 + t, -1.0, 1.0))
	_sl = sl.slice(count)
	_sr = sr.slice(count)
	_dl = dl.slice(count)
	_dr = dr.slice(count)
	_a1l = a1l.slice(count)
	_a1r = a1r.slice(count)
	_a2l = a2l.slice(count)
	_a2r = a2r.slice(count)
	return out
