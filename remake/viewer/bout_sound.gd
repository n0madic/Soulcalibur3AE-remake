class_name BoutSound
extends RefCounted
## The sounds of the viewer's bout (BoutViewer.audio, docs/05 5.1 - 5.4): the fighters' sound commands, voice lines and vtb
## sequences (VoiceSeq) with their lip sync, their steps and gear, the round's system sounds, the stage's loop voices and
## positional one-shots (StageSound), all keyed on through `room` (VoiceRoom, the voices of the sound engine's VoiceMix on
## Bgm.buses), the streamed lines on its channels (the narrator's and one per side), and a stand-alone bout's BGM player
## (BgmPlayer).  The room is a child of the viewer (`host`); the viewer keeps the stage objects (StageSound, StageFx, StageAnim)
## and the effects that mix sounds with dust, grass and breath (_foot_events, _spark_step, _stage_event), which key their sounds
## on here.
## Without the converted banks (tools/se_export.py, --sound=off) `sound` is null and nothing plays.

const SE_COMMANDS := [2000, 2022]   # PLAY_SE, PLAY_SE_LOOP (FUN_0027b4b0)
const SE_STOP_LOOP := 2023
const SCABBARD := 2013                  # FUN_00281b58 [B03 0x2815a0]: the SE table's id 0x9c, the scabbard, at 1.5
const SCABBARD_SE := 0x9c
const SCABBARD_VOLUME := 1.5
const VOICE_LINE := 2001                # FUN_0027bc90: voice id, [variant]
const DUST_SOUND := {6016: [5, 0x10d], 6017: [5, 0x10d], 6018: [6, 0xffff], 6019: [6, 0xffff], 6022: [4, 0x10c], 6025: [4, 0x10d],
	6026: [6, 0x10d]}                   # sc3_cmd_exec: the argument and the highest id
const VOICE_SEQ := 2015                 # FUN_00278588: group, [variant + 1] (none = the group's next)
const NARRATOR := "narrator"             # `room`'s stream channels: the narrator's (stream channel 1), "line0" / "line1" the sides'
const F_SCALE := 0x1540                 # a fighter's scale, which HEARD_POINT takes (SoundSE)

var host: BoutViewer                # the viewer: its bout, rigs, camera and stage objects; the players' parent
var sound: SoundSE                  # the sound effects (assets/sounds, SoundSE), null without the converted banks
var sound_off := false              # --sound=off: no sound effects
var english := true                 # --lang=ja|en: the voice language flag (DAT_00419840): 1 = the second voice set of the fighters that have one
var room := VoiceRoom.new()         # the voices and the streamed lines
var bgm_player: BgmPlayer           # a stand-alone bout's BGM stream (RoundFlow.bgm, Bgm; stream channel 0), made at its first frame
var sound_loops: Array[VoiceMix.Voice] = [null, null]   # per side: command 2022's sound (FUN_0027b4b0 with a handle, 0x53c648 + side x 0x24)
var voices: Array[VoiceSeq] = [null, null]  # each side's vtb sequences (extras.sc3_sound.voice_groups / voice_seqs)
var breathe: Callable               # FUN_0015c928(0.4, side) after a table line's key-on (BoutViewer._breathe), side -> void


func _init(h: BoutViewer) -> void:
	host = h
	host.add_child(room)


## The converted SE banks (tools/se_export.py), when present and not --sound=off.
func load_banks() -> void:
	if sound_off:
		return
	sound = SoundSE.new()
	if not sound.ready():
		sound = null


## A bout side's sounds (FighterRig.sound_extras): bank 1 of the SE table (the side's weapon bank), its character and voice
## banks, the vtb sequences (VoiceSeq on the bout's generator) and the lip sync LipSync of FUN_002844c8 on its face.
func side_setup(r: FighterRig) -> void:
	var s := r.side
	var fm := r.fm
	var sx := FighterRig.sound_extras(r.extras, english)
	if sound:
		sound.weapon[s] = String(sx.get("weapon", ""))
		sound.char_bank[s] = String(sx.get("char", ""))
		sound.voice[s] = String(sx.get("voice", ""))
		sound.gear[s] = sx.get("gear", ["", ""])
		sound.voice_index[s] = sx.get("voice_index", [])
		voices[s] = VoiceSeq.new(sx.get("voice_groups", []), sx.get("voice_seqs", []), host.bout.vm.rng)
	var lx: Dictionary = sx.get("lips", {})
	if not lx.is_empty() and fm.task_2nd and fm.task_2nd.face:
		fm.task_2nd.face.lips = LipSync.new(lx)


