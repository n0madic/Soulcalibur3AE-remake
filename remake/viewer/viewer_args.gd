class_name ViewerArgs
## The viewer's command line (after `--`; FrameBench.user_args, a bench build's own flags too).  `parse` puts the flags that make
## the bout (the files, the kind of bout) into a BoutSetup, which BoutSetup.resolve merges with a scene's handoff
## (BoutViewer.next_bout), and the viewer's own options straight onto its members, only those the line names (members a test set
## before stay).  The same line reaches the arcade (game/arcade.gd), the select (select/select.gd) and the Legend flow
## (game/legend_flow.gd), which read their own flags (OTHER_FLAGS); any other flag, or a flag in another form than FLAGS gives it,
## is warned about and left out.
##
## The bout:
## --stage=res://assets/stage_0000.glb  --fighter=res://assets/fighter_0119.glb  --motions=res://assets/motions_0629.glb (another
## fighter's large motion pack, fighter_0074 = Xianghua; copy the files from work/dvd/assets first; default the fighter's own,
## `cli_motions`)  --weapon=res://assets/weapon_0371.glb (another weapon of the fighter's group, WEAP slot 368 + 8 r + j; default
## the costume's; the fighter glb is the body, WeaponAttach puts the weapon on it).
## --p2=res://assets/fighter_0014.glb (the other fighter; default the same one) --p2-motions=res://assets/motions_0610.glb (its
## motions; default the catalog's) --p2-weapon=res://assets/weapon_0377.glb (its weapon).
## --exhibition[=SCENE] (the console's martial-arts demo, EndingScene: the a3 scene SCENE, default 0xa1 Kilik vs Xianghua, 0xa0
## Lizardman's, from exhibition_NNNN.glb in phase 0x19 on the game's camera, again from its start once it ends; the fighters and
## the stage default to the scene's and P1's home stage, --fighter / --p2 / --stage replace them).
## --demo[=ID] (the console's demonstration of one fighter, game mode 10, EnbuDemo: fighter ID's kata (default 0x24 Zasalamel; the
## console's attract plays 0x24, 0x23, 0x22) from its small KH11 pack on its MODE DATA record's stage and place, under the pack's
## camera track, the other side absent, again from its start once it ends; needs make import's assets/data/mode_data.bin).
## --legend=STR,DEX,VIT,LUC[:STR,DEX,VIT,LUC] (the Legend mode's bout, Bout.legend: this fighter the human with the first stats,
## the other the computer with the second, default the same; one round, 50 s, the skills and the maximum life; a bare --legend is
## the select's Legend mode).
## --training[=SECONDS] (the training's bout, Bout.set_training: this fighter the human, the other the computer driven by the AI,
## the time SECONDS (ROUND TIME <TRAINING>, default 300, below 200 300) over the rounds; 1 + left / right with 1 held change the
## computer's mode, CPU STAND takes no input).
##
## The viewer:
## --clip=clip_006  --time=0.5 (play the clip from its start to t seconds, then pause)  --yaw=0.6 --pitch=0.1 --dist=3.4
## --height=1.0 (camera; yaw in radians from the fighter's facing)  --side=2 (this fighter is the bout's P2, at P2's start, the --p2
## fighter P1; default P1; not in a demo, an exhibition or a flow)  --pos=x,z or x,y,z (fighter position instead of the stage
## start, facing +Z)  --track=res://assets/track_0103.csv (follow a stage camera track)  --camera=bout (the game's GameCamera)
## --camera=showcase[=N] (the director's showcase, request N)  --camera=intro=<a4 track file> / --camera=panorama=<file> (the
## director's track slot)  --break=G (break group G of the stage's breakables in front of the fighter)  --wall=G / --wall-break=G
## (crack / break the stage's breakable walls of group G)  --breath=T (the fighter breathes T seconds on a stage with breath vapour)
## --splash (the stage's water or lava splash at the fighter)  --cascade=off (no falling-water streaks)  --grass=off (no drifting grass blades)
## --twister (command 5007 at the fighter)  --wall-hit (the wall-hit dust at the fighter)  --env=off (no gloss pass
## on the fighters)  --arcade-shadows (the fighters' shadows cut by the camera as in the arcade, whole without it)
## --light=off (the fighters under a plain white light and the stage on its vertex colours, not the stage's lights)
## --ik=off (no hand IK)  --eyes=off (the face bones keep the clip pose, the eyes do not look)  --face=off (no expression layers /
## smoothing)  --hands=off (the fingers at rest)  --mech=off / --mech=S,P (the weapon mechanisms at rest / script values 35, 36 = S
## and 37, 38 = P)  --glare=off (no weapon glare)  --value=I,V (status value I held at V)  --sound=off (no sound effects)
## --lang=ja|en (the voice set)  --voice=I[,V] (voice line I at the start)  --expression[=N] (command 1003's expression N, 0x31..
## eyelid modes)  --filter=off (no stage glow or distortion)  --stage-anim=off (stage nodes at rest)  --stage-time=T (run the
## stage animation T seconds before the first frame)  --swing=off (no spring physics)  --wind=off (no stage wind)  --attacks=off
## (no attack gusts)  --enbu[=resource id] (weapon-swing gusts of the demonstration modes, EnbuWind; ids: 4 / 5 / 0xf / 0x14 /
## 0x16 / 0x17 dual weapons, 0xb Ivy, 0xc Kilik, others one weapon)  --push=off (no world step: no body push, hits, 2ND task or
## round)  --legs=off (no foot plant / leg IK)  --fx=off (no fighter effects)  --look=off (no upper-body / head look at the
## opponent)  --vm=off (play raw clips with Left / Right instead of the motion-script VM)  --motion=0x1c (start this motion id on
## channel 0)  --pad=right,a (hold these pad inputs from the first frame: up down left right, the screen's, a b k g start)
## --pad-frames=N (release them after N VM ticks)  --phase=1 (the bare bout's phases start at phase N: 1 the round's intro with
## the round call's texts, BattleText)  --p2-pad=0x200 (the other fighter's held raw pad bits, FighterMotion.PAD_*; default none)
## or --p2-pad=<file> (its pads tick by tick from a PadRecord file)  --record-pads=<file> (both sides' pads of every tick, written
## at exit)  --screenshot=out.png (render, save, quit)  --shot-frames=N (the frames before the screenshot).

