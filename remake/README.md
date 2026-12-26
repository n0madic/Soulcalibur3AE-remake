# remake/ - Godot 4 project

Godot 4.7 project of the remake (`docs/08-remake-plan.md`). Phase 1 shows one stage, one fighter (skinned, armour, weapon) and its motion
clips at the original scale; it is the visual check of the asset pipeline (`tools/convert.py`, `tools/sc3_gltf.py`). The `__SWING`
bones (hair, sleeves, belts, hakama, armour plates, and the tassels, ribbons and flags of the weapons) run the engine's spring physics
(`engine/swing.gd`) in the stage's wind (`engine/wind.gd`); a fighter whose motion asks for it keeps its hands on the clip's IK
targets, whatever the weapon (`engine/hand_ik.gd`, docs/formats/animation.md 4), and the gloss pass of armour and blades is the stage's env shader
(`--env=off`). `engine/start.gd` is the bout start placement (stage start table and
FUN_001aef88) the viewer stands the fighter on; `engine/stage_anim.gd` runs the stage's node streams (rocking ships, gears, clock
hands, camera zones and fades, occluders), the instance motion, the gimmick clip players, launchers and bats, the kind-3 movers (eagles, river banks)
and the skinned stage packets; `engine/stage_tex.gd` scrolls the stage UVs, steps the sprite sheets and plays the texture
flip-books. What phase 1 leaves open, sorted by the phase that takes it: `docs/08-remake-plan.md` 5.2.

## Run

```bash
make assets            # whole DVD -> work/dvd/assets (needs `make extract ISO=...` once)
make audio             # voice.afs / bgm.afs -> work/dvd/audio_out/audio (WAV, GBs; needs `make extract` first): the BGM, the voice lines, the jingle
make import            # copies every converted stage, fighter, weapon and motion pack and the select's files to remake/assets and imports them
                       # (links work/dvd/audio_out/audio as remake/assets/audio when `make audio` was run, else the music and the voices stay silent)
                       # and writes remake/assets/data: the MODE DATA table and, from the executable, the fighter-info records (fighter_info.bin)
                       # and the character select smoke's emitter strings (smoke_tables.json)
/Applications/Godot.app/Contents/MacOS/Godot --path remake   # the arcade (the project's main scene res://game/arcade.tscn): boot (the cabinet's SETUP check is skipped: `GameFlow.skip_setup`), attract, modes, runs (docs/08 phase 5)
/Applications/Godot.app/Contents/MacOS/Godot --path remake res://viewer/viewer.tscn   # the viewer (its flags below go after `--`; they need this scene path)
/Applications/Godot.app/Contents/MacOS/Godot --path remake res://select/select.tscn   # the character select (needs make import)
/Applications/Godot.app/Contents/MacOS/Godot --path remake res://select/select.tscn -- --legend   # the Legend mode's select, then the run
make run-release       # the arcade on Godot's release export template, the faster engine build ("Speed" below)
make run-release SCENE=res://viewer/viewer.tscn ARGS="--training --camera=bout"   # another scene and its flags on it
make bench             # a bout's frame times on the editor binary; `make bench-release` on the release template
```

The lines above name the macOS editor binary of Godot 4.7, which is also the Makefile's default.  Another binary or
system: run that binary the same way, and give it to make as `GODOT=<path>` (`make import GODOT=/usr/local/bin/godot`;
every target that runs Godot reads it: `import`, `test-godot`, `release-engine`, `bench`, `pack`, `android`, `ios`).
`release-engine` / `run-release` / `bench-release` take the release template of the system they run on (macOS, Linux,
Windows) from `TEMPLATES=<folder>`, by default Godot's own export templates of the version `GODOT` reports.

### Speed

The release engine: the editor binary above is Godot's debug build, and the export template of the same version (the editor's
"Manage Export Templates" installs them) runs the port's GDScript faster.  `make release-engine` puts the template's binary into
`work/release` beside links to the entries of `remake/` (the template takes no `--path` and no scene argument, and finds the
project beside its own file; a `SCENE=` goes through an `override.cfg` there), `make run-release` runs it
(`tools/release_engine.py`).  On Windows (`make` in Git Bash or MSYS2, `PY="python -I"` if there is no `python3`) the folders
are junctions and the files copies, and the console wrapper starts the engine, so that its output reaches the terminal.
Checked: macOS (the picture at a fixed frame rate is the same from a new folder and from one the older `ln` recipe linked);
the Linux template headless in an x86_64 Debian container (the arcade and the viewer load, no script errors); the Windows
template under Wine, with Wine's junctions (the arcade loads, `SC3_BENCH` prints its report).  Not run on a Linux or Windows
machine: the junctions are made by Python's `_winapi.CreateJunction`, which has never run here.
`RENDER_THREAD=separate` on `run-release`, `bench` and `bench-release` passes `--render-thread separate`: Godot draws on a
thread of its own, which takes the renderer's draw out of a frame.  It is opt-in, as Godot 4.7 calls that mode experimental
("it can lead to project crashes or instability") and prints errors of its own in it: one at the exit (`finalize`), and
"p_image->is_empty()" for a `Label` with a font outline (the viewer's debug label; a bare scene with such a label prints them
too).  The port's own part of it is checked: the picture equals the main thread's and the compositor effects free their
rendering-device objects on the render thread (`tools/test_render_thread.py`, `SC3_RENDER_THREAD=0428,0310` with a display).

`make bench` (`remake/viewer/frame_bench.gd`, on by the environment's `SC3_BENCH=<drawn frames>` in any bout, a flow's too)
times the fight phase's frames of the viewer's training bout without vertical sync (`SC3_BENCH_VSYNC=1` keeps it) and prints, in ms, a drawn frame by the VM
ticks it ran, the nodes' and the viewer's parts (VM tick, springs, stage and light steps) and the engine's rest;
`BENCH_SCENE="--training --camera=bout --stage=res://assets/stage_0428.glb ..."` picks the bout by the viewer's flags,
`BENCH_FRAMES` the frames (900), `SC3_BENCH_WARMUP` the fight frames skipped first (180).  `BENCH_FIXED=1` (`--fixed-fps 60`) gives
every drawn frame one VM tick whatever it cost: two builds then measure the same frames, and runs repeat within 0.1 ms.

### The arcade, the select and the viewer

