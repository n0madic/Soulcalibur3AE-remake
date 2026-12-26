class_name FighterRig
extends RefCounted
## One fighter's model and pose for a side of a bout (Bout / FighterMotion): the fighter glb scene with its skeleton, the
## motions glb's clips and extras (sc3_kh11, sc3_clip_yaw, sc3_clip_slots, sc3_ik), FighterPose with the look, the hand IK of the
## clips (HandIK, animation.md 4) and the pose blend of command 14.  `pose()` is the pose evaluation of the fighter's 1ST task
## (FUN_001df448: Bout.step calls it right after the fighter's motion part) and returns `slot_world`, the world matrices of the
## matrix-array slots; `apply_world_slots` puts the world step's body slots (the ground pass's legs and lean) back on the
## skeleton.  The spring bones (SwingSystem, extras.sc3_swing), the VU1 lighting of the materials (FighterLight,
## extras.sc3_light: the viewer runs the stage's lights and hands each side its channel) and the env passes (StageTex,
## extras.sc3_env) belong to the rig too, and so do the face (FaceCtl / FacePose), the fingers (HandPose) and the weapon
## mechanisms (WeaponMech) (`setup_controls`); the viewer runs the effects (a FighterFx per fighter), the sounds (BoutSound) and
## the cameras (BoutCameras).

const COMMON_MOTIONS := "res://assets/motions_0000.glb"
const IVY_MOTIONS := "res://assets/motions_0003.glb"   # bank 4 of every fighter: a5/0003, IVY COMMON MOTION (FighterMotion.PACK_IVY)
const HANDS := "res://assets/hands_0002.glb"      # the shared hand poses (extras.sc3_hands)
const HIP_REF := 0.15999998               # momo_r's x offset / it = the hip scale +0x3c4 (FUN_001c4a48)
const TICKS := 59.94
const WEAPON_ENV := "weapon_env_"         # the name prefix of a weapon's env pass (tools/sc3_gltf.py env_materials)
const RECORDED := 87                      # the matrix slots 1 .. 87 of a K.O. replay's frame (FUN_001c99b0): engine bones .. 85
const DRAWN := &"sc3_drawn"               # fighter scene meta: the draw flags show_drawn applied last (body | weapon << 1 | off << 2)

static var _common := {}                  # motions_0000.glb: lib, yaw, slots (loaded once)
static var _ivy := {}                     # motions_0003.glb: lib, extras, frames (loaded once)

var node: Node3D                          # the fighter scene
var motion_node: Node3D                   # its root_motion node (slot 1)
var skeleton: Skeleton3D
var lib: AnimationLibrary                 # the fighter's own clips (bank 0)
var kh11 := {}
var attacks := {}                         # motions glb extras.sc3_attacks
var ik_clips := {}                        # clip name -> hand IK targets (extras.sc3_ik of the motions glb)
var arm_ik := true                        # false: no hand IK (--ik=off)
var ik := {}                              # fighter glb extras.sc3_ik: size, mode (1 = one weapon for both hands: the clip browser's IK)
var ik_bones := []                        # per chain: [[end, mid, root, clavicle], [end length, mid length]]
var ik_rest := {}                         # bone -> rest position (the IK moves the elbows and hands; restored every frame)
var clip_yaw := {}
var clip_slots := {}
var clip_parents := {}                    # motions glb extras.sc3_clip_parents (FighterPose.place_weapons)
var extras := {}                          # the fighter glb root's extras
var pose_eval: FighterPose
var helpers: HelperBones = null           # the helper bones' rules (extras.sc3_helpers, FUN_001d0980)
var defer_helpers := false                # pose() leaves the helper bones for apply_world_slots / flush_helpers (the viewer's
                                          # bout, whose world slots' pass sets them from the final pose); else pose() sets them
var helpers_due := false                  # pose() left them for apply_world_slots or flush_helpers
var fm: FighterMotion
var side := 0                             # the bout side (fm.side once joined): the light channel's and the draw sections' side
var look_off := false
var eyes_off := false                     # the face bones keep the clip pose (no FacePose.apply)
var face_layers_off := false              # FacePose without FaceCtl's expressions and smoothing (the controller runs)
var swing: SwingSystem = null             # the spring bones
var swing_bones := {}                     # engine bone -> Skeleton3D bone
var swing_mats: Array = []                # engine bone -> world matrix this frame
var light: FighterLight = null            # the materials' VU1 lighting (bind_light)
var env: StageTex = null                  # the fighter's and weapon's env passes (bind_env)
var face_pose: FacePose = null            # the face bones and eyes (setup_controls)
var hand_bones := {}                      # engine finger bone -> Skeleton3D bone
var mech: WeaponMech = null
var mech_settled := false                 # the pending reset request of the springs has had its passes here
var _live := {}                           # the bones the K.O. replay leaves to their own systems (live_bones), found at its start
var spins: Array = []                     # the joints that turn draws of the model (extras.sc3_spin): [{bone, speed, angle}]


