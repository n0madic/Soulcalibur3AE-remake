class_name BattleLoadView
extends RefCounted
## The battle load's pictures in the viewer's bout (BoutViewer.loading, docs/03 2.4.1 "The battle load"): its screen (LoadScreen:
## the VS picture and NOW LOADING), the VS draw mode from the VS set-up to the load's end (the posed fighters alone before the
## picture, a quad behind them, the VS light table) and the load's tasks of the modes 0x1b / 0x1a (the Legend intro LegendLoad,
## the help window LoadHelp) with the attract director's PROFILE panel, drawn on a canvas under the battle texts, which outlives
## the load (the panel shows through the fight).  The load's stage clocks are the viewer's (BoutViewer._loading_frame,
## _stage_clock, _stage_in).

const VS_FIGHTER_LAYER := 1 << 18          # the fighters' models while the VS draw mode runs (the camera sees only them, ...)
const VS_BACKDROP_LAYER := 1 << 19         # ... and the picture behind them)
const VS_BACKDROP_DISTANCE := 100.0        # the picture's quad before the camera (far behind the fighters, 1.7 .. 1.9 m away)
## The picture's texels as the frame buffer's values (GammaFrame), black without a picture.
const VS_BACKDROP_SHADER := """
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
uniform sampler2D tex : filter_linear;
uniform bool shown = false;
void fragment() {
	ALBEDO = shown ? texture(tex, UV).rgb : vec3(0.0);
}
"""
const ALL_LAYERS := 0xfffff

var host: BoutViewer                   # the viewer: its bout, rigs, camera, lights, HUD layer and the run's Legend data
var loading_screen: LoadScreen         # a game's new battle: the battle load's screen while RoundFlow.loading()
var vs_posed := false                  # the battle load's VS draw mode applied (BattleLoad.posed, vs_scene)
var vs_backdrop: MeshInstance3D        # the VS picture behind the fighters (a quad on VS_BACKDROP_LAYER before the camera)
var vs_saved := {}                     # what the VS draw mode changed: the camera's cull mask and compositor
var legend_load: LegendLoad            # the battle load's tasks of the modes 0x1b / 0x1a from the load counter's frame 0: the
var load_help: LoadHelp                # Legend intro (levels, Diagrams) and the help window
var canvas: Control                    # their sprites and windows, under the battle texts (_draw_tasks)


func _init(h: BoutViewer) -> void:
	host = h


## A new battle's load: no task of an earlier one.
func clear_tasks() -> void:
	legend_load = null
	load_help = null


## The battle load's screen (BattleLoad, LoadScreen): its VS picture and NOW LOADING where the game draws them.
func show() -> void:
	var hud_layer := host.hud_layer
	if loading_screen == null and hud_layer:
		loading_screen = LoadScreen.new()
		hud_layer.add_child(loading_screen)
		hud_layer.move_child(loading_screen, 0)         # under the HUD and the texts (the VS texts draw over the picture)


## One frame of the load's screen: shown while the load runs, the picture while its sprite task lives (black before and after);
## from the VS set-up to the load's end (BattleLoad.posed) the picture stands behind the fighters (vs_scene) and the screen draws
## only the bars outside the 4:3 frame and NOW LOADING; its stage half is the viewer's (BoutViewer._loading_frame).
func frame(ld: BattleLoad) -> void:
	var posed := ld != null and ld.posed
	if posed != vs_posed:
		vs_scene(posed)
	if loading_screen == null:
		return
	loading_screen.visible = ld != null
	if ld:
		var pic := ld.picture() if ld.showing() else -1
		loading_screen.show_frame(pic, ld.loading_text(), posed)
		if posed:
			_backdrop_frame(pic)


