#!/usr/bin/env python3
"""SC3 assets -> glTF 2.0 binary (.glb): fighters (skinned + armour + weapon), weapons, motion packs, stages.

Coordinate frames (docs/formats/animation.md 5, root-a4.md):
  * world / stage: Y up, metres (a4 geometry is world space, 1 unit ~ 1 m);
  * fighter: node `root_motion` carries the animated root slot (translation in world, yaw about +Y); the body frame is
    already Y up (animation.md 5: feet on the floor for 93 % of the sampled frames), so node `body` has no rotation and
    the bone nodes hang below it.
Skinning is exact (model.md 5.4): joints = all named bones, inverse bind = the recovered authoring pose (`a5_parse.bind_pose`).
Rigid packets (armour pieces) are bound to their node's bone (`a5_parse.node_record`).
Helper bones (model.md 5.3, kinds 4/5/7/9) follow engine rules of the body pose; the motion files carry them as baked tracks.
Weapons (model.md 5.5, animation.md 2.2): the WEAP kind-1 bones (`buki_1`..`buki_9` = extra bones 21..29) are joints below
`body` with the fighter's weapon scale (`a5_parse.weapon_scale`); every clip names their parent bone in its header and stores their local transform in slots 25+2k/26+2k, so the motion
files carry their body-relative transform as baked tracks (clips with parent bytes -2 / -3 take the fighter's weapon layer,
a5/0000 chunk 9 (animation.md 2.4), when the converter passes it; otherwise, and for -1, the most common placement of the pack, the export's own choice).
The fighter file holds the body only; its `extras.sc3_mount` (`weapon_mount`) says where a weapon goes: the rest of `te_r` / `te_l`
(`buki_1` sits in `te_r`, the others in `te_l`), the weapon scale and the number the engine numbers the weapon's springs from.
A weapon is a file of its own (`weapon_gltf`, one per WEAP package, the game's WPNMDL task): its bones, rigid parts, skinned part
(in the weapon's bind pose, on its own skin), springs, mechanisms, hit shapes, sound bank, hand IK mode and materials' env / light
tables ride on `extras.sc3_weapon`; remake/engine/weapon_attach.gd puts it on a fighter at load time (model.md 5.5, 5.6, 5.9).
Stages have one child node per draw node (`node_NNNN`, geometry at the node's rest matrix) and carry on the root node the node
streams, stage animation, modifier programs and occluder quads as `extras.sc3_stage_anim` (stage-geometry.md 3.2), the wind object
of their node records (`a4_parse.stage_wind`) as `extras.sc3_wind`, the light table (a4 chunk 2, root-a4.md 4.1) as
`extras.sc3_lights`, the VU1 lighting states of the draws (stage-geometry.md 4.2, indexed by TEXCOORD_1.x) as `extras.sc3_light`,
the ring-edge level of every collision triangle (attribute nibble 24..27 of its first vertex) as `extras.sc3_ring_levels`
(model.md 5.6) and, when the converter passes them, the stage intro's camera track (a4 slot K + 1, stage-geometry.md 7) as it is,
base64, as `extras.sc3_intro_track` and the panorama's (slot K + 3, director mode 0xd: the ranking screen's backdrop, docs/03 2.4)
as `extras.sc3_panorama_track`.

The common effect texture set (a2/0000) becomes `extras.sc3_fx_pack` of an otherwise empty file (`fx_pack_gltf`,
motion-commands.md 5: the weapon trails of commands 1000 / 1024 draw its sprites 14..24).

Motion files reuse the fighter's node tree (same names, no meshes), so their animations apply to any fighter scene that
shares the skeleton (the viewer copies them; tracks address `root_motion` and bone names).

Usage:
  python3 -I tools/sc3_gltf.py fighter <a5 CHAR file> <out.glb>
  python3 -I tools/sc3_gltf.py weapon  <a5 WEAP file> <out.glb>
  python3 -I tools/sc3_gltf.py motions <a5 KH11 file> <a5 CHAR file (skeleton)> [<a5/0000> <fighter id>] <out.glb>
                              (a5/0000 and the fighter id: the weapon layer and extras.sc3_kh11 for the motion-script VM)
      (with a5/0000 and the fighter id the weapons of clips with parent bytes -2 / -3 follow the fighter's weapon layer)
  python3 -I tools/sc3_gltf.py stage   <a4 stage file> <out.glb>
  python3 -I tools/sc3_gltf.py fx      <a2/0000> <out.glb>
"""
import base64
import collections
import colorsys
import io
import os
import struct
import sys
from collections.abc import Iterable
from typing import Any

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a2_gstx  # noqa: E402
import a4_parse  # noqa: E402
import a5_parse as a5  # noqa: E402
import se_export  # noqa: E402
from chunks import split  # noqa: E402
from gltf import Gltf, limit_influences  # noqa: E402

FPS = 59.94                                  # one motion frame per field (animation.md 2)
WEAPON_REST_HANDS = (7, 11)                  # fighter-file rest of buki_1 / the other weapon bones: te_r / te_l [H]
BODY_BONES = 21                              # bones 0..20 = rotation slots 2..22
RING_KEEP = 15                             # ring-edge level nibble: keep the previous level
WEAPON_KIND = 1                              # WEAP bones placed by the clips (extra bones 21..29)
FX_PALETTE_SPRITES = (14, 15, 16, 25)        # a2/0000 sprites on the trails' CLUT block (14..16 trails, 25 a ring): CBP + palette
FX_PALETTES = 14                             # palettes 0..13 (the per-character table 0x439ea0)


def png_bytes(rgba):
    from PIL import Image
    b = io.BytesIO()
    Image.fromarray(rgba, 'RGBA').save(b, 'PNG', optimize=False)
    return b.getvalue()


NO_NUMBER = 1e6                      # a vertex normal this long is one of `a5_parse.vu_numbers`' made ones


def orient_triangles(pos, nrm, tris):
    """Counter-clockwise (glTF front) winding: flip every triangle whose geometric normal disagrees with the mean of its
    vertex normals.  The GS strips alternate the winding and their overall sense differs between strips, so the
    `strip_triangles` order alone leaves part of a mesh inside out (dark facets with double-sided lighting).  A normal of no
    number (`a5_parse.vu_numbers`) has no say."""
    if not len(tris):
        return tris
    nrm = np.where(np.abs(nrm).max(axis=1, keepdims=True) < NO_NUMBER, nrm, 0.0)
    a, b, c = pos[tris[:, 0]], pos[tris[:, 1]], pos[tris[:, 2]]
    face = np.cross(b - a, c - a)
    vn = nrm[tris[:, 0]] + nrm[tris[:, 1]] + nrm[tris[:, 2]]
    flip = np.einsum('ij,ij->i', face, vn) < 0
    out = tris.copy()
    out[flip, 1], out[flip, 2] = tris[flip, 2], tris[flip, 1]
    return out


def packet_triangles(entry, pk):
    """A fighter or weapon packet's triangles and whether they are wound already (model.md 2.2 "Back-face culling"): a draw whose
    micro-program culls the back faces (`a5_parse.culled_program`) keeps that program's order (`a5_parse.vu_strip_triangles`: the
    side it draws is the front), the others take the strip order, which `orient_triangles` turns by the vertex normals."""
    adc = pk['adc'] if 'adc' in pk else [v['adc'] for v in pk['verts']]
    if a5.culled_program(a5.program_arg(entry)):
        return a5.vu_strip_triangles(adc, pk['flip']), True
    return a5.strip_triangles(adc), False


def billboard_packet(local, nrm, tris, wound, origin):
    """A rigid packet of a billboard node (`a5_parse.is_billboard`, the modifier op 0xc0, model.md 3.2) as the runtime draws it:
    every vertex at the node's origin `origin` (its bone's origin in the mesh's frame: the skin or the bone attachment moves it
    with the bone), the packet's own position in the node's frame `local` as the custom channel (x, y, z, 0), from which
    remake/engine/fighter_light.gd's vertex shader places it under the basis that faces the camera (`BILLBOARD_GLSL`).  The
    triangles are wound on the packet's own positions first (`orient_triangles` cannot on the collapsed ones).  Returns (pos,
    tris, wound, custom) for `_Batches.add`."""
    local = np.asarray(local, float).reshape(-1, 3)
    tris = np.asarray(tris, int).reshape(-1, 3)
    if not wound:
        tris = orient_triangles(local, np.asarray(nrm, float).reshape(-1, 3), tris)
    custom = np.zeros((len(local), 4))
    custom[:, :3] = local
    return np.tile(np.asarray(origin, float), (len(local), 1)), tris, True, custom


def skin_channels(nrm: np.ndarray, joints: np.ndarray, weights: np.ndarray) -> dict[str, np.ndarray]:
    """The influences and the bind-pose normal of skinned vertices as texture coordinates (Godot's CUSTOM0 .. CUSTOM2), from which the
    lit shaders sum the game's normal, sum(w_b R_b n), as long as it is (model.md 5.4; remake/engine/skin_normals.gd): Godot's own
    skinning normalises it and hides the influences from the shaders.  TEXCOORD_2 / 3: the normal, 1; TEXCOORD_4 / 5: up to four
    influences, 2 x joint + weight each (0: none); TEXCOORD_6 / 7: the other four, only where a vertex has them."""
    own = np.hstack([nrm, np.ones((len(nrm), 1))])
    packed = np.where(weights > 0, 2.0 * joints + weights, 0.0)
    out = dict(TEXCOORD_2=own[:, :2], TEXCOORD_3=own[:, 2:], TEXCOORD_4=packed[:, :2], TEXCOORD_5=packed[:, 2:4])
    if packed[:, 4:].any():
        out.update(TEXCOORD_6=packed[:, 4:6], TEXCOORD_7=packed[:, 6:])
    return out


def normal_materials(g, mats: dict[Any, int], lit: dict[str, dict[str, Any]], env: list[dict[str, Any]]) -> set[int]:
    """The materials (indices) of a model's draws whose micro-program reads the normal: the lit ones of programs 1 and 2 (6 .. 11
    are their fog-less copies) and the env passes `env`."""
    names = {k for k, op in lit.items() if op['program'] % a5.PROGRAM_NO_FOG in (1, 2)} | {e['material'] for e in env}
    return {mi for mi in mats.values() if g.j['materials'][mi]['name'] in names}


