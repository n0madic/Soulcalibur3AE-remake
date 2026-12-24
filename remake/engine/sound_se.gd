class_name SoundSE
extends RefCounted
## The sound effects: a port of the table path of the SE request FUN_0027b4b0 and of the stage-bank request FUN_0027c3f0
## (A10 addresses; docs/05-rendering-audio-ui.md 5.3) on the banks of tools/se_export.py (assets/sounds: the decoded SPU2
## samples `se_*.pcm` with their index `se_*.json`, the SE table `se_table.json` = a2/0005 chunk 14, the volume table `vol_table.json` = its chunk 13).
## An SE id < 0x10e is a line of the table {bank, sub, index}: bank 0 the global container a2/0001 (`se_global`, sub-bank
## `sub`), bank 1 the weapon bank of the requesting side (banks 1 / 2 of the engine; WEAP chunk 5, the fighter glb's
## `extras.sc3_sound.weapon`), bank 3 the stage bank (a4 chunk 10, the stage glb's `extras.sc3_sound.bank`), where an index
## below 0xbe moves by 19 x the surface class under the fighter (FUN_0027e5d8: DAT_00425d20[side]); bank 0 sub 1 index 0x2c
## is silent.  Some ids are remapped first by the fighter's / the opponent's attack (request()).  A fighter's own bank (CHAR
## chunk 2, the engine's bank 0 sub-bank 6 + slot, `extras.sc3_sound.char`) is not in the table: code asks its entries (char_request).
## The sample plays at the entry's rate (pitch word x 48000 / 4096) and loops from the block flagged loop start when its last
## block ends a loop.  A request is a dictionary {stream, bank, sub, index, bus, entry_group, own, se, file, file_sub} of its entry (`_entry`:
## `own` the entry's fields for VoiceMix: level, pan, cents, priority, partner ...), with the key-on's own `volume`, `pan` (0 the
## entry's), `pitch`, `group` (-1 the entry's) and `delay` in frames (FUN_00274f08's +0x10 .. +0x1a, +0xc) where it names them.

const DIR := "res://assets/sounds/"
const TABLE_IDS := 0x10e
const STAGE_SURFACE_SOUNDS := 0xbe       # FUN_0027e5d8: stage-bank indices below it depend on the surface
const SURFACE_STRIDE := 0x13
const SOUND_BREAK := 0x10                  # FUN_0027c338's sounds of a class: breakable pieces, ...
const SOUND_CRACK := 0x11                  # ... a wall's crack, ...
const SOUND_WALL := 0x12                   # ... a wall hit
# FUN_0027b4b0's remap tables (A10 data; B03 - 0x600)
const HIT_FIXED := {0x6d: 117, 0x6e: 120, 0x71: 5, 0x72: 2, 0x73: 8}              # DAT_004648d4 + 6 id
const HIT_BY_SPAN := [[118, 117, 116], [121, 120, 119], [118, 117, 116], [121, 120, 119], [6, 5, 4], [3, 2, 1], [9, 8, 7]]   # DAT_00464b60
const HIT_BY_CLASS := [[126, 124, 123, 15, 125, 127], [131, 129, 128, 15, 130, 132], [141, 139, 138, 15, 140, 142],
		[136, 134, 133, 15, 135, 137], [13, 11, 10, 10, 12, 14], [18, 16, 15, 15, 17, 19], [23, 21, 21, 20, 22, 24]]   # DAT_00464b08
const HIT_8F := [[151, 149, 148, 25, 150], [155, 153, 152, 25, 154], [151, 149, 148, 25, 150], [155, 153, 152, 25, 154],
		[25, 25, 25, 25, 25], [25, 25, 25, 25, 25], [25, 25, 25, 25, 25]]                # DAT_00464bb0
const LAYER_8F := [144, 146, 144, 146, 144, 146, 144, 146, 145, 147, 145, 147, 145, 147]   # DAT_00464b90
const FID_LAYER := [0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0]   # DAT_00464bf8
const GLOBAL := "se_global"
const BANK_STAGE := 3
const TRIPLE_PANS := [-64, 64]          # 0x7a's side layers (0xffc0 / 0x40) at 0.8 volume
const TRIPLE_SIDE := 0.79999995
const TRIPLE_DELAY := [0, 2]             # ... the second one 2 frames later (the request's +0xc)
const TRIPLE_STRONG := 0x20
const TRIPLE_MID := 0x1f
const POS_VOLUME := 3.0                  # FUN_0027c460: volume 3 / sqrt(distance)
const POS_PITCH := 0.099999994
const POS_PAN_WRAP := 0x40
const POS_NEAR := 1e-6                  # the port's guard against a zero distance
const RELEASE := 170.0                  # ms a stopped voice fades (tools/se_export.py RELEASE, the entries without `release`)
const GROUPS := [[[29, 3, 3, 1], [3, 5, 5, 0], [3, 5, 5, 0], [31, 1, 1, 0]],   # the voice group of a table line by side, bank
		[[29, 4, 4, 2], [4, 6, 6, 0], [4, 6, 6, 0], [31, 2, 2, 0]]]          # and sub-bank (B03 0x464630)