The arcade (`game/arcade.gd`, the autoload `Arcade` over `engine/game_flow.gd`; docs/03 2.2 - 2.4.1, docs/08 phase 5): the game's scene
manager runs the boot chain, the attract loop (logos, title, the ranking screen's six pages, the attract bouts of the rotation
fighter and of the Legend bosses), the join (credits, free play) and the mode select (STANDARD, VERSUS, LEGEND, TRAINING, its 20-second
timer; the logos, the title's stage 0778 `game/title_view.gd` and the mode select's stage, sprites, windows and Legend panel
`game/mode_select_view.gd` drawn as the game does, as is the ranking screen: the last bout's stage under the director's panorama and
the page's rows sliding in on the sheet a2/0118, `game/ranking_view.gd`; the repeat of a held direction 20 / 12 frames there; each of these
stages, the select's background and its previewed stage run their effect objects, screen filters, gimmick sounds and smokes as an arena
does, `engine/stage_run.gd`, the sounds behind the game's gate and buses: heard only in the title and the ranking with SOUND IN ATTRACT
MODE on), then each mode through the select and the bouts: the Standard run (`engine/standard_run.gd`: the opponents' ladder, the stage
clock, continue, the results and the ranking name entry `engine/name_entry.gd` into `engine/rankings.gd`), versus (a challenger stops a
one-player game; champion's wins, `engine/versus_record.gd`), the Legend run (`game/legend_flow.gd`) and training (`engine/training.gd`:
the timed game, the computer's modes). In the flow's bouts the AI drives the computer's sides (`engine/ai.gd` with all 69 of its
tactics, docs/07 1.6 - 1.13, phase 6). Controls: the pads below; 5 / 6 = coin, Esc the pause menu (`game/pause_menu.gd`, a menu of the remake's own drawn with the game's windows and system font, the game paused: CONTINUE, GAME OPTIONS (the game options below in the menu, back to it on leaving; F2 too), RETURN TO TITLE (the game in hand dropped, a fresh flow on the same settings and credits at the title, faded in from black; the Legend table and the rankings as saved), EXIT GAME; Up / Down and A / B / K / Start or Enter of either pad, Esc again continues; under the flow Esc no longer steps back from the stage select (Backspace does) nor ends a Legend run's last screen). The operator's settings (`engine/operator_settings.gd`: the test menu's game options, docs/04 5.1: difficulty, fight count, life
bar, round time, training time, neutral guard, character change, stage select in versus, the coin settings, the board's area) are kept
in `user://operator.cfg`; each bout takes a copy and sets itself up from it per mode (`Bout.match_setup`, FUN_001a0868). The rankings
are kept in `Rankings.SAVE_PATH`. The area picks the language of the system texts (`engine/text_bank.gd` on `text_bank.glb`, the
executable's two text banks, `tools/text_bank.py`; Japanese only on the select so far). Flags: `--coins` (free play off, a credit per
coin), `--title` (start at the title screen), `--set=ITEM=VALUE` (change one setting of `OperatorSettings.ITEMS` and save it: a flag on / off, a number one of its list, anything
else is refused with a warning; e.g.
`--set=round_time=60`, `--set=neutral_guard=on`, `--set=area=0` for Japanese; the test menu screens are not ported; F2 opens the
remake's own game options instead, `game/settings_menu.gd`: drawn with the game's windows and system font (a GAME OPTIONS banner over two
columns of rows grouped by mode: STANDARD, LEGEND, TRAINING / VS GAME, GENERAL, then DEFAULT SETTINGS and EXIT), the game paused, the
test menu's items the remake reads (not the coin items, the area or BARCODE & PASSWORD), Up / Down of either pad move the cursor (down
one column into the other), Left / Right change the value, A / B / K / Start or Enter step it on or take DEFAULT SETTINGS / EXIT, the
mouse picks a row (a left click steps on, a right click back), each change saved at once, a running bout keeping its own until the
next; Esc or F2 closes it; the start says so for about 6 s at the frame's foot in the game's small
system font, `game/settings_hint.gd`, a text of the remake's own; the game's FREE PLAY is not shown, the remake being always free,
`CreditPrompts.credit_text`),
`--console-attract` / `--console-attract=all` / `--console-attract=off` (the console's attract step 2: every third attract bout, in turn
the exhibition a3 0xa1 and the demonstrations of Zasalamel, Tira and Setsuka, each followed by the NAMCO logo; `=all` plays after the
exhibition every fighter's demonstration, the 25 of MODE DATA, `EnbuDemo.all_fighters`, which the console does only in its theatre, never in the attract; `GameFlow.console_step`, docs/03 2.3; the
arcade's own attract has no such step, so its place, every third attract bout, is the remake's choice; without any of them the release build
(`make run-release`, the export template) plays it with all 25 demonstrations (`=all`) and a debug run (the editor binary, the tests)
does not, `Arcade.console_attract_of`), `--demo-reel` (the exhibition and the 25 demonstrations back to back from the start, about
16 minutes a lap, with no other attract bout and no logo, title or ranking screen between them, `GameFlow.demo_reel`; a remake option,
no game path plays them so; Left / Right end the playing piece for the one before / after it, wrapping both ways,
`GameFlow.reel_step`; the pieces run without text: no PRESS START, DEMONSTRATION or credit line, `GameFlow.overlay`, and no
"PRESS F2 FOR GAME OPTIONS" at the start, F2 opening them all the same; a join plays a game as ever), `--now-loading` (keep the console's load screen before the
exhibition and the demonstrations, the VS picture with NOW LOADING for 173 frames; by default the remake skips it, its files being
in before the bout, `BattleLoad.quick_screens`),
`--touch` (the touch controls on a desktop, played with the mouse's touches: below, "Touch controls"),
`--arcade-shot=<png>` with `--shot-frames=N` (save the window after N frames and quit). The results (scene 0x36) show the human
fighter's parchment under RankStan's stage records and count-up or RankTrai's six rows (`engine/results_screen.gd`).

The character select (`select/select.gd`, state and rules in `engine/select_model.gd`; docs/08 phase 4): the game's own grid (`Roster.GRID`, B03 0x4d2c40:
30 cells, 10 x 3, with Hwang and Li Long and without Inferno, Abyss and Night Terror; the holes in the top row are skipped; `docs/04-content-tables.md` 2.2.2), each
side's cursor moving along the game's neighbour table (a held direction repeats after 20 frames, then every 12), variant and weapon (`engine/roster.gd`: the file slots of (fighter id, k, weapon w), 2.2.1), then
the stage select, then the bout in the viewer (Backspace there returns to the select). P1 starts on Zasalamel and P2 on Tira in costume B, a
later select of the game where the cursors stood; each cell keeps the variant a side left it in, and two sides never stand on one fighter in one variant. The RANDOM cell
rolls a fighter and a variant like the game's roulette (not the opponent's fighter) as the cursor comes onto it and keeps it hidden
(no preview, no name; the confirm turns the help box into its confirmed form); Olcadan has a cell of his own. Each side's pad moves its cursor, A / B / K confirm and G steps the variant on (Q / `,` or L1 back);
R / `/` or R1 = weapon (the weapon is the costume's until that steps through the weapons the game
draws from, `Roster.weapons_offered`: eight for most fighters, Amy six, only the costume weapons for Abyss, Night Terror, Hwang, Inferno and Li Long; the arcade's own human
select has no weapon step). The stage select (the game's states 4 .. 6,
shown in training and in versus with the operator's STAGE SELECT on) is one side's cursor (P1's on its own; in versus the challenger's) on the game's stage grid (27 stages in cell order, `Roster.STAGE_GRID`) along the
same neighbour table, starting on its RANDOM cell, which draws from the game's random stage table when the cursor arrives (a four-pick history, at most four draws,
`SelectModel.draw_stage`); that side's directions move it, its A / B / K (or Space / Enter) = fight (from the stage select's 30th frame), Backspace = back to the fighters (the game has no cancel button). Each side confirms its fighter on its own pad (the RANDOM cell rolls its fighter then), 121 frames after both stand, their files in, the stage select opens, and the game's 40-second timer (a fresh count for the stage select) confirms the sides still choosing when it runs out (`SelectModel.step` / `stage_step`). Over the 3D half the game's 2D half is drawn (`select/select_view_2d.gd`: the sprites of `select_ui.glb` in the game's 640 x 448 frame fitted 4:3: the background, the cells with their faces, shadows and entry slide, the cursors with their colour pulse and labels, the "SELECT CHARACTER" title, the timer, the names and the RANDOM box, the mirror pick's two costumes cross-fading (`SUBFACE`); the stage select its thumbnails; the title, the timer, the names and the RANDOM boxes' titles (the stage select's with its "?" too) in the game's system fonts, `engine/sys_font.gd` on `sys_font.glb`, docs/05 4.1; the stage name (`STGNAME`: it slides from the picking side's edge to its cell's point on the map and to the corner once the stage is in, over its dark band; none on RANDOM) and the RANDOM box's body in the second text engine's font, `engine/kanji_font.gd` on `kanji_font.glb` (a2/0017), docs/05 4.3; the RANDOM box, the mode window and the Legend prompt on the game's window class, `engine/game_window.gd`, docs/05 4.2). Behind the cells runs the game's 3D half
(`select/select_view_3d.gd`, `engine/select_preview.gd`; docs/04 2.2.2 "The previews", "The preview's motions"): the select camera at (0, 1, 2.8),
the mode's background (an arena model under its own lights: `select_bg_0038.glb` in Standard and versus, 0039 in the Legend mode, 0040
in training, `SelectView3D.background_of`) and each side's preview fighter on its cursor's cell, loaded on a
thread, which slides in from behind as it fades in, stands at its CHRPOS point facing the camera and plays its select motion (the common KH11 on the
select's clips, `select_motions.glb`), its confirmed pose once the side has picked; the RANDOM cell shows none. Both previews are the sides of one bout, so each turns toward the other; each runs its 2ND task's tail as in the game (face, fingers, weapon mechanisms and the springs in the background's wind, docs/04 2.2.2 "The previews' 2ND task"); their bodies and weapons show by the game's draw flags, and the weapon's glare (strips of light sliding along the blade as the view turns, a star flash when the blade faces the light: `engine/weapon_glare.gd` on the effect set `fx_0006.glb`, `docs/formats/model.md` 5.10) runs while the weapon's flag is on. In the stage select the cursor's stage fades in under a black curtain with the world map and the stages' dots on it (the cursor's pulsing) while the camera turns about it; on the RANDOM cell the drawn stage loads but stays out, as the game's help box holds its load, so the curtain and the map stay up. The smoke (`engine/select_smoke.gd`, docs/04 2.2.2 "The smoke") rises
around each preview from the fighter's body and weapon boxes, follows its bones, flares as the fighter appears and drifts off as it fades in; its particles come from the game's effect pool and draw in its ordering table's order. The
select sounds as the game's (docs/04 2.2.2 "The sounds"): the cursor, variant, confirm and stage-cursor sounds, each preview's line
on its confirm, and the select's music (track 0x62, down to 0.35 in the stage select); run on its own it plays them on a sound engine
of its own, and the music stops when the select leaves. Without
the select files (`make import`) the select keeps the cells alone. Flags: `--cursor=P1,P2` (the cells), `--confirm` (straight to the stage select,
the previews confirmed), `--stage-cell=N` (with `--confirm`: the stage cursor on cell N), `--training-side=SIDE` (the training's select: SIDE picks
both fighters, its own then the computer's, then the stage), `--lang=ja` (the system texts in Japanese, `engine/text_bank.gd`),
`--screenshot=<png>` with `--shot-frames=N` (default 120: save the window after N frames and quit; not headless).

The Legend mode (docs/04 2.2.2 "The run's rules"): M in the select on its own (before any confirm) or `--legend` switches it on, titled LEGEND MODE.
P1 (under the arcade the player who started the game) picks the own fighter, then, with a fresh 40 seconds, the Legend to challenge on the
other side's cursor (tag `LGD`, the record's variant; the other pad does nothing), and keeps its side in every battle; the Legend panel shows the Lv and name of the record of the fighter under the choosing cursor with its face in the
extra cell 0x1e; `--pick` confirms the first pick. The run (`game/legend.tscn`, `game/legend_flow.gd` over `engine/legend_run.gd`
and `engine/legend_table.gd`) plays 8 battles: an intro with both fighters' Lv and stats, the bout in the viewer (`Bout.legend`, a stage
of the random stage table; the viewer goes back to the run when the match is over, `BoutViewer.flow_result`), BATTLE RESULT over the live victory scene (the soul
points counted into the EXP, Enter / Space counts the rest at once), the status points (W / S row, A / D lower / raise, Enter distributes
the rest as the game does), after a record battle the notice or the strengthen / weaken (power-up) choice, after battle 8 the summary (RankKarm,
`engine/legend_summary.gd`: the rows' slide, the SOUL POINTS count, the Diagram; a run that registers gets CONGRATULATIONS and the
name entry NameEntr, `engine/legend_name_entry.gd` on a2/0030: 10 characters on the player's pad, the directions move, B / A / K type (each with
its press effect), G held with B or A throws the key, G alone is BS, Start or Enter presses END, a 99-second timer; then the
hint window) and back to the select; the standalone scene shows the summary as text. The Legend table is saved in `user://legend_table.bin`; with
`SC3_B03_IMAGE` its default records carry the game's names, else placeholders. Flags of the scene: `--run=FIGHTER,K,TARGET` (start a run
without the select: a fighter of the Legend table, K 0 .. 5, TARGET -1 to draw one or a table fighter), `--skip-bouts` (made-up results instead of the viewer), `--screenshot=` / `--shot-frames=`. The AI drives the computer's
fighter at the Legend levels (`engine/ai.gd`); see Known limitations.

Keys: the fighter runs its motion scripts (the motion-script VM, below) with P1's pad (Controls above), `-` / `=` (or PageUp / PageDown, on a Mac Fn + Up / Down) = start the previous / next motion id of the fighter's KH11 table on
channel 0 (like `--motion`; with Shift the first motion of the previous / next bank; the HUD shows the picked id); with `--vm=off` Left/Right = previous/next clip. R = root motion on/off, F = spring physics on/off, W = stage wind on/off, A = stage animation on/off, G = 2 m ruler,
Space = pause, C = camera back on the fighter, `,` / `.` = previous / next fighter, `[` / `]` = previous / next stage (the glb files of
`remake/assets`, named in the HUD from the text bank `text_bank.glb` of `make import` (the executable's profile names and stage select texts); a fighter needs its large motion pack there too, which
`engine/viewer_catalog.gd` takes from the roster entry; the scene reloads and keeps the camera). Mouse: left drag = orbit, right / middle drag or Shift + left drag = pan, wheel = zoom.
Trackpad: two-finger scroll = pan, pinch = zoom.
The fighter starts where the game puts P1 in round 1 of a bout (`engine/start.gd`, the stage id of the glb's a4 slot; `--side=2`: it is the bout's P2, the other fighter P1; not in the bouts whose sides the game sets: a demonstration, an exhibition, the arcade's, whose fighter is P1),
on the highest floor of three probes 0.1 m around the point (each the first floor polygon of the collision table's cell, not ring-out or water, like the game's
FUN_001c2980), facing the opponent; `--yaw` is measured from that facing.
Command line (after `--`; read by `viewer/viewer_args.gd`, which warns about a flag no scene reads or a viewer flag in another form, such as `--swing=on` or a bare `--stage`, and leaves it out): `--clip=clip_006 --time=0.5 --yaw=0.6 --pitch=0.1 --dist=3.4 --height=1.0 --stage=res://assets/stage_0000.glb --side=2 --pos=x,z|x,y,z
--swing=off --wind=off --attacks=off --break=0 --wall=1 --wall-break=1 --breath=2 --splash --cascade=off --grass=off --twister --wall-hit --arcade-shadows --phase=1 --track=res://assets/track_0103.csv --camera=bout --camera=showcase[=N] --camera=intro=/abs/a4/0103.bin --camera=panorama=/abs/a4/0105.bin --env=off --light=off --ik=off --eyes=off --face=off --expression=5 --hands=off --filter=off --stage-anim=off --stage-time=3 --enbu[=0xc] --vm=off --fx=off --look=off --push=off --legs=off --motion=0x1c --pad=right,a --pad-frames=20 --p2=res://assets/fighter_0014.glb --p2-motions=res://assets/motions_0610.glb --weapon=res://assets/weapon_0371.glb --p2-weapon=res://assets/weapon_0377.glb --p2-pad=0x400 --p2-pad=pads.txt --record-pads=pads.txt --legend=100,100,100,100:17,16,16,16 --training[=300] --exhibition[=0xa1] --demo[=0x24] --screenshot=out.png --shot-frames=30 --fighter=res://assets/fighter_0074.glb --motions=res://assets/motions_0629.glb` (`--time` plays the
clip from its start to t with the physics running, then pauses; `--training` plays the training's bout, this fighter the human and the other
the computer, for SECONDS (default 300) over the rounds, Start (1 / 2) held with left / right changes the computer's mode; `--exhibition` plays the
console's martial-arts demo (the a3 scene 0xa1 対戦演武, `select/exhibition_0161.glb` of `make assets` / `make import`: Kilik and Xianghua by
default on Kilik's home stage, `--fighter` / `--p2` / `--stage` replace them; the scene's camera, its BGM 45, again from its start once it
ends; `--exhibition=0xa0` Lizardman's kata, `select/exhibition_0160.glb`: two sides on one spot on stage 12, the second side's body giving
way to the first's at frame 537, whose tail he has just cut off: the fighter id 56 on the console disc's own files, which
`make console-assets CONSOLE=<image of the console disc>` followed by `make import` puts into the assets; without them Lizardman's costume B stands in,
tail and all; the cut tail is the one in his costume's colours, where the console's file leaves four on; `engine/ending_scene.gd`,
`docs/formats/a3-scene-package.md` 3.3 "The martial-arts demos"); `--demo[=ID]` plays the console's demonstration (演武, game mode 10,
battle phase 0x14; `engine/enbu_demo.gd`): fighter ID (default Zasalamel 0x24; Tira 0x23 and Setsuka 0x22 are the console attract's
others; any of the 25 fighters with a MODE DATA record plays, Olcadan 0x25 his own kata with no weapon, as the console's theatre shows him, Abyss 0x26 Zasalamel's on his model) alone runs its kata, the small KH11 file after its pack, under that file's camera track, with weapon 1 and EnbuWind, on the
stage, at the place and for the length of its MODE DATA record (`assets/data/mode_data.bin`, a2/0534, which `make import` copies), then
again from its start; `--fighter` / `--weapon` / `--stage` replace its files; Lizardman (`--demo=14`) cuts his tail off in it on the console disc's
files (`make console-assets`, below; without them he keeps it), in the console's edit colours with `--fighter=res://assets/console_fighter_0680.glb` or `_0681`; no text is drawn over it (docs/03 2.3 "The demonstration on the console"); `--screenshot` renders, saves the image and quits, no key or joypad playing (`Pad.unplug`); used for the checks
in `docs/samples/remake/`; `--fighter` / `--motions` need the files copied from `work/dvd/assets/` to `remake/assets/` and imported
(`Godot --headless --path remake --import`); a fighter's pack is the large KH11 file of its roster entry (0074 = Xianghua -> 0629; `convert.py` pairs
files and fighters wrongly after Hwang, see the corrections register), which `--fighter` without `--motions` plays (`ViewerArgs.cli_motions`); `make import` copies every stage and each roster entry's costumes and colours with its pack and its weapons
for the `,` `.` `[` `]` switch (`tools/viewer_assets.py`, about 2 GB)). `make import` also copies the roster's 30 AI command files raw (a1 slot fighter id x 8,
`tools/viewer_assets.py --ai <a1> <dest>`, failing without `make extract`'s a1) to `assets/ai/cmd_NNNN.bin`, which `engine/ai_brain.gd` (`AiBrain.load`) maps where the game's buffer is.

