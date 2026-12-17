#!/usr/bin/env python3
"""Tests for pine_dump.py against a fake PINE server (no emulator needed).

Run: python3 -I tools/test_pine_dump.py
"""
import os
import socket
import struct
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pine_dump as pd  # noqa: E402

RAM = bytes((i * 7 + 3) & 0xFF for i in range(0x20000))


def serve(path, ready):
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(path)
    srv.listen(1)
    ready.set()
    conn, _ = srv.accept()

    def recvn(n):
        b = b""
        while len(b) < n:
            c = conn.recv(n - len(b))
            if not c:
                return None
            b += c
        return b

    while True:
        h = recvn(4)
        if h is None:
            break
        (n,) = struct.unpack("<I", h)
        req = recvn(n - 4)
        if req is None:
            break
        out = b""
        i = 0
        while i < len(req):
            op = req[i]
            if op == pd.READ64:
                (a,) = struct.unpack_from("<I", req, i + 1)
                out += RAM[a:a + 8]
                i += 5
            elif op == pd.STATUS:
                out += struct.pack("<I", 0)
                i += 1
            else:
                raise AssertionError(op)
        conn.sendall(struct.pack("<I", len(out) + 5) + b"\x00" + out)
    conn.close()
    srv.close()


class PineTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        os.environ["TMPDIR"] = self.dir
        ready = threading.Event()
        threading.Thread(target=serve, args=(os.path.join(self.dir, "pcsx2.sock"), ready), daemon=True).start()
        ready.wait(5)
        self.p = pd.Pine()

    def tearDown(self):
        self.p.close()

    def test_status(self):
        self.assertEqual(self.p.status(), 0)

    def test_dump_spans_several_batches(self):
        # 0x20000 bytes = 16384 qwords: one batch of ~56000 would be enough, so force splitting with a small cap
        old = pd.MAX_REPLY
        pd.MAX_REPLY = 8 * 100 + 64
        try:
            got = self.p.dump(0x10, 0x10 + 0x1000 + 3, progress=False)
        finally:
            pd.MAX_REPLY = old
        self.assertEqual(got, RAM[0x10:0x10 + 0x1000 + 3])

    def test_sock_path_slot(self):
        self.assertTrue(pd.sock_path(1234).endswith("pcsx2.sock.1234"))
        self.assertTrue(pd.sock_path(28011).endswith("pcsx2.sock"))


if __name__ == "__main__":
    unittest.main()