## FUN_00278230 [B03 0x277c78]: each side's voice word (the bus 13 + side).
func voice_words() -> void:
	if sound == null:
		return
	for r in host.rigs:
		host.bout.round.bgm.buses.set_voice(r.side, sound.voice_index[r.side],
				english and r.extras.get("sc3_sound", {}).has("voice_alt"))


## FUN_00277f50(1): the narrator's channel still plays its line (RoundFlow.narrator_busy).
func narrator_busy() -> bool:
	return room.streaming(NARRATOR)


## The sound commands of both sides (each on its bout side's SE side).
func commands() -> void:
	if sound == null:
		return
	var rigs := host.rigs
	for s in rigs.size():
		_side_sounds(rigs[s].fm, s, voices[s])


## FUN_0027bc90 knows variants below 400 alone.
const VARIANTS := 400


## The SE id a dust or impact command asks FUN_0027b4b0 for, -1 none.
static func dust_sound(args: PackedInt32Array) -> int:
	var how: Array = DUST_SOUND.get(args[0], [])
	if how.is_empty() or args.size() <= int(how[0]):
		return -1
	var id := EeMem.s16v(args[how[0]])
	return id if id <= int(how[1]) else -1


## One side's sound commands: SE side `s` (the looping sound in the side's handle: 2023 stops the last one keyed on).
func _side_sounds(fm: FighterMotion, s: int, seq: VoiceSeq) -> void:
	var lines := 0
	for e in fm.effects:
		var id := int(e[1])
		var a: PackedInt32Array = e[2]
		if id in SE_COMMANDS and a.size() > 1:
			var v := se(a[1], s)
			if id == 2022 and v:
				sound_loops[s] = v
		elif dust_sound(a) >= 0:
			se(dust_sound(a), s)
		elif BodyImpact.sound(a) >= 0 and not BodyImpact.silent(fm.m, fm.f):
			se(BodyImpact.sound(a), s)
		elif id == VOICE_LINE:
			if a.size() > 1:
				voice_line(a[1], a[2] if a.size() > 2 else 0, s, lines)
			lines += 1
		elif id == VOICE_SEQ and a.size() > 1 and seq:
			seq.request(a[1], a[2] - 1 if a.size() > 2 else -1)
		elif id == SE_STOP_LOOP and sound_loops[s]:
			room.mix().stop(sound_loops[s])
			sound_loops[s] = null
		elif id == SCABBARD:
			se(SCABBARD_SE, s, SCABBARD_VOLUME)


## FUN_0027b4b0 [B03 0x27aef8] (volume, fighter, id): the SE table's sound `id` of the fighter on side `s`, over its surface and by both
## fighters' attack states; the last voice keyed on, null when none sounds nor waits.
func se(id: int, s: int, volume := 1.0) -> VoiceMix.Voice:
	if not se_open():
		return null
	var m := host.bout.m
	var v: VoiceMix.Voice = null
	var st := sound_state(m, host.rigs[s].fm.f, s)
	st.pan = fighter_pan(s)
	for r in sound.request(id, s, StagePush.surface_under(m, s), st):
		if volume != 1.0:
			r.volume = float(r.get("volume", 1.0)) * volume
		v = play_sound(r)
	return v


## The fighters' sounds are silent while a result is out (DAT_00419d4c [B03 0x41974c]) and while a curtain covers the picture
## (FUN_001f1068), besides the engine's gate, which `play_sound` asks (FUN_0027b4b0 and FUN_0027b040 [B03 0x27aef8, 0x27aa88]).
func se_open() -> bool:
	var bout := host.bout
	return sound != null and bout != null and bout.vm.gs32(RoundFlow.G_RESULT_LOCK) == 0 and not bout.round.curtained()