Tests: `make test-godot` (also part of `make test`): `tools/godot_tests.py` runs every `tests/test_*.gd` in a headless Godot process of its own,
half the CPU cores at a time (`TEST_JOBS=N make test-godot`; `TEST_JOBS=1` one by one; the run takes as long as `test_content.gd`, about 100 s from 6 at a time on, more than twice that on a loaded machine), each with an empty user data dir of its own (its own HOME):
no test reads a file another one writes, nor the player's `operator.cfg`, `rankings.bin` or `legend_table.bin`; `--user-dirs <dir>` keeps the
dirs to see what each test wrote. A test still running after 600 s is killed and fails, with what it printed until then (`TEST_TIMEOUT=S`,
0 no limit; the full runs `SC3_CONTENT=1` of `test_content.gd` and `SC3_ENBU_ALL=1` of `test_enbu_demo.gd` have none by default). The outputs come in the tests' order, every failure listed at the end. A clone without the game data passes
too: the checks that need it print a `skip:` line or run on data of their own, and on a fresh clone `make test` imports the project first. With a capture of the arcade game (`tools/swing_capture.py`, see `tools/README.md`):

```bash
SC3_SWING_FIGHTER=$PWD/work/dvd/assets/fighters/fighter_0147.glb SC3_SWING_WEAPON=$PWD/work/dvd/assets/weapons/weapon_0553.glb SC3_SWING_CAPTURE=$PWD/work/captures/fighter_p1.json make test-godot
SC3_SWING_FIGHTER=$PWD/work/dvd/assets/fighters/fighter_0119.glb SC3_SWING_WEAPON=$PWD/work/dvd/assets/weapons/weapon_0513.glb SC3_SWING_CAPTURE=$PWD/work/captures/swing_p2.json make test-godot
```

The second one (Raphael) also checks his weapon spring `KEN1__SWING` (375 one-step samples, worst 1.6e-6 m) on the captured, scaled weapon
matrices, and that the export numbers the weapon bones as the engine does. The wind port is checked
against the same capture, recorded on stage 0358 (all 325 non-calm wind targets inside the emitter's envelope, calm share and median
strength of a simulated run):

```bash
python3 -I tools/sc3_gltf.py stage work/dvd/ex/a4/0358.bin work/stage_0358.glb
SC3_WIND_STAGE=$PWD/work/stage_0358.glb SC3_WIND_CAPTURE=$PWD/work/captures/swing_p2.json make test-godot
SC3_WIND_ROOT_CAPTURE=$PWD/work/captures/wind_attract1.json make test-godot     # tools/wind_capture.py: root + emitters
SC3_START_CAPTURE=$PWD/work/captures/start_attract1.json make test-godot       # round-1 placement (engine/start.gd) vs the game
SC3_SOUND_CAPTURE=$PWD/work/captures/sound_state1.json make test-godot        # the buses, sliders and loops' ramp (SoundBus) vs the game
SC3_VOICE_CAPTURE=$PWD/work/captures/voices_attract1.json make test-godot     # the frames of the delayed key-ons (VoiceMix) vs the game
SC3_LEGEND_SCREENS_CAPTURE=$PWD/work/captures/legend_screens2.json make test-godot   # the Legend screens (tools/legend_capture.py) vs the game
SC3_RELOAD_CAPTURE=$PWD/work/captures/reload_standard1.json make test-godot   # Olcadan's reload between two rounds, step by step
SC3_RANKING_CAPTURE=$PWD/work/captures/ranking_attract1.json make test-godot   # the ranking screen's sprites (tools/ranking_capture.py) vs the game
SC3_RESULTS_CAPTURE=$PWD/work/captures/results_standard1.json make test-godot   # Standard's results RankStan (tools/results_capture.py) vs the game
SC3_CREDIT_CAPTURE=$PWD/work/captures/credit_standard1.json make test-godot   # the credit overlay's layout word (tools/credit_capture.py) vs the game
SC3_STAFF_CAPTURE=$PWD/work/captures/staff_roll1.json make test-godot   # the staff roll's clock, schedule, slide tasks and sprites (tools/staff_capture.py) vs the game
SC3_AI_CAPTURE=$PWD/work/ai_attract4.json,$PWD/work/ai_standard2.json,$PWD/work/ai_training3.json SC3_A5_DIR=$PWD/work/dvd/ex/a5 make test-godot   # the AI brains' match reset, load, set-up and mood seeding (AiBrain), the command VM (AiVm), think (AiThink), the situation keys and the fight tick's timers (AiEvents), the tactics and the training dummies (AiDummy) vs the game (tools/motion_capture.py --ai; unpack the .sc3cap files of work/captures first, tools/capture_pack.py unpack)
cp work/dvd/assets/stages/stage_0021.glb remake/assets/ && /Applications/Godot.app/Contents/MacOS/Godot --headless --path remake --import
SC3_STAGE_CAPTURE=$PWD/work/captures/stage_0021.json SC3_STAGE_GLB=res://assets/stage_0021.glb make test-godot   # stage streams vs the game
SC3_TEX_STAGE=res://assets/stage_0216.glb make test-godot      # its UV animations and flip-books bind to materials and move
```

### Errors fail a test

`make test-godot` fails on a test whose output holds an error line (`ERROR:` or `USER ERROR:` at a line's start: the engine's
own, or the port's `push_error`), as it does on `SCRIPT ERROR` and `SHADER ERROR`: Godot's exit code is 0 after all of them. A
run with 1188 engine errors once passed (the textures below). A test of an error path checks the returned value, not the report.

### The textures stay lossless

The glb files' textures are extracted to PNG files and imported without compression; `StageMips` puts the game's own mip levels
into their chains and the pictures are compared with the game's texel for texel. Godot's Detect 3D (the texture importer's
default) re-imports a texture VRAM-compressed once an editor session draws it in a 3D view: its `.import` then reads
`compress/mode=2`, the chain refuses the levels and the texels are lossy. The importer's other default repaints every texel of
alpha below 20 with its nearest neighbour of a higher one (`process/fix_alpha_border`), while the game draws those texels wherever
the blend does not multiply by As and filters them into the others: 4,282 of the assets' textures were changed by it. `project.godot` turns both off for new files
(`importer_defaults`, `texture`), and `make import` pins the files imported before that (`tools/import_pins.py`: Godot imports a
file again when its `.import` changed; `--check` lists the files off the pins, `tools/test_import_pins.py` fails on them). `StageMips` reports
a compressed base texture as an error (`StageMips.base_image`) instead of taking it without its levels.

### Scripts that stay alive at exit

`make test-godot` fails on a test whose process ends with objects or resources still alive ("leaked at exit", "still in use at
exit"). Godot 4.7 keeps scripts alive past exit when they are held in a reference cycle, and some cycles only form when a
particular class loads first (GameFlow pulls in most of the game's scripts). `tests/test_load_order.gd` loads GameFlow first. The
patterns that caused leaks:

* an inner class that casts its `parent` to a sibling inner class which, in turn, creates it (`parent as TextTask` inside the
  sprites that TextTask makes). Cast to a base class that holds the shared fields instead (`BattleText.TextVars`, `ResultVars`);
* an inner class that calls one of the outer script's static functions through the outer script's `class_name`
  (`BattleText.split_letters` from inside `LetterTask`). Put the helper inside the inner class;
* constants that point back at GameFlow from a script GameFlow itself loads (`const X := GameFlow.PAD_*`). Point them at a leaf
  script instead (`engine/pad.gd`, `Pad`).

Viewer tests must stop their audio players and wait for the audio server's next mix before quitting (`tests/test_viewer.gd`
`CLOSE_MS`). The mix thread drops stopped playbacks only on that mix. Wait on the clock (`Time.get_ticks_msec`), not on a
`create_timer`: it counts frames' lengths, and a long test function's own frame uses the wait up.

## Exports: the pack, Android, iOS

```bash
make pack              # this system's desktop package (work/pack/<platform>), `make run-pack ARGS="..."` runs it
make pack PLATFORM="macos linux windows"   # other systems' packages, one or several, from any system
make android           # the APK (work/mobile/android/sc3.apk, arm64, release template), `make android-install` puts it on the phone adb sees
make android-bench     # the bench APK: a minute of a training bout's frame times instead of the arcade; `make android-bench-run` installs it, runs it
                       # BENCH_RUNS (3) times back to back and prints each report and the log's errors (logs, a shot and the memory from 60 s,
                       # the heat every 30 s by tools/phone_heat.py: work/mobile/android/bench_N*); BENCH_NOGAME=1 on either: the same bench
                       # marked no game (android:isGame false, its own package local.sc3.remake.bench.nogame, files bench_nogame_N*)
make ios               # the Xcode project (work/mobile/ios) built unsigned for a device (IOS_SDK=iphonesimulator: see below)
```

The presets are `export_presets.cfg`; every build holds the converted game data and stays in `work/`.  An export takes the
imported assets as their imported products and, by its include filter, the files the game reads raw (`assets/sounds`,
`assets/ai`, `assets/data`: the filter skips a folder with a `.gdignore`, so these have none).  The streamed audio of
`assets/audio` (2.7 GB of WAV, kept out of the editor's scan by its `.gdignore`) goes in through `addons/sc3_export` as QOA
copies, `<name>.res` beside each line, about a fifth of the size, the BGM's loop end already set (`engine/audio_file.gd`,
`AudioFile`: every reader takes the copy first; the copies are cached in `work/mobile/audio_cache`).  The pck is about 2 GB.
The desktop presets are "macOS" (universal, signed ad hoc, not notarized; a `.app` on a Mac, a `.zip` elsewhere), "Linux"
and "Windows Desktop" (x86_64, the pck beside the binary; the exe's resources are left as the template's,
`application/modify_resources` off).  Checked from a Mac: the macOS app and, under Wine, the Windows package draw the title
screen; in an x86_64 Debian container the Linux package's engine starts headless, reads the pck and loads the game's scripts
and assets without script errors (no Vulkan there, so nothing drawn; without `libfontconfig` Godot logs an error and has no
system fonts).  Not run on a Linux or Windows machine.  The viewer's
`--track=res://assets/track_NNNN.csv` reads the CSV file itself, which the exports import as a translation: in an export it
finds no track.

Android signs with the keystore of `GODOT_ANDROID_KEYSTORE_RELEASE_PATH` / `_USER` / `_PASSWORD`, else the editor's debug
keystore; `.apk.idsig` is removed (with it `adb install` streams the install, which some phones refuse).  No Android preset
is runnable: with one, Godot 4.7.2's Android export (and every editor run) kills adb's server as it ends (the editor setting
`export/android/shutdown_adb_on_exit`), which drops a wireless phone; `make android-install` installs instead of the
editor's one-click deploy (`tests/test_export_presets.gd`).  The APK holds the
pck's 46.6k files one by one (2.0 GB; a zip's 65 535 entries at most).  iOS exports an Xcode project (the team id is a
placeholder: sign it in Xcode for a device).  The official 4.7.2 template's simulator library holds x86_64 alone (its
Info.plist claims arm64 too): the link for the simulator fails on arm64, and an x86_64 build links but the simulator runtimes
Xcode installs on Apple silicon (`xcrun simctl runtime list -v`: "Supported Architectures: arm64") refuse to install it.  The
simulator needs a runtime of the universal variant (`xcodebuild -downloadPlatform iOS -architectureVariant universal`, x86_64
under Rosetta; not tried) or a template built from Godot's source with an arm64 simulator library.  The phones run Forward+ like the desktop
(`rendering_method.mobile`): the picture needs its RGBA16F colour buffer, the frame's alpha, the stencil and the compute effects.
Where the renderer is another or an effect has no rendering device or did not build its shader, the arcade stops on a screen
that says why (`engine/render_check.gd`, `Arcade.show_render_problem`) instead of running on a wrong picture.  The bench build
is the Android preset under the feature `sc3_bench`: `project.godot` makes the viewer the main scene there and gives it
`sc3/bench/args` and `sc3/bench/frames` (`FrameBench.user_args`), as `make bench` gives them on a desktop.