## The fighter glb at `fighter_path` under `parent`, with the clips of `motions_path` and the weapon glb `weapon_path` (default: the
## costume's, WeaponAttach); ik_off: no hand IK; armed false: no weapon at all without `weapon_path` (the select's Olcadan).
## Without `fighter_path` a rig with no model, whose parts the caller sets (tests).
func _init(fighter_path := "", motions_path := "", parent: Node = null, ik_off := false, weapon_path := "", armed := true) -> void:
	if fighter_path == "":
		return
	node = (load(fighter_path) as PackedScene).instantiate()
	if weapon_path != "":
		WeaponAttach.attach(node, weapon_path)
	elif armed:
		WeaponAttach.attach_default(node, fighter_path)
	DrawLayers.split(node)                       # the blended layers in the game's draw order
	parent.add_child(node)
	motion_node = node.find_child("root_motion", true, false) as Node3D
	skeleton = node.find_child("Skeleton3D", true, false) as Skeleton3D
	var froot: Node = node if node.has_meta("extras") else node.find_child("fighter", true, false)
	extras = froot.get_meta("extras", {}) if froot else {}
	helpers = HelperBones.of(extras, skeleton)
	spins = spins_of(extras, skeleton)
	var motions := (load(motions_path) as PackedScene).instantiate()
	lib = (motions.find_child("AnimationPlayer", true, false) as AnimationPlayer).get_animation_library(&"")   # read only: shared
	var mroot: Node = motions if motions.has_meta("extras") else motions.find_child("fighter", true, false)
	var mx: Dictionary = mroot.get_meta("extras", {}) if mroot else {}
	attacks = mx.get("sc3_attacks", {})
	ik_clips = mx.get("sc3_ik", {})
	kh11 = mx.get("sc3_kh11", {})
	kh11 = pack_for(kh11, fighter_path, weapon_path)
	if not kh11.is_empty() and extras.has("sc3_weapon_weights"):   # pack_for made it a copy
		kh11["weapon_weights"] = extras.sc3_weapon_weights
	clip_yaw = mx.get("sc3_clip_yaw", {})
	clip_slots = mx.get("sc3_clip_slots", {})
	clip_parents = mx.get("sc3_clip_parents", {})
	motions.free()
	arm_ik = not ik_off
	if arm_ik:
		_setup_ik()


## The joints of `ex` = the fighter root's extras that turn draws of the model (`sc3_spin`, tools/sc3_gltf.py `spin_joints`:
## Yoshimitsu's gears): a child joint per bone and matrix channel of the modifier op 0x41 (docs/formats/model.md 3.2).
static func spins_of(ex: Dictionary, sk: Skeleton3D) -> Array:
	var out := []
	for e in ex.get("sc3_spin", []):
		out.append({bone = sk.find_bone(String(e.bone)), speed = float(e.speed), angle = float(e.angle)})
	return out


## One drawn frame of the model's own animations: the materials' (FighterLight.step) and the turning joints (record 4: the frame
## draws the stepped angle, a rotation about y in the bone's frame).
func step_model(dt: float) -> void:
	if light:
		light.step(dt)
	for s in spins:
		s.angle = StageAnim.spin_angle(s.angle, s.speed, dt)
	_turn_spins()


func _turn_spins() -> void:
	for s in spins:
		skeleton.set_bone_pose_rotation(s.bone, StageAnim.rot_y(s.angle).get_rotation_quaternion())


## FUN_001e1c20's draw flags on the fighter scene `node`: the body's meshes drawn while `body` (+0x2334), the weapon's
## (WeaponAttach.PART) while `weapon` (+0x2338), each layer (DrawLayers) with its mesh; applied when they change.  The a3 command
## 4008 sets them apart: 0xa0's side 1 keeps its weapon once its body goes.  `off`: the entries of the weapon file's table of weight
## words that hold 0 (FighterMotion.words_off), as bits: the engine does not draw a node of weight 0, so a part under one
## (WeaponAttach.WORD: the severed tails, one per costume) stays hidden.
static func show_drawn(node: Node3D, body: bool, weapon: bool, off := 0) -> void:
	var bits := int(body) | int(weapon) << 1 | off << 2
	if int(node.get_meta(DRAWN, -1)) == bits:
		return
	node.set_meta(DRAWN, bits)
	node.visible = body or weapon
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		if not mi.has_meta(DrawLayers.META):
			mi.visible = weapon and not (mi.has_meta(WeaponAttach.WORD) and off >> int(mi.get_meta(WeaponAttach.WORD)) & 1) \
					if mi.has_meta(WeaponAttach.PART) else body


## Whether show_drawn last drew the body of `node` (the body model's draw byte, +0x22d0's +0x69, which the effects read; a
## node it never set: its visibility).
static func body_drawn(node: Node3D) -> bool:
	return int(node.get_meta(DRAWN, int(node.visible))) & 1 != 0


## The `extras.sc3_kh11` table of a motions glb for the fighter file `fighter_path`, with the roster entry's own fighter id: Abyss and
## Night Terror play another fighter's pack (Roster.kh11_slot), whose table names the donor, and keep their own id as the resource id
## too (FUN_001d5fa8 stores the id itself, the loader remaps it).  Olcadan, the random-fighter id, plays the picked fighter's pack on
## his own body: the pick stays the table's `resource_id` (+0x2322 and its copies, FUN_001a1568; the captures: id 0x25, resource id =
## the pick, docs/04 2.2.1).  An empty table stays empty (no scripts).
static func own_pack(kh11_table: Dictionary, fighter_path: String) -> Dictionary:
	var rid := Roster.id_of(ViewerCatalog.block_of(ViewerCatalog.slot_of(fighter_path, "fighter_")))
	if kh11_table.is_empty() or rid < 0 or int(kh11_table.get("fighter_id", -1)) == rid:
		return kh11_table
	var out := kh11_table.duplicate()
	if Roster.is_random(rid):
		out["resource_id"] = int(kh11_table.get("fighter_id", rid))
	out["fighter_id"] = rid
	return out