## FUN_0027b040: a landed foot of side `s` (FootSteps' event `e`): the stage bank's step and what the fighter wears.
func step(s: int, e: Dictionary) -> void:
	if se_open():
		for r in sound.step_requests(s, int(e.index), int(e.foot), int(e.surface), fighter_pan(s)):
			play_sound(r)


## FUN_0027d3c8 [B03] of side `s`: SoundSE.fighter_pan from its place on the screen.
func fighter_pan(s: int) -> int:
	var rig := host.rigs[s]
	var at := rig.fm.f + F_SCALE
	var scale := rig.fm.m.f32(at) if rig.fm.m.has(at, 4) else 1.0
	return pan_of(host.camera, rig.slot_world(SoundSE.HEARD_SLOT) * (SoundSE.HEARD_POINT * scale))


static func pan_of(camera: Camera3D, at: Vector3) -> int:
	return SoundSE.fighter_pan(BoutCamera.game_x(camera, at)) if camera and camera.is_inside_tree() else 0


## The requester `f`'s (SE side `s`) and its opponent's attack state the SE dispatcher remaps some ids by (SoundSE.request).
static func sound_state(m: EeMem, f: int, s := 0) -> Dictionary:
	var one := func(fi: int, side: int) -> Dictionary:
		var d := {cls = m.s32(fi + 0x3b6c), sub = m.s32(fi + 0x3b68), value10 = m.s16(fi + MotionVM.F_VALUES + 20),
				fid = m.s16(fi + WeaponTable.F_LAYER_ID), side = side}
		var rec := m.u32(fi + MotionVM.F_ATTACK)
		if rec != 0 and m.has(rec + 0x36, 4):
			d.span = m.s16(rec + 0x38) - m.s16(rec + 0x36)
		return d
	var st: Dictionary = one.call(f, s)
	st.hit_class = m.s32(f + 0x3a68)                         # the requester's hit-strength class (0x7a's layers)
	var o := m.u32(f + MotionVM.F_OPP)
	if o != 0 and m.has(o + 0x3b6c, 4):
		st.opp = one.call(o, 1 - s)
	return st


## The FUN_0027c460 requests of this step: the stage effects' (the thunder, the meteor, the flip-book strips) and the gimmick
## objects' (the fire arrows, the bats, the cannon splashes, the animals, the wall clips of stage 7).
func stage_sounds() -> void:
	for q in [host.stage_fx.sounds, host.stage_anim.sounds]:
		if sound:
			for e in q:
				play_sound(sound.positional(int(e[0]), e[1], host.sound_eye(), host.sound_target()))
		q.clear()


## FUN_0027c690 and FUN_00279f60 [B03 0x27c0d8, 0x2799a8]: the stage's loop voices keyed on from their start (StageSound.key_loops; behind a
## closed gate the last ones only stop) and its share of the reverb.  A flow's bout asks it at its battle load's end
## (RoundFlow.loops_start, the game's place: regression, the port keyed them at the stage's load and the VS screen's first frame
## played them at the last bout's bus level), a bare bout, without a load, once it has its buses.
func start_loops(ramp := true) -> void:
	room.buses = buses()
	if SoundSE.allowed(host.bout.vm):
		host.stage_sound.key_loops(sound, room, ramp)
	else:
		host.stage_sound.stop_loops(room)
	room.buses.set_reverb(sound.stage_reverb())


## FUN_0015f238 and FUN_00279958 each frame: the sound objects move the slots or ask for one-shots, the loop voices take
## their volume and pan.
func loop_mix(tasks := true) -> void:
	var stage_sound := host.stage_sound
	if stage_sound == null:
		return
	var eye := host.sound_eye()
	var motion := host.stage_anim.scene_motion()
	if tasks:                                             # StgSnd (type 68) is one of the stage's tasks
		stage_sound.step(1.0 / 59.94, eye, host.stage_anim.world, motion)
	for e in stage_sound.sounds:
		if sound:
			play_sound(sound.positional(int(e[0]), e[1], eye, host.sound_target()))
	stage_sound.sounds.clear()
	stage_sound.follow(eye, host.sound_target(), motion)