On a Galaxy Z Fold7 (Snapdragon 8 Elite, Adreno 830, Vulkan; its cover screen, 2520 x 1080; Vulkan gives no vsync off there)
the bench's training bout on 0102 draws as the desktop does (0102 has no glow and no haze: `StageGlow` / `StageHaze` are not
run on a phone yet) and runs below the game's speed, the main thread's ticks too slow: two runs of 3600 drawn frames (each of
`BoutViewer.MAX_TICKS` = 2 ticks) gave 21.4 and 17.8 drawn frames a second, 42.8 and 35.6 game frames a second.  The
viewer's part took 41.8 / 51.4 ms (medians) for its two ticks, 21 / 26 ms a game frame against its 16.7 ms (a VM tick
14.5 / 17.8 ms; the springs, the stage's and the lights' steps in proportion); the engine's rest 4.3 ms, of it the main
thread's draw 3.1 ms; the GPU 13 .. 28 ms a frame; 470 draw calls a frame.  The M4 Max's release build on the same bout
(4039 ticks at 2520 x 1080) takes 7.4 ms a VM tick and about 11 ms a game frame, 430 draw calls.  The phone's clocks
explain the gap: while the game runs the system lowers the cores' ceilings (`scaling_max_freq`; the thermal status stays
0, the SoC at 41 C): the fast pair's from 4.47 GHz to 3.51, 2.44 and in the first minute 1.96 GHz, the six others' from 3.53
to 2.0 GHz; the main thread ran on a fast core at 2.4 .. 2.8 GHz in the first run and on another at 2.0 GHz in the second,
whose VM tick went from 14.2 to 19.3 ms (the report's quarters) as the ceiling fell.  At the fast cores' own 4.47 GHz the
ticks would scale to about 12 ms a game frame [L], which with two ticks and the engine's rest fits 33.3 ms.  The ceiling is
not the game service's: the same bench marked no game (`BENCH_NOGAME=1`: `android:isGame` false, `appCategory` undefined,
a package no game list knows) had the same ceilings, 2.2 GHz at 60 s and 1.96 then 1.69 GHz later on both clusters, the
thermal status 2 (the SoC at 45 C after the runs before), 16.6 drawn and 33.3 game frames a second, a VM tick 18.5 ms
[C].  Which part of the system sets it is open; the phone's `restricted_device_performance` is `1, 1` and its enhanced
processing (`sem_enhanced_cpu_responsiveness`) off, Samsung's performance profile is the next thing to try [H].  The
app's memory 60 s into that run: 1.42 GB PSS (`dumpsys meminfo`: native heap 0.86 GB, graphics 0.48 GB).  The first run
before these had `BoutHud`'s glows piled up (a win past the marks started one a
frame, since fixed): some 600 more HUD sprites a frame, 1640 draw calls and 26 ms more of the engine's part.  A looped sound that
ends on its data's end faulted the phone's AudioTrack thread until `AudioFile.seal_loop` (three runs of three before, none
after; the trace unsymbolised): Godot 4.7.2's mixer reads the frame at `loop_end`, and Android's allocator puts a guard page
right after a large buffer.

## Controls

Every screen reads the same two pads (`engine/pad.gd`): a keyboard map per side and a joypad per side (the first joypad is P1's, the
second P2's), in the series' PlayStation layout.

| Pad | P1 keys | P2 keys | Joypad |
| --- | --- | --- | --- |
| directions | arrows | I J K L | D-pad or left stick |
| A / B / K | Z / X / C | Y / U / O | Square / Triangle / Circle |
| G | V | P | Cross |
| Start | 1 | 2 | Options |

* The attract takes only Start; a press during a fade between screens is dropped, as in the game.
* Esc opens the pause menu (in a menu: a step back), F2 the game options. A joypad's Back (Select, Share, View: `Pad.back_pressed`)
  and Android's Back are Esc too.
* Menus commit with A / B / K (not G).
* Character select: the directions move, A / B / K confirm (from its 30th frame), G steps the costume / colour on. The remake's own:
  Q / `,` or L1 = a step back, R / `/` or R1 = weapon, Space / Enter = confirm P1 / P2.
* In a bout the directions are the screen's, as in the game (`docs/07` 7.1): toward the opponent is Right for the fighter on the
  left and Left for the one on the right, whichever player it is, and Up / Down step both the same way into the picture. In the
  game's camera a bout starts with P1 on the left. The viewer's own orbit camera looks from the other side: there P1 starts on
  the right, so Left is its way forward (orbit the view and the directions follow it).

### Touch controls

On a touch screen (`DisplayServer.is_touchscreen_available`; `--touch` on a desktop, the mouse's touches standing in for
fingers) the arcade lays the remake's own touch controls over its screens (`game/touch_view.gd` `TouchView`, the layout and
the fingers' logic `engine/touch_pad.gd` `TouchPad`, `tests/test_touch_pad.gd` / `test_touch_view.gd`; with a display
`tests/render_touch.gd` plays the title, the mode select, the select (cursor, weapon, variant, confirm), a bout (the fighter's
pad word), the pause menu and DEVICE OPTIONS by touches and saves each screen). They play P1:

* The stick: a finger down anywhere on the left half is its centre (a ring shows where; at rest a faint ring in the corner),
  eight directions past a dead zone; a touch within the ring for a quarter second after it lifts takes the same centre, so a
  tapped direction twice (a dash, a step) works.
* A / B / K / G on a diamond at the bottom right as on the joypad (Square / Triangle / Circle / Cross); a touch between two
  neighbours presses both, a finger slides from button to button. START above the diamond (off the credit lines; on a
  letterboxed screen in the bottom bar's middle, off the game's picture, where the bar holds it), the select's L / R (a step
  back, the weapon) over the diamond on the select only.
* Macros in the top corners in a bout (DEVICE OPTIONS: none, the throws A+G / B+G, or those and A+K / A+B+K); elsewhere their
  A or G would act on their own.