## The VS draw mode (DAT_00391a8c, BattleLoad.posed) on / off: the game tags each model's draw so that the picture fills only the
## pixels no fighter covers [L]; the port shows the fighters alone before the picture (the camera's cull mask on the fighters'
## layer and the backdrop's; the stage's glow and haze off: the camera's compositor keeps its GammaFrame alone,
## GammaFrame.decoding) and runs the VS light table (a2/0003: LoadScreen.vs_lights,
## FUN_001ea6a8(1)) until the stage load's (BoutViewer._stage_in), then the stage's table again at the end (FUN_0022b770 on the stage's chunk
## 2), which refills the light pool in the same order: the light tasks born at the stage load (LgtLight, MeteoSun) keep their lights.
## Regression: the VS draw mode took the whole compositor off, its GammaFrame with it, and the picture and the posed fighters
## showed undecoded (each value v as linear_to_srgb(v): the picture washed out).
func vs_scene(on: bool) -> void:
	vs_posed = on
	for r in host.rigs:
		_vs_layers(r.node, on)
	var camera := host.camera
	if camera:
		if on:
			vs_saved = {cull = camera.cull_mask, compositor = camera.compositor}
			camera.cull_mask = VS_FIGHTER_LAYER | VS_BACKDROP_LAYER
			camera.compositor = GammaFrame.decoding(camera.compositor)
		else:
			camera.cull_mask = vs_saved.get("cull", ALL_LAYERS)
			camera.compositor = vs_saved.get("compositor")
	if vs_backdrop:
		vs_backdrop.visible = on
	var lights := host.lights
	if lights:
		var table := LoadScreen.vs_lights() if on else host.stage_light_table
		if not table.is_empty():
			lights.load_table(table)
			lights.sun = Vector4(0, 0, 0, 1)


## The fighters' models on (or off) the VS layer, besides the layers they have.
static func _vs_layers(n: Node, on: bool) -> void:
	if n is VisualInstance3D:
		var v := n as VisualInstance3D
		v.layers = (v.layers | VS_FIGHTER_LAYER) if on else (v.layers & ~VS_FIGHTER_LAYER)
	for c in n.get_children():
		_vs_layers(c, on)


## The VS picture `pic` (-1: none, black) on a quad VS_BACKDROP_DISTANCE before the camera, as large as the 4:3 frame
## (BoutHud.fit_rect) of the camera's view.
func _backdrop_frame(pic: int) -> void:
	var camera := host.camera
	if camera == null:
		return
	if vs_backdrop == null:
		vs_backdrop = MeshInstance3D.new()
		vs_backdrop.mesh = QuadMesh.new()
		vs_backdrop.layers = VS_BACKDROP_LAYER
		vs_backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = Shader.new()
		mat.shader.code = VS_BACKDROP_SHADER
		vs_backdrop.material_override = mat
		camera.add_child(vs_backdrop)
	var tex: Texture2D = LoadScreen.pictures().get(pic)
	var mat := vs_backdrop.material_override as ShaderMaterial
	mat.set_shader_parameter("tex", tex)
	mat.set_shader_parameter("shown", tex != null)
	var vp := host.get_viewport().get_visible_rect().size
	var fit := BoutHud.fit_rect(vp)
	var h := 2.0 * VS_BACKDROP_DISTANCE * tan(deg_to_rad(camera.fov) * 0.5) * fit.size.y / vp.y
	(vs_backdrop.mesh as QuadMesh).size = Vector2(h * fit.size.x / fit.size.y, h)
	vs_backdrop.position = BoutCamera.screen_centre(camera, VS_BACKDROP_DISTANCE)   # a 2D picture: on the pixels' edges
	vs_backdrop.visible = true