const STEP_GROUP := 1                    # + side: the steps and falls (FUN_0027aa88 [B03])
const GEAR_GROUP := 3                    # + side: what the fighter wears (FUN_0027a178 [B03])
const GEAR_VOLUME := 1.5999999
const GEAR_HIT := 4                      # ... its entry for an own attack of the class GEAR_HIT_CLASS (SE 0x6c)
const GEAR_HIT_CLASS := 5
const GEAR_MORE := 2                     # ... the second entry of a step on the surfaces GEAR_SURFACES
const GEAR_SURFACES := [0, 2, 7, 9]
const SYSTEM_GROUP := 0x1e               # the voice group of the system bank and the fighters' own (their entries')
const TWICE := 0x23                      # the SE line FUN_00274c20 keys on twice (DAT_00464879, set at the start) ...
const TWICE_PANS := [-64, 64]
const TWICE_DELAY := [0, 3]              # ... the second time 3 frames later and 100 cents down, both in the entry's own group
const TWICE_CENTS := [0.0, -100.5]       # (cut to whole cents, VoiceMix.request_cents)
const SCREEN_PAN := 25                   # fighter_pan's value off the screen
const SCREEN_PAN_SCALE := 0.39999998
const HEARD_SLOT := 5                    # FUN_0027d3c8 [B03]: the matrix slot and the point of it a fighter is heard at
const HEARD_POINT := Vector3(0.11799999, 0.0, 0.038)

var dir := DIR
var table: Array = []                   # [[bank, sub, index, name]] by SE id
var weapon := ["", ""]                  # the weapon bank of side 0 / 1
var char_bank := ["", ""]               # the fighter's own bank of side 0 / 1 (CHAR chunk 2: extras.sc3_sound.char)
var voice := ["", ""]                   # the voice bank of side 0 / 1 (fighter glb extras.sc3_sound.voice)
var voice_index := [[], []]             # its voice table (extras.sc3_sound.voice_index)
const CHAR_SUB := 6                     # the engine's bank 0 holds the fighters' own banks in its sub-banks 6 and 7
const SYSTEM_IDS := 0x36                 # FUN_0027ca38: the system sounds 0 .. 0x35
const SYSTEM_SUB := 4                    # the engine's sub-bank of the system sounds (FUN_00279258)
const SYSTEM_BANK := 3                   # ... which holds a2/0001's bank 3 (`se_global` bank 3)
const SYSTEM_DUMMY_ID := 0x18            # FUN_0027ca38: id 0x18 keys on sub-bank 1's silent entry 0x2c, 4 frames later
const SYSTEM_DUMMY_ENTRY := 0x2c
const SYSTEM_DUMMY_DELAY := 4
const SUB0_ENTRIES := 0x39                 # FUN_0027c8c8 [B03 0x27c310]: entries 0 .. 0x38 of the global bank's sub-bank 0
const SUB0_UNGATED := 0x1e                 # ... this one (and 0) keyed on past the gate FUN_00277b38, in the voice group
const SUB0_GROUP := 0                      # SUB0_GROUP instead of the entry's own (the request's +0x1a 0, else 0xffff)
const VOICE_IDS := 0x100d
const VOICE_SHIFTED := 0x1008           # FUN_0027bc90: the line whose variant the fighter's F_VOICE_SHIFT word moves (voice_variant)
const F_VOICE_SHIFT := 0x25b6           # fighter: status value 0x21 (Tira's mood, MotionVM.V_MOOD), tested against 1 for VOICE_SHIFTED
const LINE_DOWN := 0x100c               # FUN_0027bc90 (battle_line): the line, variant 0, of a fighter with a K.O. result in the fight
const LINE_MOUTH := 6                   # ... the line MOUTH_LINES become while the side's mouth speaks (its shape the variant)
const MOUTH_LINES := [2, 3, 5]
const MOUTH_LEVEL := 0.01               # ... above this level of the mouth
const F_RESULT := 0x39d8                # fighter: the round-result code (1 K.O., 3 ring out, 4 time up, docs/06 2.1)
const F_ROOT_Y := 0x4424                # fighter: the root's y
const RING_DEEP := -2.0                 # a rung-out fighter whose root is below this y says nothing
const PROFILE_RUN := 1                  # the memory profile DAT_00419d02 of a running battle
const FIGHT_PHASES := [2, 3]            # the fight and the round-end hold
const LINE_SILENT := Vector2i(-1, 0)    # battle_line: no line
const F_VOICE_PITCH := 0x2614           # fighter: the f32 of a voice line's pitch min(1 + it / 8, VOICE_PITCH_MAX)
const VOICE_PITCH_MAX := 1.05
const VOICE_CHARS := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 17, 18, 19, 20, 21, 22, 23, 26, 30, 34, 35, 36, 37, 38, 39, 48]   # DAT_004d6338
const STREAMED := [0x200e, 0x200f, 0x2010]
const QUIET_SCENES := [6, 0xd, 10, 0x24]  # FUN_002780f0: the scenes (DAT_0041ad08) silent without SOUND IN ATTRACT MODE
var audio_dir := "res://assets/audio/"  # convert.py --audio output (SC3_AUDIO_DIR overrides)
const VOICE_FALLBACK := 13              # FUN_0027e138: a -1 entry plays line 13's (table +0x1a)
var stage := ""                         # the stage bank
var gear := [["", ""], ["", ""]]        # what side 0 / 1 wears (CHAR chunks 6 / 7: extras.sc3_sound.gear)
var _banks := {}                        # bank name -> {pcm: PackedByteArray, banks: Array} (or {} when missing)
var _streams := {}                      # "name:sub:index" -> AudioStreamWAV; with ":left:right" its other phases
var unported := {}                      # SE id -> count of requests the port does not resolve


