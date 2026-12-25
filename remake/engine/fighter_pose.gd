class_name FighterPose
extends RefCounted
## The pose of the motion-script VM's layers (FighterMotion.layers, docs/formats/animation.md 2.3; the evaluator FUN_001c5f00):
## layer 0 sets every bone its clip has, layers 1..4 blend into the slots their mask holds with the slot's weight (rotation
## slerp, translation lerp).  Body bone b is slot b + 2; the weapon bones (21..29, slots 25..42) take slots 23..31's weights
## (0 on the extra layers unless they carry +0x38); the helper bones baked into the clips follow the slot of their nearest
## body ancestor, and HelperBones then sets them from the fighter's own rules after the pose (FUN_001d0980, docs/formats/model.md
## 5.3).  The root slot (1) keeps only its height (times the layer's y
## axis scale and the fighter's hip scale +0x3c4): its ground travel is already in the fighter's position (root motion,
## FUN_001df050); an a3 scene's fighters (flag 8: no root motion, the evaluator's flags 0, `eval_flags`) keep its x / z as well; the clip's root yaw goes to the layer's +0x9c (root motion, facing), while the body turns about the root by
## the layer's yaw +0x94 plus the clip's base turn (header +0x10 & 0xf000 / 65536: half a turn on the throws' victim clips,
## motions glb `extras.sc3_clip_yaw`; FUN_001c39c8 channel type 0x13): that
## rotation goes into the root's children, slots 2 (mune1) and 14 (koshi), before the layer is blended, and the root itself
## stays unrotated (FUN_001c5f00), as the captures show (the root slot's world matrix = position + height, rotated
## by the facing; test_fighter_pose.gd).  The weapon bones the clips place in the same space (buki_1 / buki_2, top-level
## beside mune1 / koshi) turn with them, position and rotation: else a turned layer leaves the weapons behind.
## Clips: bank 0 from the fighter's motions glb (`clip_NNN`), banks 1..3 from a5/0000's (motions_0000.glb, the common pack),
## bank 4 from a5/0003's (motions_0003.glb, IVY COMMON MOTION, libs[5]), BANK_OPP from the opponent's (a player clip id of
## nibble 8 (bit 15, pack slot 8; nibbles 9 .. 12 are the opponent's banks 1 .. 4 as its load copied them, bank_of) / a layer whose pack +0 is
## the opponent's: the throws' victim plays the thrower's clip); while the select runs bank 2 is a2/0037's MOTION pack
## (select_motions.glb, libs[3]: the previews, sc3_fighter_spawn with DAT_00429d84 set, docs/04 2.2.2).

const FPS := 59.94
const WEAPON_BONES := 9                   # extra bones 21..29 = buki_1..buki_9 (a5_parse.EXTRA_BONES)
const BANK_OPP := FighterMotion.BANK_MIRROR   # a mirrored clip of bank 0 (pack slot 8): the opponent's own clips (libs[2])
const BANK_COMMON := 1                    # bank 1 = a5/0000's pack, the common one (libs[1]; banks 2 / 3 too in a bout)
const BANK_SELECT := 2                    # bank 2 = the select's pack when libs[3] holds one
const BANK_EVENT := 3                     # bank 3 = an a3 scene's MOTION chunk when libs[4] holds one (EndingScene)
const BANK_IVY := FighterMotion.BANK_IVY  # bank 4 = a5/0003, IVY COMMON MOTION (libs[5]: Ivy's own moves play it)
const BANK_NONE := -1                     # a pack slot the game leaves empty (5 .. 7, 13 .. 15): no clips
const EVAL_ROOT_KEPT := 0                 # `eval_flags`: the root slot keeps its translation (flag 8 set: an a3 scene's fighters)
const EVAL_ROOT_GROUND := 1               # ... its x / z zeroed, root motion has them (every other evaluation)
const EVAL_ROOT_UNSCALED := 0x10          # ... kept, without the hip scale (the event word 2 of the scenes' phases)
const EVAL_ROOT_HEIGHT := 0x20            # ... kept, the hip scale on its height alone (the event word 1)
const LOCAL_SUFFIX := "_local"            # motions glb nodes '<bone>_local': a weapon's local in its clip byte's frame (_weapon_source)
## Import options of the motions glb files: the clips' keys are stored frames at FPS (every frame, or every 2nd / 4th on the
## reduced-rate clips), which the engine blends linearly (animation.md 2).  Godot's defaults resample every track at 30 fps
## (a key every other game frame, the odd frames interpolated) and drop the tracks whose value never changes (the constant
## pose of a bone); both are off here (load_glb) and in the importer defaults (project.godot, remake/assets/*.glb.import), and
## so is the importer's animation optimizer (the AnimationPlayer's `optimizer/enabled`), which drops the keys under its error.
const BAKE_FPS := FPS
const KEEP_IMMUTABLE := false

var skeleton: Skeleton3D
var root_node: Node3D
var libs: Array = []                      # [bank 0 AnimationLibrary, common AnimationLibrary, the opponent's bank 0, the select's, a scene's,
                                          # Ivy's common (bank 4)]
var slot_of := PackedInt32Array()         # Skeleton3D bone -> pose slot (-1 none)
var _tracks := {}                         # Animation -> {bone: [position track, rotation track]}, -1 = root node
var root_children := PackedInt32Array()   # the skeleton bones of slots 2 (mune1) and 14 (koshi)
var root_weapons := PackedInt32Array()    # the weapon bones placed by the clips beside them (buki_1 / buki_2 under body)
var hip_scale := 1.0                      # pose object +0x3c4: x of momo_r / 0.16 (a5_parse.weapon_scale)
var clip_yaw: Array = [{}, {}, {}, {}, {}, {}]    # [own, common, opponent, select, scene, Ivy's common] motions glb extras.sc3_clip_yaw:
                                                 # clip name -> base turn
var clip_slots: Array = [{}, {}, {}, {}, {}, {}]  # [own, common, opponent, select, scene, Ivy's common] extras.sc3_clip_slots: clip name
                                                 # -> stored slots (bit s)
const ALL_SLOTS := 0x7ffffe               # slots 1 .. 22
## The anchored root (pose object +0xf24 = fighter +0x20a4 -> the anchor matrix +0x43e0 of command 56): the root slot's
## rotation is that matrix's (its translation stays the layers'), FUN_001c5f00 after the layers.  Null = none.
var root_basis = null
## FUN_001c5f00's flags (FighterMotion.eval_flags, set by the host with `root_basis`): EVAL_ROOT_GROUND zeroes the root slot's x / z
## after the layers (B03 FUN_001c5ed8: the entry of slot 1 +0x10 / +0x18), the others keep them.  EVAL_ROOT_UNSCALED leaves out
## the hip scale on the slot's translation, EVAL_ROOT_HEIGHT scales only its y (0x1c6420 ..).  [C code; C capture
## ending_standard1.json: in the ending the slot-1 matrices hold the clips' x / z, the fighters' positions 0; the console's scene
## 0xa0: its x / z without the scale 1.05, its y with it]
var eval_flags := EVAL_ROOT_GROUND


func _init(skel: Skeleton3D, root: Node3D, own: AnimationLibrary, common: AnimationLibrary, bones: Array) -> void:
	skeleton = skel
	root_node = root
	libs = [own, common, null, null, null, null]
	slot_of.resize(skel.get_bone_count())
	var engine := {}
	for i in bones.size():
		if str(bones[i]) != "":
			engine[str(bones[i])] = i
	for k in WEAPON_BONES:                           # the weapon bones (extra bones 21..29 = buki_1..buki_9, unnamed in the
		if not engine.has("buki_%d" % (k + 1)):      # fighter's bone list: the WEAP file's): their slots 23..31's weights
			engine["buki_%d" % (k + 1)] = MotionVM.BODY_BONES + k
	for b in skel.get_bone_count():
		var s := -1
		var p := b
		while p >= 0:
			var nm := skel.get_bone_name(p)
			if engine.has(nm):
				var e: int = engine[nm]
				if e < MotionVM.BODY_BONES:
					s = e + 2
				else:
					s = 23 + (e - 21) if p == b else -1
				if s >= 0:
					break
			p = skel.get_bone_parent(p)
		slot_of[b] = s
	for e in [0, 12]:
		if e < bones.size() and str(bones[e]) != "":
			var b := skel.find_bone(str(bones[e]))
			if b >= 0:
				root_children.append(b)
	for b in skel.get_bone_count():                  # the other top-level bones the clips place: the weapons
		if skel.get_bone_parent(b) < 0 and not b in root_children:
			root_weapons.append(b)
	var m2 := skel.find_bone(str(bones[1])) if bones.size() > 1 and str(bones[1]) != "" else -1
	if m2 >= 0:
		size = skel.get_bone_rest(m2).origin.x / HandIK.SIZE_REF


## Bank 3 of an a3 scene (EndingScene): its MOTION chunk's clips `event_lib` with the glb root's extras `ex` (sc3_clip_yaw / slots /
## parents) as the fifth library; the tables the host replaced by shorter lists grow to it.
func set_event(event_lib: AnimationLibrary, ex: Dictionary) -> void:
	libs[4] = event_lib
	_set_extras(4, ex)