## The pack table a bout side starts with: `kh11_table` of the motions glb with the roster entry's own fighter id (own_pack) and the
## loadout of the fighter and weapon files (with_loadout).
static func pack_for(kh11_table: Dictionary, fighter_path: String, weapon_path := "") -> Dictionary:
	var out := with_loadout(own_pack(kh11_table, fighter_path), fighter_path, weapon_path)
	if not out.is_empty() and not ivy().is_empty():   # bank 4's clip lengths (with_loadout made `out` a copy)
		out["ivy_frames"] = ivy().frames
	return out


## `kh11_table` with the variant and the weapon index the fighter file and its weapon file stand for (WeaponAttach.loadout_of): the
## bout writes them into the fighter before its scripts first run.  An empty table (no scripts) stays empty.
static func with_loadout(kh11_table: Dictionary, fighter_path: String, weapon_path := "") -> Dictionary:
	if kh11_table.is_empty():
		return kh11_table
	var lo := WeaponAttach.loadout_of(fighter_path, weapon_path)
	var out := kh11_table.duplicate()
	out["variant"] = lo[0]
	out["weapon"] = lo[1]
	return out


## extras.sc3_sound of a fighter glb for the voice language: the file holds the voices of CHAR half A (the voice flag 0, Japanese)
## and, for a fighter with a second voice, those of half B as `voice_alt` (flag 1, English; Roster.char_slot, docs/04 2.2).
static func sound_extras(fighter_extras: Dictionary, english: bool) -> Dictionary:
	var sx: Dictionary = fighter_extras.get("sc3_sound", {})
	if not english or not sx.has("voice_alt"):
		return sx
	var out := sx.duplicate()
	for k in ["voice", "voice_index", "voice_groups", "voice_seqs", "lips", "voice_alt"]:
		out.erase(k)
	out.merge(sx.voice_alt)
	return out


## motions_0000.glb's clips, base turns and stored slots (banks 1..3), shared by every rig.
## extras.sc3_hands of the shared hand poses (motions/hands_0002.glb), empty without the file.
static func hands_extras() -> Dictionary:
	if not ResourceLoader.exists(HANDS):
		return {}
	var hs := (load(HANDS) as PackedScene).instantiate()
	var hr: Node = hs if hs.has_meta("extras") else hs.find_child("hands", true, false)
	var hx: Dictionary = hr.get_meta("extras", {}).get("sc3_hands", {}) if hr else {}
	hs.free()
	return hx


## motions_0003.glb's clips, root extras and clip frame counts (extras.sc3_pack_frames): bank 4, IVY COMMON MOTION, which every
## fighter's pack table holds (sc3_fighter_spawn) and Ivy's own moves play; shared by every rig, empty without the file.
static func ivy() -> Dictionary:
	if _ivy.is_empty() and ResourceLoader.exists(IVY_MOTIONS):
		var s := (load(IVY_MOTIONS) as PackedScene).instantiate()
		var r: Node = s if s.has_meta("extras") else s.find_child("fighter", true, false)
		var x: Dictionary = r.get_meta("extras", {}) if r else {}
		_ivy = {lib = (s.find_child("AnimationPlayer", true, false) as AnimationPlayer).get_animation_library(&""), extras = x,
				frames = x.get("sc3_pack_frames", [])}
		s.free()
	return _ivy


static func common() -> Dictionary:
	if _common.is_empty() and ResourceLoader.exists(COMMON_MOTIONS):
		var cs := (load(COMMON_MOTIONS) as PackedScene).instantiate()
		var croot: Node = cs if cs.has_meta("extras") else cs.find_child("fighter", true, false)
		var cx: Dictionary = croot.get_meta("extras", {}) if croot else {}
		_common = {lib = (cs.find_child("AnimationPlayer", true, false) as AnimationPlayer).get_animation_library(&""),
				yaw = cx.get("sc3_clip_yaw", {}), slots = cx.get("sc3_clip_slots", {}),
				parents = cx.get("sc3_clip_parents", {}), layers = cx.get("sc3_weapon_layers", {}), ik = cx.get("sc3_ik", {})}
		cs.free()
	return _common


## This fighter as the next side of `bout` (or, with `slot`, spawned again in that side's place: Bout.respawn), standing at `pos`
## facing `yaw` (radians about +y).
func join(bout: Bout, pos: Vector3, yaw: float, slot := -1) -> FighterMotion:
	var c := common()
	var joined := bout.add(kh11, pos, yaw / TAU, lib, c.get("lib")) if slot < 0 else \
			bout.respawn(slot, kh11, pos, yaw / TAU, lib, c.get("lib"))
	joined.hit_shapes(Marshalls.base64_to_raw(str(extras.get("sc3_hit_shapes", ""))))
	attach(joined)
	return fm


