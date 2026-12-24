class_name ArcadeSound
extends Node
## The arcade's sound (game/arcade.gd): the game's music (GameFlow.bgm, Bgm) on a BgmPlayer, in a bout too (the bout's RoundFlow
## steps the same Bgm, the viewer's BoutSound leaves its player to this one), and the sounds the flow asks for outside a bout
## (GameFlow.take_sounds): the system sounds (FUN_0027ca38 [B03 0x27c480], SoundSE.system_request: the continue's numbers, the
## game over's letters) centred at the default volume, a delayed one `delay` frames later (VoiceMix.waiting), the global bank's entries (FUN_0027d318, SoundSE.global_request: Legend's name entry; FUN_0027c8c8 [0x27c310],
## SoundSE.sub0_request: sub-bank 0's interface sounds, the curtain's, the challenger's 0x1a, the menus', the rankings') at the
## default volume x their bus's gain, and the narrator's streamed lines on a channel of their own (FUN_00276d60 [B03]: GAME
## OVER's, NAMCO's and the title's lines at SoundBus.narrator_vol; FUN_00276e48: Legend's music lines at SoundBus.music_vol).
## Without the converted banks (tools/se_export.py, convert.py --audio) all of it stays silent.

const NARRATOR := "narrator"               # `room`'s stream channel

var sound: SoundSE                         # null: no banks
var bgm_player: BgmPlayer
var room := VoiceRoom.new()                # the voices and the streamed lines
var ui_room := VoiceRoom.new()             # the pause menu's (`ui_sound`), heard while the tree is paused


func _init() -> void:
	add_child(room)
	ui_room.apart = true
	ui_room.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui_room)


func _ready() -> void:
	sound = SoundSE.new()
	if not sound.ready():
		sound = null
	bgm_player = BgmPlayer.new()
	bgm_player.enabled = sound != null
	if sound:
		bgm_player.audio_dir = sound.audio_dir
	add_child(bgm_player)


## Sub-bank 0's entry `n` at once in the room that plays while the tree is paused (the pause menu's interface sounds: the flow's
## sound list waits for the paused frame), on its bus in `buses`.
func ui_sound(n: int, buses: SoundBus) -> void:
	if sound:
		_play(sound.sub0_request(n), buses, ui_room)


## Sub-bank 0's entry `n` at once on its bus in `buses` (none: the default volume alone): a view's own sounds without the flow
## (the character select run on its own).
func sub0_sound(n: int, buses: SoundBus = null) -> void:
	if sound:
		_play(sound.sub0_request(n), buses)


## Every sound and the music stopped, the waiting ones dropped (the pause menu's return to the title), the music player then
## following `g` (the fresh flow's Bgm) from its next start.
func stop_all(g: Bgm) -> void:
	room.silence()
	ui_room.silence()
	bgm_player.stop()
	bgm_player.serial = g.serial
	bgm_player.stream = null
	bgm_player.started = false


## After each of the flow's frames: the frame's sounds key on, the music follows the Bgm.
func frame(flow: GameFlow) -> void:
	room.buses = flow.bgm.buses                 # the reverb's level and the voices' gains, also while nothing keys on
	for s in flow.take_sounds():
		if sound == null:
			continue
		if s.x == BattleText.SOUND_NARRATOR or s.x == BattleText.SOUND_MUSIC:   # a stream: its own level, on no bus
			var line := sound.narrator(s.y)
			if not line.is_empty():
				room.mix().stop_groups([SoundSE.SYSTEM_GROUP])   # FUN_0027c860 first, its dummy 0x35 with it
				_play(sound.system_request(RoundFlow.REPLAY_END_SOUND), flow.bgm.buses)
				room.stream(NARRATOR, line.stream, flow.bgm.buses.narrator_vol() if s.x == BattleText.SOUND_NARRATOR else SoundBus.music_vol())
			continue
		var req: Dictionary
		match s.x:
			BattleText.SOUND_GLOBAL:
				req = sound.global_request(s.y, s.z)
			BattleText.SOUND_SUB0:
				req = sound.sub0_request(s.y)
			_:
				req = sound.system_request(s.y, s.z)
		_play(req, flow.bgm.buses)
	bgm_player.sync(flow.bgm)


## `req` keyed on in `where` (the game's room) on the buses `buses`.
func _play(req: Dictionary, buses: SoundBus = null, where: VoiceRoom = room) -> void:
	if not req.is_empty():
		where.buses = buses
		where.key_on(req)
