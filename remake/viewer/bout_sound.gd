class_name BoutSound
extends RefCounted
## The sounds of the viewer's bout (BoutViewer.audio, docs/05 5.1 - 5.4): the SE pool (SPU2 voices, AudioStreamPlayer3D) and
## the narrator's stream channel, the fighters' sound commands, voice lines and vtb sequences (VoiceSeq) with their lip sync, the
## round's system sounds and their delayed key-ons, the stage's loop voices and positional one-shots (StageSound), the sound
## engine's buses (Bgm.buses, SoundBus) over every voice, and a stand-alone bout's BGM player (BgmPlayer).  Its players are
## children of the viewer (`host`); the viewer keeps the stage objects (StageSound, StageFx, StageAnim) and the effects that mix
## sounds with dust, grass and breath (_foot_events, _spark_step, _stage_event), which key their sounds on here.
## Without the converted banks (tools/se_export.py, --sound=off) `sound` is null and nothing plays.

const SOUND_VOICES := 16
const SE_COMMANDS := [2000, 2022]   # PLAY_SE, PLAY_SE_LOOP (FUN_0027b4b0)
const SE_STOP_LOOP := 2023
const SE_STOP := 2013
const VOICE_LINE := 2001                # FUN_0027bc90: voice id, [variant]
const DUST_SOUND := {6016: [5, 0x10d], 6017: [5, 0x10d], 6018: [6, 0xffff], 6019: [6, 0xffff], 6022: [4, 0x10c], 6025: [4, 0x10d],
	6026: [6, 0x10d]}                   # sc3_cmd_exec: the argument and the highest id
const VOICE_SEQ := 2015                 # FUN_00278588: group, [variant + 1] (none = the group's next)
const SURFACES := 0x425d20           # DAT_00425d20 (s32 [side]): the surface class under each fighter (StagePush)

var host: BoutViewer                # the viewer: its bout, rigs, camera and stage objects; the players' parent
var sound: SoundSE                  # the sound effects (assets/sounds, SoundSE), null without the converted banks
var sound_off := false              # --sound=off: no sound effects
var english := true                 # --lang=ja|en: the voice language flag (DAT_00419840): 1 = the second voice set of the fighters that have one
var sound_players: Array = []       # AudioStreamPlayer3D pool (SPU2 voices)
var narrator_player: AudioStreamPlayer3D   # the narrator's own channel (stream channel 1, outside the SE pool; Round.narrator_busy)
var bgm_player: BgmPlayer           # a stand-alone bout's BGM stream (RoundFlow.bgm, Bgm; stream channel 0), made at its first frame
var sound_loops: Array = [null, null]   # per side: command 2022's looping sound (FUN_0027b4b0 with a handle, 0x53c648 + side x 0x24)
var loop_players: Array = []        # [[voice, AudioStreamPlayer3D, bus]] of the stage's loop voices
var delayed := []                    # [frames left, request]: key-ons waiting for their delay (RoundFlow.keyons, `keyons`)
var voices: Array[VoiceSeq] = [null, null]  # each side's vtb sequences (extras.sc3_sound.voice_groups / voice_seqs)
var breathe: Callable               # FUN_0015c928(0.4, side) after a table line's key-on (BoutViewer._breathe), side -> void


func _init(h: BoutViewer) -> void:
	host = h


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
	return narrator_player != null and is_instance_valid(narrator_player) and narrator_player.playing


## The sound commands of both sides (each on its bout side's SE side).
func commands() -> void:
	if sound == null:
		return
	var rigs := host.rigs
	for s in rigs.size():
		_side_sounds(rigs[s].fm, s, rigs[s].node, voices[s])


## DAT_00425d20[side]: the surface class under the fighter's root, which the stage push writes (StagePush maps its globals);
## without a stage push the game's zeroed word, 0.
static func surface(m: EeMem, s: int) -> int:
	var at := MotionVM.g(SURFACES) + 4 * s
	return maxi(0, m.s32(at)) if m.has(at, 4) else 0


## One side's sound commands (FUN_0027b4b0 at the fighter, the looping one in the side's handle, 2023 / 2013 stop): SE side `s`,
## the fighter's surface DAT_00425d20[s], its own attack state.
## The SE id a dust or impact command asks FUN_0027b4b0 for, -1 none.
static func dust_sound(args: PackedInt32Array) -> int:
	var how: Array = DUST_SOUND.get(args[0], [])
	if how.is_empty() or args.size() <= int(how[0]):
		return -1
	var id := EeMem.s16v(args[how[0]])
	return id if id <= int(how[1]) else -1


