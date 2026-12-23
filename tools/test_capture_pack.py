#!/usr/bin/env python3
"""Tests for capture_pack.py: a motion capture packed and read back whole, by bouts and from a cut file.

    python3 -I tools/test_capture_pack.py
"""
from __future__ import annotations

import io
import json
import logging
import os
import random
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import capture_pack as C  # noqa: E402
import motion_capture as M  # noqa: E402


def capture(bouts: int = 3, frames: int = 4) -> dict:
    """A small capture: strings that change little from frame to frame, one of them of another length, a frame without `j`."""
    rng = random.Random(1)
    out = []
    for s in range(bouts):
        state = {k: bytearray(rng.randbytes(300)) for k in C.BLOBS}
        for n in range(frames):
            fr: dict = dict(counter=n + 1, set=s, act=["0100", ""], body=None)
            for k, b in state.items():
                b[rng.randrange(300)] ^= 0x55
                if k == "j" and n == 2:
                    continue
                fr[k] = M.pack(bytes(b[:200] if k == "j" and n == 3 else b))
            out.append(fr)
    return dict(build="B03", fighter_ranges=[[0, 300]], tables=[[{}, {}]] * bouts, frames=out)


class Pack(unittest.TestCase):
    def test_reads_back_equal(self) -> None:
        cap = capture()
        self.assertEqual(C.read(io.BytesIO(C.dumps(cap))), cap)

    def test_some_bouts_keep_their_numbers_and_tables(self) -> None:
        cap = capture()
        got = C.read(io.BytesIO(C.dumps(cap)), {2})
        self.assertEqual(got["frames"], [f for f in cap["frames"] if f["set"] == 2])
        self.assertEqual(got["tables"], cap["tables"])

    def test_a_bad_or_cut_file_is_refused(self) -> None:
        packed = C.dumps(capture())
        for data in (b"{}", packed[:-1], packed[:len(C.MAGIC) + 2], packed[:len(C.MAGIC)]):
            with self.assertRaises(C.CaptureError):
                C.read(io.BytesIO(data))

    def test_replace_deletes_the_json_only_once_the_packed_bytes_read_back(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "motion_x.json"
            path.write_text(json.dumps(capture()))
            argv = ["capture_pack.py", "pack", str(path), "--replace"]
            with mock.patch.object(sys, "argv", argv), mock.patch.object(C, "read", return_value={}), self.assertLogs(C.log, logging.ERROR):
                self.assertEqual(C.main(), 1)
            self.assertTrue(path.exists())
            with mock.patch.object(sys, "argv", argv), self.assertLogs(C.log):
                self.assertEqual(C.main(), 0)
            self.assertFalse(path.exists())
            self.assertEqual(M.load(str(path.with_suffix(C.SUFFIX))), capture())


class CaptureFiles(unittest.TestCase):
    """motion_capture.py writes and reads both forms by the file's name."""

    def test_the_name_picks_the_form(self) -> None:
        cap = capture(1)
        with tempfile.TemporaryDirectory() as tmp:
            for name in ("a.json", "a.sc3cap"):
                path = os.path.join(tmp, name)
                M.save(cap, path)
                self.assertEqual(M.load(path), cap)
                with open(path, "rb") as f:
                    self.assertEqual(f.read(len(C.MAGIC)) == C.MAGIC, name.endswith(C.SUFFIX))


if __name__ == "__main__":
    unittest.main()
