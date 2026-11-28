#!/usr/bin/env python3
# Optional interpreter speed-ups (-DKG_FAST), inserted into the unpacked source by prep.sh as #ifdef blocks
# (the default build is the original code). Places are found by function name and structure only,
# no MMBasic text is kept here.
#  1. findline(): a direct-mapped cache line number -> position (the original scans the program byte by byte
#     from the start at every GOTO / GOSUB / THEN n); emptied in ClearRuntime() and in every
#     function that changes the program memory (AddProgramLine, ClearProgram, DELETE, NEW, LOAD, MERGE, CHAIN).
#  2. ClearTempSpace(): loop to the high-water mark of the temp string table (raised in GetTempSpace()) instead
#     of the whole table at the end of every statement.
import os, re, sys

d = sys.argv[1]
NL = '\n'


def rd(fn):
    return open(fn, encoding='latin-1').read()


def wr(fn, s):
    open(fn, 'w', encoding='latin-1').write(s)


def fn_head(s, name):
    """match of the definition of function `name` up to and including its '{'"""
    m = list(re.finditer(r'^[A-Za-z_][\w \t\*]*\b' + name + r'\s*\([^;{]*\)\s*\{', s, re.M))
    if len(m) != 1:
        sys.exit(f"{name}: {len(m)} definitions")
    return m[0]


def body_end(s, start):
    """index of the '}' closing the block opened just before s[start]"""
    depth, i = 1, start
    while depth:
        depth += (s[i] == '{') - (s[i] == '}')
        i += 1
    return i - 1


# 1. findline cache
mm = d + '/MMBasic/MMBasic.c'
s = rd(mm)
h = fn_head(s, 'findline')
sig = s[h.start():h.end()]
cache = NL.join([
    '#ifdef KG_FAST',
    '#define KG_LC 64',
    'static int kg_lc_nbr[KG_LC]; static char *kg_lc_p[KG_LC];   /* nbr + 1: 0 = empty */',
    'void kg_lc_clear(void) { int i; for(i = 0; i < KG_LC; i++) kg_lc_nbr[i] = 0; }',
    'static char *kg_findline(int nbr, int mustfind);',
    'char *findline(int nbr, int mustfind) {',
    '    int h = nbr & (KG_LC - 1); char *p;',
    '    if(kg_lc_nbr[h] == nbr + 1) return kg_lc_p[h];',
    '    p = kg_findline(nbr, mustfind);',
    '    if(p[0] == T_LINENBR && ((p[1] << 8) | p[2]) == nbr) { kg_lc_nbr[h] = nbr + 1; kg_lc_p[h] = p; }',
    '    return p;',
    '}',
    'static char *kg_findline(int nbr, int mustfind) {',
    '#else',
    sig,
    '#endif',
])
s = s[:h.start()] + cache + s[h.end():]
CLR = NL + '#ifdef KG_FAST' + NL + '    { extern void kg_lc_clear(void); kg_lc_clear(); }' + NL + '#endif'
# empty the cache wherever the program memory changes (and at RUN): no stale position after an edit, DELETE,
# NEW, LOAD, MERGE, CHAIN (CHAIN keeps running without ClearRuntime)
for name in ('ClearRuntime', 'AddProgramLine', 'ClearProgram'):
    h = fn_head(s, name)
    s = s[:h.end()] + CLR + s[h.end():]
wr(mm, s)
cm = d + '/MMBasic/Commands.c'
s = rd(cm)
for name in ('cmd_delete', 'cmd_new', 'cmd_load', 'cmd_merge', 'cmd_chain'):
    h = fn_head(s, name)
    s = s[:h.end()] + CLR + s[h.end():]
wr(cm, s)

# 2. temp string high-water mark: in the Memory.c of the DOS port and of the Maximite port
def tempstr(me):
  s = rd(me)
  h = fn_head(s, 'GetTempSpace')
  e = body_end(s, h.end())
  body = s[h.end():e]
  m = list(re.finditer(r'return\s*\((\w+)\[(\w+)\]\s*=', body))
  if len(m) != 1:
      sys.exit("GetTempSpace: the return that stores into the table not found once")
  idx = m[0].group(2)
  k = m[0].start()
  k2 = body.index(';', k) + 1
  body = (body[:k] + '{' + NL + '#ifdef KG_FAST' + NL +
          f'            extern int kg_tmp_hw; if({idx} >= kg_tmp_hw) kg_tmp_hw = {idx} + 1;' + NL +
          '#endif' + NL + '            ' + body[k:k2] + ' }' + body[k2:])
  s = s[:h.end()] + body + s[e:]

  h = fn_head(s, 'ClearTempSpace')
  e = body_end(s, h.end())
  body = s[h.end():e]
  m = list(re.finditer(r'for\s*\(\s*\w+\s*=\s*(\w+)\s*;\s*\w+\s*<\s*(\w+)', body))
  if len(m) != 1:
      sys.exit("ClearTempSpace: the loop not found once")
  start_var, size = m[0].group(1), m[0].group(2)
  body = body[:m[0].start(2)] + 'KG_TMP_END' + body[m[0].end(2):]
  body += NL.join(['', '#ifdef KG_FAST', f'    if(kg_tmp_hw > {start_var}) kg_tmp_hw = {start_var};', '#endif', ''])
  pre = NL.join(['#ifdef KG_FAST', f'int kg_tmp_hw = {size};', '#define KG_TMP_END kg_tmp_hw', '#else',
                 f'#define KG_TMP_END {size}', '#endif', ''])
  s = s[:h.start()] + pre + s[h.start():h.end()] + body + s[e:]
  wr(me, s)

for me in (d + '/DOS/DOS_Source/Memory.c', d + '/Maximite/MMSource/Memory.c'):
    if os.path.exists(me):
        tempstr(me)
print("fast patches in", d)