## Bank 4's clips (FighterMotion.PACK_IVY: a5/0003's IVY COMMON MOTION, motions_0003.glb) and their root extras as the sixth library.
func set_ivy(ivy_lib: AnimationLibrary, ex: Dictionary) -> void:
	libs[5] = ivy_lib
	_set_extras(5, ex)


## Entry `i` of the extras' arrays from the root extras `ex` of a motions glb; the tables a host replaced by shorter lists grow to it.
func _set_extras(i: int, ex: Dictionary) -> void:
	for pair in [[clip_yaw, "sc3_clip_yaw"], [clip_slots, "sc3_clip_slots"], [clip_parents, "sc3_clip_parents"], [clip_ik, "sc3_ik"]]:
		var a: Array = pair[0]
		while a.size() <= i:
			a.append({})
		a[i] = ex.get(pair[1], {})


## The weapon layer of fighter id `fid` (fighter +0x2324, FUN_001e0448's entry of a5/0000 chunk 9) from `weapon_layers`
## (joint name -> [parent slot byte, tx, ty, tz, qx, qy, qz, qw, tilt], sc3_gltf.weapon_layers_extras), the translations x the
## fighter size; none for an id without an entry (the bytes -2 / -3 then leave the weapon on its parent slot).
func use_layer(fid: int) -> void:
	if fid == layer_id and size == _layer_size:
		return
	layer_id = fid
	_layer_size = size
	weapon_layer.clear()
	var wl: Dictionary = weapon_layers.get(str(fid), {})
	for nm in wl:
		var b := skeleton.find_bone(String(nm))
		var v: Array = wl[nm]
		if b >= 0 and v.size() >= 9:
			weapon_layer[b] = [int(v[0]), Transform3D(Basis(Quaternion(v[4], v[5], v[6], v[7])),
					Vector3(v[1], v[2], v[3]) * size), int(v[8]) != 0]


## The bank of a player's clip id: its nibble (FUN_001b5b40's pack slot, FighterMotion's pack table): 0 .. 4; the mirrored slot
## 8 the opponent's own clips (BANK_OPP), 9 .. 12 the opponent's banks 1 .. 4 as its load copied them (sc3_player_load_task_update
## state 3 copies a fighter's slots 0 .. 4 into its opponent's 8 .. 12 once, when its model is in, FighterMotion._spawn): the common
## pack and IVY COMMON MOTION, never the select's or an a3 scene's pack that bank 2 / 3 holds later; BANK_NONE for the slots the
## game leaves empty.  The KH11 tables' clip ids use nibbles 0 .. 4 only [C: the 53 tables], the mirror adds 8.
static func bank_of(clip: int) -> int:
	var nib := (clip >> 12) & 0xf
	if nib == FighterMotion.BANK_MIRROR:
		return BANK_OPP
	if nib > FighterMotion.BANK_MIRROR:
		var b := nib - FighterMotion.BANK_MIRROR
		return BANK_COMMON if b < BANK_IVY else (BANK_IVY if b == BANK_IVY else BANK_NONE)
	return nib if nib < FighterMotion.BANK_MIRRORED else BANK_NONE


## The index in `libs` (and the extras' arrays) of a bank's clips, -1 for none.
func lib_index(bank: int) -> int:
	match bank:
		0:
			return 0
		BANK_OPP:
			return 2
		BANK_IVY:
			return 5
		BANK_NONE:
			return -1
	if bank == BANK_EVENT and libs[4] != null:
		return 4
	return 3 if bank == BANK_SELECT and libs[3] != null else 1


## The extras entry (clip name -> value) of a bank's clip in `arr` (clip_yaw, clip_slots, clip_parents), `default` without one.
func _clip_extra(arr: Array, bank: int, clip: int, default: Variant) -> Variant:
	var i := lib_index(bank)
	if i < 0 or i >= arr.size():
		return default
	var lib: AnimationLibrary = libs[i] if i < libs.size() else null
	return (arr[i] as Dictionary).get(clip_key(lib, clip), default)


func animation(bank: int, clip: int) -> Animation:
	var i := lib_index(bank)
	var lib: AnimationLibrary = libs[i] if i >= 0 and i < libs.size() else null
	var nm := clip_key(lib, clip)
	return lib.get_animation(nm) if lib and lib.has_animation(nm) else null


## The name of the clip whose data clip `clip` of a pack's library reads (B03 FUN_001c3318: the pack's offset, no size check):
## an empty slot, which the export leaves out (`sc3_gltf.motions_gltf`), reads the next stored clip, its header (parents, yaw,
## slots, IK targets) included (MotionVM.next_clip for the frame counts) [C code; the bouts name none: formats/animation.md 2.2].
## The answers are kept on the library (meta CLIP_KEYS); a slot with no stored clip after it keeps its own name.
const CLIP_KEYS := &"sc3_clip_keys"
const CLIP_INDEX_MAX := 0x7ff                 # a clip id's index bits (FUN_001b5b40)


static func clip_key(lib: AnimationLibrary, clip: int) -> StringName:
	var nm := StringName("clip_%03d" % clip)
	if lib == null or lib.has_animation(nm):
		return nm
	var keys: Dictionary = lib.get_meta(CLIP_KEYS, {})
	if keys.has(clip):
		return keys[clip]
	var out := nm
	for j in range(clip + 1, CLIP_INDEX_MAX + 1):
		var next := StringName("clip_%03d" % j)
		if lib.has_animation(next):
			out = next
			break
	keys[clip] = out
	lib.set_meta(CLIP_KEYS, keys)
	return out


func _map(a: Animation) -> Dictionary:
	if _tracks.has(a):
		return _tracks[a]
	var out := {}
	for i in a.get_track_count():
		var path := a.track_get_path(i)
		var key := -1
		if path.get_subname_count() > 0:
			key = skeleton.find_bone(path.get_subname(0))
			if key < 0:
				continue
		elif str(path).ends_with(LOCAL_SUFFIX):          # a weapon's local in its clip byte's frame (node '<bone>_local')
			var b := skeleton.find_bone(str(path).get_file().trim_suffix(LOCAL_SUFFIX))
			if b < 0:
				continue
			key = -2 - b
		elif not str(path).ends_with("root_motion"):
			continue
		if not out.has(key):
			out[key] = [-1, -1]
		if a.track_get_type(i) == Animation.TYPE_POSITION_3D:
			out[key][0] = i
		elif a.track_get_type(i) == Animation.TYPE_ROTATION_3D:
			out[key][1] = i
	_tracks[a] = out
	return out


## `lib`'s weapon locals ('<bone>_local' tracks) switched off for an AnimationPlayer: they are this pose's data (read through
## the Animation, which ignores the switch), the fighter scene has no node for them, and the mixer warned of each one.
static func mute_locals(lib: AnimationLibrary) -> void:
	for n in lib.get_animation_list():
		var a := lib.get_animation(n)
		for i in a.get_track_count():
			if str(a.track_get_path(i)).ends_with(LOCAL_SUFFIX):
				a.track_set_enabled(i, false)


## A glb loaded at run time (GLTFDocument) with the clips' keys as stored (BAKE_FPS, no track removal); null on failure.
static func load_glb(path: String) -> Node:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return null
	return doc.generate_scene(state, BAKE_FPS, false, KEEP_IMMUTABLE)


const ON_KEY := 1e-6                      # frames: a time this near a whole frame is that frame


## Rotation track `i` of clip `a` at `t` seconds.  The imported clips have a key a frame (one key alone for a value that never changes),
## at times that lie up to 1.4e-5 frames off the frame's own (float32 seconds in the glb): Godot's interpolation mixed that share of the
## next key in on every whole frame.  So the frame's number picks the key, and only a time between two frames blends (`_beside`).
static func rot_at(a: Animation, i: int, t: float) -> Quaternion:
	var f := t * FPS
	var k := roundi(f)
	if k >= 0 and absf(f - k) < ON_KEY and k < a.track_get_key_count(i) and absf(a.track_get_key_time(i, k) * FPS - k) < KEY_NEAR:
		return a.track_get_key_value(i, k)                    # most calls
	k = _beside(a, i, f)
	if k < 0:
		return a.rotation_track_interpolate(i, t)
	return (a.track_get_key_value(i, k) as Quaternion).slerp(a.track_get_key_value(i, k + 1), f - k)


## The same for a translation track.
static func pos_at(a: Animation, i: int, t: float) -> Vector3:
	var f := t * FPS
	var k := roundi(f)
	if k >= 0 and absf(f - k) < ON_KEY and k < a.track_get_key_count(i) and absf(a.track_get_key_time(i, k) * FPS - k) < KEY_NEAR:
		return a.track_get_key_value(i, k)                    # most calls
	k = _beside(a, i, f)
	if k < 0:
		return a.position_track_interpolate(i, t)
	return (a.track_get_key_value(i, k) as Vector3).lerp(a.track_get_key_value(i, k + 1), f - k)


