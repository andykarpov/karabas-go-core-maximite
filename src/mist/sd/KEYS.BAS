10 ' Keyboard check: prints the code of each key; hold a key to see the auto-repeat; Esc ends
20 PRINT "Press keys (hold one for the auto-repeat), Esc ends"
30 DO
40   K$ = INKEY$
50   IF K$ = "" THEN GOTO 90
60   K = ASC(K$) : C$ = ""
70   IF K >= 32 AND K < 127 THEN C$ = K$
80   PRINT K; " "; C$
90 LOOP UNTIL K$ = CHR$(27)