## The battle load's tasks of the modes 0x1b / 0x1a (B03 FUN_001a7e70 case 2 at the load counter's frame 0, beside the VS set-up):
## the Legend intro (LegendLoad: both sides' levels and Diagrams) and the help windows (LoadHelp: the run's
## battle and need, the training's time left), each a task of the scene run after its step (Bout.world_step's round); the
## intro's texts go after the battle texts of the frame (RoundFlow.text), its Diagrams and the windows to `canvas`.
func tasks() -> void:
	var bout := host.bout
	var hud_layer := host.hud_layer
	var legend_hud := host.legend_hud
	var mode := bout.vm.gs16(HitReact.G_MODE_ID)
	if bout.round.load != null and bout.vm.gs32(BattleLoad.G_COUNTER) == 0:
		if mode == GameFlow.MODE_LEGEND:
			var st := [PackedByteArray(), PackedByteArray()]
			var lv: Array = legend_hud.get("levels", [1, 1]).duplicate()
			for k in mini(host.legend_stats.size(), 2):
				st[k] = PackedByteArray(host.legend_stats[k])
			if host.human_side() == 1:                       # FUN_001a6b20: each side's own, the run's on the human's
				st.reverse()
				lv.reverse()
			legend_load = LegendLoad.new(lv, st)
			load_help = LoadHelp.legend(int(host.run_in.get("battle", 0)), host.legend_need)
		elif mode == GameFlow.MODE_TRAINING:
			load_help = LoadHelp.training(bout.vm.gs32(Training.G_TIME))
	if legend_load:
		legend_load.step(bout.vm.gs16(BattleLoad.G_PROFILE))
		if legend_load.dead:
			legend_load = null
	if load_help:
		load_help.step(bout.round.phase(), bout.vm.gs32(RoundFlow.G_PHASE_TIME), mode,
				bout.vm.gs32(RoundFlow.G_RESULT_LOCK) != 0)
		if load_help.dead:
			load_help = null
	if bout.round.load_vs and bout.round.text:        # FUN_0019fd40's texts (the Legend record's name from the run's panel)
		bout.round.load_vs.record_name = str(legend_hud.get("name", ""))
		bout.round.text.draws.append_array(bout.round.load_vs.draws(SysFont.shared()))
	if legend_load and bout.round.text:
		bout.round.text.draws.append_array(legend_load.draws(SysFont.shared()))
	var panel := bout.director.panel                  # the attract director's PROFILE task (stepped by the director)
	if panel and bout.round.text:
		bout.round.text.draws.append_array(panel.draws(SysFont.shared()))
	if (legend_load or load_help or panel) and canvas == null and hud_layer and host.battle_text_view:
		canvas = Control.new()
		canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
		canvas.draw.connect(_draw_tasks)
		hud_layer.add_child(canvas)
		hud_layer.move_child(canvas, host.battle_text_view.get_index())
	if canvas:
		canvas.queue_redraw()


## The load tasks' Diagrams (ResultsView.draw_diagram at LegendLoad.DIAGRAM_SCALE) and the help window on the 640 x 448 frame.
func _draw_tasks() -> void:
	var r := BoutHud.fit_rect(canvas.size)
	canvas.draw_set_transform_matrix(Transform2D(0, r.size / BoutHud.SCREEN, 0, r.position))
	if legend_load and legend_load.diagrams_shown():
		for k in 2:
			ResultsView.draw_diagram(canvas, LegendLoad.DIAGRAM_AT[k], legend_load.stats[k], ResultsView.sprites(),
					LegendLoad.DIAGRAM_SCALE)
	var w := load_help.shown() if load_help else null
	if w:
		w.draw(canvas, SysFont.shared())
	var bout := host.bout
	if bout and bout.director.panel:
		_draw_profile(bout.director.panel, Transform2D(0, r.size / BoutHud.SCREEN, 0, r.position))
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)


## PROFILEK's boxes, medal, trophy (the HUD pack's, `battle_hud`'s textures) and Diagram under `xf` (ProfilePanel), behind the
## battle texts.
func _draw_profile(pp: ProfilePanel, xf: Transform2D) -> void:
	for d in pp.boxes(SysFont.shared()):                 # mixed, the GS's alpha past 1 cut (BattleTextView.draw_tri)
		for piece in BattleTextView.split_tri(d.tri.points, d.tri.colors):
			canvas.draw_polygon(piece[0], piece[1])
	var battle_hud := host.battle_hud
	for s in pp.sprites():
		if s.has("hud"):
			var tex: Texture2D = battle_hud.tex[s.hud] if battle_hud and s.hud < battle_hud.tex.size() else null
			if tex:
				canvas.draw_texture_rect(tex, BoutHud.sprite_rect(s.at, s.half, BoutHud.CENTRED), false, s.colour)
		else:
			ResultsView.draw_sprites(canvas, xf, [s], SysFont.shared())
	if pp.diagram_shown():
		ResultsView.draw_diagram(canvas, pp.diagram_at(), pp.stats(), ResultsView.sprites(), ProfilePanel.K_DIAGRAM_SCALE)