enum Form { VALUE, OFF, BARE, OPTIONAL }    # --flag=value, --flag=off, --flag, either --flag or --flag=value

## Every flag the viewer reads, by its name (the part before `=`), and its form.
const FLAGS := {
	# the bout (BoutSetup)
	"--stage": Form.VALUE, "--fighter": Form.VALUE, "--motions": Form.VALUE, "--weapon": Form.VALUE, "--p2": Form.VALUE,
	"--p2-motions": Form.VALUE, "--p2-weapon": Form.VALUE, "--legend": Form.OPTIONAL, "--exhibition": Form.OPTIONAL,
	"--demo": Form.OPTIONAL, "--training": Form.OPTIONAL,
	# the viewer
	"--clip": Form.VALUE, "--time": Form.VALUE, "--yaw": Form.VALUE, "--pitch": Form.VALUE, "--dist": Form.VALUE,
	"--height": Form.VALUE, "--pos": Form.VALUE, "--phase": Form.VALUE, "--p2-pad": Form.VALUE, "--record-pads": Form.VALUE,
	"--side": Form.VALUE, "--track": Form.VALUE, "--camera": Form.VALUE, "--break": Form.VALUE, "--wall": Form.VALUE,
	"--breath": Form.VALUE, "--wall-break": Form.VALUE, "--value": Form.VALUE, "--voice": Form.VALUE, "--lang": Form.VALUE,
	"--mech": Form.VALUE, "--stage-time": Form.VALUE, "--motion": Form.VALUE, "--pad": Form.VALUE, "--pad-frames": Form.VALUE,
	"--screenshot": Form.VALUE, "--shot-frames": Form.VALUE,
	"--swing": Form.OFF, "--wind": Form.OFF, "--env": Form.OFF, "--light": Form.OFF, "--grass": Form.OFF,
	"--cascade": Form.OFF, "--hands": Form.OFF, "--sound": Form.OFF, "--glare": Form.OFF, "--face": Form.OFF,
	"--eyes": Form.OFF, "--ik": Form.OFF, "--filter": Form.OFF, "--stage-anim": Form.OFF, "--attacks": Form.OFF,
	"--vm": Form.OFF, "--fx": Form.OFF, "--look": Form.OFF, "--push": Form.OFF, "--legs": Form.OFF,
	"--splash": Form.BARE, "--wall-hit": Form.BARE, "--twister": Form.BARE, "--arcade-shadows": Form.BARE,
	"--enbu": Form.OPTIONAL, "--expression": Form.OPTIONAL,
}
## The flags only the other scenes on the same command line read (--legend, --lang, --screenshot and --shot-frames they share
## with the viewer: FLAGS).
const OTHER_FLAGS := [
	"--coins", "--set", "--title", "--arcade-shot", "--now-loading", "--console-attract", "--demo-reel", "--touch",   # game/arcade.gd
	"--cursor", "--pick", "--confirm", "--stage-cell", "--training-side",                                   # select/select.gd
	"--run", "--skip-bouts",                                                                                # game/legend_flow.gd
]
const PAD_NAMES := {"up": FighterMotion.PAD_UP, "down": FighterMotion.PAD_DOWN, "left": FighterMotion.PAD_BACK,
		"right": FighterMotion.PAD_FORWARD, "a": FighterMotion.PAD_A, "b": FighterMotion.PAD_B, "k": FighterMotion.PAD_K,
		"g": FighterMotion.PAD_G, "start": Training.PAD_START}