## The key before frame `f` of track `i` where it and the next stand at their frames; -1: Godot's sample does (outside the keys the
## end one, exactly, and a track without a key a frame).
static func _beside(a: Animation, i: int, f: float) -> int:
	var k := int(f)
	if f <= 0.0 or k + 1 >= a.track_get_key_count(i) or absf(a.track_get_key_time(i, k + 1) * FPS - k - 1) >= KEY_NEAR:
		return -1
	return k


const KEY_NEAR := 1e-3                    # frames: the float32 key times' error is far below it


## A turn by `a` turns about y (FUN_00100438 on the axis (0, 1, 0)): the VU's sine and cosine of half of it.
static func turn_about_y(a: float) -> Quaternion:
	var sc := VuTrig.sincos(StageAnim.chop(a * 0.5))
	return Quaternion(0.0, sc.x, 0.0, sc.y)


## Pose the skeleton from the layers; returns false when no layer has a clip the libraries hold.
func apply(layers: Array) -> bool:
	var rot := {}
	var pos := {}
	walk_steps = 0
	_hand_targets.clear()
	local_rot.clear()
	local_pos.clear()
	_keep.clear()
	var parent_of := _table_parents() if not parent_table.is_empty() else _weapon_parents(layers)
	var height := 0.0
	var ground := Vector3.ZERO                       # the root slot's x / z (EVAL_ROOT_KEPT)
	var any := false
	for L in layers:
		var a := animation(L.bank, L.clip)
		if a == null:
			continue
		any = true
		var t := clampf(float(L.time) / FPS, 0.0, a.length)
		var tracks := _map(a)
		var first: bool = rot.is_empty()
		var have: int = _clip_extra(clip_slots, L.bank, L.clip, ALL_SLOTS)
		var base: float = _clip_extra(clip_yaw, L.bank, L.clip, 0.0)
		var qr := turn_about_y(EeMem.f(float(L.get("yaw", 0.0)) + base))   # the body's turn, to the root's children
		var body := _layer_weapons(L, a, t, tracks, qr, parent_of, first)
		if ik_walk:
			_mix_hand_targets(L, _ik_targets(L, a), have, first)
		for b in body:                                   # on the table's root slot: placed by its source in the body's frame,
			var bw := _local_weight(L, b, first)         # whether the clip keys the bone or only its local (a joint its
			if bw <= 0.0:                                # pack's model lacks)
				continue
			var bt: Transform3D = body[b]
			var bq := bt.basis.get_rotation_quaternion()
			rot[b] = bq if first or not rot.has(b) else (rot[b] as Quaternion).slerp(bq, bw)
			pos[b] = bt.origin if first or not pos.has(b) else (pos[b] as Vector3).lerp(bt.origin, bw)
		for b in tracks:
			var tr: Array = tracks[b]
			var w := 1.0
			if b <= -2 or body.has(b):                   # a weapon's local on its parent (_layer_weapons), or placed above
				continue
			if not first:
				var s: int = 1 if b == -1 else (slot_of[b] if b < slot_of.size() else -1)
				if s < 1 or not (int(L.mask) >> (s - 1)) & 1:
					continue
				if s <= 22 and not (have >> s) & 1:    # an extra layer blends only the slots its clip stores
					continue
				w = (L.weights as PackedFloat32Array)[s - 1]
				if w <= 0.0:
					continue
			if b == -1:
				if tr[0] >= 0:
					var rs := pos_at(a, tr[0], t)
					var y := _root_height(L, a, rs.y, base)
					height = y if first else StageAnim.chop_add(StageAnim.chop_add(height, -StageAnim.chop(height * w)), StageAnim.chop(y * w))
					var g := _root_ground(L, rs, base)
					ground = g if first else ground.lerp(g, w)
				continue
			var held: bool = b in root_weapons        # a weapon in the hands turns with the body about the root
			if tr[1] >= 0:
				var q := rot_at(a, tr[1], t)
				if held or b in root_children:
					q = qr * q
				rot[b] = q if first or not rot.has(b) else (rot[b] as Quaternion).slerp(q, w)
			if tr[0] >= 0:
				var p := pos_at(a, tr[0], t)
				if held:
					p = qr * p
				pos[b] = p if first or not pos.has(b) else (pos[b] as Vector3).lerp(p, w)
	if not any:
		return false
	for b in rot:
		skeleton.set_bone_pose_rotation(b, rot[b])
	for b in skeleton.get_bone_count():              # the pose starts from the bone table each frame (FUN_001c5f00): a bone
		skeleton.set_bone_pose_position(b, pos[b] if pos.has(b) else skeleton.get_bone_rest(b).origin)   # without a
	# translation key stands at its rest offset, not where last frame's smoothing / world step left it
	if root_node:
		root_node.position = Vector3(0, height, 0) + (Vector3.ZERO if eval_flags & EVAL_ROOT_GROUND else ground)
		root_node.basis = root_basis if root_basis is Basis else Basis.IDENTITY
	_hold_weapons(parent_of)
	return true


## The weapons on their parents (formats/animation.md 2.2, 2.3): a weapon slot is its parent slot's final matrix x the layers'
## local, so it follows what the look and the hand IK do to that bone after the layers [C capture: Kilik 0627 clip 0x5c, buki_1
## = the final te_r x the clip local within 0.1 mm while the hand IK moves the hand].  The parent is the pose step's table
## (`parent_table`, WeaponTable: fighter +0x1d64 by the style), not the clip's: the evaluator (FUN_001c5f00) re-expresses each
## layer's weapon into that slot's frame through the layer's own pose (FUN_001c5d58's chain of the layer's samples) and blends
## those locals by the weapon slot's weight (`_layer_weapons`) [C capture: motion_world3..6.json, nt_ring_vm2.json].  A walk
## through a weapon joint takes the layer's own sample of that joint on the bone its clip's byte names (`_joint_pose`), the
## table slot's own first step its table parent (`_table_frame`) [C code: FUN_001c5d58 / FUN_001c5ed8].  A table
## slot of the root (1) leaves the weapon where the layers put it in the body's frame.  Without a table (no fighter: the unit
## rigs) the clips' parents from the motions glb's extras.sc3_clip_parents (clip name -> {weapon bone: engine bone, a body bone
## 0..20 or a weapon joint 21..29}) stand in, the last layer that blends the weapon's slot naming it.  `_hold_weapons` keeps each
## weapon relative to its parent after the layers, `place_weapons` puts it back on the parent's final pose, a weapon joint's
## parent first (the chains: Night Terror's wing links, Ivy's whip, Maxi's nunchaku; formats/animation.md 2.4).
## A clip byte -1 (extras.sc3_clip_parents KEEP) at full weight on the last layer keeps the weapon's world matrix of the last
## frame that placed it (pose object +0x580, before the pose blend) [C capture: 3130 frames of motion_world3/5/6.json, median
## 0, p90 0.8 mm from last frame's matrix].  Bytes -2 / -3 (LAYER / LAYER_TILT) take the parent slot and the local of the
## playing fighter's own weapon layer (`weapon_layer`, pose layer 5, formats/animation.md 2.4), whichever pack the clip is in
## (the common pack's clips, the opponent's in a throw), the grip tilt on a hand parent in a clip with flag 0x1000.  Between
## the hands (layer slot 9 <-> table slot 0xd) the chains take the shoulders of the standard skeleton x the fighter size
## (`SHOULDERS`, FUN_001c5d58's last argument) instead of the fighter's own.  With the IK flag (`ik_walk`: fighter +0x1d60 = 1,
## the pose step's OR of the players' play flag 0x80: a motion record's clip flag 0x80, e.g. Seong Mi-na's stances and the
## victory poses 0x13ca .. 0x13d1, or resource ids 0x40 .. 0x54) a walk that passes a shoulder takes the layer's IK target there
## instead (`_ik_origin`) [C capture: motion_joints2.json].  A clip's placement byte 0 puts the weapon in the placement's frame
## (`_placement_local`) [C code].  A weapon layer's slot 0 (fighter id 0x1b's joints 4 .. 8) would too (the layer is sampled
## after the root's turn is handed on), but no arcade fighter wears that layer, and the port reads it as the root's.
const KEEP := -1                          # extras.sc3_clip_parents: the clip's weapon byte -1
const LAYER := -2                         # bytes -2 / -3: the weapon layer's parent and local
const LAYER_TILT := -3                    # the same in a clip with flag 0x1000 (the grip tilt)
const KEEP_WEIGHT := 0.999999             # the layer's slot weight above which a byte -1 keeps
const GRIP_TILT := {9: Quaternion(0.0, 0.0, 0.2079116851091385, 0.978147566318512),     # te_r: +24 degrees about z
		0xd: Quaternion(0.0, 0.0, -0.2079116851091385, 0.978147566318512)}            # te_l: -24 (0x3e54e6cd, 0x3f7a67e1)
