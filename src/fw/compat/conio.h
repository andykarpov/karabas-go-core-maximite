/* karabas: the DOS console calls of the MMBasic DOS port, over kg_port.c (host: stdin / stdout, rv32: MMIO). */
#pragma once
int kbhit(void);
int getch(void);
int ungetch(int c);
int putch(int c);
