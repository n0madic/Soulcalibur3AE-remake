"""One line of an Android phone's heat for `make android-bench-run`: the thermal status, the SoC's (AP) and the skin's
temperatures from the HAL, every core's clock, the ceiling the system sets on it (scaling_max_freq: a game service or the
power policy lowers it while a game runs) and its own top, and with a package the core its busiest thread runs on, so a
bench run shows whether its frame times rose with the heat or the ceiling rather than with the game.

    python3 -I tools/phone_heat.py [adb] [label] [package]
"""
from __future__ import annotations

import logging
import re
import subprocess
import sys

TEMPS = ("AP", "SKIN")
CORES_CMD = ("for c in /sys/devices/system/cpu/cpu[0-9]*; do echo $(basename $c) $(cat $c/cpufreq/scaling_cur_freq) "
             "$(cat $c/cpufreq/scaling_max_freq) $(cat $c/cpufreq/cpuinfo_max_freq); done")
_STATUS = re.compile(r"^Thermal Status: (\d+)", re.M)
_TEMP = re.compile(r"mValue=([-\d.]+), mType=\d+, mName=(\w+)")
_CORE = re.compile(r"^cpu(\d+) (\d+) (\d+) (\d+)$", re.M)

log = logging.getLogger("phone_heat")


def thermal(text: str) -> dict:
    """The status and the HAL's current temperatures (the block after "Current temperatures from HAL"; the cache before it
    can be stale) of `dumpsys thermalservice`."""
    m = _STATUS.search(text)
    out: dict = {"status": int(m.group(1)) if m else -1}
    block = text.split("Current temperatures from HAL:", 1)
    if len(block) == 2:
        for line in block[1].splitlines()[1:]:
            t = _TEMP.search(line)
            if not t:
                break
            if t.group(2) in TEMPS and t.group(2) not in out:
                out[t.group(2)] = float(t.group(1))
    return out


def cores(text: str) -> list[tuple[int, int, int, int]]:
    """(core, kHz now, kHz ceiling, kHz top) of each line of CORES_CMD."""
    return [(int(a), int(b), int(c), int(d)) for a, b, c, d in _CORE.findall(text)]


def busiest(text: str) -> tuple[int, int] | None:
    """(thread id, core) of the thread with the most CPU in `ps -T -o TID,PSR,%CPU` (a header line first)."""
    best = None
    for row in text.splitlines()[1:]:
        f = row.split()
        if len(f) >= 3 and f[0].isdigit() and f[1].isdigit():
            cpu = float(f[2])
            if best is None or cpu > best[0]:
                best = (cpu, int(f[0]), int(f[1]))
    return None if best is None else (best[1], best[2])


def line(heat: dict, clocks: list[tuple[int, int, int, int]], main: tuple[int, int] | None = None) -> str:
    temps = " ".join(f"{k} {heat[k]:.1f}" for k in TEMPS if k in heat)
    mhz = " ".join(f"cpu{c} {now // 1000}/{cap // 1000}/{top // 1000}" for c, now, cap, top in clocks)
    where = f"  busiest thread {main[0]} on cpu{main[1]}" if main else ""
    return f"status {heat.get('status', -1)} {temps}  MHz now/ceiling/top {mhz}{where}".strip()


def _shell(adb: str, cmd: str) -> str:
    return subprocess.run([adb, "shell", cmd], capture_output=True, text=True, timeout=20, check=True).stdout


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    adb = argv[1] if len(argv) > 1 else "adb"
    label = argv[2] if len(argv) > 2 else ""
    package = argv[3] if len(argv) > 3 else ""
    try:
        heat = thermal(_shell(adb, "dumpsys thermalservice"))
        clocks = cores(_shell(adb, CORES_CMD))
        main_thread = None
        if package:
            pid = _shell(adb, f"pidof {package} || true").strip()   # not running: no thread, the rest still read
            if pid.isdigit():
                main_thread = busiest(_shell(adb, f"ps -T -p {pid} -o TID,PSR,%CPU"))
    except (subprocess.SubprocessError, OSError) as e:
        log.warning("%sno heat read: %s", f"{label} " if label else "", e)
        return 1
    log.info("%s%s", f"{label} " if label else "", line(heat, clocks, main_thread))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