## The model and pose of the bout side `fighter` (its fighter object as it stands: joined, or bound to a loaded state).
func attach(fighter: FighterMotion) -> void:
	var c := common()
	fm = fighter
	side = fighter.side
	var iv := ivy()
	fm.libs = [lib, c.get("lib"), null, null, iv.get("lib")]
	fm.clip_yaw = [clip_yaw, c.get("yaw", {}), {}, {}, iv.get("extras", {}).get("sc3_clip_yaw", {})]
	fm.clip_ik = [ik_clips, c.get("ik", {}), {}, {}, iv.get("extras", {}).get("sc3_ik", {})]
	pose_eval = FighterPose.new(skeleton, motion_node, lib, c.get("lib"), kh11.get("bones", []))
	pose_eval.clip_yaw = [clip_yaw, c.get("yaw", {}), {}, {}, {}]
	pose_eval.clip_slots = [clip_slots, c.get("slots", {}), {}, {}, {}]
	pose_eval.clip_parents = [clip_parents, c.get("parents", {}), {}, {}, {}]
	pose_eval.clip_ik = [ik_clips, c.get("ik", {}), {}, {}, {}]
	pose_eval.weapon_layers = c.get("layers", {})       # every fighter's weapon layer, picked by +0x2324 (use_layer)
	if not iv.is_empty():
		pose_eval.set_ivy(iv.lib, iv.extras)
	fm.size = pose_eval.size                         # pose object +0x3c0
	fm.chain_lengths = pose_eval.chain_lengths
	var hip := skeleton.find_bone("momo_r")
	if hip >= 0:                                     # pose object +0x3c4 (a5_parse.weapon_scale)
		pose_eval.hip_scale = skeleton.get_bone_rest(hip).origin.x / HIP_REF
		fm.hip_scale = pose_eval.hip_scale
	node.position = fm.position()
	node.rotation.y = fm.facing() * TAU


## Bank 2 of a select preview (FighterPose.BANK_SELECT): the clips of select_motions.glb and its root extras (sc3_clip_yaw,
## sc3_clip_slots, sc3_clip_parents), for the pose and the root motion.  After `join`.
func set_select_clips(select_lib: AnimationLibrary, ex: Dictionary) -> void:
	fm.libs[2] = select_lib
	fm.clip_yaw[2] = ex.get("sc3_clip_yaw", {})
	fm.clip_ik[2] = ex.get("sc3_ik", {})
	pose_eval.libs[3] = select_lib
	pose_eval.clip_yaw[3] = ex.get("sc3_clip_yaw", {})
	pose_eval.clip_slots[3] = ex.get("sc3_clip_slots", {})
	pose_eval.clip_parents[3] = ex.get("sc3_clip_parents", {})
	pose_eval.clip_ik[3] = ex.get("sc3_ik", {})


## Bank 3 of an a3 scene (FighterPose.BANK_EVENT, FighterMotion.set_event_pack): the clips of its glb (`Ending`'s motions) and
## its root extras, for the pose and the root motion.  After `join`.
func set_event_clips(frames: PackedInt32Array, event_lib: AnimationLibrary, ex: Dictionary) -> void:
	fm.set_event_pack(frames, event_lib, ex.get("sc3_clip_yaw", {}), ex.get("sc3_ik", {}))
	pose_eval.set_event(event_lib, ex)


## The opponent's clips for a throw (FighterPose bank BANK_OPP): the other fighter's own clips, base turns, slots, weapon bytes
## and IK targets.
func set_opponent_clips(other_lib: AnimationLibrary, other_yaw: Dictionary, other_slots: Dictionary, other_parents := {},
		other_ik := {}) -> void:
	pose_eval.libs[2] = other_lib
	pose_eval.clip_yaw[2] = other_yaw
	pose_eval.clip_slots[2] = other_slots
	pose_eval.clip_parents[2] = other_parents
	pose_eval.clip_ik[2] = other_ik


func set_opponent(other: FighterRig) -> void:
	set_opponent_clips(other.lib, other.clip_yaw, other.clip_slots, other.clip_parents, other.ik_clips)


## The spring bones of the fighter glb's extras.sc3_swing (SwingSystem, docs/formats/model.md 5.6); false without them.
func setup_swing() -> bool:
	var desc: Dictionary = extras.get("sc3_swing", {})
	if skeleton == null or desc.is_empty():
		return false
	swing = SwingSystem.new(desc, fm.m.s16(fm.f + WeaponTable.F_LAYER_ID) if fm else -1)   # the chained weapons by fighter id
	var n := 0
	for list in [desc["springs"], desc["colliders"], desc.get("joints", [])]:
		for d in list:
			for pair in [[d["bone"], d["name"]], [d["parent_bone"], d["parent"]]]:
				if pair[1] != null and skeleton.find_bone(pair[1]) >= 0:
					swing_bones[int(pair[0])] = skeleton.find_bone(pair[1])
					n = maxi(n, int(pair[0]) + 1)
	swing_mats.clear()
	for i in n:
		swing_mats.append(Transform3D.IDENTITY)
	return true


