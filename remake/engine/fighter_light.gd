class_name FighterLight
extends RefCounted
## The fighters' VU1 lighting (docs/formats/root-a4.md 4.1 "Into VU1", model.md 2.2): every lit material of the fighter glb
## (`extras.sc3_light.materials`: the draw-list op 0x0b constants and the micro-program of its op 1, tools/a5_parse.light_op)
## gets a shader that colours its vertices like the set-A programs do with the block StageLights evaluated for the fighter's
## channel:
##   program 0 (instr 329):  c = vcol x A                                              (unlit, no clamp)
##   program 5 (683):        program 0's colour, the op-8 UV offset added (`step_uv`)
##   program 1 (27 / 138):   c = min(vcol x (A + sum_i<4 C_i max(0, n . L_i)), clamp)
##   program 2 (792):        c = min(vcol x (A + sum_i<3 C_i max(0, n . L_i)) + Cs x s, clamp),
##                           s = max(0, d + e3) e6 + min(max(0, d + e4) e7, e5), d = n . Ls
## (op 1's arg bit 0x80, `a5_parse.light_op`'s + 6: programs 6 / 7 / 8, instructions 387 / 86 / 855, are 0 / 1 / 2 without the
## fog word, the same lighting: `lighting`; the loader sets it on every draw of a fighter and a weapon and clears their packets'
## FGE, FUN_0014abc8 (B03), so the stage's fog (GsFog) never lies on them), with (FUN_00109100) A = min(material ambient + block
## +0xa0 (unless mode bit 1), 1) x brightness, C_i = block +0x60.. x material diffuse, Cs = block +0x50 x the specular entry's
## colour, Ls the half vector of block +0x00 and the eye at the model (`half_vector`, FUN_001041f8: the draw tuple (9, p) loads it,
## FUN_0010ae40 puts it and Cs in the fourth light column and colour; the body at its slot 1, a weapon's rigid part at its own
## node), e3..e7 the specular entry's words +0xc..+0x1c, mode bit 0 doubling the colours (x 1.9921875).  `vcol` is the packet
## colour (128 = 1, the glb's COLOR_0); the GS modulates the texture with c (128 = 1) and its alpha with the packet's (the programs
## send `vcol.a` x the node weight 0x70001be0 as the vertex alpha, FUN_00109100: As = At x Av; a fighter's weight
## is 1: the 1420 lit packets of the fighters in the 12 saved states, tools/light_packets.py [C state]),
## and an untextured draw (TME off, `white`) takes c and that alpha alone.
## The packet colours reach 2.0 and Godot's import clips COLOR_0 at 1: the export divides those of a material above 1 by their
## maximum, its op's `colour_scale` (tools/sc3_gltf.py `scale_lit_colours`), and the shader multiplies it back.  Regression:
## 10,874 vertices of 21 fighter files drew too dark.  The packet alphas above 1 (90 vertices each of Rock's 0051, 0053 and
## 0055 at 1.2, model.md 2.2 "As above 1") likewise by `vertex_alpha_scale`.
## The engine computes per vertex in the node's frame
## (light matrix = R^-1 x light); the shader does it in world space, the same dot products.  The texture is modulated in its stored
## gamma values and clamped like the GS (`gs_modulate`), the frame buffer's value (GammaFrame).  The env passes (program 3 / 9) keep their own
## materials (StageTex).  The UVs of the glb are the packets' x op 3's UV scale (tools/sc3_gltf.py `draw_uv_scale`); a draw after
## an op 8 (program 5: set A 683, set B 290 / 442, program 0's micro-code with flag 0x800000 clear, the run-time tables [C state])
## samples (uv + offset) x scale (set B 442: `vf24.xy = vf25.xy + st x vf15.xy`, FUN_0010b190), the material's `uv_offset`.  The materials' GS state (tools/sc3_gltf.py `gs_material_params`: the descriptor's ALPHA_1 / TEST_1) is
## kept: the shader of a material is picked by `kind_of` (opaque, alpha test, blend and the additive / subtractive / multiplying
## blends) and takes the texel's alpha from the glb's texture (the eyebrows, lashes and hair edges are alpha-blended textures, a
## bare colour shader drew them as solid wedges) and the alpha test's `cutoff` from the op's `above` (`alpha_cutoff`), for a
## blend too: glTF holds a cutoff for MASK alone.

const CLAMP := 255.0 / 128.0              # vf16.x: the colour clamp of the lit programs (255.0: FUN_0010a710's, the x's only store)
const NO_FOG := 6                         # VU1 set A's table: program k + 6 = program k without the fog word (op 1 arg bit 0x80)
const DOUBLE := 1.9921875                 # 0x3fff0000: mode bit 0
const UV_PROGRAM := 5                     # the unlit program of the draws after an op 8: program 0's colour, the UV offset kept
enum { OPAQUE, MASK, BLEND, ADD, SUB, MUL, OVER }
## The viewer's --light=off: a light block (StageLights.block) of the port's own in place of the stage's, a white light from
## above and the side over a high ambient, in the frame buffer's gamma values: what a Godot sun of energy 1.1 at (-50, 35, 0)
## degrees with the ambient (0.55, 0.55, 0.6) gives a white surface, sRGB encoded (0.76, 0.76, 0.79 in the shadow, 1.25 facing
## it).  The materials keep their constants, blends, passes and animations.  Regression: that mode drew the glb's materials in
## Godot's own shading, whose blends work on linear values: Night Terror's flames and Abyss's aura all but vanished.
const PLAIN_BLOCK := {
	dirs = [Vector3.ZERO, Vector3(0.36869, 0.76604, 0.52654), Vector3.ZERO, Vector3.ZERO, Vector3.ZERO],
	cols = [Color.BLACK, Color(0.49, 0.49, 0.49), Color.BLACK, Color.BLACK, Color.BLACK],
	ambient = Color(0.76, 0.76, 0.79), constant = Color.WHITE,
}
## The extra render modes of each kind (the base is `unshaded, cull_disabled, depth_draw_opaque`): BLEND (section 0) writes
## the depth of every fragment it draws, those below alpha 1 too (the game's section-0 draws: ZMSK 0, TEST_1 0x50000 without an
## alpha test; formats/model.md 2.2 "Draw sections"; Rock's draw 25 (0051, 0053, 0055) alone tests alpha > 2 / 128, so its
## transparent texels write none), the others are the GS equations
## Cs*As+Cd, Cd-Cs*As and Cd*As.  Under a section-0 blend's fragment lies what buffer set 0 drew before it, else the frame's
## background: sc3_frame's first draw fills the viewport's colour and z (StageBackground), and set 0 comes before the stage
## (model.md 2.2 "Draw sections"), whose surfaces behind the blend's z it hides.  Godot draws every opaque surface, the stage's
## too, before any blend, so the port draws set 0 once more where a section-0 blend draws (`SET0 redraw` below).
const KIND_MODES := {OPAQUE: "", MASK: "", BLEND: ", blend_mix", ADD: ", blend_add", SUB: ", blend_sub", MUL: ", blend_mul",
		OVER: ", blend_premul_alpha"}