const HANDS := [9, 0xd]                   # te_r / te_l: a chain between them takes SHOULDERS
const SHOULDERS := {7: Vector3(0.13999999, 0.0, 0.0), 0xb: Vector3(0.13999999, 0.0, 0.0)}  # kata_r / kata_l of the table B03 0x4c2b00
const IK_SHOULDERS := {7: [6, 0], 0xb: [10, 1]}   # kata_r / kata_l -> [their sakotsu's slot, the IK target (HandIK.target k)]
const F_IK := 0x1d60                      # fighter +0x1d60 = pose object +0xbe0: the IK flag (MotionVM.pose_step)
var ik_walk := false                      # this frame's IK flag (+0x1d60 == 1), set by the host with `parent_table`
var clip_ik: Array = [{}, {}, {}, {}, {}, {}]   # [own, common, opponent, select, scene, Ivy's common] extras.sc3_ik
var _ik := {}                             # shoulder slot -> the layer's IK target (unscaled) while its weapons are posed
var _hand_targets: Array[Vector3] = []    # the layers' blended targets of te_r / te_l (DAT_00426460 / 0x426470), not x the size;
                                          # empty without the flag (`hand_ik`)
const HAND_CHAINS := [[9, 8, 7], [13, 12, 11]]   # chains 0 / 1 of the pose object: hand, elbow, shoulder
const ROOT_SLOT := 1
const ROOT_SOURCE := -1                   # a weapon's local in the root slot's frame (the body's turn about the skeleton's origin)
const IN_PARENT := -2                     # a weapon's local already in its parent slot's frame (a byte left negative)
const ROOT_BYTE := -4                     # extras.sc3_clip_parents: byte 1, the clip's local in the root slot's frame
const NO_BYTE := -99                      # a weapon the clip's extras omit (its byte is the placement)
var weapon_layers := {}                   # the common motions glb's extras.sc3_weapon_layers: fighter id (str) -> its layer
var weapon_layer := {}                    # weapon bone -> [parent slot byte, local Transform3D (x the size), the tilt allowed]
var layer_id := -1                        # the fighter id `weapon_layer` is of (use_layer)
var _layer_size := 0.0                    # the size `weapon_layer` is scaled by
const F_SIZE := 0x1540                    # fighter +0x1540 = pose object (+0x1180) +0x3c0: the size
var size := 1.0                           # the fighter size +0x3c0: x of mune2's translation / 0.13 (HandIK.SIZE_REF); it
                                          # scales the weapons' locals ('<bone>_local' tracks, the weapon layer) and SHOULDERS
var clip_parents: Array = [{}, {}, {}, {}, {}, {}]  # [own, common, opponent, select, scene, Ivy's common] extras.sc3_clip_parents
var parent_table := PackedInt32Array()    # the pose step's parent slot of each weapon slot (WeaponTable.step), empty: the clips'
var _held := {}                           # weapon bone -> [parent bone, its transform relative to the parent's global pose]
var local_rot := {}                       # weapon bone -> the layers' blended local rotation / translation in its parent's
var local_pos := {}                       # frame (unscaled)
var _keep := {}                           # weapon bone -> this frame keeps its world matrix (byte -1)
var _kept := {}                           # weapon bone -> its world matrix of the last frame that did not keep it
var _joints := {}                         # weapon bone -> [its byte's bone or -1, its sample] while a layer's weapons are posed
                                          # (`_layer_joints`)
var walk_steps := 0                       # the most weapon joints one walk passed in the last `apply` (`_joint_pose`; the
var _walk_depth := 0                      # capture check counts the frames of long walks with it)


## Weapon bone -> its parent bone this frame by the table (-1: the root, the body's frame; a slot without a bone of this
## skeleton falls back to the root too).
func _table_parents() -> Dictionary:
	var parent_of := {}
	for k in mini(parent_table.size(), WEAPON_BONES):
		var wb := _slot_bone(23 + k)
		if wb >= 0:
			var s := parent_table[k]
			parent_of[wb] = _slot_bone(s) if s >= 2 else -1
	return parent_of


## Weapon bone -> its parent bone this frame by the clips: the last layer whose clip names one and blends the weapon's slot.
func _weapon_parents(layers: Array) -> Dictionary:
	var parent_of := {}
	for i in layers.size():
		var L: Dictionary = layers[i]
		var par: Dictionary = _clip_extra(clip_parents, L.bank, L.clip, {})
		for nm in par:
			var b := skeleton.find_bone(String(nm))
			var v := int(par[nm])
			if b < 0 or v == KEEP or v == ROOT_BYTE:
				continue
			if v == LAYER or v == LAYER_TILT:            # the fighter's weapon layer names it (a body bone or a joint)
				var e: Array = weapon_layer.get(b, [])
				if e.is_empty() or int(e[0]) < 2:
					continue
				v = int(e[0]) - 2
			var s := slot_of[b]
			if i > 0:                                   # an extra layer names the parent only where it blends the slot
				if s < 1 or not (int(L.mask) >> (s - 1)) & 1 or (L.weights as PackedFloat32Array)[s - 1] <= 0.0:
					continue
			parent_of[b] = _slot_bone(v + 2)
	return parent_of


## Layer `L`'s weapons, slot by slot (FUN_001c5ed8 per layer, weapon slots 23 .. 31 in order): each weapon's local
## (`_weapon_source`) read in its table parent's frame of this layer's pose where the two slots differ (FUN_001c5d58's walks up
## the layer's samples: `_table_frame` against `_source_frame`) and blended into `local_rot` / `local_pos` by the slot's weight;
## a weapon the table hangs on the root comes back in the skeleton's frame (weapon bone -> its pose), which `apply` blends in
## place of its body-relative track (baked on the exporting pack's model: its skeleton, its size, its layer).  A weapon of
## placement byte 0 stands in the placement's frame (`_placement_local`), read in its parent's.  The evaluator writes each re-expressed local
## back into the weapon's sample, whatever the slot's weight, and the slots after it walk through that (`_joints`).  Also this
## layer's keep flags (byte -1, FUN_001c5f00's +0x3351 bytes: every layer with a mask writes them, the last one counts).
func _layer_weapons(L: Dictionary, a: Animation, t: float, tracks: Dictionary, qr: Quaternion, parent_of: Dictionary,
		first: bool) -> Dictionary:
	var par: Dictionary = _clip_extra(clip_parents, L.bank, L.clip, {})
	if int(L.mask) != 0:
		for wb in parent_of:
			var s := slot_of[wb]
			_keep[wb] = int(par.get(skeleton.get_bone_name(wb), 0)) == KEEP and (int(L.layer) == 0
					or (L.weights as PackedFloat32Array)[s - 1] > KEEP_WEIGHT)
	_ik = _ik_targets(L, a) if ik_walk else {}
	var srcs := _layer_joints(a, t, tracks, qr, par)
	var body := {}
	var fk := {}
	var fk_hands := {}
	for k in WEAPON_BONES:
		var wb := _slot_bone(23 + k)
		if wb < 0:
			continue
		var src: Array = srcs.get(wb, [])
		var pb: int = parent_of.get(wb, -1)
		if pb < 0:                                       # on the root: the weapon in the body's frame at its source's local
			if wb in root_weapons and not src.is_empty():
				body[wb] = _source_frame(a, t, tracks, src, qr, fk, false) * (src[2] as Transform3D)
				if int(src[0]) >= 0:                     # out of a bone's frame into the root slot's
					_resample(wb, body[wb])
			elif wb in root_weapons:
				var w0 = _placement_local(L, a, t, tracks, wb, qr)
				if w0 != null:
					body[wb] = w0
			continue
		var lw := _local_weight(L, wb, first)
		if not src.is_empty():
			var local: Transform3D = src[2]
			if src[0] != pb and src[0] != IN_PARENT:     # FUN_001c5ed8 case C: up the source's chain, down the parent's
				var hands: bool = int(src[1]) in HANDS and slot_of[pb] in HANDS
				var cache := fk_hands if hands else fk
				local = _table_frame(a, t, tracks, pb, qr, parent_of, cache, hands).affine_inverse() \
						* _source_frame(a, t, tracks, src, qr, cache, hands) * local
				_resample(wb, local)
			if lw > 0.0:
				_mix_local(wb, local.basis.get_rotation_quaternion(), local.origin, lw, first)
			continue
		var w0 = _placement_local(L, a, t, tracks, wb, qr) if lw > 0.0 else null
		if w0 == null:
			continue
		var pl := _table_frame(a, t, tracks, pb, qr, parent_of, fk, false).affine_inverse() * (w0 as Transform3D)
		_mix_local(wb, pl.basis.get_rotation_quaternion(), pl.origin, lw, first)
	_joints.clear()
	_ik.clear()
	return body


## Layer `L`'s IK targets as the walks read them (DAT_00426460 / 0x426470): its clip `a`'s own sample at the layer's time, the
## raw one (the layers blend them only after their weapons), shoulder slot -> target in sakotsu's frame, not x the size; none
## for a clip without targets (every shipped clip has them, extras.sc3_ik).
func _ik_targets(L: Dictionary, a: Animation) -> Dictionary:
	var tg: Dictionary = _clip_extra(clip_ik, L.bank, L.clip, {})
	if tg.is_empty():
		return {}
	var frames := clampf(float(L.time), 0.0, a.length * FPS)
	var out := {}
	for s in IK_SHOULDERS:
		out[s] = HandIK.target(tg, IK_SHOULDERS[s][1], frames)
	return out


