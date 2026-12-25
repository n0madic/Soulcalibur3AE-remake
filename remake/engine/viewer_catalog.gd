class_name ViewerCatalog
extends RefCounted
## What the viewer can switch between: the stage and fighter glb files found in the assets folder, with their names and, for
## a fighter, its motion pack.  The names come from `Roster` (roster order = CHAR block order, slots 8 + 6 k .. 13 + 6 k, +180
## for the other voice language; root-a5.md 1) and the stage names from the stage select's text ids (Roster.stage_name), both
## the executable's (TextBank).
## No pack: Olcadan (the random-fighter id); Abyss and Night Terror play the packs of Zasalamel and Nightmare (Roster.pack_of),
## exported once more on their own models and weapon layers (boss_pack).
## A fighter's pack is the large KH11 file of its roster entry (the catalog a5_catalog.csv names the KH11 owner of every slot) [C].


## The roster entry (block) of a CHAR slot, -1 outside 8..367.
static func block_of(slot: int) -> int:
	if slot < Roster.CHAR_FIRST or slot >= Roster.CHAR_FIRST + 2 * Roster.OTHER_VOICE:
		return -1
	return ((slot - Roster.CHAR_FIRST) % Roster.OTHER_VOICE) / Roster.BLOCK


## The console disc's files (`make console-assets`, tools/console_assets.py) and the arcade file each plays as: the console's
## roster gives the fighter id 56 Lizardman's resource id 14, so his pack, his costumes 0 / 1 and weapon indices 0 / 1.  `list`
## leaves them out.
const CONSOLE_FILES := {"console_fighter_0672": "fighter_0080", "console_fighter_0673": "fighter_0081",
	"console_fighter_0680": "fighter_0080", "console_fighter_0681": "fighter_0081",
	"console_weapon_1267": "weapon_0456", "console_weapon_1268": "weapon_0457"}
## The colour numbers k of those bodies that no arcade file has: the console's EDIT COLOR 1 / 2 (its CHAR slot is the row's
## + 8 + (k & 1) for k above 7, FUN_001d3dc0 [console]) [C code + C capture, console_theatre2_ref.json].
const CONSOLE_VARIANTS := {"console_fighter_0680": 8, "console_fighter_0681": 9}


## The slot number of a `prefix`NNNN.glb path (a console file's: the arcade file's it plays as), -1 for another name.
static func slot_of(path: String, prefix: String) -> int:
	var file := path.get_file().get_basename()
	var s := String(CONSOLE_FILES.get(file, file)).trim_prefix(prefix)
	return s.to_int() if s.is_valid_int() else -1


## The costume and colour number k (+0x232e) of a fighter glb path: a console body's own (CONSOLE_VARIANTS), else its CHAR slot's.
static func variant_of(path: String) -> int:
	return CONSOLE_VARIANTS.get(path.get_file().get_basename(), Roster.variant_of_slot(slot_of(path, "fighter_")))


## "<NAME> (0042, costume 1, colour 2)" of a fighter glb path.
static func fighter_name(path: String) -> String:
	var slot := slot_of(path, "fighter_")
	var block := block_of(slot)
	if block < 0 or block >= Roster.count():
		return "fighter %04d" % slot
	var k := Roster.variant_of_slot(slot)
	return "%s (%04d, costume %d, colour %d)" % [Roster.name_of(Roster.id_of(block)), slot, Roster.costume_of(k), Roster.colour_of(k)]


## The stage id and layout of an a4 slot give its name: "<stage name> (0102)", "<stage name> (0021, layout 1)".
static func stage_name(path: String) -> String:
	var slot := slot_of(path, "stage_")
	var id := FightStart.stage_of_slot(slot) if slot >= 0 else Vector2i(-1, -1)
	var base: String = Roster.stage_name(id.x, id.y) if id.x >= 0 else "stage"
	return "%s (%04d%s)" % [base, slot, ", layout %d" % id.y if id.y > 0 else ""]


static var _warned := {}                  # the donor files motions_of fell back to (warned once each)


## The large motion pack of a fighter glb in `dir` ("" without it): the roster entry's first KH11 file; for a boss whose id
## sc3_motion_slot remaps (Abyss, Night Terror) its own copy of that pack (`boss_pack`) when the file is there, else the donor's.
static func motions_of(path: String, dir: String) -> String:
	var block := block_of(slot_of(path, "fighter_"))
	var pack := Roster.pack_of(block)
	if pack == 0:
		return ""
	var own := boss_pack(Roster.id_of(block), pack)
	if own != "" and ResourceLoader.exists("%s/%s" % [dir, own]):
		return "%s/%s" % [dir, own]
	var m := "%s/motions_%04d.glb" % [dir, pack]
	if not ResourceLoader.exists(m):
		return ""
	if own != "" and not _warned.has(m):
		_warned[m] = true
		push_warning("ViewerCatalog: no %s/%s (tools/convert.py, make import): %s plays %s, its weapon joints placed by the donor's weapon layer"
				% [dir, own, Roster.name_of(Roster.id_of(block)), m.get_file()])
	return m


## The file name of a remapped boss's copy of its donor's pack `pack` (tools/convert.py, a5_parse.boss_motions_name: the pack on
## the boss's model and weapon layer, fighter +0x2324 being its own id, formats/animation.md 2.4), "" for a fighter that plays
## its own pack.  Regression: Night Terror played Nightmare's file, which knows no wing joints, and his wings stood in their bind
## pose in one line ahead of him.
static func boss_pack(id: int, pack: int) -> String:
	return "motions_%04d_%02d.glb" % [pack, id] if Roster.resource_id(id) != id else ""


## The files `prefix`NNNN.glb of `dir` in slot order; fighters only when their motion pack is there too.
static func list(dir: String, prefix: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(dir):         # no `make import` yet: nothing, and no engine error
		return out
	for f in DirAccess.get_files_at(dir):
		if f.begins_with(prefix) and (f.ends_with(".glb") or f.ends_with(".glb.import")) and slot_of(f.trim_suffix(".import"), prefix) >= 0:
			var p := "%s/%s" % [dir, f.trim_suffix(".import")]
			if (prefix != "fighter_" or motions_of(p, dir) != "") and not out.has(p):
				out.append(p)
	var sorted := Array(out)
	sorted.sort_custom(func(a, b): return slot_of(a, prefix) < slot_of(b, prefix))
	return PackedStringArray(sorted)


## The entry `by` places after / before `current` in `paths` (wrapping); the first entry when `current` is not in it.
static func step(paths: PackedStringArray, current: String, by: int) -> String:
	if paths.is_empty():
		return current
	var i := paths.find(current)
	return paths[0] if i < 0 else paths[posmod(i + by, paths.size())]