func _side_sounds(fm: FighterMotion, s: int, node: Node3D, seq: VoiceSeq) -> void:
	var under := surface(fm.m, s)
	for e in fm.effects:
		var id := int(e[1])
		var a: PackedInt32Array = e[2]
		if id in SE_COMMANDS and a.size() > 1:
			var p: AudioStreamPlayer3D = null
			for r in sound.request(a[1], s, under, sound_state(fm.m, fm.f, s)):
				r["side"] = s
				p = play_sound(r, node.global_position + Vector3(0, 1.0, 0))
			if id == 2022 and p:
				if sound_loops[s] and sound_loops[s] != p:
					(sound_loops[s] as AudioStreamPlayer3D).stop()
				sound_loops[s] = p
		elif dust_sound(a) >= 0:
			for r in sound.request(dust_sound(a), s, under, sound_state(fm.m, fm.f, s)):
				r["side"] = s
				play_sound(r, node.global_position + Vector3(0, 0.5, 0))
		elif id == VOICE_LINE and a.size() > 1:
			voice_line(a[1], a[2] if a.size() > 2 else 0, s)
		elif id == VOICE_SEQ and a.size() > 1 and seq:
			seq.request(a[1], a[2] - 1 if a.size() > 2 else -1)
		elif id == SE_STOP_LOOP and sound_loops[s]:
			(sound_loops[s] as AudioStreamPlayer3D).stop()
			sound_loops[s] = null
		elif id == SE_STOP:
			for pl in sound_players:
				(pl as AudioStreamPlayer3D).stop()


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
				play_sound(sound.positional(int(e[0]), e[1], host.game_eye(), host.sound_target()), e[1])
		q.clear()


## FUN_0027c690: key on the stage's loop voices (stage-bank entries; the looping ones loop), from their start when they play
## (a second key-on: the demonstration's frame 0).  A flow's bout at its battle load's end (RoundFlow.loops_start, the game's
## place: regression, the port keyed them at the stage's load and the VS screen's first frame played them at the last bout's
## bus level); a bare bout, without a load, at the stage's load, before the bout and its buses (Bgm.buses).
func start_loops(ramp := true) -> void:
	var stage_sound := host.stage_sound
	if not loop_players.is_empty():
		stage_sound.start(ramp)
		for vp in loop_players:
			var on: AudioStreamPlayer3D = vp[1]
			on.volume_db = linear_to_db(0.0)
			on.play()
		return
	for v in stage_sound.start(ramp):
		var r := sound.stage_request(int(v.index))
		if r.is_empty():
			continue
		var pl := AudioStreamPlayer3D.new()
		pl.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		pl.stream = r.stream
		pl.volume_db = linear_to_db(0.0)
		host.add_child(pl)
		pl.play()
		loop_players.append([int(v.voice), pl, int(r.get("bus", -1))])


## FUN_0015f238 and FUN_00279958 each frame: the sound objects move the slots or ask for one-shots, the loop voices take
## their volume (x their bus's gain, SoundBus.gain) and their place (Godot pans by it).
func loop_mix(tasks := true) -> void:
	var stage_sound := host.stage_sound
	if stage_sound == null:
		return
	var eye := host.game_eye()
	var motion := host.stage_anim.scene_motion()
	if tasks:                                             # StgSnd (type 68) is one of the stage's tasks
		stage_sound.step(1.0 / 59.94, eye, host.stage_anim.world, motion)
	for e in stage_sound.sounds:
		if sound:
			play_sound(sound.positional(int(e[0]), e[1], eye, host.sound_target()), e[1])
	stage_sound.sounds.clear()
	for vp in loop_players:
		var m := stage_sound.mix(int(vp[0]), eye, host.sound_target(), motion)
		var pl: AudioStreamPlayer3D = vp[1]
		pl.global_position = motion * (stage_sound.slots[int(vp[0])] as Vector3)
		var g := stage_sound.buses.gain(int(vp[2])) if stage_sound.buses else 1.0
		pl.volume_db = linear_to_db(maxf(float(m.volume) * g, 1e-5))


## The voiceseq task (FUN_00277fa8) once a frame: the sequences' lines that are due.
func voice_tick() -> void:
	var rigs := host.rigs
	for s in rigs.size():
		var vs: VoiceSeq = voices[s]
		if vs:
			for d in vs.tick():
				voice_line(d[0], d[1], s)
				_mirror_line(rigs[s].fm, d[0], d[1])