## Layer `L`'s IK targets blended in (FUN_001c5f00's loop over the slots): the first layer's as they are, a later one's lerped
## by the weight of the hand's slot 9 / 0xd where the layer blends that slot and its clip stores it (`have`).
func _mix_hand_targets(L: Dictionary, targets: Dictionary, have: int, first: bool) -> void:
	if targets.is_empty():
		return
	if first or _hand_targets.is_empty():
		_hand_targets.assign([targets[7], targets[0xb]])
		return
	for k in HANDS.size():
		var s: int = HANDS[k]
		if (int(L.mask) >> (s - 1)) & 1 and (have >> s) & 1:
			_hand_targets[k] = _hand_targets[k].lerp(targets[IK_SHOULDERS.keys()[k]], (L.weights as PackedFloat32Array)[s - 1])


## The hand IK (FUN_001c5f00's end, FUN_001c5900 on chains 0 / 1) while the IK flag is on (`ik_walk`, pose object +0xbe0 == 1;
## any weapon): the layers' blended targets x the size in the frames of sakotsu_r / sakotsu_l as the look left them, weight 1.
func hand_ik() -> void:
	if not ik_walk or _hand_targets.is_empty():
		return
	for k in HAND_CHAINS.size():
		var sb := _slot_bone(int(IK_SHOULDERS[HAND_CHAINS[k][2]][0]))
		if sb >= 0:
			_solve_chain(k, HAND_CHAINS[k], bone_pose_global(sb) * (_hand_targets[k] * size), false)


## The lengths +4 / +8 of the pose object's chains 0 .. 3 (HAND_CHAINS, LOOK_LEGS) from the model's bind translations (HandIK.length):
## [end, mid] x 4; a bone the model lacks 0.  Bout._model_words hands them to the leg pass (LegIK.set_lengths).
var chain_lengths: PackedFloat32Array:
	get:
		if chain_lengths.is_empty():
			for ids: Array in HAND_CHAINS + LOOK_LEGS:
				for k in 2:
					var b := _slot_bone(ids[k])
					chain_lengths.append(HandIK.length(skeleton.get_bone_rest(b).origin) if b >= 0 else 0.0)
		return chain_lengths


## FUN_001c5900 with weight 1 on the pose object's chain `ch`, the matrix-array slots `ids` = [end, mid, root]: the end goes to
## `target` (the skeleton's frame).
func _solve_chain(ch: int, ids: Array, target: Vector3, flip: bool) -> void:
	var end := _slot_bone(ids[0])
	var mid := _slot_bone(ids[1])
	var top := _slot_bone(ids[2])
	if end < 0 or mid < 0 or top < 0:
		return
	var out: Array = HandIK.solve(bone_pose_global(top), bone_pose_global(mid), bone_pose_global(end), target, 1.0,
			chain_lengths[2 * ch], chain_lengths[2 * ch + 1], flip)
	var parent := bone_pose_global(skeleton.get_bone_parent(top))
	var bones := [top, mid, end]
	for i in 3:
		var local := parent.affine_inverse() * (out[i] as Transform3D)
		skeleton.set_bone_pose_position(bones[i], local.origin)
		skeleton.set_bone_pose_rotation(bones[i], local.basis.get_rotation_quaternion())
		parent = out[i]


## A walk's result `x` from bone `b` up (FUN_001c5d58 on the identity, `+0xbe0 == 1`): a walk that passes a shoulder (kata_r /
## kata_l, slots 7 / 0xb) sets its translation there to the layer's IK target x the size, in the frame of that shoulder's
## sakotsu, and the rest of the walk carries it up, so the result stands at sakotsu's frame x the target with the chain's own
## rotation; whatever the walk composed below the shoulder (the arm, a joint's sample) moves it no more.  The table walk of case
## C composes its slot before the walk and checks only above it; the tables name no shoulder, so `b` is checked too.
func _ik_origin(x: Transform3D, b: int, a: Animation, t: float, tracks: Dictionary, qr: Quaternion, cache: Dictionary,
		hands: bool) -> Transform3D:
	if _ik.is_empty():
		return x
	var s := _ik_shoulder(b)
	var sb := _slot_bone(int(IK_SHOULDERS[s][0])) if s >= 0 else -1
	if sb < 0:
		return x
	return Transform3D(x.basis, _rigid(_layer_pose(a, t, tracks, sb, qr, cache, hands)) * ((_ik[s] as Vector3) * size))


## Weapon bone `wb` of placement byte 0 (no extras.sc3_clip_parents entry) in the root slot's frame of layer `L` (B03
## FUN_001c5ed8 0x1c6284: before the re-expressions the clip's local in the placement's frame, slot 0, is turned by the inverse
## of the root's turn, `uStack_170` = conj(slot 1's rotation); then the root slot loses its turn and keeps its translation x the
## layer's axes x the hip scale, so the placement lies at minus that, which the walk to slot 0 composes: in the root slot's
## frame the weapon stands at conj(the root's turn) x the local less that whole translation).  The root slot's x / z do not
## stay: the game's final slot 1 has only the height (the captures), as the port's root node, so in the placement's frame the
## weapon stands at conj(the root's turn) x the local less the root's x / z x axes x hip [C capture: motion_byte0_1.json, Rock's
## clip 126 and Astaroth's 170 equal to 1e-5; until 2026-12-07 the port took off only the height].  The clip's local comes back
## from the exporter's body-relative track under the clip's root sample (sc3_gltf: inv(root) x the local x the pack model's
## size, the root node's tracks).  Null without the weapon's tracks.
func _placement_local(L: Dictionary, a: Animation, t: float, tracks: Dictionary, wb: int, qr: Quaternion) -> Variant:
	var tw: Array = tracks.get(wb, [-1, -1])
	if tw[0] < 0 or tw[1] < 0:
		return null
	var rt: Array = tracks.get(-1, [-1, -1])
	var root_t := pos_at(a, rt[0], t) if rt[0] >= 0 else Vector3.ZERO
	var root_q := rot_at(a, rt[1], t) if rt[1] >= 0 else Quaternion.IDENTITY
	var local := Transform3D(Basis(root_q), root_t) \
			* Transform3D(Basis(rot_at(a, tw[1], t)), pos_at(a, tw[0], t))
	var iq := qr.inverse()
	return Transform3D(Basis(iq * local.basis.get_rotation_quaternion()), iq * local.origin - _root_offset(L, root_t))


## The root slot's translation from layer `L`'s root sample `t` (FUN_001c5f00: x the layer's axes x the hip scale), each axis as
## `_root_height` computes the height.
func _root_offset(L: Dictionary, t: Vector3) -> Vector3:
	var axes := L.get("axes", Vector3.ONE) as Vector3
	return Vector3(t.x * float(axes.x) * _ground_scale(), _axis_height(L, t.y), t.z * float(axes.z) * _ground_scale())


## The root slot's ground translation from layer `L`'s root sample `s` (y 0): turned by the clip's base turn `base` plus the
## layer's +0x98 (FUN_001c39c8, as MotionVM.layer_root), x the layer's axes x the hip scale (FUN_001c5f00); the part of the slot
## an evaluation without EVAL_ROOT_GROUND keeps.
func _root_ground(L: Dictionary, s: Vector3, base: float) -> Vector3:
	var yaw := (base + float(L.get("turn", 0.0))) * TAU
	var axes := L.get("axes", Vector3.ONE) as Vector3
	return Vector3((s.x * cos(yaw) + s.z * sin(yaw)) * axes.x * _ground_scale(), 0.0,
			(-s.x * sin(yaw) + s.z * cos(yaw)) * axes.z * _ground_scale())


## The hip scale the evaluator's flags leave on the root slot's x / z ...
func _ground_scale() -> float:
	return 1.0 if eval_flags & (EVAL_ROOT_UNSCALED | EVAL_ROOT_HEIGHT) else hip_scale


## ... and on its height.
func _height_scale() -> float:
	return 1.0 if eval_flags & EVAL_ROOT_UNSCALED else hip_scale


## The root node's height from layer `L`'s clip `a`, the part of the root slot's translation the root node takes: the stored shorts in
## the VU's arithmetic (RootKeys.pos_at under the clip's base turn `base` + the layer's +0x98), or its sample `y` for a clip without them.
func _root_height(L: Dictionary, a: Animation, y: float, base: float) -> float:
	var keys := RootKeys.of(a, _clip_extra(clip_ik, L.bank, L.clip, {}))
	return _axis_height(L, y if keys == null else keys.pos_at(L.time, EeMem.f(base + float(L.get("turn", 0.0)))).y)


## A root sample's height `y` x the layer's axis scale (FUN_00102f90) x the hip scale (FUN_00102ed0), on the VU.
func _axis_height(L: Dictionary, y: float) -> float:
	return StageAnim.chop(StageAnim.chop(EeMem.f(y) * EeMem.f((L.get("axes", Vector3.ONE) as Vector3).y)) * EeMem.f(_height_scale()))


