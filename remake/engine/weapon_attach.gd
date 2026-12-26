class_name WeaponAttach
extends RefCounted
## Puts a weapon on a fighter at load time (docs/formats/model.md 5.9).  A fighter glb holds the body only; its root extras
## `sc3_mount` say where a weapon goes (the rest of te_r / te_l, the weapon scale, the number the engine numbers the weapon's
## springs from).  A weapon glb (`weapon_NNNN.glb`, one per WEAP package: the game's WPNMDL task loads one per fighter, docs/04
## 2.2.1) holds the bones, rigid and skinned parts and `extras.sc3_weapon`: springs, mechanisms, hit shapes, sound bank, hand IK
## mode and the materials' env / light tables.  `attach` adds the weapon's bones to the fighter's Skeleton3D (the kind-1 bones
## buki_N top level at the hand's rest times the weapon scale, the others below their WEAP parent), moves its meshes there and
## merges its extras into the fighter root's, so everything downstream (FighterRig, SwingSystem, WeaponMech, HitShapes, the
## viewer) sees one fighter with its weapon, as when the weapon was part of the fighter glb.

const ASSETS := "res://assets"
const WORD := &"sc3_weapon_word"          # .. and on a part under a weight word of the file (extras.sc3_weapon.weights): its entry
const PART := &"sc3_weapon_part"          # node meta on the weapon's meshes once attached (the WPNMDL task's draw, FUN_001e1878)
const NO_PARENT := 0xff                   # parent_bone of a record without a parent
const HAND_RIGHT_SLOT := 21               # buki_1 sits in te_r, the other kind-1 bones in te_l (the fighter file's rest, [H])


## The glb of the weapon a fighter file carries by default: the costume's (WEAP j = k & 1 of the fighter's group; every CHAR
## file embeds exactly that package, docs/formats/root-a5.md 2), "" for a path outside the roster or without the file.
static func default_path(fighter_path: String, dir := ASSETS) -> String:
	var slot := ViewerCatalog.slot_of(fighter_path, "fighter_")
	var row := ViewerCatalog.block_of(slot)
	if row < 0 or row >= Roster.count():
		return ""
	return path_of(Roster.id_of(row), Roster.costume_of(Roster.variant_of_slot(slot)), dir)


## The weapon file the game draws on a fighter object of id `id` (body `fighter_path`), resource id `res` (+0x2322) and weapon
## index `w` (+0x235a): an ordinary fighter's CHAR load draws the costume's own package whatever w says (its load copies the
## side's last WEAP-file index into +0x235a, docs/04 2.2.2, model.md 5.10); the random fighter (Olcadan) draws the WEAP file his
## load task loads, the pick's (`res`) index w (docs/04 2.2.1 "The model").  "" without the file.
static func drawn_path(id: int, res: int, w: int, fighter_path: String, dir := ASSETS) -> String:
	return path_of(res, w, dir) if Roster.is_random(id) else default_path(fighter_path, dir)


## The WEAP index j (0 .. 7) of a weapon glb path, -1 for a path that is not a weapon file of the roster.
static func index_of(weapon_path: String) -> int:
	var j := ViewerCatalog.slot_of(weapon_path, "weapon_") - Roster.WEAPON_FIRST
	return j % Roster.WEAPONS if j >= 0 and j < Roster.WEAPONS * Roster.count() else -1


## [k, w] of a fighter glb and the weapon glb it wears ("" = the setter's default: the costume's, Olcadan's 7): the variant and the
## weapon index sc3_player_set_fighter stores in the fighter (+0x232e, +0x235a), which the motion scripts ask for (SUBSTATE_IS,
## WEAPON_IS).
static func loadout_of(fighter_path: String, weapon_path := "") -> Array:
	var slot := ViewerCatalog.slot_of(fighter_path, "fighter_")
	var row := ViewerCatalog.block_of(slot)
	if slot < Roster.CHAR_FIRST or row < 0 or row >= Roster.count():
		return [0, 0]
	var k := ViewerCatalog.variant_of(fighter_path)
	var w := index_of(weapon_path) if weapon_path != "" else -1
	if weapon_path != "" and w < 0:
		push_warning("WeaponAttach: %s is not a roster weapon file; the scripts see the costume's weapon" % weapon_path)
	return [k, w if w >= 0 else Roster.default_weapon(Roster.id_of(row), k)]


## The glb of weapon index `w` of fighter `id` ("" without the file: the three missing packages and the four old-format ones).
static func path_of(id: int, w: int, dir := ASSETS) -> String:
	var slot := Roster.weapon_slot(id, w)
	var p := "%s/weapon_%04d.glb" % [dir, slot]
	return p if slot >= 0 and ResourceLoader.exists(p) else ""


