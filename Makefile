# SC3 remake: tests and the asset pipeline (docs/08-remake-plan.md phase 0).
#   make test                       unit tests (synthetic data); add SC3_A5_DIR / SC3_A4_DIR / SC3_DEC ... for real-data checks
#   make test-godot                 tests of the Godot runtime (remake/tests), TEST_JOBS at a time (default: half the CPU cores; 1 runs
#                                   them one by one), each in a user:// of its own (tools/godot_tests.py) and killed after
#                                   TEST_TIMEOUT seconds (default 600, 0: no limit); SC3_SWING_FIGHTER=<fighter glb>,
#                                   SC3_SWING_WEAPON=<its weapon glb> and SC3_SWING_CAPTURE=<tools/swing_capture.py JSON> add the one-step check against the game
#   make extract ISO=<NM00031.iso>  root.olk (+ bgm/voice.afs) -> $(WORK)/ex/a1..a5
#   make assets                     whole DVD -> $(OUT) (glb + manifest.json), fails on any conversion error
#   make audio                      voice.afs / bgm.afs -> $(AUDIO)/audio (WAV, GBs; needs `make extract`'s $(WORK)/iso)
#   make convert                    make assets + make audio: the whole conversion after `make extract`
#   make verify                     compare $(OUT)/manifest.json with docs/data/golden_assets.json
#   make import                     copy the converted files to remake/assets and import them in Godot: every stage, fighter (its
#                                   costumes, colours, weapons, motion pack), the select's files, the SE / voice banks, the roster's
#                                   AI command files (a1, raw); links the streamed audio of `make audio` as remake/assets/audio
#   make console-assets CONSOLE=<image>   the six files Lizardman's demonstration and the scene 0xa0 need and the arcade's DVD lacks
#                                   (his body without a tail, the severed tail) from an image of the console disc -> $(CONSOLE_OUT); then `make import`
#   make run-release                the game on Godot's release export template (remake/README.md "Speed": less time a game frame
#                                   than on the editor binary), of this machine (macOS, Linux, Windows; TEMPLATES=<the export
#                                   templates' folder>); SCENE=res://viewer/viewer.tscn ARGS="--stage=..." another scene and
#                                   its flags, RENDER_THREAD=separate Godot's experimental render thread
#   make bench / bench-release      a bout's frame times (remake/viewer/frame_bench.gd) on $(GODOT) / on the release template;
#                                   BENCH_FRAMES, BENCH_SCENE (the viewer's flags), RENDER_THREAD=separate
#   make android / android-install  the Android APK (remake/export_presets.cfg "Android", release template, arm64) in $(MOBILE)/android,
#                                   and onto the phone adb sees; android-bench / android-bench-run: the bench build (a training
#                                   bout's frame times, viewer/frame_bench.gd), installed, run and its report taken from the log
#   make ios                        the Xcode project ("iOS") in $(MOBILE)/ios, built unsigned (IOS_SDK: iphoneos, the link checked;
#                                   iphonesimulator needs a template with an arm64 simulator library, remake/README.md "Exports")
#   make pack / run-pack            a ready-to-run desktop package (the release engine and the game's files: the imported assets,
#                                   the raw files, the streamed audio in QOA) in work/pack/<platform>, of PLATFORM: macos, linux
#                                   or windows, one or several; default: this machine's.  The presets "macOS" (universal),
#                                   "Linux" and "Windows Desktop" (x86_64) of remake/export_presets.cfg; each needs Godot's export
#                                   templates.  run-pack runs this machine's package (ARGS= the arcade's flags)