static var _warned := {}                   # the flags warned about in this process (`_problem`): each viewer load parses again


## The bout `args` names (only what they name, the rest unset), its viewer options set on `v`.  Each flag that is not the viewer's
## or not in its form is added to `problems` and warned about (once in a process, `_problem`).
static func parse(args: PackedStringArray, v: BoutViewer, problems: Array = []) -> BoutSetup:
	var s := BoutSetup.new()
	for a in args:
		var name := a.get_slice("=", 0)
		var has_value := a.contains("=")
		var value := a.substr(name.length() + 1) if has_value else ""
		var why := _form_problem(name, has_value, value)
		if why != "":
			if why != "other":
				_problem(problems, a, why)
			continue
		match name:
			"--stage":
				s.stage = value
			"--fighter":
				s.fighter = value
			"--motions":
				s.motions = value
			"--weapon":
				s.weapon = value
			"--p2":
				s.p2 = value
			"--p2-motions":
				s.p2_motions = value
			"--p2-weapon":
				s.p2_weapon = value
			"--legend":                                 # bare: the select's Legend mode (select/select.gd)
				if has_value:
					s.legend = legend_stats(value)
			"--exhibition":                             # bare or empty: the default
				s.exhibition = _int(value) if value != "" else EndingScene.SCENE_DEMO_VERSUS
			"--demo":
				s.demo = _int(value) if value != "" else EnbuDemo.ATTRACT_FIGHTERS[1]
			"--training":
				s.training = Training.new(value.to_int() if has_value else Training.SETTING)
				s.mode = Training.MODE
				s.humans = [true, false]
			"--clip":
				v.start_clip = value
			"--time":
				v.seek_time = value.to_float()
			"--yaw":
				v.cam_yaw = value.to_float()
			"--pitch":
				v.cam_pitch = value.to_float()
			"--dist":
				v.cam_dist = value.to_float()
			"--height":
				v.cam_height = value.to_float()
			"--pos":
				var xz := value.split_floats(",")
				if xz.size() < 2:
					_problem(problems, a, "wants x,z or x,y,z")
					continue
				v.fighter_pos = Vector3(xz[0], 0, xz[1]) if xz.size() < 3 else Vector3(xz[0], xz[1], xz[2])
				v.pos_given = true
			"--phase":
				v.start_phase = value.to_int()
			"--p2-pad":
				if value.is_valid_int() or value.begins_with("0x"):
					v.p2_pad = _int(value)
				else:
					v.p2_record = PadRecord.load_file(value)
			"--record-pads":
				v.pad_log_path = value
				v.pad_log = PadRecord.new()
			"--side":
				v.side = clampi(value.to_int() - 1, 0, 1)
			"--track":
				v.track_path = value
			"--camera":
				if value == "bout":
					v.cameras.bout_cam_on = true
				elif value.begins_with("intro=") or value.begins_with("panorama="):
					v.cameras.intro_panorama = value.begins_with("panorama=")
					v.cameras.intro_path = value.get_slice("=", 1)
				elif value.begins_with("showcase"):
					v.cameras.showcase_request = value.trim_prefix("showcase=").to_int() if value.begins_with("showcase=") else -1
				else:
					_problem(problems, a, "wants bout, showcase[=N], intro=<file> or panorama=<file>")
			"--break":
				v.break_group = value.to_int()
			"--wall":
				v.wall_crack = value.to_int()
			"--breath":
				v.breath_time = value.to_float()
			"--wall-break":
				v.wall_break = value.to_int()
			"--value":
				var iv := pair(value)
				v.forced_values[iv[0]] = iv[1]
			"--voice":
				v.voice_at = pair(value)
			"--lang":
				v.audio.english = value != "ja"
			"--mech":
				if value == "off":
					v.mech_off = true
				else:
					v.mech_values = pair(value)
			"--stage-time":
				v.stage_time = value.to_float()
			"--motion":
				v.start_motion = _int(value)
			"--pad":                                    # the inputs it knows held; the others named in one problem
				var bad := PackedStringArray()
				for k in value.split(","):
					var key := k.strip_edges().to_lower()
					if PAD_NAMES.has(key):
						v.pad_hold |= int(PAD_NAMES[key])
					else:
						bad.append(key)
				if not bad.is_empty():
					_problem(problems, a, "has no pad input %s (%s)" % [", ".join(bad), ", ".join(PAD_NAMES.keys())])
			"--pad-frames":
				v.pad_frames = value.to_int()
			"--screenshot":
				v.shot_path = value
			"--shot-frames":
				v.shot_frames = value.to_int()
			"--swing":
				v.swing_on = false
			"--wind":
				v.wind_off = true
			"--env":
				v.env_off = true
			"--light":
				v.light_off = true
			"--grass":
				v.grass_off = true
			"--cascade":
				v.cascade_off = true
			"--hands":
				v.hands_off = true
			"--sound":
				v.audio.sound_off = true
			"--glare":
				v.glare_off = true
			"--face":
				v.face_off = true
			"--eyes":
				v.eyes_off = true
			"--ik":
				v.ik_off = true
			"--filter":
				v.filter_off = true
			"--stage-anim":
				v.stage_anim_on = false
			"--attacks":
				v.attacks_on = false
			"--vm":
				v.vm_on = false
			"--fx":
				v.fx_off = true
			"--look":
				v.look_off = true
			"--push":
				v.hitbones_on = false
			"--legs":
				v.legs_off = true
			"--splash":
				v.splash_at = true
			"--wall-hit":
				v.wall_hit_at = true
			"--twister":
				v.twister_at = true
			"--arcade-shadows":
				v.arcade_shadows = true
			"--enbu":
				v.enbu_id = _int(value) if has_value else 0
			"--expression":
				v.expression_id = value.to_int() if has_value else 0
			_:                                          # in FLAGS without a case here (tests/test_viewer_args.gd)
				problems.append(a)
				push_error("ViewerArgs: %s is in FLAGS but not parsed" % name)
	return s


