#!/usr/bin/env python3
"""Minimal PINE client for PCSX2 / PCSX2x6: status, title/id, EE RAM dump, save state.

Usage:
  python3 -I tools/pine_dump.py info
  python3 -I tools/pine_dump.py dump <start_hex> <end_hex> <out.bin> [--slot N]
  python3 -I tools/pine_dump.py savestate <slot>

PINE must be enabled in PCSX2.ini (EnablePINE = true). The socket is
$TMPDIR/pcsx2.sock (slot 28011 -> pcsx2.sock for the default slot).
Reads come from the PINE thread, not the EE thread: pause the emulator first
for a consistent dump.
"""
import os
import socket
import struct
import sys

READ8, READ16, READ32, READ64 = 0, 1, 2, 3
WRITE8, WRITE16, WRITE32, WRITE64 = 4, 5, 6, 7
SAVE_STATE, LOAD_STATE, TITLE, ID, UUID, GAME_VERSION, STATUS = 9, 10, 11, 12, 13, 14, 15
STATUS_NAMES = {0: "Running", 1: "Paused", 2: "Shutdown"}
MAX_REPLY = 450000
MAX_REQ = 650000


def sock_path(slot=None):
    base = os.path.join(os.environ.get("TMPDIR", "/tmp"), "pcsx2.sock")
    return base if slot in (None, 28011) else f"{base}.{slot}"


class Pine:
    def __init__(self, slot=None):
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.s.connect(sock_path(slot))

    def close(self):
        self.s.close()

    def _recvn(self, n):
        buf = b""
        while len(buf) < n:
            c = self.s.recv(n - len(buf))
            if not c:
                raise ConnectionError("PINE socket closed")
            buf += c
        return buf

    def call(self, payload):
        self.s.sendall(struct.pack("<I", len(payload) + 4) + payload)
        (n,) = struct.unpack("<I", self._recvn(4))
        body = self._recvn(n - 4)
        if body[0] != 0:
            raise RuntimeError("PINE reply failure")
        return body[1:]

    def status(self):
        return struct.unpack("<I", self.call(bytes([STATUS])))[0]

    def string(self, op):
        r = self.call(bytes([op]))
        (n,) = struct.unpack("<I", r[:4])
        return r[4:4 + n].rstrip(b"\0").decode("latin1")

    def save_state(self, slot):
        self.call(bytes([SAVE_STATE, slot]))

    def write32(self, addr, value):
        """Write one u32 to EE RAM."""
        self.call(bytes([WRITE32]) + struct.pack("<II", addr, value & 0xFFFFFFFF))

    def read64s(self, addr, count):
        req = b"".join(bytes([READ64]) + struct.pack("<I", addr + 8 * i) for i in range(count))
        r = self.call(req)
        assert len(r) == 8 * count, (len(r), count)
        return r

    def dump(self, start, end, progress=True):
        per = min(MAX_REPLY // 8 - 8, MAX_REQ // 5 - 8)
        out = bytearray()
        addr = start
        while addr < end:
            cnt = min(per, (end - addr + 7) // 8)
            out += self.read64s(addr, cnt)
            addr += 8 * cnt
            if progress:
                print(f"\r{addr - start:#x}/{end - start:#x}", end="", file=sys.stderr)
        if progress:
            print(file=sys.stderr)
        return bytes(out[:end - start])


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    slot = None
    if "--slot" in argv:
        i = argv.index("--slot")
        slot = int(argv[i + 1])
        argv = argv[:i] + argv[i + 2:]
    p = Pine(slot)
    cmd = argv[1]
    if cmd == "info":
        print("status:", STATUS_NAMES.get(p.status(), "?"))
        for name, op in (("title", TITLE), ("id", ID), ("uuid", UUID), ("version", GAME_VERSION)):
            try:
                print(f"{name}:", p.string(op))
            except Exception as e:  # not every build answers every opcode
                print(f"{name}: <{e}>")
    elif cmd == "dump":
        start, end, out = int(argv[2], 16), int(argv[3], 16), argv[4]
        with open(out, "wb") as f:
            f.write(p.dump(start, end))
    elif cmd == "savestate":
        p.save_state(int(argv[2]))
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