func _init(where := DIR) -> void:
	dir = where
	if OS.get_environment("SC3_AUDIO_DIR") != "":
		audio_dir = OS.get_environment("SC3_AUDIO_DIR").trim_suffix("/") + "/"
	if FileAccess.file_exists(dir + "se_table.json"):
		table = JSON.parse_string(FileAccess.get_file_as_string(dir + "se_table.json"))
	if VoiceMix.curve.is_empty() and FileAccess.file_exists(dir + "vol_table.json"):
		VoiceMix.curve = PackedByteArray(JSON.parse_string(FileAccess.get_file_as_string(dir + "vol_table.json")) as Array)


func ready() -> bool:
	return not table.is_empty()


## FUN_002780f0 [B03 0x277b38], the sound engine's gate: a player's battle (DAT_00419d1c 0) outside the scenes QUIET_SCENES of
## DAT_0041ad08, else SOUND IN ATTRACT MODE (DAT_0055bd63).  Every key-on entry the port plays asks it first and keys nothing
## when it is closed: the SE table FUN_0027c2f8 / FUN_0027c338, the stage bank FUN_0027c3f0 / FUN_0027c460, the voice lines
## FUN_0027bc90, the streamed lines FUN_00278588, the narrator FUN_00277318, the system sounds FUN_0027ca38, the round number
## FUN_0027cb20, a fighter's own bank FUN_0027d1b0, the stage loops (FUN_0027a730 ..) and the BGM's starts (Bgm).  [C code]
static func allowed(vm: MotionVM) -> bool:
	if vm.gs8(RoundFlow.G_SPECIAL) == 0 and vm.gs32(MotionVM.G_SCENE) not in QUIET_SCENES:
		return true
	var a := MotionVM.g(OperatorSettings.G_ATTRACT_SOUND)  # DAT_0055bd63 [B03 0x55b763]
	return vm.m.has(a, 1) and vm.m.u8(a) != 0


func _bank(name: String) -> Dictionary:
	if name == "":
		return {}
	if not _banks.has(name):
		var d := {}
		if FileAccess.file_exists(dir + name + ".json") and FileAccess.file_exists(dir + name + ".pcm"):
			d = JSON.parse_string(FileAccess.get_file_as_string(dir + name + ".json"))
			d.pcm = FileAccess.get_file_as_bytes(dir + name + ".pcm")
		_banks[name] = d
	return _banks[name]


## The sample `index` of sub-bank `sub` of bank file `name` as an AudioStreamWAV (null when absent).
func sample(name: String, sub: int, index: int) -> AudioStreamWAV:
	var key := "%s:%d:%d" % [name, sub, index]
	if _streams.has(key):
		return _streams[key]
	var b := _bank(name)
	var s: AudioStreamWAV = null
	if not b.is_empty() and sub >= 0 and sub < (b.banks as Array).size() and index >= 0 and index < (b.banks[sub] as Array).size():
		var e: Dictionary = b.banks[sub][index]
		s = AudioStreamWAV.new()
		s.format = AudioStreamWAV.FORMAT_16_BITS
		s.mix_rate = int(e.rate)
		s.stereo = false
		s.data = (b.pcm as PackedByteArray).slice(2 * int(e.off), 2 * (int(e.off) + int(e.n)))
		if int(e.loop) >= 0:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = int(e.loop)
			s.loop_end = int(e.n)
			AudioFile.seal_loop(s)             # the loop ends on the sample's end: the mixer's frame at loop_end appended
	_streams[key] = s
	return s


## Entry `index` of sub-bank `sub` of the bank file `name` as a request ({} without its sample); `bank` / `as_sub` its place in
## the engine, `up` what a second side's bank moves its entries' group and bus on by (`side_up`).
func _entry(name: String, sub: int, index: int, bank: int, as_sub: int, up := Vector2i.ZERO) -> Dictionary:
	var st := sample(name, sub, index)
	if st == null:
		return {}
	var e: Dictionary = _bank(name).banks[sub][index]
	return {stream = st, bank = bank, sub = as_sub, index = index, bus = int(e.get("bus", -1 - up.y)) + up.y,
			entry_group = int(e.get("group", -up.x)) + up.x, own = e, se = self, file = name, file_sub = sub, up = up}


## FUN_00279de8 [B03]: the banks of side `side` are registered for the second side with every entry's group one on (3 -> 4, 5 -> 6)
## and, but for the weapon's (`weapon`), its bus too (the voices 13 -> 14, the gear 6 -> 7 and 12 -> 13).
static func side_up(side: int, weapon := false) -> Vector2i:
	return Vector2i.ZERO if side & 1 == 0 else Vector2i(1, 0 if weapon else 1)


