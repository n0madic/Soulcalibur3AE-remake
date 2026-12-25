"""Packs a motion capture (tools/motion_capture.py json) without loss, to about a quarter of its size, and unpacks it whole or by bouts.

    python3 -I tools/capture_pack.py pack work/captures/motion_x.json [--replace] # -> motion_x.sc3cap beside it (checked by reading it back)
    python3 -I tools/capture_pack.py unpack work/captures/motion_x.sc3cap out/motion_x.json [--sets 1,4]

The frames' byte strings (the fighters, the globals, the chained weapons' objects: zlib + base64 in the json) hardly change from
frame to frame: each is stored as its XOR with the bout's string of the frame before, the streams of a bout under one LZMA block.
`--sets` writes the frames of some bouts alone (the numbers of the bouts stay, so do the tests' floors): a check of one bout then
parses tens of megabytes, not hundreds.  Not so test_ai_vm.gd, whose tables count the file's frames: give it the whole capture.  Captures are game data: they stay in work/, never in git.
"""
from __future__ import annotations

import argparse
import base64
import io
import json
import logging
import lzma
import struct
import sys
import zlib
from pathlib import Path
from typing import BinaryIO, Iterator

import numpy as np

log = logging.getLogger("capture_pack")

MAGIC = b"SC3CAP1\0"
SUFFIX = ".sc3cap"
BLOBS = ("p1", "p2", "g", "j", "view", "rng1", "rng2")   # the frames' packed byte strings (motion_capture.pack)
ZLIB_LEVEL = 6                      # motion_capture.pack's: the unpacked strings equal the captured ones
HEAD = struct.Struct("<I")


class CaptureError(ValueError):
    """The file is not a packed capture, or is cut short."""


def _runs(frames: list[dict]) -> Iterator[list[dict]]:
    """The frames in runs of one bout, in file order."""
    run: list[dict] = []
    for fr in frames:
        if run and fr.get("set") != run[-1].get("set"):
            yield run
            run = []
        run.append(fr)
    if run:
        yield run


def _pack_run(run: list[dict]) -> tuple[bytes, bytes]:
    """One bout: its frames without the byte strings (json), the strings' XOR streams key by key."""
    rows: list[dict] = []
    streams: dict[str, list[bytes]] = {k: [] for k in BLOBS}
    last: dict[str, np.ndarray] = {}
    for fr in run:
        row = dict(fr)
        for k in BLOBS:
            if not isinstance(fr.get(k), str):
                continue
            raw = np.frombuffer(zlib.decompress(base64.b64decode(fr[k])), np.uint8)
            prev = last.get(k)
            streams[k].append((raw ^ prev if prev is not None and len(prev) == len(raw) else raw).tobytes())
            last[k] = raw
            row[k] = len(raw)
        rows.append(row)
    return json.dumps(rows).encode(), b"".join(b"".join(streams[k]) for k in BLOBS)


def _unpack_run(rows: list[dict], data: bytes) -> list[dict]:
    at = 0
    for k in BLOBS:
        prev: np.ndarray | None = None
        for row in rows:
            n = row.get(k)
            if not isinstance(n, int):
                continue
            raw = np.frombuffer(data, np.uint8, n, at)
            at += n
            if prev is not None and len(prev) == n:
                raw = raw ^ prev
            prev = raw
            row[k] = base64.b64encode(zlib.compress(raw.tobytes(), ZLIB_LEVEL)).decode("ascii")
    return rows


def _put(out: BinaryIO, block: bytes) -> None:
    z = lzma.compress(block)
    out.write(HEAD.pack(len(z)))
    out.write(z)


def _take(src: BinaryIO) -> bytes | None:
    head = src.read(HEAD.size)
    if not head:
        return None
    if len(head) < HEAD.size:
        raise CaptureError("cut short")
    n = HEAD.unpack(head)[0]
    z = src.read(n)
    if len(z) < n:
        raise CaptureError("cut short")
    return lzma.decompress(z)


def dumps(capture: dict) -> bytes:
    """The capture packed."""
    out = io.BytesIO()
    out.write(MAGIC)
    _put(out, json.dumps({k: v for k, v in capture.items() if k != "frames"}).encode())
    for run in _runs(capture["frames"]):
        for block in _pack_run(run):
            _put(out, block)
    return out.getvalue()


def read(src: BinaryIO, sets: set[int] | None = None) -> dict:
    """The capture of a packed file; `sets`: the frames of those bouts alone."""
    if src.read(len(MAGIC)) != MAGIC:
        raise CaptureError("not a packed capture")
    head = _take(src)
    if head is None:
        raise CaptureError("cut short")
    capture = json.loads(head)
    frames: list[dict] = []
    while (text := _take(src)) is not None:
        data = _take(src)
        if data is None:
            raise CaptureError("cut short")
        rows = json.loads(text)
        if sets is None or rows[0].get("set") in sets:
            frames += _unpack_run(rows, data)
    capture["frames"] = frames
    return capture


def main() -> int:
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("pack")
    p.add_argument("json", type=Path)
    p.add_argument("--replace", action="store_true", help="delete the json, once the packed bytes are checked against it")
    p = sub.add_parser("unpack")
    p.add_argument("packed", type=Path)
    p.add_argument("json", type=Path)
    p.add_argument("--sets", type=lambda s: {int(x) for x in s.split(",")})
    args = ap.parse_args()
    if args.cmd == "pack":
        with open(args.json) as src:
            capture = json.load(src)
        to = args.json.with_suffix(SUFFIX)
        packed = dumps(capture)
        if read(io.BytesIO(packed)) != capture:
            log.error("%s: would read back different, nothing written", to)
            return 1
        log.info("%s: %d frames, %.1f -> %.1f MB", to, len(capture["frames"]), args.json.stat().st_size / 1e6, len(packed) / 1e6)
        if args.replace:                # a full disk: the checked bytes wait in memory while the json makes room
            args.json.unlink()
        to.write_bytes(packed)
        return 0
    with open(args.packed, "rb") as src:
        capture = read(src, args.sets)
    with open(args.json, "w") as out:
        json.dump(capture, out)
    log.info("%s: %d frames", args.json, len(capture["frames"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