WORK   ?= work/dvd
OUT    ?= $(WORK)/assets
A1     ?= $(WORK)/ex/a1
A2     ?= $(WORK)/ex/a2
EXE    ?= $(WORK)/iso/SC3AC10.BIN
AUDIO  ?= $(WORK)/audio_out
# the files of `make console-assets CONSOLE=<image>` (tools/console_assets.py), which `make import` copies when they are there
CONSOLE_OUT ?= work/console_assets
PY     ?= python3 -I
# this machine's system and its platform name of PLATFORM, for the defaults below
HOST_OS       := $(shell uname -s)
HOST_ARCH     := $(shell uname -m)
HOST_PLATFORM  = $(if $(filter Darwin,$(HOST_OS)),macos,$(if $(filter Linux,$(HOST_OS)),linux,windows))
GODOT  ?= $(if $(filter Darwin,$(HOST_OS)),/Applications/Godot.app/Contents/MacOS/Godot,godot)
TEST_JOBS ?=
TEST_TIMEOUT ?=
GOLDEN := docs/data/golden_assets.json
# the release engine: the export template of $(GODOT)'s version (the editor's "Manage Export Templates" installs them), its
# binary put with links to the project in $(RELEASE) (tools/release_engine.py)
RELEASE       ?= work/release
GODOT_VERSION  = $(shell $(GODOT) --version | sed -E 's/\.(official|custom_build).*//')
TEMPLATES     ?= $(GODOT_DATA)/export_templates/$(GODOT_VERSION)
# the program in $(RELEASE); on Windows the console wrapper, which prints to the terminal
RELEASE_BIN    = godot_release$(if $(filter windows,$(HOST_PLATFORM)),.console.exe)
RENDER_THREAD ?=
THREAD_ARGS    = $(if $(RENDER_THREAD),--render-thread $(RENDER_THREAD))
# BENCH_FIXED=1: one VM tick in every drawn frame, so that two builds measure the same frames (remake/README.md "Speed")
FIXED_ARGS     = $(if $(BENCH_FIXED),--fixed-fps 60)
VIEWER_SCENE  := res://viewer/viewer.tscn
BENCH_FRAMES  ?= 900
BENCH_SCENE   ?= --training --camera=bout
PACK_DIR      ?= work/pack
PLATFORM      ?= $(HOST_PLATFORM)
PACK_UNKNOWN   = $(filter-out macos linux windows,$(PLATFORM))
# a .app on macOS, elsewhere a zip: it keeps the program's executable flag whatever system wrote it
MACOS_PACKAGE    = $(PACK_DIR)/macos/sc3.$(if $(filter Darwin,$(HOST_OS)),app,zip)
LINUX_PACKAGE    = $(PACK_DIR)/linux/sc3.x86_64
WINDOWS_PACKAGE  = $(PACK_DIR)/windows/sc3.exe
# the program of this machine's package (in the .app, one file named after the project)
RUN_PACK_macos   = "$(PACK_DIR)/macos/sc3.app/Contents/MacOS/"*
RUN_PACK_linux   = "$(LINUX_PACKAGE)"
RUN_PACK_windows = "$(WINDOWS_PACKAGE)"
MOBILE        ?= work/mobile
APK            = $(MOBILE)/android/sc3.apk
# BENCH_NOGAME=1: the bench as no game (export_presets.cfg "Android bench, no game": the manifest's android:isGame false, its
# own package and files), to see whether a phone's game service holds the clocks down
BENCH_PRESET   = Android bench$(if $(BENCH_NOGAME),$(comma) no game)
BENCH_APK      = $(MOBILE)/android/sc3_bench$(if $(BENCH_NOGAME),_nogame).apk
BENCH_PKG      = local.sc3.remake.bench$(if $(BENCH_NOGAME),.nogame)
BENCH_OUT      = $(MOBILE)/android/bench$(if $(BENCH_NOGAME),_nogame)
comma         := ,
# android-bench-run: the runs back to back (a phone's throttling shows in the later ones), the seconds a run may take, the
# seconds it waits for the user's unlock, and BENCH_INSTALL= to run the APK installed before (a 2 GB install takes minutes)
BENCH_RUNS    ?= 3
BENCH_WAIT    ?= 600
BENCH_UNLOCK  ?= 120
BENCH_INSTALL ?= 1
ADB           ?= adb
# the APK's signature: the keystore of the environment, else the editor's debug keystore (a private build)
# Godot's data folder (the export templates, the editor's debug keystore)
GODOT_DATA_macos   = $(HOME)/Library/Application Support/Godot
GODOT_DATA_linux   = $(HOME)/.local/share/godot
GODOT_DATA_windows = $(APPDATA)/Godot
GODOT_DATA      = $(GODOT_DATA_$(HOST_PLATFORM))
DEBUG_KEYSTORE ?= $(GODOT_DATA)/keystores/debug.keystore
ANDROID_SIGN   = GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$${GODOT_ANDROID_KEYSTORE_RELEASE_PATH:-$(DEBUG_KEYSTORE)}" \
                 GODOT_ANDROID_KEYSTORE_RELEASE_USER="$${GODOT_ANDROID_KEYSTORE_RELEASE_USER:-androiddebugkey}" \
                 GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$${GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD:-android}"
