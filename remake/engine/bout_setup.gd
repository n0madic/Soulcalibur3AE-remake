class_name BoutSetup
extends RefCounted
## One bout as the viewer (viewer/viewer.gd) runs it: its files, the kind of bout, the state of the flow that started it and a
## switch's camera.  Two sources make it:
##   - the command line (viewer/viewer_args.gd, `ViewerArgs.parse`): only what the flags name, the rest unset;
##   - the handoff of the scene that starts the viewer (`BoutViewer.next_bout`): the select's files (select/select.gd), a game's
##     bout (game/arcade.gd `bout_picked`, through GameFlow's launch "picked"), a Legend battle (game/legend_flow.gd) or a
##     fighter / stage switch (BoutViewer.switch_to).
## `resolve` merges the two: a handoff's files and flow fields replace the command line's, while the fields of the kind of bout
## that the handoff leaves unset (their unset values below) keep the command line's (a switch keeps `--training`, `--legend=`,
## `--p2=`, `--exhibition`, `--demo`); a flow's handoff (`flow` set) is the whole bout, the command line's kind left out.

# The files.
var stage := ""                     # the stage glb (a handoff always names it; the command line's "": BoutViewer.STAGE)
var fighter := ""                   # the command line's fighter glb (side 0 in a handoff's bout)
var motions := ""                   # its motions glb ("" on the command line: its own pack, ViewerArgs.cli_motions)
var weapon := ""                    # its weapon glb ("": the costume's, WeaponAttach.default_path)
var p2 := ""                        # the other fighter's glb; unset "": the command line's, else the same fighter
var p2_motions := ""                # its motions glb; unset "": the command line's, else the catalog's
var p2_weapon := ""                 # its weapon glb ("": the costume's)
var weapon_words: Array = []        # each side's +0x235a / +0x235c after the load (GameFlow.load_weapon_words), [] none
# The kind of bout; a handoff's unset values keep the command line's.
var mode := -1                      # the game mode (Bout.set_mode); -1 unset (GameFlow.MODE_NONE, 0, is a mode)
var humans: Array = []              # the sides the keys drive, a computer side takes none; [] unset
var legend: Array = []              # the Legend stats [the human's, the computer's] (STR, DEX, VIT, LUC; Bout.legend); [] unset
var exhibition := 0                 # the console's martial-arts demo: its a3 scene (EndingScene); 0 unset
var demo := -1                      # the console's demonstration: its fighter id (game mode 10, EnbuDemo); -1 unset
var training: Training = null       # the game's Training (Bout.set_training); null unset
# A flow's bout.
var flow := ""                      # the flow scene the viewer returns to once the match is over ("" none: a bare bout)
var battle_kind := 0                # the battle kind (1 / 2 the attract's bouts)
var run := {}                       # the run's clock, score and battle (Bout.set_run / set_battle)
var settings: OperatorSettings = null   # the operator's settings (Bout.set_settings / match_setup; null: the defaults)
var ending := 0                     # the run's last battle: its ending's a3 scene (0x4b / 0x4c, EndingScene), 0 none
var boss := 0                       # the attract's Legend boss bout: its rank 1 .. 3, 0 none
var boss_record := {}               # and its Legend record (PROFILEK)
var continuing := -1                # after a continue: the side that continued, -1 none
var incumbent := -1                 # a versus bout: the side holding the cabinet (Bout.set_incumbent), -1 none
var versus: Array = []              # each side's versus record (Bout.set_versus: the HUD's trophy)
var legend_enter := 1               # a Legend bout: 1 when the human side enters too (RoundFlow)
var legend_need := 0                # a Legend bout: the EXP the run still needs for its record (LoadHelp.need_of)
var legend_hud := {}                # a Legend bout: its HUD panel's data (BoutHud.legend)
var stage_id := -1                  # a Legend bout: the stage word its load sets (GameFlow.take_launch), -1 none
# A switch's camera (the select leaves the viewer's own).
var has_camera := false
var cam_yaw := 0.0
var cam_pitch := 0.0
var cam_dist := 0.0
var cam_height := 0.0
var cam_pan := Vector3.ZERO


## A bout of these files, nothing else set.
static func files(stage_glb: String, fighter_glb: String, motions_glb: String, weapon_glb := "", p2_glb := "",
		p2_motions_glb := "", p2_weapon_glb := "") -> BoutSetup:
	var s := BoutSetup.new()
	s.stage = stage_glb
	s.fighter = fighter_glb
	s.motions = motions_glb
	s.weapon = weapon_glb
	s.p2 = p2_glb
	s.p2_motions = p2_motions_glb
	s.p2_weapon = p2_weapon_glb
	return s


## A copy whose arrays and dictionaries are copies too, one level deep (the handoff's old Dictionary.duplicate shared them);
## the flow's Training and OperatorSettings stay the same objects.
func copy() -> BoutSetup:
	var c := BoutSetup.new()
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		var v: Variant = get(p.name)
		c.set(p.name, v.duplicate() if v is Array or v is Dictionary else v)
	return c


## The bout the viewer runs: the command line's `cli` without a handoff, else the handoff's copy with the kind of bout it leaves
## unset taken from `cli`, except for a flow's handoff, which sets its whole bout.  Regression: the arcade's and the Legend
## run's bouts took `--training`, `--legend=`, `--exhibition`, `--demo` and `--p2=` from the command line (an attract bout ran
## with the command line's Training).
static func resolve(cli: BoutSetup, handoff: BoutSetup) -> BoutSetup:
	if handoff == null:
		return cli
	var s := handoff.copy()
	if s.flow != "":
		return s
	if s.p2 == "":
		s.p2 = cli.p2
	if s.p2_motions == "":
		s.p2_motions = cli.p2_motions
	if s.mode < 0:
		s.mode = cli.mode
	if s.humans.is_empty():
		s.humans = cli.humans
	if s.legend.is_empty():
		s.legend = cli.legend
	if s.exhibition == 0:
		s.exhibition = cli.exhibition
	if s.demo < 0:
		s.demo = cli.demo
	if s.training == null:
		s.training = cli.training
	return s
