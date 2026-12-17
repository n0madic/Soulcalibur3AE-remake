"""tools/phone_heat.py on text shaped as a phone gives it (no phone needed)."""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import phone_heat  # noqa: E402

DUMPSYS = """IsStatusOverride: false
Thermal Status: 2
Cached temperatures:
\tTemperature{mValue=45.8, mType=0, mName=AP, mStatus=0}
\tTemperature{mValue=37.9, mType=3, mName=SKIN, mStatus=0}
HAL Ready: true
Current temperatures from HAL:
\tTemperature{mValue=51.3, mType=0, mName=AP, mStatus=2}
\tTemperature{mValue=27.1, mType=2, mName=BAT, mStatus=0}
\tTemperature{mValue=40.7, mType=3, mName=SKIN, mStatus=1}
Current cooling devices from HAL:
\tTemperature{mValue=99.0, mType=0, mName=AP, mStatus=0}
"""

CORES = "cpu0 1555200 3532800 3532800\ncpu6 1958400 1958400 4473600\ncpu7 1017600 1958400 4473600\n"

PS = """  TID PSR %CPU
 7227   2  0.4
 7267   6 29.1
 8858   1  1.1
"""


class PhoneHeat(unittest.TestCase):
    def test_thermal(self) -> None:
        self.assertEqual(phone_heat.thermal(DUMPSYS), {"status": 2, "AP": 51.3, "SKIN": 40.7})

    def test_thermal_missing(self) -> None:
        self.assertEqual(phone_heat.thermal("nothing"), {"status": -1})

    def test_cores(self) -> None:
        self.assertEqual(phone_heat.cores(CORES), [(0, 1555200, 3532800, 3532800), (6, 1958400, 1958400, 4473600),
                                                   (7, 1017600, 1958400, 4473600)])

    def test_busiest(self) -> None:
        self.assertEqual(phone_heat.busiest(PS), (7267, 6))
        self.assertIsNone(phone_heat.busiest("  TID PSR %CPU\n"))

    def test_line(self) -> None:
        self.assertEqual(phone_heat.line(phone_heat.thermal(DUMPSYS), phone_heat.cores(CORES), (7267, 6)),
                         "status 2 AP 51.3 SKIN 40.7  MHz now/ceiling/top cpu0 1555/3532/3532 cpu6 1958/1958/4473 "
                         "cpu7 1017/1958/4473  busiest thread 7267 on cpu6")
        self.assertEqual(phone_heat.line({"status": 0}, []), "status 0   MHz now/ceiling/top")


if __name__ == "__main__":
    unittest.main()
