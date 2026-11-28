#!/usr/bin/env python3
# Ф4: the sounding parts of a stereo WAV of the sims (iss --wav, tb_rtl --wav): per channel, runs where the level is
# above a threshold, each with its length, its frequency (zero crossings) and its peak.
#   wav_freq.py f.wav [threshold]
import struct, sys, wave
w = wave.open(sys.argv[1]); thr = int(sys.argv[2]) if len(sys.argv) > 2 else 500
rate, n = w.getframerate(), w.getnframes()
d = struct.unpack('<%dh' % (2 * n), w.readframes(n))
print('%s: %d frames, %.3f s' % (sys.argv[1], n, n / rate))
for c, name in ((0, 'left'), (1, 'right')):
    x = d[c::2]; win = rate // 100; i = 0
    while i < n:
        seg = x[i:i + win]
        if max(abs(v) for v in seg) < thr: i += win; continue
        j = i
        while j < n and max([abs(v) for v in x[j:j + win]] or [0]) >= thr: j += win
        s = x[i:j]; m = sum(s) / len(s)
        zc = [k for k in range(1, len(s)) if (s[k - 1] - m) < 0 <= (s[k] - m)]
        f = (len(zc) - 1) * rate / (zc[-1] - zc[0]) if len(zc) > 1 else 0
        print('  %-5s %.3f..%.3f s  %6.1f Hz  peak %d' % (name, i / rate, j / rate, f, max(abs(v) for v in s)))
        i = j