* The pause button (the screen's top right corner) opens the pause menu: the menus' way in without keys. It stays when the
  rest is off, in the same place on every screen. On a letterboxed screen ("Phones' screens") it stands in the top bar, off
  the game's picture (drawn there by a viewport of its own on the window: `TouchView.bar_rect`). In a menu it steps back as
  Esc does (the options left, the pause menu's CONTINUE).
* The menus (pause, options) keep the controls and are played by them as by a pad: the stick (four ways there, so a thumb
  pushed a little off moves no diagonal) moves the cursor and changes a value, a button chooses; the full controls show even
  over a cut scene, without the macros, L / R and START (over the diamond it lay on the pause menu's items on a 4:3 screen).
  A touch on a menu's item or row that no control is drawn under is the menu's, not the stick's nor a button's slack around
  its circle (`TouchView.menu_hit`, `TouchPad.drawn_at`); a button drawn over a row (the diamond over GAME OPTIONS' lower
  rows on 16:9 and 4:3 screens, A over the pause menu's last items at SIZE 110 % and more on 4:3) keeps it. The touches made in a menu reach no game reader after it, nor do older ones
  the menu (`TouchLatch.restart` at a menu's start and end).
* On screens of 19.5:9 and wider everything sits beside the game's 4:3 frame (at SIZE 100 % and less); on narrower ones
  over the frame's lower corners, the macros (and, where it would touch them too and no letterbox's bar takes it, the pause
  button) under the life bars. The
  size is a share of the screen's short side (at most 7 mm a unit on a phone), the display's safe area (notches, punch holes,
  the home indicator) kept clear; the safe area is read again twice a second, as a phone turned by 180 degrees keeps its size
  but moves its cutout to the other side.  A window that does not cover the screen (split screen, a pop-up) needs no more: on Android and iOS
  Godot 4.7 gives the safe area and the screen's size of its own view (read from the engine's source, tried full screen only).
* Where nobody plays (the logos, the title, the attract, rankings, the staff roll) and in a bout's cut scenes that only Start
  skips (the stage intro, the entrances, the ending: `Arcade.touch_playback`) only START and the pause button show; the K.O.
  replay keeps them all (its K turns the camera).
* The pads' readers each take a tap on their own polls (`engine/touch_latch.gd` `TouchLatch`, `Pad.held(side, reader)`): a tap
  shorter than a frame, or a double tap within two bout ticks, reaches the flow, the bout and the menus alike; a reader stays
  four changes behind the fingers at most (a finger trembling on a border of the stick's sectors changes the bits faster than
  a slow phone's bout polls, `TouchLatch.MAX_BEHIND`). The screens that
  wait for events (the select, the Legend screens) get the controls' presses as joypad buttons of `Pad.TOUCH_DEVICE`.
* The pause menu adds DEVICE OPTIONS on a touch screen (`engine/device_settings.gd` `DeviceSettings`, `user://device.cfg`):
  CONTROLS AUTO (the controls give way to a joypad, which then plays P1, and come back at the next touch) / ON (always P1; the
  first joypad plays P2, for two on one tablet) / OFF (the pause button only), MACROS, SIZE 70 .. 130 %, VIBRATION (a short
  buzz per button press on a phone); under SCREEN the picture's FRAME and 3D SCALE ("Phones' screens"). In the menus a touch takes an item too (with the controls OFF the only way, besides a
  joypad); in the options a touch on a setting's value (the row's right half) steps it back on the value's left half, on on its
  right half. The settings are kept across starts.
* Hints that name keys (the start's "PRESS F2 FOR GAME OPTIONS", the options' "ESC: BACK", the select's key help) show only
  where there is a keyboard (the feature `pc`, `DeviceSettings.keyboard`).
* Checked on a Galaxy Z Fold7's outer screen (2520 x 1080 turned by 90 degrees, its cutout on the left: the safe area's
  inset on that side) with adb's one-finger taps and swipes: the attract's START, the mode select (a short push of the stick
  one step; held, the menu's own repeat runs round its three modes), the select (L / R shown, no key help), a training and a
  Standard bout (the macros and the pause button beside the frame, a held stick and button drawn pressed), the pause menu and
  RETURN TO TITLE, DEVICE OPTIONS (a tap on SIZE's value; the value kept after the app was stopped), HOME in a bout (a held
  stick let go; the game stands while away, its clock on where it was); the game's log clean.  On its inner screen (2184 x
  1968, letterboxed to 2184 x 1638, SIZE 100 %): the pause button drawn in the top bar's corner and opening the pause menu
  from there, no START in the menus, a tap on DEVICE OPTIONS' right end (where START lay before) opening it, the pause
  button stepping back from the options, GAME OPTIONS' right column clear of it.  Folded with the game running (the phone
  sends the app home, the cover screen not set to continue apps), back on the outer screen: paused, no bar, the pause button
  in its corner closing and opening the menu, the controls clear of the cutout on the right (the screen turned by 270
  degrees); unfolded again while running, the bar and its pause button back; START in the bottom bar's middle on the title
  and the mode select, a tap there the title's START, the bottom bar black in the pause menu and START back after CONTINUE
  (the mode select's clock going on where it stood).  Not yet checked by hand: two fingers at once, a pair between two
  buttons, a double tap's dash, the vibration, the bars at other SIZEs, with the controls OFF and under FRAME 4:3, the bars
  on iOS.

### Phones' screens

The arcade fits its picture to the screen (`game/screen_fit.gd` `ScreenFit`, from the start, also while a menu pauses the game;
`tests/test_screen_fit.gd`):

* The game's frame is 4:3 and every 2D layer fits it; the 3D keeps the game's vertical angle and its readers take the
  viewport's height for the game's 448 lines. A window wider than 4:3 (a phone held sideways, a desktop) shows more of the 3D
  beside the frame; the screen's covers hide it too (the fades and the cross-fade over the whole window, the curtain's rows
  beside the frame as the frame's edge columns, `CurtainView.quads`). The select backgrounds' sheets that end beside the
  frame (0038's far sky, 0039's fog band, 0040's sloping sky) go on beyond their ends as their own mirror images outside the
  stage select (`SelectView3D.mirror_backdrop`). A window narrower than 4:3 (a foldable's inner screen, a tablet held
  upright) gets a 4:3 viewport at its own width, letterboxed at 1:1 between black bars (the root window's content scale,
  `ScreenFit.content_size`): the 2D frame and the 3D stay one picture, the touch controls stand over its lower corners, the
  pause button in the top bar's right corner (drawn inside the bar where it has room, at the screen's top edge where it has
  not), START in the bottom bar's middle (where the bar holds it, else over the diamond); each bar drawn by a viewport of its
  own on the window (`TouchView.bar_rect`); a touch elsewhere in a bar reaches no control.
* DEVICE OPTIONS' SCREEN group: FRAME WIDE / 4:3 (4:3 blacks out the 3D beside the frame: over the arcade's screens, fades and
  the scenes, under the menus, whose options are wider than the frame, and the touch controls, which keep their places beside
  it) and 3D SCALE 50 .. 100 % of the width and height (`Viewport.scaling_3d_scale`: the 3D drawn on fewer pixels and
  scaled up, the 2D at the screen's own; the root's and the 3D views' own SubViewports', `ScreenFit.VIEWS_3D`: the title,
  the mode select, the ranking, the character select; `GammaFrame`, `StageGlow` and `StageHaze` work on the render
  buffers' internal size). A change shows at once.
* On a phone the game pauses when the app is paused or loses the focus (Godot's `APPLICATION_PAUSED`, `APPLICATION_FOCUS_OUT`,
  `WM_WINDOW_FOCUS_OUT`, meant for home, a call, the notification shade, another app over it: the pause menu opens unless one
  is open, `Arcade.left_screen`); desktops do not, their windows lose the focus all the time. Android's Back is Esc
  (`Arcade.go_back`: the pause menu, in a menu a step back; over the render problem's screen the app's end), as is a joypad's
  Back. iOS has no EXIT GAME (`PauseMenu.can_quit`). The screen is meant to stay on (`keep_screen_on`, Godot's default). The
  tests send these notifications themselves.  Checked on the Galaxy Z Fold7: no pause at the launch, Back delivered once
  (the pause menu, a second Back continuing), home and the return (the pause menu), the screen kept on (the window's
  KEEP_SCREEN_ON); unfolded while paused, the inner screen letterboxed (165-pixel bars, no cutout there) without a restart;
  folded while running, back from home on the outer screen without the bar, unfolded while running, the bar back.  Not yet
  checked on a phone: a call and the notification shade, the GPU time at a lower 3D SCALE.
* Checked on the desktop with `--touch` (`tests/render_touch.gd`): 2520 x 1080 with FRAME 4:3 and 3D SCALE 60 % in a bout,
  and 1092 x 984 (the Fold7's inner screen at half size; a window as tall as 1968 does not fit the Mac's screen, which cuts
  it to 2184 x 1634, wider than 4:3), letterboxed to 1092 x 819, every touch through the bar's offset (the pause button's in
  the top bar); the shots are the window's picture put together as RenderingServer puts it on the window (the viewport
  between black bars, the touch controls' bar viewport on the top one: a Godot screenshot holds the root viewport only).  The letterbox and FRAME run under the arcade (`Arcade.start`), not under the viewer started
  on its own (the bench build).  DEVICE OPTIONS shows on touch screens only: a desktop reaches FRAME and 3D SCALE with
  `--touch` (without it the saved ones are left out: WIDE, 100 %).  3D SCALE on the glow stage 0428 and the haze stage 0310
  (`tests/render_scale.gd`, a training bout at 1280 x 720): the filter changes the picture as much at 50 % as at 100 % (the
  mean change per channel, at a quarter of the size, 2.18 against 2.06 on 0428, 3.28 against 3.28 on 0310), and 50 % strays
  from 100 % no more with the filter than without it (3.19 / 3.11, 2.11 / 2.64).

## How it fits together

* `assets/fighter_NNNN.glb` and `assets/motions_NNNN.glb` share one node tree (`fighter/root_motion/body/<bones>`); the viewer copies the
  motion file's animation library into an AnimationPlayer on the fighter, so the tracks resolve against the fighter's Skeleton3D.
* The motion file carries a mesh-less skin only so that Godot builds the same `Skeleton3D` node in both scenes.
* Motion-script VM (`engine/motion_vm.gd`, `motion_query.gd`, `motion_cmd.gd`; `docs/07-fighter-state-and-move-system.md` 6):
  `engine/bout.gd` (`Bout`) holds both fighters and the globals of a bout in one EE memory model (`engine/ee_mem.gd`) with the
  battle table of the executable; `engine/fighter_motion.gd` (`FighterMotion`) is one side (P1 the viewer's fighter, P2 the other
  one, the other way round under `--side=2`: `--p2=` its fighter glb, default the same fighter, `--p2-motions=`, `--p2-pad=0x800` its held raw pad bits (the screen's directions, as its keys) or `--p2-pad=<file>` its pads tick by tick (`engine/pad_record.gd`: one line a tick,
  `0xP1 0xP2`; `--record-pads=<file>` writes both sides' pads of a bout at exit), or P2's pad
  (Controls above); each fighter's model, pose, springs, light, face, fingers and weapon
  mechanisms in `viewer/fighter_rig.gd`, `FighterRig` (`BoutViewer.rigs` by bout side), its effects in a FighterFx of its own,
  its SE sounds on its side; the bout's sounds in `viewer/bout_sound.gd` `BoutSound`, its game cameras in
  `viewer/bout_cameras.gd` `BoutCameras`, the battle load's screen and VS scene in `viewer/battle_load_view.gd` `BattleLoadView`). Each 1/59.94 s the bout runs the battle scene's attack update,
  then per side the 1ST task and the pose (as FUN_001df448 inside the task), the world step and the 2ND tasks (hit detection,
  contact pass, hit reaction, damage, life) and the rounds (`engine/round.gd`, `RoundFlow`: the 40 s clock, K.O. / ring out /
  time up / draw, the next round, the match at two wins; the HUD (`viewer/bout_hud.gd`, docs/05 4.4) shows both lives with their
  chips, the round wins, the clock, the names, the versus champion's trophy and in Legend the run's panel, and the round's result). A side's 1ST task: pad decode, motion
  scripts (the KH11 table, the input commands and the reaction table from `extras.sc3_kh11` of the motions glb), channels, clip players, root motion,
  facing, the hit knockback (`docs/06-combat-logic.md` 8.0.1), the hit class (`docs/09` 4). The motions
  glb files load with every stored frame (`FighterPose.load_glb`, the importer defaults in `project.godot`: `animation/fps` 59.94,
  no immutable-track removal, the AnimationPlayer's animation optimizer off; Godot's default 30 fps lerps every odd frame, and the
  optimizer dropped the keys under its error). `engine/fighter_pose.gd` (`FighterPose`) poses the Skeleton3D from the five pose layers (banks 1..3 from
  `motions_0000.glb`; the clips' base body turns and stored slots from `extras.sc3_clip_yaw` / `sc3_clip_slots`, the hip scale from
  `momo_r`), turns the upper body and head toward the other fighter's head (the look, `--look=off`; look mode 2 at the camera) and the face bones and eyes after them (`engine/face_pose.gd`, `--eyes=off`) with the expressions of the face controller
  (`engine/face_ctl.gd`, run in the 2ND task's tail: the state's expression, command 1003, the blinking eyelids, 70 % smoothing; the
  poses `extras.sc3_face_poses`; `--face=off`, `--expression=N` applies FUN_001d40b8(N) once the controller is active, N > 0x30 =
  eyelid mode N - 0x2f; no lip sync), the fingers by the hand clips (`engine/hand_pose.gd`, `motions/hands_0002.glb`, command 40,
  `--hands=off`), the weapon's mechanism bones (Voldo's spinning katars and their scissor blades, Nightmare's staring eyes and blinking
  lids: `engine/weapon_mech.gd`, `extras.sc3_mech` of the weapon glb, switched by the script values 35..38 in the 2ND task's tail; `--mech=off`,
  `--mech=S,P`), the weapon's glare on both fighters (`engine/weapon_glare.gd`, as on the select's previews: on while the weapon is
  drawn, `WeaponGlare.switch_on`, docs/formats/model.md 5.10; `--glare=off`), the chained weapons' joints (Ivy's whip sword, Maxi's nunchaku: spring objects mixing gravity physics into
  the clip pose by FUN_001e6838's mode and weight, `engine/swing.gd`; `--value=I,V` holds a status value, e.g. `--value=4,1` Ivy's
  whip mode), the sounds (`engine/sound_se.gd`: the SE table's requests of commands 2000 / 2022 on the global, weapon and stage
  banks of `assets/sounds` (`make import` copies them; `tools/se_export.py`), the water's and the lava's splash by the fighter's weight; all mixed as the game's sound engine does, `engine/voice_mix.gd` (voice groups and
  their polyphony, random pitch and level, partner entries, delays, stops) on the players of `engine/voice_room.gd` (the pan of both channels) and
  the sound chip's hall reverb `engine/hall_reverb.gd` / `hall_room.gd`), docs/05 5.1 "The voices"; the clothes and armour of steps and falls (CHAR chunks 6 / 7); the voice lines of 2001
  (panned by the fighter's place on the screen, with the battle's picks `SoundSE.battle_line`: a fallen fighter's 0x100c, the speaking mouth's line 6; Tira's mood
  `MotionVM.tira_mood`), the vtb sequences of 2015 (`engine/voice_seq.gd`) with the mouth by the voice's lip sync (`engine/lip_sync.gd`), the streamed
  entrance / victory lines from `convert.py --audio` (`SC3_AUDIO_DIR`), the steps' sounds and floor dust and the push slide
  (`engine/foot_steps.gd`), the stage's loop voices and sound objects (`engine/stage_sound.gd`), the stage effects' one-shots
  at their points (`SoundSE.positional`) and in a game's bout the music (`engine/bgm.gd`: the battle load's jingle, the stage's
  track and the phases' levels and fades, `docs/05` 5.1 "The battle's BGM"; the files `bgm_NNN.wav` / `jingle.wav` of
  `convert.py --audio` from `SC3_AUDIO_DIR` or `assets/audio`, silent without them), every sound x its bus's gain (the sound
  engine's buses and sliders, `engine/sound_bus.gd`: the phases' slider levels, phase 2's levels by the fighters' distance, the
  loops' two-second rise after the load, `docs/05` 5.1 "The buses and sliders"; not the streamed lines); `--sound=off`,
  `--lang=ja|en` (default en: a fighter with two voice sets plays the English one, `extras.sc3_sound.voice_alt`; docs/04 2.2), `--voice=I[,V]`); checked
  against the game's matrices (`tests/test_fighter_pose.gd`, `docs/formats/animation.md` 2.3).
  After the pose the world step's body push (`engine/world_step.gd`, `WorldStep`; `docs/06-combat-logic.md` 8.0) keeps the
  fighters' spheres (the executable's body table, `engine/hit_shapes.gd`) apart along the push axis and shares the push by mass
  (`--push=off`: no world step at all); the hit detection tests the weapons' hit shapes (`extras.sc3_hit_shapes` of the weapon glb, WEAP chunk 1, merged into the fighter's extras by `WeaponAttach`)
  against the other fighter's; the stage
  push (`engine/stage_push.gd`, `StagePush`, `docs/06-combat-logic.md` 8.0.2) keeps both off the stage's walls and ring edge
  from its collision table (`extras.sc3_collision_table` of the stage glb) and sets their floor heights; the ground pass
  (`engine/ground_pass.gd`, 8.0.3) settles the height on the floor and damps the inertia; then the feet plant and the legs, ankles
  and toes adapt to the floor, the weapon slots lifted and leaned with their parents (`engine/leg_ik.gd`, 8.0.6, not once rung
  out; `--legs=off`), and the pose blend of command 14 moves every masked slot toward the last frame's final matrices
  (`engine/pose_blend.gd`, the leg pass's end, also with `--legs=off`, none for a rung-out fighter; `docs/formats/animation.md` 2.3). `--motion=ID` starts a motion, `--pad=` holds
  inputs from the first frame, the screen's directions (under the orbit camera P1 walks forward with `--pad=left`) (`docs/samples/remake/` renders: stance, walk, the A attack).
* Fighter effects (`engine/fighter_fx.gd`, `FighterFx`; `docs/formats/motion-commands.md` 5): the floor dust of commands 6016
  (`BONE_DUST`, at the foot contacts), 6018 (`DUST_RING`), 6022 / 6025 (`IMPACT_FX`) and 6026 (between two bones), and 6017 / 6019 at the bone itself, as world billboards. The smoke class is the
  surface of the collision polygon under the point (`extras.sc3_surfaces` of the stage glb) and its textures are the stage's records
  32..43 (`extras.sc3_stage_fx`), so a stage without the floor's record shows none (`viewer_0008_stage0216_bone_fx_dust_on_off.png`,
  `viewer_0008_stage0216_dust_ring_0x1018_0_2s_0_35s_0_6s_off.png`); `--fx=off` turns them off. The weapon trails of commands
  1000 / 1024 (ended by 1004; `engine/weapon_trail.gd`, `WeaponTrail`): the blade's tip and base recorded every frame through the
  weapon slot's matrix, B-spline smoothed into a triangle strip that wraps the circular trail sprites of the effect texture
  set (`fx_0000.glb`, a2/0000, `extras.sc3_fx_pack`, read from the glb's node under the scene root) in the fighter's palette and hue (`viewer_0008_stage0102_weapon_trail_b_a_0_15s_0_2s_0_25s_off.png`:
  Mitsurugi's B and A), added by its vertex alpha (the game's ALPHA 0x48, Cs As + Cd; Abyss's and Night Terror's mode 0: 0x44, a
  mix), so a trail dims as it fades (`tests/render_trail.gd` with a display); without `fx_0000.glb` they are not drawn. The fighters' effects (the strip, the sprite system's
  billboards and quads, the inhale, the floor dust, the weapon glare) and the stage's own draw on material priority 5 (`StageFx.EFFECT_PRIORITY`):
  Godot sorts the transparent pass by priority first and the stage's blended nodes carry a growing `sorting_offset`, so on priority 0
  the sky planes, water and glow layers were drawn after them and covered or dimmed them (`tests/test_fighter_fx.gd`, `test_stage_fx.gd`). The sprite system of commands 1020 / 1025 and the trails'
  modes >= 8 (`engine/fighter_sprites.gd`, `FighterSprites`; FUN_0020c588 with the default emitter, kinds 0..13 and 17): particles
  spawned along the bones' (weapon: the blade's tip-to-base) movement since last frame, rising and drifting by the class's force,
  with life, animation cell, turn and alpha channels, drawn as additive world billboards of the effect set's cell sheets
  (`viewer_0008_stage0216_sprites_1020_motion0x129_v19_0_1s_0_2s_0_4s_off.png`: kind 0, Mitsurugi's blade flames from the start
  script of 0x129, which issues it only when value 19 is 4 or 5). Command 1006 (FUN_00213868) adds the sprite system's streaks
  (FUN_00207da0): one camera-facing additive quad a bone of the set over the bone's vector pair, electric arcs (style 0) or smoke
  (styles 1 / 2) cycling 16 cells (`viewer_0008_stage0216_streaks_1006_motion0x129_v19_0_1s_0_25s_0_5s_off.png`: blue arcs on
  Mitsurugi's forearms from the same start script). 1005 starts ribbons or quads on a bone set, 1016 the flash
  of 1018 without its bolts, 1001 throws sparks from the ankles (no bout of the arcade calls it) and 1017 the sparks, light and shock wave of a throw's blows
  (`HitSparks.script`). The ribbons (FUN_00208c50: 1005, 1018 and 1020 kinds 14..16) keep each particle's
  last 16 positions and draw a B-spline strip of sprite 30 through them, widened across the view: 1018 drops blue bolts onto the
  point of the last 1010 (`viewer_0008_stage0102_ribbons_1018_motion0x129_1010_9_at_t20_t25_t27_t29_off.png`, the pair injected
  by a scratch driver), kind 14 makes magenta arcs round a forearm
  (`viewer_0008_stage0102_ribbons_1020_kind14_motion0x1156_t10_t30_t60_off.png`); 1018 also flashes a lens-flare halo at the
  point (class 23, draw type 22: the quarter sheet mirrored, `viewer_0008_stage0102_flash_1018_class23_*`), and 1029 throws 16-spike
  golden starbursts and rising sparkles (classes 0x37 / 0x38, `viewer_0008_stage0102_bursts_1029_*`). The commands of a `--motion`
  start script reach FighterFx too.
* `collision-colonly` in a stage file becomes a static collision shape (Godot import hint).
* Spring physics: the fighter's root node carries the decoded spring / collider records (`extras.sc3_swing`, Godot node metadata
  `extras`). Every 1/59.94 s, after the clip pose (body and weapons from the motion tracks; the helper bones from the fighter's own rules
  and its weapon's, `engine/helper_bones.gd` on `extras.sc3_helpers`, `docs/formats/model.md` 5.3), the viewer reads the
  world matrices of the bones the physics needs from the Skeleton3D, runs one engine pass (`SwingSystem.frame`: the arcade game's
  triple-buffered matrix arrays included) and writes the spring bones back as local poses. Start / F = the engine's reset (10 passes).
  The weapon's springs (54 of 322 fighters) are bones of the same Skeleton3D below `buki_N`, their records follow the fighter's
  (`weapon: true`); the pass runs their chains after the fighter's, as the arcade game does (`docs/formats/model.md` 5.5). `buki_N`
  carries the fighter's weapon scale (hip half width / 0.16: Raphael 1.03, Setsuka 1.0476); the pass divides it out and puts it back.
  The floor height is the game's floor query (FUN_001c28d8, mode 0) on the stage's collision table at the fighter's root, as are
  the floors of the snow, rain, drifting grass, dust, sprites and breakable codes (`StagePush`, the throw camera's in mode 1;
  `docs/formats/stage-geometry.md` 6). The port reproduces the game frame by frame (`docs/formats/model.md` 5.6).
* Stage wind: the stage's root node carries its wind object (`extras.sc3_wind`: direction, strength, period; 62 of 65 stages). Each
  physics frame `StageWind.step` runs the wind root and its two standing emitters (procedural oscillators, calms, smoothing) and the
  result is the pass's wind `W` at the fighter's position.  The `WindRing` updraft blows with the ring-edge level of the
  collision polygons under the fighter (bands 1..3 at the ring edge on kind-3 polygons above the ring, FUN_001bcbf0 on the
  collision table, `StagePush.ring_level_at`).  Each clip whose motion has an attack (`extras.sc3_attacks` of the motions glb) blows that attack's gust when its
  active window opens (from the hand, foot, weapon or root slot its hit zones select, along the facing; `--attacks=off` turns
  them off; `docs/samples/remake/viewer_0008_clip122_attack_gust_off_on_diff.png`).  `--enbu` adds the gusts of the
  one-fighter demonstration (`EnbuWind`, fast weapon and limb motion; the optional value is the fighter's resource id, which selects
  the sample points) to any bout; the arcade never starts that demonstration (game mode 10 is dead code, `docs/03-engine-and-game-flow.md` 2.3),
  the console's attract does, and `--demo` / `--console-attract` run EnbuWind as it.  Springs with the wind term lean with it (`docs/samples/remake/viewer_0008_clip000_wind_off_on_diff_0102.png`:
  off, on, difference x4).
