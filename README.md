# Soul Calibur III: Arcade Edition — unofficial remake

An unofficial, fan-made remake of the 2006 arcade fighting game **Soul Calibur III: Arcade Edition**, rebuilt in the
[Godot](https://godotengine.org/) engine. The game's logic is ported piece by piece from the original program and checked
against the arcade game running in an emulator, so that the fighters, their moves, the computer opponents, the cameras and
the effects behave the way they did on the cabinet.

> **This repository does not include the game.** To play, you need your own copy of the arcade game's DVD. The build
> scripts convert the files on that disc, on your own computer, into a form the remake can load.

## What you can play

* The whole arcade experience: attract demo, title screen, mode select, rankings with name entry.
* **Standard**: the arcade ladder against the computer, with its ending and staff roll.
* **Versus**: two players on one computer (keyboard or two gamepads).
* **Legend** (the arcade's mode where your fighter levels up) and **Training**.
* Computer opponents run on the game's own AI, and the stages, music, announcer and voices are the original ones (taken
  from your disc).
* The arcade's operator options (difficulty, round time, rounds per match, life bar and more) in a menu of their own.
* **Cut attract scenes and solo demos**: two exhibitions and a solo demo of each of 25 fighters, which the arcade program
  never shows ([how to watch them](#cut-attract-scenes-and-solo-demos)).

## What you need

**The game.** A disc image of the *Soul Calibur III Arcade Edition* DVD for Namco System 246 (game code NM00031). The
remake was built and tested with the MAME image `sc31001-na-dvd0-b.chd` (SHA-1 `b46ee35083f8fcc091ce562951c55fbdbb929e4b`;
the disc image inside it, `92dc2eb22b7a4ca76bed44a3521a4d5910d1ed8b`). Other dumps or versions of the disc are untested.
The dongle, the BIOS and an emulator are not needed.

**A computer.**

* macOS on Apple silicon is the tested platform. Linux should work but is untested. On Windows, use WSL (untested): the
  build scripts need a Unix-like shell.
* A graphics card with Vulkan or Metal support.
* A fast processor. The game logic runs in Godot's script language; an Apple M4 Max keeps the game at full speed, and on a
  slower machine the game can run below its normal speed.
* About **11 GB** of free disk space for the converted files, plus 4 GB for the disc image while you extract it.

**Software** (the versions in parentheses are the ones tested):

* [Godot 4.7](https://godotengine.org/download/) (4.7.2), the standard build, not the .NET one.
* Python 3 (3.15) with the packages numpy (2.5) and Pillow (13.0).
* `7z`, the 7-Zip command line tool. macOS: `brew install p7zip`; Debian / Ubuntu: `sudo apt install p7zip-full`.
* `chdman`, if your disc image is a `.chd` file. macOS: `brew install rom-tools`; Debian / Ubuntu: `sudo apt install mame-tools`.
* `make` and `git`. On macOS they come with the Xcode Command Line Tools (`xcode-select --install`).

## Building

Download this repository (on GitHub: **Code → Download ZIP**, or `git clone` it), open a terminal in its folder and
go through the steps below once. The converted files go into `work/` and `remake/assets/`.

**1. Set up Python.** A virtual environment keeps numpy and Pillow apart from the rest of your system:

```bash
python3 -m venv .venv
```

```bash
source .venv/bin/activate
```

```bash
pip install numpy pillow
```

Run `source .venv/bin/activate` again in every new terminal before the `make` commands below.

**2. Get the disc image as an ISO file.** If you have a `.chd` file, convert it (if you already have an `.iso`, skip this;
if `chdman info -i <file>` calls your `.chd` a DVD image, use `extractdvd` instead of `extracthd`):

```bash
chdman extracthd -i sc31001-na-dvd0-b.chd -o NM00031.iso
```

**3. Extract the game's archives** from the ISO (about 3 GB in `work/dvd`). After this step the ISO is no longer needed.

```bash
make extract ISO=NM00031.iso
```

**4. Convert the game's files**: the stages, fighters, weapons, motions, effects and sounds (1.8 GB), then the music and
voices (2.8 GB). This takes a while.

```bash
make convert
```

If you don't want the music and voices, run `make assets` instead: it converts everything else, and the game is then
silent apart from its sound effects.

**5. Put everything into the Godot project** and let Godot import it. The first import takes a few minutes.

```bash
make import
```

On macOS the Makefile expects Godot at `/Applications/Godot.app/Contents/MacOS/Godot`, the usual location; on Linux it runs
`godot` from your `PATH`. If yours is somewhere else, add its path to every `make` command that runs Godot, for example
`make import GODOT=$HOME/bin/Godot_v4.7.2-stable_linux.x86_64`.

## Playing

Start the game:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path remake
```

(or your own Godot path, as above). You can also open `remake/project.godot` in the Godot editor and press **F5**.

The game starts in **free play**: press **Start** to join. A second player joins with their own Start, also in the
middle of a match as a challenger. With `-- --coins` after the command, free play is off and the coin keys add credits.

For better speed, `make run-release` runs the game on Godot's release engine instead of the editor's. It needs Godot's
export templates, which the editor installs from **Editor → Manage Export Templates**. It is tested on macOS; the Linux
engine only without a screen, in a container. Under WSL it runs the Linux engine; for Windows' own engine, tried only
under Wine, see [remake/README.md](remake/README.md#speed).

### Controls

The buttons follow the PlayStation layout of the series. The keys are positions on a US (QWERTY) keyboard.

| Button | Player 1 | Player 2 | Gamepad (PlayStation / Xbox) |
| --- | --- | --- | --- |
| Move | arrow keys | I J K L | D-pad or left stick |
| A (horizontal attack) | Z | Y | Square / X |
| B (vertical attack) | X | U | Triangle / Y |
| K (kick) | C | O | Circle / B |
| G (guard) | V | P | Cross / A |
| Start | 1 | 2 | Options / Menu |
| Insert coin (only with `--coins`) | 5 | 6 | — |

The first gamepad is player 1, the second player 2.

* **Esc** opens the pause menu: continue, game options, back to the title, or quit.
* **F2** opens the game options: the arcade's operator settings (difficulty, round time, rounds and so on). They are saved
  between sessions.
* In menus, confirm with A, B or K.
* On the character select, G changes the costume and colour, and R (player 1) or `/` (player 2) changes the weapon.

### Useful options

Options go after `--` at the end of the start command, for example
`/Applications/Godot.app/Contents/MacOS/Godot --path remake -- --title`:

| Option | What it does |
| --- | --- |
| `--title` | Start at the title screen and skip the logos. |
| `--coins` | Turn free play off: insert coins with 5 / 6. |
| `--set=round_time=60` | Change a game option and save it (the item names are those of `remake/engine/operator_settings.gd`). |
| `--console-attract`, `--console-attract=all`, `--console-attract=off` | Put the cut scenes into the attract loop, or take them out ([details](#cut-attract-scenes-and-solo-demos)). |
| `--demo-reel` | Play the cut scenes back to back instead of the normal attract. |

### Cut attract scenes and solo demos

The disc holds scenes that the arcade program never plays; the console version shows a few in its attract. The remake
restores them:

* **Exhibitions**: Kilik vs Xianghua (対戦演武) and Lizardman's kata (リザードマン演武).
* **Solo demos** (演武): one fighter performs their kata alone. The disc has them for 25 fighters; the console shows three
  (Zasalamel, Tira, Setsuka), the remake all 25.

**In the attract loop.** `make run-release` and the [packages](#building-packages) play them between the attract bouts,
each followed by the NAMCO logo. The editor's binary leaves them out; add an option after `--`:

| Option | What it does |
| --- | --- |
| `--console-attract` | The console's set: the exhibition, then Zasalamel, Tira and Setsuka. |
| `--console-attract=all` | The exhibition and all 25 solo demos (the release build's default). |
| `--console-attract=off` | None of them. |
| `--demo-reel` | Only these scenes, back to back (about 16 minutes a lap) and without on-screen text. **Left** / **Right** skip to the previous / next one. |

## Building packages

The Makefile can also build the game as a ready-to-run package. Go through steps 1–5 of [Building](#building) first: every
package is made from the imported project and holds the converted game data, with the music and voices if you converted
them.

| Platform | Command | Result | Tested |
| --- | --- | --- | --- |
| macOS (Apple silicon and Intel) | `make pack PLATFORM=macos` | `work/pack/macos/sc3.app` | On Apple silicon |
| Linux (x86_64) | `make pack PLATFORM=linux` | `work/pack/linux/`: `sc3.x86_64` and `sc3.pck` | Starts in a container; never on screen |
| Windows (x86_64) | `make pack PLATFORM=windows` | `work/pack/windows/`: `sc3.exe` and `sc3.pck` | Under Wine on a Mac only |
| Android (arm64) | `make android` | `work/mobile/android/sc3.apk` | On a Galaxy Z Fold7 |
| iOS | `make ios` | An Xcode project in `work/mobile/ios` | Build and link only |

First install Godot's export templates, of the same version as Godot itself: in the editor, **Editor → Manage Export
Templates**. A desktop package and the APK are about 2 GB each, the iOS folder about 4.5 GB, so leave room for them.

### macOS, Linux and Windows

Without `PLATFORM=`, `make pack` builds for the system you are on:

```bash
make pack
```

```bash
make run-pack
```

`run-pack` starts your system's package. The [game's options](#useful-options) go into `ARGS`, for example
`make run-pack ARGS="--title"`.

You can also build for the other systems, one or several at once:

```bash
make pack PLATFORM="macos linux windows"
```

The music and voices go into a package compressed; the first export converts them, which takes longer. On Linux and Windows
keep `sc3.pck` beside the program. The macOS app is signed ad hoc and not notarized, so another Mac may ask you to allow it
first; built on Linux or Windows it comes as `sc3.zip`.

Under WSL, `make pack` builds the Linux package. For Windows itself, build with `PLATFORM=windows` and start
`work/pack/windows/sc3.exe` from Windows.

### Android

You also need a JDK (17 or newer) and the Android SDK, with both paths set in Godot's editor settings, as
[Godot's Android export guide](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html)
describes. To install from the computer, you need `adb` and a phone with USB debugging turned on.

```bash
make android
```

```bash
make android-install
```

The APK is signed with the Godot editor's debug key. To use your own, set `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`,
`GODOT_ANDROID_KEYSTORE_RELEASE_USER` and `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`. The phone needs Vulkan. The game
shows its own [touch controls](remake/README.md#touch-controls) for player 1. On the tested phone it runs below its normal
speed.

### iOS

You need a Mac with Xcode.

```bash
make ios
```

This exports the Xcode project and builds it unsigned, which checks the build but gives nothing you can install. To play on
a device, open `work/mobile/ios/sc3.xcodeproj` in Xcode, choose your team and a bundle identifier of your own under
**Signing & Capabilities**, select the device and press **Run**. `make ios` exports the project again, so check these
settings after a rebuild. The iOS simulator does not work with Godot's official export templates on Apple silicon.

### Output folders and details

Add `PACK_DIR=` or `MOBILE=` to change the output folders (`work/pack`, `work/mobile`), `ADB=` to point at another `adb`,
`DEBUG_KEYSTORE=` if the Godot editor's debug keystore is not in its usual place, and `GODOT=` as in
[Building](#building). The packages contain the game's data: keep them for yourself (see [Legal](#legal)). How the exports
are put together, and the phone benchmark targets, are described in
[remake/README.md](remake/README.md#exports-the-pack-android-ios).

## Updating

After you pull a newer version of the repository, run the conversion again, so that the game files match the new code:

```bash
make convert
```

```bash
make import
```

If you built [packages](#building-packages), build them again.

## Troubleshooting

* **No music or voices.** The audio was not converted: run `make audio`, then `make import`.
* **The game runs slowly.** Try `make run-release` or a [package](#building-packages), and close other heavy
  programs. The game logic is limited by the speed of one processor core.
* **A screen says the renderer is not supported.** The remake needs Godot's Forward+ renderer, that is a graphics card with
  Vulkan or Metal; update your graphics drivers.
* **`No module named 'numpy'`** (or `'PIL'`). The virtual environment is not active: run `source .venv/bin/activate`.
* **`7z: command not found`** or **`chdman: command not found`**. Install the tool (see [What you need](#what-you-need)).

## For developers

* [docs/](docs/README.md): the reverse-engineering notes on the game, its formats and its code.
* [remake/README.md](remake/README.md): the Godot project, the viewer and its options, how the parts fit together.
* [tools/README.md](tools/README.md): the converters and the capture tools.
* `make test` runs the test suites.

## Legal

* This is an independent, non-commercial fan project. It is **not affiliated with, endorsed by or sponsored by Bandai
  Namco Entertainment Inc.** or any of its companies.
* *Soul Calibur*, *SOULCALIBUR* and *Namco* are trademarks or registered trademarks of Bandai Namco Entertainment Inc.
  Other names belong to their owners. They are used here only to say which game this project works with.
* The repository holds the project's own source code and documentation. It does not contain the game's executable,
  models, textures, motions, music or voices, and it does not tell you where to get them. The fighter and stage names
  the game shows are read from your own copy when you build it. You need to provide the
  game data yourself, from a copy of the game you own. Whether making and using that copy is allowed where you live is
  up to you to check.
* Everything the build creates (`work/`, `remake/assets/`, exported packs, APKs and Xcode projects) contains data that is
  the copyright of Bandai Namco. **Do not share, upload or distribute these files.**
* The project's own code and documentation are released under the [MIT License](LICENSE). That license covers only the
  work of this project's contributors. It gives no rights to the original game, its data or its trademarks.
* The software is provided "as is", without warranty of any kind. You use it at your own risk; the authors are not liable
  for any damage or loss, including to your data, hardware or legal standing.
* Nothing in this file is legal advice.
* If you represent a rights holder and have a concern about this project, please open an issue.