## The shoulder slot (7 / 0xb) a walk from bone `b` up passes, through the weapon joints by their bytes (`_joints`) and the body
## by its bones; -1 for none.
func _ik_shoulder(b: int) -> int:
	var n := 0
	while b >= 0 and n < skeleton.get_bone_count():   # a cycle in the bytes ends (none: test_weapon_table.gd)
		n += 1
		var s := slot_of[b]
		if IK_SHOULDERS.has(s) and _slot_bone(s) == b:
			return s
		b = int(_joints[b][0]) if _joints.has(b) else skeleton.get_bone_parent(b)
	return -1


## The weapon slots' samples of one layer as FUN_001c5d58's walks read them (`_joint_pose`): weapon bone -> [the bone its byte
## names, else -1 (the root slot's frame, or a byte left negative: the walk ends there), its local in that frame (on the root
## turned by the body's turn, as the evaluator turns a byte-1 local), the translation not x the size: the evaluator scales only
## the slot it re-expresses].  Returns each weapon's `_weapon_source`; a weapon without a byte (the placement) has no sample
## here, and a walk through it takes its body-relative track (`_layer_pose`; the game's walk would stop there, at byte 0, but no
## shipped clip walks through one: fighter 0x22's buki_3 hangs on its byte-0 buki_2 by its table's own byte).
func _layer_joints(a: Animation, t: float, tracks: Dictionary, qr: Quaternion, par: Dictionary) -> Dictionary:
	var srcs := {}
	_joints.clear()
	for k in WEAPON_BONES:
		var wb := _slot_bone(23 + k)
		var src := _weapon_source(a, t, tracks, wb, par) if wb >= 0 else []
		if src.is_empty():
			continue
		srcs[wb] = src
		var up: int = src[0]
		var local := _unsized(src[2])
		_joints[wb] = [up, local] if up >= 0 else [-1, _source_frame(a, t, tracks, src, qr, {}, false) * local]
	return srcs


## A re-expressed weapon's local written back into its sample (FUN_001c5ed8 rewrites the record in place and divides its
## translation by the size again), for the walks of the slots after it.
func _resample(wb: int, local: Transform3D) -> void:
	(_joints[wb] as Array)[1] = _unsized(local)


## A weapon local without the fighter size on its translation (a sample as the evaluator holds it).
func _unsized(x: Transform3D) -> Transform3D:
	return Transform3D(x.basis, x.origin / size)


## The frame of table slot `pb` in this layer's pose (FUN_001c5ed8 case C's second walk): a body bone's chain; for a weapon
## joint its sample on its own table parent (the walk's first step reads the slot parent table +0x3c8, which holds the weapon
## table for slots 23 .. 31; past it the joints go up the clip's bytes, `_joint_pose`); with the IK flag `_ik_origin`'s.
func _table_frame(a: Animation, t: float, tracks: Dictionary, pb: int, qr: Quaternion, parent_of: Dictionary,
		cache: Dictionary, hands: bool) -> Transform3D:
	if not _joints.has(pb):
		return _ik_origin(_rigid(_layer_pose(a, t, tracks, pb, qr, cache, hands)), pb, a, t, tracks, qr, cache, hands)
	var up: int = parent_of.get(pb, -1)
	var base := _rigid(_layer_pose(a, t, tracks, up, qr, cache, hands)) if up >= 0 else Transform3D.IDENTITY
	return _ik_origin(base * (_joints[pb][1] as Transform3D), up, a, t, tracks, qr, cache, hands)


## Where layer clip `a` puts weapon bone `wb` by its byte in `par` (extras.sc3_clip_parents): [the source bone (IN_PARENT:
## already in the parent slot's frame, ROOT_SOURCE: the root slot), its slot, the local Transform3D in its frame]: the clip's
## own local on the root slot, a body bone or another joint ('<bone>_local' tracks, x the size [C capture: Tira's buki_1 on
## the root under common clip 851 = the stored local x her 0.9408]); for the bytes -2 / -3 the fighter's weapon layer (FUN_001c5f00: the layer
## clip's parent byte and slots 25 + 2k / 26 + 2k at frame 0; in a clip with flag 0x1000 a layer allowing it turns a hand's
## local by GRIP_TILT, `q := tilt q`); a byte that stays negative (-1, or the layer's own -3 / no layer) keeps the sample's
## identity and is not re-expressed: the weapon stands on its parent slot [C capture: style 0x15's buki_2 under common clip
## 999 equals koshi's matrix].  [] for a byte the extras omit (the placement: `_placement_local`).
func _weapon_source(a: Animation, t: float, tracks: Dictionary, wb: int, par: Dictionary) -> Array:
	var v := int(par.get(skeleton.get_bone_name(wb), NO_BYTE))
	if v == LAYER or v == LAYER_TILT:
		var e: Array = weapon_layer.get(wb, [])
		if e.is_empty():
			return [IN_PARENT, -1, Transform3D.IDENTITY]
		var s: int = e[0]
		var local: Transform3D = e[1]
		if v == LAYER_TILT and e[2] and GRIP_TILT.has(s):
			local = Transform3D(Basis(GRIP_TILT[s] * local.basis.get_rotation_quaternion()), local.origin)
		var sb := _slot_bone(s) if s >= 2 else ROOT_SOURCE
		if s >= 2 and sb < 0:
			return [IN_PARENT, -1, Transform3D.IDENTITY]
		return [sb, s, local]
	if v == KEEP:
		return [IN_PARENT, -1, Transform3D.IDENTITY]
	if v < 0 and v != ROOT_BYTE:
		return []
	var lt: Array = tracks.get(-2 - wb, [-1, -1])
	var b := ROOT_SOURCE if v == ROOT_BYTE else _slot_bone(v + 2)
	if (b < 0 and v != ROOT_BYTE) or lt[0] < 0 or lt[1] < 0:
		return []
	return [b, ROOT_SLOT if v == ROOT_BYTE else v + 2,
			Transform3D(Basis(rot_at(a, lt[1], t)), pos_at(a, lt[0], t) * size)]


## The frame of a `_weapon_source` in the skeleton's: the source bone's in this layer's pose, the root slot's (and, for a weapon
## the table hangs on the root, IN_PARENT's) the body's turn; with the IK flag `_ik_origin`'s.
func _source_frame(a: Animation, t: float, tracks: Dictionary, src: Array, qr: Quaternion, cache: Dictionary,
		hands: bool) -> Transform3D:
	if int(src[0]) == ROOT_SOURCE or int(src[0]) == IN_PARENT:
		return Transform3D(Basis(qr), Vector3.ZERO)
	return _ik_origin(_rigid(_layer_pose(a, t, tracks, src[0], qr, cache, hands)), src[0], a, t, tracks, qr, cache, hands)


## A transform without its basis' scale (the evaluator's records: rotation and translation; the weapon locals are unscaled).
static func _rigid(x: Transform3D) -> Transform3D:
	return Transform3D(Basis(x.basis.get_rotation_quaternion()), x.origin)


## Bone `b` in the skeleton's frame as one layer's clip `a` poses it at `t` (FUN_001c5d58: the chain of that layer's own samples):
## its rotations and translations (the rest's where the clip has none), the body's turn `qr` on the root's children and the
## top-level weapons as `apply` sets them.  `hands` (a chain between te_r and te_l): the shoulders kata_r / kata_l stand at the
## standard skeleton's SHOULDERS x the size, not at their own translation (FUN_001c5d58's last argument: `t += size C - V`).
## A weapon joint with a sample in this layer (`_joints`) is that sample on its byte's bone (`_joint_pose`); one without (the
## placement byte) its body-relative track.  `cache` holds the bones done for this layer (one per `hands`).
func _layer_pose(a: Animation, t: float, tracks: Dictionary, b: int, qr: Quaternion, cache: Dictionary,
		hands := false) -> Transform3D:
	if cache.has(b):
		return cache[b]
	if _joints.has(b):
		return _joint_pose(a, t, tracks, b, qr, cache, hands)
	var tr: Array = tracks.get(b, [-1, -1])
	var rest := skeleton.get_bone_rest(b)
	var q := rot_at(a, tr[1], t) if tr[1] >= 0 else rest.basis.get_rotation_quaternion()
	var p := pos_at(a, tr[0], t) if tr[0] >= 0 else rest.origin
	if hands and SHOULDERS.has(slot_of[b]) and _slot_bone(slot_of[b]) == b:
		p += size * (SHOULDERS[slot_of[b]] as Vector3) - rest.origin
	var top := b in root_weapons
	if top or b in root_children:
		q = qr * q
	if top:
		p = qr * p
	var out := Transform3D(Basis(q).scaled_local(skeleton.get_bone_pose_scale(b)), p)
	var parent := skeleton.get_bone_parent(b)
	if parent >= 0:
		out = _layer_pose(a, t, tracks, parent, qr, cache, hands) * out
	cache[b] = out
	return out


