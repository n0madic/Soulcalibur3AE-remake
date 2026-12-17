#!/usr/bin/env python3
"""Minimal glTF 2.0 binary (.glb) writer: meshes, PNG textures, node hierarchy, skins, animations (stdlib + numpy).

Only what the SC3 exporters need (tools/sc3_gltf.py).  Output is deterministic: JSON with sorted keys, buffers in call order.

    g = Gltf()
    tex = g.texture(png_bytes)
    mat = g.material('skin', tex)
    mesh = g.mesh('body', [dict(attributes={'POSITION': pos, 'NORMAL': nrm, 'TEXCOORD_0': uv}, indices=tris, material=mat)])
    root = g.node('root', mesh=mesh)
    g.scene([root])
    g.write('out.glb')
"""
import json
import struct
from typing import Any

import numpy as np

FLOAT, UBYTE, USHORT, UINT = 5126, 5121, 5123, 5125
MIN_LINEAR, MIN_MIPMAP = 9729, 9987           # sampler filters: LINEAR, LINEAR_MIPMAP_LINEAR
ARRAY_BUFFER, ELEMENT_ARRAY_BUFFER = 34962, 34963
TYPES = {1: 'SCALAR', 2: 'VEC2', 3: 'VEC3', 4: 'VEC4', 16: 'MAT4'}
DTYPES = {FLOAT: '<f4', UBYTE: 'u1', USHORT: '<u2', UINT: '<u4'}
MAX_INFLUENCES = 8                      # JOINTS_0/WEIGHTS_0 + JOINTS_1/WEIGHTS_1


class Gltf:
    def __init__(self, generator='sc3 tools/gltf.py'):
        self.j: dict[str, Any] = dict(
            asset=dict(version='2.0', generator=generator), scene=0, scenes=[], nodes=[], meshes=[], materials=[],
            textures=[], images=[], samplers=[], accessors=[], bufferViews=[], buffers=[], skins=[], animations=[])
        self.bin = bytearray()

    # ---------------------------------------------------------------- buffers
    def view(self, data, target=None):
        while len(self.bin) % 4:
            self.bin.append(0)
        v = dict(buffer=0, byteOffset=len(self.bin), byteLength=len(data))
        if target:
            v['target'] = target
        self.bin += data
        self.j['bufferViews'].append(v)
        return len(self.j['bufferViews']) - 1

    def accessor(self, arr, ctype=FLOAT, target=None, minmax=False, normalized=False):
        """arr: N x k array (k in 1, 2, 3, 4, 16) or 1-D (SCALAR)."""
        a = np.ascontiguousarray(np.asarray(arr).astype(DTYPES[ctype]))
        k = 1 if a.ndim == 1 else a.shape[1]
        acc: dict[str, Any] = dict(
            bufferView=self.view(a.tobytes(), target), componentType=ctype, count=int(a.shape[0]), type=TYPES[k])
        if normalized:
            acc['normalized'] = True
        if minmax:
            m = a.reshape(len(a), k)
            acc['min'] = [float(x) if ctype == FLOAT else int(x) for x in m.min(0)]
            acc['max'] = [float(x) if ctype == FLOAT else int(x) for x in m.max(0)]
        self.j['accessors'].append(acc)
        return len(self.j['accessors']) - 1

    # ---------------------------------------------------------------- materials
    def texture(self, png, name=None, wrap=10497, mips=True):
        """PNG bytes -> texture index (embedded image, linear filtering, `wrap` = 10497 REPEAT / 33071 CLAMP; `mips` False: the
        sampler's minFilter is LINEAR, no mip levels, which Godot's importer gives the material as `texture_filter` LINEAR)."""
        want = dict(magFilter=MIN_LINEAR, minFilter=MIN_MIPMAP if mips else MIN_LINEAR, wrapS=wrap, wrapT=wrap)
        sampler = next((i for i, s in enumerate(self.j['samplers']) if s == want), None)     # one sampler per kind, any order
        if sampler is None:
            self.j['samplers'].append(want)
            sampler = len(self.j['samplers']) - 1
        img = dict(bufferView=self.view(png), mimeType='image/png')
        if name:
            img['name'] = name
        self.j['images'].append(img)
        self.j['textures'].append(dict(source=len(self.j['images']) - 1, sampler=sampler))
        return len(self.j['textures']) - 1

    def material(self, name, texture=None, alpha='MASK', double_sided=True, unlit=False, cutoff=0.5):
        pbr: dict[str, Any] = dict(metallicFactor=0.0, roughnessFactor=1.0)
        if texture is not None:
            pbr['baseColorTexture'] = dict(index=texture)
        m: dict[str, Any] = dict(name=name, pbrMetallicRoughness=pbr, doubleSided=double_sided, alphaMode=alpha)
        if alpha == 'MASK':
            m['alphaCutoff'] = cutoff
        if unlit:
            m['extensions'] = {'KHR_materials_unlit': {}}
            self.j.setdefault('extensionsUsed', [])
            if 'KHR_materials_unlit' not in self.j['extensionsUsed']:
                self.j['extensionsUsed'].append('KHR_materials_unlit')
        self.j['materials'].append(m)
        return len(self.j['materials']) - 1

    # ---------------------------------------------------------------- geometry
    def mesh(self, name, primitives):
        """primitives: dicts with attributes {name: array} (POSITION gets min/max; JOINTS_* are written as u16),
        indices (M x 3 int) and optional material."""
        prims = []
        for p in primitives:
            attrs = {}
            for k, v in p['attributes'].items():
                if k.startswith('JOINTS_'):
                    attrs[k] = self.accessor(v, USHORT, ARRAY_BUFFER)
                else:
                    attrs[k] = self.accessor(v, FLOAT, ARRAY_BUFFER, minmax=(k == 'POSITION'))
            pr = dict(attributes=attrs, mode=4)
            if p.get('indices') is not None:
                pr['indices'] = self.accessor(np.asarray(p['indices']).reshape(-1), UINT, ELEMENT_ARRAY_BUFFER)
            if p.get('material') is not None:
                pr['material'] = p['material']
            prims.append(pr)
        self.j['meshes'].append(dict(name=name, primitives=prims))
        return len(self.j['meshes']) - 1

    def node(self, name, parent=None, translation=None, rotation=None, scale=None, matrix=None, mesh=None, skin=None, extras=None):
        n: dict[str, Any] = dict(name=name)
        if matrix is not None:
            n['matrix'] = [float(x) for x in np.asarray(matrix).T.reshape(-1)]          # column-major
        if translation is not None:
            n['translation'] = [float(x) for x in translation]
        if rotation is not None:
            n['rotation'] = [float(x) for x in rotation]
        if scale is not None:
            n['scale'] = [float(x) for x in scale]
        if mesh is not None:
            n['mesh'] = mesh
        if skin is not None:
            n['skin'] = skin
        if extras:
            n['extras'] = extras
        self.j['nodes'].append(n)
        i = len(self.j['nodes']) - 1
        if parent is not None:
            self.j['nodes'][parent].setdefault('children', []).append(i)
        return i

    def skin(self, joints, inverse_bind, name=None, skeleton=None):
        """joints: node indices; inverse_bind: list of 4x4 (row-major numpy) matrices."""
        ibm = np.array([np.asarray(m).T.reshape(-1) for m in inverse_bind])
        s = dict(joints=list(joints), inverseBindMatrices=self.accessor(ibm, FLOAT))
        if name:
            s['name'] = name
        if skeleton is not None:
            s['skeleton'] = skeleton
        self.j['skins'].append(s)
        return len(self.j['skins']) - 1

    def animation(self, name, channels):
        """channels: list of (node, path, times[N], values[N x k]); path in translation / rotation / scale; LINEAR."""
        samplers, chans = [], []
        cache = {}
        for node, path, times, values in channels:
            key = np.asarray(times, dtype='<f4').tobytes()
            if key not in cache:
                cache[key] = self.accessor(np.asarray(times), FLOAT, minmax=True)
            samplers.append(dict(input=cache[key], output=self.accessor(np.asarray(values), FLOAT), interpolation='LINEAR'))
            chans.append(dict(sampler=len(samplers) - 1, target=dict(node=node, path=path)))
        self.j['animations'].append(dict(name=name, samplers=samplers, channels=chans))
        return len(self.j['animations']) - 1

    def scene(self, roots, name='scene'):
        self.j['scenes'].append(dict(name=name, nodes=list(roots)))
        return len(self.j['scenes']) - 1

    # ---------------------------------------------------------------- output
    def glb(self):
        j = {k: v for k, v in self.j.items() if v != []}
        while len(self.bin) % 4:
            self.bin.append(0)
        if self.bin:                    # a file without binary data has no buffer and no BIN chunk (byteLength >= 1)
            j['buffers'] = [dict(byteLength=len(self.bin))]
        js = json.dumps(j, sort_keys=True, separators=(',', ':')).encode()
        js += b' ' * (-len(js) % 4)
        binc = struct.pack('<II', len(self.bin), 0x004E4942) + bytes(self.bin) if self.bin else b''
        total = 12 + 8 + len(js) + len(binc)
        return struct.pack('<III', 0x46546C67, 2, total) + struct.pack('<II', len(js), 0x4E4F534A) + js + binc

    def write(self, path):
        data = self.glb()
        with open(path, 'wb') as f:
            f.write(data)
        return len(data)