IOS_SDK       ?= iphoneos
TESTS  := $(sort $(wildcard tools/test_*.py))

.PHONY: test test-godot extract assets audio convert verify import console-assets release-engine run-release bench bench-release pack run-pack \
        pack-macos pack-linux pack-windows pack-unknown android android-install android-bench android-bench-run ios

test: test-godot
	@set -e; for t in $(TESTS); do echo "== $$t"; $(PY) -W error $$t; done

# tools/godot_tests.py: every test its own headless Godot process with an empty user:// of its own, TEST_JOBS at a time; a test
# fails on its exit code, on SCRIPT ERROR / SHADER ERROR and lines starting ERROR: or USER ERROR: (a GDScript parse error does
# not change Godot's exit code), on objects or resources it leaves at its exit (remake/README.md "Scripts that stay alive at exit"),
# and when it runs past its time limit (a test that never quits would stall the run)
# the scripts' class_name cache, without which no test parses: a fresh clone has none until Godot imports the project
CLASS_CACHE := remake/.godot/global_script_class_cache.cfg
$(CLASS_CACHE):
	"$(GODOT)" --headless --path remake --import

test-godot: $(CLASS_CACHE)
	@$(PY) tools/godot_tests.py --godot "$(GODOT)" $(if $(TEST_JOBS),--jobs $(TEST_JOBS)) $(if $(TEST_TIMEOUT),--timeout $(TEST_TIMEOUT))

extract:
	@test -n "$(ISO)" || (echo "usage: make extract ISO=<NM00031.iso>"; exit 2)
	$(PY) tools/convert.py iso "$(ISO)" $(WORK)

assets:
	$(PY) tools/convert.py all $(WORK)/ex $(OUT)

# the streamed audio is read at run time (SoundSE / BgmPlayer, FileAccess), not imported: a `.gdignore` keeps the editor's scan out
audio:
	$(PY) tools/convert.py all $(WORK)/ex $(AUDIO) --only sounds --audio $(WORK)/iso
	touch $(AUDIO)/audio/.gdignore

# the whole conversion after `make extract`: the assets, then the streamed audio
convert: assets audio

verify:
	$(PY) tools/convert.py verify $(OUT) $(GOLDEN)