## FUN_0035c4a0: the partner entry `index` of the request `req` in its bank, keyed on with its volume, pan and pitch in the
## partner's own group.
func partner(req: Dictionary, index: int) -> Dictionary:
	var r := _entry(req.file, req.file_sub, index, req.bank, req.sub, req.up)
	for k in ["volume", "pan", "pitch"]:
		if not r.is_empty() and req.has(k):
			r[k] = req[k]
	return r


## The sample `st` in two channels, each x `left` / `right` (1 or -1).
static func two_channels(st: AudioStreamWAV, left: int, right: int) -> AudioStreamWAV:
	var data := st.data
	var n := data.size() >> 1
	var out := PackedInt32Array()
	out.resize(n)
	for i in n:
		var v := data.decode_s16(2 * i)
		out[i] = (mini(v * left, 32767) & 0xffff) | (mini(v * right, 32767) << 16)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.stereo = true
	w.mix_rate = st.mix_rate
	w.data = out.to_byte_array()
	w.loop_mode = st.loop_mode
	w.loop_begin = st.loop_begin
	w.loop_end = st.loop_end
	return w


## The request's sample as a voice behind the listener has it: the left channel inverted.
static func behind(req: Dictionary) -> AudioStream:
	return _phase(req, -1, 1)


## The request's sample for a voice whose pan moves: its four sign pairs in step, by 1 for the left channel inverted + 2 for the
## right one.  VoiceRoom hears one of them at a time, so each voice has its own.
static func moving(req: Dictionary) -> AudioStream:
	var all := AudioStreamSynchronized.new()
	all.stream_count = 4
	for k in 4:
		all.set_sync_stream(k, _phase(req, -1 if k & 1 else 1, -1 if k & 2 else 1))
	return all


## The request's sample with its channels x `left` / `right`, kept with the bank's samples.
static func _phase(req: Dictionary, left: int, right: int) -> AudioStream:
	var st := req.get("stream") as AudioStreamWAV
	if st == null or (left == 1 and right == 1):
		return st
	if not req.has("se"):
		return two_channels(st, left, right)
	var kept: Dictionary = (req.se as SoundSE)._streams
	var key := "%s:%d:%d:%d:%d" % [req.file, req.file_sub, req.index, left, right]
	if not kept.has(key):
		kept[key] = two_channels(st, left, right)
	return kept[key]


## FUN_002799a8 [B03]: the reverb's share of the stage's bank (its first entry's percent), -1 without the bank.
func stage_reverb() -> float:
	var b := _bank(stage)
	return float(b.reverb) / 100.0 if b.has("reverb") else -1.0


## FUN_0027d3c8 [B03]: the pan a fighter's voice lines, steps, falls and gear are keyed on with, from the x (0 .. 640) its
## HEARD_POINT has on the game's 4:3 screen: 25.6 x its distance off the middle there, SCREEN_PAN to a side off the screen.
static func fighter_pan(x: float) -> int:
	if x < 0.0:
		return -SCREEN_PAN
	return SCREEN_PAN if x > 640.0 else int((x - 320.0) / 320.0 * SCREEN_PAN_SCALE * 64.0)


## FUN_0027a178 [B03] (fighter, entry): entry `index` of each bank of what side `side` wears, at the pan `pan` (fighter_pan).
func gear_requests(side: int, index: int, pan: int) -> Array:
	var out := []
	for k in 2:
		var r := _entry(gear[side & 1][k], 0, index, (side & 1) + 1, 2 + k, side_up(side))
		if not r.is_empty():
			out.append(r.merged({volume = GEAR_VOLUME, pan = pan, group = GEAR_GROUP + (side & 1)}))
	return out


## FUN_0027aa88 [B03]: a step's or a fall's stage-bank entry `index` under side `side` and its gear's: entry `foot`, on some
## surfaces also entry foot + 2; `index` -1: the gear alone.
func step_requests(side: int, index: int, foot: int, surface: int, pan: int) -> Array:
	var out := []
	var r := stage_request(index) if index >= 0 else {}
	if not r.is_empty():
		out.append(r.merged({pan = pan, group = STEP_GROUP + (side & 1)}))
	out += gear_requests(side, foot, pan)
	if surface in GEAR_SURFACES:
		out += gear_requests(side, foot + GEAR_MORE, pan)
	return out