## The depth mode of a section-0 blend (in place of the base's depth_draw_opaque).
const SECTION0_DEPTH := "depth_draw_always"
## A section-0 blend's fragment wrote its z, so the game's mask at its pixel is the nearest z writer's, its own point or one
## before it: the surfaces redrawn under a blend take the blend's (the late ones leave the opaque
## scene's z behind them, MASK_SHADE).
const OWN_MASK_SHADE := "\tif (sdw_own(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)) {\n\t\t%s\n\t}"
## A blend of a late section (1 / 2) writes no depth at all: buffer set 1 starts with ZBUF_1's ZMSK set, and the ordering
## table's draws (section 2) test the depth alone like the effects.
const LATE_BLEND_MODES := ", blend_mix"
## The transparent pass's order of the layers (docs/formats/model.md 2.2 "Draw sections"): a model's section 0 goes with the
## opaque scene and writes z (here before the stage's blended layers, priority 0), the models in buffer set 0's order, P1's
## weapon, P2's weapon, P1's body, P2's body (`priority`, the last SECTION0_PRIORITY, each model's redraw just before its
## blends: `redraw_priority`): an earlier model's blend writes its z first and hides a later one's behind it, as in the game;
## section 1 goes to buffer set 1, drawn after the whole stage without writing z, the models in their draw order: P1's
## weapon, P2's weapon, P1's body, P2's body; section 2 (op-2 packet draws) is drawn on the EE, every triangle on its own in
## the effects' ordering table by its depth (FUN_0010b370 / FUN_0010db58), so its layers go out with the effects after set 1
## (TABLE_PRIORITY, StageFx.EFFECT_PRIORITY), sorted with them by depth, their triangles by TableSort.
const SECTION0_PRIORITY := -1
const SET0_MODELS := 4                    # the four models of buffer set 0 (`order`)
## SET0 redraw: set 0 drawn again where a section-0 blend draws, in the game's order.  Each section-0 blend's mark pass (MARK,
## MARK_PRIORITY) writes STENCIL_MARK where its fragments pass the alpha test and the opaque scene's depth (all of them but the
## alpha test's: the game's blend writes the z of its alpha-0 texels too) and the frame background's colour there, the frame
## before set 0 (without a background bound, bg_on false, it keeps the colour); the reset (`reset_pass`, RESET_PRIORITY) puts
## the z of every marked pixel back to nothing (the background's sprites reset it to 0); then each model in set 0's order draws
## its opaque and alpha-tested section-0 surfaces again on the marked pixels (their REDRAW pass, `redraw_priority`) and its
## section-0 blends (`priority`), all of them writing z.  So a blend lies over the earlier models' surfaces and its own model's,
## a later model's surface behind it and the stage behind it stay hidden under it, and a stage surface between it and a fighter
## surface no longer takes that surface's place.
## EARLY_Z: the blend once more in the opaque scene, after its mark pass in the chain, in a frame that casts shadows: Godot's depth
## texture, on which the shadows' mask is taken, then holds the blend's z as the game's z buffer does (ShadowPass), for every
## layer over it (Rock's late blends, the env passes, the stage's blended layers before him) and the surfaces under it.  Its
## colour never stays: the mark pass writes the background over it, the reset clears its z, and set 0 is drawn again there; so it
## draws only where they do (`bg_on`), a hair farther than the blend, which the mark's depth test must pass.
enum { DRAW, MARK, REDRAW, EARLY_Z }
const EARLY_Z_BACK := "\n\tPOSITION.z *= 0.99999;"          # reverse z: 1e-5 of the distance farther
const EARLY_Z_COLOUR := "\tif (!bg_on || sdw_count == 0) {\n\t\tdiscard;\n\t}"
const STENCIL_MARK := 1
const STENCIL_SET := "\nstencil_mode write, compare_always, 1;"   # STENCIL_MARK
const STENCIL_MARKED := "\nstencil_mode read, compare_equal, 1;"
## The mark pass's colour: the frame background's (StageBackground.GLSL) at the fragment's ray, written whole and shaded like the
## blend (the End sprite darkens the blend's result: (S - D) A + D of a mix is the mix of the shaded colours); without a
## background bound (bg_on false) it writes only the stencil.
const MARK_COLOUR := "\tif (bg_on) {\n\t\tvec3 eye = INV_VIEW_MATRIX[3].xyz;\n\t\tvec3 ray = normalize((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz - eye);\n\t\tc = frame_background(ray, eye, -INV_VIEW_MATRIX[2].xyz);\n\t}"
const MARK_ALPHA := "\n\tALPHA = bg_on ? 1.0 : 0.0;"
## The mark pass writes no z (a later fragment of the same blend behind a nearer one still marks its pixel).
const MARK_DEPTH := "depth_draw_never"
## A redraw writes its colour whole and its z, in the transparent pass, shaded like a section-0 blend (OWN_MASK_SHADE).
const REDRAW_ALPHA := "\n\tALPHA = 1.0;"
const REDRAW_MODES := "depth_draw_always, blend_mix"
const RESET_PRIORITY := SECTION0_PRIORITY - 2 * SET0_MODELS
const MARK_PRIORITY := RESET_PRIORITY - 1
## The reset: one quad over the screen; a pass that tests no depth writes none, so it tests the inverted way (z 0, nothing,
## passes wherever something was drawn) and leaves the colour.
const RESET_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_inverted, depth_draw_always, blend_mix, fog_disabled, shadows_disabled;
stencil_mode read, compare_equal, 1;
void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}
void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
	DEPTH = 0.0;
}
"""
const LATE_PRIORITY := 1
const LATE_ORDERS := 4                    # the four models of buffer set 1
const TABLE_PRIORITY := LATE_PRIORITY + LATE_ORDERS   # the ordering table after set 1: the effects and the section-2 layers
const TABLE_SECTION := 2
## The material-name suffixes tools/sc3_gltf.py gives the GS blends glTF cannot express (a copy `_l<n>` follows it).
const SUFFIXES := {"__add": ADD, "__sub": SUB, "__mul": MUL, "__over": OVER}
## Godot's blend modes of those GS blends (Cs*As+Cd, Cd-Cs*As, Cd*As, Cs+Cd*As) for the glb's own materials (`gs_blend`): Godot's
## ADD / SUB weight the source by its alpha as the GS does, its premultiplied one is Cs+Cd*(1-ALPHA) (StageShade's shader gives
## ALPHA = 1 - As).
const BLEND_MODES := {ADD: BaseMaterial3D.BLEND_MODE_ADD, SUB: BaseMaterial3D.BLEND_MODE_SUB, MUL: BaseMaterial3D.BLEND_MODE_MUL,
		OVER: BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA}
## The texture filter: every texture descriptor of the 555 fighter and weapon models sets TEX1_1 0x61 (LCM 1, MXL 0, MMAG and
## MMIN linear: bilinear on the base level, no mip levels; docs/formats/model.md 2.2 "Texture filter"), so the sampler takes no
## mipmaps (Godot's generated ones blurred a distant fighter's texture detail): `mip` NONE samples the base level.  The two
## mip-mapped descriptors (a5/0086 and 0266 +0x2b10, TEX1 0xfe700000124: MXL 1, MMIN linear-mipmap-nearest, K -1.5625) carry
## their level 1 (MIPTBP1_1) in their op's `mip` and sample the level the GS picks from the view depth (StageMips).
## The billboard nodes (the modifier op 0xc0 of their transform record, FUN_00106af8; docs/formats/model.md 3.2 "Modifier
## programs"): the engine replaces the rows 0..2 of the node's matrix (its bone's) by unit rows facing the camera of the frame
## (StageAnim.billboard_basis), keeps its translation and draws the node's rigid packets under it: Abyss's dark aura, a bowl
## 0.7 .. 1.8 m behind his chest away from the eye (a5/0170 .. 0173, 0350 .. 0353), Inferno's flames (0104) and Night Terror's
## wing flames (0592 .. 0597).  Their materials' ops carry `billboard`; tools/sc3_gltf.py `billboard_packet` puts each vertex at
## the node's origin (the skin or the bone attachment carries it to the bone's) and its own position in the node's frame in
## CUSTOM0.xyz, and `billboard_vertex` places it under the rows from the camera that draws it (every viewport its own, as each
## frame of the game its camera): the lit shader's, StageGlow's alpha passes' and, for one that writes z (none on the DVD),
## tests/render_state.gd's depth pictures' (`_turned`).  The normals keep the bone's rotation: every billboard draw of the DVD
## is unlit (program 5).
## Regression: the aura hung on the chest bone's own rotation, a bowl beside Abyss that swung with his chest.
const BILLBOARD_TOKEN := "//BILLBOARD_GLSL"
## Its tokens: none of the alpha passes' (StageGlow `_alpha_shader` replaces its words in the code it is put into).
const BILLBOARD_GLSL := """
uniform bool billboard = false;           // the node's modifier op 0xc0: VERTEX the node's origin, CUSTOM0.xyz the vertex's own place
vec3 billboard_vertex(vec3 at, vec3 own, mat4 model, mat4 inv_view) {
	vec3 o = (model * vec4(at, 1.0)).xyz;
	vec3 z = normalize(inv_view[3].xyz - o);
	vec3 x = normalize(cross(inv_view[1].xyz, z));
	vec3 y = normalize(cross(z, x));
	return (inverse(model) * vec4(o + mat3(x, y, z) * own, 1.0)).xyz;
}
"""
const CORNER_POSITION := "POSITION = gs_corner(PROJECTION_MATRIX, at, true);"
const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;//STENCIL
uniform sampler2D tex : filter_linear_mipmap, repeat_enable;  // undecoded: the stored (gamma) values, as the GS reads them
uniform vec4 mip = vec4(0.0, 0.0, 1.0, 1.0);  // StageMips.params; NONE (TEX1 0x61): the base level
uniform int program = 1;
uniform vec3 ambient;
uniform vec3 colours[4];
uniform vec3 dirs[4];
uniform vec3 spec_colour;
uniform vec3 spec_base;                   // block +0x00
uniform vec3 spec_point;                  // the model's point of the half vector (FUN_001041f8): the body's slot 1
uniform bool spec_at_node = false;        // a weapon's rigid part: its own node's translation instead
uniform vec4 spec_words;                  // the specular entry's +0xc, +0x10, +0x14, +0x18
uniform float spec_last;                  // +0x1c
uniform float clamp_max;
uniform float cutoff = 0.0;               // the alpha test (GS TEST_1 ATE), `alpha_cutoff`: fragments of a below it are not drawn
uniform vec2 uv_offset = vec2(0.0);       // program 5: op 8's offset x the UV scale (`step_uv`)
uniform float alpha_scale = 1.0;          // a wide texture's (`alpha_scale` of its op): its glb alpha is the GS's byte, At = a x 255 / 128
uniform float colour_scale = 1.0;         // the op's: the packet colours above 1 (128) = the glb's x it
uniform float vertex_alpha_scale = 1.0;   // and the packet alphas
varying vec4 lit_w;                       // the lit colour and 1, x gs_w (GsDepth.CORNER_GLSL)
varying float va_w;                        // the vertex alpha (128 = 1): programs 0 / 1 / 2 send the packet's alpha x the node weight
//BILLBOARD_GLSL
//SKIN_NORMAL_GLSL
//BLEND_GLSL
//CORNER_GLSL

void vertex() {
	if (billboard) {
		VERTEX = billboard_vertex(VERTEX, CUSTOM0.xyz, MODEL_MATRIX, INV_VIEW_MATRIX);
	}
	UV += uv_offset;
	COLOR.rgb = vec3(gs_packet(COLOR.r, colour_scale), gs_packet(COLOR.g, colour_scale), gs_packet(COLOR.b, colour_scale));
	vec3 lit;
	vec3 n = (MODEL_MATRIX * vec4(skin_normal(NORMAL, CUSTOM0.xyz, CUSTOM1, CUSTOM2), 0.0)).xyz;
	if (!skin_on) {
		n = normalize(n);                 // a rigid part: the game normalises its node's rows (FUN_001023a8)
	}
	vec3 l = ambient;
	if (program == 0) {
		lit = COLOR.rgb * ambient;
	} else if (program == 2) {
		for (int i = 0; i < 3; i++) {
			l += colours[i] * max(0.0, dot(n, dirs[i]));
		}
		vec3 e = normalize(CAMERA_POSITION_WORLD - (spec_at_node ? MODEL_MATRIX[3].xyz : spec_point));
		float d = dot(n, e == -spec_base ? spec_base : normalize(e + spec_base));
		float s = max(0.0, d + spec_words.x) * spec_words.w + min(max(0.0, d + spec_words.y) * spec_last, spec_words.z);
		lit = min(COLOR.rgb * l + spec_colour * s, vec3(clamp_max));
	} else {
		for (int i = 0; i < 4; i++) {
			l += colours[i] * max(0.0, dot(n, dirs[i]));
		}
		lit = min(COLOR.rgb * l, vec3(clamp_max));
	}
	vec4 at = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION = gs_corner(PROJECTION_MATRIX, at, true);
	lit_w = vec4(gs_vertex(lit), 1.0) * gs_w(PROJECTION_MATRIX, at, true);
	va_w = gs_packet(COLOR.a, vertex_alpha_scale) * lit_w.w;
}
//BG_GLSL
//MASK_GLSL
//LOD_GLSL
void fragment() {
	// the GS modulates the 8-bit (gamma-encoded) texel by the vertex colour and clamps at 255: the frame buffer's value
	// (GammaFrame decodes the frame once after the transparent pass)
	vec4 t = textureLod(tex, UV, gs_lod(-VERTEX.z, mip));
	vec3 lit = lit_w.rgb / lit_w.w;
	float va = va_w / lit_w.w;
	float a = gs_share(t.a * alpha_scale, va);   // TFX MODULATE: As = At x Av (up to 1.99); without a texture (TME off, `white`) Av
	vec3 c = gs_modulate(t.rgb, lit);
//COLOUR
//MASK_SHADE
	ALBEDO = c;
//ALPHA
}
"""

