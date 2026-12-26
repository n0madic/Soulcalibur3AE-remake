# tools/

Python 3 (stdlib + numpy + Pillow). Always run with isolated mode: `python3 -I tools/<script>.py ...`. Each script has `--help`/usage text.
Large data (the 1.1 GB `root.olk`, extracted slots) is never stored in this repository.

## Asset pipeline (remake phase 0)

```bash
make extract ISO=pcsx2x6/NM00031/NM00031.iso   # root.olk (+ bgm/voice.afs) -> work/dvd/ex/a1..a5
make assets                                    # whole DVD -> work/dvd/assets/{stages,fighters,weapons,motions,effects}/*.glb + manifest.json
make verify                                    # SHA-256 of every output vs docs/data/golden_assets.json (756 files)
make import                                    # copy the converted files to remake/assets and import them in Godot
make test                                      # all tools/test_*.py (set SC3_A5_DIR / SC3_A4_DIR for the real-data checks)
pyright                                        # type check of tools/ (pyrightconfig.json: tools/ on the import path), 0 errors
```
`convert.py all` runs in parallel (about 50 s for the DVD on an M1 Pro, 1.7 GB of glb), fails on any conversion error and lists skipped inputs (116 a4
camera tracks / tables, 4 old-format weapons) in the manifest. `--audio <dir with bgm.afs>` adds the BGM streams as WAV, the voice lines and the battle load's jingle (a2/0005 chunk 11 ->
`audio/jingle.wav`; off by default: GBs).
The golden hashes are reproducible run to run; they depend on the numpy / Pillow versions (PNG encoding of the textures); the current file (2026-12-21) equals a DVD converted with Python 3.15, numpy 2.5.5, Pillow 13.0.0 on all 756 files (numpy 2.4.3 gave other bytes for the same code, 2026-10-17).

## Reproduction recipe