* Stage animation (`engine/stage_anim.gd`, `StageAnim`; `formats/stage-geometry.md` 3.2): every 1/59.94 s the transform stream of
  the stage's root extras (`extras.sc3_stage_anim`) runs the animation records (rotation, rocking, flicker, drifting points, timed
  values, ticking hands, camera zones and angle fades, occluder switches), the occluder quads (the lines from the camera to both
  fighters' body points, `Bout.seen`) and the modifier programs, and gives each draw node (`node_NNNN`, baked at its rest matrix) the
  transform `rest^-1 x world` and its weight: 0 hides it, a fraction fades its blended materials [L]. `--stage-time=T` runs it T
  seconds before the first frame, `--stage-anim=off` / A shows the rest pose. Examples: the gate roof of 0102 that hid the deck
  from a high camera is hidden like in a bout (`docs/samples/remake/viewer_0008_stage0102_wide_stage_anim_off_on.png`), the
  ships rock and the Clock Tower's bells, chains and gears move (`viewer_0008_stage0040_0102_stage_anim_0s_3s_diff.png`: 0 s,
  3 s, difference x4). Euler angles follow FUN_00101638 (`Rz Ry Rx`, `model.md` 5.1); the stage objects draw from the game's
  generators (`GameRng`), each function its own mix in its own order, on the bout's generator once the bout exists
  (`formats/stage-geometry.md` 3.1 "Random numbers"). The instance motion of 0102 / 0428 moves the surroundings (`M^-1`: the other ships and the sea of 0102)
  while the deck under the fighter stays put (`docs/samples/remake/viewer_0008_clip172_stage0102_deck_0s_3s.png`: 0 s, 3 s, wide;
  `tests/test_viewer.gd` checks the fighter stands on the deck). The viewer starts with `clip_172`, a standing guard. Checked frame
  by frame against eight captures of the game (`SC3_STAGE_CAPTURE`, `formats/stage-geometry.md` 3.2; node results off: 0216 0 of
  87,135, 0428 4 of 70,286, 0400 6 of 197,223, 0074 1 of 313,353, 0270 0 of 90,988, 0014 0 of 117,174, 0000 0 of 10,701, 0021 0 of
  121,068). The movers and the eagles' matrix-array element -1 are the game's bit for bit: the port rounds every step toward zero
  as the EE's VU0 and FPU do (`StageAnim.chop`, `chop_add`, `chop_mul`).