## FUN_0027b4b0: SE id -> the requests to play ([] when silent; ids the port does not resolve are counted in `unported`).
## `side` 0 / 1, `surface` the surface class under the fighter (DAT_00425d20), `st` the fighter's state for the remapped ids:
## {cls (+0x3b6c), sub (+0x3b68), span (its attack record +0x38 - +0x36, absent without a record), value10 (+0x2588), fid
## (+0x2324), pan (`fighter_pan`), opp: the same of the opponent with its `side`}.  Remaps: class 0x3000 = a stage-bank entry (FUN_0027c3f0);
## 0x62 .. 0x64 the stage's fall sounds 19 surface + 0x69 - id (FUN_0027b040; entry 19 surface + 1 with value 10 = 1) with the
## gear's (`step_requests`); 0x6c the own attack's hit by class and span (DAT_00464b60, 0x75 without a record; the class 5 with the
## gear's entry 4); 0x6d / 0x6e / 0x71 .. 0x73 by DAT_004648d4; 0x7a /
## 0x8f the opponent's attack by its class and sub-class (DAT_00464b08 / DAT_00464bb0, 0x8f first the layer DAT_00464b90),
## 0x85 .. 0x8e on the opponent's banks; 0xe7 first the global entry 0x30.  The class 0x2000 stops every sound (FUN_0027ccc0:
## the groups 1..6, 10, 0x1f, the stage's loop voices, both sides' voices: `{stop = -1}`), 0x1000 the side's (FUN_0027cd98:
## groups side + 1 / 3 / 5 and its voice: `{stop = side}`), 0x4000 nothing (FUN_0027b2b0 is empty).  0x7a with the requester's
## hit-strength class (+0x3a68, `hit_class`) above 1 plays three layers: the sound at 0.8 volume panned -64 and +64 (the second
## 2 frames later) and line 0x20 (the opponent's class 5) or 0x1f in the middle, all in the first line's voice group.  TWICE
## plays on the left, then on the right (FUN_00274c20 [B03]).
func request(id: int, side: int, surface := 0, st := {}) -> Array:
	var n := id & 0xfff
	var cls := id & 0xf000
	var out := []
	match cls:
		0x3000:
			var r := stage_request(n)
			return [r] if not r.is_empty() else []
		0x2000:
			return [{stop = -1}]
		0x1000:
			return [{stop = side}]
		0x4000:
			return []
	var who := side
	var opp: Dictionary = st.get("opp", {})
	if n >= 0x62 and n <= 0x64:
		return step_requests(side, surface * SURFACE_STRIDE + (1 if int(st.get("value10", 0)) == 1 else 0x69 - n), 0, surface,
				int(st.get("pan", 0)))
	elif n == 0x6c:
		if st.has("span") and int(st.get("cls", 0)) == GEAR_HIT_CLASS:
			out += gear_requests(side, GEAR_HIT, int(st.get("pan", 0)))
		n = 0x75 if not st.has("span") else HIT_BY_SPAN[posmod(int(st.get("cls", 0)), 7)][_span(int(st.span))]
	elif HIT_FIXED.has(n):
		n = HIT_FIXED[n]
	elif n == 0x7a:
		n = _cell(HIT_BY_CLASS, int(opp.get("cls", 0)), int(opp.get("sub", 0)))
		who = int(opp.get("side", 1 - side))
		if int(st.get("hit_class", 0)) > 1 and n >= 0 and n < table.size():
			for k in TRIPLE_PANS.size():
				for r in _table(n, who, surface):
					r.volume = TRIPLE_SIDE
					r.pan = TRIPLE_PANS[k]
					r.delay = TRIPLE_DELAY[k]
					out.append(r)
			var row: Array = table[n]
			for r in _table(TRIPLE_STRONG if int(opp.get("cls", 0)) == 5 else TRIPLE_MID, who, surface):
				r.group = GROUPS[who & 1][int(row[0])][int(row[1])]
				out.append(r)
			return out
	elif n == 0x8f:
		var f := int(st.get("fid", 0))
		var c := int(opp.get("cls", 0))
		var k: int = c * 2 + (int(FID_LAYER[f]) if f >= 0 and f < FID_LAYER.size() else 0)
		if k >= 0 and k < LAYER_8F.size():
			out += _table(LAYER_8F[k], side, surface)
		n = _cell(HIT_8F, c, int(opp.get("sub", 0)))
		who = int(opp.get("side", 1 - side))
	elif n == 0xe7:
		var r := _entry(GLOBAL, 1, 0x30, 0, 1)
		if not r.is_empty():
			out.append(r)
	elif n >= 0x85 and n <= 0x8e:
		who = int(opp.get("side", 1 - side))
	if n < 0 or n >= TABLE_IDS or n >= table.size():
		unported[id] = int(unported.get(id, 0)) + 1
		return out
	if n == TWICE:
		for k in TWICE_PANS.size():
			for r in _table(n, who, surface):
				r.erase("group")
				out.append(r.merged({pan = TWICE_PANS[k], delay = TWICE_DELAY[k], pitch = pow(2.0, TWICE_CENTS[k] / 1200.0)}))
		return out
	return out + _table(n, who, surface)


## FUN_0027e5d8 + the key-on: SE table line `n` on side `side`, in that side's voice group (GROUPS).
func _table(n: int, side: int, surface: int) -> Array:
	if n < 0 or n >= table.size():
		return []
	var row: Array = table[n]
	var bank := int(row[0])
	var sub := int(row[1])
	var index := int(row[2])
	if bank == 0 and sub == 1 and index == 0x2c:
		return []
	var name := GLOBAL
	if bank == 1:
		name = weapon[side & 1]
	elif bank == BANK_STAGE:
		name = stage
		if index < STAGE_SURFACE_SOUNDS:
			index += surface * SURFACE_STRIDE
	var r := _entry(name, sub, index, bank, sub, side_up(side, true) if bank == 1 else Vector2i.ZERO)
	if r.is_empty():
		return []
	r.name = String(row[3])
	r.group = GROUPS[side & 1][bank][sub]
	return [r]