## The voiceseq task's line while the K.O. replay records (FUN_002779f0 [B03; A10 0x277fa8]: FUN_00218e30 of {2001, id,
## variant}), after its own voice record.
func _mirror_line(fm: FighterMotion, id: int, variant: int) -> void:
	if host.bout and fm:
		var rp := host.bout.round.replay
		if rp.state() == KoReplay.RECORDING:
			rp.late_event([KoReplay.EV_COMMAND, fm.m.u8(fm.f + MotionVM.F_SLOT) & 1, PackedInt32Array([2001, id, variant])])


## FUN_0027bc90's ported part: ids with 0x4000 drive the face (0x4001 the eyelid mode, 0x4002 the openness +0x465c = variant
## / 65535, then FUN_001d40b8(variant) as a command's expression); ids below 0x100d play the side's voice line (under the
## replay's freeze the side's last one; else after the battle's own picks, SoundSE.battle_line) centred, at the volume 1.0 and the
## pitch min(1 + fighter +0x2614 / 8, 1.05) (the key-on's pan 0, B03 0x27b6d8; regression: they played in 3D at the fighter,
## fading with the camera's distance); 0x200e / 0x200f / 0x2010 stream their voice.afs line with its lip sync on the second
## channel, centred too (FUN_002772f0 [B03] sets the ADX handle's output volume and no pan; FUN_00277090 passes the fighter's
## read buffer +0x431c, not a place; regression: they played at the fighter, panned by its direction).  A table line's key-on
## breathes (FUN_0015c928(0.4, side), `breathe`; not the streamed lines nor the 0x4000 ids).  Not ported: DAT_00419e38's override.
func voice_line(id: int, variant: int, s := 0) -> void:
	var bout := host.bout
	var fm := host.rigs[s].fm
	var f := fm.f
	var fc := fm.task_2nd.face if fm.task_2nd else null
	if id & 0x4000:
		if fc:
			if id == 0x4001:
				fc.blink_mode(f, variant)
			elif id == 0x4002:
				fm.m.wf(f + 0x465c, clampf(float(variant & 0xffff) / 65535.0, 0.0, 1.0))
			fc.expression(f, variant, true)
		return
	if id in SoundSE.STREAMED:                                # FUN_002778a8: voice.afs (convert.py --audio), the side's
		var cid := fm.m.s16(f + 0x2332) if fm.m.s16(f + 0x2332) != 0 else fm.m.s16(f + WeaponTable.F_LAYER_ID)
		var sr := sound.stream_line(id, variant, cid, 1 if english else 0)
		sr["side"] = s
		if sr.has("stream") and buses():                      # stream level (FUN_00276b00 [B03], SoundBus.line_vol)
			sr.out_vol = buses().line_vol(s)
		if sr.has("stream") and play_centred(sr) and fc and not (sr.lips as Dictionary).is_empty():
			fc.lips_b = LipSync.new(sr.lips)
			fc.lips_b.start(0, 0, 1.0)
		return
	var rp: KoReplay = bout.round.replay if bout else null
	var pitch := SoundSE.voice_pitch(fm.m, f)
	var req: Dictionary
	if rp and bout.round.frozen():                      # FUN_0027b6d8 under the replay's freeze: the side's last line
		var vs: Array = rp.voices[s & 1]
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
			rp.voice(s, int(req.sub), int(req.index), pitch)
	var keyed := not req.is_empty() and (bout == null or SoundSE.allowed(bout.vm))
	if not req.is_empty():
		req["side"] = s
	var p := play_centred(req)
	if p:
		p.pitch_scale = pitch
		if fc and fc.lips:                                  # FUN_00273c78 -> FUN_00284318: the line's mouth
			fc.lips.start(int(req.sub), int(req.index), p.pitch_scale)
	if keyed and breathe.is_valid():                      # the key-on FUN_00274f08 went out (both branches, B03 0x27b6d8):
		breathe.call(s)                                   # FUN_0015c928(0.4, side), whether or not this machine has the sound