* Stage materials carry the GS blend equation of their texture descriptor (`stage-geometry.md` 4.1): OPAQUE / MASK / BLEND in glTF,
  and a material-name suffix `__add` / `__sub` / `__mul` that the viewer maps to `BaseMaterial3D.blend_mode` (with plain alpha
  transparency instead of the importer's depth pre-pass). The sea is additive layers without a base plane, over the frame's
  background (`engine/stage_background.gd`, the light table's +0x1650 / +0x165c, split at a line 10000 ahead when its +0x166c is
  set, else one fill of +0x1650's colour); the layers add in the GS's 8-bit values (`engine/gamma_frame.gd`) and the stage
  blocks are lit with their op-0xb constants (`engine/stage_shade.gd`).

## Known limitations (see `docs/formats/model.md` 5.3 / 9, `stage-geometry.md`; by phase: `docs/08-remake-plan.md` 5.2)

* Controls: the joypads have no combination buttons.
* Speed: a bout's game frame costs about 13 - 14 ms of GDScript on an Apple M4 Max with the editor binary (the fighters' motion VMs, the world step with
  the stage push and the ground pass, then the springs, the stage animation and the lights, all reading the game's objects through
  `EeMem`; 13.3 - 13.5 ms in training on 0102, 13.0 - 13.1 ms on 0216, 13.9 - 14.1 ms on 0428).  On the release template a drawn frame with one tick (median, training, 2026-12-22, `--fixed-fps 60`, below) takes 14.7 ms on
  0102 (90th percentile 16.2), 13.1 on 0216 (14.2), 14.2 on 0310 (15.4) and 11.9 on 0291 (13.3).  The parts that came last cost 0.45 ms on
  0102 for the stage's own springs (the sails and their skinned meshes; those out of the view are not rebuilt, `StageAnim.skin_unseen`),
  0.5 on 0216 and 0.2 on 0102 for the second pictures of the layers that read the frame (`StageUnder`), 0.1 - 0.2 for its depth
  picture on the 20 stages whose half-transparent floors and fences the shadows fall on (while a shadow is cast; 0414, 0344 and
  0028 at 1920 x 1440 on an M4 Max, the release template with and without it, 2026-12-25; a GPU at its limit pays more: 2.2 ms on
  0414 and 3.0 on 0028 at 3840 x 2880; not measured on a phone), and 0.1 - 0.15 for the
  triangles sorted in the ordering table's order (`TableSort`).  The viewer runs at most `MAX_TICKS` (2) VM ticks a drawn
  frame; the springs, the stage animation and the lights step once a VM tick (`BoutViewer.frame_steps`), and what only the picture
  shows (the stage nodes' matrices and fades, the materials' copies, the effects' meshes, the shadow volumes, the fighters' light
  constants) is set for the drawn frame's last tick alone; the helper bones are set once a tick, by the world slots' pass from
  the final pose (`FighterRig.defer_helpers`), not by the pose before it as well.  The game's speed holds while two ticks and the draw
  fit in two game frames (33.4 ms, a tick under about 15 ms), and every game frame gets a drawn frame of its own while one tick and
  the draw fit in one (16.7 ms).  On the editor binary they do not always: of 900 drawn frames of a training bout's fight,
  measured without vertical sync, none to 46 ran two ticks (0102 with Mitsurugi on both sides: a one-tick frame's median /
  90th percentile 16.0 - 16.1 / 17.3 - 17.4 ms; 0040 and 0428 with fighter_0161 vs fighter_0025: 15.1 - 16.0 / 16.5 - 17.4 and
  16.3 - 16.5 / 17.7 - 17.8 ms), 59 - 85 drawn frames a second at the game's 59.9.  On the release export template
  (`make run-release`, "Run") none did: 12.7 - 13.9 / 14.0 - 14.9 ms on the three, 13.6 - 13.7 / 14.9 - 15.1 ms with an attract
  bout's two computer players on 0040, and a fixed-step run draws the editor binary's picture; with `RENDER_THREAD=separate`
  0.5 - 1.9 ms less (10.9 - 12.6 / 12.1 - 13.7 ms).  At the 90th percentile that leaves 1.6 - 2.7 ms of a game frame; under
  vertical sync (`SC3_BENCH_VSYNC=1`) a run on 0428 had no two-tick frame either (12.8 / 13.9 ms, the slowest 17.6 ms).
  `make bench` / `make bench-release` measure these (`viewer/frame_bench.gd`; two runs differ by up to a
  millisecond and a half, since the frames' pace decides how many VM ticks each draws; with `BENCH_FIXED=1` by 0.1 ms: compare builds with it).
  A slower machine falls behind the game's clock, as `MAX_TICKS` drops the backlog.
* Texture filter: the fighters and the stages sample their textures bilinearly on the base level where their descriptors' TEX1 is
  0x61; the mip-mapped descriptors (two fighter draws, 561 stage textures) sample their own MIPTBP levels at the GS's LOD from the
  view depth and TEX1's K / L (`engine/stage_mips.gd`, `docs/formats/model.md` 2.2 "The mip levels"); the sampling at that level is
  Godot's bilinear filter, and the picked level is compared with the game only through the whole pictures of 26 stages
  (medians of 3 levels at most, `tools/test_state_capture.py`).
* Stage glow (node record kind 6): the packet FUN_00171aa8 pass for pass (`engine/stage_glow.gd`, equal to the game's pictures within
  about a level on every pair, `docs/formats/stage-geometry.md` 3.1).  The five stages whose glow tests an alpha above full (AREF
  129 .. 255 on 0428, 0488, 0606, 0778, 0792) glow where their alpha-writing draws last wrote As >= AREF outside the fighters' shadows
  (`StageGlow.mark`, `extras.sc3_glow_mask`: each such surface's clear and write passes, its triangles in reverse order under the
  stencil, so a draw's last triangle on a pixel wins as on the GS; 0428 equal to the game's pair, `stage-geometry.md` 3.1 "The masks")
  or their env passes went above full alpha (the fighters' sphere maps, 0778's shards: `StageGlow.mark_env`, 0606 equal to the game's
  pair), and where no fighter's blended layer wrote over them (Abyss's dark aura on 0428, `StageGlow.mark_model`); a draw without
  alpha passes (the effects', the layers that write no alpha) scales a written alpha as Godot's blend does where the GS writes its
  own (on the title's 0778 the port marks 8 pixels more than the game's 1124 and misses 5, single edge
  pixels of the shards: the GS rasterizes on 1/16-pixel vertices); 0764 (AREF 40) marks every alpha writer (`StageGlow.marks_all`:
  the stage's layers, the fighters' own surfaces `mark_model`, the shadows' End alpha), equal to the game's pair within 1.3 levels on
  95 % of the blocks.  The faint VS picture in an attract
  intro's black bands (`work/captures/credit_shots3/demo_intro.png`) is the battle load's 60-frame cross-fade, not the glow, and is
  drawn (`docs/05` 3.3 "Status of the open parts" (3)).
* Stage wind: bout scale, each fighter at its own point; a bout's attack gusts come from either fighter's attack window, without a bout from the shown clip's attack; the stage-event blasts (`WindLBom`, `add_blast`) start with the wall hit (FUN_002806c0, at most once per 60 frames); the wind's battle rules 4 and 0x47 (the training / dummy option table of QUERY 0x77, `docs/formats/model.md` 5.6) are not modelled, the arcade sets neither; the wind draws the game's generators in the game's mix (TT800, taus88, Park-Miller, MRG,
  MT19937, `docs/formats/model.md` 5.6) on the bout's or the flow's state, so its draws follow the game's while every other drawer does (not
  checked against a live game).
* Bout: the AI (`engine/ai.gd`) drives the computer's sides of the arcade's bouts, all 69 tactics ported: the actions 1 .. 0x1d
  and 0x45 (a command picked and run, `engine/ai_tactics.gd` / `ai_pick.gd`, docs/07 1.10), the guard ones 0x22 / 0x24 / 0x3a
  (`engine/ai_tactics_guard.gd`), 0x44 (docs/07 1.11), 0x1e .. 0x3d (`engine/ai_tactics_moves.gd`, docs/07 1.12) and 0x3e .. 0x43
  (`engine/ai_tactics_attacks.gd`, docs/07 1.13). The captures run only some of them (docs/07 1.10: the rest, 0x3e .. 0x43
  among them, are checked from the code); a bout started alone in the viewer has no AI but with `--training` (P2 the computer). A game-flow bout but a continue's starts with the battle load (`engine/battle_load.gd`, `docs/03` 2.4.1: 172 frames, the game's; the attract's bouts load too and go on to phase 1): the fighters posed in their VS stands before the game's VS picture
  (`viewer/load_screen.gd`, `screens.glb` with its light table; the draw mode's tagging stands as render layers [L]), the system sound 0x1c,
  entry 1 of the opponent's own bank, the eyelids and the jingle; no world step runs from the load to phase 7 (`RoundFlow.world_start`); the music of a bout started alone in the viewer ends with it (the match end's fade, the continue's and the game over's music
  run in the arcade's flow, `GameFlow`, `docs/05` 5.1); phase 5 runs the victory scene (`RoundFlow.victory`: the opponent hidden, the victory camera of
  director mode 10, `ThrowCamera.victory_start`, on a record by the result code; mode 0xb without a winner) and its result
  task's sounds (entry 0 of the winner's own bank in versus, else the system sound YOU WIN 0x16 / YOU LOSE 0x17, `BattleText`'s `ResultTask`) and its texts (`BattleText`, `docs/05` 4.5). The K.O. replay (`engine/ko_replay.gd`) records and plays in the Standard battles but the bosses', as the
  game (not in the attract bout); its letterbox, narrator line, the narrator task's second sound (entry 1 of the winner's own bank, CHAR chunk 2) and effect clears run; its BGM fade and sliders run (`RoundFlow.SLIDER_REPLAY`); its event stream runs (`KoReplay`: the mirrored commands, the hit sparks, the sound state of 2000, the voice lines' picks, the flags of 2008 / 2018 .. 2021, the step dust and the wall cracks and breaks, with the hit test and the ground words on the restored matrices; the viewer's voice records join the frame recorded last [L]; `docs/06` 2 "The replay's event stream"). Night Terror's ring-out return (phases 0x1c / 0x1d) runs and equals the game's flight
  (`work/captures/nt_ring_vm2.json`, `tests/test_ko_replay.gd`, `docs/06-combat-logic.md` 2). Against the game (`SC3_FREE`, `tests/test_motion_vm.gd`: the captured
  pads into a free-running bout) 42 rounds of eleven captures (scripted, attract, training, Standard) follow the game to their ends, positions,
  motions, lives and hits (`docs/09-hit-resolution-and-stun.md` 9.3). With `SC3_FREE_AI=1`
  the port's computer players drive their fighters instead of the captured pads; on the captures that hold the random generators at each
  AI step (`ai_exact2` .. `4`, `ai_exact6`) they follow the game to the bouts' ends too, and on `ai_attract4`, which holds them once a frame, as
  well, with the few draws known that the game makes while it waits for the next frame (`docs/08` 5.1, phase 6).
* Legend (`--legend=STR,DEX,VIT,LUC[:STR,DEX,VIT,LUC]`, the first stats this fighter's as the human, the second the other's as the
  computer, default the same): the bout half of the mode runs (`engine/legend.gd`, `engine/battle_rules.gd`, `Bout.legend`; game mode 0x1b, one round,
  50 s, the maximum life of the Life skill, the skills as ability fields and as the battle rules Regeneration / Poison with their life
  change and puffs; `docs/04` 2.2.2); the skill masks, rules, ability blocks, lives and the life rate match a captured Legend bout bit for
  bit (`SC3_LEGEND_CAPTURE`, `tests/test_legend.gd`; the puffs' look compared by eye with save states); the console-only flashes of the rules 0x15 / 0x53
  are logged only, and the life bar's colour under rule 0x53 (FUN_001eadc8's second half) is not drawn. The bout's bonus texts and combo bonus run (`engine/legend_karma.gd`, `viewer/legend_karma_hud.gd`, docs/06 12.2;
  equal to a captured run, `SC3_KARMA_CAPTURE`, `tests/test_legend_karma.gd`; the texts' look compared by eye with save states) and the
  soul points count the battle's statistics; the skills show as in the game, each fighter's own at his entrance and those that act in the fight
  (`engine/skill_display.gd`, docs/06 12.1; equal to a captured run, `SC3_SKILL_CAPTURE`, `tests/test_skill_display.gd`). The run has no password / 2D code. Its
  screens are drawn: the
  intro is the bout's load (both sides' Lv and Diagrams, `engine/legend_load.gd`, and the help window, `engine/load_help.gd`; training's
  load shows its own help window), then BATTLE RESULT with the status points and the change screen (`engine/legend_result.gd`,
  `engine/legend_change.gd`) and after battle 8 the summary and its name entry (docs/05 4.6, docs/03 2.4); the intro, the help windows
  and BATTLE RESULT equal a captured run frame by frame (`SC3_LEGEND_SCREENS_CAPTURE`, `tests/test_legend_screens.gd`).
* Game flow (docs/08 phase 5, "Open after phase 5"): the arcade's screens draw their 2D art (plain text only where an asset or font is missing, and in the standalone `game/legend.tscn`); the Standard ending (the boss-death scene of a3 0x4b / 0x4c, `engine/ending_scene.gd`) plays in the last battle's bout (battle phase 0x19: the scene's camera track, the clips of bank 3, the draw flags, the fade to black, the end by the script or Start; equal to a captured run, `SC3_ENDING_CAPTURE`, `tests/test_ending.gd`, `tests/test_ending_viewer.gd`; needs `ending_0075.glb` / `ending_0076.glb` from `make import`) and goes on to the staff roll; the console's martial-arts demo 0xa1
  plays outside the arcade loop (`--exhibition`: its timeline and stage 15 equal the console's attract,
  `tools/console_capture.py`), and so does the Lizardman demo 0xa0 (`--exhibition=0xa0`, its timeline equal to the console's on a
  patched attract), whose first side is the Lizardman-type fighter id 56 (with `--console-attract` the arcade's attract plays 0xa1 and
  the demonstrations of game mode 10 as the console's step 2; all 25 demonstrations `--console-attract=all` plays equal the console's,
  Lizardman's on the console's files, `tests/test_enbu_demo.gd` with `SC3_ENBU_CAPTURE`): its own files are not on the arcade's DVD, so they
  come from the console's disc (`make console-assets`), and without that image the viewer draws Lizardman's second costume, whose tail stays on; its slots and stage 12 are those of the console's scene viewer; the test
  menu screens and the password / 2D code are not ported; the
  coin settings are the remake's own (free play); the life rates per LIFE BAR equal the game's (docs/04 5.1); only the select's
  texts follow the Japanese bank.
* Content (docs/08 5.1, phase 4): every roster entry plays (Abyss and Night Terror with the packs of Zasalamel and Nightmare, Olcadan on his own body with a random fighter's pack and its weapon 7, another one every round behind the curtain: `docs/04` 2.2.1 "Olcadan's reload"), in every
  costume and colour, with any weapon of its group (a fighter glb is the body; `weapons/weapon_NNNN.glb`, one per WEAP package, is put on it at load time:
  `engine/weapon_attach.gd`, `docs/formats/model.md` 5.9; `--weapon=res://assets/weapon_0371.glb`, `--p2-weapon=`, R / `/` in the select; the three missing packages
  and the four old-format ones are not offered); the select runs the game's grids, timers, side
  states and both halves (`docs/04` 2.2.2); the game has no cancel button.
  A flow's bout writes each side's last WEAP-file index into the fighter's weapon words (`GameFlow.load_weapon_words`: 0 from the boot, 7 after an
  Olcadan, docs/04 2.2.1), as the game's loads do, whatever weapon is drawn. `tests/test_content.gd` runs the
  fighters, arenas and each weapon of each fighter on random pads (`SC3_CONTENT=1` for all of them), lists the commands / queries without a handler (none since 2026-11-21) and
  plays the computer players with every fighter (`SC3_CONTENT_ONLY=ai`; the only AI gaps it accepts are the jumps out of the data that Yun-seong's and Li Long's command files ship with, `docs/07` 1.7).
* Motion-script VM: of the effect commands the ones of 5000 .. 6015 that the packs call and 6027's tear (`engine/command_fx.gd`; the tasks equal forced captures of the game step by step, 5007 / 5009 of the scenes too, `tests/test_command_capture.gd` with `SC3_COMMAND_CAPTURE`; what they draw equals the captures' draw records, and on save states the frame's packets for 5000, 5001, 5017, 6002 and 6027 (`SC3_COMMAND_STATES`) and 5015's lens and rings; the arguments of 5019 past the size, which no script passes, are not), the floor dust, the weapon trails and the sprite system's default emitter, streaks (1006), ribbons (1018 on the 1010 point, 1020 kinds 14..16), 1018's flash and 1029's bursts are drawn, with the trails' mode-2 / 3 ribbons and the standing effects of 1032 and the fighter resets
  (the computer's Legend aura, the eye ribbons of Yoshimitsu / Night Terror / Abyss, Abyss's inhale `engine/inhale_fx.gd`; 1031 clears a side, its effect lights too), Inferno's flames with their particles, floor glows
  and four lights (`engine/inferno_flames.gd`, `engine/inferno_lights.gd`, `extras.sc3_flames` of his glb; equal to a captured bout, `SC3_FLAME_CAPTURE`) and the stun aura of the
  charge levels 1 .. 6 (`FighterFx.aura_step`, levels 1 .. 4 equal to a captured training charge, 5 / 6 to held levels, `SC3_AURA_CAPTURE`; the charge's levels and timing equal the game, `tests/test_soul_charge.gd`) (kind 18 of 1020 / 1025 is not
  ported: no pack calls it; the trails' hit colours are unreachable in the game). The falls, slams and throws of 2018 / 2019 and the wall hit raise
  their dust, grass blades, wind blast, sound and shake (`engine/body_impact.gd`, docs/06 8.0.2). The camera shakes of 15 .. 17 and 6022 / 6025 run (`engine/camera_shake.gd`: the drawn view alone
  moves, the eye the game's logic reads stays, `BoutCameras.eye`, but for the rest of a frame that breaks a guard, whose spark mesh leaves the moved one in the root, `BoutCameras.shake_blend`; the pad rumble that goes with them is empty in the arcade). The hit sparks run (`engine/hit_sparks.gd`: the contact
  codes' bursts with their disc / annulus emitters, the floor bounce on the stage table, HIT COLOR, the strike sounds, the attacker's trail
  stop) and light the fighters through the effect lights (`engine/effect_lights.gd` on the stage light list: the sparks' lights, 1011 ..
  1015's one-a-side lights at their set's point, the light dimming of 1007 .. 1009 / 1019 and the guard codes' dim flash, 1019's kill
  of the side's effect group) and draw the strong hit's shock wave and code 3's spark mesh (`engine/effect_objects.gd`: additive
  fans and billboards; the lights, the dimming and both objects' pieces equal the attract's captures step by step,
  `tests/test_effect_capture.gd` with `SC3_EFFECT_CAPTURE`; under the strong hit's light the fighters' evaluated light equals the
  game (`test_stage_lights.gd`) and their lit side saturates red as the game's does: on PCSX2x6 save states the game shows 1.00 .. 1.02 of the
  red the port adds (each fighter on its own, the light at the picture's frame, the 5-bit frame buffer's top) (`tests/render_state.gd`, `tools/test_state_capture.py` with `SC3_STATE_RENDER`), the game's effects left out by their own draw records (`tools/draw_records.py`); the fighters cast their shadows (`engine/shadow_volumes.gd`, `engine/shadow_pass.gd`, docs/05 3 "Shadows": modifier volumes on the bones, stretched along the light channel's shadow direction past the floor, the pixels whose count of volumes (an adding one + 1, a subtracting one - 1, modulo 16) is not 0 darkened toward the shadow colour, the blended fighter materials where the opaque scene behind them is (the shaders that hold `ShadowPass.mask_glsl`, on the pass's global uniforms); equal to the game's volumes in twelve save states, `tests/test_shadow_volumes.gd` with `SC3_SHADOW_STATES`); a fighter's and a weapon's blended layers stack in their draw lists' order, the same on every load (`engine/draw_layers.gd`, docs/formats/model.md 2.2 "Draw order"), and the layers of the draw sections 1 / 2 after the stage's blended ones, without depth, P1's weapon, P2's weapon, P1's body, P2's body, a section-0 blend (Rock's face) with depth before them, over the frame background or the surfaces set 0 drew before it, the stage behind or in front of those hidden under it, as the game draws set 0 before the stage (set 0 drawn again where such a blend draws: its mark, the z reset, each model's section-0 surfaces and blends in set 0's order, `FighterLight` SET0 redraw, `tests/render_section0.gd` with a display) (`FighterLight.priority`, docs/formats/model.md 2.2 "Draw sections"); the effect vertex pool, which the port does not limit, never runs out in
  the arcade, and the fighter-0x31 mesh has no arcade fighter); the brightness
  word's ramp of 1029 (`FighterFx.brightness`) darkens every effect and not only those that run after its task (no script the arcade starts holds the command), and 1021 / 1022's second ramp, the motion blur of the picture output, is asked for by the console's scenes alone and not ported (docs/08 5.1). With `--vm=off` a clip change jumps the pose and resets
  the spring physics (`tests/test_viewer.gd`).
* The weapons hang on the fighter's parent table (`engine/weapon_table.gd`, the style's switch FUN_001df440, `formats/animation.md`
  2.2): each layer's weapon local is re-expressed in the table slot's frame through that layer's own pose (the hands' chains on the
  standard shoulders; a chain through a weapon joint walks the layer's own sample of it up the clip's byte, the table slot's first
  step its table parent: Maxi's nunchaku; no clip a fighter can play in the arcade walks a joint its weapons draw, `tools/joint_walks.py`), byte -1 keeps last frame's matrix, bytes -2 / -3 take
  the playing fighter's weapon layer (a5/0000 chunk 9 by
  fighter +0x2324, `motions_0000.glb`'s `sc3_weapon_layers`, with the grip tilt of clip flag 0x1000,
  `viewer_0008_weapon_layer_tilt.png`); every weapon slot equals the game's on the captures (`tests/test_fighter_pose.gd` with
  `SC3_POSE_WEAPONS`); under the IK flag (+0x1d60: Seong Mi-na's stances, the victory poses) a chain through a shoulder
  takes the layer's IK target there, and a clip's placement byte 0 stands in the placement's frame less the root's x / z
  (`FighterPose._placement_local`; equal to the game on Rock's and Astaroth's time-up stands, `motion_rounds1`). Every
  weapon translation is scaled by the fighter size +0x3c0 as in the game (`formats/animation.md` 2.3). With `--vm=off` the clips'
  bytes stand in for the table and -1 / the bones the layer does not place use the pack's most common placement (the export's own choice; the game leaves such a slot as it was).
