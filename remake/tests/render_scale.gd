extends SceneTree
## The viewer's bout drawn at a share of the viewport's width and height (DEVICE OPTIONS' 3D SCALE, ScreenFit:
## Viewport.scaling_3d_scale),
## run with a display, not headless:
##   SC3_SCALE_3D=50 godot --path remake --resolution 1280x720 --fixed-fps 60 --script res://tests/render_scale.gd -- \
##       --training --camera=bout --stage=res://assets/stage_0428.glb --screenshot=<png> --shot-frames=150 [--filter=off]
## The root's 3D scale set from SC3_SCALE_3D (%, 100 without it), then the viewer (res://viewer/viewer.tscn) on the command line's
## arguments; its --screenshot writes the picture and quits.  The pictures of a glow stage (0428) and a haze stage (0310) at 50 %
## against 100 % and against their filters off show whether StageGlow, StageHaze and GammaFrame (all on the render buffers'
## internal size) still draw at a lower scale (README "Phones' screens").

const VIEWER := "res://viewer/viewer.tscn"


func _initialize() -> void:
	var pct := OS.get_environment("SC3_SCALE_3D").to_int() if OS.has_environment("SC3_SCALE_3D") else 100
	root.scaling_3d_scale = clampi(pct, 10, 100) / 100.0
	print("3D scale ", root.scaling_3d_scale)
	change_scene_to_file(VIEWER)