## Flag `a` into `problems`, and its warning `why` unless this process warned about `a` already.  Regression: a viewer of the
## arcade's game parses the process's command line at every bout's load, so a misspelled flag warned again at every bout.
static func _problem(problems: Array, a: String, why: String) -> void:
	problems.append(a)
	if not _warned.has(a):
		_warned[a] = true
		push_warning("viewer: %s %s" % [a, why])


## Why flag `name` is left out: "" it is the viewer's in its form, "other" another scene's, else the warning's text.
static func _form_problem(name: String, has_value: bool, value: String) -> String:
	if not FLAGS.has(name):
		return "other" if OTHER_FLAGS.has(name) else "is no flag of the viewer, the arcade, the select or the Legend flow"
	match FLAGS[name]:
		Form.VALUE:
			return "" if has_value else "wants a value (%s=...)" % name
		Form.OFF:
			return "" if value == "off" else "takes only off (%s=off)" % name
		Form.BARE:
			return "" if not has_value else "takes no value"
	return ""


## `--voice=I[,V]`'s, `--value=I,V`'s and `--mech=S,P`'s two integers, the second 0 when the value has none.  Regression:
## String.get_slice(",", 1) gives the whole string when it has no comma, so `--voice=3` played variant 3 instead of 0.
static func pair(value: String) -> Array:
	var n := value.split(",")
	return [n[0].to_int(), n[1].to_int() if n.size() > 1 else 0]