static func _span(span: int) -> int:
	return 0 if span <= 0 else mini(span, 3) - 1


static func _cell(t: Array, c: int, s: int) -> int:
	return int(t[c][s]) if c >= 0 and c < t.size() and s >= 0 and s < (t[c] as Array).size() else -1


## FUN_0027d1b0 (fighter, entry; FUN_00275860 on bank 0, sub-bank 6 + the fighter's slot): entry `index` of the fighter's own bank
## (CHAR chunk 2, 3 entries, bank 0 of its file), keyed on at the default volume, centred.  {} without the bank or past its entries
## (FUN_00275860 refuses an entry past the sub-bank's count).  The battle load asks entry 1 of the player's opponent at its
## counter's frame 0x47 (BattleLoad), the K.O. replay's narrator task entry 1 once its line has ended, phase 5's result task
## entry 0 with DAT_00419d13 set (RoundFlow.own_sound); docs/05 5.3 "The fighter's own bank".
func char_request(side: int, index: int) -> Dictionary:
	return _late(_entry(char_bank[side & 1], 0, index, 0, CHAR_SUB + (side & 1)))


## A request into bank 0's sub-banks 4 .. 7, whose samples stay in the EE's memory: past `delay` its sample is copied to the SPU2
## first (VoiceMix.COPY_BANK, FUN_00274660 [B03]).
static func _late(r: Dictionary, delay := 0) -> Dictionary:
	if not r.is_empty():
		r.delay = delay
		r.copy = VoiceMix.COPY_BANK
	return r


## FUN_0027ca38 (id, delay): the system sound `id` < 0x36, FUN_00275860 on bank 0's sub-bank 4 at the default volume, centred.
## The engine's sub-bank 4 is a2/0001's bank 3 (FUN_00279258 registers the container's banks 0 .. 2 as sub-banks 0 .. 2 and its
## bank 3 as sub-bank 4, its waves copied to a resident buffer), `se_global`'s bank 3 here; id 0x18 keys on the silent dummy, sub-bank
## 1 entry 0x2c, 4 frames later.  {} for an id from 0x36 or without the bank.  The callers' gates (FUN_002780f0's scenes and
## attract bouts, Bgm.allowed; the result lock DAT_00419d4c) are RoundFlow's.  [C code]
func system_request(id: int, delay := 0) -> Dictionary:
	if id < 0 or id >= SYSTEM_IDS:
		return {}
	if id == SYSTEM_DUMMY_ID:
		var r := _entry(GLOBAL, 1, SYSTEM_DUMMY_ENTRY, 0, 1)
		return r.merged({delay = delay + SYSTEM_DUMMY_DELAY}) if not r.is_empty() else {}
	return entry_request(id, delay)


## FUN_0027d318's key-on (FUN_002752a8 on bank 0): the global bank's sub-bank `sub` (a2/0001's banks 0 .. 2 are the engine's
## sub-banks 0 .. 2), entry `entry`, centred at the default volume; {} past the bank's entries.  Legend's name entry keys its
## cursor, characters and backspace on through it (LegendNameEntry.SOUNDS, the table 0x4d59e0 [B03]).  [C code]
func global_request(sub: int, entry: int) -> Dictionary:
	return _entry(GLOBAL, sub, entry, 0, sub) if entry >= 0 and sub >= 0 and sub < SYSTEM_BANK else {}


## FUN_0027c8c8(pan 0, n) [B03 0x27c310]: entry `n` (< SUB0_ENTRIES) of the global bank's sub-bank 0 (a2/0001's bank 0) keyed on
## through FUN_002754c0 [0x274f08] at volume 1.0, pitch 1.0, the entry's pan (every caller of B03 passes 0.0), in the entry's own
## voice group (29) or, for SUB0_UNGATED, in group 0; {} past the entries or without the bank.  The callers' gate is the
## flow's (GameFlow._sub0_sound).  These are the curtain's, the challenger's, the menus', the name entries', the rankings' and
## Legend's interface sounds (docs/05 5.3 "The global bank's sub-bank 0"); regression: the port played voice.afs 24800 + n.  [C code]
func sub0_request(n: int) -> Dictionary:
	if n < 0 or n >= SUB0_ENTRIES:
		return {}
	var r := global_request(0, n)
	if not r.is_empty() and n == SUB0_UNGATED:
		r.group = SUB0_GROUP
	return r


## FUN_00275860(bank 0, sub-bank 4, entry, delay): the system bank's entry `entry` itself (FUN_0027cb20's numbers), centred at
## the default volume, past `delay` frames (`_late`); {} past the bank's entries.
func entry_request(entry: int, delay := 0) -> Dictionary:
	return _late(_entry(GLOBAL, SYSTEM_BANK, entry, 0, SYSTEM_SUB), delay) if entry >= 0 else {}


const ROUND_TENS_GAP := [0, 0, 0x17, 0x16, 0x17, 0x19, 0x1a, 0x1a, 0x15, 0x1a]   # DAT_00464da8 [B03 0x4647a8]: frames a tens word lasts