## The blended kinds shade themselves where the shadow pass shades the opaque scene behind them (ShadowPass.mask_glsl): the
## game's End sprite darkens the frame buffer after them on the mask of the z buffer they leave as it is, (S - D) A + D of the
## blend's result, which a blend of the shaded colour over the shaded frame gives; an added or subtracted colour takes the
## shade's factor 1 - A alone.  MUL is left as it is, S A (1 - its factor) short: no fighter's or weapon's surface has it (their
## env passes: StageTex.MUL_SHADE, the stage's layers: StageShade.MUL_SHADE).
const SHADED := {BLEND: "c = sdw_shade(c);", ADD: "c *= 1.0 - sdw_alpha;", SUB: "c *= 1.0 - sdw_alpha;",
		OVER: "c *= 1.0 - sdw_alpha;"}
const MASK_SHADE := "\tif (sdw_masked(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)) {\n\t\t%s\n\t}"
## The alpha test on the fragment's a = As / 128 (`alpha_cutoff`).
const ALPHA_TEST := "\tif (a < cutoff) {\n\t\tdiscard;\n\t}"
const ALPHA_OUT := ALPHA_TEST + "\n\tALPHA = a;"
const OVER_OUT := ALPHA_TEST + "\n\tALPHA = 1.0 - a;"        # Cs + Cd x As (no fighter's or weapon's ordinary draw has it)
## Cd x As takes no Cs: the multiplying kind's colour is the texel's alpha (tools/sc3_gltf.py `gs_rgba` put it in the RGB) x the
## vertex alpha, unlit (Godot's blend_mul multiplies the destination by the colour and leaves the alpha out).  No fighter's or
## weapon's ordinary draw has it, only their env passes (StageTex ENV_MUL).
const MUL_COLOUR := "\tc = vec3(gs_share(t.r * alpha_scale, va));"
## The added and the subtracted colour as the GS's product leaves it (GsDepth.BLEND_GLSL `gs_layer`).
const LAYER_COLOUR := {ADD: "\tc = gs_layer(c, a, false);", SUB: "\tc = gs_layer(c, a, true);"}