# the converted files into the Godot project, then its import: the common motions, hands and effect sets, every stage, each
# roster entry's costumes, colours, weapons and large motion pack and the select's files (tools/viewer_assets.py), the SE / voice
# banks, the AI command files, the MODE DATA table, the fighter-info records and the smoke's strings (read raw at run time), and the streamed audio
# of `make audio` linked
import:
	mkdir -p remake/assets
	@# the common files (the motions every fighter plays, the hands, the effect sets), which the list below leaves out
	cp $(OUT)/motions/motions_0000.glb $(OUT)/motions/motions_0003.glb $(OUT)/motions/hands_0002.glb $(OUT)/effects/fx_0000.glb \
	   $(OUT)/effects/fx_0006.glb remake/assets/
	rm -rf remake/assets/sounds && cp -R $(OUT)/sounds remake/assets/sounds   # the SE / voice banks (tools/se_export.py)
	@# the computer players' command files, read raw at run time (AiBrain.load; no `.gdignore`: the exports' include filter
	@# skips folders the editor does not scan, and the editor imports nothing of a .bin)
	rm -rf remake/assets/ai && mkdir -p remake/assets/ai
	$(PY) tools/viewer_assets.py --ai "$(A1)" remake/assets/ai
	@# the MODE DATA table (EnbuDemo: the demonstration's records), read raw at run time
	rm -rf remake/assets/data && mkdir -p remake/assets/data
	$(PY) tools/viewer_assets.py --mode-data "$(A2)" remake/assets/data
	@# the fighter-info records (FighterInfo: each fighter's +0x234c), from the executable
	$(PY) tools/viewer_assets.py --fighter-info "$(EXE)" remake/assets/data
	@# the character select smoke's emitter strings (SelectSmoke), from the executable
	$(PY) tools/viewer_assets.py --smoke-tables "$(EXE)" remake/assets/data
	@if [ -d $(AUDIO)/audio ]; then touch $(AUDIO)/audio/.gdignore; ln -sfn "$$(cd $(AUDIO) && pwd)/audio" remake/assets/audio; \
	   else echo "no $(AUDIO)/audio: the music and the voice lines stay silent (make audio)"; fi
	@for f in remake/assets/*.glb; do n=$$(basename $$f); for d in stages fighters motions weapons effects tracks select; do \
	   if [ -f $(OUT)/$$d/$$n ]; then cp $(OUT)/$$d/$$n $$f; fi; done; done   # refresh the files copied before
	@# the console disc's Lizardman without a tail (`make console-assets`), when his files were made
	@if ls $(CONSOLE_OUT)/*.glb >/dev/null 2>&1; then cp $(CONSOLE_OUT)/*.glb remake/assets/; fi
	@# the rest of the list, new files only (cp -n keeps the ones just refreshed)
	@for p in $$($(PY) tools/viewer_assets.py $(OUT)); do cp -n $(OUT)/$$p remake/assets/; done; true
	@# clips keep their stored frames (FighterPose.BAKE_FPS / KEEP_IMMUTABLE, the animation optimizer off: it dropped keys under its
	@# error, clip 77's 15 um steps of the select's root; new files take project.godot's importer_defaults)
	@for f in remake/assets/*.glb.import; do [ -f "$$f" ] && sed -i.bak -e 's/^animation\/fps=.*/animation\/fps=59.94/' \
	   -e 's/^animation\/remove_immutable_tracks=.*/animation\/remove_immutable_tracks=false/' \
	   -e 's/^_subresources={}$$/_subresources={"nodes": {"PATH:AnimationPlayer": {"optimizer\/enabled": false}}}/' "$$f" && rm -f "$$f.bak"; done; true
	@# the textures stay lossless: project.godot's importer_defaults "texture" for new files, the pins for the ones imported
	@# before them or re-imported VRAM-compressed by the editor's Detect 3D (tools/import_pins.py)
	$(PY) tools/import_pins.py remake/assets
	$(GODOT) --headless --path remake --import

# the files Lizardman's demonstration and the a3 scene 0xa0 take from the console game's disc: his two costumes without a tail, each in
# its own colours and in an edit colour, and his weapons with the severed one (tools/console_assets.py; without them he keeps his tail); then `make import`
console-assets:
	@test -n "$(CONSOLE)" || (echo "usage: make console-assets CONSOLE=<image of the console disc>"; exit 2)
	$(PY) tools/console_assets.py "$(CONSOLE)" $(CONSOLE_OUT)

# The export template takes no --path and no scene argument and looks for the project beside its own file: $(RELEASE) holds
# the binary and a link to each entry of remake/ (the generated .godot too: run `make import` first), on Windows junctions
# and copies (tools/release_engine.py).  Another main scene goes through the override.cfg there (empty without SCENE), never
# in remake/.
release-engine:
	$(PY) tools/release_engine.py --platform $(HOST_PLATFORM) --arch $(HOST_ARCH) --templates "$(TEMPLATES)" remake "$(RELEASE)"