## FUN_0027cb20 [B03 0x27c568] (n, delay): the narrator's number n (0 .. 99) as system-bank entries (KEY_ENTRY key-ons
## [entry, delay]): n < 11 entry n + 1; n < 21 entry n + 0x12; a round ten (n % 10 = 0) entry (n - 30) / 10 + 0x27; else the
## tens word (n - 20) / 10 + 0x26 at `delay` and the ones n % 10 + 1 ROUND_TENS_GAP[n / 10] frames later (int(gap x 1 / dt),
## dt 1.0).  [] from 100 or below 0.  Its gate FUN_002780f0 is the host's (`allowed`).  [C code]
static func number_keys(n: int, delay: int) -> Array[Vector2i]:
	if n < 0 or n > 99:
		return []
	if n < 11:
		return [Vector2i(n + 1, delay)]
	if n < 21:
		return [Vector2i(n + 0x12, delay)]
	if n % 10 != 0:
		return [Vector2i((n - 20) / 10 + 0x26, delay), Vector2i(n % 10 + 1, delay + int(ROUND_TENS_GAP[n / 10]))]
	return [Vector2i((n - 30) / 10 + 0x27, delay)]


## FUN_0027bc90 [B03 0x27b6d8] before the voice table: line VOICE_SHIFTED's variant moves on when the fighter's word F_VOICE_SHIFT
## (`shift`) is 1: below 6 by 6, then above 0xb by 2 more (0 .. 5 -> 6 .. 11, 0xc .. -> 0xe ..); any other line keeps it.  The word
## is status value 0x21, Tira's mood (MotionVM.tira_mood: her scripts and FUN_001e7b20; FaceCtl.state_expression reads it too).
## [C code]
static func voice_variant(id: int, variant: int, shift: int) -> int:
	var v := variant
	if shift == 1 and id == VOICE_SHIFTED:
		if v < 6:
			v += 6
		if v > 0xb:
			v += 2
	return v


## FUN_0027bc90 [B03 0x27b6d8] between the replay's branch and the shift, the battle's own picks of line `id` < 0x100d with
## `variant` for the fighter at `f`, as Vector2i(line, variant), or LINE_SILENT:
## * in a running battle (the memory profile PROFILE_RUN) in the phases 2 / 3, a fighter with the round result 1 or 2 says
##   LINE_DOWN with variant 0 whatever was asked; with 3 (ring out) the same, but nothing once its root is below RING_DEEP; any
##   other result (4 time up, 5 .. 8) keeps the line;
## * else the lines 2, 3 and 5 (not 4) become LINE_MOUTH with the mouth's shape as variant when the side's lip sync speaks
##   (FUN_00283f10: the first channel of `lips` in state 2, else the second) at a level above MOUTH_LEVEL; the sample is
##   FUN_00283a38 itself, so it moves the channel's time on by its rate, as the face controller's sample does, and can end the
##   line (LipSync.sample).  The game asks FUN_0027bc90 again with LINE_MOUTH, which takes neither branch.
## The line 0x100c also sets DAT_00426450 [B03] + 4 side, which nothing reads.  [C code, B03 disassembly, 2026-12-12; not checked
## against the game live]
static func battle_line(vm: MotionVM, f: int, id: int, variant: int, lips: Array) -> Vector2i:
	var m := vm.m
	if vm.gs16(MotionVM.G_MODE) == PROFILE_RUN and vm.gs32(MotionVM.G_PHASE) in FIGHT_PHASES:
		var r := m.s32(f + F_RESULT)
		if r > 0 and r <= 3:
			if r == 3 and m.f32(f + F_ROOT_Y) < RING_DEEP:
				return LINE_SILENT
			return Vector2i(LINE_DOWN, 0)
	if id in MOUTH_LINES:
		for lp in lips:
			if lp != null and (lp as LipSync).state == 2:
				var s: Array = (lp as LipSync).sample()
				if float(s[1]) > MOUTH_LEVEL:
					return Vector2i(LINE_MOUTH, int(s[0]))
				break
	return Vector2i(id, variant)


## FUN_0027bc90 [B03 0x27b6d8]: the pitch of the voice lines of the fighter at `f`, min(1 + its F_VOICE_PITCH / 8,
## VOICE_PITCH_MAX).  [C code]
static func voice_pitch(m: EeMem, f: int) -> float:
	return minf(1.0 + m.f32(f + F_VOICE_PITCH) * 0.125, VOICE_PITCH_MAX)


## FUN_0027bc90's entry for line `id` < 0x100d, `variant` of the fighter at `f` on side `side`: the variant through
## voice_variant (its F_VOICE_SHIFT), then voice_request.  The battle's own picks (battle_line) and the replay's freeze are the
## caller's.
func fighter_line(m: EeMem, f: int, id: int, variant: int, side: int) -> Dictionary:
	return voice_request(id, voice_variant(id, variant, m.s16(f + F_VOICE_SHIFT)), side)


