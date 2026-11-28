/* karabas: included first into every MMBasic file (-include). */
#pragma once
#ifndef __ASSEMBLER__
#include <signal.h>
#include <errno.h>
#ifndef SIGBREAK
#define SIGBREAK SIGQUIT
#endif
#ifndef SIGQUIT
#define SIGBREAK 3
#endif
unsigned long kg_clock_ms(void);   /* TIMER / PAUSE: ms (rv32: the modelled time of the sim) */
#include <string.h>
#define sys_errlist kg_errlist
extern const char *kg_errlist[];
#endif
#ifndef __ASSEMBLER__
/* XC32 (PIC32) has a 32-bit double: number parsing in single precision as there
   (newlib strtod is a multi-precision double parser, ~4 % of the bench on rv32 soft-float) */
#ifdef KG_FLOAT_PARSE
#define strtod kg_strtod
#define atof kg_atof
#endif
#endif
#ifndef __ASSEMBLER__
/* KG_FLOAT_MATH: single-precision math as a 32-bit double libm (XC32): pow() -> powf(), and sinf / cosf
   with a Cody-Waite reduction (newlib's float sinf takes the Payne-Hanek path above |x| ~ 200) */
#ifdef KG_FLOAT_MATH
#include <math.h>
float kg_sinf(float x);
float kg_cosf(float x);
#define sinf kg_sinf
#define cosf kg_cosf
#define pow(a, b) powf((a), (b))
#endif
#endif