* Stages: the texture flip-books, sprite sheets and UV scrolls run (`engine/stage_tex.gd`; `viewer_0008_stage0102_fire_sheets_glints_0s_0_1s_0_2s.png`,
  `viewer_0008_stage0216_caustics_flipbook_0s_0_5s.png`), an op-8 block stepping only while its node is walked and its op-6 sphere
  is in the camera's view, as in the game (`StageTex.sphere_in_view`); the env-mapped passes (VU1 program 3: glints on blades, varnish, light spots) are drawn by
  the env shader of `engine/stage_tex.gd`, their `Cs*Ad+Cd` blend taking Ad from the pass under them [L]; the other 393
  destination-alpha draws (0291's floor, 0310's sheets over the lava) and the subtracting layers read what the draws under them left,
  drawn once more into a picture of their own (`engine/stage_under.gd`, `formats/stage-geometry.md` 4.1 "Layers that read the frame"), and so do
  the shadows, which fall on the half-transparent floors too (`05-rendering-audio-ui.md` 3 "Shadows"); the shadows are drawn whole,
  the remake's own: under a low, near camera the arcade drops a leg's shadow and keeps the foot's spot (`--arcade-shadows` does as
  it does); the
  blocks on a stage's UV table step every frame.  The stage export places every packet by its node's **rest** matrix (`formats/stage-geometry.md`
  3.2; before, local objects piled up around the origin: `docs/samples/remake/viewer_0008_stage0102_node_matrices_before_after.png`,
  `viewer_0008_stage0040_0428_node_matrices_before_after.png`); every draw node is its own MeshInstance3D (`node_NNNN`), drawn in the
  game's draw-stream order (`sorting_offset`), each node's blended draws as child instances in theirs (`DrawLayers.split`, `formats/stage-geometry.md` 3.2: before, 0270's sky planes took turns in front of its mountains' backdrop); a negative weight shows a node of section 0 and hides one of the blended section 1
  (FUN_00104960).  The viewer's orbit camera is not
  the game's (`--camera=bout` runs the GameCamera, `--camera=showcase[=N]` the attract's showcase slot of the director with request N;
  a game flow's attract bout runs the director's mode 7 itself, at phase 1 / 2 frame 0 with `AttractDirector.REQUESTS`, and phase 1's bands,
  `docs/05-rendering-audio-ui.md` 3.1 / 3.2, through the sub-camera blend; the throw camera starts on command 47, `BoutCameras.throw_commands`, equal to scripted bouts of the game step by step), so which nodes it shows differs from a bout (the screen-test occluders use Godot's frustum; under the game's camera the captures
  match, e.g. the mist planes over the cliff of 0000); the weight words of the gimmick objects (node record kind 4,
  `formats/stage-geometry.md` 3.1) start from their round-start values (breakable debris and broken versions hidden:
  `viewer_0008_stage0400_debris_rest_vs_round_start.png`), the clip players (type 0) sample their clips into the matrix arrays
  every frame (`viewer_0008_stage0564_clip_players_rest_2s_3_5s.png`: waves passing the ship of 0564) and the kind-3 movers carry
  their target matrices along spline paths (`viewer_0008_stage0000_eagle_kind3_mover_1_9s_2s_2_1s.png`: an eagle of 0000;
  `viewer_0008_stage0074_raft_mover_banks_0_1s_10s_30s.png`: the river banks passing the raft of 0074; the mover and the nodes of
  0074 match a capture of the game, as do the eagles of 0000 / 0014 / 0021), the fire-arrow launchers (type 6), the bats (type 12) and the cannon splashes of 0102 (type 5 with effect type 15, with the shot, its trail and the spray) and the mice of 0040 / 0236 (type 10, reacting to the viewer's fighter) are ported, the debris flights (started with `--break=G` and by the effect commands 6022 / 6025) and the other gimmick types are ported too, among them the breakable walls of types 1..4 (`engine/stage_walls.gd`: the stage push's wall hits crack / break them, `--wall=G` / `--wall-break=G` by hand); the instance flags (attract / event fades, bounce kicks) stay 0 (the
  pulse record's sound never plays: the DVD's only pulse record, on 0428, has b2 = 0); the skinned packets (0x10 tuples) are skinned on the CPU every frame over their arrays and lit like the rigid ones (`viewer_0008_stage0606_skinned_curtains_0_5s_2s_4s.png`)
  where a ported system places them, which is all 361 nodes (the 75 of cloth and chains, 0102's sails among them, on the stage's springs, `StageAnim`).  `--pos=15,-6,3` is the old view beside the hull,
  `--stage=res://assets/stage_0000.glb` an open ring (`viewer_0008_stage0000_start_p1_p2.png`).  Of the stage effect objects
  (`formats/stage-geometry.md` 3.1 / 3.3) the self-running ones run in `engine/stage_fx.gd`: lens flares (`viewer_0008_stage0216_lens_flare.png`; the sun's visibility
  from an 8 x 8 probe view, the screen tint of 0088 / 0164 read by command 5015's rings alone, as in the game), snow / ash / embers, rain with floor splashes and the
  wave sheets of 0344 (`viewer_0008_stage0344_rain_wave_sheets.png`), will-o'-wisps (`viewer_0008_stage0130_wisps.png`), falling
  rocks, the leaf vortex, cherry blossoms, Grand Labyrinth's fireflies (`viewer_0008_stage0284_fireflies_20s.png`) the flip-book strips of 0116 (`viewer_0008_stage0116_flipbooks.png`) and the lightning of 0344 / 0592
  (`viewer_0008_stage0592_lightning.png`, `viewer_0008_stage0344_lightning.png`: first strike on frame 182, bolts with branches, clouds,
  glow and sparks, type 23's weight words, the thunder of `LgtSE`; the scene-light colours run in `StageLights`), on the game's generators; the soft glow of node record kind 6 is the
  packet's passes (`engine/stage_glow.gd`) and the distortion grid of 0310 / 0324 / 0331 / 0400 the packet's warp in the strips'
  triangles and its mix (`engine/stage_haze.gd`, in the GS's integers, equal to the game's pictures within the 16-bit picture's step; the
  grid steps on the bout's or the flow's generator, the game's one libc `rand` state, each update equal to the game's for the same state;
  every other drawer (the stage objects, the fighters' effects, the wind, the voices, the BGM's random track, the select) draws the same
  generators in the game's mix, `docs/03` 4.1 "Who draws what"; the stream's position against a live game is checked for the grid alone); `--filter=off` turns both off (`viewer_0008_stage0014_glow_off_on.png`, `viewer_0008_stage0310_distortion_off_on.png`).  The stage
  effects' and gimmick objects' one-shot sounds (FUN_0027c460: thunder, meteor strike, flip-book strips, fire arrows, bats, cannon
  splashes, animals, the wall clips of stage 7) play through `SoundSE.positional` at the game's volume and pitch; the stage's loop
  voices (the table 0x45f9f0: ambience and point sources at the sound slots, which the meteor, the bats and the type-68 objects
  move) and the type-68 objects' one-shots run in `engine/stage_sound.gd` (`StageSound`).  A fighter that sinks into the lava of 0310, the one stage of a lava splash, throws up flames
  and smoke with the sound of its weight (`engine/fx_lava.gd`, `formats/stage-geometry.md` 3.3 "Lava splash"; `--splash` shows it at the fighter).
* Lights: the stage's light table (`extras.sc3_lights`, a4 chunk 2) loads into `engine/stage_lights.gd` (`StageLights`: the
  engine's loader, light update and per-channel evaluation, checked one step at a time against the game) and lights the fighter
  through `engine/fighter_light.gd` (the VU1 programs 0 / 1 / 2 with each material's constants, `extras.sc3_light`;
  `viewer_0008_stage0040_light_on_off.png`); `--light=off` draws the fighters under one white light over a high ambient (`FighterLight.PLAIN_BLOCK`),
  the shaders, blends and passes the same, without fog and shadows). The fighter's
  channel point is the mean of its body node and weapon bone [L]. The stage's vertices are lit like VU1 does with op 0xb's constants and the block of channel 0
  (`engine/stage_shade.gd`, `extras.sc3_light.states` + TEXCOORD_1.x; stage-geometry.md 4.2) and fogged by its light table
  (`engine/gs_fog.gd`, root-a4.md 4.2; the fighters and weapons take no fog;
  `viewer_0008_stage0102_vertex_light_off_on.png`); `--light=off` leaves the stage on its vertex colours alone. The lightning's `LgtLight` re-colours the lights
  (`viewer_0008_stage0592_lightning_light.png`: before a strike / during its flash), and so does the meteor of 0324 / 0331
  (`MeteoSun`, `viewer_0008_stage0324_meteor_light.png`: far, approaching, the strike's flash). Two owners add lights of their own: 0236's treasure
  (`engine/clip_lights.gd`) and Abyss, who darkens his opponent within 3 m (`engine/abyss_lights.gd`; root-a4.md 4.1 "The lights of tasks").
  Colours are multiplied and blended like the GS does, in their stored gamma values: every shader writes the frame buffer's
  values and `engine/gamma_frame.gd` (`GammaFrame`, a CompositorEffect on each 3D camera) decodes the frame once after the
  transparent pass (docs/05 3.5):
  `viewer_0008_gamma_before_after.png`.
* `assets/` and `.godot/` are generated and not part of the sources.