## Plays `req` at `at` on a voice of the SE pool (the least recently started when all play), or on `channel`, a player of
## its own that the pool never steals nor stops (the narrator's stream channel); null without a stream.  Every key-on asks
## the sound engine's gate first (SoundSE.allowed, FUN_002780f0: an attract bout without SOUND IN ATTRACT MODE is silent;
## regression: only the BGM asked it); a stop passes.
func play_sound(req: Dictionary, at: Vector3, channel: AudioStreamPlayer3D = null) -> AudioStreamPlayer3D:
	if req.has("stop"):                                      # SE class 0x2000 (every sound, the stage loops too [L]) / 0x1000
		for pl in sound_players:                             # (the side's; the viewer's one fighter: all of them)
			(pl as AudioStreamPlayer3D).stop()
		if int(req.stop) < 0:
			for vp in loop_players:
				(vp[1] as AudioStreamPlayer3D).stop()
		return null
	if req.is_empty() or req.get("stream") == null or (host.bout and not SoundSE.allowed(host.bout.vm)):
		return null
	if sound_players.is_empty():
		for i in SOUND_VOICES:
			sound_players.append(_new_voice())
	var pick: AudioStreamPlayer3D = channel if channel else sound_players[0]
	if channel == null:
		for pl in sound_players:
			if not (pl as AudioStreamPlayer3D).playing:
				pick = pl
				break
		sound_players.erase(pick)
		sound_players.append(pick)                           # the pool's order: the least recently started first
	pick.stream = req.stream
	pick.pitch_scale = 1.0
	pick.volume_db = 0.0
	pick.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	if req.has("pitch"):                                     # FUN_0027c460: the game's own distance volume and pitch; Godot
		pick.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED   # pans by the direction (the game's pan word [L])
		pick.volume_db = linear_to_db(minf(float(req.volume), 1.0))   # [H: the key-on clamps]
		pick.pitch_scale = float(req.pitch)
	pick.global_position = at
	if req.has("pan") and not req.has("pitch"):             # a fixed pan (0x7a's layers): beside the camera, +-64 = full side
		var camera := host.camera
		pick.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		pick.volume_db = linear_to_db(float(req.get("volume", 1.0)))
		pick.global_position = camera.global_position + camera.global_transform.basis.x * (float(req.pan) / 64.0) \
				- camera.global_transform.basis.z * 0.1
	if req.has("out_vol"):                                   # an ADX stream of voice.afs (the narrator's, a fighter's line):
		pick.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED   # its own level in 0.1 dB, on no bus, not by the
		pick.volume_db = float(req.out_vol) / 10.0          # distance [L: CRI's one output volume a start]
	pick.set_meta("bus", int(req.get("bus", -1)))
	pick.set_meta("side", int(req.get("side", -1)))          # `stop_side`; -1 none's
	set_base_db(pick, pick.volume_db)
	pick.play()
	return pick


## A voice's own level `db` (the request's volume), heard x its bus's gain (`_bus_gain`).
func set_base_db(pl: AudioStreamPlayer3D, db: float) -> void:
	pl.set_meta("base_db", db)
	_bus_gain(pl)


## The bout's buses (Bgm.buses: the game's in a game), null before the bout.
func buses() -> SoundBus:
	var bout := host.bout
	return bout.round.bgm.buses if bout and bout.round and bout.round.bgm else null


## The voice's level x its bus's gain (SoundBus.gain: the bus's volume, the sliders included, and its parents'); a request
## without a bus (the streamed lines of voice.afs) keeps its own level.
func _bus_gain(pl: AudioStreamPlayer3D) -> void:
	var b := buses()
	if b == null or not pl.has_meta("base_db"):
		return
	pl.volume_db = float(pl.get_meta("base_db")) + linear_to_db(maxf(b.gain(int(pl.get_meta("bus", -1))), 1e-5))


## The sliders move the buses every frame (SoundBus.frame): the playing voices follow them.
func bus_mix() -> void:
	for pl in sound_players:
		if (pl as AudioStreamPlayer3D).playing:
			_bus_gain(pl)


func _new_voice() -> AudioStreamPlayer3D:
	var pl := AudioStreamPlayer3D.new()
	pl.unit_size = 10.0
	host.add_child(pl)
	return pl


## FUN_00276d60 [B03]: the narrator's streamed line `req` (SoundSE.narrator) centred on the narrator's channel at its stream
## level (SoundBus.narrator_vol: about the system sounds' BATTLE n / FIGHT!! less 0.9 dB; regression: it played at 0 dB, some
## 9 dB above them); null without its stream.
func play_narrator(req: Dictionary) -> AudioStreamPlayer3D:
	if not req.is_empty() and buses():
		req.out_vol = buses().narrator_vol()
	return play_centred(req, narrator_voice())