## Weapon joint `b` in the skeleton's frame as a walk up one layer's samples passes it (FUN_001c5d58: a slot from 23 on goes up
## the clip's byte, not the table): its sample (`_joints`) on the bone that byte names, in this layer's pose; on the root slot or
## a byte left negative the walk ends (no shipped clip reaches a negative byte: test_weapon_table.gd `_data_walks`).  Not
## cached: a sample changes as the layer's weapons are re-expressed.
func _joint_pose(a: Animation, t: float, tracks: Dictionary, b: int, qr: Quaternion, cache: Dictionary,
		hands: bool) -> Transform3D:
	var j: Array = _joints[b]
	_walk_depth += 1
	walk_steps = maxi(walk_steps, _walk_depth)
	if int(j[0]) < 0:
		_walk_depth -= 1
		return j[1]
	cache[b] = Transform3D.IDENTITY                  # a cycle in the bytes ends here
	var up := _rigid(_layer_pose(a, t, tracks, j[0], qr, cache, hands))
	cache.erase(b)
	_walk_depth -= 1
	return up * (j[1] as Transform3D)


## The weight layer `L` blends weapon bone `wb`'s local with: 1 on the first layer, else its slot's weight (0: left alone).
func _local_weight(L: Dictionary, wb: int, first: bool) -> float:
	if first:
		return 1.0
	var ws := slot_of[wb]
	if ws < 1 or not (int(L.mask) >> (ws - 1)) & 1:
		return 0.0
	return maxf((L.weights as PackedFloat32Array)[ws - 1], 0.0)


## Blend a layer's local of weapon bone `wb` in (rotation slerp, translation lerp by `w`; the first layer's taken as it is).
func _mix_local(wb: int, lq: Variant, lp: Variant, w: float, first: bool) -> void:
	if lq != null:
		local_rot[wb] = lq if first or not local_rot.has(wb) else (local_rot[wb] as Quaternion).slerp(lq, w)
	if lp != null:
		local_pos[wb] = lp if first or not local_pos.has(wb) else (local_pos[wb] as Vector3).lerp(lp, w)


func _hold_weapons(parent_of: Dictionary) -> void:
	_held.clear()
	if parent_of.is_empty():
		return
	skeleton.force_update_all_bone_transforms()
	for b in parent_of:
		var p: int = parent_of[b]
		if p < 0:
			continue
		var pg := skeleton.get_bone_global_pose(p)
		var rel := pg.affine_inverse() * skeleton.get_bone_global_pose(b)
		if local_rot.has(b) and local_pos.has(b):    # the layers' blended local (keeps the weapon's scale of `rel`; the offset in
			rel = Transform3D(Basis(local_rot[b]).scaled_local(rel.basis.get_scale()), (local_pos[b] as Vector3) / pg.basis.get_scale())
		_held[b] = [p, rel]                          # the parent's frame, whose weapon scale a joint carries)


## The pose's end after the look and the hand IK: the weapons on their parents' final matrices.  The pose blend comes later, at
## the leg pass's end in the world step (PoseBlend), and moves every slot, each weapon on its own, toward last frame's matrix
## [C capture, formats/animation.md 2.3: under the blend a weapon slot is (its parent's unblended matrix x the local) blended
## toward its own last matrix, not its parent's blended matrix x the local].
func finish() -> void:
	place_weapons()


## Byte -1 (FUN_001c5f00's end, before the pose blend): a weapon kept this frame takes back the world matrix saved by the last
## frame that did not keep it, before the held weapons go on their parents, so a joint chained to a kept one hangs on the kept
## matrix (the world build goes in slot order over the final matrices); the others save theirs after.
func place_weapons() -> void:
	skeleton.force_update_all_bone_transforms()
	var sk := skeleton.global_transform if skeleton.is_inside_tree() else _world_of(skeleton)
	var placed := {}                                  # weapon bone -> its final pose in the skeleton's frame
	for b in _keep:
		if _keep[b] and _kept.has(b):
			_set_global(b, sk.affine_inverse() * (_kept[b] as Transform3D), placed)
	for b in _held:
		_place_weapon(b, placed)
	if not placed.is_empty():
		skeleton.force_update_all_bone_transforms()
	for b in _keep:
		if not _keep[b] or not _kept.has(b):
			_kept[b] = sk * skeleton.get_bone_global_pose(b)


## A held weapon bone on its parent's final pose; a parent that is itself held (a chained weapon joint) is placed first, a kept
## one is where `place_weapons` put it, and its new pose taken from `placed` (the skeleton's cached global poses are updated
## once, after all of them).
func _place_weapon(b: int, placed: Dictionary) -> Transform3D:
	if placed.has(b):
		return placed[b]
	placed[b] = skeleton.get_bone_global_pose(b)     # a cycle in the parents stops here
	var p: int = _held[b][0]
	var pg: Transform3D = _place_weapon(p, placed) if _held.has(p) or placed.has(p) else skeleton.get_bone_global_pose(p)
	return _set_global(b, pg * (_held[b][1] as Transform3D), placed)


## Weapon bone `b` posed at `want` in the skeleton's frame (its skeleton parent's pose from `placed` when moved this frame),
## recorded in `placed`.
func _set_global(b: int, want: Transform3D, placed: Dictionary) -> Transform3D:
	var sp := skeleton.get_bone_parent(b)
	var spg: Transform3D = Transform3D.IDENTITY
	if sp >= 0:
		spg = placed[sp] if placed.has(sp) else skeleton.get_bone_global_pose(sp)
	var local := spg.affine_inverse() * want
	skeleton.set_bone_pose_position(b, local.origin)
	skeleton.set_bone_pose_rotation(b, local.basis.get_rotation_quaternion())
	placed[b] = want
	return want


## ================================================================================================ the look (FUN_001c4eb8)
## The upper body and head turn toward a target (pose object +0xbf0 = fighter +0x1d70, chosen by FUN_001e50b8: by default the
## opponent's head, MotionVM.look_target), after the layers and before the hand IK.  On / off per frame (+0xc00 the turn, +0xc02
## the tilt; both = status flag 0x17): off zeroes the turn state at once; the tilt counts up to 5 frames (+0xc10) and acts only
## when there.  The target direction d from the head (slot 5) is turned into a frame (d, z x d, d x (z x d)) and read in the head's
## frame by the Euler split FUN_00101e48 (beyond 70 degrees of tilt FUN_00102248 after turning the head's x onto d): yaw e2 and
## tilt (the head x axis's elevation - e1).  The yaw keeps a hysteresis at +-1/3 turn (+0xc18), both are scaled by +0xc0c (blend
## channel 13, fighter +0x2630) and eased: `state += clamp((goal - state) x rate, +-max)` (+0xc1c yaw, +0xc20 tilt clamped to
## -0.0458 .. 0.111 turn; rate +0xc04 = 0.2 x 65 / weight kg, max +0xc08 = 1/24 x 65 / weight, FUN_001d6918).  The yaw Y is spread
## over mune1 0.167 (each bone limited against its parent: 20 degrees; the excess moves on), mune2 0.167, kubi 0.4 (32 deg) and
## atama 0.266 (48 deg) as turns about the bones' own x axes (the head about z); koshi takes mune1's turn back; the tilt T < 0 bends
## mune1 / mune2 by -T / 4, kubi by -0.6 T (/ 2 when T < 0) and the head by -0.4 T (/ 2 when T < 0) about z / z / z / y.
const LOOK_FRAMES := 5
const LOOK_MIN_XZ := 0.0099999998          # d.x^2 + d.z^2 below it: no look
const LOOK_STEEP := 0.19444443             # 70 degrees: the second Euler split
const LOOK_FLIP := 0.33333331              # 1 / 3 turn
const LOOK_FLIP_KEEP := 0.5555555
const LOOK_TILT_MAX := 0.111111104
const LOOK_TILT_MIN := -0.04583333
const LOOK_SHARES := [0.167, 0.26599997, 0.39999998]   # mune1 = mune2, atama, kubi
const LOOK_LIMITS := [0.055555552, 0.08888888, 0.13333333]   # mune1 / mune2, kubi, atama (turns)
const LOOK_EPS := 1e-06
var look_state := {c12 = 0, c14 = 0, c18 = 0.0, c1c = 0.0, c20 = 0.0}
## The legs under the look (FUN_001c5f00, chains 2 / 3 of the pose object, +0xc90 / +0xcc0): they hang on the turned koshi and,
## while the look is on, FUN_001c5900 pulls each ankle back to where the layers put it, inside the evaluator: the matrix array
## the plant, the body push and the stage push read holds the turned hips and knees and the unturned ankles [C code; C capture:
## shake_slams1.json, the knees of the stage push's points].
const LOOK_LEGS := [[17, 16, 15], [21, 20, 19]]   # chains 2 / 3: ankle, knee, hip
var bone_of_slot := {}                    # matrix-array slot -> skeleton bone (body slots 2..22, weapon slots 23..31)


static func _at2(y: float, x: float) -> float:
	return atan2(y, x) / TAU