## One spring frame (or the settle at a start): this frame's bone matrices in, the springs out onto the skeleton; floor_y
## (Vector3 -> float): the floor height under the fighter.
func swing_frame(wind: Vector3, floor_y: Callable, settle := false, recorded := false) -> void:
	if swing == null:
		return
	var g := skeleton.global_transform
	for e in swing_bones:
		swing_mats[e] = g * skeleton.get_bone_global_pose(swing_bones[e])
	var at := motion_node.global_position if motion_node else node.global_position
	var fy: float = floor_y.call(Vector3(at.x, node.global_position.y, at.z))
	if fm:                                           # FUN_001e6838's mode and weight of the chained weapons
		swing.chain_mode = fm.m.s32(fm.f + HitReact.SPRING_MODE)
		swing.chain_weight = fm.m.f32(fm.f + HitReact.SPRING_WEIGHT)
	if settle:
		mech_settled = false                         # the request is taken: the next one is another
		swing.settle(swing_mats, wind, fy)
	else:
		swing.frame(swing_mats, wind, fy, 1, recorded)
	swing.write_back(skeleton, swing_bones, swing_mats, g)


## The fighter's and weapon's lit materials (extras.sc3_light.materials, the weapon's merged by WeaponAttach): FighterLight's ops.
func light_ops() -> Dictionary:
	return extras.get("sc3_light", {}).get("materials", {})


## The materials' lighting (FighterLight on extras.sc3_light); false without lit materials.
func bind_light() -> bool:
	var ops := light_ops()
	if ops.is_empty():
		return false
	light = FighterLight.new()
	light.bind(node, ops, side)
	TableSort.bind(node, ops, extras.get("sc3_env", []))
	return true


## The fighter's and weapon's env passes (env_passes); false without any.
func bind_env() -> bool:
	env = env_passes(node, extras, side)
	return env != null


## The extra pass of the fighter's and weapon's draws (w0 0x0089080b, docs/formats/model.md 2.2): a sphere env map blended by
## its own descriptor, mostly added with C = Ad over the pass before it (tools/sc3_gltf.py env_keys / env_blend), run like the
## stage's env passes (StageTex) on the scene `root` from `ex` = its fighter root's extras (sc3_env, the weapon's appended by
## WeaponAttach); null without any.  Without it the pass's meshes draw the env map on the model's UVs over the base (regression:
## black patches on the metal of the select's previews and the viewer's P2).  The blended passes (additive, Cd x As) take their
## section's render priority (FighterLight.priority) for the fighter of side `side` (0 = P1); the weapon's are named
## `weapon_env_..` (tools/sc3_gltf.py env_materials).
static func env_passes(root: Node, ex: Dictionary, side := 0) -> StageTex:
	var e: Array = ex.get("sc3_env", [])
	if e.is_empty():
		return null
	var t := StageTex.new({"env": e})
	StageMips.apply_ops(root, ex.get("sc3_light", {}).get("materials", {}))   # the passes' base level as FighterLight draws it
	t.bind(root)
	for p in t.env:
		if p.shader != null:
			(p.shader as ShaderMaterial).set_shader_parameter("edge_lost", true)       # as the model's own draws (GsDepth.CORNER_GLSL)
		if p.shader != null and p.blend != StageTex.ENV_OPAQUE:
			(p.shader as ShaderMaterial).render_priority = FighterLight.priority(int(p.section),
					not String(p.material).begins_with(WEAPON_ENV), side)
	return t


## The env-pass materials of `ex` (sc3_env) that a surface under `root` draws without the env shader (tests).
static func env_unbound(root: Node, ex: Dictionary) -> Array:
	var names := {}
	for e in ex.get("sc3_env", []):
		names[e.material] = true
	var out := []
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			if mat == null or not names.has(mat.resource_name):
				continue
			var sm := mi.get_surface_override_material(s) as ShaderMaterial
			if sm == null or sm.get_shader_parameter("env_tex") == null:
				out.append(mat.resource_name)
	return out


## The light channel's points (FUN_00147cc0: the body node and the weapon bone [L]).
func light_points() -> Array:
	var out := []
	var body := motion_node.find_child("body", false, false) as Node3D if motion_node else null
	if body:
		out.append(body.global_position)
	var b := skeleton.find_bone("buki_1") if skeleton else -1
	if b >= 0:
		out.append((skeleton.global_transform * skeleton.get_bone_global_pose(b)).origin)
	if out.is_empty():
		out.append(node.global_position + Vector3(0, 1, 0))
	return out


## The pose evaluation of this tick (FUN_001df448): the layers, the placement, the look, the hand IK and the blend; returns
## slot_world for Bout.step.
func pose() -> Callable:
	pose_eval.root_basis = fm.root_basis()
	pose_eval.eval_flags = fm.eval_flags()
	pose_eval.parent_table = fm.weapon_table()
	pose_eval.ik_walk = fm.ik_walk()
	pose_eval.use_layer(fm.weapon_layer_id())
	_scale_weapon()
	pose_eval.apply(fm.layers())
	node.position = fm.position()
	node.basis = placement_basis(fm.facing())
	var lk := fm.look_params()
	pose_eval.look(lk.target, lk.on and not look_off, lk.scale, lk.rate, lk.step)
	if arm_ik:
		pose_eval.hand_ik()
	pose_eval.finish()                               # the weapons on their bones' final pose (the blend: the world step)
	if defer_helpers:
		helpers_due = true                           # set from the final pose by apply_world_slots (or flush_helpers)
	else:
		helper_frame()
	if fm.vm.hands_of.has(fm.f):                     # FUN_001c8b20 after the body's pose
		fm.vm.hands_of[fm.f].apply(fm.f, skeleton, skeleton.global_transform, hand_bones)
	if face_pose and not eyes_off:                   # the face objects (FUN_001d20b0 / FUN_001d1cb0)
		var ey := fm.eye_params()
		var fc = fm.task_2nd.face if fm.task_2nd and not face_layers_off else null
		face_pose.apply(skeleton, skeleton.global_transform, ey.target, ey.on and not look_off, ey.mirror,
				fc.layers(fm.f) if fc else [], fc.smoothing(fm.f) if fc else PackedFloat32Array())
	return slot_world