class _Batches:
    """Per-material vertex/index accumulation.  `in_order`: the primitives follow the first use of their key (the draw order of
    a stage node, a fighter or a weapon, which decides how their blended layers stack, `layer_keys`), else the keys sorted."""

    def __init__(self, skinned, in_order=False):
        self.skinned = skinned
        self.in_order = in_order
        self.data = {}

    def keys(self):
        return list(self.data) if self.in_order else sorted(self.data, key=str)

    def add(self, key, pos, nrm, uv, tris, joints=None, weights=None, col=None, uv2=None, wound=False, custom=None):
        """`custom` (N x 4 per channel): the billboard packets' own positions (`billboard_packet`) or a stage node's rest matrix
        (`rest_channels`), written as TEXCOORD_2 / TEXCOORD_3 .. (Godot's CUSTOM0 ..); a key's draws all have it or none."""
        d = self.data.setdefault(key, dict(pos=[], nrm=[], uv=[], tris=[], joints=[], weights=[], col=[], uv2=[], custom=[], n=0))
        if custom is not None:
            d['custom'].append(np.asarray(custom, float).reshape(len(pos), -1))
        base = d['n']
        d['pos'].append(np.asarray(pos, float).reshape(-1, 3))
        d['nrm'].append(np.asarray(nrm, float).reshape(-1, 3))
        d['uv'].append(np.asarray(uv, float).reshape(-1, 2))
        if self.skinned:
            d['joints'].append(np.asarray(joints).reshape(-1, 8))
            d['weights'].append(np.asarray(weights, float).reshape(-1, 8))
        if col is not None:
            d['col'].append(np.asarray(col, float).reshape(-1, 4))
        if uv2 is not None:
            d['uv2'].append(np.asarray(uv2, float).reshape(-1, 2))
        if len(tris):
            t = np.asarray(tris, int).reshape(-1, 3)
            d['tris'].append((t if wound else orient_triangles(d['pos'][-1], d['nrm'][-1], t)) + base)
        d['n'] += len(d['pos'][-1])

    def primitives(self, materials, normals=frozenset()):
        """`normals`: the materials (indices) whose skinned vertices carry `skin_channels` (`normal_materials`)."""
        out = []
        for key in self.keys():
            d = self.data[key]
            if not d['tris']:
                continue
            raw = np.concatenate(d['nrm'])
            nrm, _ = unit_vectors(raw)
            attrs = {'POSITION': np.concatenate(d['pos']), 'NORMAL': nrm, 'TEXCOORD_0': np.concatenate(d['uv'])}
            if self.skinned:
                J = np.concatenate(d['joints'])
                W = np.concatenate(d['weights'])
                attrs.update(JOINTS_0=J[:, :4], WEIGHTS_0=W[:, :4], JOINTS_1=J[:, 4:], WEIGHTS_1=W[:, 4:])
                if materials.get(key) in normals:
                    attrs.update(skin_channels(raw, J, W))
            if d['col'] and len(d['col']) == len(d['pos']):
                attrs['COLOR_0'] = np.concatenate(d['col'])
            if d['uv2'] and len(d['uv2']) == len(d['pos']):
                attrs['TEXCOORD_1'] = np.concatenate(d['uv2'])
            if d['custom']:
                if len(d['custom']) != len(d['pos']):
                    raise ValueError('batch %r mixes draws with and without custom channels' % (key,))
                C = np.concatenate(d['custom'])
                attrs.update({'TEXCOORD_%d' % (2 + i): C[:, 2 * i:2 * i + 2] for i in range(C.shape[1] // 2)})
            out.append(dict(attributes=attrs, indices=np.concatenate(d['tris']), material=materials.get(key)))
        return out


def _colour_parts(batches: Iterable[_Batches], mats: dict[Any, int], skip: set[int]) -> dict[int, list[np.ndarray]]:
    """{material index: its vertex colour arrays}, the batches' own, but for the materials of `skip`."""
    parts: dict[int, list[np.ndarray]] = collections.defaultdict(list)
    for b in batches:
        for key, d in b.data.items():
            mi = mats.get(key)
            if mi is not None and mi not in skip:
                parts[mi] += d['col']
    return parts


def scale_bright_colours(batches: Iterable[_Batches], mats: dict[Any, int], skip: set[int]) -> dict[int, float]:
    """Divide the vertex colours of every material that has one above 1 by their maximum, in place: Godot's import stores COLOR_0 in
    8 bits, clips it at 1 and drops the fraction of a step, so the quotients are rounded to whole steps here (of a maximum up to 2
    one step is about one unit of the GS's colour, 128 = 1).  Returns
    {material index: maximum}, which the runtime multiplies back (extras.sc3_stage_tex.colour_scales; `scale_lit_colours`).  `skip`: the env passes'
    materials, which draw no vertex colour."""
    parts = _colour_parts(batches, mats, skip)
    scales = {mi: float(max(c[:, :3].max(initial=0.0) for c in cols)) for mi, cols in parts.items() if cols}
    scales = {mi: s for mi, s in scales.items() if s > 1.0}
    for mi, s in scales.items():
        for c in parts[mi]:
            c[:, :3] = np.round(c[:, :3] / s * 255) / 255
    return scales


def scale_bright_alphas(batches: Iterable[_Batches], mats: dict[Any, int], skip: set[int]) -> dict[int, float]:
    """`scale_bright_colours` for the vertex alphas: the divisor is 255 / a whole number of steps, at least the maximum, so an alpha
    of 1 comes back exactly (an opaque vertex of a blended layer stays opaque)."""
    parts = _colour_parts(batches, mats, skip)
    top = {mi: float(max(c[:, 3].max(initial=0.0) for c in cols)) for mi, cols in parts.items() if cols}
    scales = {mi: 255.0 / np.floor(255.0 / s) for mi, s in top.items() if s > 1.0}
    for mi, s in scales.items():
        for c in parts[mi]:
            c[:, 3] = np.round(c[:, 3] / s * 255) / 255
    return {mi: float(s) for mi, s in scales.items()}


def scale_lit_colours(g, batches: Iterable[_Batches], mats: dict[Any, int], lit: dict[str, dict]) -> None:
    """`scale_bright_colours` and `scale_bright_alphas` of a fighter or weapon: the factors go to the material's constants in `lit`
    (extras.sc3_light, by name, `light_keys`) as `colour_scale` and `vertex_alpha_scale` (FighterLight).  The materials without
    constants are the env passes'."""
    batches = list(batches)
    name = [m['name'] for m in g.j['materials']]
    skip = {i for i, n in enumerate(name) if n not in lit}
    for key, scales in (('colour_scale', scale_bright_colours(batches, mats, skip)),
                        ('vertex_alpha_scale', scale_bright_alphas(batches, mats, skip))):
        for mi, s in scales.items():
            lit[name[mi]][key] = s


def gs_rgba(rgba, mode):
    """Texture pixels as the material of a GS blend `mode` (`a4_parse.blend_state`) samples them: for Cd*As the RGB is replaced by
    the alpha (the GS ignores Cs there, while Godot's MUL blend is src.rgb * dst.rgb)."""
    if mode == 'mul':
        rgba = rgba.copy()
        rgba[..., :3] = rgba[..., 3:4]
        rgba[..., 3] = 255
    return rgba


def gs_material_params(mode, ref):
    """(glTF alphaMode, material-name suffix, alphaCutoff) of a descriptor's GS state, `a4_parse.blend_state`'s (mode, ref):
    Cs -> OPAQUE (MASK from ref on when the alpha test is on), (Cs-Cd)*As+Cd -> BLEND, Cs*As+Cd / Cd-Cs*As / Cd*As / Cs+Cd*As -> BLEND +
    suffix `__add` / `__sub` / `__mul` / `__over`, which glTF cannot express (remake/viewer/viewer.gd `apply_gs_blend` and remake/engine/fighter_light.gd map the
    suffix to Godot's blend modes)."""
    alpha = ('MASK' if ref is not None else 'OPAQUE') if mode == 'opaque' else 'BLEND'
    return alpha, '' if mode in ('opaque', 'blend') else '__' + mode, ref if ref is not None else 0.5


def mip_extras(tex1, levels):
    """A mip-mapped texture's entry for the runtime (remake/engine/stage_mips.gd `StageMips`): TEX1's LOD fields K (`lod_bias`),
    LCM, MMIN and L (`lod_mode`) and `levels`, its levels 1 .. MXL as the material samples them (rgba), as base64 PNGs
    (model.md 2.2 "Texture filter")."""
    lcm, mmin, shift = a2_gstx.lod_mode(tex1)
    return dict(k=a2_gstx.lod_bias(tex1), lcm=lcm, mmin=mmin, l=shift,
                levels=[base64.b64encode(png_bytes(lv)).decode('ascii') for lv in levels])


GS_ALPHA_C = 4                             # ALPHA_1 bits 4..5: C, the blend's factor (0 As, 1 Ad, 2 FIX)
GS_C_AS, GS_C_AD = 0, 1                    # ALPHA_1 field C: the source / the destination alpha
WIDE_ALPHA_SCALE = 255 / 128               # a wide texture's glb alpha (the GS's byte / 255) -> As in units of 0x80


def wide_alpha(t: dict[str, Any]) -> bool:
    """A texture whose texels go above the full alpha 0x80 and whose descriptor blends by them (ALPHA_1's C = As): the GS's
    As = At x Av >> 7 reaches 1.99 there, which the 0x80 -> 255 scaling of `a2_gstx.decode_texture` clips at 1.  Of the a5
    models' ordinary draws only Night Terror's additive wing flames (a5/0592 .. 0597 0x690) are such (model.md 2.2 "As above
    1"); the env passes' sphere maps above 0x80 get the GS's byte from `env_materials` when their blend reads As (`env_blend`).
    Of the stages 17 have some (`stage_rgba`), the Cd x As ones among them, which brighten the frame there."""
    mode = a4_parse.blend_state(t.get('alpha'), t.get('test'))[0]
    if mode not in ('blend', 'add', 'sub', 'mul', 'over') or t.get('raw_alpha') is None or (t['alpha'] >> GS_ALPHA_C) & 3 != GS_C_AS:
        return False
    return max(int(a.max()) for a in [t['raw_alpha'], *(t.get('raw_frames') or [])]) > GS_FULL_ALPHA     # a flip-book's: any frame's


def _with_alpha(rgba: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    """A copy of the pixels `rgba` with the alpha plane `alpha` (a `wide_alpha` texture's GS bytes)."""
    out = rgba.copy()
    out[..., 3] = alpha
    return out


def _materials(g, textures, prefix, states=(), mips=None, wide=None, above=None):
    """descriptor pos -> material index (one material per decoded descriptor: a texture drawn with two GS states has two).  The state
    is the descriptor's own ALPHA_1 / TEST_1 (`a2_gstx.parse` alpha / test, `a4_parse.blend_state`) [C]: the eyebrows, lashes and
    hair edges of the fighters are alpha-blended 64 x 32 .. 128 x 128 textures whose texels are 0 outside the shape, and drawn
    OPAQUE they were solid wedges of the texture's RGB around the eyes.  `states` (`a5_parse.Model.states`): the untextured draws'
    states, a material `<prefix>_state_<pos>` without a texture each (model.md 2.2 "Untextured draws": the vertex colours and
    alphas alone; exported without a material, Godot drew them with its default one, a pale opaque sheet over Siegfried's shins).
    `mips`: filled with descriptor pos -> `mip_extras` of the mip-mapped textures (a5/0086 and 0266 +0x2b10).  The glTF sampler
    follows TEX1 as a stage texture's does (`a2_gstx.samples_mips`): LINEAR for TEX1 0x61, the base level the GS reads, which
    Godot's importer gives the material as `texture_filter` LINEAR (regression: every sampler was
    LINEAR_MIPMAP_LINEAR).  `wide`: filled
    with the positions of the `wide_alpha` textures, whose glb alpha (their levels' too) is the GS's own byte (the runtime
    scales it by WIDE_ALPHA_SCALE, `light_keys`' `alpha_scale`).  `above`: filled with descriptor (or state) pos -> the alpha
    test's threshold (`a4_parse.alpha_write` of TEST_1: the pixels of As > it are drawn) of those whose test drops pixels, blended
    ones too, whose glTF material holds no cutoff (`light_keys`' `above`; an opaque one's alphaCutoff, (above + 1) / 128, is
    the same test)."""
    mats = {}

    def note_test(pos, test):
        n = a4_parse.alpha_write(test)
        if above is not None and n is not None and n >= 0:
            above[pos] = n
    for t in textures:
        if t['rgba'] is None:
            continue
        note_test(t['pos'], t.get('test'))
        mode, ref = a4_parse.blend_state(t.get('alpha'), t.get('test'))
        alpha, suffix, cutoff = gs_material_params(mode, ref)
        name = '%s_tex_%x' % (prefix, t['pos'])
        rgba, levels = t['rgba'], t.get('levels')
        if wide is not None and wide_alpha(t):           # the base and its levels alike: one alpha_scale samples them all
            rgba = _with_alpha(rgba, t['raw_alpha'])
            levels = levels and [_with_alpha(lv, a) for lv, a in zip(levels, t['raw_levels'])]
            wide.add(t['pos'])
        tex = g.texture(png_bytes(gs_rgba(rgba, mode)), name, mips=a2_gstx.samples_mips(t.get('tex1', 0)))
        mats[t['pos']] = g.material(name + suffix, tex, alpha=alpha, cutoff=cutoff)
        if mips is not None and levels:
            mips[t['pos']] = mip_extras(t['tex1'], [gs_rgba(lv, mode) for lv in levels])
    for s in states:
        note_test(s['pos'], s['test'])
        alpha, suffix, cutoff = gs_material_params(*a4_parse.blend_state(s['alpha'], s['test']))
        mats[s['pos']] = g.material('%s_state_%x%s' % (prefix, s['pos'], suffix), None, alpha=alpha, cutoff=cutoff)
    return mats


def _skeleton(g, bones, parent_node, rest=None, hip_scale=None):
    """Bone nodes: bone-table translation + rest rotation (`a5_parse.rest_rotations`, the authoring pose; identity when
    `rest` is None), the same local transforms as `pose_world` uses for bones a clip does not animate. {bone: node}."""
    nodes = {}

    def make(i):
        if i in nodes:
            return nodes[i]
        b = bones[i]
        p = b['parent']
        par = make(p) if p != 0xff and p < len(bones) and bones[p]['valid'] else parent_node
        rot = a5.mat_to_quat(rest[i]) if rest is not None and i in rest else None
        nodes[i] = g.node(b['name'], parent=par, translation=b['t'] if hip_scale is None else a5.bone_translation(b, hip_scale),
                          rotation=rot)
        return nodes[i]
    for i, b in enumerate(bones):
        if b['valid']:
            make(i)
    return nodes


def _fighter_tree(g, bones, name, rest=None, extras=None, wscale=1.0):
    """Node tree root > root_motion > body > bones.  extras: {extra bone index: (name, 4x4 body-relative rest)} = weapon
    joints, direct children of `body` (their parent changes per clip, so the motions bake body-relative transforms); they
    carry the fighter's weapon scale `wscale` (`a5.weapon_scale`; the motions have no scale tracks, so it stays)."""
    root = g.node(name)
    motion = g.node('root_motion', parent=root)
    body = g.node('body', parent=motion)
    nodes = _skeleton(g, bones, body, rest, hip_scale=wscale)     # the toes take the evaluator's default (a5.bone_translation)
    for i, (nm, M) in sorted((extras or {}).items()):
        nodes[i] = g.node(nm, parent=body, translation=M[:3, 3], rotation=a5.mat_to_quat(M[:3, :3]),
                          scale=[wscale] * 3 if wscale != 1.0 else None)
    return root, motion, nodes


def spin_joints(g, model, bnodes):
    """A node per bone and matrix channel that turns draws of a fighter (`a5_parse.draw_spin`: Yoshimitsu's gears): a child of the
    bone, at rest on it, that remake/viewer/fighter_rig.gd turns every drawn frame (extras.sc3_spin).  Returns ({(bone, channel):
    node}, the extras entries [dict(bone = the node's name, speed, angle)], turns)."""
    nodes, out = {}, []
    for d in model.draws:
        spin = a5.draw_spin(model, d)
        if spin is None or d['bone'] not in bnodes or (d['bone'], spin[0]) in nodes:
            continue
        name = '%s_spin%d' % (model.bones[d['bone']]['name'], spin[0])
        nodes[d['bone'], spin[0]] = g.node(name, parent=bnodes[d['bone']])
        out.append(dict(bone=name, **spin[1]))
    return nodes, out


def weapon_model(char_chunks):
    """WEAP model nested in CHAR chunk 9, or None."""
    if len(char_chunks) > 9 and char_chunks[9]:
        wch = split(char_chunks[9])
        if wch and a5.is_model_blob(wch[0]):
            return a5.Model(wch[0])
    return None


def weapon_hit_shapes(wch):
    """The hit shape records of a WEAP package (its chunks `wch`; chunk 1, model.md 7.1) up to and including the terminating
    kind -1, or b'' when it has none.  Whole records only; a table that ends without -1 (on an unknown kind or at the chunk's
    end) gets one, so the reader (FUN_001b8600, remake/engine/hit_shapes.gd) stops there."""
    if len(wch) < 2 or not a5.hitbones(wch[1]):
        return b''
    c, o = bytes(wch[1]), 0
    while o + 4 <= len(c):
        size = a5.HITBONE_SIZES.get(struct.unpack_from('<h', c, o)[0])
        if size is None or o + size > len(c):
            break
        o += size
    if o + 4 <= len(c) and struct.unpack_from('<h', c, o)[0] == -1:
        return c[:o + 4]
    return c[:o] + struct.pack('<hH', -1, 0)


def weapon_joints(w):
    """{extra bone index (21..29): WEAP bone name} of the kind-1 bones of a weapon model."""
    if w is None:
        return {}
    return {b['index']: b['name'] for b in w.bones if b['valid'] and b['kind'] == WEAPON_KIND
            and a5.EXTRA_FIRST <= b['index'] < a5.EXTRA_FIRST + a5.EXTRA_BONES}


def engine_base(char_bones):
    """The engine number the weapon's non-kind-1 bones (springs, mechanics) count from in a fighter that loads a weapon (model.md
    5.5): the kind-1 bones keep their fighter slot (index byte 21..29), the others get base + WEAP index.  The engine numbers them
    ctx+0x18 - 2 + WEAP index (FUN_001ca468) with ctx+0x18 = highest CHAR index + 3 [C: Raphael 0119 KEN1__SWING = 156 + 1 + 1 =
    bone 158 in the emulator capture; Setsuka 0147 ctx+0x18 = 201 = 198 + 3 in RAM]."""
    return max(b['index'] for b in char_bones if b['valid']) + 1


def _hand_rests(bones, rest):
    """Body-relative rest (4x4) of the hand bones the weapon joints sit in, {bone index: matrix} for `WEAPON_REST_HANDS`."""
    W = a5.pose_frames(bones, {}, rest, helpers=False, need=list(WEAPON_REST_HANDS))
    return {bone: W[bone][0] for bone in WEAPON_REST_HANDS}


def weapon_mount(bones, rest, base, wscale) -> dict[str, Any]:
    """Where a weapon goes on this fighter (`extras.sc3_mount`): the body-relative rest of `te_r` (carries `buki_1`) and `te_l`
    (the other kind-1 bones) as translation `t` and quaternion `q`, the weapon scale and the engine number `base` the weapon's
    other bones are numbered from (`engine_base`).  The weapon file (`weapon_gltf`) says what hangs below them."""
    H = _hand_rests(bones, rest)
    hands = {}
    for key, bone in zip('rl', WEAPON_REST_HANDS):
        M = H[bone]
        hands[key] = dict(t=[float(x) for x in M[:3, 3]], q=[float(x) for x in a5.mat_to_quat(M[:3, :3])])
    return dict(base=int(base), scale=float(wscale), hands=hands)


def env_keys(model):
    """Batch keys of a model's draws (model.md 2.2): a texture's descriptor offset, or for an extra pass
    (`a5_parse.is_extra_pass`: a sphere env map blended by its own descriptor's ALPHA_1, `env_blend`; mostly 0x58 = Cs * Ad + Cd
    over the pass before it, whose texture alpha is the gloss mask) ('env', its descriptor, the descriptor of the last ordinary
    draw, its UV scale, whether its micro-program culls the back faces (`a5_parse.culled_program`), its draw stream section
    (model.md 2.2 "Draw sections")).  {draw index: key}."""
    keys, last = {}, None
    for i, d in enumerate(model.draws):
        k = model.texture_index(d['entry'])
        if a5.is_extra_pass(d['entry']):
            keys[i] = ('env', k, last, tuple(a5.desc_scale(model, k, (d['entry'].get('u') or 1.0, d['entry'].get('v') or 1.0))),
                       a5.culled_program(a5.program_arg(d['entry'])), d['section'] or 0)
        else:
            keys[i] = last = k
    return keys


def light_keys(g, model, keys, mats, mips=None, wide=(), above=None):
    """Split the materials of `keys` by the lighting constants of their draws (`a5_parse.light_op`, model.md 2.2): a texture's
    first constants keep its material, other constants get a copy `<name>_l<n>` (batch key (texture, n)).  Returns the new keys
    and {material name: constants} for extras.sc3_light (remake/engine/fighter_light.gd); the constants carry the draws' draw
    stream `section` too (model.md 2.2 "Draw sections": 0 drawn with the opaque scene and writing z, 1 / 2 after the stage's
    blended section without writing z), so a texture drawn in two sections gets a material for each.  A mip-mapped texture's
    materials carry its `mip_extras` as `mip` (`mips`: descriptor pos -> entry, `_materials`): the first of them the entry, the
    others that material's name (one copy of the levels per descriptor; StageMips.entry resolves it).  A draw after an op 8
    carries its animation and UV scale as `uv` (FighterLight.step_uv), a draw of a `wide` texture (`_materials`) `alpha_scale`,
    a draw of a billboard node (`a5_parse.is_billboard`) `billboard` (its vertices `billboard_packet`'s), a draw whose TEST_1
    drops pixels (`above`, `_materials`) its threshold as `above`: the GS draws As > above (FighterLight.alpha_cutoff), a draw
    of a node whose weight flickers the record as `flicker` (`a5_parse.draw_flicker`, FighterLight.step_flicker)."""
    tables = a5.shading_tables(model.blob)
    first, variants, out, new, owner = {}, {}, {}, dict(keys), {}
    for i, d in enumerate(model.draws):
        k = keys[i]
        if isinstance(k, tuple) or k not in mats:
            continue
        op = dict(a5.light_op(model.blob, d['entry'], tables), section=d['section'] or 0)
        if d['entry'].get('uv_anim'):     # op 8 (model.md 2.2 "UV animation"): its own material, the runtime steps its offset
            op['uv'] = dict(d['entry']['uv_anim'], scale=[float(x) for x in a5.draw_uv_scale(model, d['entry'])])
        if a5.is_billboard(d):            # its node faces the camera (op 0xc0): its own material, the vertex shader turns it
            op['billboard'] = True
        if k in wide:                     # its glb alpha is the GS's byte: As = alpha x 255 / 128 (`wide_alpha`)
            op['alpha_scale'] = WIDE_ALPHA_SCALE
        if above and k in above:
            op['above'] = above[k]
        flicker = a5.draw_flicker(model, d)
        if flicker:                       # its node's weight flickers (model.md 3.2): the runtime scales its vertex alphas
            op['flicker'] = flicker
        sig = repr(sorted(op.items()))
        if first.setdefault(k, sig) != sig:
            n = variants.setdefault(k, [])
            if sig not in n:
                n.append(sig)
            key = (k, n.index(sig) + 1)
            if key not in mats:
                src = g.j['materials'][mats[k]]
                mats[key] = len(g.j['materials'])
                g.j['materials'].append(dict(src, name='%s_l%d' % (src['name'], key[1])))
            new[i] = key
        name = g.j['materials'][mats[new[i]]]['name']
        if mips and k in mips:
            op['mip'] = owner[k] if owner.setdefault(k, name) != name else mips[k]
        out[name] = op
    return new, out


class _Runs:
    """The stacking of one draw list's layers: the draws whose material is not opaque (blended, a GS blend, an env pass, an alpha
    test) stack in their stream order, so every run of one such material that another one interrupts is a primitive of its own,
    key (key, 'run', n) on the same material; the opaque draws between leave a run whole.  In a batch in draw order
    (`_Batches(in_order=True)`) the primitives follow the draws; the runtime keeps their order (remake/engine/draw_layers.gd)."""

    def __init__(self):
        self.runs, self.current, self.last = {}, {}, None

    def key(self, k):
        """The key of the next layered draw of key `k`."""
        if k != self.last:
            n = self.runs[k] = self.runs.get(k, -1) + 1
            self.current[k] = k if n == 0 else (k, 'run', n)
            self.last = k
        return self.current[k]


def layered_material(g, mi):
    """Whether glTF material `mi` draws as a layer (`_Runs`): its alpha mode is not OPAQUE."""
    return mi is not None and g.j['materials'][mi].get('alphaMode', 'OPAQUE') != 'OPAQUE'


def layer_keys(g, model, keys, mats):
    """The batch keys `keys` (draw index -> key) of a fighter's or a weapon's draws with the stacking of the layers kept (`_Runs`);
    a run's key is added to `mats` on its material."""
    out, runs = dict(keys), _Runs()
    for i in range(len(model.draws)):
        k = keys[i]
        if k in mats and layered_material(g, mats[k]):
            out[i] = runs.key(k)
            mats.setdefault(out[i], mats[k])
    return out


def _packet_colour(pk):
    """Vertex colours of a packet (128 = 1.0): skinned per vertex, rigid from the S-32 row (model.md 3)."""
    if 'verts' in pk:
        return np.asarray([v['col'] for v in pk['verts']], float) / 128.0
    return np.asarray(pk['col'], float) / 128.0 if 'col' in pk else np.ones((len(pk['pos']), 4))


def env_blend(t: dict[str, Any]) -> dict[str, bool]:
    """The blend of an env pass by the ALPHA_1 of its own descriptor `t` (`a4_parse.blend_state`; model.md 2.2 "The env pass's
    blend"): `add` Cs x C + Cd, with `dest_alpha` when C = Ad (0x58: the alpha the pass before it wrote) and C = As else (0x48);
    `mul` Cd x As, `plus_cs` when D = Cs (0x09: Cd x As + Cs; 0x89: Cd x As); neither Cs, opaque (0x0a); `own_alpha`: the blend
    reads As, the sphere map's alpha (x the constant vertex alpha 0x80 of program 3), which goes up to 0xfd (1.98).  Of the DVD's
    4,922 env passes 4,687 are 0x58, 84 0x89, 84 0x09, 43 0x0a, 24 0x48 [C data]; another blend raises."""
    alpha = t.get('alpha')
    mode = a4_parse.blend_state(alpha, t.get('test'))[0]
    if mode not in ('add', 'mul', 'over', 'opaque'):
        raise ValueError('env pass on descriptor %#x: ALPHA_1 %s (%s) has no env shader' % (t['pos'], alpha, mode))
    if alpha is None or mode == 'opaque':
        return dict(add=False, dest_alpha=False, mul=False, plus_cs=False, own_alpha=False)
    c = (alpha >> GS_ALPHA_C) & 3
    return dict(add=mode == 'add', dest_alpha=mode == 'add' and c == GS_C_AD, mul=mode in ('mul', 'over'),
                plus_cs=mode == 'over', own_alpha=c == GS_C_AS)


def env_materials(g, mats, keys, prefix, out, textures):
    """Add a material per env key of `keys` (named `<prefix>_env_<env>_<base>`, `_c` for the culled ones, the env texture) to
    `mats`, and its entry to `out` (the viewer's env passes, remake/engine/stage_tex.gd): material, base material (the
    destination alpha's source), UV scale, the blend of the pass's own descriptor (`env_blend` over `textures`, the model's
    decoded ones: `add`, `dest_alpha` C = Ad, `mul` Cd x As with `plus_cs`), `culled`: the back faces are not drawn,
    `section`: the draw stream section, `_s<n>` in the name when not 0, `glow`: the env texture's GS alpha when it goes above
    the full alpha (`env_glow`).  No `fog`: the game's loader takes it off every fighter and weapon draw (root-a4.md 4.2).  A pass whose blend reads As samples a texture of its own, the descriptor's image name +
    `_env`: its RGB with the GS's alpha byte, which the runtime scales by `alpha_scale` (the descriptor's material clips it at
    0x80 and, for Cd x As, holds the alpha in its RGB, `gs_rgba`), its sampler the descriptor's (`_materials`)."""
    by_pos = {t['pos']: t for t in textures}
    own = {}                                            # descriptor pos -> its texture with the GS's alpha byte
    for key in dict.fromkeys(keys.values()):           # draw order: a set's order would make the glb differ from run to run
        if not isinstance(key, tuple) or key in mats or key[1] not in mats:
            continue
        t = by_pos[key[1]]
        b = env_blend(t)
        tex = g.j['materials'][mats[key[1]]]['pbrMetallicRoughness']['baseColorTexture']['index']
        if b['own_alpha']:
            if key[1] not in own:
                image = g.j['images'][g.j['textures'][tex]['source']]['name']
                own[key[1]] = g.texture(png_bytes(_with_alpha(t['rgba'], t['raw_alpha'])), image + '_env',
                                        mips=a2_gstx.samples_mips(t.get('tex1', 0)))
            tex = own[key[1]]
        name = '%s_env_%x_%s%s%s' % (prefix, key[1], 'none' if key[2] is None else '%x' % key[2], '_c' if key[4] else '',
                                       '_s%d' % key[5] if key[5] else '')
        mats[key] = g.material(name, tex)
        dest = b['dest_alpha'] and key[2] in mats
        e = dict(material=name, base=g.j['materials'][mats[key[2]]]['name'] if dest else None, base_env=False,
                 dest_alpha=dest, scale=list(key[3]), add=b['add'], culled=key[4], section=key[5])
        if b['mul']:
            e.update(mul=True, plus_cs=b['plus_cs'])
        if b['own_alpha']:
            e['alpha_scale'] = WIDE_ALPHA_SCALE
        glow = env_glow(t)
        if glow:
            e['glow'] = glow
        out.append(e)


def _weapon_batches(w, keys):
    """Rigid geometry of a weapon model: {WEAP bone index: _Batches}, grouped by the bone the draw names (every weapon bone has
    a node); the vertices are in that bone's frame.  keys: `env_keys` / `light_keys` batch key per draw."""
    out = {}
    first = min((b['i'] for b in w.bones if b['valid'] and b['kind'] == WEAPON_KIND), default=0)
    for di, d in enumerate(w.draws):
        if not d['rigid']:
            continue
        bone = d['bone'] if d['bone'] is not None and d['bone'] < len(w.bones) else first
        bt = out.setdefault(bone, _Batches(False, in_order=True))
        sc = a5.draw_uv_scale(w, d['entry'])
        billboard = a5.is_billboard(d)
        for pk in d['rigid']:
            m = len(pk['pos'])
            nrm = pk.get('nrm', np.zeros((m, 3)))
            tris, wound = packet_triangles(d['entry'], pk)
            pos, custom = pk['pos'], None
            if billboard:                 # the bone's origin is the node frame's: (0, 0, 0)
                pos, tris, wound, custom = billboard_packet(pk['pos'], nrm, tris, wound, np.zeros(3))
            bt.add(keys[di], pos, nrm, a5.packet_uv(pk, sc), tris, uv2=np.tile([1.0, 0.0], (m, 1)), col=_packet_colour(pk),
                   wound=wound, custom=custom)
    return out


def _skinned_packet(pk, pal, B, joint):
    """One skinned packet under the pose B (bone -> 4x4): (pos, nrm, uv, joints, weights), vertex = sum(R_b p + w t_b)
    (model.md 5.4).  joint: {bone: joint index}; influences on other bones are dropped, the rest go through `limit_influences`."""
    P, N, UV, J, W = [], [], [], [], []
    for v in pk['verts']:
        parts = [(pal[s], pp, w, nn) for (pp, w, nn, s) in v['parts'] if pal and s < len(pal) and pal[s] in joint]
        acc, nacc = np.zeros(3), np.zeros(3)
        for b, pp, w, nn in parts:
            acc += B[b][:3, :3] @ pp + w * B[b][:3, 3]
            nacc += B[b][:3, :3] @ nn
        js, ws = limit_influences([joint[b] for b, _, _, _ in parts], [w for _, _, w, _ in parts])
        P.append(acc)
        N.append(nacc)
        UV.append(v['uv'])
        J.append(js)
        W.append(ws)
    return P, N, UV, J, W


def _weapon_rest(bones, rest, joints, w=None):
    """Body-relative rest of the weapon joints in the fighter file (no clip): buki_1 in te_r, the others in te_l [H]; a
    joint whose WEAP parent is another kind-1 bone (whip and sectioned-weapon chains) sits at its rest (E | t) below that
    parent, as in the fighter's bone table after FUN_0014c730 (model.md 5.5)."""
    H = _hand_rests(bones, rest)
    out = {i: (nm, H[WEAPON_REST_HANDS[0 if i == a5.EXTRA_FIRST else 1]]) for i, nm in joints.items()}
    if w is not None:
        by_slot = {b['index']: b for b in w.bones if b['valid'] and b['kind'] == WEAPON_KIND}
        done = set()

        def place(i):
            if i not in done:
                done.add(i)
                p = a5._parent(w.bones, by_slot[i]['i'])
                if p is not None and w.bones[p]['kind'] == WEAPON_KIND and w.bones[p]['index'] in out:
                    L = np.eye(4)
                    L[:3, :3] = a5.rest_matrix(by_slot[i])
                    L[:3, 3] = by_slot[i]['t']
                    out[i] = (out[i][0], place(w.bones[p]['index']) @ L)
            return out[i][1]
        for i in joints:
            place(i)
    return out


def bone_index(model) -> list[str | None]:
    """`extras.sc3_bone_index`: the valid bones' names by their index byte (+0x3e; unique in every CHAR model), None where no
    bone has it.  The engine's matrix arrays (fighter +0xb94 / +0xb98) hold the bone of index k at slot k + 2 (model.md 5.1)."""
    valid = [b for b in model.bones if b['valid']]
    out: list[str | None] = [None] * (max((b['index'] for b in valid), default=-1) + 1)
    for b in valid:
        out[b['index']] = b['name']
    return out


def helper_rules(model, weapon: bool = False) -> dict[str, Any]:
    """`extras.sc3_helpers` (remake/engine/helper_bones.gd, model.md 5.3): the helper bones' rules (`a5.HELPER_KINDS`) in
    bone-table order, the order FUN_001d0980 runs them, as `rules` [{bone, parent, kind, driver, ref_a, ref_b (kind 4: the Euler
    axis 0 .. 2, else a bone), wt, q (the kind-7 target point), t (the bone-table translation)}] with bone names for bone
    references (None for none), and `rest` {bone: {e: the rest rotation E (+0x20, `a5.rest_matrix`) as a quaternion (x, y, z,
    w), parent}} of every bone a rule measures against its rest (the helper itself, a driver, ref_a / ref_b, a kind 5's
    parent).  The runtime derives the helpers from the fighter's own pose every frame: the motion packs' baked helper keys
    follow the skeleton they were exported on (the common packs: GENERIC_BLOCK's).  The rules of a `weapon`
    (Setsuka's parasol ribs) name their driver by its fighter slot 21 .. 29, record slot - 21 of the weapon's table (FUN_001d10a0)."""
    bones = model.bones

    def name(i):
        return bones[i]['name'] if i is not None and i < len(bones) and bones[i]['valid'] else None

    def parent(i):
        p = bones[i]['parent']
        return p if p != 0xff and p < len(bones) and bones[p]['valid'] else None

    rules, rest = [], {}

    def keep(i):
        if name(i) is not None and name(i) not in rest:
            rest[name(i)] = dict(e=[float(x) for x in a5.mat_to_quat(a5.rest_matrix(bones[i]))], parent=name(parent(i)))

    for b in bones:
        if not b['valid'] or b.get('kind') not in a5.HELPER_KINDS:
            continue
        k, i, driver = b['kind'], b['i'], b['driver']
        if weapon and a5.EXTRA_FIRST <= driver < a5.EXTRA_FIRST + a5.EXTRA_BONES:
            driver -= a5.EXTRA_FIRST
        keep(i)
        if k == 5:
            keep(parent(i))
        if k in (4, 8, 9):
            keep(driver)
        if k == 9:
            keep(b['ref_a'])
        if k == 7:
            keep(b['ref_b'])
        rules.append(dict(bone=b['name'], parent=name(parent(i)), kind=k, driver=name(driver), ref_a=name(b['ref_a']),
                          ref_b=int(b['ref_b']) if k == 4 else name(b['ref_b']), wt=[float(x) for x in b['wt']],
                          q=[float(x) for x in b['q'][:3]], t=[float(x) for x in b['t'][:3]]))
    return dict(rules=rules, rest=rest)


def _swing_lists(model, tag):
    """The spring and collider records of `model` for `extras.sc3_swing` (remake/engine/swing.gd, model.md 5.6): the decoded
    records of `a5.swing_records` with bone names for bone references (plus `bone` / `parent_bone`, the model's bone indices,
    0xff = none) and quaternions (x, y, z, w) for rotations, extended by `tag`.  Lists keep the bone order (the engine builds its
    chains in that order)."""
    springs, colliders = a5.swing_records(model)
    out_s, out_c = [], []
    name = {b['i']: b['name'] for b in model.bones if b['valid']}
    for s in springs:
        d = {k: v for k, v in s.items() if k not in ('rest', 'parent', 'colliders', 'links', 'kind')}
        d.update(parent=name.get(s['parent']), parent_bone=0xff if s['parent'] is None else s['parent'],
                 rest=list(a5.mat_to_quat(s['rest'])),
                 colliders=[name.get(i) for i in s['colliders']], links=[name.get(i) for i in s['links']], **tag)
        out_s.append(d)
    for c in colliders:
        d = {k: v for k, v in c.items() if k not in ('rot', 'parent')}
        d.update(parent=name.get(c['parent']), parent_bone=0xff if c['parent'] is None else c['parent'], **tag)
        if 'rot' in c:
            d['rot'] = list(a5.mat_to_quat(c['rot']))
        out_c.append(d)
    return out_s, out_c


def swing_extras(model) -> dict[str, Any]:
    """Spring bones and spring colliders of a CHAR model for the runtime physics (`remake/engine/swing.gd`, model.md 5.6);
    `weapon_swing` adds the weapon's, `joints` stays empty here."""
    springs, colliders = _swing_lists(model, {})
    return dict(hz=60, c1=a5.SWING_C1_60HZ, ck=a5.SWING_CK_60HZ, springs=springs, colliders=colliders, joints=[])


def weapon_swing(w) -> dict[str, Any]:
    """The weapon's springs, colliders and kind-1 joints (`extras.sc3_weapon.swing`), their `bone` / `parent_bone` the WEAP
    bone indices: the engine runs the weapon's chains after the fighter's (sc3_collision_pass, context + 0x14), so they are marked
    `weapon`; remake/engine/weapon_attach.gd turns the indices into the fighter's engine numbers (`engine_base`).  `joints`: the
    kind-1 bones (buki_N), springs of the chained weapons (FUN_001cfe40); rest = Euler(+0x20) as for the springs (FUN_001cf9d0)."""
    springs, colliders = _swing_lists(w, {'weapon': True})
    name = {b['i']: b['name'] for b in w.bones if b['valid']}
    joints = []
    for b in w.bones:
        if b['valid'] and b['kind'] == WEAPON_KIND and a5.EXTRA_FIRST <= b['index'] < a5.EXTRA_FIRST + a5.EXTRA_BONES:
            par = a5._parent(w.bones, b['i'])
            joints.append(dict(bone=b['i'], name=b['name'], parent=name.get(par), parent_bone=0xff if par is None else par,
                               t=list(b['t']), rest=list(a5.mat_to_quat(a5.euler_turns(b['ext'])))))
    return dict(springs=springs, colliders=colliders, joints=joints)


def fighter_gltf(char_bytes, name='fighter', voice_alt=None):
    """CHAR package -> (Gltf, info): the body (skinned mesh, armour) without its weapon, which is a file of its own
    (`weapon_gltf`) that `extras.sc3_mount` tells how to put on.  info: bind residual, counts.  voice_alt: the CHAR file of the
    other voice language (slot +/- 180, the same model; docs/04-content-tables.md 2.2): its voice package is kept as
    `extras.sc3_sound.voice_alt`."""
    ch = split(char_bytes)
    m = a5.Model(ch[0])
    B, residual = a5.bind_pose(m)
    g = Gltf()
    mips = {}
    tex = m.textures()
    wide: set[int] = set()
    above: dict[int, int] = {}
    mats = _materials(g, tex, 'body', m.states(), mips, wide, above)
    rest = a5.rest_rotations(m.bones, B)
    wscale = a5.weapon_scale(m)
    root, _, bnodes = _fighter_tree(g, m.bones, name, rest, None, wscale)
    swing = swing_extras(m)
    ex = g.j['nodes'][root].setdefault('extras', {})
    ex['sc3_swing'] = swing
    # hand IK (animation.md 4): the fighter size scales the targets; the weapon's kind-1 bone count switches it on (== 1) and is
    # added with the weapon (`mode`)
    ex['sc3_ik'] = dict(size=a5.body_scale(m))
    ex['sc3_mount'] = weapon_mount(m.bones, rest, engine_base(m.bones), wscale)
    ex['sc3_bone_index'] = bone_index(m)
    helpers = helper_rules(m)
    if helpers['rules']:
        ex['sc3_helpers'] = helpers
    # the face bones (model.md 5.7): their bone-table rest pose every frame, the eyes turned toward the look target
    bone_name = {b['i']: b['name'] for b in m.bones if b['valid']}
    face = [dict(bone=e['name'], index=e['i'], parent=bone_name.get(e['parent']), rot=list(a5.mat_to_quat(e['rot'])), t=e['t'],
                 scale=e['scale'], eye=e['eye']) for e in a5.face_records(m)]
    if face:
        ex['sc3_face'] = face
        # the 22 expression poses of CHAR chunk 4 and the selector (animation.md 7; FUN_001d3338 / FUN_001cbb98)
        poses = a5.face_poses(ch[4]) if len(ch) > 4 else None
        if poses:
            ex['sc3_face_poses'] = poses
    snd = {}
    cb = se_export.char_bank(ch)                  # the fighter's own bank (CHAR chunk 2: engine bank 0 sub-bank 6 + side, FUN_0027d1b0)
    if cb:
        snd['char'] = se_export.bank_name(cb)
    gear = se_export.gear_banks(ch)               # its clothes' and armour's sounds (CHAR chunks 6 / 7: engine bank side + 1, sub-banks 2 / 3)
    if any(gear):
        snd['gear'] = [se_export.bank_name(b) if b else '' for b in gear]
    vp = se_export.voice_package(ch)              # the voices: bank, voice id table, the vtb sequences (FUN_0027e138 / FUN_00278588)
    if vp:
        snd.update(voice=se_export.bank_name(vp['bank']), voice_index=vp['index'], voice_groups=vp['groups'], voice_seqs=vp['seqs'])
        if vp['lips']:                              # the voice lines' mouth shapes and levels (FUN_00283e60, remake/engine/lip_sync.gd)
            snd['lips'] = vp['lips']
        avp = se_export.voice_package(split(voice_alt)) if voice_alt else None
        if avp and avp['bank'] != vp['bank']:       # the other language's voices: the same keys under voice_alt
            snd['voice_alt'] = dict(voice=se_export.bank_name(avp['bank']), voice_index=avp['index'], voice_groups=avp['groups'],
                                    voice_seqs=avp['seqs'])
            if avp['lips']:
                snd['voice_alt']['lips'] = avp['lips']
    if snd:
        ex['sc3_sound'] = snd
    # the finger bones 30..59 (matrix slots 0x20..0x3d) that the hand system poses (animation.md 2.5, remake/engine/hand_pose.gd)
    fingers = [bone_name.get(i, '') for i in range(a5.FINGER_FIRST, a5.FINGER_FIRST + 2 * a5.HAND_SLOTS)]
    if any(fingers):
        ex['sc3_fingers'] = fingers
    joint_bones = sorted(bnodes)
    jidx = {b: k for k, b in enumerate(joint_bones)}
    spin_nodes, spins = spin_joints(g, m, bnodes)
    spin_idx = {key: len(joint_bones) + k for k, key in enumerate(spin_nodes)}
    if spins:
        ex['sc3_spin'] = spins
    nv = 0
    keys = env_keys(m)
    env_list = []
    env_materials(g, mats, keys, 'fighter', env_list, tex)
    keys, lit = light_keys(g, m, keys, mats, mips, wide, above)
    keys = layer_keys(g, m, keys, mats)
    bt = _Batches(True, in_order=True)
    for di, d in enumerate(m.draws):
        key = keys[di]
        sc = a5.draw_uv_scale(m, d['entry'])
        for pk in d['skinned']:
            P, N, UV, J, W = _skinned_packet(pk, d['palette'], B, jidx)
            T, wound = packet_triangles(d['entry'], pk)
            bt.add(key, P, N, np.asarray(UV, float) * sc, T, J, W, col=_packet_colour(pk), uv2=np.tile([1.0, 0.0], (len(P), 1)),
                   wound=wound)
            nv += len(P)
        if d['rigid'] and d['bone'] in jidx:
            M = B[d['bone']]
            billboard = a5.is_billboard(d)
            spin = a5.draw_spin(m, d)
            joint = spin_idx[d['bone'], spin[0]] if spin else jidx[d['bone']]
            for pk in d['rigid']:
                k = len(pk['pos'])
                local = np.asarray(pk['pos'], float)
                lnrm = np.asarray(pk['nrm'], float) if 'nrm' in pk else np.zeros((k, 3))
                pos = local @ M[:3, :3].T + M[:3, 3]
                nrm = lnrm @ M[:3, :3].T
                J = np.zeros((k, 8), int)
                J[:, 0] = joint
                W = np.zeros((k, 8))
                W[:, 0] = 1.0
                T, wound = packet_triangles(d['entry'], pk)
                custom = None
                if billboard:             # at the bone's bind origin, which the skin carries to its posed one
                    pos, T, wound, custom = billboard_packet(local, lnrm, T, wound, M[:3, 3])
                bt.add(key, pos, nrm, a5.packet_uv(pk, sc), T, J, W,
                       col=_packet_colour(pk), uv2=np.tile([1.0, 0.0], (k, 1)), wound=wound, custom=custom)
                nv += k
    scale_lit_colours(g, [bt], mats, lit)
    skin = g.skin([bnodes[b] for b in joint_bones] + list(spin_nodes.values()),
                  [np.linalg.inv(B[b]) for b in joint_bones + [b for b, _ in spin_nodes]], name=name + '_skin')
    g.node(name + '_mesh', parent=root, mesh=g.mesh(name + '_mesh', bt.primitives(mats, normal_materials(g, mats, lit, env_list))),
           skin=skin)
    info: dict[str, Any] = dict(bind_residual=residual, vertices=nv, bones=len(joint_bones), springs=len(swing['springs']),
                                colliders=len(swing['colliders']), weapon_scale=round(wscale, 5))
    if env_list:
        ex['sc3_env'] = env_list
        info['env_passes'] = len(env_list)
    flames = flame_extras(ch[0], tex)
    if flames:
        ex['sc3_flames'] = flames
    ex['sc3_light'] = dict(materials=lit)
    info['lit_materials'] = len(lit)
    g.scene([root])
    return g, info


def weapon_gltf(weap_bytes, name='weapon'):
    """WEAP package -> (Gltf, info): a weapon a fighter can carry (the game's WPNMDL task loads one per fighter, docs/04 2.2.1).
    The bones are nodes at their bone-table rest (model.md 5.5; the kind-1 roots at their rest too), the
    rigid parts `weapon_<bone>` children of the bone that draws them (vertices in its frame), the skinned part
    `<name>_skinned` (if any) on a skin of all bones in the pose it was authored in (`a5.weapon_bind`).  `extras.sc3_weapon` carries what the runtime
    attaches (remake/engine/weapon_attach.gd): `bones` (parents first: name, WEAP index `i`, `parent`, rest translation `t` and
    quaternion `q`, `slot` = the fighter slot 21..29 of a kind-1 bone), `rigid` ({node: bone}), `skinned` (the node), `weights` (a
    file whose table +0x44 holds several weight words, `a5.weight_words`: their `values` by entry, null for none, and `nodes`, {node:
    entry} of the skinned parts under one, which draw while it is not 0), `swing` (`weapon_swing`), `helpers` (`helper_rules`,
    model.md 5.3), `mech` (model.md 5.8), `glare` (chunk 2's records, `a5.glare`, model.md 5.10), `hit_shapes` (base64,
    `weapon_hit_shapes`), `sound` (the SE bank name), `ik_mode` (`a5.ik_mode`), `env` / `light` (the extras `sc3_env` /
    `sc3_light` entries of the weapon's materials)."""
    ch = split(weap_bytes)
    w = a5.Model(ch[0])
    g = Gltf()
    Bw = a5.weapon_bind(w)
    valid = [b['i'] for b in w.bones if b['valid']]
    wmips = {}
    wtex = w.textures()
    wwide: set[int] = set()
    wabove: dict[int, int] = {}
    wm = _materials(g, wtex, 'weapon', w.states(), wmips, wwide, wabove)
    wkeys = env_keys(w)
    env_list = []
    env_materials(g, wm, wkeys, 'weapon', env_list, wtex)
    wkeys, lit = light_keys(g, w, wkeys, wm, wmips, wwide, wabove)
    wkeys = layer_keys(g, w, wkeys, wm)
    root = g.node(name)
    nodes, order, bones = {}, [], []

    def make(i):
        if i not in nodes:
            b = w.bones[i]
            par = a5._parent(w.bones, i)
            q = a5.mat_to_quat(a5.rest_matrix(b))
            nodes[i] = g.node(b['name'], parent=root if par is None else make(par), translation=b['t'], rotation=q)
            bones.append(dict(i=i, name=b['name'], parent=-1 if par is None else par, t=[float(x) for x in b['t']],
                              q=[float(x) for x in q]))
            if b['kind'] == WEAPON_KIND and a5.EXTRA_FIRST <= b['index'] < a5.EXTRA_FIRST + a5.EXTRA_BONES:
                bones[-1]['slot'] = int(b['index'])
        return nodes[i]
    for i in valid:
        make(i)
    rigid = {}
    rigid_batches = _weapon_batches(w, wkeys)
    jidx = {i: k for k, i in enumerate(valid)}
    words = a5.weight_words(ch[0])
    if sum(1 for p, _ in words if p) < 2:     # one word alone (Night Terror's): no script switches it
        words = []
    skinned: dict[int | None, _Batches] = {}  # by the weight word of the draw's node, None for a draw under none
    nv = 0
    for di, d in enumerate(w.draws):
        sc = a5.draw_uv_scale(w, d['entry'])
        sb = skinned.setdefault(a5.draw_word(d, words), _Batches(True, in_order=True))
        for pk in d['skinned']:
            P, N, UV, J, W = _skinned_packet(pk, d['palette'], Bw, jidx)
            T, wound = packet_triangles(d['entry'], pk)
            sb.add(wkeys[di], P, N, np.asarray(UV, float) * sc, T, J, W, col=_packet_colour(pk),
                   uv2=np.tile([1.0, 0.0], (len(P), 1)), wound=wound)
            nv += len(pk['verts'])
    scale_lit_colours(g, [*rigid_batches.values(), *skinned.values()], wm, lit)
    for wi, wb in sorted(rigid_batches.items()):
        nm = 'weapon_' + w.bones[wi]['name']
        g.node(nm, parent=nodes[wi], mesh=g.mesh(nm, wb.primitives(wm)))
        rigid[nm] = w.bones[wi]['name']
    skin = g.skin([nodes[i] for i in valid], [np.linalg.inv(Bw[i]) for i in valid], name=name + '_skin')
    ex: dict[str, Any] = dict(bones=bones, rigid=rigid, swing=weapon_swing(w), ik_mode=a5.ik_mode(w))
    normal = normal_materials(g, wm, lit, env_list)
    by_word = {}
    for word, sb in skinned.items():
        prims = sb.primitives(wm, normal)
        if prims:
            nm = name + '_skinned' + ('' if word is None else '_w%d' % word)
            g.node(nm, parent=root, mesh=g.mesh(nm, prims), skin=skin)
            if word is None:
                ex['skinned'] = nm
            else:
                by_word[nm] = word
    if by_word:
        ex['weights'] = dict(values=[v for _, v in words], nodes=by_word)
    helpers = helper_rules(w, weapon=True)
    if helpers['rules']:
        ex['helpers'] = helpers
    mech = [dict(bone=e['name'], kind=e['kind'], parent=w.bones[e['parent']]['name'] if e['parent'] is not None else None,
                 rot=list(a5.mat_to_quat(e['rot'])), t=e['t'], a=e['a'], b=e['b'], side=e['side'], direct=e['direct'])
            for e in a5.mechanisms(w)]
    if mech:
        ex['mech'] = mech
    glare = a5.glare(ch[2], w) if len(ch) > 2 else []
    if glare:
        ex['glare'] = glare
    shapes = weapon_hit_shapes(ch)
    if shapes:
        ex['hit_shapes'] = base64.b64encode(shapes).decode('ascii')
    if len(ch) > 5 and ch[5][:4] == b'mmp\0':
        ex['sound'] = se_export.bank_name(ch[5])
    if env_list:
        ex['env'] = env_list
    ex['light'] = lit
    g.j['nodes'][root]['extras'] = {'sc3_weapon': ex}
    g.scene([root])
    return g, dict(bones=len(valid), springs=len(ex['swing']['springs']), colliders=len(ex['swing']['colliders']),
                   joints=len(ex['swing']['joints']), skinned_vertices=nv, rigid_parts=len(rigid), lit_materials=len(lit))


def clip_tracks(cl, rest=None):
    """Decoded clip -> (times, {track: values}). Tracks: 'root_t' (N x 3), 'root_r' (N x 4), bone index -> (N x 4).
    Body bones the clip does not animate hold their rest rotation (`rest`: bone -> quaternion, default identity)."""
    step = 2 if cl.flags & 4 else 4 if cl.flags & 8 else 1
    n = cl.nstored
    times = np.arange(n) * step / FPS
    unit = 6.25e-5 if cl.flags & 0x4000 else 1e-3
    rest = rest or {}
    rot: dict[int | str, Any] = {b: np.tile(rest.get(b, [0.0, 0.0, 0.0, 1.0]), (n, 1)) for b in range(BODY_BONES)}
    root_t, root_r = None, None
    if 1 in cl.slots:
        root_t, root_r = np.zeros((n, 3)), np.zeros((n, 4))
    for f in range(n):
        ch = cl.channels(f)
        for s, q in a5.slot_quaternions(ch).items():
            if 2 <= s <= 22:
                rot[s - 2][f] = q
        if root_t is not None and root_r is not None:
            x, y, z, yaw = ch[1][1]
            root_t[f] = np.array([x, y, z]) * unit
            a = np.pi * yaw / 65536.0
            root_r[f] = [0.0, np.sin(a), 0.0, np.cos(a)]
    for q in list(rot.values()) + ([root_r] if root_r is not None else []):
        _continuous(q)
    tr = dict(rot)
    if root_t is not None:
        tr['root_t'], tr['root_r'] = root_t, root_r
    return times, tr


ROOT_AND_BODY_SLOTS = 22                # pose slots 1 (root) .. 22 (the body bones 0..20)
FULL_SLOT_MASK = sum(1 << s for s in range(1, ROOT_AND_BODY_SLOTS + 1))
IK_SLOTS = (23, 24)                    # hand IK targets of te_r / te_l in the frame of sakotsu_r / sakotsu_l (animation.md 4)


def clip_ik_targets(cl) -> dict[str, Any] | None:
    """Hand IK targets of a decoded clip (animation.md 4): {step (frames per stored frame), r, l: base64 f32 (stored frames x 3,
    metres in the clavicle's frame, before the fighter size)}, or None without slots 23 / 24."""
    if not all(s in cl.slots for s in IK_SLOTS):
        return None
    unit = 6.25e-5 if cl.flags & 0x4000 else 1e-3
    v = np.array([[cl.channels(f)[s][1] for s in IK_SLOTS] for f in range(cl.nstored)], float) * unit
    b64 = lambda a: base64.b64encode(np.ascontiguousarray(a, '<f4').tobytes()).decode('ascii')  # noqa: E731
    return dict(step=2 if cl.flags & 4 else 4 if cl.flags & 8 else 1, r=b64(v[:, 0]), l=b64(v[:, 1]))


def _continuous(q):
    """Keep quaternion signs continuous in place (glTF LINEAR interpolation is a slerp on the shortest arc only if the
    signs of neighbouring keys agree)."""
    for f in range(1, len(q)):
        if np.dot(q[f], q[f - 1]) < 0:
            q[f] = -q[f]
    return q


def _trs(t, q):
    """(n, 3) translations + (n, 4) quaternions -> (n, 4, 4)."""
    M = np.zeros((len(q), 4, 4))
    M[:, :3, :3] = a5._quat_mats(q)
    M[:, :3, 3] = t
    M[:, 3, 3] = 1.0
    return M


WEAPON_LAYER_IDS = 0x100                    # fighter ids looked up in a5/0000 chunk 9 (85 entries)
GRIP_TILT = 0x1000                          # clip flag: a weapon the layer puts in a hand is tilted (FUN_001c5f00)
LAYER_NO_TILT = 0x100000                    # layer clip flag that turns the tilt off
GRIP_TILT_Q = {9: (0.0, 0.0, 0.2079116851091385, 0.978147566318512),        # te_r: +24 deg about z (0x3e54e6cd, 0x3f7a67e1)
               13: (0.0, 0.0, -0.2079116851091385, 0.978147566318512)}      # te_l: -24 deg


def qmul(a, b):
    """Hamilton product a b of (x, y, z, w) quaternions (FUN_00100298); rotation matrix = R(a) R(b)."""
    ax, ay, az, aw = a
    bx, by, bz, bw = np.moveaxis(np.asarray(b, float), -1, 0)
    return np.stack([aw * bx + bw * ax + ay * bz - az * by, aw * by + bw * ay + az * bx - ax * bz,
                     aw * bz + bw * az + ax * by - ay * bx, aw * bw - ax * bx - ay * by - az * bz], -1)


def weapon_layer(layer, joints):
    """Placement of the weapon joints from the weapon layer clip (a5.weapon_layer_clip, frame 0; the engine samples pose layer 5
    for the bones whose clip parent byte is -2 / -3): {extra bone index: (parent byte, t, q, tilt)} for the joints the layer
    places; tilt = the layer allows the grip tilt of GRIP_TILT clips."""
    cl = layer if hasattr(layer, 'channels') else a5.Clip(layer)
    ch = cl.channels(0)
    out = {}
    for i in joints:
        k = i - a5.EXTRA_FIRST
        loc = a5.extra_local(ch, k, cl.unit)
        if cl.parents[k] >= 0 and loc is not None:
            out[i] = (cl.parents[k], np.asarray(loc[0], float), np.asarray(loc[1], float), not cl.flags & LAYER_NO_TILT)
    return out


def weapon_defaults(clips, joints, layer=None):
    """Placement of each weapon joint for clips that do not define one: from the weapon layer clip when given (`weapon_layer`),
    else (and for joints the layer does not place) the most common (parent byte, local transform) of the first frames of the
    clips that do [H].  {extra bone index: (parent byte, t, q[, tilt])}."""
    from_layer = weapon_layer(layer, joints) if layer else {}
    seen = {i: collections.Counter() for i in joints}
    for cl in clips:
        ch = cl.channels(0)
        for i in joints:
            k = i - a5.EXTRA_FIRST
            loc = a5.extra_local(ch, k, cl.unit)
            if cl.parents[k] >= 0 and loc is not None:
                seen[i][(cl.parents[k], tuple(np.round(loc[0], 6)), tuple(np.round(loc[1], 6)))] += 1
    out = {}
    for i, c in seen.items():
        if c:
            v, t, q = c.most_common(1)[0][0]
        else:                        # never placed by this pack: hand of the fighter-file rest, no offset
            v, t, q = WEAPON_REST_HANDS[0 if i == a5.EXTRA_FIRST else 1] + 2, (0.0, 0.0, 0.0), (0.0, 0.0, 0.0, 1.0)
        out[i] = (v, np.array(t), np.array(q))
    out.update(from_layer)
    return out


def derived_tracks(cl, bones, tr, rest, joints, defaults, size=1.0):
    """Tracks the engine computes from the body pose, for every stored frame of a clip:
    helper bones (`a5.HELPER_KINDS`) -> local rotation (and translation where it differs from the bone table), and weapon
    joints -> body-relative translation + rotation from the clip's parent byte and slots 25+2k/26+2k, the translation in the
    parent's frame times the fighter size `size` (pose object +0x3c0, `a5.body_scale`: the weapon slots of the captures equal
    the clip's local translation x +0x3c0, e.g. Tira 0654 0.9408 where the weapon scale +0x3c4 is 0.96; animation.md 2.3).
    tr: `clip_tracks` output (body rotations, root).  Returns {(kind, bone): (n, k) array}, kind in 'r', 't', and 'lt' / 'lr'
    for each of the nine extra bones the clip itself places on the root slot, a body bone or another extra bone (byte >= 1), whether
    the model wears it or not (a pack plays on fighters with other weapons: the common pack's clips place Li Long's third and
    fourth joints): its stored local translation (before the fighter size: the runtime scales it by the wearer's, as fighters
    of other sizes play the pack: Olcadan, Tira under the common clips) / rotation in that parent's frame (the evaluator
    blends these per layer)."""
    n = cl.nstored
    helpers = [b['i'] for b in bones if b['valid'] and b.get('kind') in a5.HELPER_KINDS]
    W = a5.pose_frames(bones, {b: tr[b] for b in range(BODY_BONES) if b < len(bones) and bones[b]['valid']}, rest,
                       need=helpers)
    out = {}
    for h in helpers:
        p = a5._parent(bones, h)
        L = np.linalg.inv(W[p]) @ W[h] if p is not None else W[h]
        out[('r', h)] = _continuous(a5.mats_to_quats(L[:, :3, :3]))
        if np.abs(L[:, :3, 3] - bones[h]['t']).max() > 1e-6:
            out[('t', h)] = L[:, :3, 3]
    frames = [cl.channels(f) for f in range(n)]
    for k in range(a5.EXTRA_BONES):                      # the clip's own locals of every extra bone (FighterPose)
        i = a5.EXTRA_FIRST + k
        r = a5.extra_parent_bone(cl.parents[k])
        if r is None or r[0] == 'placement' or r == ('bone', i):
            continue
        locs = [a5.extra_local(ch, k, cl.unit) for ch in frames]
        if any(x is None for x in locs):                 # parent without a stored transform (2 clips in the archive)
            out[('lt', i)], out[('lr', i)] = np.zeros((n, 3)), np.tile([0.0, 0.0, 0.0, 1.0], (n, 1))
        else:
            out[('lt', i)] = np.array([x[0] for x in locs if x is not None], float)
            out[('lr', i)] = _continuous(np.array([x[1] for x in locs if x is not None], float))
    if not joints:
        return out
    X = {}

    def place(i, busy=()):
        if i in X:
            return X[i]
        k = i - a5.EXTRA_FIRST
        v = cl.parents[k]
        locs = [a5.extra_local(ch, k, cl.unit) for ch in frames]
        if v < 0:                                        # not placed by this clip: the weapon layer / pack default
            d = defaults[i]
            tilt = len(d) > 3 and d[3] and v in a5.WEAPON_LAYER_PARENTS and cl.flags & GRIP_TILT and d[0] in GRIP_TILT_Q
            v, t0, q0 = d[:3]
            if tilt:
                q0 = qmul(GRIP_TILT_Q[v], q0)
            t, q = np.tile(t0, (n, 1)), np.tile(q0, (n, 1))
        elif any(x is None for x in locs):               # parent without a stored transform (2 clips in the archive)
            t, q = np.zeros((n, 3)), np.tile([0.0, 0.0, 0.0, 1.0], (n, 1))
        else:
            t, q = np.array([x[0] for x in locs if x is not None]), np.array([x[1] for x in locs if x is not None])
        r = a5.extra_parent_bone(v)
        pb = r[1] if r is not None and r[0] == 'bone' else None
        if pb is not None and pb in joints and pb not in busy and pb != i:
            P = place(pb, busy + (i,))
        elif pb is not None and pb < len(bones) and bones[pb]['valid']:
            if pb not in W:
                W.update(a5.pose_frames(bones, {b: tr[b] for b in range(BODY_BONES) if b < len(bones) and bones[b]['valid']},
                                        rest, need=[pb]))
            P = W[pb]
        elif r is not None and r[0] == 'placement' and 'root_t' in tr:     # fixed in the fighter's frame: undo the root motion
            P = np.linalg.inv(_trs(tr['root_t'], tr['root_r']))
        else:                                            # root slot = body frame (or an unknown bone)
            P = np.broadcast_to(np.eye(4), (n, 4, 4))
        X[i] = P @ _trs(np.asarray(t, float) * size, q)
        return X[i]
    for i in sorted(joints):
        M = place(i)
        out[('t', i)] = M[:, :3, 3]
        out[('r', i)] = _continuous(a5.mats_to_quats(M[:, :3, :3]))
    return out


CLIP_KEEP, CLIP_LAYER, CLIP_LAYER_TILT = -1, -2, -3   # extras.sc3_clip_parents: byte -1; bytes -2 / -3 (the weapon layer), in a
# clip with flag GRIP_TILT
CLIP_ROOT = -4                              # byte 1: the clip's local in the root slot's frame (its '<joint>_local' tracks)


def weapon_parents(cl: a5.Clip, joints: dict[int, str]) -> dict[str, int]:
    """{joint name: engine bone or marker} of a clip's weapon joints (FighterPose): a joint placed relative to a body bone or
    to another extra bone gets that bone (its '<joint>_local' tracks, `derived_tracks`), byte 1 CLIP_ROOT (its local in the
    root slot's frame, the '<joint>_local' tracks too); byte -1 CLIP_KEEP (the weapon keeps last
    frame's world matrix, animation.md 2.2); bytes -2 / -3 CLIP_LAYER, or CLIP_LAYER_TILT in a GRIP_TILT clip: the runtime
    takes the parent and the local from the playing fighter's weapon layer (`sc3_weapon_layers`, 2.4), since a clip of the
    common pack or of another fighter's plays on every fighter.  Every one of the nine extra bones gets its marker, by its
    model name or `buki_<k + 1>` (another fighter wearing more joints plays the clip too); the runtime puts each weapon on
    its parent's final pose (after the look and the hand IK; a parent joint first), as the game's weapon slots follow it
    (2.3; Kilik 0627 clip 0x5c: buki_1 = the final te_r x the clip local; 2.4: Night Terror's wing links, Ivy's whip)."""
    out = {}
    for k in range(a5.EXTRA_BONES):
        i = a5.EXTRA_FIRST + k
        nm = joints.get(i, 'buki_%d' % (k + 1))
        v = cl.parents[k]
        if v == -1:
            out[nm] = CLIP_KEEP
        elif v in a5.WEAPON_LAYER_PARENTS:
            out[nm] = CLIP_LAYER_TILT if cl.flags & GRIP_TILT else CLIP_LAYER
        else:
            r = a5.extra_parent_bone(v)
            if r is not None and r[0] == 'bone' and r[1] != i:
                out[nm] = int(r[1])
            elif r is not None and r[0] == 'root':
                out[nm] = CLIP_ROOT
    return out


def weapon_layers_extras(common: bytes) -> dict[str, dict[str, list[float]]]:
    """`extras.sc3_weapon_layers` of the common set's motions glb (a5/0000, motions_0000.glb): {fighter id (str): {buki_N:
    [parent slot byte, tx, ty, tz, qx, qy, qz, qw, tilt]}} of every entry of its chunk 9 (`a5.weapon_layer_clip`, `weapon_layer`:
    the layer clip's frame 0), the translation before the fighter size +0x3c0 (the runtime scales it by the wearer's,
    FighterPose.use_layer), tilt 1 when the layer allows the grip tilt (no LAYER_NO_TILT).  The game picks the entry by the
    fighter's +0x2324 when its weapon is built (FUN_001e0448; the bosses' own ids, Olcadan's pick), not by its motion pack:
    fighters share packs (style 0x15 plays a pack whose owner's layer holds buki_2 in te_l, its own leaves buki_2 unplaced).  The slot byte is the engine's: 0 the placement, 1 the root,
    2 + b body bone b, 23 + k weapon joint k (animation.md 2.4)."""
    joints = {a5.EXTRA_FIRST + k: 'buki_%d' % (k + 1) for k in range(a5.EXTRA_BONES)}
    out = {}
    for fid in range(WEAPON_LAYER_IDS):
        clip = a5.weapon_layer_clip(common, fid)
        if not clip:
            continue
        entry = {joints[i]: [int(v)] + [float(x) for x in t] + [float(x) for x in q] + [int(bool(tilt))]
                 for i, (v, t, q, tilt) in sorted(weapon_layer(clip, joints).items())}
        if entry:
            out[str(fid)] = entry
    return out


def pack_frames(pack):
    """Frame count of every clip of a motion pack (the u16 at the clip's start, FUN_001c3340; 0 = empty)."""
    pk = a5.parse_motion_pack(pack)
    return [struct.unpack_from('<H', pack, pk['offsets'][i])[0] if pk['ends'][i] > pk['offsets'][i] else 0
            for i in range(pk['count'])]


def motions_gltf(kh11_bytes, char_bytes, name='fighter', layer=None, common=None, fighter_id=None, weapon_layers=False):
    """All clips of a KH11 motion pack (chunk 1) as animations `clip_NNN` on the fighter node tree.  The root node carries
    `extras.sc3_attacks`: {clip_NNN: the attack records of the motions that play it (`a5.kh11_clip_attacks`)}, which the
    viewer turns into the attacks' wind gusts (model.md 5.6).  `layer` = the fighter's weapon layer clip
    (`a5.weapon_layer_clip`): the weapon placement of the clips whose parent bytes are -2 / -3.  With `common` (the common
    KH11 set a5/0000) a KH11 main file also carries `extras.sc3_kh11` for the motion-script VM (remake/engine/motion_vm.gd,
    07-fighter-state 6): `table` = chunk 0 (records, scripts, attack and defence arrays; base64), `commands` = the common
    set's chunk 6 (the input command table fighter +0x3998 points into), `fighter_id`, `frames` = the clip frame counts of
    the own pack (bank 0) and `common_frames` of a5/0000's pack (banks 1..3, whose clips motions_0000.glb holds), `bones` =
    the names of engine bones 0..29 (pose slot = bone + 2 for the body bones 0..20), `cameras` = chunk 2, the camera sets the
    fighter's +0x3ddc points to (`u32 n; u32 off[n + 1]`: item 0 the 0x7c-byte track records, item 1 the throws' choices,
    items 2 + n the key tracks; the director's throw camera, docs/05-rendering-audio-ui.md 3.2).  A pack without a KH11
    (chunk 0 empty: a5/0002, 0003) carries `extras.sc3_pack_frames`, its clips' frame counts.  `weapon_layers`: the pack is
    the common set a5/0000, whose chunk 9 holds every fighter's weapon layer (`extras.sc3_weapon_layers`,
    `weapon_layers_extras`; another container's chunk 9 is something else: an a3 scene's camera track)."""
    ch = split(char_bytes)
    m = a5.Model(ch[0])
    rest = a5.rest_rotations(m.bones, a5.bind_pose(m)[0])
    rest_q = {b: a5.mat_to_quat(R) for b, R in rest.items() if b < BODY_BONES}
    wmod = weapon_model(ch)
    joints = weapon_joints(wmod)
    kch = split(kh11_bytes)
    pack = kch[1]
    pk = a5.parse_motion_pack(pack)
    attacks = a5.kh11_clip_attacks(kch[0]) if a5.is_kh11(kch[0]) else {}
    g = Gltf()
    root, motion, bnodes = _fighter_tree(g, m.bones, name, rest, _weapon_rest(m.bones, rest, joints, wmod))
    st = dict(clips=0, empty=0, skipped=0, helpers=0, weapon_clips=0)
    clip_attacks = {}
    clip_ik = {}
    clip_yaw = {}
    clip_slots = {}
    clip_parents = {}
    local_nodes = {}
    clips = []
    for i in range(pk['count']):
        data = pack[pk['offsets'][i]:pk['ends'][i]]
        if not data:
            st['empty'] += 1
            continue
        cl = a5.Clip(data)
        if not (cl.layout_ok and cl.complete) or cl.nstored < 1:
            st['skipped'] += 1
            continue
        clips.append((i, cl))
    defaults = weapon_defaults([cl for _, cl in clips], joints, layer)
    st['weapon_layer'] = bool(layer)
    size = a5.body_scale(m)
    for i, cl in clips:
        times, tr = clip_tracks(cl, rest_q)
        der = derived_tracks(cl, m.bones, tr, rest, joints, defaults, size)
        st['helpers'] = sum(1 for k in der if k[0] == 'r' and k[1] not in joints)
        st['weapon_clips'] += any(cl.parents[j - a5.EXTRA_FIRST] >= 0 for j in joints)
        par = weapon_parents(cl, joints)
        if par:
            clip_parents['clip_%03d' % i] = par
        if len(times) == 1:                  # a single pose: hold it for one frame
            times = np.array([0.0, 1.0 / FPS])
            tr = {k: np.vstack([v, v]) for k, v in tr.items()}
            der = {k: np.vstack([v, v]) for k, v in der.items()}
        chans = []
        if 'root_t' in tr:
            chans += [(motion, 'translation', times, tr['root_t']), (motion, 'rotation', times, tr['root_r'])]
        chans += [(bnodes[b], 'rotation', times, tr[b]) for b in range(BODY_BONES) if b in bnodes]
        chans += [(bnodes[b], 'rotation' if k == 'r' else 'translation', times, v) for (k, b), v in sorted(der.items())
                  if b in bnodes and k in ('r', 't')]
        for (k, b), v in sorted(der.items()):          # the weapons' locals on their parents: nodes '<joint>_local'
            if k in ('lt', 'lr'):
                if b not in local_nodes:
                    local_nodes[b] = g.node(joints.get(b, 'buki_%d' % (b - a5.EXTRA_FIRST + 1)) + '_local', parent=root)
                chans.append((local_nodes[b], 'translation' if k == 'lt' else 'rotation', times, v))
        g.animation('clip_%03d' % i, chans)
        ik = clip_ik_targets(cl)
        if ik:
            clip_ik['clip_%03d' % i] = ik
        yaw = a5.clip_base_yaw(pack[pk['offsets'][i]:pk['ends'][i]])
        if yaw:
            clip_yaw['clip_%03d' % i] = yaw
        have = sum(1 << s for s in cl.slots if 1 <= s <= ROOT_AND_BODY_SLOTS)
        if have != FULL_SLOT_MASK:          # the slots the clip stores (an extra layer blends only those, FUN_001c5f00)
            clip_slots['clip_%03d' % i] = have
        st['clips'] += 1
        if i in attacks:
            clip_attacks['clip_%03d' % i] = attacks[i]
    # a skin without a mesh makes importers (Godot) build the same skeleton node as in the fighter file
    skin_bones = sorted(bnodes)
    g.skin([bnodes[b] for b in skin_bones], [np.eye(4)] * len(skin_bones), name=name + '_skin')
    if clip_attacks:
        g.j['nodes'][root]['extras'] = {'sc3_attacks': clip_attacks}
        st['attack_clips'] = len(clip_attacks)
    if clip_ik:
        g.j['nodes'][root].setdefault('extras', {})['sc3_ik'] = clip_ik
        st['ik_clips'] = len(clip_ik)
    if clip_yaw:                            # the body's base turn (header +0x10 & 0xf000, a5.clip_base_yaw; FighterPose)
        g.j['nodes'][root].setdefault('extras', {})['sc3_clip_yaw'] = clip_yaw
        st['yaw_clips'] = len(clip_yaw)
    if clip_slots:                          # bit s = pose slot s (1 root, 2..22 body) stored by the clip, when not all are
        g.j['nodes'][root].setdefault('extras', {})['sc3_clip_slots'] = clip_slots
    if clip_parents:                        # each clip's weapon bytes: the engine bone its locals are in, or a marker (weapon_parents)
        g.j['nodes'][root].setdefault('extras', {})['sc3_clip_parents'] = clip_parents
    if weapon_layers:                       # the common set: every fighter's weapon layer, for the bytes -2 / -3 of any clip a
        wl = weapon_layers_extras(kh11_bytes)    # fighter plays (FighterPose)
        if wl:
            g.j['nodes'][root].setdefault('extras', {})['sc3_weapon_layers'] = wl
            st['weapon_layers'] = len(wl)
    if not kch[0]:                          # a pack without a table (chunk 0 empty: a5/0002, 0003): its clips' frame counts, the VM's for the
        # bank it fills (a5/0003 IVY COMMON MOTION: bank 4 of every fighter, sc3_fighter_spawn; FighterMotion.PACK_IVY)
        g.j['nodes'][root].setdefault('extras', {})['sc3_pack_frames'] = pack_frames(pack)
    if common is not None and a5.is_kh11(kch[0]):
        cch = split(common)
        g.j['nodes'][root].setdefault('extras', {})['sc3_kh11'] = dict(
            table=base64.b64encode(kch[0]).decode('ascii'), commands=base64.b64encode(cch[6]).decode('ascii'),
            reactions=base64.b64encode(cch[3]).decode('ascii'),
            fighter_id=fighter_id, frames=pack_frames(pack), common_frames=pack_frames(cch[1]),
            bones=[b['name'] if b['valid'] else '' for b in m.bones[:a5.EXTRA_FIRST + a5.EXTRA_BONES]],
            cameras=base64.b64encode(kch[2] if len(kch) > 2 else b'').decode('ascii'))
        st['kh11'] = True
    g.scene([root])
    return g, st


def stage_rgba(d, rgba=None, raw=None):
    """Texture pixels of stage descriptor d as the material samples them (`gs_rgba`): its own, or those of a mip level or a
    flip-book frame `rgba` with the GS alphas `raw`.  A `wide_alpha` one's alpha is the GS's byte, which the runtime scales by
    WIDE_ALPHA_SCALE (extras.sc3_stage_tex.texel_scales)."""
    if rgba is None:
        rgba, raw = d['rgba'], d.get('raw_alpha')
    if wide_alpha(d):
        if raw is None:
            raise ValueError('stage texture +0x%x: no GS alpha of a frame' % d['pos'])
        rgba = _with_alpha(rgba, raw)
    return gs_rgba(rgba, d['blend'][0])


def stage_material(g, k, d, tex=None, tag=''):
    """glTF material of stage texture descriptor k from its GS state (ALPHA_1 / TEST_1 -> `a4_parse.blend_state`, sent with
    every texture bind; stage-geometry.md 4.1, `gs_material_params`) [C].  `tex` reuses a texture index; `tag` names a variant
    (`_uvN`: the material of one UV-animated block, `stage_tex_uv`)."""
    mode, ref = d['blend']
    name = 'stage_tex_%02d' % k
    if tex is None:
        tex = g.texture(png_bytes(stage_rgba(d)), name, mips=a2_gstx.samples_mips(d.get('tex1', 0)))
    alpha, suffix, cutoff = gs_material_params(mode, ref)
    # unlit: Godot adds no light; the vertex colours and the VU1 lighting are applied by remake/engine/stage_shade.gd
    return g.material(name + tag + suffix, tex, alpha=alpha, unlit=True, cutoff=cutoff)


GS_PRIM_ABE = 0x40                         # PRIM alpha blending (the TME bit 0x10 is clear in every packet drawn without a texture)
UNTEXTURED, UNTEXTURED_BLEND = 'stage_untextured', 'stage_untextured_blend'   # draws without a texture bind: vertex colours only;
#   the ALPHA register they inherit is taken as (Cs - Cd) As + Cd [L] (0291's fighter rings: white, vertex alpha 0.1 -> 0)
FOOTSTEP_TYPES = set(range(32, 44))         # the per-surface smoke texture records (stone .. sand) the fighters' dust reads
FX_TYPES = {0, 2, 4, 7, 13, 14, 15, 19, 21, 22, 23, 24, 25, 26, 27, 28, 29, 65, 68} | FOOTSTEP_TYPES   # stage object types remake/engine/stage_fx.gd
#   runs (petals, lightning, lens flare, fireflies, wisps, breath, water splashes, SplashMng streams, grass, 0102's cannon shot textures, particles, rocks, the meteor, vortex,
#   flip-book strips, rain, wave sheets), hands to remake/engine/fighter_fx.gd (the smoke textures) or to remake/engine/stage_sound.gd
#   (68, the stage sound objects)
FX_FLAMES = 18                            # Inferno's flames, the one effect object of a fighter's model (`flame_extras`)
FX_TABLES = {2, 22, 23, 68}                # the lightning, the meteor and the stage sounds read the model's weight-word / matrix tables (model_tables)


BREAK_NONE, BREAK_ANY = 0, 0xFFFF


def break_code(attr0, attr2):
    """The breakable group code of a collision polygon (FUN_001c2ad0 -> FUN_00170e38): -1 when its word +0x2e is 0 (no hit
    event), the surface class (attr0 byte >> 3) when it is 0xffff, else surface + 32 x the word."""
    b = int(attr2) >> 16
    s = (int(attr0) & 0xFF) >> 3
    return -1 if b == BREAK_NONE else (s if b == BREAK_ANY else s + 32 * b)


GLOW_FILTER = 1                            # screen filter type 1, the soft glow (stage-geometry.md 3.1)
GS_FULL_ALPHA = 0x80


def _grey_png(a) -> str:
    """An alpha plane as a base64 PNG, the value in R, G and B, opaque."""
    grey = np.repeat(a[..., None], 4, axis=-1)
    grey[..., 3] = 255
    return base64.b64encode(png_bytes(grey)).decode('ascii')


def _mask_pictures(d) -> dict[str, Any]:
    """A descriptor's GS alpha (`raw_alpha`) and its mip levels' (`raw_levels`) as `_grey_png` pictures: a glow mask's
    `alpha` / `levels` (remake/engine/stage_glow.gd mask_texture)."""
    return dict(alpha=_grey_png(d['raw_alpha']), levels=[_grey_png(lv) for lv in d.get('raw_levels') or []])


def env_glow(t) -> dict[str, Any] | None:
    """An env pass's glow mask (`env_materials`' `glow`): the fighters' and weapons' extra pass writes the frame's alpha As =
    At x Av >> 7 with Av 0x80, so where its env texel goes above the full alpha a glow of AREF above it copies the pixel
    [C: the 0606 save state's scene buffer holds 95 .. 250 under Talim's (a5/0018) chest pass 0x4110 over 0x3510, the
    texture's 93 .. 250, and 128 over the rest of both fighters].  `max`: the texture's highest alpha, which the runtime
    compares with the stage's AREF (StageGlow.mark_env); None when it stays at or below 0x80.  Of the a5 models' 53 textures
    above 0x80 47 are env passes' sphere maps (32 x 32) and 6 Night Terror's additive wing flames (a5/0592 .. 0597 0x690,
    model.md 2.2 "As above 1") [C data]."""
    if t is None or t.get('raw_alpha') is None or int(t['raw_alpha'].max()) <= GS_FULL_ALPHA:
        return None
    return dict(max=int(t['raw_alpha'].max()), **_mask_pictures(t))


def glow_aref(st) -> int | None:
    """The alpha test AREF (cfg[1]) of the stage's glow, None for AREF 0 (every pixel passes) or no glow: above the GS's full
    alpha only the pixels drawn with more pass, at or below it (0764's 40) the pixels drawn with less fail (the masks,
    `glow_masks` / `env_glow`)."""
    aref = next((int(f['cfg'][1]) for f in st.get('filters') or [] if f['type'] == GLOW_FILTER), 0)
    return aref if aref > 0 else None


def glow_masks(st, descs, names) -> dict[str, Any] | None:
    """extras.sc3_glow_mask (remake/engine/stage_glow.gd): a glow whose alpha test AREF (cfg[1]) is above the GS's full alpha
    copies only the pixels whose last draw wrote an alpha of AREF or more, As = At x Av >> 7 (every such stage texture is TFX
    0, MODULATE): the textured descriptors that write the frame's alpha (`a4_parse.alpha_write` of TEST_1, `above`: where As >
    it; ATST NEVER with AFAIL RGB_ONLY writes none) and either blend (a later layer's write replaces the alpha under it) or
    reach AREF (an opaque draw that does not lies in front of what it covers: the depth test leaves no write behind it), each
    with its materials' names (`names[k]`: the base material and its UV-animated copies), its GS alpha's highest value `max`
    and that alpha (`raw_alpha`, before the 0x80 -> 255 scaling) as an 8-bit grey PNG, with its mip levels' (`raw_levels`)
    when it has them.  The vertex alphas above 0x80 (0428's descriptor 32) go through `alpha_scales` as the material's do
    and meet only texels of 255 here [C data, the five stages].  The env passes' copies of a descriptor carry theirs in sc3_stage_tex.env (`stage_tex_extras`),
    sampled at the pass's sphere-map UV.  An AREF at or below the full alpha (0764's 40: the floor's base, descriptor 0, is
    opaque with alphas 0 .. 64 under the additive layers of node 1, descriptors 1 (13 .. 122) .. 5 (0x80), the last of which
    wins) fails where the last write is below it, so every alpha-writing descriptor is a mask there (the runtime marks the
    fighters' writes from their own textures, StageGlow.mark_model)."""
    aref = glow_aref(st)
    if aref is None:
        return None
    out = []
    for k, d in enumerate(descs):
        ra, above = d.get('raw_alpha'), a4_parse.alpha_write(d.get('test'))
        if ra is None or k not in names or above is None:
            continue
        top = int(ra.max())
        if aref > GS_FULL_ALPHA and d['blend'][0] == 'opaque' and top < aref:
            continue
        out.append(dict(materials=names[k], above=above, max=top, **_mask_pictures(d)))
    if aref <= GS_FULL_ALPHA:
        return dict(aref=aref, textures=out) if out else None
    return dict(aref=aref, textures=out) if any(t['max'] >= aref for t in out) else None


def stage_fx_extras(st, descs, by_pos) -> dict[str, Any]:
    """extras.sc3_stage_fx (remake/engine/stage_fx.gd, stage-geometry.md 3.1): the effect objects of the types the runtime
    ports, each with its matrix, parameters, points and texture references as descriptor indices, and the PNG of every
    referenced descriptor (`textures`: {index: base64}); with a lightning or meteor object (types 2 / 22 / 23) also the model's weight-word and
    matrix tables (`model_tables`, a4_parse.model_tables)."""
    objs, tex = [], {}
    for o in st.get('objects') or []:
        if o['type'] not in FX_TYPES:
            continue
        ks = [by_pos.get(off) for _, off in o['textures']]
        for k in ks:
            if k is not None and descs[k]['rgba'] is not None and str(k) not in tex:
                tex[str(k)] = base64.b64encode(png_bytes(descs[k]['rgba'])).decode('ascii')
        objs.append(dict(type=o['type'], matrix=o['matrix'], a=o['a'], b=o['b'], points=o['points'],
                         textures=[-1 if k is None else k for k in ks]))
    out = dict(objects=objs, textures=tex)
    if any(o['type'] in FX_TABLES for o in objs):
        out['model_tables'] = st.get('model_tables') or dict(words=[], mats=[])
    return out


def flame_extras(model: bytes, textures: list[dict[str, Any]]) -> dict[str, Any]:
    """extras.sc3_flames of a fighter whose model holds an effect object of type 18 (Inferno's a5/0104 alone; stage-geometry.md 3.1,
    remake/engine/inferno_flames.gd): the PNGs (base64) of its two textures, the flames' 8 x 8 cells and the floor glow; {} without one."""
    h = a4_parse.parse_header(model)
    by_pos = {h['pack_start'] + t['pos']: t for t in textures}
    for o in a4_parse.stage_objects(model, h):
        if o['type'] == FX_FLAMES:
            return dict(textures=[base64.b64encode(png_bytes(by_pos[off]['rgba'])).decode('ascii') for _, off in o['textures']])
    return {}


def env_vectors(mesh, k):
    """Sphere env map (VU1 program 3, stage-geometry.md 4.2): the vector the program maps, `n + p * k` in the node's frame, with the
    packet's normal n and position p and the env factor k of op 0xb; the node's rows (`a4_parse.normal_rows`) and the view turn it."""
    return np.asarray(mesh['nrm'], float) + np.asarray(mesh['pos'], float) * np.asarray(k, float)


def unit_vectors(v: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """(directions, lengths) of the vectors `v`; up for one of no length."""
    ln = np.linalg.norm(v, axis=1)
    return np.where(ln[:, None] > 1e-12, v / np.maximum(ln, 1e-12)[:, None], [0.0, 1.0, 0.0]), ln


# A lit draw's normal length in the fraction of its light state (TEXCOORD_1.x): remake/engine/stage_shade.gd NORMAL_STEP / NORMAL_TOP
NORMAL_STEP, NORMAL_TOP = 4.0, 2.5


def rest_channels(M, n: int) -> np.ndarray:
    """The rest matrix of a node for its `n` vertices, baked at it, as three custom channels (Godot's CUSTOM0 .. CUSTOM2): per row
    of the 4x4 `M` its x, y, z and that component of the translation.  With them the shaders build the node's own rows and origin
    from the runtime's `rest^-1 x world` (remake/engine/node_normals.gd)."""
    M = np.asarray(M, float)
    return np.tile(np.column_stack([M[:3, :3], M[3, :3]]).reshape(-1), (n, 1))


def stage_tex_extras(g, st, descs, mats, uv_mats, env_mats=None) -> dict[str, Any]:
    """extras.sc3_stage_tex (remake/engine/stage_tex.gd, stage-geometry.md 4 / 5):
      uv         per UV-animated (descriptor, block): its own material, the op-8 mode / columns / floats, the bind's UV scale
                 in image units (the runtime sets uv1_offset = offset x scale), its draw node's glTF name and the block's op-6
                 sphere (x, y, z, r in the node's frame; the runtime steps the block only while the sphere is in view), `table`
                 for the blocks on the stage's UV table (`a4_parse.uv_table`), which steps every frame
      flipbooks  per animated descriptor with a counter: the names of its materials, the frames stacked top to bottom in one
                 PNG (`atlas`, base64), the frame size, and the counter (count, rate in frames / s, start frame)
      env        per env-mapped pass (VU1 program 3): its material, the env UV scale in image units, whether it blends by the
                 destination alpha (C = Ad) and the material of the pass drawn before it over the same packet (`base`, the
                 destination alpha source; `base_env` when that pass is an env pass too), `fog` whether it takes the fog
                 (`a5_parse.fogged`); `glow` (`env_glow`) when the stage's
                 glow has an AREF above 0x80 (`glow_aref`) that the env texture's alpha reaches [C: 0778's shards, the title's
                 glow spots, are env passes of descriptors 25 / 26]
      mips       per mip-mapped descriptor (TEX1 MXL > 0): the names of its materials (its own, its UV-animated blocks', its env
                 passes') and `mip_extras` of its levels 1 .. MXL (`a2_gstx.mip_images`) (model.md 2.2 "Texture filter")
      tests      per blended descriptor with the alpha test: the names of its materials (as `mips`') and `above`, the threshold
                 (`a4_parse.alpha_write` of TEST_1: the pixels of As > it are drawn), which a glTF BLEND material does not hold
                 (an opaque one's is its alphaCutoff, `gs_material_params`)
      texel_scales  per `wide_alpha` descriptor: the names of its materials (as `mips`') and what the runtime scales their
                 texels' alphas by (the pictures hold the GS's byte)
    `stage_gltf` adds `colour_scales` (`scale_bright_colours`): per material with vertex colours above 1 what COLOR_0 was divided
    by, and `alpha_scales` (`scale_bright_alphas`) for its alphas, the env passes' too"""
    name = lambda i: g.j['materials'][i]['name']  # noqa: E731
    uv = [dict(material=name(i), mode=a['mode'], cols=a['cols'], values=a['values'], scale=list(sc), node=a['node'],
               sphere=None if a['sphere'] is None else [float(x) for x in a['sphere']], table=a['table'])
          for (k, _), (i, a, sc) in sorted(uv_mats.items(), key=lambda e: e[1][0])]
    books = []
    for k, d in enumerate(descs):
        fb = (st.get('flipbooks') or {}).get(d['anim'])
        if k not in mats or fb is None:
            continue
        atlas = np.concatenate([stage_rgba(d, f, a) for f, a in zip(d['frames'], d['raw_frames'])], axis=0)
        books.append(dict(materials=[name(mats[k])] + [name(i) for (kk, _), (i, _a, _s) in sorted(uv_mats.items()) if kk == k],
                          width=d['w'], height=d['h'], count=fb['count'], rate=fb['rate'], frame=fb['frame'],
                          atlas=base64.b64encode(png_bytes(atlas)).decode('ascii')))
    aref, env = glow_aref(st), []
    for ek, (i, e) in sorted((env_mats or {}).items(), key=lambda v: v[1][0]):
        x = dict(material=name(i), **e)
        glow = env_glow(descs[ek[1]]) if aref is not None and aref > GS_FULL_ALPHA else None
        if glow and glow['max'] >= aref:
            x['glow'] = glow
        env.append(x)

    def names(k):
        """Every material of descriptor `k`: its own, its UV-animated blocks', its env passes'."""
        return [name(mats[k])] + [name(i) for (kk, _), (i, _a, _s) in sorted(uv_mats.items()) if kk == k] + \
            [name(i) for ek, (i, _e) in sorted((env_mats or {}).items(), key=lambda e: e[1][0]) if ek[1] == k]
    mips, tests, no_z, wide = [], [], [], []
    for k, d in enumerate(descs):
        if k not in mats:
            continue
        if d.get('levels'):
            mips.append(dict(materials=names(k), **mip_extras(d['tex1'], [stage_rgba(d, lv, a) for lv, a in zip(d['levels'], d['raw_levels'])])))
        if wide_alpha(d):
            wide.append(dict(materials=names(k), scale=WIDE_ALPHA_SCALE))
        above = a4_parse.alpha_write(d.get('test'))
        if above is not None and above >= 0 and d['blend'][0] != 'opaque':
            tests.append(dict(materials=names(k), above=above))
        if above is None and d['blend'][0] != 'opaque':
            no_z += names(k)
    return dict(uv=uv, flipbooks=books, env=env, mips=mips, tests=tests, no_z=no_z, texel_scales=wide)


def is_env_pass(dr):
    """A draw of VU1 program 3, the sphere env map (stage-geometry.md 4.2)."""
    return dr.get('program') is not None and dr['program'] & a5.PROGRAM_INDEX == a5.PROGRAM_ENV


STAGE_NODE = 'node_%04d'                   # glTF node of a stage draw node (index in draw-stream order)
LIGHT_PLAIN = 0                            # light state of the draws without an op 0xb: vc x 1


def light_states(draws):
    """The VU1 lighting state of every draw (stage-geometry.md 4.2: op 0xb's constants and the colour path of op 1's program,
    a4_parse.block_states) as an index into the list of distinct states, 1-based (LIGHT_PLAIN = none): {draw offset: index},
    [state dicts] for extras.sc3_light (remake/engine/stage_shade.gd).  The env passes (program 3) have none."""
    index, out = {}, {}
    for dr in draws:
        lt = dr.get('light')
        if lt is not None:
            out[dr['off']] = index.setdefault(repr(sorted(lt.items())), (len(index) + 1, lt))[0]
    return out, [lt for _, lt in sorted(index.values(), key=lambda v: v[0])]


def clip_extras(c) -> dict[str, Any]:
    """A gimmick clip for the runtime: frames, flags, stored frames, slots and per stored frame and bone slot the translation xyz and
    quaternion xyzw (base64 f32)."""
    return dict(frames=c['frames'], flags=c['flags'], stored=c['stored'], slots=c['slots'],
                poses=base64.b64encode(np.concatenate([c['t'], c['q']], axis=2).astype('<f4').tobytes()).decode('ascii'))


def stage_anim_extras(anim, nodes) -> dict[str, Any]:
    """extras.sc3_stage_anim (a4_parse.stage_anim): byte blocks as base64, matrix addresses as decimal string keys."""
    return dict(stream=anim['stream'], mats={str(a): v for a, v in sorted(anim['mats'].items())}, programs=anim['programs'],
                anims=[dict(channels=a['channels'], records=base64.b64encode(a['records']).decode('ascii')) for a in anim['anims']],
                occluders=[dict(n=o['n'], quads=base64.b64encode(o['quads']).decode('ascii')) for o in anim['occluders']],
                consts={str(a): v for a, v in sorted(anim['consts'].items())},
                arrays={str(pp): first for pp, first in sorted(anim['arrays'].items())},
                motions=[dict(channels=mo['channels'], records=base64.b64encode(mo['records']).decode('ascii'),
                              program=mo['program'], pair=mo['pair']) for mo in anim['motions']],
                round_weights={str(a): float(v) for a, v in sorted(anim['round_weights'].items())},
                players=[dict({k: v for k, v in pl.items() if k != 'clips'}, clips=[clip_extras(c) for c in pl['clips']])
                         for pl in anim['players']],
                movers=anim['movers'], launchers=anim.get('launchers', []), waves=anim.get('waves'),
                bats=[dict({k: v for k, v in bt.items() if k != 'clips'}, clips=[clip_extras(c) for c in bt['clips']])
                      for bt in anim.get('bats', [])],
                marks=anim.get('marks', []), breakables=anim.get('breakables', []),
                walls=[dict({k: v for k, v in wl.items() if k != 'clips'}, clips=[clip_extras(c) for c in wl.get('clips', [])])
                       for wl in anim.get('walls', [])],
                flock=[dict({k: v for k, v in fl.items() if k != 'clips'}, clips=[clip_extras(c) for c in fl['clips']])
                       for fl in anim.get('flock', [])],
                springs=[spring_extras(s) for s in anim.get('springs', [])],
                nodes=nodes)


def spring_extras(spring_set) -> dict[str, Any]:
    """A set of the stage's springs (`a4_parse.spring_sets`): the matrix array, its buffers, its elements and the records in the form
    of `extras.sc3_swing`, their chains built as a weapon's (any parent can be a spring)."""
    springs, colliders = _swing_lists(spring_set['model'], {'weapon': True})
    return dict(array=spring_set['array'], buffers=spring_set['buffers'], count=len(spring_set['model'].bones),
                c1=a5.SWING_C1_60HZ, springs=springs, colliders=colliders)


def used_vertices(part, tris):
    """Drop the vertices of a skinned part no triangle uses (strip vertices between two no-kick flags): -> (part, tris) with
    the kept vertices in their order."""
    keep = np.zeros(len(part['counts']), bool)
    keep[tris.reshape(-1)] = True
    if keep.all():
        return part, tris
    first = np.concatenate([[0], np.cumsum(part['counts'])[:-1]])
    infl = np.concatenate([np.arange(f, f + c) for f, c, k in zip(first, part['counts'], keep) if k]).astype(int)
    out = dict(part)
    for key in ('counts', 'st', 'adc', 'col'):
        out[key] = part[key][keep]
    for key in ('slots', 'weights', 'pos', 'nrm'):
        out[key] = part[key][infl]
    return out, (np.cumsum(keep) - 1)[tris]


def skin_extras(skin, parts, batch) -> dict[str, Any]:
    """extras of a skinned draw node: the matrix array, its palette and per primitive (the order of `_Batches.primitives`) the
    arrays the runtime builds the mesh from (Godot's importer reorders vertices: ensure_tangents, LODs): `uv` (f32 x 2), `col`
    (f32 x 4), `uv2` (f32 x 2: the light state and the culling flag, TEXCOORD_1), `tris` (u32 x 3) as in the glTF primitive, and
    the influences of its vertices: `counts` (u8 per vertex), `slots` (u8 palette entry per influence), `infl` (f32 weight, x, y,
    z per influence, bone space, x weight) and, where a draw reads its normal (a lit program, an env pass), `nrm` (f32 x 3 per influence,
    bone space, x weight); `env`: an env pass's."""
    b64 = lambda a, t: base64.b64encode(np.ascontiguousarray(a).astype(t).tobytes()).decode('ascii')  # noqa: E731
    surfaces = []
    for key in batch.keys():
        d = batch.data[key]
        if not d['tris']:
            continue
        ps = parts[key]
        surfaces.append(dict(uv=b64(np.concatenate(d['uv']), '<f4'), col=b64(np.concatenate(d['col']), '<f4'),
                             uv2=b64(np.concatenate(d['uv2']), '<f4'),
                             **({'nrm': b64(np.concatenate([p['nrm'] for p in ps]), '<f4')} if any(p['lit'] for p in ps) else {}),
                             **({'env': True} if ps[0]['env'] else {}),
                             tris=b64(np.concatenate(d['tris']), '<u4'),
                             counts=b64(np.concatenate([p['counts'] for p in ps]), 'u1'),
                             slots=b64(np.concatenate([p['slots'] for p in ps]), 'u1'),
                             infl=b64(np.concatenate([np.column_stack([p['weights'], p['pos']]) for p in ps]), '<f4')))
    return dict(array=skin['array'], palette=skin['palette'], surfaces=surfaces)


UNDER_ALPHA, UNDER_COLOUR = 'alpha', 'colour'      # what a layer of `stage_under` reads from the frame under it
UNDER_EYES = np.array([(x, y, z) for x in (-12, -6, 0, 6, 12) for y in (0.5, 2.5, 8) for z in (-12, -6, 0, 6, 12)], float)
                                           # the bout's camera places (m) a draw is looked for from behind a layer
UNDER_LEAST = 0.25                         # a Cd - Cs As layer that takes less never meets a darker frame
UNDER_SPLIT = 0.5                          # and draws of one node that take more are layers of their own (each clamps)
UNDER_RAYS, UNDER_REACH = 24, 1.0          # `wall_behind`: rays through a layer per eye, the margin (m)
LATE_ALPHA, LATE_SHARE = 0x70, 0.01        # `shows_through`: an As below shows the frame; the least share of such texels
LATE_RAYS, LATE_GAP = 24, 0.02             # `stage_late`: rays through a layer per eye; what lies nearer behind it is itself (m)
STAGE_FILL = 0x1650                        # the light table's HSV of the frame's fill (stage-geometry.md 4.1 "Frame background")


def stage_fill(chunks) -> tuple[float, float, float]:
    """The RGB of the frame's fill (+0x90 of the render setup: FUN_0011aed0 of the light table's HSV), black without a table."""
    t = chunks[a4_parse.CHUNK_LIGHT] if len(chunks) > a4_parse.CHUNK_LIGHT else b''
    if len(t) < STAGE_FILL + 12:
        return 0.0, 0.0, 0.0
    hue, sat, val = struct.unpack_from('<3f', t, STAGE_FILL)
    return colorsys.hsv_to_rgb(hue / 6.0 % 1.0, min(max(sat, 0.0), 1.0), max(val, 0.0))


def writes_alpha(d) -> int | None:
    """The lowest alpha As a draw of descriptor `d` (None: untextured) writes at full vertex alpha, None when it writes none."""
    if d is None:
        return GS_FULL_ALPHA
    if a4_parse.alpha_write(d['test']) is None:
        return None
    return int(d['raw_alpha'].min()) if d.get('raw_alpha') is not None else GS_FULL_ALPHA


def sight(pos) -> dict[str, np.ndarray]:
    """What each of UNDER_EYES sees of a draw's vertices `pos` (world): the cone around them (`axis`, half-angle `angle`) and the
    distances to its box (`near`) and its farthest vertex (`far`)."""
    ray = np.asarray(pos, float)[None] - UNDER_EYES[:, None]
    dist = np.linalg.norm(ray, axis=2)
    ray /= np.maximum(dist, 1e-9)[..., None]
    axis = ray.min(axis=1) + ray.max(axis=1)
    axis /= np.maximum(np.linalg.norm(axis, axis=1), 1e-9)[:, None]
    angle = np.arccos(np.clip(np.einsum('evk,ek->ev', ray, axis).min(axis=1), -1.0, 1.0))
    lo, hi = np.min(pos, axis=0), np.max(pos, axis=0)
    near = np.linalg.norm(np.maximum(np.maximum(lo - UNDER_EYES, UNDER_EYES - hi), 0.0), axis=1)
    return dict(axis=axis, angle=angle, near=near, far=dist.max(axis=1))


def behind(x, y) -> np.ndarray:
    """Per eye, whether the draw `y` can show through the draw `x` (both `sight`s): their cones meet and y reaches farther."""
    apart = np.arccos(np.clip(np.sum(x['axis'] * y['axis'], axis=1), -1.0, 1.0))
    return (apart <= x['angle'] + y['angle']) & (y['far'] >= x['near'])


def is_opaque(d) -> bool:
    """Whether a draw of descriptor `d` replaces the frame (None, untextured: it blends)."""
    return d is not None and d['blend'][0] == 'opaque'


def reads_alpha(d) -> bool:
    """Whether a draw of descriptor `d` blends by the frame's alpha (C = Ad)."""
    return d is not None and d['alpha'] is not None and d['alpha'] >> GS_ALPHA_C & 3 == GS_C_AD and not is_opaque(d)


def look_through(at, tri):
    """The rays from each of UNDER_EYES through the points `at`: (eye index, point index, the ray's length to the point, the
    distances at which it meets the triangles `tri`, inf where it misses one)."""
    e1, e2 = tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]
    for k, eye in enumerate(UNDER_EYES):
        to = eye - tri[:, 0]
        q = np.cross(to, e1)
        for n, p in enumerate(at):
            ray = p - eye
            dist = np.linalg.norm(ray)
            ray = ray / max(dist, 1e-9)
            h = np.cross(ray, e2)
            with np.errstate(divide='ignore', invalid='ignore'):
                f = 1.0 / np.einsum('ij,ij->i', e1, h)
                u, v, s = f * np.einsum('ij,ij->i', to, h), f * (q @ ray), f * np.einsum('ij,ij->i', e2, q)
                yield k, n, dist, np.where((u >= 0) & (v >= 0) & (u + v <= 1), s, np.inf)


def spread(n, most) -> np.ndarray:
    """Up to `most` of the indices 0 .. n - 1, evenly spread."""
    return np.linspace(0, n - 1, min(n, most)).astype(int)


def wall_behind(x, opaque) -> np.ndarray:
    """Per eye of UNDER_EYES, how far one sees through the draw `x`: the farthest of the nearest `opaque` draws' triangles behind
    up to UNDER_RAYS of its triangles' centres (+ UNDER_REACH m), no end where a ray meets none."""
    at = x['tri'].mean(axis=1)
    out = np.zeros(len(UNDER_EYES))
    tri = np.concatenate([y['tri'] for y in opaque]) if opaque else np.zeros((0, 3, 3))
    for k, _n, dist, s in look_through(at[spread(len(at), UNDER_RAYS)], tri):
        s = s[s > dist - UNDER_REACH]
        out[k] = max(out[k], s.min() + UNDER_REACH if len(s) and np.isfinite(s.min()) else np.inf)
    return out


def shows_through(x) -> bool:
    """Whether the draw `x` writes its z where it lets the frame show through it: a blend Cs As + Cd (1 - As) of section 0
    (ZMSK 0) with fragments its alpha test passes at an As below LATE_ALPHA."""
    d = x['d']
    if d is None or x['env'] or x['section'] or d['blend'][0] != 'blend' or reads_alpha(d) or d.get('raw_alpha') is None:
        return False
    above = a4_parse.alpha_write(d.get('test'))
    if above is None:
        return False
    a = d['raw_alpha'][d['raw_alpha'] > above]
    return len(a) > 0 and (float(np.mean(a < LATE_ALPHA)) > LATE_SHARE or x['av'] * GS_FULL_ALPHA < LATE_ALPHA)


def stage_late(order) -> dict[str, list[str]]:
    """The opaque draws the game's z hides behind an earlier blend (`shows_through`), draw node -> material names: the blend met
    the frame of the draws before it, while Godot draws every opaque surface first and showed them through it (0344's tree
    edges, up to 2,146 pixels of a view by 20 levels).  The runtime draws them after it (DrawLayers `split`, LATE).  `order` as
    `stage_under`'s.  A draw counts when it is the nearest opaque one behind up to LATE_RAYS triangle centres of the blend's
    draws of one node and material, from UNDER_EYES; the opaque draws of its node after it go with it (a coplanar one or an
    env pass stands over it)."""
    solid = [j for j, y in enumerate(order) if is_opaque(y['d'])]
    groups = collections.defaultdict(list)
    for i, x in enumerate(order):
        if solid and i < solid[-1] and shows_through(x):
            groups[x['node'], x['material']].append(i)
    if not groups:
        return {}
    tri = np.concatenate([order[j]['tri'] for j in solid])
    of = np.concatenate([np.full(len(order[j]['tri']), j) for j in solid])
    first: dict[str, int] = {}
    for draws in groups.values():
        at = np.concatenate([order[i]['tri'].mean(axis=1) for i in draws])
        own = np.concatenate([np.full(len(order[i]['tri']), i) for i in draws])
        pick = spread(len(at), LATE_RAYS)
        for _k, n, dist, s in look_through(at[pick], tri):
            s = np.where(s > dist + LATE_GAP, s, np.inf)
            j = int(np.argmin(s))
            if np.isfinite(s[j]) and of[j] > own[pick[n]]:
                node = order[of[j]]['node']
                first[node] = min(first.get(node, len(order)), int(of[j]))
    late: dict[str, list[str]] = {}
    for j in solid:
        y = order[j]
        if j >= first.get(y['node'], len(order)) and y['material'] not in late.setdefault(y['node'], []):
            late[y['node']].append(y['material'])
    return {n: m for n, m in late.items() if m}


def sub_strength(d, col) -> float:
    """The most a Cd - Cs x As draw of descriptor `d` with the vertex colours `col` (1 = 0x80) takes from a colour (1 = 255)."""
    px = d['rgba'].reshape(-1, 4) / 255.0
    return float(((px[:, :3] * px[:, 3:]).max(axis=0) * (col[:, :3] * col[:, 3:]).max(axis=0)).max())


def stage_under(order, fill=(0.0, 0.0, 0.0)) -> list[dict[str, Any]]:
    """The stage layers that read the frame under them in a way Godot's blends cannot (stage-geometry.md 4.1 "Layers that read
    the frame"; remake/engine/stage_under.gd), `extras.sc3_stage_under`.  `order`: the draws in the game's order, each {node,
    material (its glTF name), d (its descriptor, None untextured), env, section, av (its lowest vertex alpha, 1 = 0x80), tri (its
    triangles at rest) and their `sight`, takes (`sub_strength`)}; `fill`: the frame's fill (RGB).  One entry per node and material:
    * `reads` 'alpha': C = Ad, scaled by the alpha the draws before it left in the frame (not by its own); `under`: the draws
      behind it (`behind`) from the first that writes less than the full alpha on (the fill writes the full one [L]), the opaque ones
      of the full alpha left out (the runtime takes 1 where the opaque scene hides the draw under the layer); without one the
      layer blends at the full alpha and gets no entry.  `solid`: (Cs - Cd) Ad + Cd of section 0 (0291's floor: it writes z,
      and only black lies under it), drawn opaque as Cs x Ad;
    * `reads` 'colour': Cd - Cs As, which the GS clamps at 0 before the next draw (COLCLAMP); `under`: the blended draws
      behind it (the opaque ones the runtime reads from the frame), none for a layer over opaque draws alone.  A layer that
      takes less than UNDER_LEAST stays as it is [M: 0074's 30 levels and 0216's node 132, 29: no pixel below 0 in 8 views].
      The opaque draws before the layer that can stand between it and one of those are listed too: they hide it.
    An env pass is no layer here (its base's alpha is known, `env_key`); raises when a C = Ad layer reads the alpha of one."""
    out: dict[tuple[str, str], dict[str, Any]] = {}
    for i, x in enumerate(order):
        d = x['d']
        if d is None or x['env'] or d['alpha'] is None:
            continue
        mode, by_ad = d['blend'][0], reads_alpha(d)
        if not by_ad and (mode != 'sub' or x['takes'] < UNDER_LEAST):
            continue
        met = [j for j, y in enumerate(order[:i]) if behind(x['sight'], y['sight']).any()]
        if by_ad:
            if mode not in ('add', 'blend') or mode == 'blend' and (x['section'] or any(fill)):
                raise ValueError('stage: a C = Ad layer of an unknown kind (%s, section %s)' % (mode, x['section']))
            low = {j: writes_alpha(order[j]['d']) * order[j]['av'] < GS_FULL_ALPHA - 1 for j in met
                   if writes_alpha(order[j]['d']) is not None and not reads_alpha(order[j]['d'])}
            first = next((j for j in met if low.get(j)), i)
            under = [j for j in low if j >= first and (low[j] or not is_opaque(order[j]['d']))]
            if any(order[j]['env'] for j in under):
                raise ValueError('stage: %s reads the alpha of an env pass' % x['material'])
        else:
            # no farther than the opaque scene behind the layer
            wall = wall_behind(x, [y for y in order[:i] if is_opaque(y['d'])])
            met = [j for j in met if (behind(x['sight'], order[j]['sight']) & (order[j]['sight']['near'] <= wall)).any()]
            under = [j for j in met if not is_opaque(order[j]['d'])]
        e = out.setdefault((x['node'], x['material']), dict(
            node=x['node'], material=x['material'], reads=UNDER_ALPHA if by_ad else UNDER_COLOUR, draws=set()))
        if by_ad and mode == 'blend':
            e['solid'] = True
        if not under:
            continue
        e['draws'] |= set(under)
        if by_ad:
            continue
        # what hides one of them stands between the layer and the farthest of them
        far = np.max([np.where(behind(x['sight'], order[j]['sight']), order[j]['sight']['far'], 0.0) for j in under], axis=0)
        e['draws'] |= {j for j in met if is_opaque(order[j]['d'])
                       and (behind(x['sight'], order[j]['sight']) & (order[j]['sight']['near'] <= far)).any()}
    layers = [e for e in out.values() if e['draws'] or e['reads'] == UNDER_COLOUR]
    # opaque draws settle by depth whatever else is among them: the layers over opaque draws alone share one list (0310's lava
    # sheets), which the runtime draws once
    shared = [e for e in layers if e['reads'] == UNDER_ALPHA and all(is_opaque(order[j]['d']) for j in e['draws'])]
    every = set().union(*(e['draws'] for e in shared))
    for e in shared:
        e['draws'] = every
    return [dict({k: v for k, v in e.items() if k != 'draws'},
                 under=[list(n) for n in dict.fromkeys((order[j]['node'], order[j]['material']) for j in sorted(e['draws']))
                        if n != (e['node'], e['material'])]) for e in layers]


def stage_gltf(a4_bytes, name='stage', intro=None, panorama=None):
    st = a4_parse.parse_stage(a4_bytes)
    if st['errors']:
        raise ValueError('; '.join(st['errors']))
    h = st['header']
    g = Gltf()
    descs = st['descs']
    by_pos = {h['pack_start'] + d['pos']: k for k, d in enumerate(descs)}
    mats: dict[Any, int] = {k: stage_material(g, k, d) for k, d in enumerate(descs) if d['rgba'] is not None}
    uv_mats = {}                        # (descriptor, block) of a UV-animated block -> (material, op-8 animation, UV scale)
    env_mats = {}                       # env pass key -> (material, extras entry)
    last = {}                           # packet -> (descriptor, UV scale, env) of the last draw of it so far
    pk = {p['start']: p for p in st['packets']}
    batches = collections.defaultdict(lambda: _Batches(False, in_order=True))     # draw node -> its material batches
    # draw node -> its layers' runs (`_Runs`): a node that draws a blended material again after another one keeps both runs
    # (0640's node 240 and 21 nodes of 0014, 0021, 0028, 0054, 0061, 0626 merged them before)
    runs = collections.defaultdict(_Runs)
    run_mats = {}                       # a run's key -> its material
    def layer_key(node, key, mi):
        if not layered_material(g, mi):
            return key
        rk = runs[node].key(key)
        run_mats[rk] = mi
        return rk
    rest = {}
    order = []                          # the draws as `stage_under` reads them
    def drawn(dr, k, mi, pos, tris, col, env):
        order.append(dict(node=STAGE_NODE % dr['node'], at=dr['node'], material=g.j['materials'][mi]['name'],
                          d=None if k is None else descs[k], env=env, section=draw_nodes[dr['node']]['section'],
                          av=float(np.min(col[:, 3])), tri=np.asarray(pos, float)[np.asarray(tris, int).reshape(-1, 3)], sight=sight(pos),
                          takes=sub_strength(descs[k], col) if k is not None and descs[k]['blend'][0] == 'sub' else 0.0))
    nv = 0
    # skinned packets (stage-geometry.md 2.1)
    m = split(a4_bytes)[a4_parse.CHUNK_MODEL]
    draw_nodes = a4_parse.node_streams(m, h)[2]
    skin_draws = {i: a4_parse.skin_parts(m, node['skin']) for i, node in enumerate(draw_nodes) if 'skin' in node}
    state, states = light_states(st['draws'] + [part for ps in skin_draws.values() for part in ps])
    def program_of(dr):
        """The colour path of a draw's light state (0: its normal is not read)."""
        i = state.get(dr['off'], LIGHT_PLAIN)
        return states[i - 1]['program'] if i != LIGHT_PLAIN else 0
    # the nodes whose vertices carry their rest matrix (`rest_channels`): with a draw that reads the normal, the ones that can turn
    # and those with a highlight (its eye vector starts at the node's origin)
    turned = a4_parse.turned_worlds(st['anim'])
    paths = collections.defaultdict(set)
    for dr in st['draws']:
        paths[dr['node']].add(a5.PROGRAM_ENV if is_env_pass(dr) else program_of(dr))
    carried = {i for i, ps in paths.items() if 2 in ps or ps != {0} and draw_nodes[i]['world'] in turned}
    def normals_of(dr, v):
        """(directions, lengths, custom channels) of the node-local vectors `v` a draw reads as its normals: turned by the rows of
        the node's rest matrix, or left in its frame beside that matrix (`carried`), for the runtime's own rows."""
        if dr['node'] in carried:
            return *unit_vectors(v), rest_channels(dr['matrix'], len(v))
        return *unit_vectors(v @ a4_parse.normal_rows(dr['matrix'])), None
    def colour_uv(n, col, st_, k, uvscale):
        if col is not None:
            # 128 = 1.0; the colours and the alphas modulate up to 2x (the runtime clamps texel x colour like the GS;
            # `scale_bright_colours`, `scale_bright_alphas`)
            col = np.asarray(col, float) / 128.0
            if k in mats and descs[k]['blend'][0] == 'mul':
                col = np.column_stack([col[:, 3], col[:, 3], col[:, 3], np.ones(n)])    # Cd * As: As = texture alpha * vertex alpha
        uv = np.zeros((n, 2)) if st_ is None else np.asarray(st_, float)
        if k is not None and st_ is not None:
            uv = uv * a4_parse.texcoord_scale(uvscale, descs[k])                    # tiling / sprite-sheet cell
        return (col if col is not None else np.ones((n, 4))), uv

    def env_key(dr, k, base):
        """The env pass's material key (made on its first draw) and its base pass's descriptor (None without one): `base` = the
        pass before it over the same packet."""
        ad = (descs[k]['alpha'] >> 4 & 3) == GS_C_AD if descs[k]['alpha'] is not None else False
        bk = base[0] if base and base[0] in mats else None
        sc = a4_parse.texcoord_scale(dr['uvscale'], descs[k])
        ekey = ('env', k, bk if ad else None, bool(ad and base and base[2]), sc, dr['fog'])
        if ekey not in env_mats:
            tex = g.j['materials'][mats[k]]['pbrMetallicRoughness']['baseColorTexture']['index']
            env_mats[ekey] = (stage_material(g, k, descs[k], tex, '_env%d' % len(env_mats)),
                              dict(scale=list(sc), dest_alpha=bool(ad), base=None if bk is None or not ad else
                                   g.j['materials'][mats[bk]]['name'], base_env=ekey[3], fog=dr['fog']))
        return ekey, bk

    table_uvs = {}                      # (descriptor, op-8 floats, UV scale) of a UV-table block -> its material key
    def uv_key(dr, k, node, owner):
        """The key of a UV-animated draw's own material: the runtime moves the UVs of this block (`owner`) alone; the blocks of
        the UV table with one command step alike every frame and share one."""
        a, sc = dr['uv_anim'], a4_parse.texcoord_scale(dr['uvscale'], descs[k])
        key = (k, owner)
        if a['table']:
            key = table_uvs.setdefault((k, a['mode'], a['cols'], tuple(a['values']), sc), key)
        if key not in uv_mats:
            tex = g.j['materials'][mats[k]]['pbrMetallicRoughness']['baseColorTexture']['index']
            uv_mats[key] = (stage_material(g, k, descs[k], tex, '_uv%d' % len(uv_mats)), dict(a, node=STAGE_NODE % node), sc)
        return key

    strong = collections.Counter()      # (node, material key) -> its strong Cd - Cs As draws so far
    def again(dr, k, key):
        """The key of a strong Cd - Cs As draw: from the node's second of one material on a copy of the material, a layer of its
        own (`stage_under`: each draw is clamped, 0792's node 230)."""
        n = strong[(dr['node'], key)]
        strong[(dr['node'], key)] += 1
        if n == 0:
            return key
        if key not in uv_mats:
            raise ValueError('stage: strong Cd - Cs As draws of one node without a UV animation')
        copy = (k, key[1] + n)              # the block's offset (4-byte aligned) + n
        if copy not in uv_mats:
            tex = g.j['materials'][mats[k]]['pbrMetallicRoughness']['baseColorTexture']['index']
            uv_mats[copy] = (stage_material(g, k, descs[k], tex, '_uv%d' % len(uv_mats)), *uv_mats[key][1:])
        return copy

    for dr in sorted(st['draws'], key=lambda x: x['off']):
        mesh = a4_parse.draw_mesh(dr, pk)            # node-local packet -> world at rest (stage-geometry.md 3.2)
        if mesh is None or not mesh['tris']:
            continue
        n = len(mesh['pos'])
        k = by_pos.get(dr['desc'])
        col, uv = colour_uv(n, mesh['col'], mesh['st'], k, dr['uvscale'])
        up = np.tile([0.0, 1.0, 0.0], (n, 1))
        local = a4_parse.packet_mesh(pk[dr['packet']])
        nrm, ln, custom = normals_of(dr, up if local['nrm'] is None else np.asarray(local['nrm'], float))
        # the triangles are wound by the surface's own normals before the draw's take their place
        wound = orient_triangles(mesh['pos'], up if mesh['nrm'] is None else mesh['nrm'], np.asarray(mesh['tris'], int).reshape(-1, 3))
        key = k
        base = last.get(dr['packet'])
        if k is not None:
            last[dr['packet']] = (k, dr['uvscale'], dr['env'] is not None and is_env_pass(dr))
        if is_env_pass(dr) and k in mats and mesh['nrm'] is not None:
            # env pass: the runtime maps NORMAL x length (TEXCOORD_1.x) through the view; TEXCOORD_0 = the UVs of the pass before
            # it over the same packet, whose texture alpha x vertex alpha is the destination alpha of C = Ad [L]
            nrm, ln, custom = normals_of(dr, env_vectors(local, dr['env']))
            ekey, bk = env_key(dr, k, base)
            if base and bk is not None:
                _, uv = colour_uv(n, mesh['col'], mesh['st'], bk, base[1])
            batches[dr['node']].add(layer_key(dr['node'], ekey, env_mats[ekey][0]), mesh['pos'], nrm, uv, wound, col=col, wound=True,
                                    uv2=np.column_stack([ln, np.zeros(n)]), custom=custom)
            drawn(dr, k, env_mats[ekey][0], mesh['pos'], mesh['tris'], col, True)
            rest[dr['node']] = dr['matrix']
            nv += n
            continue
        if k is None:                           # no texture bound: the packet's PRIM says untextured (TME 0), blended or not (ABE)
            key = UNTEXTURED_BLEND if pk[dr['packet']]['prim'] & GS_PRIM_ABE else UNTEXTURED
            if key not in mats:
                mats[key] = g.material(key, None, alpha='BLEND' if key == UNTEXTURED_BLEND else 'OPAQUE', unlit=True)
        if dr['uv_anim'] and k in mats:
            key = uv_key(dr, k, dr['node'], dr['block'])
        if k in mats and descs[k]['blend'][0] == 'sub' and sub_strength(descs[k], col) > UNDER_SPLIT:
            key = again(dr, k, key)
        # TEXCOORD_1.x = the draw's light state (extras.sc3_light.states[x - 1]; 0 = vc alone), of a lit one with its normal's length
        # in the fraction, .y = 1 when its micro-program
        # culls the back faces (model.md 2.2 "Back-face culling"; StageShade drops them): its triangles keep that program's order
        culled = dr['program'] is not None and a5.culled_program(dr['program'])
        tris = a5.vu_strip_triangles((mesh['flag'] >> 15) & 1, mesh['flip']) if culled else wound
        mi = uv_mats[key][0] if key in uv_mats else mats.get(key)
        code = float(state.get(dr['off'], LIGHT_PLAIN))
        if program_of(dr) and local['nrm'] is not None:
            code = code + (np.minimum(ln, NORMAL_TOP) - 1.0) / NORMAL_STEP
        batches[dr['node']].add(layer_key(dr['node'], key, mi), mesh['pos'], nrm, uv, tris, col=col, wound=True, custom=custom,
                                uv2=np.column_stack([np.broadcast_to(code, n), np.full(n, float(culled))]))
        if mi is not None:
            drawn(dr, k, mi, mesh['pos'], mesh['tris'], col, False)
        rest[dr['node']] = dr['matrix']
        nv += n
    # the skinned packets: baked at the array's file pose, a spring's at its rest; the influences go to the node's extras in the order of the primitives'
    # vertices, and the runtime skins them every frame over the live array
    skins = {}
    spring_poses = {s['array']: a4_parse.spring_rest(m, s) for s in st['anim'].get('springs', [])}
    for i, sparts in skin_draws.items():
        skins[i] = collections.defaultdict(list)
        for part in sparts:
            k = by_pos.get(part['desc'])
            base = last.get(part['packet'])
            env = is_env_pass(part) and k in mats
            if k is not None:
                last[part['packet']] = (k, part['uvscale'], env)
            culled = part['program'] is not None and a5.culled_program(part['program'])
            adc = np.where(part['adc'], 0x8000, 0)
            tris = np.asarray(a5.vu_strip_triangles(part['adc'], part['flip']) if culled else a4_parse.strip_to_tris(adc),
                              int).reshape(-1, 3)
            part, tris = used_vertices(part, tris)
            skin = draw_nodes[i]['skin']
            pos, nrm = a4_parse.skin_pose(m, skin, part, spring_poses.get(skin['array']))
            n = len(pos)
            col, uv = colour_uv(n, part['col'], part['st'], k, part['uvscale'])
            uv2 = np.tile([float(state.get(part['off'], LIGHT_PLAIN)), float(culled)], (n, 1))
            mi = mats.get(k)
            if env:                     # set B's program 3 maps the skinned normal alone (840: no position term)
                k, bk = env_key(part, k, base)
                if base and bk is not None:
                    _, uv = colour_uv(n, part['col'], part['st'], bk, base[1])
                uv2 = np.tile([1.0, 0.0], (n, 1))
                mi = env_mats[k][0]
            elif part['uv_anim'] and k in mats:
                k = uv_key(part, k, i, part['off'])
                mi = uv_mats[k][0]
            part['env'] = env
            part['lit'] = env or part['light'] is not None and part['light']['program'] > 0       # reads its normal
            k = layer_key(i, k, mi)
            batches[i].add(k, pos, nrm, uv, tris, col=col, wound=culled, uv2=uv2)
            skins[i][k].append(part)
            rest[i] = np.eye(4)
            nv += n
    all_mats = {**mats, **{key: v[0] for key, v in uv_mats.items()}, **{key: v[0] for key, v in env_mats.items()}, **run_mats}
    scales = scale_bright_colours(batches.values(), all_mats, {v[0] for v in env_mats.values()})
    alphas = scale_bright_alphas(batches.values(), all_mats, set())     # an env pass's too: its Ad = At x Av of the base
    root = g.node(name)
    # one glTF node per draw node of the draw stream, geometry baked at the node's rest matrix; the runtime
    # (remake/engine/stage_anim.gd) moves it by rest^-1 x world and fades it by the node weight
    anim = st['anim']
    order.sort(key=lambda x: x['at'])                 # the draw stream's nodes, each one's draws in its list's order (stable)
    late = stage_late(order)
    nodes = []
    for i in sorted(batches):
        nn = STAGE_NODE % i
        g.node(nn, parent=root, mesh=g.mesh(nn, batches[i].primitives(all_mats)))
        nodes.append(dict(name=nn, world=anim['nodes'][i]['world'], weight=anim['nodes'][i]['weight'],
                          section=anim['nodes'][i]['section'], rest=[float(x) for x in np.asarray(rest[i]).reshape(-1)]))
        if nn in late and i not in skins:
            nodes[-1]['late'] = late[nn]
        if i in skins:
            nodes[-1]['skin'] = skin_extras(draw_nodes[i]['skin'], skins[i], batches[i])
    g.j['nodes'][root]['extras'] = {'sc3_stage_anim': stage_anim_extras(anim, nodes),
                                    'sc3_stage_tex': dict(
                                        stage_tex_extras(g, st, descs, mats, uv_mats, env_mats),
                                        **{key: [dict(material=g.j['materials'][mi]['name'], scale=s) for mi, s in sorted(x.items())]
                                           for key, x in (('colour_scales', scales), ('alpha_scales', alphas))})}
    if states:
        g.j['nodes'][root]['extras']['sc3_light'] = dict(states=states)
    fill = stage_fill(st['_chunks'])
    under = stage_under(order, fill)
    if under:
        g.j['nodes'][root]['extras']['sc3_stage_under'] = under
    if st.get('filters'):
        g.j['nodes'][root]['extras']['sc3_stage_filter'] = st['filters']
        names = collections.defaultdict(list)
        for k, mi in mats.items():
            if isinstance(k, int):
                names[k].append(g.j['materials'][mi]['name'])
        for (k, _), v in uv_mats.items():
            names[k].append(g.j['materials'][v[0]]['name'])
        masks = glow_masks(st, descs, names)
        if masks:
            g.j['nodes'][root]['extras']['sc3_glow_mask'] = masks
    fx = stage_fx_extras(st, descs, by_pos)
    if fx['objects']:
        g.j['nodes'][root]['extras']['sc3_stage_fx'] = fx
    info: dict[str, Any] = dict(vertices=nv, draws=len(st['draws']))
    w = st['wind']
    if w:
        g.j['nodes'][root]['extras']['sc3_wind'] = dict(dir=[float(v) for v in w['dir']], strength=float(w['strength']),
                                                        period=float(w['period']))
        info['wind'] = round(float(w['strength']), 3)
    lt = st['_chunks'][a4_parse.CHUNK_LIGHT] if len(st['_chunks']) > a4_parse.CHUNK_LIGHT else b''
    if lt:                                            # the light table as FUN_0022bbc0 reads it (StageLights.load_table)
        g.j['nodes'][root]['extras']['sc3_lights'] = dict(table=base64.b64encode(bytes(lt)).decode())
        info['lights'] = lt[0] if lt[1] == 2 else 0
    c = st['collision']
    if c and len(c['verts']):
        V = np.asarray(c['verts'], float).reshape(-1, 3)
        T = np.arange(len(V)).reshape(-1, 3)
        # Godot's importer turns a "-colonly" node into a static collision shape without a visible mesh
        g.node('collision-colonly', parent=root, mesh=g.mesh('collision', [dict(
            attributes={'POSITION': V, 'NORMAL': np.tile([0.0, 1.0, 0.0], (len(V), 1)), 'TEXCOORD_0': np.zeros((len(V), 2))},
            indices=T)]))
        info['collision_tris'] = len(T)
        # FUN_001bcbf0: the polygon under a fighter sets its ring-edge level (1..3 in bands at the edge, 15 = keep), which
        # drives the WindRing updraft and the danger music (model.md 5.6); index = collision triangle = Godot face index
        levels = [int(a) >> 24 & 0xF for a in np.asarray(c['attr'])[:, 0]]
        if any(lv not in (0, RING_KEEP) for lv in levels):
            ex = g.j['nodes'][root].setdefault('extras', {})
            ex['sc3_ring_levels'] = levels
        # FUN_001bf720: the surface class of the polygon under a point (byte +0xc >> 3: 0 stone .. 11 sand) picks the class
        # of the fighters' smoke (stage-geometry.md 6)
        g.j['nodes'][root].setdefault('extras', {})['sc3_surfaces'] = [int(a) >> 3 & 0x1F for a in np.asarray(c['attr'])[:, 0]]
        # FUN_001c2ad0 / FUN_00170e38: the breakable group a hit on the polygon reaches = its surface class, + 32 x the high
        # word of its third attribute when that is not 0xffff; 0 = no hit (stage-geometry.md 6)
        g.j['nodes'][root]['extras']['sc3_break_codes'] = [break_code(a0, a2) for a0, a2 in np.asarray(c['attr'])[:, [0, 2]]]
        # FUN_001be820 / FUN_001bbb48: the stage push, the floor queries and the ground pass read the table as it is
        # (header, column rows, cells, polygons; stage-geometry.md 6, 06-combat-logic.md 8.0.2), remake/engine/stage_push.gd
        raw = st['_chunks'][a4_parse.CHUNK_COLL][:c['payload']]
        g.j['nodes'][root]['extras']['sc3_collision_table'] = base64.b64encode(bytes(raw)).decode()
    snd = st['_chunks'][10] if len(st['_chunks']) > 10 else b''
    if snd[:4] == b'mmp\0':                          # the stage's SE bank (bank 3 of the SE table, tools/se_export.py)
        g.j['nodes'][root].setdefault('extras', {})['sc3_sound'] = dict(bank=se_export.bank_name(snd))
    if intro:                                        # the stage intro's camera track as it is (a4 slot K + 1, director mode 1:
        g.j['nodes'][root].setdefault('extras', {})['sc3_intro_track'] = base64.b64encode(bytes(intro)).decode()   # stage-geometry.md 7)
    if panorama:                                     # the panorama's track (a4 slot K + 3, director mode 0xd, FUN_00224628)
        g.j['nodes'][root].setdefault('extras', {})['sc3_panorama_track'] = base64.b64encode(bytes(panorama)).decode()
    g.scene([root])
    return g, info


def fx_pack_gltf(gstx_bytes, name='fx', palette_sprites=FX_PALETTE_SPRITES):
    """An effect texture set as an empty glb whose root carries `extras.sc3_fx_pack` = {sprites: {id: PNG base64}, palettes:
    {id: [PNG base64 of palette 0..13]}}: the EFFECT pool's (a2/0000, the engine's DAT_0041b0cc; motion-commands.md 5) and the
    weapon glare's (a2/0006, the set 0x42ef80; model.md 5.10, no palettes: `palette_sprites` = ()).
    Sprite id = descriptor index + 1: the engine indexes a2/0000's trailer, whose entry 0 is the extra `0x400f` word
    (gs-texture-pack.md 2.1) [C: the trail's flip-book ids 17..24 are the 8 fire frames, descriptors 16..23]; a2/0006 has no
    such word and FUN_001fd730 numbers its 15 descriptors from 0, so the set's sprite k is id k + 1 there.  A palette p of a
    sprite in `palette_sprites` is the descriptor drawn with TEX0.CBP + p (PSMT4; FUN_00119240 adds the trail's palette word,
    4 p for PSMT8) [C code]."""
    info = a2_gstx.parse(gstx_bytes)
    vram = a2_gstx.GSMem()
    for grp in info['groups']:
        for u in grp:
            if not u['stripped']:
                a2_gstx.apply_upload(vram, gstx_bytes, u)
    sprites, palettes = {}, {}
    for k, dsc in enumerate(info['descs']):
        tx = a2_gstx.tex0_fields(dsc['tex0'])
        rgba = a2_gstx.decode_texture(vram, tx, dsc['w'], dsc['h'])
        if rgba is None:
            continue
        sprites[str(k + 1)] = base64.b64encode(png_bytes(rgba)).decode('ascii')
        if k + 1 in palette_sprites:
            step = 4 if tx['psm'] == 0x13 else 1
            palettes[str(k + 1)] = [base64.b64encode(png_bytes(a2_gstx.decode_texture(vram, dict(tx, cbp=tx['cbp'] + step * p),
                                                                                       dsc['w'], dsc['h']))).decode('ascii')
                                    for p in range(FX_PALETTES)]
    g = Gltf()
    root = g.node(name, extras=dict(sc3_fx_pack=dict(sprites=sprites, palettes=palettes)))
    g.scene([root])
    return g, dict(sprites=len(sprites), palettes=len(palettes))


SELECT_TEXTURES = (('chrface', 0), ('stgthum', 1), ('two_d', 2), ('moya', 4))   # a2/0037's GS packs the select draws (docs/04 2.2.2)
SELECT_CHRPOS = 3                            # 85 records, one per fighter id: id, P1 x / y / z, P2 x / y / z (s16 hundredths)
SELECT_MOTION = 5                            # a KH11 file: chunk 1 is the clip pack of bank 2 while the select runs


def gstx_pngs(gstx_bytes):
    """Every texture of a GS texture pack as PNG base64 by descriptor index (`a2_gstx.iter_textures`, the frame numbers of
    `a2_gstx.export`); None where a texture does not decode."""
    info = a2_gstx.parse(gstx_bytes)
    out = []
    for dsc, mem in a2_gstx.iter_textures(gstx_bytes, info):
        rgba = a2_gstx.decode_texture(mem, a2_gstx.tex0_fields(dsc['tex0']), dsc['w'], dsc['h']) if mem is not None else None
        out.append(base64.b64encode(png_bytes(rgba)).decode('ascii') if rgba is not None else None)
    return out


def chrpos_records(chunk):
    """a2/0037 chunk 3 `CHRPOS` (a chunk container of 16-byte records, 16-byte aligned): [[id, P1 x, y, z, P2 x, y, z]] in
    hundredths, by id."""
    return [list(struct.unpack_from('<7h', r)) for r in split(chunk, strict=False) if len(r) >= 14]


def select_ui_gltf(bundle_bytes, name='select'):
    """The character select's UI bundle a2/0037 (docs/04 2.2.2 "The select's resources") as an empty glb whose root carries
    `extras.sc3_select` = {chrface, stgthum, two_d, moya: [PNG base64 by frame], chrpos: chrpos_records}.  WEPSELTEX (chunk 6)
    is left out: no select code reads it; MOTION (chunk 5) is `select_motions_gltf`."""
    ch = split(bundle_bytes)
    sel = {key: gstx_pngs(ch[k]) for key, k in SELECT_TEXTURES}
    sel['chrpos'] = chrpos_records(ch[SELECT_CHRPOS])
    g = Gltf()
    root = g.node(name, extras=dict(sc3_select=sel))
    g.scene([root])
    return g, dict({key: sum(1 for t in sel[key] if t) for key, _ in SELECT_TEXTURES}, chrpos=len(sel['chrpos']))


HUD_TEXTURES = 3                            # a2/0005's chunk 3 (ライフバー, "life bar"): the battle HUD's sprite pack
HUD_WEAPON_EFFECTS = 4                      # its chunk 4 `WP10` (武器効果データ, "weapon effect data", docs/09 4)


def hud_gltf(pack_bytes, name='hud'):
    """The battle HUD's sprite pack (a2/0005 chunk 3, docs/05 4.4 "The sprite pack": the bar frame, the life fill's strips, the
    burst, smoke and glow, the trophy pieces, the medals and the dots) as an empty glb whose root carries `extras.sc3_hud` =
    {textures: [PNG base64 by texture index]}; a sprite's frame byte +0x68 is the index + 1.  The same bundle's weapon effect
    data (chunk 4 `WP10`, the fighter init's ability records, docs/09 4) rides along as it is, base64, as
    `extras.sc3_weapon_effects`."""
    ch = split(pack_bytes)
    tex = gstx_pngs(ch[HUD_TEXTURES])
    ex: dict[str, Any] = dict(sc3_hud=dict(textures=tex))
    if len(ch) > HUD_WEAPON_EFFECTS and ch[HUD_WEAPON_EFFECTS][:4] == b'WP10':
        ex['sc3_weapon_effects'] = base64.b64encode(bytes(ch[HUD_WEAPON_EFFECTS])).decode()
    g = Gltf()
    g.scene([g.node(name, extras=ex)])
    return g, dict(textures=sum(1 for t in tex if t))


def screens_gltf(images, lights=b'', name='screens', sheets=None):
    """Full-screen pictures, each an a2 GS texture pack of one 640 x 448 texture (the logos of the attract loop: 0x2e CRI ADX,
    0x30 namco, 0x60 Project Soul, docs/03 2.2; the battle load's VS pictures 0x35, 0x47, 0x48 and scene 0x10's 0x32, 0x33, docs/03 2.4.1), as an empty glb
    whose root carries `extras.sc3_screens` = {slot: PNG base64};
    `images` maps the a2 slot to the file's bytes.  `lights`: the VS set-up's light table a2/0003 (FUN_001ea6a8(1): the boot's
    DAT_00429e30, a bare table whose "chunk 1" is itself), carried as `extras.sc3_lights` = {table: base64} as a stage's.
    `sheets` maps the a2 slot of a sprite sheet (a GS texture pack the screens draw by descriptor: the mode select's a2/0022,
    docs/03 2.4; or a chunk container whose chunk 0 is one: the ranking screen's a2/0118, FUN_00285ac8) to its bytes, carried
    whole as `extras.sc3_sheets` = {slot: [PNG base64 or None by descriptor]}."""
    out = {}
    for slot, b in sorted(images.items()):
        t = gstx_pngs(b)
        if t and t[0]:
            out[str(slot)] = t[0]
    extras: dict[str, Any] = dict(sc3_screens=out)
    info: dict[str, Any] = dict(screens=len(out))
    if sheets:
        extras['sc3_sheets'] = {str(slot): gstx_pngs(b if a2_gstx.is_gstx(b) else split(b)[0]) for slot, b in sorted(sheets.items())}
        info['sheets'] = {slot: len(v) for slot, v in extras['sc3_sheets'].items()}
    if lights:
        if len(lights) < 0x50 or lights[1] != 2:
            raise ValueError('screens: the VS light table is not a light table (%d bytes)' % len(lights))
        extras['sc3_lights'] = dict(table=base64.b64encode(bytes(lights)).decode())
        info['lights'] = lights[0]
    g = Gltf()
    g.scene([g.node(name, extras=extras)])
    return g, info


def staff_gltf(script, logos=b'', pictures=None, name='staff_roll'):
    """The staff roll's files (scene 0x2f, docs/03 2.4 "The staff roll") as an empty glb whose root carries `extras.sc3_staff`:
    `script` (a2/0303, the credits' record list, base64), `logos` (a2/0304, a GS texture pack: the sprites of the script's kind 0x10
    as PNG base64 by descriptor) and `pictures` {a2 slot: GS texture pack bytes} of the slide pictures a2/0305 .. 0316 (one 640 x 448
    texture each) as {slot: PNG base64}."""
    pics = {}
    for slot, b in sorted((pictures or {}).items()):
        t = gstx_pngs(b)
        if t and t[0]:
            pics[str(slot)] = t[0]
    st = dict(script=base64.b64encode(bytes(script)).decode('ascii'), logos=gstx_pngs(logos) if logos else [], pictures=pics)
    g = Gltf()
    g.scene([g.node(name, extras=dict(sc3_staff=st))])
    return g, dict(script=len(script), logos=len(st['logos']), pictures=len(pics))


EXE_BASE = 0x100000                       # the flat EE image's load address (tools/sys_font.py)
RESULTS_PACK = 0x469560                   # B03: the results' sprite pack in the executable (FUN_002bb5e8, ResuMana's +0x74)


def exe_pack(img, addr):
    """The GS texture pack the flat B03 image `img` holds at `addr`, its length from the trailer (offD + 8, gs-texture-pack.md
    2); raises ValueError when no pack starts there."""
    o = addr - EXE_BASE
    if o < 0 or o + 0x20 > len(img) or not a2_gstx.is_gstx(img[o:o + 8]):
        raise ValueError('executable 0x%x: no GS texture pack' % addr)
    end = o + struct.unpack_from('<I', img, o + 0x14)[0] + 8
    if end > len(img):
        raise ValueError('executable 0x%x: the pack runs past the image' % addr)
    return img[o:end]


def results_ui_gltf(img, name='results_ui'):
    """The results' sprite pack of the executable (B03 0x469560: the Legend summary's diagram, its points and crowns, the name
    entry's frame and the medals, docs/03 2.4 "RankKarm") as an empty glb whose root carries `extras.sc3_results` = [PNG base64
    by descriptor] (the game's sprite index, FUN_002d9cf0)."""
    sprites = gstx_pngs(exe_pack(img, RESULTS_PACK))
    g = Gltf()
    g.scene([g.node(name, extras=dict(sc3_results=sprites))])
    return g, dict(sprites=len(sprites))


def select_motions_gltf(bundle_bytes, char_bytes, common_bytes, name='fighter'):
    """a2/0037's MOTION chunk, the clip pack the fighters' bank 2 points to while the select runs (sc3_fighter_spawn: chunk 1 of
    DAT_00429d84 instead of the common set's), as `motions_gltf` clips `clip_NNN` on the skeleton of `char_bytes`.  Its chunk 0
    is byte for byte the common set's KH11 (a5/0000 chunk 0), the table the previews run: the select's player loader never loads
    a fighter's own KH11 (`sc3_player_load_task_update` state 5 returns in scene 0xb) and FUN_001e1db8 sets the common one, so
    `extras.sc3_kh11` (with `common_bytes` = a5/0000) carries it as a fighter pack does, `frames` being this pack's (bank 2)."""
    g, st = motions_gltf(split(bundle_bytes)[SELECT_MOTION], char_bytes, name, common=common_bytes)
    return g, st


def ending_gltf(a3_bytes, char_bytes, name='fighter'):
    """An a3 event scene of the Standard ending (0x4b against Abyss, 0x4c against Night Terror; docs/03 2.4.1 "The ending"): chunk 1,
    the clip pack both fighters' bank 3 points to (FUN_0028e648: FUN_001e2ed8(f, 3, chunk 1)), as `motions_gltf` clips `clip_NNN`
    on the skeleton of `char_bytes` (the bodies' bones are shared; the skeleton only serves the rest rotations), and the scene's
    own data in the root's `extras.sc3_event`: `script` = chunk 0 whole (header, the byte code at +header_size: the event
    controller runs it every frame, FUN_0028e488), `cameras` = the 16 camera tracks (chunks 2 .. 17: the event block's +0x34 table,
    command 4014), `frames` = the clips' frame counts (the pack's, as `sc3_kh11.frames`)."""
    ch = split(a3_bytes)
    g, st = motions_gltf(a3_bytes, char_bytes, name)
    node = g.j['nodes'][g.j['scenes'][0]['nodes'][0]]
    b64 = lambda c: base64.b64encode(c).decode('ascii')                           # noqa: E731
    node.setdefault('extras', {})['sc3_event'] = dict(
        script=b64(ch[0]), cameras=[b64(ch[2 + k]) if len(ch) > 2 + k else '' for k in range(16)], frames=pack_frames(ch[1]))
    st['cameras'] = sum(1 for k in range(16) if len(ch) > 2 + k and ch[2 + k])
    return g, st


def hands_gltf(pack_file, shapes, name='hands'):
    """The hand clips of a5/0002 and the executable's hand-shape table (animation.md 2.5) as an empty glb whose root carries
    `extras.sc3_hands` = {clips: [{frames, flags, shorts: base64 int16 [stored frames x 25]}], shapes: {resource id: [72]}}."""
    clips = [dict(frames=int(c['frames']), flags=int(c['flags']),
                  shorts=base64.b64encode(np.ascontiguousarray(c['shorts'], '<i2').tobytes()).decode('ascii'))
             for c in a5.hand_clips(pack_file)]
    g = Gltf()
    root = g.node(name, extras=dict(sc3_hands=dict(clips=clips, shapes={str(k): v for k, v in sorted(shapes.items())})))
    g.scene([root])
    return g, dict(clips=len(clips), shapes=len(shapes))


def main(argv):
    if len(argv) < 4 or argv[1] not in ('fighter', 'weapon', 'motions', 'stage', 'fx'):
        print(__doc__)
        return 2

    def rd(p):
        with open(p, 'rb') as f:
            return f.read()
    if argv[1] == 'fighter':
        g, info = fighter_gltf(rd(argv[2]))
    elif argv[1] == 'weapon':
        g, info = weapon_gltf(rd(argv[2]))
    elif argv[1] == 'motions':
        if len(argv) not in (5, 7):
            print(__doc__)
            return 2
        common = rd(argv[4]) if len(argv) == 7 else None
        fid = int(argv[5], 0) if len(argv) == 7 else None
        layer = a5.weapon_layer_clip(common, fid) if common else None
        g, info = motions_gltf(rd(argv[2]), rd(argv[3]), layer=layer, common=common, fighter_id=fid)
    elif argv[1] == 'fx':
        g, info = fx_pack_gltf(rd(argv[2]))
    else:
        g, info = stage_gltf(rd(argv[2]))
    size = g.write(argv[-1])
    print('%s: %d bytes %s' % (argv[-1], size, info))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