## A sound keyed on centred at the default volume (FUN_0027d1b0's own-bank entry, the system sounds) or at its stream level
## `out_vol` (the narrator's line, `play_narrator`) beside the camera; null without its stream.
func play_centred(req: Dictionary, channel: AudioStreamPlayer3D = null) -> AudioStreamPlayer3D:
	if req.is_empty():
		return null
	req.pan = 0.0
	req.volume = 1.0
	return play_sound(req, host.camera.global_position, channel)       # at the listener, a camera shake included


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
	if r.narrator >= 0 and sound and host.camera:          # phase 6's, the K.O. replay's, the K.O. text's narrator line (FUN_00276d60)
		play_narrator(sound.narrator(r.narrator))
	var own := r.own_sound                                # a fighter's own bank (FUN_0027d1b0): the battle load's counter 0x47
	if own.x >= 0 and sound and host.camera:              # and the K.O. replay's narrator task after its line (entry 1), phase
		if SoundSE.allowed(host.bout.vm) and narrator_player and is_instance_valid(narrator_player):   # 5's result task (entry 0);
			narrator_player.stop()                        # FUN_002775f8 first stops the voice stream DAT_005294c0 (the narrator's)
		play_centred(sound.char_request(own.x, own.y))
	var t := host.bout.training
	if t:                                                 # the training's CPU mode changes (FUN_0019f3a0(0), the gate FUN_00277b38)
		while t.moves > 0:
			t.moves -= 1
			if sound and host.camera and SoundSE.allowed(host.bout.vm):
				play_centred(sound.sub0_request(Training.CURSOR_SOUND))
	if not r.sounds_stop:                                 # the battle load's 0x1c now; one beside the replay's stop after it
		keyons()


## RoundFlow.keyons: the system sounds (FUN_0027ca38, SoundSE.system_request) and the system bank's entries (FUN_00275860,
## SoundSE.entry_request), centred at the default volume; a request with a delay waits in `delayed` that many frames (the
## key-on task asleep, +0x25 = 5: created in frame F, it keys on in frame F + delay [L]).  The gate is asked at the key-on.
func keyons() -> void:
	if sound == null or host.camera == null:
		return
	for k in host.bout.round.keyons:
		var req := sound.system_request(k.y, k.z) if k.x == RoundFlow.KEY_SYSTEM else sound.entry_request(k.y, k.z)
		if req.is_empty():
			continue
		if int(req.delay) > 0:
			delayed.append([int(req.delay), req])
		else:
			play_centred(req)


## Once a frame, before the frame's own key-ons: each waiting request counts down and keys on at 0.
func delayed_tick() -> void:
	var due := []
	for d in delayed:
		d[0] = int(d[0]) - 1
		if int(d[0]) <= 0:
			due.append(d)
	for d in due:
		delayed.erase(d)
		play_centred(d[1])


## The K.O. replay's end (RoundFlow.sounds_stop: FUN_0027ce18, FUN_0027cd98 for both sides): the SE pool, the streams (the
## narrator's channel), each side's voice sequences and lip-sync channels; not the stage's loops.
func stop_sounds() -> void:
	play_sound({stop = 0}, Vector3.ZERO)
	if narrator_player and is_instance_valid(narrator_player):
		narrator_player.stop()
	for vs in voices:
		if vs:
			vs.stop()
	for r in host.rigs:
		var face: FaceCtl = r.fm.task_2nd.face if r.fm.task_2nd else null
		if face:
			face.stop_lips()


## FUN_0027c7e0(s, 2, 0) [B03]: side `s`'s sounds stopped before its files change (RoundFlow.reload): what its scripts keyed on (the
## sound groups s + 1 / 3 / 5) and its looping sound, its line and stream, its voice sequence and its mouth.  [C code; the groups
## as the requests of its commands: L]
func stop_side(s: int) -> void:
	for pl in sound_players:
		if int((pl as AudioStreamPlayer3D).get_meta("side", -1)) == s:
			(pl as AudioStreamPlayer3D).stop()
	if sound_loops[s]:
		(sound_loops[s] as AudioStreamPlayer3D).stop()
		sound_loops[s] = null
	if voices[s]:
		voices[s].stop()
	var task := host.rigs[s].fm.task_2nd
	if task and task.face:
		task.face.stop_lips()


## The narrator's channel (FUN_00277318 / FUN_00276d60 on stream channel 1): a player of its own, so a busy SE pool or an SE
## stop never cuts the line nor frees `RoundFlow.narrator_busy` early [L: the game's stop FUN_0027ccc0 (SE groups, stage loops,
## the sides' voices) does not name the narrator's channel].
func narrator_voice() -> AudioStreamPlayer3D:
	if narrator_player == null or not is_instance_valid(narrator_player):
		narrator_player = _new_voice()
	return narrator_player