def read_glb(data):
    """(json dict, binary chunk) of a .glb (used by the tests and `convert verify`)."""
    magic, ver, total = struct.unpack_from('<III', data, 0)
    if magic != 0x46546C67 or ver != 2 or total != len(data):
        raise ValueError('not a glTF 2.0 binary')
    jl, jt = struct.unpack_from('<II', data, 12)
    if jt != 0x4E4F534A:
        raise ValueError('first chunk is not JSON')
    j = json.loads(data[20:20 + jl])
    p = 20 + jl
    if p == len(data):
        return j, b''
    bl, bt = struct.unpack_from('<II', data, p)
    if bt != 0x004E4942:
        raise ValueError('second chunk is not BIN')
    return j, data[p + 8:p + 8 + bl]


def accessor_array(j, binc, idx):
    """Decode accessor `idx` into a numpy array (N x k)."""
    a = j['accessors'][idx]
    v = j['bufferViews'][a['bufferView']]
    k = {v_: k_ for k_, v_ in TYPES.items()}[a['type']]
    dt = np.dtype(DTYPES[a['componentType']])
    off = v.get('byteOffset', 0) + a.get('byteOffset', 0)
    n = a['count'] * k
    if off + n * dt.itemsize > v.get('byteOffset', 0) + v['byteLength']:
        raise ValueError('accessor %d exceeds its buffer view' % idx)
    arr = np.frombuffer(binc, dtype=dt, count=n, offset=off)
    return arr.reshape(a['count'], k) if k > 1 else arr


def limit_influences(joints, weights, n=MAX_INFLUENCES):
    """Keep the n largest weights of one vertex (renormalised); returns (joints[n], weights[n]) padded with zeros."""
    order = sorted(range(len(weights)), key=lambda i: -weights[i])[:n]
    js = [joints[i] for i in order]
    ws = [weights[i] for i in order]
    s = sum(ws)
    ws = [w / s for w in ws] if s > 0 else ws
    return js + [0] * (n - len(js)), ws + [0.0] * (n - len(ws))