## The point a material's half vector is taken at (FUN_001041f8, from the draw context's model mode): the body model's
## instance matrix (slot 1, `update`'s `body`), a weapon's rigid part its own node (the bone it follows), the weapon's skinned
## part its first bone buki_1 (`update`'s `weapon`) [L: its packets were not matched to nodes].
enum { AT_BODY, AT_NODE, AT_WEAPON }

static var _shaders := {}                 # [kind, back faces culled, late, pass (DRAW .. EARLY_Z), section 2] -> Shader
static var _white: ImageTexture
var mats: Array = []                      # [{sm: ShaderMaterial, op: Dictionary, at: AT_BODY .. AT_WEAPON, kind: OPAQUE .. OVER,
										  #   role: DRAW, MARK and EARLY_Z (a section-0 blend's) or REDRAW (an opaque section-0 surface's)}]
var _groups: Array = []                   # `update`'s: [{op, sms: its materials, held: {uniform: the value they hold}}]
var _pointed: Array = [[], []]            # the materials that read spec_point: [the body's, the weapon's]
var _points_held: Array = [Vector3.INF, Vector3.INF]   # and the points they hold
var _marks: Array = []                    # the mark and early z passes' materials
var _grouped := 0                         # the count of `mats` these were made of
var background: StageBackground           # the frame's background (the owner's stage), for the section-0 blends' mark passes
var anims: Array = []                     # the op-8 UV animations: [{mode, cols, v: its floats, scale: Vector2, sms: [Material]}]
var flickers: Array = []                  # the flickering node weights: [{a, b, t: record 6's, sms: [[Material, its alpha scale]]}]