## The face controller and eyes (extras.sc3_face_poses / sc3_face: FaceCtl in the 2ND task, FacePose), the fingers (`hands`:
## motions/hands_0002.glb extras.sc3_hands with extras.sc3_fingers) and the weapon mechanisms (extras.sc3_mech).  A side whose
## model was made anew (BoutViewer._reload_side) keeps its controllers: the character's files stay in the game's memory.
func setup_controls(hands: Dictionary, with_face := true, with_mech := true) -> void:
	var fp: Dictionary = extras.get("sc3_face_poses", {})
	var face: Array = extras.get("sc3_face", [])
	if with_face and not fp.is_empty() and fm.task_2nd.face == null:
		fm.face_ctl(fp.get("selector", []))
	if not face.is_empty():
		face_pose = FacePose.new(skeleton, face)
		face_pose.poses = fp.get("poses", [])
	var names: Array = extras.get("sc3_fingers", [])
	if not hands.is_empty() and not names.is_empty():
		if fm.task_2nd.hands == null:
			fm.hand_ctl(hands)
		for i in names.size():                         # engine bones 30..59
			var b := skeleton.find_bone(String(names[i])) if String(names[i]) != "" else -1
			if b >= 0:
				hand_bones[HandPose.FINGER_FIRST + i] = b
	var recs: Array = extras.get("sc3_mech", [])
	if with_mech and not recs.is_empty():
		mech = fm.mech_ctl(skeleton, recs)


## The weapon slots' scale vectors on the weapon bones, as the pose evaluator multiplies them in (FUN_001c73a8): the ones the last
## 2ND task left (FUN_001e9258, after its springs).
func _scale_weapon() -> void:
	var v: Array = fm.weapon_scales()
	for i in v.size():
		var b := skeleton.find_bone("buki_%d" % (i + 1))
		if b >= 0:
			skeleton.set_bone_pose_scale(b, skeleton.get_bone_rest(b).basis.get_scale() * (v[i] as Vector3))


## After the world step: the mechanisms' helper list, which sc3_collision_pass runs before the springs (`swing_frame` comes next).
## The tick that takes the springs' reset request runs the pass SETTLE_PASSES times; under the K.O. replay (`frozen`) the 1ST task
## runs it once and the request waits for the 2ND task.
func after_world(camera_pos: Vector3, frozen := false) -> void:
	var pending := fm.spring_reset_pending() and not frozen
	if mech:
		mech.recorded = frozen
		for i in SwingSystem.SETTLE_PASSES if pending and not mech_settled else 1:
			mech.update(fm.f, skeleton, skeleton.global_transform, fm.opp_slot2(), camera_pos)
	mech_settled = pending


## The K.O. replay's own pose of this fighter (KoReplay.host_frame / host_sink, `capture_pose`).
func capture() -> PackedFloat32Array:
	return capture_pose(node, skeleton)


## The game records the matrix slots 1 .. RECORDED alone: the helper bones, the springs and the weapon's nested bones run on the
## restored pose (sc3_collision_pass, mode 1), and the model's own joints too.
func replay(a: PackedFloat32Array, b: PackedFloat32Array, t: float) -> void:
	if _live.is_empty():
		_live = live_bones(skeleton, extras.get("sc3_bone_index", []))
	replay_pose(node, skeleton, a, b, t, _live)
	helper_frame(true)
	_turn_spins()


## The bones of `sk` a K.O. replay does not restore, as a set: the model's bones past the recorded slots (`index`: the name by
## engine bone, extras.sc3_bone_index) and the bones under the weapon slots.
static func live_bones(sk: Skeleton3D, index: Array) -> Dictionary:
	var out := {}
	for i in range(RECORDED - 1, index.size()):               # engine bone i is slot i + 2
		var b := sk.find_bone(String(index[i])) if index[i] != null else -1
		if b >= 0:
			out[b] = true
	for b in sk.get_bone_count():
		var p := sk.get_bone_parent(b)
		if p >= 0 and not sk.get_bone_name(b).begins_with("buki_") and (out.has(p) or sk.get_bone_name(p).begins_with("buki_")):
			out[b] = true
	return out


## A fighter's pose for the K.O. replay (the port's stand-in for the game's 87 world matrices, FUN_001c99b0): the node's world
## matrix and each bone's, 12 floats each (the basis columns, then the origin).
static func capture_pose(fighter: Node3D, sk: Skeleton3D) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if fighter == null or sk == null:
		return out
	_put(out, fighter.global_transform)
	var g := sk.global_transform
	for i in sk.get_bone_count():
		_put(out, g * sk.get_bone_global_pose(i))
	return out