## The voiceseq task (FUN_00277fa8) once a frame: the sequences' lines that are due.
func voice_tick() -> void:
	var rigs := host.rigs
	for s in rigs.size():
		var vs: VoiceSeq = voices[s]
		if vs:
			for d in vs.tick():
				voice_line(d[0], d[1], s, -1, true)
				_mirror_line(rigs[s].fm, d[0], d[1])


## The voiceseq task's line while the K.O. replay records (FUN_002779f0 [B03; A10 0x277fa8]: FUN_00218e30 of {2001, id,
## variant}), after its own voice record.
func _mirror_line(fm: FighterMotion, id: int, variant: int) -> void:
	if host.bout and fm:
		var rp := host.bout.round.replay
		if rp.state() == KoReplay.RECORDING:
			rp.late_event([KoReplay.EV_COMMAND, fm.m.u8(fm.f + MotionVM.F_SLOT) & 1, PackedInt32Array([2001, id, variant])])


## FUN_0027bc90's ported part: ids with 0x4000 drive the face (0x4000 FUN_001d40b8(variant) as a command's expression, 0x4001 the
## eyelid mode alone, 0x4002 the brow factor +0x465c = variant / 65535 alone; regression: the last two set the expression
## `variant` too); a variant from VARIANTS on does nothing at all, nor does any id while the sound engine's gate is shut
## (FUN_002780f0); ids below 0x100d play the side's voice line (under the
## replay's freeze the side's last one; else after the battle's own picks, SoundSE.battle_line) at the volume 1.0, the pitch
## min(1 + fighter +0x2614 / 8, 1.05) and the pan of the fighter's place on the screen (FUN_0027d3c8 [B03], `fighter_pan`;
## regression: centred, before that in 3D at the fighter), its mouth with the key-on; 0x200e / 0x200f / 0x2010 stream their
## voice.afs line with its lip sync on the second channel, centred (FUN_002772f0 [B03] sets the ADX handle's output volume and
## no pan; FUN_00277090 passes the fighter's read buffer +0x431c, not a place).  A table line that sounds breathes
## (FUN_0015c928(0.4, side), `breathe`; not the streamed lines nor the 0x4000 ids).  Not ported: DAT_00419e38's override.
## `nth`: the side's command 2001 of the frame that says it, -1 without one; `early`: the voiceseq task's (VoiceMix).
func voice_line(id: int, variant: int, s := 0, nth := -1, early := false) -> void:
	var bout := host.bout
	var fm := host.rigs[s].fm
	var f := fm.f
	var fc := fm.task_2nd.face if fm.task_2nd else null
	if variant < 0 or variant >= VARIANTS or bout and not SoundSE.allowed(bout.vm):
		return                                            # most 0x4002 of the scripts: their brow factors are halves (12902 = 0.3)
	var locked := bout != null and bout.vm.gs32(RoundFlow.G_RESULT_LOCK) != 0   # DAT_0041974c [B03]: no line, any face id the normal face
	if id & 0x4000:
		if fc and locked:
			fc.expression(f, 1, true)
		elif fc:
			match id:
				0x4000:
					fc.expression(f, variant, true)
				0x4001:
					fc.blink_mode(f, variant)
				0x4002:
					fm.m.wf(f + 0x465c, clampf(float(variant & 0xffff) / 65535.0, 0.0, 1.0))
		return
	if locked:
		return
	if id in SoundSE.STREAMED:                                # FUN_002778a8: voice.afs (convert.py --audio), the side's
		var cid := fm.m.s16(f + 0x2332) if fm.m.s16(f + 0x2332) != 0 else fm.m.s16(f + WeaponTable.F_LAYER_ID)
		var sr := sound.stream_line(id, variant, cid, 1 if english else 0)
		var level := buses().line_vol(s) if buses() else 0      # FUN_00276b00 [B03]
		if sr.has("stream") and play_stream(_line(s), sr, level) and fc and not (sr.lips as Dictionary).is_empty():
			fc.lips_b = LipSync.new(sr.lips)
			fc.lips_b.start(0, 0, 1.0)
		return
	var rp: KoReplay = bout.round.replay if bout else null
	var pitch := SoundSE.voice_pitch(fm.m, f)
	var req: Dictionary
	if rp and bout.round.frozen():                      # FUN_0027b6d8 under the replay's freeze: the side's last line
		var said: Array = rp.said[s & 1]
		var vs: Array = said[nth] if nth >= 0 and nth < said.size() else rp.voices[s & 1]
		if int(vs[0]) < 0 or int(vs[1]) < 0:
			return
		req = sound.voice_entry(s, int(vs[0]), int(vs[1]))
		pitch = float(vs[2])
	else:
		var pick := SoundSE.battle_line(fm.vm, f, id, variant, [fc.lips, fc.lips_b] if fc else [])
		if pick == SoundSE.LINE_SILENT:
			return
		req = sound.fighter_line(fm.m, f, pick.x, pick.y, s)
		if rp and not req.is_empty():                     # its pick into 0x464860 .. and the record FUN_00284158
			rp.voice(s, int(req.sub), int(req.index), pitch, nth)
	if req.is_empty():
		return
	req.pitch = pitch
	req.pan = fighter_pan(s)
	req.early = early
	if fc and fc.lips:                                      # FUN_00273c78 -> FUN_00284318: the line's mouth, with its key-on
		req.then = fc.lips.start.bind(int(req.sub), int(req.index), pitch)
	if play_sound(req) and breathe.is_valid():              # the key-on FUN_00274f08 went out (both branches, B03 0x27b6d8):
		breathe.call(s)                                   # FUN_0015c928(0.4, side)


