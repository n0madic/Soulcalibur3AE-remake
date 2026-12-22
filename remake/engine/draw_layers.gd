class_name DrawLayers
extends RefCounted
## The stacking of a model's layers (docs/formats/model.md 2.2 "Draw order"): the game draws a fighter's and a weapon's packets
## in their stream order, and the blended ones (a blend, a GS blend, an env pass) stack in that order; tools/sc3_gltf.py keeps
## it (`layer_keys`: the primitives follow the draws, a material's interrupted runs are primitives of their own).  Godot sorts
## the transparent surfaces of one instance by the instance's depth alone, so their order depended on everything else drawn
## (save state 750: Rock's fur fringe stacked one way on its first load and another on the next).  `split` moves every surface
## that is not opaque to a child instance of its own, in surface order, whose sorting offset grows by STEP from the mesh's:
## they share the mesh node's depth (its origin) and stack in the glb's order, and the opaque surfaces stay where they were.
## A stage node's blended draws stack the same way (stage-geometry.md 3.2: the stream order, kept by tools/sc3_gltf.py's stage
## batches): BoutViewer.order_stage_nodes splits every node (`split` with a `unit`), so the sky planes of 0270's node 52 no
## longer took turns in front of its backdrop as the camera moved; a skinned node's layers take its rebuilt vertices
## (StageAnim `_bind_skin`, by SURFACE_META).

const STEP := 1.0e-3            # m of sorting offset between two layers: far below the distance between two models
const LAYER := "_layer_%d"      # a layer's node name after its mesh node's
const META := "draw_layer"      # a layer's node meta: not split again
const SECTION_META := "draw_section"   # a stage layer's node meta: its draw node's section (StageTex `_depths`)
const LATE_META := "draw_late"         # a material's meta: an opaque draw among the blended ones (`late_copy`)
const SURFACE_META := "draw_surface"   # a layer's node meta: the index of the surface it took from its mesh node's mesh
## A stage node's and its layers' slot (m, `stage_unit`): StageGlow's alpha passes go that far apart after the instance they
## follow, and the layers leave room for them: the mesh's own surfaces' two each, then per layer the layer and its two.
const STEP_META := "draw_step"
const STAGE_ULPS := 64.0 / 8388608.0   # 64 ulps of a float32 of that magnitude: Godot's sort key keeps the slots apart
const PASSES := 2                      # StageGlow's passes of one surface (the clear and the write, `_instance`)


## Split the meshes under `root` (a fighter with its weapon, or a stage node); returns the layers made.  The opaque surfaces
## whose materials `late` names become layers too (`late_copy`).  The surface override
## materials move with their surfaces; the mesh keeps a copy of its other surfaces (the glb's own mesh is shared by every
## instance).  The layers and the mesh sort by the mesh node's origin: a fighter's body by its node (FighterRig: the fighter's
## point), a weapon's rigid part by its bone, a stage node by its own.  Without `unit` the layers lie STEP apart after the
## mesh; with one (a stage node's slot, `stage_unit`) the first one after the passes of the mesh's own surfaces
## (PASSES x their count slots) and each one PASSES + 1 slots after the one before, the slot their meta.
static func split(root: Node, unit := 0.0, late: Array = []) -> int:
	var made := 0
	for mi: MeshInstance3D in ([root] if root is MeshInstance3D else []) + root.find_children("*", "MeshInstance3D", true, false):
		if not mi.has_meta(META):
			made += _split(mi, unit, late)
	return made


## The slot of a stage node sorted at `offset` whose layers and passes reach up to `reach` past it: 64 ulps of the largest
## offset among them (node 662's 6.6e6: 51 m; the most a node takes, 0442's node 349 with 10 layers, 801 m).
static func stage_unit(offset: float, reach: float) -> float:
	return (absf(offset) + reach) * STAGE_ULPS


## The mesh node a layer was split from (its parent; a pass instance of a layer, StageGlow `_instance`, its layer's), else
## `node` itself: what the layer stands for to the code that reads the mesh node's marks and place (WeaponAttach.PART, its
## BoneAttachment3D: FighterLight.point_of, the select's draw switches).
static func source_of(node: Node) -> Node:
	while node.has_meta(META) and node.get_parent() != null:
		node = node.get_parent()
	return node


## Whether a surface's glb material draws in Godot's transparent pass or as an alpha test (FighterLight.kind_of not OPAQUE).
static func layered(mat: Material) -> bool:
	return mat is BaseMaterial3D and FighterLight.kind_of(mat as BaseMaterial3D) != FighterLight.OPAQUE


