' mixed check for the KG_FAST build: strings in expressions, nested GOSUB, SUB / FUNCTION, GOTO by number
Dim a$(10)
For i = 1 To 10 : a$(i) = String$(i, Chr$(64 + i)) + Str$(i * 1.25) : Next i
For i = 10 To 1 Step -3 : Print a$(i); Len(a$(i)); Mid$(a$(i), 2, 3); Instr(a$(i), "1") : Next i
s$ = "" : For i = 1 To 40 : s$ = s$ + Left$(a$(1 + i Mod 10), 1) + UCase$(LCase$("x")) : Next i : Print s$
n = 0 : GoSub 9000 : Print "n="; n
Sub Greet(nm$, k)
  Print "hi " + nm$; k; Fact(k)
End Sub
Function Fact(x)
  If x <= 1 Then Fact = 1 Else Fact = x * Fact(x - 1)
End Function
For i = 1 To 6 : Greet "z" + Str$(i), i : Next i
t = 0 : j = 0
8000 j = j + 1 : If j Mod 2 Then t = t + j Else t = t - Val(Str$(j))
If j < 300 Then 8000
Print "t="; t; Hex$(255); Oct$(8); Format$(3.14159, "%8.3f")
x$ = "abc" : For i = 1 To 200 : x$ = Right$(x$ + Chr$(97 + i Mod 26), 50) : Next i : Print x$
End
9000 n = n + 1 : If n < 20 Then GoSub 9000
9010 Return