## The files the random-fighter id (Olcadan) plays the pick `pick` with, on his own body: [the pick's motions glb, its weapon 7's
## glb], "" for one that is missing (sc3_player_load_task_update: `+0x235a` = 7 and WEAP file 7 whoever chose him, docs/04 2.2.1).
static func pick_files(pick: int, dir := ASSETS) -> Array:
	return [ViewerCatalog.motions_of("%s/fighter_%04d.glb" % [dir, Roster.char_slot(pick, 0)], dir),
			path_of(pick, Roster.RANDOM_WEAPON, dir)]


## The fighter scene `scene` (a fighter glb instance) with its default weapon; false (and a message) without the weapon file.
static func attach_default(scene: Node, fighter_path: String) -> bool:
	var p := default_path(fighter_path)
	if p == "":
		push_error("WeaponAttach: no default weapon file for %s" % fighter_path)
		return false
	return attach(scene, p)


## sc3_collision_pass scales the first nine matrices of the weapon's block after the pass (model.md 5.6 "Weapon scale"): a nested
## bone of a higher WEAP index (`late` in the merged records) is drawn at scale 1.
const SCALED_BONES := 9


## The engine number of every weapon bone (model.md 5.5): a kind-1 bone keeps its fighter slot (`slot`, 21..29), the others are
## numbered `base` + WEAP index (`base` = the fighter's highest bone index + 1, extras.sc3_mount.base).  {WEAP index: number}
static func engine_ids(bones: Array, base: int) -> Dictionary:
	var ids := {}
	for b in bones:
		ids[int(b.i)] = int(b.slot) if b.has("slot") else base + int(b.i)
	return ids


## The fighter root's extras with the weapon's merged in: the springs / colliders / joints with engine numbers, the hand IK
## mode, the helper bones' rules, mechanisms, hit shapes, the glare records (`sc3_glare`, WeaponGlare), the weight words, the
## weapon's sound bank and its env passes and light constants.  `body`: extras of the fighter glb root (untouched), `wx`:
## extras.sc3_weapon.
static func merged_extras(body: Dictionary, wx: Dictionary) -> Dictionary:
	var ex := body.duplicate(true)
	var ids := engine_ids(wx.bones, int(ex.sc3_mount.base))
	var sw: Dictionary = ex.sc3_swing
	for key in ["springs", "colliders", "joints"]:
		for rec in wx.swing[key]:
			var r: Dictionary = (rec as Dictionary).duplicate(true)
			r["late"] = int(r.bone) >= SCALED_BONES
			r["bone"] = ids[int(r.bone)]
			if int(r.parent_bone) != NO_PARENT:
				r["parent_bone"] = ids[int(r.parent_bone)]
			sw[key].append(r)
	if sw.springs.is_empty() and sw.colliders.is_empty():     # nothing to simulate: no SwingSystem
		ex.erase("sc3_swing")
	ex.sc3_ik["mode"] = int(wx.ik_mode)
	var at := {}
	for b in wx.bones:
		at[String(b.name)] = int(b.i)
	var late := func(r: Dictionary) -> bool: return int(at.get(String(r.bone), 0)) >= SCALED_BONES
	if wx.has("helpers"):                                   # after the fighter's own, as sc3_collision_pass runs its two lists
		var hp: Dictionary = ex.get_or_add("sc3_helpers", {rules = [], rest = {}})
		for r: Dictionary in wx.helpers.rules:
			hp.rules.append(r.merged({weapon = true, late = late.call(r)}))
		hp.rest.merge(wx.helpers.rest)
	if wx.has("mech"):
		ex["sc3_mech"] = wx.mech.map(func(r: Dictionary) -> Dictionary: return r.merged({late = late.call(r)}))
	if wx.has("hit_shapes"):
		ex["sc3_hit_shapes"] = wx.hit_shapes
	if wx.has("glare"):
		ex["sc3_glare"] = wx.glare
	if wx.has("weights"):                                   # the values of its weight words (FighterMotion.alloc_weapon)
		ex["sc3_weapon_weights"] = wx.weights.values
	if wx.has("sound"):
		var snd: Dictionary = ex.get("sc3_sound", {})
		snd["weapon"] = wx.sound
		ex["sc3_sound"] = snd
	if wx.has("env"):
		var env: Array = ex.get("sc3_env", [])
		env.append_array(wx.env)
		ex["sc3_env"] = env
	ex.sc3_light.materials.merge(wx.light)
	return ex