run-release: release-engine
	@{ [ -z "$(SCENE)" ] || printf '[application]\n\nrun/main_scene="%s"\n' "$(SCENE)"; } > $(RELEASE)/override.cfg
	cd $(RELEASE) && ./$(RELEASE_BIN) $(THREAD_ARGS) -- $(ARGS)

# The export writes the whole package again each time; the streamed audio's QOA copies are cached (work/mobile/audio_cache).
# The old package is removed first: a failed export leaves no file, which the check reports.
# $(call export_desktop,preset,package)
define export_desktop
	@mkdir -p "$(dir $(2))"
	@rm -rf "$(2)" "$(basename $(2)).pck"
	$(GODOT) --headless --path remake --export-release "$(1)" "$(abspath $(2))"
	@test -e "$(2)" || { echo "the export of $(1) failed: no $(2)"; exit 1; }
endef

# an unknown PLATFORM stops before the first export
pack: $(if $(PACK_UNKNOWN),pack-unknown,$(addprefix pack-,$(PLATFORM)))

pack-unknown:
	@echo "make pack: no desktop platform $(PACK_UNKNOWN) (macos, linux, windows); Android: make android, iOS: make ios"; exit 2

pack-macos:
	$(call export_desktop,macOS,$(MACOS_PACKAGE))

pack-linux:
	$(call export_desktop,Linux,$(LINUX_PACKAGE))

pack-windows:
	$(call export_desktop,Windows Desktop,$(WINDOWS_PACKAGE))

run-pack:
	@test -e $(RUN_PACK_$(HOST_PLATFORM)) || { echo "no package of this machine: make pack first"; exit 1; }
	$(RUN_PACK_$(HOST_PLATFORM)) $(THREAD_ARGS) -- $(ARGS)

# The APK holds every file (the pck's content) one by one; its .idsig (APK signature v4) would make `adb install` stream the
# install, which a phone without incremental installs refuses: removed.
android:
	@mkdir -p $(MOBILE)/android
	$(ANDROID_SIGN) $(GODOT) --headless --path remake --export-release "Android" "$(abspath $(APK))"
	@rm -f $(APK).idsig
	@ls -l $(APK)

android-install:
	$(ADB) install -r $(APK)

android-bench:
	@mkdir -p $(MOBILE)/android
	$(ANDROID_SIGN) $(GODOT) --headless --path remake --export-release "$(BENCH_PRESET)" "$(abspath $(BENCH_APK))"
	@rm -f $(BENCH_APK).idsig