static func _line(s: int) -> String:
	return "line%d" % (s & 1)


## Keys the request `req` (SoundSE) on: its voice, null when none sounds nor waits.  Every key-on asks the sound engine's gate
## first (SoundSE.allowed, FUN_002780f0: an attract bout without SOUND IN ATTRACT MODE is silent; regression: only the BGM asked
## it); a stop passes: the SE class 0x2000 ends every sound but the system's (`stop_all`), 0x1000 the side's (`stop_side`).
func play_sound(req: Dictionary) -> VoiceMix.Voice:
	if req.has("stop"):
		if int(req.stop) < 0:
			stop_all()
		else:
			stop_side(int(req.stop))
		return null
	if req.is_empty() or req.get("stream") == null or (host.bout and not SoundSE.allowed(host.bout.vm)):
		return null
	room.buses = buses()
	var v := room.key_on(req)
	return v if v.accepted() else null


## The streamed line `req` on the channel `name` at the stream level `vol` (0.1 dB) behind the same gate; null without it.
func play_stream(name: String, req: Dictionary, vol: int) -> AudioStreamPlayer2D:
	if req.get("stream") == null or (host.bout and not SoundSE.allowed(host.bout.vm)):
		return null
	return room.stream(name, req.stream, vol)


## The bout's buses (Bgm.buses: the game's in a game), null before the bout.
func buses() -> SoundBus:
	var bout := host.bout
	return bout.round.bgm.buses if bout and bout.round and bout.round.bgm else null


## FUN_00276d60 [B03]: FUN_0027c860 (`stop_system` and its dummy), then the narrator's streamed line `req` (SoundSE.narrator)
## centred on the narrator's channel at its stream level (SoundBus.narrator_vol: about the system sounds' BATTLE n / FIGHT!! less 0.9 dB; regression: it played at 0 dB, some
## 9 dB above them); null without its stream.
func play_narrator(req: Dictionary) -> AudioStreamPlayer2D:
	if req.is_empty() or host.bout and not SoundSE.allowed(host.bout.vm):
		return null
	stop_system()
	if sound:
		play_sound(sound.system_request(RoundFlow.REPLAY_END_SOUND))
	return play_stream(NARRATOR, req, buses().narrator_vol() if buses() else 0)