static func _put(out: PackedFloat32Array, t: Transform3D) -> void:
	for v in [t.basis.x, t.basis.y, t.basis.z, t.origin]:
		out.append(v.x)
		out.append(v.y)
		out.append(v.z)


static func _matrix(v: PackedFloat32Array, i: int) -> Transform3D:
	var o := 12 * i
	return Transform3D(Vector3(v[o], v[o + 1], v[o + 2]), Vector3(v[o + 3], v[o + 4], v[o + 5]), Vector3(v[o + 6], v[o + 7], v[o + 8]),
			Vector3(v[o + 9], v[o + 10], v[o + 11]))


## Two captured poses `a` / `b` blended at `t` onto the fighter: the world matrices between them (KoReplay.lerp_matrix, as
## FUN_001c9d90 does the game's), the node's as its transform and the bones' back to local poses, parents first.  The bones of
## the set `live` keep their local poses.
static func replay_pose(fighter: Node3D, sk: Skeleton3D, a: PackedFloat32Array, b: PackedFloat32Array, t: float,
		live := {}) -> void:
	if fighter == null or sk == null:
		return
	var n := sk.get_bone_count()
	if a.size() != 12 * (n + 1) or b.size() != a.size():
		return
	fighter.global_transform = KoReplay.lerp_matrix(_matrix(a, 0), _matrix(b, 0), t)
	var to_sk := sk.global_transform.affine_inverse()
	var glob: Array[Transform3D] = []
	glob.resize(n)
	for i in n:
		glob[i] = to_sk * KoReplay.lerp_matrix(_matrix(a, i + 1), _matrix(b, i + 1), t)
	for i in n:
		if live.has(i):
			continue
		var parent := sk.get_bone_parent(i)
		var local := (glob[parent].affine_inverse() if parent >= 0 else Transform3D.IDENTITY) * glob[i]
		sk.set_bone_pose_position(i, local.origin)
		sk.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())
		sk.set_bone_pose_scale(i, local.basis.get_scale())


## The placement's rows (FUN_00101638 on the facing in turns): the VU's cosine of the turns about x and z, 0, is 0x3f800001, so
## the game's bodies stand 2.4e-7 of their height taller than under a plain rotation about y.
static func placement_basis(facing: float) -> Basis:
	var r := VuTrig.euler_rows(Vector3(0.0, facing, 0.0))
	return Basis(r[0], r[1], r[2])


## The world matrix of matrix-array slot `slot`: 0 the fighter node, 1 root_motion, 2 .. 22 the body bones of kh11.bones,
## 23 .. 31 the weapon bones buki_1 ..., beyond the bone of index slot - 2 (face_slot; without the bone the root's).
func slot_world(slot: int) -> Transform3D:
	if slot == 0:
		return node.global_transform
	if slot > FighterFx.WEAPON_LAST:
		return face_slot(slot)
	if slot == 1:
		return motion_node.global_transform if motion_node else node.global_transform
	var names: Array = kh11.get("bones", [])
	var nm := ("buki_%d" % (slot - FighterFx.WEAPON_FIRST + 1)) if slot >= FighterFx.WEAPON_FIRST else \
			(str(names[slot - 2]) if slot - 2 < names.size() else "")
	var b := skeleton.find_bone(nm) if nm != "" else -1
	if b >= 0:
		return skeleton.global_transform * skeleton.get_bone_global_pose(b)
	return slot_world(1) if slot >= FighterFx.WEAPON_FIRST else node.global_transform   # a weapon slot without a bone: the root's


## The world matrix of slot `slot` past the weapon slots: the bone of index slot - 2 (extras.sc3_bone_index; older glbs: the face
## bones of extras.sc3_face), else the root's (the breath's mouth, the trail samplers' eyes and slot 9's springs).
func face_slot(slot: int) -> Transform3D:
	var idx: Array = extras.get("sc3_bone_index", [])
	if slot - 2 >= 0 and slot - 2 < idx.size() and idx[slot - 2] != null:
		var bi := skeleton.find_bone(String(idx[slot - 2]))
		if bi >= 0:
			return skeleton.global_transform * skeleton.get_bone_global_pose(bi)
	for r in extras.get("sc3_face", []):
		if int(r.get("index", -1)) == slot - 2:
			var b := skeleton.find_bone(String(r.bone))
			if b >= 0:
				return skeleton.global_transform * skeleton.get_bone_global_pose(b)
	return slot_world(slot if slot <= FighterFx.WEAPON_LAST else 1)


## The fighter's state +0x2320 and sub-state +0x232e (the breath's gates).
func state() -> Array:
	return [fm.m.s16(fm.f + 0x2320), fm.m.s16(fm.f + 0x232e)] if fm else [0, 0]


## FUN_001d0980 on the final body pose (after the look, the IK, the blend and the world step's legs): every helper bone by its
## rule from the fighter's own skeleton (HelperBones; the motion packs' baked helper keys are another skeleton's for the common
## packs), then the weapon's.  `recorded`: under a K.O. replay.
func helper_frame(recorded := false) -> void:
	helpers_due = false
	if helpers:
		helpers.apply(recorded)