## The lit shader of a kind (OPAQUE .. OVER): the alpha test and the texel's alpha as the kind needs them, the kind's render modes;
## `back_culled`: the back faces are not drawn (`culled`); `late`: a draw of section 1 / 2, whose blend writes no depth
## (LATE_BLEND_MODES); `pass_kind`: DRAW, a section-0 blend's MARK or EARLY_Z pass or an opaque / alpha-tested section-0 surface's REDRAW
## pass (SET0 redraw; another kind or a late draw has none: DRAW); `table`: a late draw of section 2, which the ordering table
## draws after the shadows' End, the last draw of the models' list [C state], so the shadows leave it alone.
static func shader(kind: int = OPAQUE, back_culled := false, late := false, pass_kind := DRAW, table := false) -> Shader:
	var early_blend := kind == BLEND and not late
	if pass_kind in [MARK, EARLY_Z] and not early_blend or pass_kind == REDRAW and (late or not kind in [OPAQUE, MASK]):
		pass_kind = DRAW
	var key := [kind, back_culled, late, pass_kind, table]
	if not _shaders.has(key):
		var code := SHADER.replace("//LOD_GLSL", StageMips.GLSL).replace(BILLBOARD_TOKEN, BILLBOARD_GLSL) \
				.replace(SkinNormals.TOKEN, SkinNormals.GLSL)
		if pass_kind == REDRAW:
			code = code.replace("//ALPHA", (ALPHA_TEST if kind == MASK else "") + REDRAW_ALPHA)
		elif kind != OPAQUE:
			code = code.replace("//ALPHA", ALPHA_TEST if kind == MASK or pass_kind == EARLY_Z else
					(ALPHA_TEST + MARK_ALPHA if pass_kind == MARK else OVER_OUT if kind == OVER else ALPHA_OUT))
		code = code.replace(GsDepth.BLEND_TOKEN, GsDepth.BLEND_GLSL).replace(GsDepth.CORNER_TOKEN, GsDepth.CORNER_GLSL)
		if kind == MUL:
			code = code.replace("//COLOUR", MUL_COLOUR)
		elif kind in LAYER_COLOUR:
			code = code.replace("//COLOUR", LAYER_COLOUR[kind])
		if pass_kind == MARK:
			code = code.replace("//BG_GLSL", StageBackground.GLSL).replace("//COLOUR", MARK_COLOUR) \
					.replace("//STENCIL", STENCIL_SET)
		elif pass_kind == REDRAW:
			code = code.replace("//STENCIL", STENCIL_MARKED)
		elif pass_kind == EARLY_Z:
			code = code.replace("//BG_GLSL", "uniform bool bg_on = false;\n" + ShadowPass.count_glsl()).replace("//COLOUR", EARLY_Z_COLOUR) \
					.replace(CORNER_POSITION, CORNER_POSITION + EARLY_Z_BACK)
		if back_culled:
			code = code.replace("cull_disabled", "cull_back")
		if (SHADED.has(kind) or pass_kind == REDRAW) and not table and pass_kind != EARLY_Z:
			code = code.replace("//MASK_GLSL", ShadowPass.mask_glsl()).replace("//MASK_SHADE",
					(OWN_MASK_SHADE if early_blend or pass_kind == REDRAW else MASK_SHADE) % SHADED[BLEND if pass_kind == REDRAW else kind])
		var modes: String = "" if pass_kind == EARLY_Z else LATE_BLEND_MODES if late and kind == BLEND else KIND_MODES[kind]
		var depth := MARK_DEPTH if pass_kind == MARK else SECTION0_DEPTH if early_blend and pass_kind != EARLY_Z else \
				REDRAW_MODES if pass_kind == REDRAW else "depth_draw_opaque"
		var sh := Shader.new()
		sh.code = code.replace("depth_draw_opaque;", depth + modes + ";")
		_shaders[key] = sh
	return _shaders[key]


## The reset of SET0 redraw (RESET_SHADER at RESET_PRIORITY): a quad over the screen wherever its node stands, for the owner of the
## camera to add once (BoutViewer); without it the redraws and the blends draw over the opaque scene's depth.
static func reset_pass() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	mi.mesh = q
	mi.extra_cull_margin = 16384.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sh := Shader.new()
	sh.code = RESET_SHADER
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.render_priority = RESET_PRIORITY
	mi.material_override = sm
	return mi


## The texture of an untextured material (tools/sc3_gltf.py `_materials`' `<prefix>_state_<pos>`, docs/formats/model.md 2.2
## "Untextured draws": TME off, the GS takes the vertex colour and alpha as they are): one white texel, so `t` is 1.
static func white() -> ImageTexture:
	if _white == null:
		var im := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		im.fill(Color.WHITE)
		_white = ImageTexture.create_from_image(im)
	return _white


