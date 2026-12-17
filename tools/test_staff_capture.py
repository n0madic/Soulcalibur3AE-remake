#!/usr/bin/env python3
"""Tests for staff_capture.py on synthetic records.

    python3 -I tools/test_staff_capture.py
"""
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import staff_capture as S  # noqa: E402


def record(frame, t, slides=(None, None)):
    return {'frame': frame, 'clean': True, 'scene': S.SCENE_STAFF, 'obj': {'t': t},
            'slides': [None if s is None else {'state': s[0], 'slot': s[1]} for s in slides]}


def capture(records):
    return {'meta': {'seconds': 1.5, 'shots': []}, 'records': records}


class StaffCaptureTests(unittest.TestCase):
    def test_decode_reads_the_fields(self):
        raw = bytearray(S.TASK_SIZE)
        struct.pack_into('<i', raw, 0x68, 3)
        struct.pack_into('<i', raw, 0x70, 7)
        struct.pack_into('<I', raw, 0x74, 0x7a0190)
        struct.pack_into('<i', raw, 0x78, -1)
        self.assertEqual(S.decode(bytes(raw), S.SLIDE_FIELDS), {'state': 3, 'slot': 7, 'sprite': 0x7a0190, 'wait': -1})

    def test_summary_of_a_capture_without_records(self):
        self.assertEqual(S.summary(capture([])), ['0 records, 1.5 s, 0 shots', 'no records'])

    def test_summary_lists_the_slide_changes(self):
        lines = S.summary(capture([record(1, 0.0, ((1, 0), None)), record(2, 1.0, ((1, 0), (1, 1))),
                                   record(3, 2.0, ((2, 0), (1, 1))), record(4, 3.0, (None, (1, 1)))]))
        self.assertEqual(lines[:2], ['4 records, 1.5 s, 0 shots', 'clock 0.0 .. 3.0'])
        self.assertEqual([line.split('slide ')[1] for line in lines[2:]], ['0 state 1 slot 0', '1 state 1 slot 1', '0 state 2 slot 0'])


if __name__ == '__main__':
    unittest.main()