## FUN_00101e48: [e0, e1, e2] of an engine matrix given as a Godot basis (column r = engine row r).
static func euler_a(m: Basis) -> Array:
	if absf(m[0][0]) < LOOK_EPS and absf(m[0][1]) < LOOK_EPS:
		return [_at2(-m[2][1], m[1][1]), 0.25 if m[0][2] < 0.0 else -0.25, 0.0]
	var e2 := _at2(m[0][1], m[0][0])
	var e0 := _at2(m[1][2], m[2][2])
	var h := m[0][0] / cos(e2 * TAU) if absf(m[0][1]) < absf(m[0][0]) else m[0][1] / sin(e2 * TAU)
	return [e0, _at2(-m[0][2], h), e2]


## FUN_00102248: [p2, p3, p4] (the caller takes p3 as the tilt, p4 as the yaw).
static func euler_b(m: Basis) -> Array:
	if absf(m[1][0]) < LOOK_EPS and absf(m[1][1]) < LOOK_EPS:
		return [-0.25 if m[1][2] < 0.0 else 0.25, _at2(m[2][0], m[0][0]), 0.0]
	var p4 := _at2(-m[1][0], m[1][1])
	var p3 := _at2(-m[0][2], m[2][2])
	var h := -m[1][0] / sin(p4 * TAU) if absf(m[1][1]) < absf(m[1][0]) else m[1][1] / cos(p4 * TAU)
	return [_at2(m[1][2], h), p3, p4]


func _slot_bone(slot: int) -> int:
	if bone_of_slot.is_empty():
		for b in skeleton.get_bone_count():
			var sl := slot_of[b]
			if sl >= 2 and not bone_of_slot.has(sl):
				bone_of_slot[sl] = b
	return bone_of_slot.get(slot, -1)


## The look of one frame; `place` = the node whose transform places the skeleton's parents (world matrices of the slots).
func look(target: Vector3, on: bool, scale: float, rate: float, step_max: float) -> void:
	var st := look_state
	var off := 0
	var fy := 0.0
	var fp := 0.0
	if on:
		st.c12 = LOOK_FRAMES
		fy = 1.0
		st.c14 = mini(int(st.c14) + 1, LOOK_FRAMES)
		fp = clampf(float(int(st.c14) / LOOK_FRAMES), 0.0, 1.0)
	else:
		if int(st.c12) > 0:
			st.c12 = int(st.c12) - 1
		if int(st.c14) > 0:
			st.c14 = int(st.c14) - 1
		st.c1c = 0.0
		st.c18 = 0.0
		off = 3
	if off == 3:
		return
	var b2 := _slot_bone(2)
	var b3 := _slot_bone(3)
	var b4 := _slot_bone(4)
	var b5 := _slot_bone(5)
	var b14 := _slot_bone(14)
	if b2 < 0 or b3 < 0 or b4 < 0 or b5 < 0 or b14 < 0:
		return
	var sk := skeleton.global_transform if skeleton.is_inside_tree() else _world_of(skeleton)
	var w5 := sk * bone_pose_global(b5)
	var w2 := sk * bone_pose_global(b2)
	var w14 := sk * bone_pose_global(b14)
	var yaw := 0.0
	var tilt := 0.0
	var d := target - w5.origin
	if d.x * d.x + d.z * d.z >= LOOK_MIN_XZ:
		d = d / d.length()
		var z := w5.basis.z
		var a := z.cross(d).normalized()
		var bb := d.cross(a)
		var head := w5.basis
		var r0 := head.transposed() * Basis(d, a, bb)
		var hx := w5.basis.x
		var head_tilt := _at2(hx.y, sqrt(hx.x * hx.x + hx.z * hx.z))
		var e := euler_a(r0)
		if LOOK_STEEP < e[1]:
			var q := Basis(Quaternion(hx.normalized(), d))       # FUN_00100618 / FUN_00101dd0 [L: the shortest arc]
			e = euler_b(head.transposed() * (q * head))
		yaw = e[2] * fy
		tilt = (head_tilt - e[1]) * fp
	if yaw > LOOK_FLIP:
		if st.c18 < -LOOK_FLIP_KEEP or st.c18 > 0.0:
			st.c18 = yaw
			yaw = LOOK_FLIP
		else:
			st.c18 = yaw - 1.0
			yaw = -LOOK_FLIP
	elif yaw < -LOOK_FLIP:
		if st.c18 > LOOK_FLIP_KEEP or st.c18 < 0.0:
			st.c18 = yaw
			yaw = -LOOK_FLIP
		else:
			st.c18 = yaw + 1.0
			yaw = LOOK_FLIP
	else:
		st.c18 = yaw
	yaw *= scale
	tilt = clampf(tilt * scale, LOOK_TILT_MIN, LOOK_TILT_MAX)
	st.c1c = float(st.c1c) + clampf((yaw - float(st.c1c)) * rate, -step_max, step_max)
	st.c20 = float(st.c20) + clampf((tilt - float(st.c20)) * rate, -step_max, step_max)
	var y: float = st.c1c
	var t: float = st.c20
	var share := [y * LOOK_SHARES[0], y * LOOK_SHARES[1], y * LOOK_SHARES[2]]   # mune1 (then mune2), atama, kubi
	var ankles: Array[Vector3] = []                 # as the layers left them (DAT_00426a80 / 0x426a90)
	for ids: Array in LOOK_LEGS:
		var b := _slot_bone(ids[0])
		ankles.append(bone_pose_global(b).origin if b >= 0 else Vector3.ZERO)
	# mune1 against koshi turned half a turn about z (rows x, y negated)
	var flip := Basis(-w14.basis.x, -w14.basis.y, w14.basis.z)
	var rel := flip.transposed() * w2.basis
	var r1 := _limited(share[0], _at2(rel[1][2], rel[1][1]), LOOK_LIMITS[0])
	var q2 := skeleton.get_bone_pose_rotation(b2) * Quaternion(Vector3.RIGHT, r1[0] * TAU)
	skeleton.set_bone_pose_rotation(b14, skeleton.get_bone_pose_rotation(b14) * Quaternion(Vector3.RIGHT, -r1[0] * TAU))
	for k in LOOK_LEGS.size():                      # chains 2 / 3: the ankles back, the knees in the turned legs' planes, each
		_solve_chain(2 + k, LOOK_LEGS[k], ankles[k], true)  # foot's rotation under its shin kept (the toes follow it)
	if t < 0.0:
		q2 = q2 * Quaternion(Vector3.BACK, -t * 0.25 * TAU)
	skeleton.set_bone_pose_rotation(b2, q2)
	var m3 := Basis(skeleton.get_bone_pose_rotation(b3))
	var r2 := _limited(share[0] + r1[1], _at2(m3[1][2], m3[1][1]), LOOK_LIMITS[0])
	var q3 := skeleton.get_bone_pose_rotation(b3) * Quaternion(Vector3.RIGHT, r2[0] * TAU)
	if t < 0.0:
		q3 = q3 * Quaternion(Vector3.BACK, -t * 0.25 * TAU)
	skeleton.set_bone_pose_rotation(b3, q3)
	var m4 := Basis(skeleton.get_bone_pose_rotation(b4))
	var r4 := _limited(share[2] + r2[1], _at2(m4[1][2], m4[1][1]), LOOK_LIMITS[1])
	var q4 := skeleton.get_bone_pose_rotation(b4) * Quaternion(Vector3.RIGHT, r4[0] * TAU)
	q4 = q4 * Quaternion(Vector3.BACK, -t * 0.59999996 * (0.5 if t < 0.0 else 1.0) * TAU)
	skeleton.set_bone_pose_rotation(b4, q4)
	var m5 := Basis(skeleton.get_bone_pose_rotation(b5))
	var r5 := _limited(share[1] + r4[1], _at2(m5[0][2], m5[0][1]), LOOK_LIMITS[2])
	var q5 := skeleton.get_bone_pose_rotation(b5) * Quaternion(Vector3.BACK, r5[0] * TAU)
	q5 = q5 * Quaternion(Vector3.UP, -t * 0.39999998 * (0.5 if t < 0.0 else 1.0) * TAU)
	skeleton.set_bone_pose_rotation(b5, q5)


## A bone's pose in the skeleton's frame from the local poses set this frame (Skeleton3D's cached global poses lag outside
## the scene tree).
func bone_pose_global(b: int) -> Transform3D:
	var t := Transform3D.IDENTITY
	while b >= 0:
		t = Transform3D(Basis(skeleton.get_bone_pose_rotation(b)).scaled_local(skeleton.get_bone_pose_scale(b)),
				skeleton.get_bone_pose_position(b)) * t
		b = skeleton.get_bone_parent(b)
	return t


## A bone's share `want` with its present turn `now` kept within +-limit: [the turn it gets, the excess for the next bone].
static func _limited(want: float, now: float, limit: float) -> Array:
	var sum := want + now
	if absf(sum) <= limit:
		return [want, 0.0]
	var lim := limit if sum > 0.0 else -limit
	return [lim - now, sum - lim]


static func _world_of(n: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	while n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