## An integer in decimal or 0x hexadecimal.
static func _int(v: String) -> int:
	return v.hex_to_int() if v.begins_with("0x") else v.to_int()


## `--legend=`'s stats: [the human's, the computer's] PackedByteArray STR, DEX, VIT, LUC (one group: both the same), each clamped to
## 1 .. Legend.STAT_MAX; [] (with a warning) unless every group is four integers.
static func legend_stats(v: String) -> Array:
	var out := []
	for g in v.split(":"):
		var n := g.split(",")
		if n.size() != 4 or not Array(n).all(func(x: String) -> bool: return x.strip_edges().is_valid_int()):
			push_warning("--legend=%s: want STR,DEX,VIT,LUC[:STR,DEX,VIT,LUC]" % v)
			return []
		var b := PackedByteArray()
		for x in n:
			b.append(clampi(x.strip_edges().to_int(), 1, Legend.STAT_MAX))
		out.append(b)
	if out.size() == 1:
		out.append(out[0])
	return out.slice(0, 2)


## The motion pack of the command line's fighter: `given` (--motions) when set, else the fighter's own pack (ViewerCatalog.motions_of,
## as the fighter keys pick it), else BoutViewer.MOTIONS.  Regression: --fighter alone played Mitsurugi's pack on every fighter.
static func cli_motions(fighter: String, given: String) -> String:
	if given != "":
		return given
	var own := ViewerCatalog.motions_of(fighter, fighter.get_base_dir())
	return own if own != "" else BoutViewer.MOTIONS


## The files of the command line's bout `s` (no handoff) that its flags leave unset: `--exhibition`'s fighters, weapons and stage
## (EndingScene.exhibition_files), then `--demo`'s fighter, small pack, weapon and stage (EnbuDemo.files, costume 0; a demonstration
## without its files is dropped), then BoutViewer.STAGE, FIGHTER and the fighter's own pack (`cli_motions`).
static func default_files(s: BoutSetup) -> void:
	var named := {"stage": s.stage != "", "fighter": s.fighter != "", "motions": s.motions != "", "weapon": s.weapon != "",
		"p2": s.p2 != "", "p2_weapon": s.p2_weapon != ""}           # what the flags name, before the defaults
	if s.exhibition != 0:
		var fs := EndingScene.exhibition_files(s.exhibition)
		if fs.is_empty():
			push_warning("--exhibition=0x%x: not a martial-arts demo (0xa0, 0xa1)" % s.exhibition)
		else:
			for k in ["fighter", "p2", "stage"]:
				if named[k]:
					continue
				if fs[k] == "":
					push_warning("--exhibition: no %s glb for the scene (make import)" % k)
				elif k == "fighter":
					s.fighter = fs.fighter
				elif k == "p2":
					s.p2 = fs.p2
				else:
					s.stage = fs.stage
			if fs.weapon != "" and not named.fighter and not named.weapon:   # a stand-in's weapon (EXHIBITION_SIDES)
				s.weapon = fs.weapon
			if fs.p2_weapon != "" and not named.p2 and not named.p2_weapon:
				s.p2_weapon = fs.p2_weapon
	if s.demo >= 0:
		var fs := EnbuDemo.files(s.demo)
		if fs.is_empty():
			push_warning("--demo=0x%x: no fighter, small KH11 pack or %s (make import)" % [s.demo, EnbuDemo.DATA])
			s.demo = -1
		else:
			if not named.fighter:
				s.fighter = fs.fighter
				if not named.weapon:
					s.weapon = fs.weapon
			elif not named.weapon and EnbuDemo.LIZARD_BODIES.values().has(s.fighter.get_file()):   # another tailless body: with its tail
				s.weapon = fs.weapon
			if not named.motions:
				s.motions = fs.motions
			if not named.stage:
				s.stage = fs.stage
	if s.stage == "":
		s.stage = BoutViewer.STAGE
	if s.fighter == "":
		s.fighter = BoutViewer.FIGHTER
	s.motions = cli_motions(s.fighter, s.motions)