```bash
ROOT="$PWD"; W=/tmp/sc3work; mkdir -p $W
chdman extracthd -i sc31001-na-dvd0-b.chd -o $W/NM00031.raw     # CHD -> raw/ISO (or use pcsx2x6/NM00031/NM00031.iso)
7z e $W/NM00031.iso root.olk bgm.afs voice.afs se.afs -o$W/iso   # extract archives from the ISO
python3 -I tools/olk.py extract $W/iso/root.olk $W/ex           # -> $W/ex/a1..a5/<slot>.bin
python3 -I tools/ps2mc.py extract soulclb3/sc31001-na-a.ic002 $W/dongle
python3 -I tools/nlz.py sc3game $W/dongle/SC3GAME $W/sc3game_A10.bin
# derived tables
python3 -I tools/kh11_cmds.py $W/ex/a5 docs/data/mscript_usage.csv                  # command / query / SCHEDULE usage in all KH11 scripts
python3 -I tools/kh11_cmds.py --flags $W/ex/a5 docs/data/mscript_flags.csv          # status flag / value usage
python3 -I tools/joint_walks.py $W/ex/a5 $W/ex/a3 $W/ex/a2                         # clips that walk any fighter's drawn weapon joints
python3 -I tools/mscript_commands.py docs/data/mscript_usage.csv docs/data/mscript_commands.csv
python3 -I tools/mscript_commands.py --queries docs/data/mscript_usage.csv docs/data/mscript_queries.csv
python3 -I tools/bgm_map.py $W/sc3game_A10.bin docs/data                           # docs/data/stage_bgm.csv
python3 -I tools/hand_shapes.py work/ghidra/b03/sc3game_B03.bin docs/data/hand_shapes.csv   # the hand-shape tables (animation.md 2.5)
# build B03 (DVD): fully offline, no emulator
7z e $W/NM00031.iso SC3AC10.BIN SC3AC11.BIN -o$W/b03enc
mkdir -p $W/b03 && python3 -I tools/sc3ac_crypt.py image $W/b03enc/SC3AC10.BIN $W/b03/sc3game_B03.bin   # decrypt + NLZ -> flat EE image (base 0x100000)
# (optional cross-check from a running emulator: EnablePINE = true, then tools/pine_dump.py dump 100000 4e5080 ram.bin)
# the emulator's paths: PINE's socket $TMPDIR/pcsx2.sock (pine_dump.sock_path); the save states that state_capture.py /
# glow_capture.py take from a slot in PCSX2x6's ~/Library/Application Support/PCSX2x6/sstates, SC3_SSTATES=<folder> elsewhere
# (a capture writes over its slot, slot 1 unless --slot says otherwise, and the emulator keeps only the state before as .backup:
# copy the slot's files aside first and put them back after)
# spring physics ground truth (back up pcsx2x6/NM00031.ps2 first; attract mode is enough):
#   tools/swing_capture.py capture --player 1 --frames 900 --out work/captures/swing_p1.json [--fighter-struct]
#   tools/swing_capture.py summary work/captures/swing_p1.json --char work/dvd/ex/a5/0158.bin
#   tools/swing_capture.py replay --player 1 --out work/captures/swing_replay1.json   (the springs under a Standard bout's K.O.
#                                                     replay, frames by the phase's time; right after the emulator)
#   tools/swing_capture.py scene --out work/captures/console_tail_swing1.json   (the console's a3 scene 0xa0: the severed tail's
#                                                     springs; stock PCSX2 on `console_capture.py patch`'s image, fighters 14,56)
# the console disc's six files of the Lizardman without a tail (a3-scene-package.md 3.3 "The tail comes off"), then `make import`:
#   make console-assets CONSOLE=<image of the console disc>          (tools/console_assets.py -> work/console_assets)
# his demonstration on the console (docs/03 2.3), on a clone of the image patched to play it in the attract's step 2; stock PCSX2:
#   tools/console_capture.py patch IMAGE.iso --elf SLUS_212.16 --step2 --demos 56
#   tools/console_capture.py demo --out work/captures/console_enbu_tail1.json --shots DIR --seconds 420
#   tools/console_capture.py demo-ref work/captures/console_enbu_tail1.json work/captures/console_enbu_tail1_ref.json
# every fighter's demonstration in the console's Exhibition Theater, the pads from a file of buttons (docs/03 2.3 "The console's theatre"):
#   tools/console_capture.py patch IMAGE.iso --elf SLUS_212.16 --pad
#   tools/console_capture.py demo --out work/captures/console_theatre3.json --pads FILE --unlock --shots DIR
# the palettes and constants the console mixes for the colour numbers 8 and 9 (formats/model.md 1.2):
#   tools/console_capture.py patch IMAGE.iso --elf SLUS_212.16 --step2 --demos 56 --edit-colours
#   tools/console_capture.py colours --out work/captures/console_colours1.json
#   tools/camera_capture.py scenes --join --out work/captures/camera_window1.json   (a challenger's window alone, from its first frame)
#   tools/mech_capture.py capture --fighters 5,0x11 --weapons 2,5 --ticks 2400 --out work/captures/mech_attract3.json
#                                                     (the weapon mechanisms of Voldo and Nightmare, 1 / 2: --weapons 0,0, 2 with
#                                                     --poke; replay: SC3_MECH_CAPTURE, tests/test_weapon_mech.gd)
#   tools/motion_capture.py capture --world --a5 work/dvd/ex/a5 --pads tools/pad_scenarios.json:tip_wall --out work/captures/tip_wall.sc3cap
#                                                     (and tip_staff, tip_grass: the weapon tips' words, SC3_STEPS_CAPTURE;
#                                                     guard_impact: the hit types 0xc / 0x12, docs/09 9.3, a one-step check and a
#                                                     free run of test_motion_vm.gd)
#   tools/sprite_capture.py capture --frames 2400 --out work/captures/sprite_attract3.json   (the fighter sprite system: every
#                                                     particle array / group / emitter task, the particle pools, the 1010 points,
#                                                     both fighters' matrices and ids, dt; replay: SC3_SPRITE_CAPTURE make test-godot)
#   tools/sprite_capture.py capture --build B03 --frames 1700 --force work/dvd/ex/a5 --calls '1010,23;1010,9;1018;1029,64;...'
#                                                     --out work/captures/sprite_forced1.json
#                                                     (the calls no bout makes, 1018's flash and ribbons, 1029's bursts: rewrites the
#                                                     scripts in RAM as `commands --force` does, restart the emulator after it; the
#                                                     save states taken under it: work/captures/states_flash/g_*.p2s, extracted by
#                                                     state_capture.py, SC3_DRAW_STATES on test_draw_records.py -k mirrored
#                                                     -k newest_sprite -k rebuilt (the rewinds of its many ribbons do not end in a
#                                                     reasonable time) and on tests/test_fighter_fx.gd)
#   tools/sprite_capture.py capture --build B03 --frames 3000 --out work/captures/effect_attract3.json --shots work/captures/effect_shots
#                                                     (the same plus the hit effects' tasks, dimming and factors, window shots of
#                                                     new waves / lights; replay: SC3_EFFECT_CAPTURE on tests/test_effect_capture.gd)
#   tools/sprite_capture.py capture --pads tools/pad_scenarios.json:auto_break --frames 560 --out work/captures/effect_mesh1.json
#                                                     (a scripted bout: guards broken by one-hit guard gauges, whose spark mesh
#                                                     bounces on stage 0400; both paths in SC3_EFFECT_CAPTURE, comma-separated, with
#                                                     SC3_EFFECT_STAGE=<remake/assets/stage_0400.glb>; restart the emulator after it)
#   tools/sprite_capture.py commands --force work/dvd/ex/a5 --frames 900 --timeout 400 --out work/captures/commands_forced3.json
#                                                     (the tasks of the motion commands 5000 .. 6027, their data and both fighters'
#                                                     matrices.  The attract's bouts call almost none of them: --force has
#                                                     force_commands.py rewrite the constant arguments of both fighters' motion
#                                                     scripts in RAM to every call of the packs (--ids 5017,6012: some
#                                                     commands alone; --kinds tear,stain: only these tasks, every step of a bout
#                                                     makes dust and smokes); restart the emulator after it;
#                                                     replay: SC3_COMMAND_CAPTURE on tests/test_command_capture.gd; a save state
#                                                     taken meanwhile, state_capture.py extract: SC3_COMMAND_STATES on the same)
#   (work/captures/states_shadow/t0414_*, SC3_SHADOW_STATES: save states of a Standard run's first bout, intro_capture's
#                                                     Driver.standard, its stage id written to 24 as the select's leaves, both
#                                                     fighters put on (3.17, 1.29) / (1.04, 0.98) by pad_script.place_fighters 45
#                                                     frames before each: the arcade's shadows broken off at the foot (the pictures
#                                                     of _300 / _380), docs/05 3; a_* / p_* there: attract bouts of Mitsurugi against
#                                                     himself on that stage id, the extracts alone, p_* with the fighters placed)
#   tools/sprite_capture.py commands --force work/dvd/ex/a5 --kinds impact --out work/captures/commands_impact1.json
#                                                     (the body impacts' bursts of 2018 / 2019 with the MT19937 state: 06 8.0.2)
#   tools/sprite_capture.py commands --pads tools/pad_scenarios.json:lava_fall --kinds lava,lava_flame,lava_smoke \
#       --out work/captures/lava_fall1.json           (a fighter falls into stage 0x11's lava: stage-geometry.md 3.3 "Lava splash"; started
#                                                     right after the emulator, as every scripted bout; the script's kick leaves P1 in
#                                                     the ring, the fall is the AI's play after it, in four of six takes; the same replay)
#   tools/motion_capture.py capture --world --ai --exact --a5 work/dvd/ex/a5 --a1 work/dvd/ex/a1 --pads tools/pad_scenarios.json:lava_fall \
#       --out work/captures/lava_kick5.json           (that kick at the lava's edge, a free run of test_motion_vm.gd: SC3_FREE=0; _6 with
#                                                     --frames 1300; on an idle machine: a frame lost with a pad press or a fall's draw in it
#                                                     parts the free run from the game, as in lava_kick2 .. 4; pack: tools/capture_pack.py)
#   tools/motion_capture.py capture --world --a5 work/dvd/ex/a5 --pads tools/pad_scenarios.json:dark_zone --out work/captures/dark_zone1.json
#                                                     (the ground's light zones on 0414, stage-geometry.md 6: SC3_ZONE_CAPTURE on
#                                                     tests/test_light_zones.gd)
#   tools/sprite_capture.py capture --pads tools/pad_scenarios.json:throw_camera --out work/captures/sprite_throw1.json
#                                                     (the sparks of a throw's blows, command 1017: SC3_SPRITE_CAPTURE, SC3_EFFECT_CAPTURE)
#   tools/sprite_capture.py capture --script --pads tools/pad_scenarios.json:throw_camera --frames 1250 --out work/captures/sprite_throw2.json
#                                                     (--script: each frame's motions, faces, whole matrix arrays and hit shapes too, so
#                                                     what a script's call starts is compared: SC3_SCRIPT_FX_CAPTURE on
#                                                     tests/test_fighter_fx.gd; SC3_SPRITE_CAPTURE and SC3_EFFECT_CAPTURE too; :nm_bolt to sprite_bolt1.json, the bolt of Nightmare's
#                                                     throw on a lying opponent)
#   tools/sprite_capture.py capture --script --force work/dvd/ex/a5 --calls '1010,23;1016,0,23;1016,1,90;1005,23,30,1,136;...'
#                                                     --frames 1200 --out work/captures/sprite_calls1.json   (1001, 1005, 1016 and 1026
#                                                     where no bout makes them; the same replay)
#   tools/sprite_capture.py capture --script --sound --every 3 --force work/dvd/ex/a5 --calls '2001,16385,4;2001,16386,300;2001,16386,0;1026,3,13516'
#                                                     --frames 700 --out work/captures/sprite_calls3.json   (the face ids of 2001: --sound
#                                                     keeps the attract's sound on, without it the game drops its voice commands)
#   tools/sprite_capture.py commands --force work/dvd/ex/a5 --calls 6022,5,20,100,98,50 --kinds debris_air,debris_floor,debris_mark \
#       --stage 9 --frames 240 --out work/captures/debris_s09.json   (the flying pieces of a breakable: SC3_DEBRIS_CAPTURE on
#                                                     tests/test_stage_anim.gd)
#                                                     PCSX2x6 crawls at about 1 frame a second while other windows cover its own.
#   tools/sprite_capture.py capture --charge --frames 900 --out work/captures/aura_training1.json   (joins a training bout and holds
#                                                     P1's A + B + K: the frames also keep the stun aura's words; replay:
#                                                     SC3_AURA_CAPTURE on tests/test_fighter_fx.gd)
#   tools/sprite_capture.py capture --aura 5,6 --frames 1000 --out work/captures/aura_held1.json   (value 19 of P1 held at each
#                                                     level through PINE: the levels no charge reaches; the same replay)
#   tools/sound_capture.py capture --out work/captures/sound_state1.json   (the sound buses and sliders, 05 5.1: the attract, then
#                                                     a Standard bout; replay: SC3_SOUND_CAPTURE on tests/test_sound_bus.gd)
#   tools/sound_capture.py voices --seconds 330 --out work/captures/voices_attract1.json   (the key-ons asleep, the bank engine and
#                                                     the 48 voices, 05 5.1 "The voices"; --play: a Standard run; replay:
#                                                     SC3_VOICE_CAPTURE on tests/test_voice_mix.gd)
#   tools/sound_capture.py music --out work/captures/music_scenes3.json   (the music's stream over the scene changes, 05 5.1 "When a
#                                                     scene's music starts": the attract, a training game to the ranking screen, a
#                                                     challenger's window; replay: SC3_MUSIC_CAPTURE on tests/test_music_scenes.gd)
#   tools/sound_capture.py music --continues --out work/captures/music_continue1.json   (a Standard run lost again and again with
#                                                     CHARACTER CHANGE AT CONTINUE on, starts on CONTINUE? into the select; replay:
#                                                     SC3_CONTINUE_CAPTURE on the same test)
#   tools/legend_rules_capture.py capture --out work/captures/legend_rules1.json   (a Legend bout's masks, battle rules, ability
#                                                     blocks and lives on given stats, 04 2.2.2; replay: SC3_LEGEND_CAPTURE on
#                                                     tests/test_legend.gd)
#   tools/wind_capture.py capture --frames 600 --out work/captures/wind.json   (wind root + every emitter + both fighters' wind / position,
#                                                     root position / facing, battle phase and round: the start placement, 06 2.3)
#   tools/stage_capture.py capture work/dvd/ex/a4 --force 0 --slot 0 --out 'work/captures/stage_{slot:04d}.json'   (--force: the next
#                                                     attract bout loads that stage id, written through PINE; --layout N picks
#                                                     its layout: --force 1 --layout 1 --slot 21 for 0021)
#   tools/stage_capture.py capture work/dvd/ex/a4 --frames 600 --out work/captures/stage.json   (stage node streams of the bout
#                                                     on screen, saved as stage_NNNN.json; replay: SC3_STAGE_CAPTURE + SC3_STAGE_GLB make test-godot)
#   tools/smoke_capture.py capture --free-play --seconds 70 --press 0:0x8000:0.3:1,@3:0x0400:0.05:1 --out work/captures/smoke_select6.json
#                                                     (the select's smoke, docs/04 2.2.2; --free-play writes u32 1 to 0x528d98, so
#                                                     sc3_credit_mode reads 'F' (the credit word 0x457350 is rewritten every frame);
#                                                     --press writes a player's device pad block
#                                                     0x398490 + 0xd0 player (+0 held, +4 pressed, +0xc repeat: the select moves its
#                                                     cursor on +0xc); Start on player 1 during player 2's bout (or the reverse)
#                                                     opens the versus select with the joining player picking; presses without '@'
#                                                     stop once smoke appears; scene id 0x41a708
#                                                     (8 battle, 16 ranking); one PINE client at a time: killing a second one mid-reply
#                                                     killed PCSX2x6 with SIGPIPE; check: smoke_capture.py check FILE --image
#                                                     work/ghidra/b03/sc3game_B03.bin, or SC3_SMOKE_CAPTURE + SC3_B03_IMAGE tools/test_smoke_capture.py)
#   tools/glare_capture.py capture --seconds 37 --goto 0x11:20,0x05:13 --image work/ghidra/b03/sc3game_B03.bin --out work/captures/glare_select3.json
#                                                     (the weapons' glare on the select's previews, model.md 5.10: GlareMan, its
#                                                     STRIP / FOLLOW / SET / SET_PART tasks and flashes, their vertex buffers and
#                                                     bone matrices, the fighters' id / variant / weapon words; start it on the
#                                                     select; --goto walks
#                                                     P1's cursor to each fighter id on the grid B03 0x4d2c40 and stays; repeated
#                                                     polls of one frame are dropped, `compact FILE` drops them from older files;
#                                                     replay: SC3_GLARE_CAPTURE tests/test_weapon_glare.gd)
#   tools/select_capture.py capture --entry standard --walk 60 --end shared --out work/captures/select_versus1.json
#   tools/select_capture.py capture --entry legend --player 2 --out work/captures/select_legend2.json   (player 2 joins and picks;
#                                                     `--entry training`: select_training2.json)
#                                                     (the character select's rules, docs/04 2.2.2: the main task, the 30 cells,
#                                                     cursors, rolls, timer and both fighters' select words every frame, the pads
#                                                     it writes; joins from the attract on free play, one entry a run: standard
#                                                     (player 2 joins: a versus select, a seeded walk of the grid; --end random
#                                                     --seed 2: select_versus2), training, legend; `--join first|second|stage`:
#                                                     the other player joins in the first pick (select_join2, legend), the second
#                                                     (select_join1, legend --player 2) or the stage select (select_join3,
#                                                     training); `summary FILE`;
#                                                     check: SC3_SELECT_CAPTURE tests/test_select_capture.gd)
#   tools/trail_capture.py capture --fighters 0xb,0xe --seconds 720 --out work/captures/trail_attract4.json
#                                                     (the weapon trails' samplers, motion-commands.md 5: of both fighters the
#                                                     sampler table +0x3c24, each live sampler task's head (slots, vectors, ring
#                                                     head) and rings, the slots' matrices of all three matrix arrays and +0xb90;
#                                                     each attract bout's pick is forced to the --fighters pair (pad_script
#                                                     force_fighters; Ivy's two-matrix samplers, Lizardman's slot 9); start it on
#                                                     the attract, no pad is written; `summary FILE`; replay: SC3_TRAIL_CAPTURE
#                                                     tests/test_trail_capture.gd)
#   tools/flame_capture.py capture --frames 2000 --timeout 240 --force 18 --out work/captures/flame_attract1.json
#                                                     (Inferno's flames, stage-geometry.md 3.1 type 18: he is put into the next
#                                                     attract bout, start it right after the emulator; per tick his tasks (flames,
#                                                     floor glows, the pool with its particles, the four lights), matrix arrays,
#                                                     hits and the VSync count; `summary FILE`; replay: SC3_FLAME_CAPTURE
#                                                     tests/test_inferno_flames.gd; the port's pictures of Inferno's save states:
#                                                     SC3_FLAME_STATES tools/test_flame_capture.py)
#   work/captures/states_select/smoke_1.p2s .. smoke_5.p2s: save states of the character select while a preview comes in
#                                                     (their screenshots a frame or two older than the memory): the smoke's draw
#                                                     records and the fighters' light (docs/04 2.2.2 "The smoke")
#   tools/dim_capture.py capture --out work/captures/dim_attract1.json --states work/captures/states_dim --slots 5,6
#                                                     (the attract without a pad: the dims at two bouts' ends, each poll's scene,
#                                                     brightness, display hold and frame counter of P1, and a state saved at two
#                                                     brightnesses; the slots' own states are overwritten; `pictures FILE` compares
#                                                     the states' screenshots; replay: SC3_DIM_CAPTURE test_screen_fade.gd,
#                                                     tools/test_dim_capture.py; docs/05 3.3)
#   tools/legend_capture.py capture --seconds 1000 --out work/captures/legend_screens2.json   (from the attract: free play, the
#                                                     mode select's LEGEND, a Legend run whose bouts the human wins (the computer's
#                                                     life set to 1); per frame the battle globals, the load's intro, the help window,
#                                                     BATTLE RESULT and its change screen, the run block, the Legend table and bytes;
#                                                     `summary FILE` lists the screens; replay: SC3_LEGEND_SCREENS_CAPTURE make test-godot;
#                                                     `--karma --fight SECONDS`: the human fights SECONDS before the computer's life
#                                                     is set to 1, and KARMANBO's tasks, queue and the fighters' statistics words are
#                                                     added per frame, with the scoring inputs `score` (the round result, the clock's
#                                                     seconds, the human fighter, both fighters' life scale and life) (`legend_karma2.json`;
#                                                     replay: SC3_KARMA_CAPTURE=<absolute path>
#                                                     test_legend_karma.gd, docs/06 12.2); `--ends perfect,hurt,ring,time`: how
#                                                     each battle is won in turn (the human's life left at 150, the loser put
#                                                     over the void, the clock run out), `legend_ends1.json`: --karma --fight 6
#                                                     --ends ring,hurt,time,ring --seconds 1000; `--player 2`: joined and
#                                                     played on the second pad, `legend_player2.json`: --karma --fight 20
#                                                     --player 2 --seconds 260 --ends perfect,ring,hurt; `lost` the human's
#                                                     own ring out; the summary, its name entry and the ranking's typed too:
#                                                     `legend_player2_full.json` / `legend_player2_weaken.json`: --karma --fight 5
#                                                     --player 2 --seconds 1100 --exp 800000 (EXP set in battle 8, for the
#                                                     registration) --ends perfect,ring,lost,hurt,lost,time,perfect,perfect;
#                                                     `legend_names1.json` / `legend_names2.json`: --karma --fight 5 --cuts (Start
#                                                     on the summary's states) --seconds 1000 --exp 1500000 --ends perfect,ring,hurt;
#                                                     `legend_skills1.json`: --skills --karma --fight 40 --seconds 420 (the skills on
#                                                     the screen, every skill's chance written to 1: SC3_SKILL_CAPTURE
#                                                     test_skill_display.gd, docs/06 12.1)
#   tools/petal_capture.py capture --stage 20 --frames 900 --out work/captures/petals_0358.json   (--stage 29: petals_0508.json)
#                                                     (the cherry blossoms of the next attract bout, forced to the stage, from
#                                                     the load on: the tasks' blocks, the shadows' light words, the view, the wind;
#                                                     start it right after the emulator; `summary FILE`; replay: SC3_PETAL_CAPTURE
#                                                     tests/test_petals.gd)
#   tools/petal_capture.py state --stage 20 --seen 4 --slot 10 --out work/captures/states_petals/p0358b.p2s
#                                                     (a save state with that many petals on the picture, `--slot` the emulator's
#                                                     own slot it goes through: put its files back after; then `state_capture.py
#                                                     extract ... --a4-dir`, tests/render_state.gd, test_petal_capture.py with
#                                                     SC3_PETAL_STATES)
#   tools/motion_capture.py capture --a5 work/dvd/ex/a5 --a1 work/dvd/ex/a1 --ai --world --frames 5000 --timeout 1500 \
#       --out work/captures/ai_attract4.sc3cap       (the attract's bouts with the computer players' state: both brains, the AI
#                                                     generators' indices, the pad histories and move memory, the libc rand
#                                                     state, each fighter's command file matched against a1; `summary FILE`
#                                                     lists the AI frames, actions, keys and levels; 07 section 1.6; a free
#                                                     run of its sets 0 / 5 / 9 with both sides driven by the ported
#                                                     computer players: SC3_FREE=<set> SC3_FREE_AI=1 with
#                                                     SC3_MOTION_CAPTURE on test_motion_vm.gd, the viewer assets of
#                                                     `make import`; equal to the game to their ends, each tick from the
#                                                     states the frame before's read found and the draws SC3_AI_DRAWS=1
#                                                     makes test_ai_vm.gd print; 08 section 5.1, phase 6)
#   ... --ai --world --exact --out work/captures/ai_exact4.sc3cap   (right after the emulator: a stub on the AI's call copies the random
#                                                     generators' states and the vsync counter at each side's step, the last 32
#                                                     ticks of them: `rng1` / `rng2` of a frame, `lost` for ticks no read settled in,
#                                                     with both pads `pad1` / `pad2` of a stub on the pad's read;
#                                                     from them test_ai_vm.gd needs no other draw, and SC3_FREE_AI=1 equals the
#                                                     game to the bouts' ends: `ai_exact4` sets 4 / 9 / 13, `ai_exact6` (--training)
#                                                     0 .. 5, `ai_exact3` 1 / 2 / 3 / 5, `ai_exact2` (--standard) 3; 07 sections 1.7, 1.10; SC3_TRAINING_CAPTURE=
#                                                     ai_exact3 on test_training.gd: RANDOM GUARD's class, 07 section 1.14)
#   --ai captures also hold each fighter's battle statistics +0x46c8 .. +0x4e9b: SC3_STATS_CAPTURE on
#       remake/tests/test_battle_stats.gd, 06 section 12
#   tools/motion_capture.py capture --a5 work/dvd/ex/a5 --a1 work/dvd/ex/a1 --ai --world --ability --frames 4000 --timeout 400 \
#       --out work/captures/ai_ability3.sc3cap       (the attract's bouts while both fighters' ability fields (+0x26f0) are written
#                                                     after every frame: the chances 1.0 (the game draws up to ~2000 MRG numbers
#                                                     a tick, so the one-step cannot follow a roll below 1), the knock-back factor
#                                                     1.5, the shares 0.1, and once a bout a life of 230, since the attract deals
#                                                     no damage at full life; SC3_WORLD=1 SC3_REACT=1 on test_motion_vm.gd
#                                                     compares the event words, 06 section 12.1)
#   tools/motion_capture.py capture ... --ai --world --ai-actions 0x6,0xb,... --out work/captures/ai_rare1.sc3cap
#                                                     (writes the chosen AI actions into the event tables of both command files in
#                                                     RAM, so that actions the arcade's bouts seldom or never pick run; the capture
#                                                     keeps the patch, which the tests apply to the DVD's file; 07 section 1.14;
#                                                     ai_rare2.sc3cap: --ai-actions 0xf,0x12,0x1b,0x1c,0x28,0x2a,0x2f,0x3c
#                                                     --ai-any-key, on every key)
#   tools/motion_capture.py capture --a5 work/dvd/ex/a5 --a1 work/dvd/ex/a1 --ai --standard --frames 6000 --timeout 900 \
#       --out work/captures/ai_standard2.sc3cap      (start it right after the emulator: joins from the attract, starts a
#                                                     Standard run and captures its first bout, the human side idle)
#   tools/motion_capture.py capture --a5 work/dvd/ex/a5 --a1 work/dvd/ex/a1 --ai --training --timeout 900 \
#       --out work/captures/ai_training3.sc3cap      (start it right after the emulator: joins from the attract, starts the
#                                                     training bout and cycles the computer's CPU mode with Start + right,
#                                                     EASY, NORMAL, HARD, STAND, RANDOM GUARD, EASY, while the player's side
#                                                     walks forward and attacks; one set per mode; replay with
#                                                     SC3_AI_CAPTURE, 07 section 1.14, and SC3_STATS_CAPTURE, 06 section 12)
#   the three captures on disk (2026-12-23) are taken with --world, and
#       --world --pads tools/pad_scenarios.json:<names> motion_pads4 / motion_rounds1 (--joints too: motion_joints8); the frames hold the
#       drawn view too (`view`, but for motion_pads4), and a free run of each bout (SC3_FREE=<set> on test_motion_vm.gd) follows the
#       game to its end, 09 9.3
#   --ai --world --pads tools/pad_scenarios.json:impacts,wall_hit,juggle_down,counter_trade,throws      stats_pads1.sc3cap
#       ...:slam_front,slam_back,auto_break,guard_along (stats_slams1), ...:just_impact (stats_just1), ...:combo_restart
#       (stats_restart1): scripted bouts with the battle statistics, for their event bits 2, 4, 0x40 and 0x20000 (SC3_STATS_CAPTURE, 06 section 12) and as free runs (09 9.3)
#   the same call with --ai --world --pads tools/pad_scenarios.json:ai_nightmare (ai_cervantes, ai_xianghua, ai_hwang;
#       ai_astaroth,ai_astaroth: twice) takes the bouts whose scripted attacks raise the AI's special keys (the script leaves the
#       other side to the AI, "N AI"): SC3_AI_CAPTURE on test_ai_vm.gd, 07 section 1.14 "The special keys' bouts"
#   tools/capture_pack.py pack work/captures/motion_x.json --replace     (a motion capture without loss at a quarter of its size, .sc3cap;
#                                                     `unpack FILE.sc3cap OUT.json --sets 1,4` writes the frames of some bouts
#                                                     alone, which the tests read as the whole capture)
#   tools/reload_capture.py capture --out work/captures/reload_standard1.json   (right after the emulator: a Standard run played
#                                                     as Olcadan, each opponent at one point of life: the battle's words, the
#                                                     curtain and both fighters' file words per frame through the rounds' phase
#                                                     0xa; `summary FILE`; replay: SC3_RELOAD_CAPTURE make test-godot)
#   tools/ranking_capture.py capture --pages 6 --out work/captures/ranking_attract1.json   (no pad: the attract's ranking
#                                                     scenes (0x0a), each with the rankings block and usage counts, per
#                                                     frame the page words, the page task's frame count and the sprite
#                                                     tasks under it; `summary FILE`; replay: SC3_RANKING_CAPTURE make test-godot)
#   tools/results_capture.py capture --out work/captures/results_standard1.json   (plays a Standard run to its clear on
#                                                     free play, the computer's life cut to 1.0 in each fight; per frame of
#                                                     scene 0x36 the frame time, the stage records and RankStan; `summary
#                                                     FILE`; replay: SC3_RESULTS_CAPTURE make test-godot)
#   tools/credit_capture.py capture --lose-first --shots work/captures/credit_shots --out work/captures/credit_standard1.json
#                                                     (the attract without a pad, then a Standard run on free play, its
#                                                     first battle lost and continued; per frame the vsync count, the
#                                                     scene, the battle globals, the HUD flag, the overlay's layout word
#                                                     and the sides' +0x22c6; window shots of the overlay's states at a
#                                                     known blink; `summary FILE`; replay: SC3_CREDIT_CAPTURE make test-godot;
#                                                     a menu scene's shot waits SETTLE vsyncs, a bout's its fight, since the
#                                                     window shows the last scene's frame through a load; `--attract-only`;
#                                                     `--state SLOT` takes the pictures from save states written over that slot
#                                                     (keep a copy of it) instead of the window, a locked screen will do, and adds
#                                                     the logos and scene 0x10; `--game-over` loses and lets CONTINUE? run out;
#                                                     `--gate-start` joins by a Start pressed while the overlay's gate is off
#                                                     (credit_gate1.json: `--attract 150 --gate-start --lose-first --seconds 420`);
#                                                     tools/legend_capture.py and tools/staff_capture.py take `--state` too)
#   tools/xfade_capture.py capture --out work/captures/xfade_attract1.json --pictures work/captures/xfade_pictures1
#                                                     (the attract without a pad: per poll the vsync count, the scene, the
#                                                     battle phase and frame, the X-Fade's busy flag, the display hold, the
#                                                     renderer's copy words (+0xef the copy state) and the X-Fade tasks'
#                                                     alpha, elapsed frames and frames; the copied pictures as PNGs; `summary
#                                                     FILE`; replay: SC3_XFADE_CAPTURE make test-godot; docs/05 3.3)
#   tools/staff_capture.py capture --out work/captures/staff_roll1.json [--shots 20,700,5380] [--shot-dir work/captures/staff_shots1]
#                                                     (waits for the title, then sends the game to the staff roll (scene 0x2f)
#                                                     by data writes; per poll the roll's clock and schedule, the two slide
#                                                     tasks, the sprites and the logo; window shots at given clocks; `summary
#                                                     FILE`; replay: SC3_STAFF_CAPTURE make test-godot; docs/03 2.4.1)
#   tools/ending_capture.py capture --out work/captures/ending_standard1.json [--shots 5,200,390,500,600,735] [--shot-dir work/captures/ending_shots1]
#                                                     (plays a Standard run to its last battle on free play, then records every
#                                                     frame of battle phase 0x19, the ending's a3 scene 0x4b / 0x4c: the event
#                                                     block (clock, bytes, per-side words), the screen fade, both fighters' clip
#                                                     players, draw flags, position, the views' sub-cameras; window shots at given
#                                                     event clocks; `summary FILE`; `--rights N` another fighter, N cells right of
#                                                     the start cell; `--night-terror` the last battle against him, by the score
#                                                     (ending_abyss2.json: `--rights 2`; ending_nightterror1.json: `--rights 3
#                                                     --night-terror`); replay: SC3_ENDING_CAPTURE make test-godot,
#                                                     docs/03 2.4.1 "The ending's scene")
SC3_SETUP_ARGS='38c460 4e4a80 77310 4ec8f0 100000,100250,3228e8' tools/ee_ghidra.sh import $W/b03/sc3game_B03.bin $W/b03   # Ghidra project, B03 layout
tools/ee_ghidra.sh import $W/sc3game_A10.bin $W/a10                                  # same for A10 (default layout)
tools/ee_ghidra.sh addfn $W/a10 107700 1078b8 1078f0 227780                          # entry points auto-analysis misses (reached via run-time-relocated tables)
tools/ee_ghidra.sh addfn $W/b03 107700 1078b8 1078f0 227298
python3 -I tools/fn_align.py align $W/a10/sc3game_A10.bin $W/a10/out/functions.csv $W/b03/sc3game_B03.bin $W/b03/out/functions.csv docs/data/b03_function_map.csv $W/data_map.csv
python3 -I tools/fn_align.py port docs/data/b03_function_map.csv $W/data_map.csv docs/data/ee_symbols_b03.csv docs/data/ee_symbols_engine.csv docs/data/ee_symbols_combat.csv
tools/ee_ghidra.sh apply $W/b03 docs/data/ee_symbols_b03.csv 1                      # names into the B03 project (col 0 = A10 addresses for the A10 project)
```

## Captures gone from disk

`work/` is not in the repository, and the captures the docs cite as evidence by these names were deleted before 2026-12-23. The
findings stand on the runs of their dates; to run a check again, use the capture in the second column (all taken with the calls above;
the `.sc3cap` ones are unpacked first, `tools/capture_pack.py unpack`).

| Named in the docs | Capture that replaces it in the checks |
|---|---|
| `motion_attract1` .. `3`, `motion_world1` .. `6`, `ai_attract3`, `ai_stats1` | `ai_attract4` |
| `ai_standard1`; `ai_training1` / `2` | `ai_standard2`; `ai_training3` |
| `ai_ability1` .. `3` | `ai_ability3` (taken again with `motion_capture.py --ability`) |
| `motion_joints1` / `2` / `4` / `6`, `swing_joints_maxi*`, `swing_joints_ivy*` | `motion_joints8` |
| `nt_ring_vm1` / `2`, `nt_ring_out4`, `motion_byte0_1`, `timeup_taps1` | `motion_rounds1` |
| `motion_pads1` .. `3` | `motion_pads4` |
| `smoke_select1` / `5` / `7`; `glare_select1` / `2`; `trail_attract1` .. `3` | `smoke_select6`; `glare_select3`; `trail_attract4` |
| `effect_attract1` / `2`, `sprite_attract1` | `effect_attract3`, `sprite_attract3` |
| `light_attract7` .. `9` (the later attract stages, the strong hit's light) | `light_attract6` (the first attract bout) |
| `legend_screens1`, `legend_karma1`, `credit_standard2`, `intro_standard1`, `select_random1` | the same names with the other number on disk; `select_versus2` |
| `xfade_attract3` / `5`, `camera_attract1`, `camera_director1` / `2` | `xfade_attract1`, `camera_bout2`, `camera_director3` / `4` |
| `replay_live3` | `camera_replay1` (`camera_capture.py replay`; `SC3_REPLAY_CAPTURE` on `test_camera_director.gd`) |
| `load_standard1`, `load_attract1`, `load_wait1` | `intro_standard3`, `intro_attract1` (`intro_capture.py capture`, `--attract`; `SC3_LOAD_CAPTURE` on `test_battle_load.gd`, comma-separated) |
| `load_probe0324` / `0344`, `mover_load0074` / `stream_load0074` | `load_tasks0324`, `load_tasks0344`, `load_tasks0074` (`intro_capture.py capture --attract --force 18` / `19` / `4 --tasks`; `SC3_LOAD_TASKS` on `test_intro_capture.py`, `SC3_LOAD_CAPTURE` on `test_battle_load.gd` and, 0074's mover, `test_stage_clock.gd`) |

Read by no check: single live probes and pictures whose result the docs state and a test holds as numbers (`vs_load1`, `vs_tasks1`,
`vs_shots1`, `vs_states1`, `credit_attract3`, `credit_shots2` / `3`, `xfade_pictures3` / `4`, `stage_tex_95`; `swing_p1`, the other side of
`swing_p2`).  The console's `console_enbu_2`, `console_a1_1` and `console_a0_1` were taken again on 2026-12-25 on patched clones of the
console game's disc image (`console_capture.py patch`, `demo`, `capture`; stock PCSX2, the image outside this folder); `console_a0_weapon1`
and `console_a0_hide1`, the live probes of a hidden side's weapon, were not (a3-scene-package.md 3.3 states their result).

## Index

| Area | Tools |
|---|---|
| Media / boot | `iso_list.py`, `console_assets.py` (Lizardman's four bodies without a tail and two weapons with the severed one from an image of the console's disc: the a3 scene 0xa0, his demonstration), `edit_color.py` (the console's EDIT COLOR: a model's palettes mixed for the colour numbers 8 and 9, `test_edit_color.py`), `ps2mc.py` (PS2 memory-card images), `nlz.py` (Namco LZ), `romdir.py` (IOP ROMDIR), `proverb_unpack.py`, `entropy_map.py`, `ee_ram_compare.py`, `pine_dump.py` (PINE client: status, EE RAM dump, save state, u32 writes), `capture_pack.py` (packs a motion capture without loss, `.sc3cap`, and unpacks it whole or by bouts), `wind_capture.py` (per-frame PINE capture of the stage wind root, its emitter list and the fighters' wind, model.md 5.6), `stage_capture.py` (per-frame PINE capture of the stage node streams: animation and instance-motion records, world matrices and weights of every draw node, occluder values, camera, clip rows, targets, the words / matrix arrays other systems write and the kind-3 mover registry; `--force` puts the next attract bout on a chosen stage, `--savestate N` saves an emulator state the moment a wanted stage is captured (the `.p2s` members are zstd: `eeMemory.bin`, `vu1Memory.bin`, `GS.bin`, whose GS local memory starts at its byte 425 and holds the frame, docs/05 3 "Shadows"); `remake/tests/test_stage_anim.gd` replays them, stage-geometry.md 3.2), `motion_capture.py` (`--ai --a1 DIR` adds the computer players' state: the AI generators' indices and both brains (B03 0x44bd00 .. 0x44f2e0), the pad histories, per-side fighter words and move memory (B03 0x452740 .. 0x452c80), the libc `rand` state (B03 0x4b0590, read once after the frame), each fighter's command-file pointer and ready flag +0x3de0 / +0x3de4, its battle statistics +0x46c8 .. +0x4e9b and per set the command file matched against the a1 files (`cmd`: address, size, a1 slot, exact); the summary lists per side the frames the AI step ran, the actions (+0x151c) and keys (+0x1a24) by frames, the actions started and the levels; `--standard` first starts a Standard run with `results_capture.py`'s driver (Start until the mode select, STANDARD, A until the bout loads) and leaves the human side idle (the a5 / a1 indexes are built before the run starts; `ai_standard1.json` was taken with them built after it and misses its first bout's match reset); `--training` (not with `--standard` / `--pads` / `--force`) starts a training bout through the same driver (the mode select's third entry, game mode 0x1a) and captures each CPU mode for a fixed number of frames while the player's side plays a script (`ai_training1.json`, 07 section 1.14; the connection waits while the emulator's VM boots and fails its first reads); the drivers' pad writes (`legend_capture.py` `Driver.pad`: the held, pressed and repeat words 0x398490 + 0 / 4 / 0xc at each poll, the frames between reading the hardware pad 0) make a held button a press every 1 .. 3 frames, so no pure hold can be driven this way (the Soul Charge's re-presses, 09 section 3.1); `tools/test_motion_capture.py`; 07 section 1.6; `remake/tests/test_ai_vm.gd` replays the command VM's steps on them, 07 section 1.7: the VSync counter is read 0 or 1 vblank after the tick (always 1 in `ai_attract3.json`, mostly 0 in `ai_standard1.json`), and two equal reads can still catch a tick half done (`ai_standard1.json` frame 1142: the brain's text half rewritten); every motion capture reads a frame until two reads in a row agree with the fighter counter unchanged (1 ms after the counters moved, at most 12 ms; the fixed 3 ms wait of earlier captures kept 118 of 300 frames when the emulator ran its ticks in bursts, the settle loop 299); `--world` adds the whole matrix arrays, the collision owner, the pose scales, the stage push tables, per bout the shape objects of the owner's lists +0x200 / +0x210 and per frame the hit shapes' activity words `act` and the body spheres' world centres `body` (the pose as the body push saw it, before the leg IK): `motion_world1.json` (without `act`), `motion_world2.json` (without `body`), `motion_world5.json` / `motion_world6.json` (with); `--shake` adds the camera shake's state (`shake_wall1.json`, 05 3.2 "The shake"); `--joints` adds the chained weapons' joint springs (Maxi, Ivy, Aurelia, Li Long: every object of both fighters' weapon chain lists of class B03 0x4b27b8, walked again when a list head changes, 0x270 bytes each frame, the mode / weight words, `motion_joints6.json`, model.md 5.6 "Chained weapons"); per-frame PINE capture of both fighter objects' motion parts - channels, clip players, pose layers, pad, position / facing, flags and values - plus the VM registers, argument buffer and the battle globals; tables once per bout; `summary`; `remake/tests/test_motion_vm.gd` replays them, 07 section 6.7; `--pads FILE:NAME` runs a scenario of `pad_script.py` and keeps its tables and counters as `pads`, the summary compares the scripted hold words with them), `pad_script.py` (scripted pads for the attract bouts, B03: a stub in free EE RAM 0x1f00000 behind the CPU input step's `jal` at 0x237a30 feeds `sc3_set_fighter_pad` from a u16 table per side, indexed by the fight phase's timer, and leaves the other frames to the AI; scenarios are JSON segments in numpad notation (`"1 6A"`, `"30 2G"`, `"20 AI"`) with an optional stage, forced when the attract leaves its intro scene, optional fighters (their ids and costumes, written in the frame the title asks for scene 8, before its battle load reads them: `force_fighters_early`; the tool warns when the loaded resource ids, kept as `pads[].loaded`, are not theirs, docs/09 9.2; corrected 2026-11-24: earlier written with the stage, after the load), a `place` of x / z positions that moves the fighters to an edge or a wall (`motion_pads3.json`, docs/09 9.3) and a `poke` that writes one byte of a fighter at a fight frame (`nt_forced`: the ring-out flag, docs/06 2); it also gives the bout plain damage (max life 240 and lives one float step below 240, past the attract's two no-damage rules); `install` waits through the boot (PINE fails its reads while the emulator's VM starts) and must run before the first bout (`motion_capture.py` installs before it indexes the a5 files), because PCSX2x6 dies (SIGBUS) on a PINE write into compiled code, and the patch stays until the emulator quits; `load` / `clear` / `status` / `show`; 07 section 3.3), `hit_log.py` (the hit log of a motion capture: per frame and fighter the applied hit type `+0x3acc` or a life change, with 20 combat fields; `summary` per set and type, `list [--set N] [--round N]`; `remake/engine/hit_log.gd` records the same table from the bout, 09 section 9.1), `force_commands.py` (the calls of the effect commands 5000 .. 6015 in the motion packs, and their arguments written over the constants of other commands' calls in a running game's scripts, for `sprite_capture.py commands --force`; there `--calls` gives calls no pack holds (5007, 5009), `--every` how many of the scripts' calls are rewritten, `--stage` the attract bout's stage), `sprite_capture.py` (per-frame PINE capture of the fighters' sprite system FUN_0020c588: its tasks found in the task pool by their update functions, the particle pools read twice, the 1010 points, the fighters' matrices and ids, dt; `summary`; `remake/tests/test_fighter_fx.gd` replays the array steps, motion-commands.md 5; the hit effects' own tasks ride along (`effects`: the effect lights, the shock wave and its pieces with their ten vertices, the spark mesh and its pieces with their sprite records, found by their vtables +0x4c), per frame the light dimming's two entries, the light list's channel factors, the hold words, the render context's +0x410 and the fighters' hit-stop and model draw bytes; `--shots DIR --max-shots N` shoots the emulator's window when a new shock wave or effect light appears; `remake/tests/test_effect_capture.gd` replays them, `SC3_EFFECT_CAPTURE`, motion-commands.md 5 "Hit effects"), `se_export.py` (SE / voice banks of `mmp` containers -> PCM + JSON index (the global, weapon, stage and voice banks and each fighter's own bank, CHAR chunk 2), the SE table a2/0005 chunk 14 -> CSV, the voice package's tables; `convert.py` writes `sounds/` and, with `--audio`, the narrator lines 0x10 .. 0x7f; 05-rendering-audio-ui.md 5.3 / 5.4), `camera_capture.py` (per-frame PINE capture of the camera views 0x445820: the root, its 8 sub-cameras and weights, the director mode, both fighters' blocks and the globals the GameCamera reads; `--only-game` keeps the frames where the GameCamera has weight; `remake/tests/test_bout_camera.gd` replays them, 05-rendering-audio-ui.md 3.1; every frame holds the camera shake's state too (`shake`, 05 3.2 "The shake", `remake/tests/test_camera_shake.gd`); `eyes --pads FILE:SCENARIO` samples the root's eye and target against the drawn ones around a spark mesh, without a pause in between (`SC3_SHAKE_EYES`); a scenario's `poke` holds memory words, as in `motion_capture.py`; `--pads FILE:NAME` takes a scripted bout of `pad_script.py`, every frame of it, `--start-shakes AXIS` writes shakes into the state; `--director` keeps the frames where another sub-camera has weight, with the whole slot table, every sub-camera, the slot records, the showcase request and both fighters' current matrix arrays; `remake/tests/test_camera_director.gd` replays them, 05 3.2; `--throw` keeps only the frames where the director's throw camera (slot 3, type 12) is on: none in the attract; `--vsync` steps on the VSync count, not on P1's counter, which stands at 0 while a bout is set up; `--delay` the seconds from a new count to the reads; `--settle` reads the slots, cameras and fighters twice and keeps only the frames in which nothing changed: the director's references are taken with `--director --settle --delay 0.006`; `--player` with `--pads` gives the scripted bout the cameras of a player's (the battle kind 0), the throw camera with them, and `--orbits A5_DIR` rewrites the throws' tracks into orbits in RAM (restart the emulator after it): `SC3_THROW_CAPTURE`, 05 3.2 "Type 12"; `scenes` drives one Standard run through both entrances, a drawn round, CONTINUE?, the continue and a challenger's window, keeping those frames: `SC3_SCENES_CAPTURE`, 05 3.2 "Checked against the game"), `title_capture.py` (PINE capture of the camera of the title's dark frames: the words of both fighters' blocks that the GameCamera reads at the last bout's end and at the title's start, the ranking's stage, page and last eye and the render context's eye and direction frame by frame; `--play` a Standard run lost at once first, `--blocks` other blocks written into the game's memory in the logos, `--ring` the fighters' ring-edge levels; `remake/tests/test_bout_camera.gd` replays it, 03 2.4.1), `track_capture.py` (per-frame PINE capture of the stages' camera tracks: the track's frame, the MotionCamera's keys, the views' eye and target and the scene's `M^-1`; `--rankings` the stage codes the next ranking screens show, `--play --bouts` those of a Standard run's battles, whose stage intros play, `--a4-dir` two angles that count the stage's frames; `remake/tests/test_throw_camera.gd` replays it, `docs/formats/stage-geometry.md` 7), `intro_capture.py` (per-frame PINE capture of a Standard run's battle start: free play, Start, STANDARD, the select's A, A, then from the battle load the profile, mode, phase and its time, the director's mode and the views object's 8 sub-cameras with their weights, sub-camera 3's angles, target and distance (`cam3`), slot 3's count and variant (`slot3`) and both fighters' body and camera points until the fight has run `--fight` frames; `remake/tests/test_throw_camera.gd` replays the round intro's weights and the great camera, `SC3_INTRO_CAPTURE`, 05-rendering-audio-ui.md 3), `eye_capture.py` (per-frame PINE capture of both fighters' current matrix array slots 0 .. 88, the face context +0xc50 .. +0x1180, the flags and the eye target; `remake/tests/test_face_pose.gd` replays the eyes' look, model.md 5.7), `swing_capture.py` (per-frame PINE capture of a fighter's spring physics objects (the chained weapons' joint springs too, held to P = N, apart from the plain springs' checks, with the joint springs' mode / weight and the fighter id +0x2324 they are built by), all three bone-matrix arrays, its pause / reset flags and optionally the whole fighter object, one run of counters per round (the counter +0x4388 restarts every round, `runs`; under the fighter pause it stands still, so no sample is added); a read is kept only when every spring is committed and the current matrix array is that pass's, else the counter is read again (`reject`; the reasons by reads, counters and battle phase in the file's `dropped`), and the capture ends once the spring objects are gone (`LOST_LIMIT`); `--poke OFFSET:SIZE:VALUE` writes into the fighter object before every read (data only; `0x257c:2:8` forces Ivy's joint mode 2); `summary` checks them against the decoded records and lists the samples whose matrix array was read before or during the joints' commit (`joints_off`); `remake/tests/test_swing.gd` replays them, a chained weapon's joint springs where the matrices after the pass give their clip pose back, model.md 5.6), `console_capture.py` (the console's exhibitions on stock PCSX2: `patch` a clone of the Deluxe disc image (`cp -c`, the ELF's words patched in the file, as a PINE write into compiled code kills PCSX2) so that every attract step plays a given scene with given fighters, `capture` per frame of battle phase 0x16 the battle block, stage, scene slot and both fighters' motion channel, clip player and words through PINE, with window shots at given record frames, `summary`; a3-scene-package.md 3.3 "Checked on the console"), `sc3ac_crypt.py` (offline decryption of `SC3AC10.BIN` = build B03, key files), `fn_align.py` (A10 <-> B03 function alignment, symbol porting), `ghidra/Disasm.java` (instruction listing of the functions containing given addresses: `tools/ee_ghidra.sh run work/ghidra/a10 Disasm.java out.s 1c4eb8`, for VU-macro code the decompiler garbles), `vu_disasm.py` (VU micro-program disassembler over the VIF MPG uploads of an EE image: `dis work/ghidra/a10/sc3game_A10.bin 38ca90 933 990`, 05-rendering-audio-ui.md 2) |
| Save states and render checks | `state_capture.py` (emulator save states at the strong hit's light and what the port needs to draw their frame: `extract STATE OUT --a4-dir work/dvd/ex/a4 --a5-dir work/dvd/ex/a5`), `model_anims.py` (the floats the engine steps in the loaded model files of a state: UV animations, flip-books, gears, flickers), `light_packets.py` (the fighters' light blocks in a state's VU1 packets), `model_list.py` (the model lists and GS state of a saved frame), `draw_records.py` (the effect tasks' draw records and a reference rasterizer of them), `glow_capture.py` (the stage glow's packet model and pairs), `light_capture.py` (per-frame PINE capture of the light evaluation, root-a4.md 4.1; `--fighters ID,ID` / `--force STAGE` pick the attract bout, `--tasks` adds the light tasks' memory), `spu_state.py` (the sound chip's memory of a state: the reverb's delay lines and registers, each sounding voice's channel words) |
| Containers | `olk.py` (olnk), `chunks.py` (chunk container), `afs.py` |
| Textures / audio | `gsmem.py` + `a2_gstx.py` (GS textures), `mmp_vag.py` (SPU2 banks), `adx2wav.py`, `lpb.py`, `audio_inventory.py` (`docs/data/audio_inventory.csv`, git-ignored) |
| Archive decoders | `a1_parse.py` (cpudata), `a2_parse.py` (cdata), `a3_parse.py` (event), `a4_parse.py` (stage -> OBJ/PNG), `a5_parse.py` (human: models, clips, catalog, `bind_pose` / `rest_rotations` / `node_bone`, `pose_frames` = body pose + helper-bone rules, clip `parents` of the weapon bones) |
| Remake assets | `gltf.py` (minimal glTF 2.0 .glb writer), `sc3_gltf.py` (fighter / weapon / motions / stage / effect texture set a2/0000 -> glb), `convert.py` (whole-DVD pipeline, manifest, golden hashes), `text_bank.py` (the executable's system text banks -> `select/text_bank.glb`, docs/04 4.1), `kanji_font.py` (the second text engine's font a2/0017 -> `select/kanji_font.glb`, docs/05 4.3), `shadow_volumes.py` (the fighters' shadow-volume records of the executable, docs/05 3), `viewer_assets.py` (the files `make import` copies for the viewer; the AI command files, MODE DATA and fighter-info records), `phone_heat.py` (the heat line of `make android-bench-run`), `release_engine.py` (the folder of `make run-release` / `bench-release`: Godot's release export template of macOS, Linux or Windows beside links to `remake/`), `sys_font.py` (the system fonts of the executable `SC3AC10.BIN`: its texture package at B03 0x3a1010 as 16 palette pages and the six font records -> `select/sys_font.glb`, docs/05 4.1), `import_pins.py` (the imported textures of `remake/assets` kept lossless: pins every texture `.import` against Godot's Detect 3D, which re-imports a texture an editor 3D view draws VRAM-compressed, Godot then imports the rewritten files again, a later run removes the compressed products left behind; `--check` lists the files off the pins; `make import` runs it, new files take `remake/project.godot`'s `importer_defaults`), `../Makefile`, `../remake/` (Godot viewer) |
| Game code | `kh11_cmds.py` (usage statistics of commands/queries/flags in KH11 scripts), `joint_walks.py` (the clips every fighter (Olcadan under every pick) can play in a bout, the select, the VS screen and the ending, walked through the weapon joints it draws under its style's table, `formats/animation.md` 2.2), `mscript_commands.py` (semantic tables -> `docs/data/mscript_*.csv` and the Markdown tables), `bgm_map.py` (stage -> BGM, `docs/data/stage_bgm.csv`), `ee_tables.py` (regenerates `docs/data/characters.csv`/`stages.csv`), `ee_glyphs.py`, `ee_movevm.py` (AI VM), `ee_motionvm.py` (motion-script VM), `ee_ghidra.sh` + `ghidra/*.java` (headless Ghidra import/analysis) |
| Tests | `make test` (runs `make test-godot` too: `remake/tests/test_*.gd`, headless Godot, by `godot_tests.py`: `TEST_JOBS` at a time, each in a user data dir of its own and under a time limit, `TEST_TIMEOUT`, `test_godot_tests.py`): `test_chunks.py`, `test_console_assets.py` (the console's files found in an image; `SC3_CONSOLE_ISO`), `test_closed_files.py` (every `open()` of the tools is a `with` item, files are read and written whole by pathlib), `test_afs.py`, `test_a4_parse.py`, `test_a5_parse.py`, `test_bgm_map.py`, `test_kh11_cmds.py`, `test_pine_dump.py`, `test_fn_align.py`, `test_sc3ac_crypt.py`, `test_gltf.py`, `test_sc3_gltf.py`, `test_convert.py`, `test_wind_capture.py`, `test_eye_capture.py`, `test_intro_capture.py`, `test_motion_capture.py`, `test_se_export.py`, `test_stage_capture.py`, `test_swing_capture.py`, `test_sprite_capture.py`, `test_vu_disasm.py`, `test_console_capture.py`, `test_import_pins.py` (the pins, the repair, `project.godot`'s defaults and, when `remake/assets` exists, its state) and the other `tools/test_*.py` (`python3 -I tools/test_chunks.py`; set `SC3_A5_DIR` / `SC3_DEC` to also validate against the real extracted data; `test_sc3ac_crypt.py` takes `SC3_AC10` / `SC3_AC11` / `SC3_KEY`, `test_vu_disasm.py` `SC3_A10_IMAGE`, `test_convert.py` `SC3_ISO_DIR`) |