## A model's place in buffer set 0 counted from the end: P1's weapon 4, P2's weapon 3, P1's body 2, P2's body 1.
static func order(body: bool, side: int) -> int:
	return (0 if body else 2) + 2 - side


## The render priority of a layer (a material drawn in the transparent pass) of draw stream section `section` (the material's
## light op's `section`, tools/sc3_gltf.py `light_keys`), of the body (else the weapon) of side `side` (0 = P1).
static func priority(section: int, body: bool, side: int) -> int:
	if section == 0:
		return SECTION0_PRIORITY - 2 * (order(body, side) - 1)
	if section == TABLE_SECTION:
		return TABLE_PRIORITY
	return LATE_PRIORITY + (2 if body else 0) + side


## The render priority of a model's REDRAW passes (SET0 redraw): just before its section-0 blends, after the models before it.
static func redraw_priority(body: bool, side: int) -> int:
	return priority(0, body, side) - 1


## The kind of a glb material (tools/sc3_gltf.py `gs_material_params`): the GS blend its name's suffix says, else what the importer
## made of its glTF alphaMode (MASK: alpha scissor, BLEND: alpha with a depth pre-pass).
static func kind_of(mat: BaseMaterial3D) -> int:
	for suffix in SUFFIXES:
		if mat.resource_name.contains(suffix):
			return SUFFIXES[suffix]
	match mat.transparency:
		BaseMaterial3D.TRANSPARENCY_DISABLED:
			return OPAQUE
		BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			return MASK
	return BLEND


## Give a glb material of a GS blend (`kind_of` ADD / SUB / MUL / OVER) Godot's blend mode (`BLEND_MODES`) and plain alpha: the glTF
## importer uses ALPHA_DEPTH_PRE_PASS for BLEND, which draws texels with alpha 1 in the opaque pass (an additive texture, black
## RGB and full alpha, became a black box).  False, and the material untouched, for the other kinds.
static func gs_blend(mat: BaseMaterial3D) -> bool:
	var kind := kind_of(mat)
	if not BLEND_MODES.has(kind):
		return false
	mat.blend_mode = BLEND_MODES[kind]
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return true


## True for a material whose micro-program drops the triangles facing away from the camera (`culled` of extras.sc3_light, set by
## tools/a5_parse.culled_program from bit 31 of the run-time program table's word: table 1's programs 0 / 1 / 6 / 7, table 3's
## 0 .. 5, model.md 2.2 "Back-face culling"); the others draw both sides.  Its back faces are the glb's
## (tools/a5_parse.strip_triangles' winding) back faces.
static func culled(op: Dictionary) -> bool:
	return bool(op.get("culled", false))


## Give every surface of `root` whose material is in `ops` (extras.sc3_light.materials) the lit shader, its layers the render
## priority of their section (`priority`) for the fighter of side `side` (0 = P1), its section-0 blends their mark pass and its
## opaque and alpha-tested section-0 surfaces their redraw pass (`next_pass`, SET0 redraw), the mip-mapped ones their game levels
## (StageMips.apply_ops); returns the count.
func bind(root: Node, ops: Dictionary, side := 0) -> int:
	StageMips.apply_ops(root, ops)
	var made := {}
	_bind(root, ops, made, side, {})
	return made.size()


func _bind(node: Node, ops: Dictionary, made: Dictionary, side: int, uv: Dictionary) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.mesh:
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or not ops.has(mat.resource_name):
				continue
			var at := point_of(mi)
			var key := [mat, at]
			if not made.has(key):
				var kind := kind_of(mat)
				var op: Dictionary = ops[mat.resource_name]
				var section := int(op.get("section", 0))
				var sm := _material(mat, shader(kind, culled(op), section != 0, DRAW, section == TABLE_SECTION), kind, at, op)
				if kind != OPAQUE and kind != MASK:
					sm.render_priority = priority(section, at == AT_BODY, side)
				made[key] = sm
				SkinNormals.give(mi, s, sm)
				mats.append({sm = sm, op = op, at = at, kind = kind, role = DRAW})
				var passes := [sm]
				for pass_kind: int in passes_of(kind, section):
					var extra := _material(mat, shader(kind, culled(op), false, pass_kind), kind, at, op)
					if pass_kind != EARLY_Z:
						extra.render_priority = MARK_PRIORITY if pass_kind == MARK else redraw_priority(at == AT_BODY, side)
					(passes.back() as ShaderMaterial).next_pass = extra
					passes.append(extra)
					SkinNormals.give(mi, s, extra)
					mats.append({sm = extra, op = op, at = at, kind = kind, role = pass_kind})
				if op.has("uv"):
					_animate(uv, mat.resource_name, op.uv, passes)
				if op.has("flicker"):
					_flicker(op.flicker, passes)
			if billboard(ops[mat.resource_name]):
				fit_billboard(mi, s)
			mi.set_surface_override_material(s, made[key])
	for c in node.get_children():
		_bind(c, ops, made, side, uv)


## The passes that follow the draw of a surface of `kind` in the draw section `section` (`next_pass`, SET0 redraw).
static func passes_of(kind: int, section: int) -> Array:
	if section != 0:
		return []
	return [MARK, EARLY_Z] if kind == BLEND else [REDRAW] if kind in [OPAQUE, MASK] else []


## The op-8 animation `a` (`extras.sc3_light` `uv`: mode, cols, its floats, the UV scale) of the material `name` moving `sms`:
## one animation per material (its draws' op 8 commands are equal, so they step alike).
func _animate(by_name: Dictionary, name: String, a: Dictionary, sms: Array) -> void:
	if not by_name.has(name):
		by_name[name] = {mode = int(a.mode), cols = int(a.cols), v = PackedFloat32Array(a.values),
				scale = Vector2(a.scale[0], a.scale[1]), sms = []}
		anims.append(by_name[name])
	by_name[name].sms.append_array(sms)


