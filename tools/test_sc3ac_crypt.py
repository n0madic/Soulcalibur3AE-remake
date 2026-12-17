#!/usr/bin/env python3
"""Tests for sc3ac_crypt.py.  Run: python3 -I tools/test_sc3ac_crypt.py
Set SC3_AC10 (path of SC3AC10.BIN), SC3_KEY / SC3_AC11 to also validate against the real files."""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sc3ac_crypt as sc  # noqa: E402
import nlz  # noqa: E402


class CryptTest(unittest.TestCase):
    def test_roundtrip_dvd_context(self):
        payload = sc.make_valid_payload(bytes(range(256)) * 7, 0x1234)
        enc = sc.encrypt(payload, 0x1234)
        self.assertEqual(len(enc), len(payload) + sc.TRAILER)
        self.assertEqual(sc.decrypt(enc), payload)

    def test_roundtrip_key_context(self):
        payload = sc.make_valid_payload(b"20060406_18050", 0xBEEF, sc.CTX_KEY)
        enc = sc.encrypt(payload, 0xBEEF, sc.CTX_KEY)
        self.assertEqual(sc.decrypt(enc, sc.CTX_KEY), payload)

    def test_corrupt_payload_fails_checksum(self):
        payload = sc.make_valid_payload(b"abcdefgh" * 20, 0x0042)
        enc = bytearray(sc.encrypt(payload, 0x0042))
        enc[5] ^= 1
        with self.assertRaises(ValueError):
            sc.decrypt(bytes(enc))

    def test_corrupt_tag_fails(self):
        payload = sc.make_valid_payload(b"abcdefgh" * 20, 0x0042)
        enc = bytearray(sc.encrypt(payload, 0x0042))
        enc[-5] ^= 0x10
        with self.assertRaises(ValueError):
            sc.decrypt(bytes(enc))

    def test_wrong_context_fails(self):
        payload = sc.make_valid_payload(b"abcdefgh" * 20, 0x0042)
        with self.assertRaises(ValueError):
            sc.decrypt(sc.encrypt(payload, 0x0042), sc.CTX_KEY)

    def test_b03_keystream_period(self):
        # SC3AC10.BIN: trailer word T0 = 0xec0b -> seed 0x9656; the byte-keystream repeats every 28,392 bytes,
        # exactly the period measured on (ciphertext XOR plaintext) of the real file (doc 01 section 6.1)
        seed = sc.CTX_DVD[0] ^ sc.ror16(0xEC0B, 3)
        self.assertEqual(seed, 0x9656)
        s, n = seed, 0
        while True:
            s = sc.step_stream(s)
            n += 1
            if s == seed:
                break
        self.assertEqual(n, 28392)

    @unittest.skipUnless(os.environ.get("SC3_AC10"), "SC3_AC10 not set")
    def test_real_ac10(self):
        with open(os.environ["SC3_AC10"], "rb") as f:
            data = f.read()
        plain = sc.decrypt(data)
        self.assertEqual(struct.unpack("<I", plain[:4])[0], 0x100000)
        img, used = nlz.nlz_decode(plain, 4)
        self.assertEqual(used, len(plain))
        self.assertEqual(len(img), 4082296)

    @unittest.skipUnless(os.environ.get("SC3_KEY") and os.environ.get("SC3_AC11"), "key files not set")
    def test_real_keys(self):
        with open(os.environ["SC3_KEY"], "rb") as f1, open(os.environ["SC3_AC11"], "rb") as f2:
            k = sc.decrypt(f1.read(), sc.CTX_KEY)
            d = sc.decrypt(f2.read(), sc.CTX_KEY)
        self.assertEqual((k[:8], d[:8]), (b"20060322", b"20060406"))
        self.assertLess(k, d)


if __name__ == "__main__":
    unittest.main()
