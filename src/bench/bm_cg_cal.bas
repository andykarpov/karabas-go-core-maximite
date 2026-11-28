' Rugg/Feldman BM1-BM8 in the layout of the 2012 Maximite run (TheBackShed TID=4685, CircuitGizmos 11 Feb 2012): (100 iterations: bm_cg_cal.bas, for Verilator)
' text labels, IF ... GoTo label, the only numbered line is the subroutine "4000 Return" after End.
' Own text from the description of that listing (not a copy). Prints "BMn <seconds>".
Dim ray(5), ray2(5)
Timer = 0
For j = 1 To 100
Next j
Print "BM1"; Timer / 1000
Timer = 0
j = 0
BM2:
j = j + 1
If j < 100 GoTo BM2
Print "BM2"; Timer / 1000
Timer = 0
j = 0
BM3:
j = j + 1
a = j / j * j + j - j
If j < 100 GoTo BM3
Print "BM3"; Timer / 1000
Timer = 0
j = 0
BM4:
j = j + 1
a = j / 2 * 3 + 4 - 5
If j < 100 GoTo BM4
Print "BM4"; Timer / 1000
Timer = 0
j = 0
BM5:
j = j + 1
m = j / 2 * 3 + 4 - 5
Gosub 4000
If j < 100 GoTo BM5
Print "BM5"; Timer / 1000
Timer = 0
j = 0
BM6:
j = j + 1
m = j / 2 * 3 + 4 - 5
Gosub 4000
For q = 1 To 5
Next q
If j < 100 GoTo BM6
Print "BM6"; Timer / 1000
Timer = 0
j = 0
BM7:
j = j + 1
m = j / 2 * 3 + 4 - 5
Gosub 4000
For q = 1 To 5
ray2(q) = m
Next q
If j < 100 GoTo BM7
Print "BM7"; Timer / 1000
Timer = 0
j = 0
BM8:
j = j + 1
m = j ^ 2
blog = Log(j)
csin = Sin(j)
If j < 100 GoTo BM8
Print "BM8"; Timer / 1000
Print "CHECK"; m; blog; csin; ray2(5)
End

4000 Return
