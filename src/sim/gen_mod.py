#!/usr/bin/env python3
# Ф4: a tiny ProTracker MOD (M.K., 4 channels) for the PLAYMOD tests: sample 1 = a looped square wave of 32 bytes,
# channel 1 plays C D E F (periods 428 381 339 320: 259 / 291 / 327 / 346 Hz) for 8 rows each, channel 2 an
# octave lower (856 = 130 Hz) on row 0 only; speed 6 at 50 Hz = 120 ms a row; a pattern break at row 31.
#   gen_mod.py out.mod
import struct, sys
title = b'karabas test'.ljust(20, b'\0')
samples = b''
sq = bytes([0x60] * 16 + [0xa0] * 16)                       # +96 / -96 signed
samples += b'square'.ljust(22, b'\0') + struct.pack('>HBBHH', len(sq) // 2, 0, 64, 0, len(sq) // 2)
for _ in range(30):
    samples += b'\0' * 22 + struct.pack('>HBBHH', 0, 0, 0, 0, 1)
order = bytes([1, 127]) + bytes(128)
def cell(per=0, smp=0, eff=0, par=0):
    return bytes([(smp & 0xf0) | (per >> 8), per & 0xff, ((smp & 0x0f) << 4) | eff, par])
pat = b''
notes = [428, 381, 339, 320]
for row in range(64):
    c1 = cell(notes[row // 8], 1) if row % 8 == 0 and row < 32 else cell()
    c2 = cell(856, 1) if row == 0 else cell()
    c4 = cell(0, 0, 0xd, 0) if row == 31 else cell()           # pattern break
    pat += c1 + c2 + cell() + c4
open(sys.argv[1], 'wb').write(title + samples + order + b'M.K.' + pat + sq)