## The BGM after the frame's phases (RoundFlow.bgm, Bgm): a stand-alone bout's own player (BgmPlayer) on the sound's audio_dir,
## silent without the sound (--sound=off or no converted banks); a bout of the arcade's game plays the game's Bgm (GameFlow.bgm),
## whose player is the arcade's.
func bgm_sync() -> void:
	var bout := host.bout
	if GameFlow.current and bout.round.bgm == GameFlow.current.bgm:
		return
	if bgm_player == null:
		bgm_player = BgmPlayer.new()
		bgm_player.enabled = sound != null
		if sound:
			bgm_player.audio_dir = sound.audio_dir
		host.add_child(bgm_player)
	bgm_player.sync(bout.round.bgm)


## The round's sounds of this frame after its step: phase 6's, the K.O. replay's, the K.O. text's narrator line (FUN_00276d60),
## a fighter's own bank (FUN_0027d1b0: the battle load's counter 0x47 and the K.O. replay's narrator task after its line (entry 1),
## phase 5's result task (entry 0)), then the frame's key-ons (`keyons`) unless the replay's stop keyed them before the step.
func round_sounds() -> void:
	var r := host.bout.round
	if r.narrator >= 0 and sound:          # phase 6's, the K.O. replay's, the K.O. text's narrator line (FUN_00276d60)
		play_narrator(sound.narrator(r.narrator))
	var own := r.own_sound                                # a fighter's own bank (FUN_0027d1b0): the battle load's counter 0x47
	if own.x >= 0 and sound:                              # and the K.O. replay's narrator task after its line (entry 1), phase 5's
		if SoundSE.allowed(host.bout.vm):                 # result task (entry 0);
			room.stop_stream(NARRATOR)                    # FUN_002775f8 first stops the voice stream DAT_005294c0 (the narrator's)
		play_sound(sound.char_request(own.x, own.y))
	var t := host.bout.training
	if t:                                                 # the training's CPU mode changes (FUN_0019f3a0(0), the gate FUN_00277b38)
		while t.moves > 0:
			t.moves -= 1
			if sound:
				play_sound(sound.sub0_request(Training.CURSOR_SOUND))
	keyons()


## RoundFlow.keyons: the system sounds (FUN_0027ca38, SoundSE.system_request) and the system bank's entries (FUN_00275860,
## SoundSE.entry_request), centred at the default volume, after their delays (VoiceMix.waiting: asked in frame F, a request with
## the delay d keys on in frame F + d [L]).
func keyons() -> void:
	if sound == null:
		return
	for k in host.bout.round.keyons:
		play_sound(sound.system_request(k.y, k.z) if k.x == RoundFlow.KEY_SYSTEM else sound.entry_request(k.y, k.z))


## FUN_0027ce18's stops [B03 0x27c860] (RoundFlow.stop_system): the voice group of the system bank and the fighters' own, and the
## narrator's line.
func stop_system() -> void:
	room.mix().stop_groups([SoundSE.SYSTEM_GROUP])
	room.stop_stream(NARRATOR)


## FUN_0027ccc0(!streams) [B03 0x27c708] (RoundFlow.stop_all): the voice groups of both sides, 10 and the stage's loops, with
## `streams` both sides' streamed lines and voice sequences, and every key-on still waiting.
func stop_all(streams := true) -> void:
	room.mix().stop_groups(VoiceMix.ALL_STOP)
	if host.stage_sound:
		host.stage_sound.playing.clear()
	for s in 2 if streams else 0:
		room.stop_stream(_line(s))
		if voices[s]:
			voices[s].stop()
	room.mix().drop_waiting()


## FUN_0027cd98(s, 2, 0) [B03 0x27c7e0]: side `s`'s sounds stopped, before its files change (RoundFlow.reload) and between the phases (stop_sides):
## its voice groups s + 1 / 3 / 5 (steps, weapon and gear, voice), its streamed line, its voice sequence and its mouth, and every
## key-on still waiting, whosever.  [C code]
func stop_side(s: int) -> void:
	room.mix().stop_groups([s + 1, s + 3, s + 5])
	room.stop_stream(_line(s))
	if voices[s]:
		voices[s].stop()
	var task := host.rigs[s].fm.task_2nd if s < host.rigs.size() else null
	if task and task.face:
		task.face.stop_lips()
	room.mix().drop_waiting()
