class_name GsFog
extends RefCounted
## The GS's depth fog of the model pipeline (docs/formats/root-a4.md 4.2; B03 addresses).  The stage's light table (a4 chunk 2)
## holds it: u16 +2 on, f32 +0x14 near, +0x18 far, +0x1c / +0x20 the share of the draw's own colour left at the far / near
## distance, +4 the fog colour's HSV.  FUN_00252158 clamps them into the evaluator (+0x5c .. +0x6c, +0x540; StageLights.load_table),
## FUN_00147df0 hands them to every frame's render context, the colour times channel 0's factors, and FUN_0010a940 writes FOGCOL.
## Op 0xb with mode bit 2 clear (`fogged`; the micro-programs 0 .. 5, PRIM with FGE) loads vf17.w / vf18.w / vf15.xy, from which
## the programs send each vertex the fog word
##   F = clamp((w + b) k), k = (F_far - F_near) / (far - near): F_near at the view depth `near`, F_far at `far`
## and the GS interpolates F over the triangle on the screen, without perspective, and mixes after the texture function:
##   C = (F Cs + (255 - F) FOGCOL) / 255, As unchanged.
## With mode bit 2 the programs 6 .. 11 draw without a fog word (FGE 0).  A `Cd x As` layer has no Cs: nothing to fog.
## The stage's draws alone: the model loader takes the fog off every draw of a fighter or weapon (FUN_0014abc8: op 1's arg bit
## 0x80 set, the packets' FGE cleared), whatever their files hold.
## Not under --light=off, which draws without the light table.
## Regression: 41 of the 65 stages' tables turn it on, and the port drew all of them without it (0792's sky 30 levels too dark).

const MODE_NO_FOG := 4                    # op 0xb's mode bit
const NEAR_MIN := 0.08                    # FUN_00252158's clamp of the two distances
const FAR_MAX := 10000.0
const TABLE_MIN := 0.01                   # both distances below it: off
const OFF := {colour = Vector3.ZERO, span = Vector4(0.0, 1.0, 1.0, 1.0)}   # span: near, far, F_near, F_far (1 = 255)
## In a vertex shader `fog_vary(w, span)` of the view depth w; in the fragment shader `fog_mix(c, colour, varying)`.  F x w over
## w, both interpolated with perspective, is the F the GS interpolates without.
const GLSL := """
vec2 fog_vary(float w, vec4 span) {
	float f = mix(span.z, span.w, clamp((w - span.x) / (span.y - span.x), 0.0, 1.0));
	return vec2(f, 1.0) * w;
}

vec3 fog_mix(vec3 c, vec3 fog, vec2 v) {
	return mix(fog, c, clamp(v.x / v.y, 0.0, 1.0));
}
"""


## Whether a draw with op 0xb's `mode` takes the fog.
static func fogged(mode: int) -> bool:
	return mode & MODE_NO_FOG == 0


## The share of the draw's own colour at the view depth `w` (F / 255).
static func share(w: float, span: Vector4) -> float:
	return lerpf(span.z, span.w, clampf((w - span.x) / (span.y - span.x), 0.0, 1.0))


## The fogged colour of `c` at the view depth `w` (tests: the shaders' on the CPU).
static func mix_colour(c: Vector3, w: float, fog: Dictionary) -> Vector3:
	return (fog.colour as Vector3).lerp(c, share(w, fog.span))
