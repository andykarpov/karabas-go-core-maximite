Print "hello"
a = 0
For i = 1 To 100 : a = a + i * 1.5 : Next i
Print a, Sin(1), Log(2), 2^0.5, Str$(1/3)
s$ = "" : For i = 1 To 10 : s$ = s$ + Chr$(64 + i) : Next : Print s$, Len(s$)