## The flickering weight `r` (`extras.sc3_light` `flicker`: a, b, t of record 6) of a node scaling the vertex alphas of `sms`.
func _flicker(r: Dictionary, sms: Array) -> void:
	flickers.append({a = float(r.a), b = float(r.b), t = float(r.t), sms = sms.map(func(m: Material) -> Array:
			return [m, float((m as ShaderMaterial).get_shader_parameter("vertex_alpha_scale"))])})


## One drawn frame of the materials' own animations: the op-8 UV animations and the flickering weights.
func step(dt: float) -> void:
	step_uv(dt)
	step_flicker(dt)


## The flickering node weights (docs/formats/model.md 3.2 "Modifier programs": the program (3, k), weight = min(2, channel k), of
## the model's animation record 6, StageAnim.flicker): the frame draws the record's value at its time, then the time steps.  The
## weight scales the vertex alphas of the node's draws (0x70001be0).  Regression: they were drawn at 1.
func step_flicker(dt: float) -> void:
	for f in flickers:
		var w := minf(StageAnim.PROG_WEIGHT_START, StageAnim.flicker(f.a, f.b, f.t))
		f.t = StageAnim.flicker_time(f.t, dt)
		for s in f.sms:
			(s[0] as ShaderMaterial).set_shader_parameter("vertex_alpha_scale", s[1] * w)


## One drawn frame of the op-8 UV animations (FUN_00108bc8 as the draw list walks it: the draws take this frame's offset, then
## the floats step by dt, StageTex.uv_step): each animated material's `uv_offset` = the offset x its UV scale.
func step_uv(dt: float) -> void:
	for a in anims:
		var v: PackedFloat32Array = a.v
		var off: Vector2 = StageTex.uv_step(a.mode, a.cols, v, dt) * a.scale
		a.v = v
		for m: ShaderMaterial in a.sms:
			m.set_shader_parameter("uv_offset", off)


static func _material(mat: BaseMaterial3D, sh: Shader, kind: int, at: int, op: Dictionary) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter("tex", mat.albedo_texture if mat.albedo_texture else white())
	sm.set_shader_parameter("alpha_scale", float(op.get("alpha_scale", 1.0)))
	sm.set_shader_parameter("colour_scale", float(op.get("colour_scale", 1.0)))
	sm.set_shader_parameter("vertex_alpha_scale", float(op.get("vertex_alpha_scale", 1.0)))
	sm.set_shader_parameter("mip", StageMips.of(mat))
	sm.set_shader_parameter("clamp_max", CLAMP)
	sm.set_shader_parameter("cutoff", alpha_cutoff(op))
	sm.set_shader_parameter("spec_at_node", at == AT_NODE)
	sm.set_shader_parameter("billboard", billboard(op))
	return sm


## The alpha test of a draw as the shader's `cutoff` on a = As / 128: the GS draws the pixels of As > the op's `above` (extras.sc3_light,
## tools/sc3_gltf.py `light_keys`: TEST_1 0x5002d, ATST GREATER, AREF 2, AFAIL KEEP: neither the colour nor the z of the others)
## with the whole number As = At x Av >> 7, so those of a >= (above + 1) / 128; 0 (every pixel) for a draw without a test.
## The glb's alphaCutoff is the same value, for Godot's own alpha-tested materials (`unlit`); a glTF BLEND holds none.  Regression:
## the shader took the glb's, then above / 128, so the texels at 2 themselves were drawn, and a blend's test was lost.
static func alpha_cutoff(op: Dictionary) -> float:
	return (int(op.above) + 1) / float(StageGlow.FULL_ALPHA) if op.has("above") else 0.0


## True for a material of a billboard node's draws (extras.sc3_light's `billboard`, tools/sc3_gltf.py `light_keys`: the modifier
## op 0xc0, BILLBOARD_GLSL).
static func billboard(op: Dictionary) -> bool:
	return bool(op.get("billboard", false))


## Widen `mi`'s cull margin to the reach of its billboard surface `s` (`billboard_reach`).
static func fit_billboard(mi: MeshInstance3D, s: int) -> void:
	mi.extra_cull_margin = maxf(mi.extra_cull_margin, billboard_reach(mi.mesh, s))


## The farthest a billboard surface's vertices lie from their node's origin (their CUSTOM0.xyz), 0 for another surface: the
## instance's cull margin, since its box holds the origins alone (every vertex of the surface stands there in the mesh).
static func billboard_reach(mesh: Mesh, s: int) -> float:
	var own: Variant = mesh.surface_get_arrays(s)[Mesh.ARRAY_CUSTOM0]
	if not own is PackedFloat32Array:
		return 0.0
	var reach := 0.0
	var f: PackedFloat32Array = own
	for i in range(0, f.size() - 3, 4):
		reach = maxf(reach, Vector3(f[i], f[i + 1], f[i + 2]).length())
	return reach


## Where a mesh's half vector is taken (AT_BODY ..): WeaponAttach marks the weapon's meshes, the rigid ones hang on a
## BoneAttachment3D at their bone (the weapon glb's parts have no transform of their own).  A blended layer (DrawLayers) is its
## mesh node's: the weapon's layers take the weapon's point and priority.
static func point_of(mi: MeshInstance3D) -> int:
	var src := DrawLayers.source_of(mi)
	if not src.has_meta(WeaponAttach.PART):
		return AT_BODY
	return AT_NODE if src.get_parent() is BoneAttachment3D else AT_WEAPON