# The report (FrameBench.report) goes to the log under the tag godot and the build quits once it is printed; a run that does
# not end in BENCH_WAIT seconds (a crash loop, the render check's screen) is stopped; while adb loses a wireless phone the run
# waits.  Each run wakes the screen and waits for the user's unlock (Android stops an app behind the lock screen; the game
# keeps the screen on once it runs).  Each run's whole log, a
# screen shot of every display (a foldable has two; the one off is black) and the app's memory (dumpsys meminfo) from its
# fight (60 s in) and its heat every 30 s (tools/phone_heat.py: thermal status, SoC and skin temperatures, the cores' clocks)
# stay in $(MOBILE)/android; the report, the memory's totals, the heat and the log's errors are printed.
android-bench-run:
	@# a wireless phone comes back a few seconds after adb's server starts
	@for i in 1 2 3 4 5 6 7 8 9 10; do [ "$$($(ADB) get-state 2> /dev/null)" = device ] && exit 0; sleep 1; done; \
	  echo "adb sees no phone"; exit 1
	$(if $(BENCH_INSTALL),$(ADB) install -r $(BENCH_APK))
	@# the screen may have timed out during the install: woken, then the run waits for the user's unlock (BENCH_UNLOCK s)
	@for i in $$(seq $(BENCH_RUNS)); do echo "== run $$i"; $(ADB) shell am force-stop $(BENCH_PKG); $(ADB) logcat -c; k=0; \
	  while $(ADB) shell input keyevent KEYCODE_WAKEUP; $(ADB) shell dumpsys window | grep -q 'isKeyguardShowing=true'; do \
	    k=$$((k + 5)); [ $$k -eq 5 ] && echo "the phone is locked: unlock it, the run waits"; \
	    [ $$k -ge $(BENCH_UNLOCK) ] && { echo "the phone stayed locked"; exit 1; }; sleep 5; done; \
	  $(ADB) shell am start -n $(BENCH_PKG)/com.godot.game.GodotAppLauncher > /dev/null; t=0; \
	  : > $(BENCH_OUT)_$${i}_heat.txt; \
	  while [ $$t -lt $(BENCH_WAIT) ]; do sleep 5; t=$$((t + 5)); \
	    [ $$((t % 30)) -eq 0 ] && $(PY) tools/phone_heat.py $(ADB) "$$t s" $(BENCH_PKG) >> $(BENCH_OUT)_$${i}_heat.txt 2>&1; \
	    if [ $$t -eq 60 ]; then for d in $$($(ADB) shell dumpsys SurfaceFlinger --display-id | sed -n 's/^Display \([0-9]*\).*/\1/p'); do \
	      $(ADB) exec-out screencap -p -d $$d > $(BENCH_OUT)_$${i}_$$d.png; done; \
	      $(ADB) shell dumpsys meminfo $(BENCH_PKG) > $(BENCH_OUT)_$${i}_mem.txt; \
	      grep -E 'TOTAL PSS|Graphics:|GL mtrack|Native Heap:' $(BENCH_OUT)_$${i}_mem.txt | head -4; fi; \
	    st=$$($(ADB) shell "pidof $(BENCH_PKG) > /dev/null && echo up || echo down" 2> /dev/null | tr -d '\r'); \
	    [ "$$st" = down ] && break; done; \
	  if [ $$t -ge $(BENCH_WAIT) ]; then echo "no end in $(BENCH_WAIT) s: stopped"; $(ADB) shell am force-stop $(BENCH_PKG); fi; \
	  $(ADB) logcat -d -s 'godot:*' 'Godot:*' > $(BENCH_OUT)_$$i.log; \
	  sed -n 's/^.*godot *: //p' $(BENCH_OUT)_$$i.log | sed -n '/frame bench:/,/drawn frames a second/p'; \
	  cat $(BENCH_OUT)_$${i}_heat.txt; \
	  grep -E 'ERROR|RenderCheck|SCRIPT ERROR' $(BENCH_OUT)_$$i.log | head -20; done

# Godot exports the Xcode project (export_project_only); xcodebuild builds it unsigned.  The official 4.7.2 template's
# simulator library holds x86_64 alone (its Info.plist claims arm64 too), and the arm64-only simulator runtimes refuse x86_64 apps.
ios:
	@mkdir -p $(MOBILE)/ios
	$(GODOT) --headless --path remake --export-release "iOS" "$(abspath $(MOBILE))/ios/sc3.ipa"
	cd $(MOBILE)/ios && xcodebuild -project sc3.xcodeproj -scheme sc3 -configuration Release -sdk $(IOS_SDK) \
	  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build

# A bout's frame times (FrameBench): the fight phase's frames of the viewer's bout, the report on the output.
bench:
	SC3_BENCH=$(BENCH_FRAMES) $(GODOT) --path remake $(THREAD_ARGS) $(FIXED_ARGS) $(VIEWER_SCENE) -- $(BENCH_SCENE)

bench-release: release-engine
	@printf '[application]\n\nrun/main_scene="%s"\n' "$(VIEWER_SCENE)" > $(RELEASE)/override.cfg
	cd $(RELEASE) && SC3_BENCH=$(BENCH_FRAMES) ./$(RELEASE_BIN) $(THREAD_ARGS) $(FIXED_ARGS) -- $(BENCH_SCENE)