## The material of an opaque stage draw that the z of an earlier blend hides (tools/sc3_gltf.py `stage_late`): a copy that
## draws in Godot's transparent pass, in its place among the layers, still replacing the frame and writing its z (StageShade
## `opaque`).  Regression: drawn with the opaque scene, before every blend, it showed through that blend's edges.
static func late_copy(mat: BaseMaterial3D) -> BaseMaterial3D:
	var c := mat.duplicate() as BaseMaterial3D
	if mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		c.set_meta(StageShade.CUTOFF, mat.alpha_scissor_threshold)
	c.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	c.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	c.set_meta(LATE_META, true)
	return c


static func _split(mi: MeshInstance3D, unit: float, late: Array) -> int:
	var src := mi.mesh as ArrayMesh
	if src == null:
		return 0
	var moved := []
	for s in src.get_surface_count():
		var mat := src.surface_get_material(s)
		if layered(mat) or mat != null and late.has(mat.resource_name):
			moved.append(s)
	if moved.is_empty():
		return 0
	var overrides := []
	for s in src.get_surface_count():
		overrides.append(mi.get_surface_override_material(s))
	mi.sorting_use_aabb_center = false
	var first := STEP if unit == 0.0 else (PASSES * (src.get_surface_count() - moved.size()) + 1) * unit
	var gap := STEP if unit == 0.0 else (PASSES + 1) * unit
	for k in moved.size():
		var s: int = moved[k]
		var m := ArrayMesh.new()
		copy_surface(src, s, m)
		var mat := src.surface_get_material(s)
		if late.has(mat.resource_name):
			m.surface_set_material(0, late_copy(mat))
		var layer := MeshInstance3D.new()
		layer.name = mi.name + LAYER % k
		layer.set_meta(META, true)
		layer.set_meta(SURFACE_META, s)
		layer.mesh = m
		layer.skin = mi.skin
		if mi.skeleton.is_absolute():
			layer.skeleton = mi.skeleton
		elif not mi.skeleton.is_empty():
			layer.skeleton = NodePath("../" + String(mi.skeleton))      # one level further down
		layer.cast_shadow = mi.cast_shadow
		layer.layers = mi.layers
		layer.extra_cull_margin = mi.extra_cull_margin
		layer.custom_aabb = mi.custom_aabb
		layer.sorting_use_aabb_center = false
		layer.sorting_offset = mi.sorting_offset + first + k * gap
		if unit != 0.0:
			layer.set_meta(STEP_META, unit)
		if overrides[s] != null:
			layer.set_surface_override_material(0, overrides[s])
		mi.add_child(layer)
	# not duplicate() + surface_remove(): the copy keeps the importer's shadow mesh with every surface, which Godot's depth
	# pre-pass draws by surface index, so a rigid weapon part wrote another surface's depth without its colour (Rock's mace
	# cut the stage out of state 750's side picture)
	var own := ArrayMesh.new()
	for s in src.get_surface_count():
		if not moved.has(s):
			copy_surface(src, s, own)
	mi.mesh = own
	var i := 0
	for s in overrides.size():
		if not moved.has(s):
			mi.set_surface_override_material(i, overrides[s])
			i += 1
	return moved.size()


## Surface `s` of `src` appended to `dst` with its material and name, without the importer's LODs and shadow mesh (the game
## has neither; no view draws a LOD, project.godot's mesh_lod threshold).
static func copy_surface(src: ArrayMesh, s: int, dst: ArrayMesh) -> void:
	var i := dst.get_surface_count()
	dst.add_surface_from_arrays(src.surface_get_primitive_type(s), src.surface_get_arrays(s), [], {}, copy_flags(src, s))
	dst.surface_set_material(i, src.surface_get_material(s))
	dst.surface_set_name(i, src.surface_get_name(s))


## The custom channels' formats (Mesh.ARRAY_FORMAT_CUSTOMn_SHIFT): a copy of a surface's arrays needs them, else
## add_surface_from_arrays reads a float channel as bytes (the billboard nodes' CUSTOM0, FighterLight.BILLBOARD_GLSL).
const CUSTOM_FORMATS := (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
		| (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) \
		| (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT) \
		| (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT)


## The flags add_surface_from_arrays takes to rebuild surface `s` of `src` from its arrays: eight bone weights and the custom
## channels' formats where it has them.
static func copy_flags(src: Mesh, s: int) -> int:
	return src.surface_get_format(s) & (Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS | CUSTOM_FORMATS)
