10 ' Graphics check: 8 colour bars, lines, circles; any key ends
20 MODE 3 : CLS
30 W = MM.HRES \ 8
40 FOR C = 0 TO 7 : LINE (C * W, 0) - (C * W + W - 1, 99), C, BF : NEXT C
50 FOR I = 0 TO MM.HRES - 1 STEP 12
60   LINE (I, 110) - (MM.HRES - 1 - I, MM.VRES - 20), (I \ 12) MOD 7 + 1
70 NEXT I
80 FOR R = 10 TO 150 STEP 10 : CIRCLE (MM.HRES \ 2, 270), R, R \ 10 MOD 7 + 1 : NEXT R
90 PRINT @(0, MM.VRES - 12) "COLOURS.BAS: press a key";
100 DO : LOOP UNTIL INKEY$ <> ""
110 CLS