## This frame's block (StageLights.block of the fighter's channel) and brightness into every bound material, with the body's
## point (its slot 1, the body node) and the weapon's (buki_1) for the half vectors (program 2's alone read it, a rigid part's
## its own node); the mark passes take `background`'s colours (none: bg_on false).  The constants are computed once per op and a
## material takes those that changed: a changed uniform makes the renderer write the material's whole buffer again.
func update(block: Dictionary, bright: float, body: Vector3, weapon: Vector3) -> void:
	if _grouped != mats.size():
		_group()
	for g: Dictionary in _groups:
		var k := constants(g.op, block, bright)
		var held: Dictionary = g.held
		for p: String in k:
			var v: Variant = k[p]
			if held.get(p) != v:
				held[p] = v
				for sm: ShaderMaterial in g.sms:
					sm.set_shader_parameter(p, v)
	for at in 2:
		var point := weapon if at == 1 else body
		if point != _points_held[at]:
			_points_held[at] = point
			for sm: ShaderMaterial in _pointed[at]:
				sm.set_shader_parameter("spec_point", point)
	if not _marks.is_empty():
		var bg := background.uniforms() if background else {bg_on = false}
		for sm: ShaderMaterial in _marks:
			for p in bg:
				sm.set_shader_parameter(p, bg[p])


## `mats` as `update` walks them.
func _group() -> void:
	_grouped = mats.size()
	_groups = []
	_pointed = [[], []]
	_points_held = [Vector3.INF, Vector3.INF]
	_marks = []
	var of := {}
	for m: Dictionary in mats:
		if not of.has(m.op):
			of[m.op] = {op = m.op, sms = [], held = {}}
			_groups.append(of[m.op])
		(of[m.op].sms as Array).append(m.sm)
		if lighting(int(m.op.get("program", 1))) == 2 and m.at != AT_NODE:
			(_pointed[1 if m.at == AT_WEAPON else 0] as Array).append(m.sm)
		if m.role in [MARK, EARLY_Z]:
			_marks.append(m.sm)


static func _v3(a: Variant, fallback: Vector3) -> Vector3:
	return Vector3(a[0], a[1], a[2]) if a != null else fallback


static func _c3(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


## FUN_00109100 for one material: the shader's uniforms from the op 0x0b constants `op`, the block and the brightness.
static func constants(op: Dictionary, block: Dictionary, bright: float) -> Dictionary:
	var mode: int = op.get("mode", 0)
	var k := DOUBLE if mode & 1 else 1.0
	var amb := _v3(op.get("ambient"), Vector3.ZERO)
	if mode & 2 == 0:
		amb += _c3(block.ambient)
	amb = Vector3(minf(amb.x, 1.0), minf(amb.y, 1.0), minf(amb.z, 1.0)) * k * clampf(bright, 0.0, 1.0)
	var diff := _v3(op.get("diffuse"), Vector3.ONE) * k
	var cols := PackedVector3Array()
	var dirs := PackedVector3Array()
	for i in 4:
		cols.append(_c3(block.cols[i + 1]) * diff)
		dirs.append(block.dirs[i + 1])
	var sp: Variant = op.get("spec")
	var words := Vector4.ZERO
	var last := 0.0
	var scol := Vector3.ZERO
	if sp != null:
		words = Vector4(sp[3], sp[4], sp[5], sp[6])
		last = sp[7]
		scol = _c3(block.cols[0]) * Vector3(sp[0], sp[1], sp[2]) * k
	return {program = lighting(int(op.get("program", 1))), ambient = amb, colours = cols, dirs = dirs, spec_colour = scol,
			spec_base = block.dirs[0], spec_words = words, spec_last = last}


## The lighting of VU1 program `program` (0, 1 or 2; 3, the env pass, is not a lit material's): the fog-less copies 6..11 light
## as 0..5 (A10 set A: 387 / 86 / 855 do 329 / 27 / 792's sums without the fog clamp of vf15), UV_PROGRAM as 0.
static func lighting(program: int) -> int:
	var p := program % NO_FOG
	return 0 if p == UV_PROGRAM else p


## FUN_001041f8: program 2's highlight direction, the half vector of the specular direction `s` (block +0x00, used as it is)
## and the direction from the model's point `p` to the eye; `s` itself when the two are opposite.
static func half_vector(s: Vector3, eye: Vector3, p: Vector3) -> Vector3:
	var e := (eye - p).normalized()
	if e == -s:
		return s
	return (e + s).normalized()


## The shader's vertex colour on the CPU (tests): `k` from constants(), world normal `n`, packet colour `vcol` (1 = 128), the
## eye and the model's point of the half vector (program 2).
static func vertex_colour(k: Dictionary, n: Vector3, vcol: Vector3, eye := Vector3.ZERO, point := Vector3.ZERO) -> Vector3:
	var l: Vector3 = k.ambient
	if k.program == 0:
		return vcol * l
	var lights := 3 if k.program == 2 else 4
	for i in lights:
		l += (k.colours[i] as Vector3) * maxf(0.0, n.dot(k.dirs[i]))
	var c := vcol * l
	if k.program == 2:
		var w: Vector4 = k.spec_words
		var d := n.dot(half_vector(k.spec_base, eye, point))
		var s := maxf(0.0, d + w.x) * w.w + minf(maxf(0.0, d + w.y) * float(k.spec_last), w.z)
		c += (k.spec_colour as Vector3) * s
	return Vector3(minf(c.x, CLAMP), minf(c.y, CLAMP), minf(c.z, CLAMP))


## The GS colour of a texel `tex` (gamma-encoded, 0..1) under the vertex colour `c` (1 = 128): (tex x c) >> 7, clamped at 255.
static func gs_modulate(tex: Vector3, c: Vector3) -> Vector3:
	var m := tex * c
	return Vector3(minf(m.x, 1.0), minf(m.y, 1.0), minf(m.z, 1.0))


## FUN_00115d70: the brightness the fighters' draw queues for channel `ch` (render-context entry 8, clamped 0..1 there):
## (0.5 + 0.5 sin(+0x10c / 2 - 1/4)) x +0x8c x +0xcc of the evaluator (sin in turns).
static func brightness(ev: PackedByteArray, ch: int) -> float:
	var f := ev.decode_float(0x10c + 4 * ch)
	return (sin((f * 0.5 - 0.25) * TAU) * 0.5 + 0.5) * ev.decode_float(0x8c + 4 * ch) * ev.decode_float(0xcc + 4 * ch)