## The weapon's bones as they sit in the fighter's skeleton: [{name, parent (name or ""), rest}] parents first.  A kind-1 bone is
## top level: its rest is the hand's (te_r for slot 21, else te_l) times, for a bone chained below another kind-1 bone, the
## local transform (t, q) of the chain, with the weapon scale on top; the other bones hang below their WEAP parent at (t, q).
static func placed_bones(mount: Dictionary, wx: Dictionary) -> Array:
	var by_i := {}
	for b in wx.bones:
		by_i[int(b.i)] = b
	var hands := {}
	for key in ["r", "l"]:
		hands[key] = Transform3D(Basis(_quat(mount.hands[key].q)), _vec(mount.hands[key].t))
	var memo := {}
	var body_rest := func(self_call: Callable, i: int) -> Transform3D:      # a kind-1 bone's body-relative rest, unscaled
		if not memo.has(i):
			var b: Dictionary = by_i[i]
			var par: Dictionary = by_i.get(int(b.parent), {})
			if par.has("slot"):
				memo[i] = self_call.call(self_call, int(par.i)) * Transform3D(Basis(_quat(b.q)), _vec(b.t))
			else:
				memo[i] = hands["r" if int(b.slot) == HAND_RIGHT_SLOT else "l"]
		return memo[i]
	var scale := float(mount.scale)
	var out := []
	for b in wx.bones:
		var rest: Transform3D
		var parent := ""
		if b.has("slot"):
			var m: Transform3D = body_rest.call(body_rest, int(b.i))
			rest = Transform3D(Basis(m.basis.get_rotation_quaternion()).scaled(Vector3.ONE * scale), m.origin)
		else:
			rest = Transform3D(Basis(_quat(b.q)), _vec(b.t))
			parent = String(by_i[int(b.parent)].name)
		out.append({name = String(b.name), parent = parent, rest = rest})
	return out


## The first of the `placed` bones whose name the skeleton already has ("" when none: the fighter carries no weapon yet).
static func first_taken(skeleton: Skeleton3D, placed: Array) -> String:
	for p in placed:
		if skeleton.find_bone(p.name) >= 0:
			return p.name
	return ""


## Puts the weapon glb at `weapon_path` on the fighter scene `scene`; false (and a message) when it cannot.  Call it before
## anything reads the skeleton or the extras (FighterPose, SwingSystem, the viewer's setup).
static func attach(scene: Node, weapon_path: String) -> bool:
	var skeleton := scene.find_child("Skeleton3D", true, false) as Skeleton3D
	var froot: Node = scene if scene.has_meta("extras") else scene.find_child("fighter", true, false)
	var body: Dictionary = froot.get_meta("extras", {}) if froot else {}
	if skeleton == null or not body.has("sc3_mount"):
		push_error("WeaponAttach: %s is not a body-only fighter file" % scene.name)
		return false
	var packed := load(weapon_path) as PackedScene
	if packed == null:
		push_error("WeaponAttach: cannot load %s" % weapon_path)
		return false
	var ws := packed.instantiate()
	var wroot := _with_extras(ws)
	var wx: Dictionary = wroot.get_meta("extras", {}).get("sc3_weapon", {}) if wroot else {}
	if wx.is_empty():
		push_error("WeaponAttach: %s has no extras.sc3_weapon" % weapon_path)
		ws.free()
		return false
	var placed := placed_bones(body.sc3_mount, wx)
	var taken := first_taken(skeleton, placed)
	if taken != "":
		push_error("WeaponAttach: bone %s of %s already exists in the fighter" % [taken, weapon_path])
		ws.free()
		return false
	for p in placed:
		skeleton.add_bone(p.name)
		var b := skeleton.find_bone(p.name)
		skeleton.set_bone_parent(b, skeleton.find_bone(p.parent) if p.parent != "" else -1)
		skeleton.set_bone_rest(b, p.rest)
		skeleton.reset_bone_pose(b)
	var attachments := {}
	for node_name in wx.get("rigid", {}):                   # the rigid parts follow the bone that draws them
		var mi := ws.find_child(String(node_name), true, false) as MeshInstance3D
		if mi == null:
			continue
		var bone := String(wx.rigid[node_name])
		if not attachments.has(bone):
			var att := BoneAttachment3D.new()
			att.name = bone
			att.bone_name = bone
			skeleton.add_child(att)
			attachments[bone] = att
		mi.get_parent().remove_child(mi)
		mi.owner = null
		mi.set_meta(PART, true)
		attachments[bone].add_child(mi)
	var words: Dictionary = wx.get("weights", {}).get("nodes", {})
	for node_name in ([wx.skinned] if wx.has("skinned") else []) + words.keys():   # its skin binds the bones by name
		var sk := ws.find_child(String(node_name), true, false) as MeshInstance3D
		if sk:
			sk.get_parent().remove_child(sk)
			sk.owner = null
			sk.set_meta(PART, true)
			if words.has(node_name):
				sk.set_meta(WORD, int(words[node_name]))
			skeleton.add_child(sk)
			sk.skeleton = NodePath("..")
	skeleton.force_update_all_bone_transforms()
	froot.set_meta("extras", merged_extras(body, wx))
	ws.free()
	return true


static func _with_extras(n: Node) -> Node:
	if n.has_meta("extras"):
		return n
	for c in n.get_children():
		var r := _with_extras(c)
		if r:
			return r
	return null


static func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


static func _quat(a: Array) -> Quaternion:
	return Quaternion(a[0], a[1], a[2], a[3]).normalized()
