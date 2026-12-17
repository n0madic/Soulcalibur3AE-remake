class_name ArcadeSound
extends Node
## The arcade's sound (game/arcade.gd): the game's music (GameFlow.bgm, Bgm) on a BgmPlayer, in a bout too (the bout's RoundFlow
## steps the same Bgm, the viewer's BoutSound leaves its player to this one), and the sounds the flow asks for outside a bout
## (GameFlow.take_sounds): the system sounds (FUN_0027ca38 [B03 0x27c480], SoundSE.system_request: the continue's numbers, the
## game over's letters) centred at the default volume, a delayed one `delay` frames later (the key-on task asleep, as the
## viewer's), the global bank's entries (FUN_0027d318, SoundSE.global_request: Legend's name entry; FUN_0027c8c8 [0x27c310],
## SoundSE.sub0_request: sub-bank 0's interface sounds, the curtain's, the challenger's 0x1a, the menus', the rankings') at the
## default volume x their bus's gain, and the narrator's streamed lines on a channel of their own (FUN_00276d60 [B03]: GAME
## OVER's, NAMCO's and the title's lines at SoundBus.narrator_vol; FUN_00276e48: Legend's music lines at SoundBus.music_vol).
## Without the converted banks (tools/se_export.py, convert.py --audio) all of it stays silent.

const MIX_BUS := "Master"

var sound: SoundSE                         # null: no banks
var bgm_player: BgmPlayer
var narrator_player: AudioStreamPlayer
var ui_player: AudioStreamPlayer           # the pause menu's sounds (`ui_sound`), heard while the tree is paused
var delayed := []                          # [frames left, request]
var _players: Array[AudioStreamPlayer] = []


func _ready() -> void:
	sound = SoundSE.new()
	if not sound.ready():
		sound = null
	bgm_player = BgmPlayer.new()
	bgm_player.enabled = sound != null
	if sound:
		bgm_player.audio_dir = sound.audio_dir
	add_child(bgm_player)
	narrator_player = AudioStreamPlayer.new()
	narrator_player.bus = MIX_BUS
	add_child(narrator_player)
	ui_player = AudioStreamPlayer.new()
	ui_player.bus = MIX_BUS
	ui_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui_player)


## Sub-bank 0's entry `n` at once on a player that plays while the tree is paused (the pause menu's interface sounds: the flow's
## sound list waits for the paused frame), at the default volume x its bus's gain in `buses`.
func ui_sound(n: int, buses: SoundBus) -> void:
	if sound:
		_play(sound.sub0_request(n), ui_player, buses)


## Sub-bank 0's entry `n` at once on a free player of the pool, at the default volume x its bus's gain in `buses` (none: the
## default volume alone): a view's own sounds without the flow (the character select run on its own).
func sub0_sound(n: int, buses: SoundBus = null) -> void:
	if sound:
		_play(sound.sub0_request(n), null, buses)


## Every sound and the music stopped, the waiting ones dropped (the pause menu's return to the title), the music player then
## following `g` (the fresh flow's Bgm) from its next start.
func stop_all(g: Bgm) -> void:
	delayed.clear()
	for p in _players + [narrator_player, ui_player, bgm_player]:
		p.stop()
	bgm_player.serial = g.serial
	bgm_player.stream = null
	bgm_player.started = false


## After each of the flow's frames: the waiting sounds count down, the frame's sounds key on, the music follows the Bgm.
func frame(flow: GameFlow) -> void:
	var due := []
	for d in delayed:
		d[0] = int(d[0]) - 1
		if int(d[0]) <= 0:
			due.append(d)
	for d in due:
		delayed.erase(d)
		_play(d[1], null, flow.bgm.buses)
	for s in flow.take_sounds():
		if sound == null:
			continue
		if s.x == BattleText.SOUND_NARRATOR or s.x == BattleText.SOUND_MUSIC:   # a stream: its own level, on no bus
			var line := sound.narrator(s.y)
			if not line.is_empty():
				line.out_vol = flow.bgm.buses.narrator_vol() if s.x == BattleText.SOUND_NARRATOR else SoundBus.music_vol()
			_play(line, narrator_player, flow.bgm.buses)
			continue
		var req: Dictionary
		match s.x:
			BattleText.SOUND_GLOBAL:
				req = sound.global_request(s.y, s.z)
			BattleText.SOUND_SUB0:
				req = sound.sub0_request(s.y)
			_:
				req = sound.system_request(s.y, s.z)
		if req.is_empty():
			continue
		if int(req.get("delay", 0)) > 0:
			delayed.append([int(req.delay), req])
		else:
			_play(req, null, flow.bgm.buses)
	bgm_player.sync(flow.bgm)


## `req`'s stream keyed on centred at the default volume x its bus's gain (`buses`, SoundBus.gain: the system sounds' buses 15
## / 5 no slider moves), or at an ADX stream's own level `out_vol` (0.1 dB), on `channel` or a free player of the pool.
func _play(req: Dictionary, channel: AudioStreamPlayer = null, buses: SoundBus = null) -> void:
	if req.is_empty() or req.get("stream") == null:
		return
	var p := channel if channel else _free_player()
	p.stream = req.stream
	if req.has("out_vol"):
		p.volume_db = float(req.out_vol) / 10.0
	else:
		p.volume_db = linear_to_db(maxf(buses.gain(int(req.get("bus", -1))), 1e-5)) if buses else 0.0
	p.play()


func _free_player() -> AudioStreamPlayer:
	for p in _players:
		if not p.playing:
			return p
	var p := AudioStreamPlayer.new()
	p.bus = MIX_BUS
	add_child(p)
	_players.append(p)
	return p