## The helper bones pose() left for apply_world_slots, when that did not run (the K.O. replay's freeze, no world step).
func flush_helpers() -> void:
	if helpers_due:
		helper_frame()


## The slots 2 .. 31 as the world step left them (`world`: the bout's WorldStep: the legs, the lift, the lean and the pose blend)
## back onto the skeleton (put_world_slots), after the fighter's node took the position the world step left.
func apply_world_slots(world: WorldStep) -> void:
	node.position = fm.position()
	var after := func(s: int) -> Transform3D: return Transform3D(world.slot_basis(fm.f, s), world.slot_pos(fm.f, s))
	put_world_slots(skeleton, kh11.get("bones", []), after)
	helper_frame()                                        # from the legs the world step left


## The slots the world step left (`after(slot)`, world space) back onto `sk` exactly, as the game draws its array: parents
## first, the body slots 2 .. 22 by the pack's bone `names`, then the weapon slots 23 .. 31 (buki_1 ..: LegIK put them back on
## their parents after the lift, the lean and the legs); each bone keeps its pose scale (the weapon scale).  A slot the pose blend
## left degenerate (its rows cancelled, PoseBlend.drawable) keeps the bone's own axes at the slot's origin for that frame.
## The fighter's node must already stand where the world step left the position: the slots are not shifted (regression: the
## bones went in less the root's horizontal move with the node moved after them, so the ground pass's height change (+0x4424,
## the same correction the leg pass lifts the array by) stood on them twice).
static func put_world_slots(sk: Skeleton3D, names: Array, after: Callable) -> void:
	var to_sk := sk.global_transform.affine_inverse()
	for slot in range(2, FighterFx.WEAPON_LAST + 1):
		var nm := ("buki_%d" % (slot - FighterFx.WEAPON_FIRST + 1)) if slot >= FighterFx.WEAPON_FIRST else \
				(str(names[slot - 2]) if slot - 2 < names.size() else "")
		var b := sk.find_bone(nm) if nm != "" else -1
		if b < 0:
			continue
		var g := PoseBlend.drawable(to_sk * (after.call(slot) as Transform3D), sk.get_bone_global_pose(b))
		var parent := sk.get_bone_parent(b)
		var local := (sk.get_bone_global_pose(parent).affine_inverse() if parent >= 0 else Transform3D.IDENTITY) * g
		sk.set_bone_pose_position(b, local.origin)
		sk.set_bone_pose_rotation(b, local.basis.get_rotation_quaternion())
		sk.force_update_all_bone_transforms()


func _setup_ik() -> void:
	ik = extras.get("sc3_ik", {})
	ik_bones.clear()
	if skeleton == null or int(ik.get("mode", 0)) != 1:
		return
	for c in HandIK.CHAINS:
		var ids := []
		for n in c:
			ids.append(skeleton.find_bone(n))
		if ids.has(-1):
			ik_bones.clear()
			return
		ik_bones.append([ids, [HandIK.length(skeleton.get_bone_rest(ids[0]).origin), HandIK.length(skeleton.get_bone_rest(ids[1]).origin)]])
		for b in ids.slice(0, 3):
			ik_rest[b] = skeleton.get_bone_pose_position(b)


## The clip the fighter shows (the first layer's own-pack clip) and its time in seconds.
func clip_name() -> String:
	for L in fm.layers():
		return "clip_%03d" % L.clip if L.bank == 0 else ""
	return ""


func clip_time() -> float:
	for L in fm.layers():
		return float(L.time) / TICKS
	return 0.0


## The clip browser's hand IK (--vm=off: no motion record, so no IK flag) of the shown clip `clip` at `time` seconds (HandIK.solve
## on the clip's targets, extras.sc3_ik of the motions glb), for a fighter with one weapon in both hands (mode 1) [port
## convention]; the VM's is FighterPose.hand_ik.
func hand_ik(clip: String, time: float) -> void:
	if ik_bones.is_empty():
		return
	for b in ik_rest:
		skeleton.set_bone_pose_position(b, ik_rest[b])
	var tg: Dictionary = ik_clips.get(clip, {})
	if tg.is_empty():
		return
	skeleton.force_update_all_bone_transforms()     # the global poses of this frame's clip pose, not the cached ones
	var size := float(ik.get("size", 1.0))
	for k in ik_bones.size():
		var ids: Array = ik_bones[k][0]
		var lens: Array = ik_bones[k][1]
		var local := HandIK.target(tg, k, time * TICKS) * size
		var target := skeleton.get_bone_global_pose(ids[3]) * local
		var out: Array = HandIK.solve(skeleton.get_bone_global_pose(ids[2]), skeleton.get_bone_global_pose(ids[1]),
				skeleton.get_bone_global_pose(ids[0]), target, 1.0, lens[0], lens[1])
		for m in 3:                         # root, mid, end: back to local poses under their (updated) parents
			var b: int = ids[2 - m]
			var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(b))
			var local_m := parent.affine_inverse() * (out[m] as Transform3D)
			skeleton.set_bone_pose_position(b, local_m.origin)
			skeleton.set_bone_pose_rotation(b, local_m.basis.get_rotation_quaternion())
			skeleton.force_update_all_bone_transforms()