## FUN_0027e138 (from FUN_0027bc90, command 2001 / the voice sequences): voice line `id` < 0x100d, `variant` -> the side's
## voice bank (CHAR chunk 8's mmp: engine sub-banks 1 / 4 = its banks 0 / 1): the voice table (64 s16) gives sub-bank << 12 |
## first entry, -1 = line 13's entry with variant 0; the entry must exist in the bank (FUN_00274120 +8).
func voice_request(id: int, variant: int, side: int) -> Dictionary:
	var idx: Array = voice_index[side & 1]
	var n := id & 0xfff
	if id >= VOICE_IDS or idx.is_empty() or n >= idx.size():
		return {}
	var s := int(idx[n])
	var v := variant
	if s == -1:
		s = int(idx[VOICE_FALLBACK])
		v = 0
	return voice_entry(side, s >> 12, (s & 0xfff) + v)


## Entry `index` of sub-bank `sub` of side `side`'s voice bank ({} without its sample).  The second one's samples stay in the EE's
## memory (the engine's sub-bank 4): its line is copied to the SPU2 first and stops the side's last one as the copy starts
## (VoiceMix.COPY_LINE).
func voice_entry(side: int, sub: int, index: int) -> Dictionary:
	var r := _entry(voice[side & 1], sub, index, side + 1, sub, side_up(side))
	if not r.is_empty() and sub == 1:
		r.copy = VoiceMix.COPY_LINE
	return r


## FUN_002778a8 -> FUN_00277068 / FUN_00276200: the streamed lines (0x200e enter, 0x200f win: + 0x32, 0x2010 event: + 100) of
## voice.afs: lpb index ((language x 31 + slot) x 200 + n) x 2, the ADX after it; the slot is the position of the fighter's
## +0x2332 in DAT_004d6338.  From `audio_dir` (convert.py --audio: voice_NNNNN.wav and its lip sync voice_NNNNN.json):
## {stream, index, lips} or {} without the file.
func stream_line(id: int, variant: int, char_id: int, language := 0) -> Dictionary:
	var n := variant + (0 if id == 0x200e else (0x32 if id == 0x200f else (100 if id == 0x2010 else -10000)))
	var slot := VOICE_CHARS.find(char_id)
	if n < 0 or slot < 0:
		return {}
	var index := ((language * VOICE_CHARS.size() + slot) * 200 + n) * 2 + 1
	var st := AudioFile.load_stream(audio_dir + "voice_%05d.wav" % index)
	if st == null:
		return {}
	var lips := {}
	var lp := audio_dir + "voice_%05d.json" % index
	if FileAccess.file_exists(lp):
		lips = JSON.parse_string(FileAccess.get_file_as_string(lp))
	return {stream = st, index = index, lips = lips}


const NARRATOR_AT := 24800                   # voice.afs: the narrator's lines, entry 24800 + n (no lip sync; afs.md 5)


## FUN_00277318(n, 1) [B03 0x276d60]: narrator line `n` (RoundFlow.narrator_line) from `audio_dir` (convert.py --audio: voice_NNNNN.wav):
## {stream, index} or {} without the file.
func narrator(n: int) -> Dictionary:
	var index := NARRATOR_AT + n
	var st := AudioFile.load_stream(audio_dir + "voice_%05d.wav" % index) if n >= 0 else null
	return {stream = st, index = index} if st != null else {}


## FUN_0027c3f0: entry `index` of the stage bank (the water splash's 0xc6..0xc9 by weight).
func stage_request(index: int) -> Dictionary:
	return _entry(stage, 0, index, BANK_STAGE, 0)


## FUN_0027c338 [0x27bd80] (id, class): the stage bank's sound `id` (SOUND_BREAK .. SOUND_WALL, others none) of the surface class
## `surface`, entry class x 0x13 + id at volume and pitch 1; many are the silent dummy (a stage records the materials it has).
func surface_request(id: int, surface: int) -> Dictionary:
	return stage_request(surface * SURFACE_STRIDE + id) if id >= SOUND_BREAK and id <= SOUND_WALL else {}


## FUN_0027c460: entry `index` of the stage bank sounding at `point`, heard from the camera at `eye` (FUN_00135d60 of the
## camera, the blend of its views [L]) looking at `target` (the camera's +0x20 [L]); adds the key-on's volume, pitch and pan.
func positional(index: int, point: Vector3, eye: Vector3, target: Vector3) -> Dictionary:
	var r := stage_request(index)
	if not r.is_empty():
		r.merge(stage_mix(point, eye, target))
	return r


## FUN_0027c460's mix: a = the heading (atan2(x, z), turns) of target - eye less that of point - eye, in degrees; volume
## 3 / sqrt(|point - target|), pitch 1 + 0.1 cos(a) (the key-on takes 1200 log2 of it in cents: 1.1 ahead, 0.9 behind), pan
## (short)(a x 128 / 180), less 256 above 64 (+-64 to the sides).
static func stage_mix(point: Vector3, eye: Vector3, target: Vector3) -> Dictionary:
	var e := (target - eye).normalized()
	var p := (point - eye).normalized()
	var deg := EeMem.f((atan2(e.x, e.z) - atan2(p.x, p.z)) / TAU * 360.0)
	var pan := int(deg * 128.0 / 180.0)
	if pan > POS_PAN_WRAP:
		pan -= 0x100
	var d := maxf(point.distance_to(target), POS_NEAR)
	return {volume = EeMem.f(POS_VOLUME / sqrt(d)), pitch = EeMem.f(cos(deg / 180.0 * PI) * POS_PITCH + 1.0), pan = pan}
